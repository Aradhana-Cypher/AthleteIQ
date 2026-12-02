const { onRequest } = require("firebase-functions/v2/https");
const { defineSecret } = require("firebase-functions/params");
const admin = require("firebase-admin");
const { GoogleGenAI } = require("@google/genai");
const { createAiCoachHandler } = require("./ai_coach_handler");

// Initialize Firebase Admin SDK for token authentication
admin.initializeApp();

// Define GEMINI_API_KEY stored in Cloud Secret Manager
const geminiApiKey = defineSecret("GEMINI_API_KEY");

// Allowed production and local development origins
const PRODUCTION_ORIGINS = [
  "https://athleteiq-app-b829f.web.app",
  "https://athleteiq-app-b829f.firebaseapp.com",
];

function isOriginAllowed(origin) {
  if (!origin) return true; // Direct client or mobile native request (no Origin header)
  if (PRODUCTION_ORIGINS.includes(origin)) return true;
  // Explicitly allow local dev origins
  try {
    const url = new URL(origin);
    if (url.hostname === "localhost" || url.hostname === "127.0.0.1") {
      return true;
    }
  } catch (_) {
    return false;
  }
  return false;
}

async function generateGeminiReply({ systemInstruction, userPrompt }) {
  const apiKey = geminiApiKey.value();
  if (!apiKey) {
    const error = new Error("Gemini API secret is unavailable");
    error.code = "server_configuration";
    throw error;
  }

  const ai = new GoogleGenAI({ apiKey });
  const response = await ai.models.generateContent({
    model: "gemini-3.8-flash",
    contents: userPrompt,
    config: {
      systemInstruction: systemInstruction || undefined,
    },
  });
  return response.text;
}

const aiCoachHandler = createAiCoachHandler({
  verifyIdToken: (idToken, checkRevoked) => admin.auth().verifyIdToken(idToken, checkRevoked),
  getFirestore: () => admin.firestore(),
  generateReply: generateGeminiReply,
  logger: console,
});

exports.aiCoachProxy = onRequest(
  {
    secrets: [geminiApiKey],
    cors: (req, callback) => {
      const origin = req.headers.origin;
      if (isOriginAllowed(origin)) {
        callback(null, true);
      } else {
        callback(new Error("CORS policy violation: Unauthorized origin"));
      }
    },
    maxInstances: 10,
    timeoutSeconds: 30,
    memory: "256MiB",
  },
  aiCoachHandler
);
