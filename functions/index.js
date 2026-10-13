const { onRequest } = require("firebase-functions/v2/https");
const { defineSecret } = require("firebase-functions/params");
const admin = require("firebase-admin");
const { GoogleGenerativeAI } = require("@google/generative-ai");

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
  async (req, res) => {
    // 1. Enforce POST method only
    if (req.method !== "POST") {
      return res.status(405).json({
        error: "Method Not Allowed",
        message: "Only POST requests are supported.",
      });
    }

    // 2. Authenticate User with Firebase ID Token
    const authHeader = req.headers.authorization;
    if (!authHeader || !authHeader.startsWith("Bearer ")) {
      return res.status(401).json({
        error: "Unauthorized",
        message: "Missing or malformed Authorization header with Bearer token.",
      });
    }

    const idToken = authHeader.split("Bearer ")[1].trim();
    let decodedToken;
    try {
      decodedToken = await admin.auth().verifyIdToken(idToken);
    } catch (authError) {
      // Do not log the token itself for privacy and security
      console.error("Token verification failed:", authError.code || "unknown_error");
      return res.status(401).json({
        error: "Unauthorized",
        message: "Firebase ID token is invalid or expired. Please re-authenticate.",
      });
    }

    // 3. Request Body Validation & Sanitization
    const { userPrompt, systemPrompt, userId } = req.body || {};

    if (!userPrompt || typeof userPrompt !== "string" || userPrompt.trim().length === 0) {
      return res.status(400).json({
        error: "Bad Request",
        message: "Field 'userPrompt' is required and must be a non-empty string.",
      });
    }

    // Bounds checking to prevent token exhaustion or memory abuse
    if (userPrompt.length > 2000) {
      return res.status(400).json({
        error: "Bad Request",
        message: "Field 'userPrompt' exceeds maximum allowed length of 2000 characters.",
      });
    }

    if (systemPrompt && (typeof systemPrompt !== "string" || systemPrompt.length > 5000)) {
      return res.status(400).json({
        error: "Bad Request",
        message: "Field 'systemPrompt' must be a string under 5000 characters.",
      });
    }

    // Verify userId matches the authenticated caller's UID
    if (userId && userId !== decodedToken.uid) {
      return res.status(403).json({
        error: "Forbidden",
        message: "Requested userId does not match the authenticated caller identity.",
      });
    }

    // 4. Retrieve Secret Key from Cloud Secret Manager
    const apiKey = geminiApiKey.value();
    if (!apiKey) {
      console.error("Server configuration error: GEMINI_API_KEY secret is empty or unavailable.");
      return res.status(500).json({
        error: "Internal Server Error",
        message: "Gemini API Secret is not properly configured on the server.",
      });
    }

    // 5. Call Gemini API via Google Generative AI SDK
    try {
      const genAI = new GoogleGenerativeAI(apiKey);
      const model = genAI.getGenerativeModel({
        model: "gemini-1.5-flash",
        systemInstruction: systemPrompt || undefined,
      });

      const result = await model.generateContent(userPrompt.trim());
      const response = await result.response;
      const responseText = response.text();

      // Return clean, safe response payload
      return res.status(200).json({
        reply: responseText,
        timestamp: new Date().toISOString(),
        userId: decodedToken.uid,
      });
    } catch (genAiError) {
      // Log sanitized error message without leaking sensitive prompt contents
      console.error("Gemini Generation Error:", genAiError.message || "Unknown generative error");
      return res.status(502).json({
        error: "Bad Gateway",
        message: "An error occurred while communicating with the AI service.",
      });
    }
  }
);
