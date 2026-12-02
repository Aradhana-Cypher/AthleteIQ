# AthleteIQ — Secure AI Coach Cloud Function

## Request contract

`aiCoachProxy` is an authenticated HTTPS endpoint. The Flutter client sends a Firebase ID token in the `Authorization` header and a JSON body containing only:

```json
{
  "userPrompt": "What should I train today?"
}
```

The function rejects requests without a valid bearer token, bodies with unexpected fields, non-string or empty prompts, and prompts longer than 2,000 characters. The verified token UID is the only user identity accepted by the function.

Do not send `userId`, `systemPrompt`, athlete-profile data, or Gemini API keys from Flutter.

## Trusted server context

After authenticating a request, the function reads only the authenticated athlete's existing Firestore data:

- `users/{uid}` for profile fields
- `users/{uid}/assessments`, ordered by `timestamp` descending and limited to five
- `users/{uid}/trainingPlans`, ordered by `generatedDate` descending and limited to one

It constructs coaching instructions on the server. Missing or malformed optional documents are omitted from the context; the function does not invent athlete details.

## Medical-safety safeguard

The function performs a server-side medical-keyword pre-check before reading Firestore or calling Gemini. Matching requests receive a fixed, non-diagnostic response with `safetyNotice: true`.

This is a defense-in-depth safeguard, not a complete medical-safety system. The Flutter medical-safety check and the server-owned coaching constraint remain in place.

## Response behavior

Successful coaching replies return `reply` and `timestamp`. Medical-safety replies also include `safetyNotice: true`. Authentication, validation, context, and upstream failures return generic client-safe messages and never include tokens, API keys, stack traces, or private athlete context.

## Local verification

From the project root:

```powershell
cd functions
npm.cmd test
npm.cmd run lint
```

The Function continues to require a manually configured server-side `GEMINI_API_KEY` secret before deployment. This document does not configure secrets or deploy the Function.
