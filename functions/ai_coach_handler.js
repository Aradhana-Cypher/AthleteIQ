const MAX_PROMPT_LENGTH = 2000;
const MAX_CONTEXT_TEXT_LENGTH = 160;
const MEDICAL_KEYWORDS = [
  "pain",
  "hurt",
  "injury",
  "injured",
  "doctor",
  "medication",
  "swelling",
  "swollen",
  "tear",
  "sprain",
  "fracture",
  "broken",
  "dislocation",
  "chest pain",
  "ache",
  "dizzy",
  "faint",
  "nausea",
  "bleeding",
];

const MEDICAL_SAFETY_REPLY =
  "⚠️ **Medical Safety Disclaimer**\n\n" +
  "AthleteIQ is an athletic performance enhancement application, not a medical provider. " +
  "I cannot diagnose injuries or prescribe medical treatments.\n\n" +
  "For physical pain, joint swelling, dizziness, or a suspected injury, stop training and consult a qualified healthcare professional.";

function isPlainObject(value) {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

function safeText(value, maxLength = MAX_CONTEXT_TEXT_LENGTH) {
  if (typeof value !== "string") return null;
  const trimmed = value.trim();
  return trimmed ? trimmed.slice(0, maxLength) : null;
}

function safeNumber(value) {
  return typeof value === "number" && Number.isFinite(value) ? value : null;
}

function isMedicalInquiry(text) {
  const lower = text.toLowerCase();
  return MEDICAL_KEYWORDS.some((keyword) => lower.includes(keyword));
}

function buildServerSystemInstruction(context) {
  const lines = [
    "You are the AthleteIQ AI Sports Performance Coach.",
    "Provide concise, actionable, encouraging sports-performance coaching.",
    "Do not diagnose medical conditions or provide injury treatment instructions. For pain, injuries, dizziness, swelling, or other health concerns, tell the athlete to stop training and consult a qualified healthcare professional.",
    "Use only the trusted athlete context below. Do not invent assessment scores, completed drills, or personal details.",
  ];

  const profile = context.profile;
  if (profile) {
    lines.push("--- TRUSTED ATHLETE PROFILE ---");
    if (profile.name) lines.push(`Name: ${profile.name}`);
    if (profile.age !== null) lines.push(`Age: ${profile.age}`);
    if (profile.gender) lines.push(`Gender: ${profile.gender}`);
    if (profile.height !== null) lines.push(`Height: ${profile.height} cm`);
    if (profile.weight !== null) lines.push(`Weight: ${profile.weight} kg`);
    if (profile.preferredSport) lines.push(`Preferred Sport: ${profile.preferredSport}`);
    if (profile.fitnessLevel) lines.push(`Fitness Level: ${profile.fitnessLevel}`);
    if (profile.athleticGoal) lines.push(`Athletic Goal: ${profile.athleticGoal}`);
    if (profile.overallScore !== null) {
      lines.push(`Overall Athletic Score: ${profile.overallScore} / 100`);
    }
    for (const [attribute, score] of Object.entries(profile.attributeScores)) {
      lines.push(`${attribute}: ${score} / 100`);
    }
  }

  if (context.assessments.length > 0) {
    lines.push("--- RECENT TRUSTED ASSESSMENTS ---");
    for (const assessment of context.assessments) {
      const details = [assessment.type];
      if (assessment.rawMetric !== null) {
        details.push(`${assessment.rawMetric}${assessment.metricUnit ? ` ${assessment.metricUnit}` : ""}`);
      }
      if (assessment.normalizedScore !== null) {
        details.push(`score ${assessment.normalizedScore}/100`);
      }
      lines.push(`- ${details.join("; ")}`);
    }
  }

  if (context.trainingPlan) {
    lines.push("--- TRUSTED ACTIVE TRAINING PLAN ---");
    if (context.trainingPlan.primaryFocusAreas.length > 0) {
      lines.push(`Focus areas: ${context.trainingPlan.primaryFocusAreas.join(", ")}`);
    }
    for (const workout of context.trainingPlan.weeklySchedule) {
      const details = [workout.dayName, workout.focusTitle].filter(Boolean);
      if (details.length > 0) lines.push(`- ${details.join(": ")}`);
    }
  }

  return lines.join("\n");
}

function sanitizeProfile(data) {
  if (!isPlainObject(data)) return null;

  const attributeScores = {};
  if (isPlainObject(data.attributeScores)) {
    for (const attribute of ["Speed", "Agility", "Reaction", "Endurance", "Balance"]) {
      const score = safeNumber(data.attributeScores[attribute]);
      if (score !== null) attributeScores[attribute] = score;
    }
  }

  return {
    name: safeText(data.name),
    age: safeNumber(data.age),
    gender: safeText(data.gender),
    height: safeNumber(data.height),
    weight: safeNumber(data.weight),
    preferredSport: safeText(data.preferredSport),
    fitnessLevel: safeText(data.fitnessLevel),
    athleticGoal: safeText(data.athleticGoal),
    overallScore: safeNumber(data.overallScore),
    attributeScores,
  };
}

function sanitizeAssessments(snapshot) {
  const docs = Array.isArray(snapshot && snapshot.docs) ? snapshot.docs : [];
  return docs.map((doc) => {
    const data = typeof doc.data === "function" ? doc.data() : null;
    if (!isPlainObject(data)) return null;
    const type = safeText(data.type, 40);
    if (!type) return null;
    return {
      type,
      rawMetric: safeNumber(data.rawMetric),
      metricUnit: safeText(data.metricUnit, 40),
      normalizedScore: safeNumber(data.normalizedScore),
    };
  }).filter(Boolean);
}

function sanitizeTrainingPlan(snapshot) {
  if (!snapshot || !snapshot.docs || snapshot.docs.length === 0) return null;
  const first = snapshot.docs[0];
  const data = typeof first.data === "function" ? first.data() : null;
  if (!isPlainObject(data)) return null;

  const primaryFocusAreas = Array.isArray(data.primaryFocusAreas)
    ? data.primaryFocusAreas.map((value) => safeText(value, 80)).filter(Boolean).slice(0, 5)
    : [];
  const weeklySchedule = Array.isArray(data.weeklySchedule)
    ? data.weeklySchedule.map((workout) => {
      if (!isPlainObject(workout)) return null;
      const dayName = safeText(workout.dayName, 40);
      const focusTitle = safeText(workout.focusTitle, 100);
      return dayName || focusTitle ? { dayName, focusTitle } : null;
    }).filter(Boolean).slice(0, 7)
    : [];

  return { primaryFocusAreas, weeklySchedule };
}

async function loadTrustedContext(db, uid) {
  const userRef = db.collection("users").doc(uid);
  const [profileSnapshot, assessmentsSnapshot, planSnapshot] = await Promise.all([
    userRef.get(),
    userRef.collection("assessments").orderBy("timestamp", "desc").limit(5).get(),
    userRef.collection("trainingPlans").orderBy("generatedDate", "desc").limit(1).get(),
  ]);

  const profileData = profileSnapshot && profileSnapshot.exists && typeof profileSnapshot.data === "function"
    ? profileSnapshot.data()
    : null;

  return {
    profile: sanitizeProfile(profileData),
    assessments: sanitizeAssessments(assessmentsSnapshot),
    trainingPlan: sanitizeTrainingPlan(planSnapshot),
  };
}

function logSafeError(logger, label, error) {
  const code = error && typeof error.code === "string" ? error.code : "unknown_error";
  logger.error(label, code);
}

function createAiCoachHandler({ verifyIdToken, getFirestore, generateReply, logger = console, now = () => new Date() }) {
  return async (req, res) => {
    if (req.method !== "POST") {
      return res.status(405).json({ error: "Method Not Allowed", message: "Only POST requests are supported." });
    }

    const authHeader = req.headers && req.headers.authorization;
    const bearerMatch = typeof authHeader === "string" && authHeader.match(/^Bearer\s+(.+)$/i);
    if (!bearerMatch) {
      return res.status(401).json({ error: "Unauthorized", message: "Authentication is required." });
    }

    let decodedToken;
    try {
      decodedToken = await verifyIdToken(bearerMatch[1], true);
    } catch (error) {
      logSafeError(logger, "Token verification failed", error);
      return res.status(401).json({ error: "Unauthorized", message: "Authentication is required." });
    }

    if (!decodedToken || typeof decodedToken.uid !== "string" || !decodedToken.uid) {
      return res.status(401).json({ error: "Unauthorized", message: "Authentication is required." });
    }

    const body = req.body;
    if (!isPlainObject(body) || Object.keys(body).some((key) => key !== "userPrompt")) {
      return res.status(400).json({ error: "Bad Request", message: "A valid userPrompt is required." });
    }

    if (typeof body.userPrompt !== "string" || !body.userPrompt.trim() || body.userPrompt.length > MAX_PROMPT_LENGTH) {
      return res.status(400).json({ error: "Bad Request", message: "A valid userPrompt is required." });
    }

    const userPrompt = body.userPrompt.trim();
    if (isMedicalInquiry(userPrompt)) {
      return res.status(200).json({
        reply: MEDICAL_SAFETY_REPLY,
        safetyNotice: true,
        timestamp: now().toISOString(),
      });
    }

    let systemInstruction;
    try {
      const context = await loadTrustedContext(getFirestore(), decodedToken.uid);
      systemInstruction = buildServerSystemInstruction(context);
    } catch (error) {
      logSafeError(logger, "AI Coach context retrieval failed", error);
      return res.status(500).json({
        error: "Internal Server Error",
        message: "Unable to prepare AI Coach context.",
      });
    }

    try {
      const reply = await generateReply({ systemInstruction, userPrompt });
      if (typeof reply !== "string" || !reply.trim()) {
        throw Object.assign(new Error("Empty Gemini response"), { code: "empty_response" });
      }
      return res.status(200).json({ reply: reply.trim(), timestamp: now().toISOString() });
    } catch (error) {
      logSafeError(logger, "Gemini generation failed", error);
      return res.status(502).json({
        error: "Bad Gateway",
        message: "AI Coach is temporarily unavailable.",
      });
    }
  };
}

module.exports = {
  MAX_PROMPT_LENGTH,
  MEDICAL_SAFETY_REPLY,
  buildServerSystemInstruction,
  createAiCoachHandler,
  isMedicalInquiry,
  loadTrustedContext,
};
