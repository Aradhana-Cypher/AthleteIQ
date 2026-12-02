# AthleteIQ

AthleteIQ is a Flutter mobile and web application for sports-talent assessment, performance analysis, personalised training plans, progress tracking, and an AI Sports Coach.

## Included features

- Firebase email/password authentication and clearly labelled session-only Demo Mode.
- Self-timed Speed, Agility, Endurance, and Balance protocols plus a five-target touch Reaction test.
- Consistent 0–100 scoring, performance analysis, sport recommendations, and progress comparisons.
- Personalised seven-day training plans with a workout runner and persisted completion for signed-in users.
- Drill library and athlete profile management.
- AI Sports Coach with deterministic local coaching for demo/offline/setup states and an authenticated server-side Gemini proxy for live requests.

## Run and verify

```powershell
flutter pub get
flutter analyze
flutter test
flutter run -d chrome
flutter build web
```

To use live AI, provide the deployed HTTPS Cloud Function endpoint at build/run time:

```powershell
flutter run -d chrome --dart-define=GEMINI_PROXY_ENDPOINT=https://<region>-<project>.cloudfunctions.net/aiCoachProxy
```

Gemini API keys must remain server-side. The Flutter client never accepts or embeds a Gemini API key. See [cloud_functions_setup.md](cloud_functions_setup.md) for the request contract and Function verification commands.

## Cloud Functions

```powershell
cd functions
npm.cmd test
npm.cmd run lint
```

Deployment, Secret Manager configuration, Firebase security rules, and real-device/live-service testing are intentionally not performed by this repository.

## Assessment limitation

Only the Reaction assessment measures interaction timing directly. The other assessments are transparent manual stopwatch protocols; AthleteIQ does not currently perform camera or motion-sensor analysis.
