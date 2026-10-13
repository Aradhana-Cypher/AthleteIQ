# AthleteIQ — Firebase Cloud Functions Architecture for Secure Gemini API Access

## 1. Overview & Security Rationale
To comply with security best practices, secret API keys (such as `GEMINI_API_KEY`) **must never be hardcoded or bundled inside the client-side Flutter application**. Compiled Web, Android, or iOS binaries can be decompiled or inspected via network proxies.

The recommended architecture routes client requests from AthleteIQ to a secure **Firebase Cloud Function (HTTPS Callable or Proxy Endpoint)**. The Cloud Function securely retrieves `GEMINI_API_KEY` from **Google Secret Manager**, constructs the full athlete context, calls Google's Gemini API, and returns the generated coach response to the client.

---

## 2. Server-Side Cloud Function Implementation

Create `functions/index.js` in your Firebase project:

```javascript
const { onRequest } = require("firebase-functions/v2/https");
const { defineSecret } = require("firebase-functions/params");
const { GoogleGenerativeAI } = require("@google/generative-ai");

// Define GEMINI_API_KEY stored in Cloud Secret Manager
const geminiApiKey = defineSecret("GEMINI_API_KEY");

exports.aiCoachProxy = onRequest(
  { secrets: [geminiApiKey], cors: true },
  async (req, res) => {
    // Only allow POST requests
    if (req.method !== "POST") {
      return res.status(405).json({ error: "Method Not Allowed" });
    }

    try {
      const { userPrompt, systemPrompt, userId } = req.body;

      if (!userPrompt || !systemPrompt) {
        return res.status(400).json({ error: "Missing prompt parameters" });
      }

      const apiKey = geminiApiKey.value();
      if (!apiKey) {
        return res.status(500).json({ error: "Gemini API Secret is not configured" });
      }

      // Initialize Gemini Model
      const genAI = new GoogleGenerativeAI(apiKey);
      const model = genAI.getGenerativeModel({
        model: "gemini-1.5-flash",
        systemInstruction: systemPrompt,
      });

      // Generate content
      const result = await model.generateContent(userPrompt);
      const response = await result.response;
      const text = response.text();

      return res.status(200).json({
        reply: text,
        timestamp: new Date().toISOString(),
        userId: userId || "anonymous",
      });
    } catch (error) {
      console.error("Cloud Function Gemini Error:", error);
      return res.status(500).json({
        error: "Failed to generate AI Coach response",
        details: error.message,
      });
    }
  }
);
```

---

## 3. Deployment Steps

### Step 1: Store Secret in Google Secret Manager
Run using Firebase CLI:
```bash
firebase functions:secrets:set GEMINI_API_KEY
# When prompted, paste your live Google AI Studio Gemini API Key
```

### Step 2: Deploy Cloud Functions
```bash
firebase deploy --only functions
```

### Step 3: Configure AthleteIQ Flutter Client
Pass the deployed Cloud Function endpoint to AthleteIQ when building or launching:
```bash
flutter run -d chrome --dart-define=GEMINI_PROXY_ENDPOINT=https://us-central1-athleteiq-app-b829f.cloudfunctions.net/aiCoachProxy
```
Or for web production builds:
```bash
flutter build web --dart-define=GEMINI_PROXY_ENDPOINT=https://us-central1-athleteiq-app-b829f.cloudfunctions.net/aiCoachProxy
```

---

## 4. Current Status in Local Environment
- **Client Architecture**: Built and ready (`AICoachService`, `GeminiConfig`, `AICoachScreen`).
- **Cloud Function Deployment**: Pending manual Firebase CLI deployment by project owner (requires active GCP billing / Cloud Secret Manager permission).
- **Fallback Handling**: If `GEMINI_PROXY_ENDPOINT` is unconfigured, AthleteIQ gracefully displays an informative **Setup Mode** banner and uses the contextual rule engine without crashing.
