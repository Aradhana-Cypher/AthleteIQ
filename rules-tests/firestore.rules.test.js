/**
 * AthleteIQ Firestore Security Rules Tests
 *
 * Tests run against the local Firestore emulator via @firebase/rules-unit-testing.
 * No production Firebase resources are accessed.
 *
 * Coverage:
 *  - Unauthenticated access (denied for all paths)
 *  - Authenticated owner access (allowed for own paths)
 *  - Cross-user access (denied for all paths)
 *  - All subcollections: assessments, trainingPlans, aiConversations
 *  - Unknown root-level collections (denied)
 *  - Unknown subcollections under own user (denied)
 */

const {
  initializeTestEnvironment,
  assertFails,
  assertSucceeds,
} = require('@firebase/rules-unit-testing');
const fs = require('fs');
const path = require('path');

const PROJECT_ID = 'demo-athleteiq';
const RULES_PATH = path.resolve(__dirname, '..', 'firestore.rules');

// ── Helpers ──────────────────────────────────────────────────────────────────

function pass(label) {
  console.log(`  ✅  PASS  ${label}`);
}

function fail(label, err) {
  console.error(`  ❌  FAIL  ${label}`);
  console.error(`           ${err && err.message ? err.message : err}`);
}

// Run a single test case. Returns true on pass, false on fail.
async function runCase(label, fn) {
  try {
    await fn();
    pass(label);
    return true;
  } catch (err) {
    fail(label, err);
    return false;
  }
}

// ── Main ─────────────────────────────────────────────────────────────────────

async function main() {
  console.log('\n═══════════════════════════════════════════════════════════');
  console.log('  AthleteIQ — Firestore Security Rules Test Suite');
  console.log('═══════════════════════════════════════════════════════════\n');

  // Load rules from file
  let rules;
  try {
    rules = fs.readFileSync(RULES_PATH, 'utf8');
  } catch (e) {
    console.error(`ERROR: Could not read rules file at ${RULES_PATH}`);
    console.error(e.message);
    process.exit(1);
  }

  // Initialise emulator-backed test environment
  const testEnv = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: {
      rules,
      host: '127.0.0.1',
      port: 8080,
    },
  });

  const USER_A = 'user-alice-uid-001';
  const USER_B = 'user-bob-uid-002';

  let passed = 0;
  let failed = 0;

  function record(result) {
    if (result) passed++;
    else failed++;
  }

  // ── 1. Unauthenticated access ─────────────────────────────────────────────
  console.log('── 1. Unauthenticated access ──');
  {
    // Call .firestore() once and reuse — calling it multiple times on the same
    // context causes "settings can no longer be changed" in the Firestore SDK.
    const unauthed = testEnv.unauthenticatedContext();
    const db = unauthed.firestore();

    record(await runCase(
      'Unauthenticated read of users/{uid} → denied',
      () => assertFails(db.collection('users').doc(USER_A).get()),
    ));

    record(await runCase(
      'Unauthenticated write to users/{uid} → denied',
      () => assertFails(db.collection('users').doc(USER_A).set({ name: 'Eve' })),
    ));

    record(await runCase(
      'Unauthenticated read of users/{uid}/assessments/{id} → denied',
      () => assertFails(
        db.collection('users').doc(USER_A)
          .collection('assessments').doc('assess-1').get(),
      ),
    ));

    record(await runCase(
      'Unauthenticated read of unknown root collection → denied',
      () => assertFails(db.collection('unknownCollection').doc('doc1').get()),
    ));
  }

  // ── 2. Authenticated owner access ─────────────────────────────────────────
  console.log('\n── 2. Authenticated owner access ──');
  {
    const aliceCtx = testEnv.authenticatedContext(USER_A);
    const db = aliceCtx.firestore();

    record(await runCase(
      'Owner reads own users/{uid} → allowed',
      () => assertSucceeds(db.collection('users').doc(USER_A).get()),
    ));

    record(await runCase(
      'Owner writes own users/{uid} → allowed',
      () => assertSucceeds(db.collection('users').doc(USER_A).set({ name: 'Alice' })),
    ));

    record(await runCase(
      'Owner reads own users/{uid}/assessments/{id} → allowed',
      () => assertSucceeds(
        db.collection('users').doc(USER_A).collection('assessments').doc('a1').get(),
      ),
    ));

    record(await runCase(
      'Owner writes own users/{uid}/assessments/{id} → allowed',
      () => assertSucceeds(
        db.collection('users').doc(USER_A).collection('assessments').doc('a1')
          .set({ sport: 'football', score: 85 }),
      ),
    ));

    record(await runCase(
      'Owner reads own users/{uid}/trainingPlans/{id} → allowed',
      () => assertSucceeds(
        db.collection('users').doc(USER_A).collection('trainingPlans').doc('plan1').get(),
      ),
    ));

    record(await runCase(
      'Owner writes own users/{uid}/trainingPlans/{id} → allowed',
      () => assertSucceeds(
        db.collection('users').doc(USER_A).collection('trainingPlans').doc('plan1')
          .set({ days: 7 }),
      ),
    ));

    record(await runCase(
      'Owner reads own users/{uid}/aiConversations/{id} → allowed',
      () => assertSucceeds(
        db.collection('users').doc(USER_A).collection('aiConversations').doc('msg1').get(),
      ),
    ));

    record(await runCase(
      'Owner writes own users/{uid}/aiConversations/{id} → allowed',
      () => assertSucceeds(
        db.collection('users').doc(USER_A).collection('aiConversations').doc('msg1')
          .set({ role: 'user', text: 'hello' }),
      ),
    ));
  }

  // ── 3. Cross-user access ───────────────────────────────────────────────────
  console.log('\n── 3. Cross-user access (Bob tries to access Alice\'s data) ──');
  {
    const bobCtx = testEnv.authenticatedContext(USER_B);
    const db = bobCtx.firestore();

    record(await runCase(
      'Cross-user read of users/{uid} → denied',
      () => assertFails(db.collection('users').doc(USER_A).get()),
    ));

    record(await runCase(
      'Cross-user write to users/{uid} → denied',
      () => assertFails(db.collection('users').doc(USER_A).set({ name: 'Hacker' })),
    ));

    record(await runCase(
      'Cross-user read of users/{uid}/assessments/{id} → denied',
      () => assertFails(
        db.collection('users').doc(USER_A).collection('assessments').doc('a1').get(),
      ),
    ));

    record(await runCase(
      'Cross-user write to users/{uid}/assessments/{id} → denied',
      () => assertFails(
        db.collection('users').doc(USER_A).collection('assessments').doc('a1')
          .set({ score: 100 }),
      ),
    ));

    record(await runCase(
      'Cross-user read of users/{uid}/trainingPlans/{id} → denied',
      () => assertFails(
        db.collection('users').doc(USER_A).collection('trainingPlans').doc('plan1').get(),
      ),
    ));

    record(await runCase(
      'Cross-user write to users/{uid}/trainingPlans/{id} → denied',
      () => assertFails(
        db.collection('users').doc(USER_A).collection('trainingPlans').doc('plan1')
          .set({ days: 3 }),
      ),
    ));

    record(await runCase(
      'Cross-user read of users/{uid}/aiConversations/{id} → denied',
      () => assertFails(
        db.collection('users').doc(USER_A).collection('aiConversations').doc('msg1').get(),
      ),
    ));

    record(await runCase(
      'Cross-user write to users/{uid}/aiConversations/{id} → denied',
      () => assertFails(
        db.collection('users').doc(USER_A).collection('aiConversations').doc('msg1')
          .set({ role: 'attacker' }),
      ),
    ));
  }

  // ── 4. Unknown collection paths ────────────────────────────────────────────
  console.log('\n── 4. Unknown collection paths ──');
  {
    const aliceCtx = testEnv.authenticatedContext(USER_A);
    const db = aliceCtx.firestore();

    record(await runCase(
      'Read unknown root-level collection → denied',
      () => assertFails(db.collection('unknownCollection').doc('doc1').get()),
    ));

    record(await runCase(
      'Write to unknown root-level collection → denied',
      () => assertFails(db.collection('unknownCollection').doc('doc1').set({ x: 1 })),
    ));

    record(await runCase(
      'Read unknown subcollection under own user → denied',
      () => assertFails(
        db.collection('users').doc(USER_A).collection('unknownSub').doc('doc1').get(),
      ),
    ));

    record(await runCase(
      'Write to unknown subcollection under own user → denied',
      () => assertFails(
        db.collection('users').doc(USER_A).collection('unknownSub').doc('doc1')
          .set({ x: 1 }),
      ),
    ));
  }

  // ── Summary ───────────────────────────────────────────────────────────────
  console.log('\n═══════════════════════════════════════════════════════════');
  console.log(`  Results: ${passed} passed, ${failed} failed`);
  console.log('═══════════════════════════════════════════════════════════\n');

  await testEnv.cleanup();

  if (failed > 0) {
    process.exit(1);
  }
}

main().catch((err) => {
  console.error('\nFATAL ERROR running tests:', err);
  process.exit(1);
});
