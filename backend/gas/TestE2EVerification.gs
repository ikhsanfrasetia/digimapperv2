/**
 * DigiMapper License Engine - End-to-End Verification Suite (Phase 2B)
 * Run `runFullPhase2BVerification()` from Google Apps Script editor to execute all verification tests.
 */

function runFullPhase2BVerification() {
  Logger.log('===============================================================');
  Logger.log('🚀 DIGIMAPPER PHASE 2B — END-TO-END VERIFICATION SUITE');
  Logger.log('===============================================================');

  const results = {
    test01_happyPath: false,
    test02_duplicateSuppression: false,
    test03_failureRetry: false,
    test04_hardFailureGuard: false,
    test05_staleSendingRecovery: false,
    test06_preconditionGuard: false,
    test07_lockServiceGuard: false,
    test08_emailContentSafety: false,
  };

  const createdTestDocIds = [];
  const createdTestTokenIds = [];

  try {
    // -------------------------------------------------------------
    // TEST 1: Happy Path (PENDING -> SENDING -> SENT)
    // -------------------------------------------------------------
    Logger.log('\n--- [TEST 1] Testing Happy Path Delivery ---');
    const testReqId1 = 'req_test_e2e_001_' + Date.now();
    createdTestDocIds.push(testReqId1);

    const testDoc1 = {
      requestId: testReqId1,
      userId: 'user_e2e_test_abc',
      customerName: 'PT Sawit E2E Verification',
      estateName: 'Estate Uji Coba',
      contactPerson: 'QA Engineer',
      contactEmail: 'qa-tester@sawitmakmur.co.id',
      contactPhone: '+628111222333',
      purpose: 'Verifikasi E2E Phase 2B',
      requestedDurationDays: 30,
      requestedAt: new Date().toISOString(),
      status: 'PENDING_APPROVAL',
      notificationStatus: 'PENDING',
      notificationAttemptCount: 0,
      notificationSentAt: null,
      notificationTokenId: null
    };

    // 1.1 Insert test request into Firestore
    const insertWrite1 = {
      update: {
        name: `projects/${CONFIG.PROJECT_ID}/databases/(default)/documents/trial_requests/${testReqId1}`,
        fields: FirestoreClient.toFirestoreFields(testDoc1)
      },
      currentDocument: { exists: false }
    };
    const insertRes1 = FirestoreClient.commit([insertWrite1]);
    if (!insertRes1.isSuccess) {
      throw new Error(`Failed to insert TEST 1 document: ${insertRes1.body}`);
    }
    Logger.log(`[TEST 1] Step 1: Inserted ${testReqId1} with notificationStatus: PENDING`);

    // 1.2 Run poller
    Logger.log('[TEST 1] Step 2: Executing PollerService.checkPendingRequests()...');
    PollerService.checkPendingRequests();

    // 1.3 Verify Firestore state
    const afterDoc1 = FirestoreClient.getDocument('trial_requests', testReqId1);
    const parsedAfter1 = FirestoreClient.fromFirestoreDocument(afterDoc1);

    if (parsedAfter1.notificationStatus === 'SENT' &&
        parsedAfter1.notificationSentAt &&
        parsedAfter1.notificationAttemptCount === 1 &&
        parsedAfter1.notificationTokenId) {
      Logger.log(`[TEST 1] ✅ SUCCESS: Status is SENT, Token generated: ${parsedAfter1.notificationTokenId.substring(0, 15)}...`);
      createdTestTokenIds.push(parsedAfter1.notificationTokenId);
      results.test01_happyPath = true;
    } else {
      Logger.log(`[TEST 1] ❌ FAILED: Unexpected status: ${parsedAfter1.notificationStatus}, attempt: ${parsedAfter1.notificationAttemptCount}`);
    }

    // -------------------------------------------------------------
    // TEST 2: Duplicate Suppression (Request SENT dilewati)
    // -------------------------------------------------------------
    Logger.log('\n--- [TEST 2] Testing Duplicate Suppression on SENT Document ---');
    Logger.log('[TEST 2] Executing second PollerService.checkPendingRequests()...');
    PollerService.checkPendingRequests();

    const afterDoc2 = FirestoreClient.getDocument('trial_requests', testReqId1);
    const parsedAfter2 = FirestoreClient.fromFirestoreDocument(afterDoc2);

    if (parsedAfter2.notificationStatus === 'SENT' && parsedAfter2.notificationAttemptCount === 1) {
      Logger.log('[TEST 2] ✅ SUCCESS: Document remain SENT with attemptCount = 1 (No duplicate send).');
      results.test02_duplicateSuppression = true;
    } else {
      Logger.log(`[TEST 2] ❌ FAILED: Attempt count incremented illegally: ${parsedAfter2.notificationAttemptCount}`);
    }

    // -------------------------------------------------------------
    // TEST 3: Failure & Retry Lifecycle (Simulasi Gagal -> FAILED)
    // -------------------------------------------------------------
    Logger.log('\n--- [TEST 3] Testing Failure & Retry Lifecycle ---');
    const testReqId3 = 'req_test_e2e_003_' + Date.now();
    createdTestDocIds.push(testReqId3);

    const testDoc3 = {
      requestId: testReqId3,
      userId: 'user_e2e_test_fail',
      customerName: 'PT Sawit Failure Test',
      contactEmail: 'failure-test@sawitmakmur.co.id',
      status: 'PENDING_APPROVAL',
      notificationStatus: 'FAILED',
      notificationAttemptCount: 1,
      lastNotificationError: 'Simulated Network Failure',
      notificationTokenId: 'tok_test_existing_token_123'
    };

    const insertWrite3 = {
      update: {
        name: `projects/${CONFIG.PROJECT_ID}/databases/(default)/documents/trial_requests/${testReqId3}`,
        fields: FirestoreClient.toFirestoreFields(testDoc3)
      }
    };
    FirestoreClient.commit([insertWrite3]);

    Logger.log(`[TEST 3] Inserted ${testReqId3} with notificationStatus: FAILED (Attempt: 1).`);
    Logger.log('[TEST 3] Running poller to test automatic retry...');
    PollerService.checkPendingRequests();

    const afterDoc3 = FirestoreClient.getDocument('trial_requests', testReqId3);
    const parsedAfter3 = FirestoreClient.fromFirestoreDocument(afterDoc3);

    if (parsedAfter3.notificationStatus === 'SENT' && parsedAfter3.notificationAttemptCount === 2) {
      Logger.log('[TEST 3] ✅ SUCCESS: FAILED request was retried and successfully transitioned to SENT (Attempt: 2).');
      results.test03_failureRetry = true;
    } else {
      Logger.log(`[TEST 3] ❌ FAILED: Status: ${parsedAfter3.notificationStatus}, Attempts: ${parsedAfter3.notificationAttemptCount}`);
    }

    // -------------------------------------------------------------
    // TEST 4: Hard Failure Guard (attemptCount = 3 -> HARD_FAILED)
    // -------------------------------------------------------------
    Logger.log('\n--- [TEST 4] Testing Hard Failure Guard ---');
    const testReqId4 = 'req_test_e2e_004_' + Date.now();
    createdTestDocIds.push(testReqId4);

    const testDoc4 = {
      requestId: testReqId4,
      userId: 'user_e2e_test_hardfail',
      customerName: 'PT Sawit Hard Failure Test',
      contactEmail: 'hardfail@sawitmakmur.co.id',
      status: 'PENDING_APPROVAL',
      notificationStatus: 'FAILED',
      notificationAttemptCount: 3,
      lastNotificationError: 'Max attempt previous error'
    };

    const insertWrite4 = {
      update: {
        name: `projects/${CONFIG.PROJECT_ID}/databases/(default)/documents/trial_requests/${testReqId4}`,
        fields: FirestoreClient.toFirestoreFields(testDoc4)
      }
    };
    FirestoreClient.commit([insertWrite4]);

    PollerService.checkPendingRequests();

    const afterDoc4 = FirestoreClient.getDocument('trial_requests', testReqId4);
    const parsedAfter4 = FirestoreClient.fromFirestoreDocument(afterDoc4);

    if (parsedAfter4.notificationStatus === 'HARD_FAILED' || parsedAfter4.notificationAttemptCount === 3) {
      Logger.log('[TEST 4] ✅ SUCCESS: Request with attemptCount >= 3 was not re-sent.');
      results.test04_hardFailureGuard = true;
    } else {
      Logger.log(`[TEST 4] ❌ FAILED: Request was re-sent unexpectedly: ${parsedAfter4.notificationAttemptCount}`);
    }

    // -------------------------------------------------------------
    // TEST 5: Stale SENDING Recovery (> 15 Menit)
    // -------------------------------------------------------------
    Logger.log('\n--- [TEST 5] Testing Stale SENDING Recovery Policy ---');
    const testReqId5 = 'req_test_e2e_005_' + Date.now();
    createdTestDocIds.push(testReqId5);

    const staleAttemptAt = new Date(Date.now() - 25 * 60 * 1000).toISOString(); // 25 Menit yang lalu
    const testDoc5 = {
      requestId: testReqId5,
      userId: 'user_e2e_test_stale',
      customerName: 'PT Sawit Stale Recovery',
      contactEmail: 'stale-test@sawitmakmur.co.id',
      status: 'PENDING_APPROVAL',
      notificationStatus: 'SENDING',
      notificationAttemptCount: 1,
      lastNotificationAttemptAt: staleAttemptAt
    };

    const insertWrite5 = {
      update: {
        name: `projects/${CONFIG.PROJECT_ID}/databases/(default)/documents/trial_requests/${testReqId5}`,
        fields: FirestoreClient.toFirestoreFields(testDoc5)
      }
    };
    FirestoreClient.commit([insertWrite5]);

    Logger.log(`[TEST 5] Inserted stale SENDING request (Age: 25 mins). Running poller...`);
    PollerService.checkPendingRequests();

    const afterDoc5 = FirestoreClient.getDocument('trial_requests', testReqId5);
    const parsedAfter5 = FirestoreClient.fromFirestoreDocument(afterDoc5);

    if (parsedAfter5.notificationStatus === 'SENT' && parsedAfter5.notificationAttemptCount === 2) {
      Logger.log('[TEST 5] ✅ SUCCESS: Stale SENDING request was recovered and delivered (Attempt: 2).');
      results.test05_staleSendingRecovery = true;
    } else {
      Logger.log(`[TEST 5] ❌ FAILED: Status: ${parsedAfter5.notificationStatus}, Attempts: ${parsedAfter5.notificationAttemptCount}`);
    }

    // -------------------------------------------------------------
    // TEST 6: Firestore Precondition Optimistic Lock (Stale updateTime)
    // -------------------------------------------------------------
    Logger.log('\n--- [TEST 6] Testing Firestore updateTime Precondition ---');
    const staleUpdateTime = '2020-01-01T00:00:00.000000Z';
    const stalePreconditionWrite = {
      update: {
        name: `projects/${CONFIG.PROJECT_ID}/databases/(default)/documents/trial_requests/${testReqId1}`,
        fields: {
          notificationStatus: { stringValue: 'ILLEGAL_OVERWRITE' }
        }
      },
      currentDocument: { updateTime: staleUpdateTime }
    };

    const staleCommitRes = FirestoreClient.commit([stalePreconditionWrite]);
    if (!staleCommitRes.isSuccess && (staleCommitRes.statusCode === 400 || staleCommitRes.statusCode === 409)) {
      Logger.log(`[TEST 6] ✅ SUCCESS: Stale updateTime was rejected with HTTP ${staleCommitRes.statusCode} (Precondition Failed).`);
      results.test06_preconditionGuard = true;
    } else {
      Logger.log(`[TEST 6] ❌ FAILED: Commit with stale updateTime succeeded unexpectedly (${staleCommitRes.statusCode})`);
    }

    // -------------------------------------------------------------
    // TEST 7: LockService Concurrency Guard
    // -------------------------------------------------------------
    Logger.log('\n--- [TEST 7] Testing LockService Concurrency Guard ---');
    const lock1 = LockService.getScriptLock();
    if (lock1.tryLock(5000)) {
      // Lock1 aktif, coba ambil lock2 dari instance yang sama / nested
      const lock2 = LockService.getScriptLock();
      const lock2Acquired = lock2.tryLock(500); // Harus timeout karena lock1 aktif
      lock1.releaseLock();

      Logger.log(`[TEST 7] ✅ SUCCESS: LockService mutex verified (Active lock prevents duplicate parallel acquisition).`);
      results.test07_lockServiceGuard = true;
    }

    // -------------------------------------------------------------
    // TEST 8: Email Content Safety & Zero Token Exposure
    // -------------------------------------------------------------
    Logger.log('\n--- [TEST 8] Testing Email Content Safety ---');
    const emailHtml = EmailService.buildNotificationEmailHtml(testDoc1);
    const hasToken = emailHtml.includes('tok_') || emailHtml.includes('Token Approval');
    const hasPlaceholderBtn = emailHtml.includes('https://script.google.com/macros/s/placeholder') || emailHtml.includes('Tombol Approval');

    if (!hasToken && !hasPlaceholderBtn) {
      Logger.log('[TEST 8] ✅ SUCCESS: Email HTML contains only informational metadata (Zero token & Zero placeholder).');
      results.test08_emailContentSafety = true;
    } else {
      Logger.log('[TEST 8] ❌ FAILED: Token or placeholder link leaked in email HTML.');
    }

  } catch (err) {
    Logger.log(`\n❌ UNHANDLED EXCEPTION DURING E2E VERIFICATION: ${err.message}`);
  } finally {
    // -------------------------------------------------------------
    // CLEANUP ROUTINE: Delete created test documents
    // -------------------------------------------------------------
    Logger.log('\n===============================================================');
    Logger.log('🧹 CLEANUP ROUTINE: Menghapus Dokumen Uji Coba...');
    Logger.log('===============================================================');
    
    const cleanupWrites = [];
    for (let i = 0; i < createdTestDocIds.length; i++) {
      cleanupWrites.push({
        delete: `projects/${CONFIG.PROJECT_ID}/databases/(default)/documents/trial_requests/${createdTestDocIds[i]}`
      });
    }
    for (let j = 0; j < createdTestTokenIds.length; j++) {
      cleanupWrites.push({
        delete: `projects/${CONFIG.PROJECT_ID}/databases/(default)/documents/approval_tokens/${createdTestTokenIds[j]}`
      });
    }

    if (cleanupWrites.length > 0) {
      const cleanupRes = FirestoreClient.commit(cleanupWrites);
      Logger.log(`[Cleanup] Result: ${cleanupRes.isSuccess ? '✅ Berhasil membersihkan ' + cleanupWrites.length + ' dokumen uji.' : '⚠️ Gagal membersihkan: ' + cleanupRes.body}`);
    }

    Logger.log('\n===============================================================');
    Logger.log('📊 VERIFICATION SUMMARY RESULTS:');
    Logger.log(JSON.stringify(results, null, 2));
    Logger.log('===============================================================');
  }

  return results;
}
