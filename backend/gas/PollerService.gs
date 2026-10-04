/**
 * DigiMapper License Engine - Poller & State Machine Service
 * Reads pending trial requests from Firestore, generates server-side approval tokens,
 * and dispatches admin notifications via Gmail with two-layer concurrency control.
 */

/**
 * Top-level entrypoint for Apps Script Time-Driven Triggers
 */
function checkPendingRequests() {
  return PollerService.checkPendingRequests();
}

/**
 * Top-level utility untuk mereset notifikasi permohonan existing dan mengirim ulang email
 */
function resendPendingNotification(targetRequestId) {
  return PollerService.resetAndResendRequest(targetRequestId);
}

const PollerService = {
  /**
   * Validasi integritas skema dokumen trial_request
   */
  validateRequestData: function(data) {
    if (!data) {
      return { isValid: false, reason: 'Dokumen kosong atau null' };
    }
    if (!data.requestId || typeof data.requestId !== 'string' || data.requestId.trim() === '') {
      return { isValid: false, reason: 'Missing or empty required field: requestId' };
    }
    if (!data.userId || typeof data.userId !== 'string' || data.userId.trim() === '') {
      return { isValid: false, reason: 'Missing or empty required field: userId' };
    }
    if (!data.contactEmail || typeof data.contactEmail !== 'string' || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(data.contactEmail.trim())) {
      return { isValid: false, reason: 'Invalid or missing required field: contactEmail' };
    }
    if (!data.customerName || typeof data.customerName !== 'string' || data.customerName.trim().length < 2) {
      return { isValid: false, reason: 'Missing or invalid required field: customerName' };
    }
    if (data.status !== 'PENDING_APPROVAL') {
      return { isValid: false, reason: `Status is not PENDING_APPROVAL (found: ${data.status})` };
    }

    return {
      isValid: true,
      data: {
        requestId: data.requestId.trim(),
        userId: data.userId.trim(),
        contactEmail: data.contactEmail.trim(),
        customerName: data.customerName.trim(),
        estateName: data.estateName ? data.estateName.trim() : '-',
        contactPerson: data.contactPerson ? data.contactPerson.trim() : '-',
        contactPhone: data.contactPhone ? data.contactPhone.trim() : '-',
        purpose: data.purpose ? data.purpose.trim() : '-',
        requestedDurationDays: data.requestedDurationDays || CONFIG.DEFAULT_TRIAL_DURATION_DAYS,
        requestedAt: data.requestedAt || new Date().toISOString(),
        deviceInfo: data.deviceInfo || { deviceModel: 'Unknown', osVersion: '-' },
        notificationStatus: data.notificationStatus || 'PENDING',
        notificationAttemptCount: data.notificationAttemptCount || 0,
        notificationTokenId: data.notificationTokenId || null
      }
    };
  },

  /**
   * Menghasilkan One-Time Opaque Approval Token (64-char SHA256 hex string)
   */
  generateApprovalToken: function(requestId) {
    const rawEntropy = Utilities.getUuid() + '_' +
                       Utilities.getUuid() + '_' +
                       Utilities.getUuid() + '_' +
                       new Date().getTime() + '_' +
                       requestId;

    const digest = Utilities.computeDigest(Utilities.DigestAlgorithm.SHA_256, rawEntropy);
    let hexString = '';
    for (let i = 0; i < digest.length; i++) {
      let byteVal = digest[i];
      if (byteVal < 0) byteVal += 256;
      let byteHex = byteVal.toString(16);
      if (byteHex.length === 1) byteHex = '0' + byteHex;
      hexString += byteHex;
    }
    return 'tok_' + hexString;
  },

  /**
   * Main Cron Routine: Mengecek request pending dengan Process Lock (LockService)
   */
  checkPendingRequests: function() {
    const lock = LockService.getScriptLock();
    if (!lock.tryLock(CONFIG.LOCK_TIMEOUT_MS)) {
      Logger.log('[PollerService] ⚠️ Another poller instance is active. Exiting gracefully.');
      return;
    }

    try {
      Logger.log('[PollerService] 🔍 Starting pending trial requests poll...');

      // Query semua dokumen dengan status PENDING_APPROVAL
      const rawDocs = FirestoreClient.runStructuredQuery('trial_requests', {
        where: {
          fieldFilter: {
            field: { fieldPath: 'status' },
            op: 'EQUAL',
            value: { stringValue: 'PENDING_APPROVAL' }
          }
        },
        limit: 10
      });

      if (!rawDocs || rawDocs.length === 0) {
        Logger.log('[PollerService] 0 pending requests found. Idle.');
        return;
      }

      Logger.log(`[PollerService] Found ${rawDocs.length} candidates in PENDING_APPROVAL status.`);

      for (let i = 0; i < rawDocs.length; i++) {
        const rawDoc = rawDocs[i];
        this.processSingleRequest(rawDoc);
      }

    } catch (e) {
      Logger.log(`[PollerService] ❌ Fatal error during polling cycle: ${e.message}`);
    } finally {
      lock.releaseLock();
      Logger.log('[PollerService] 🏁 Polling cycle finished and lock released.');
    }
  },

  /**
   * Memproses satu dokumen trial_request dengan transisi state machine yang aman
   */
  processSingleRequest: function(rawDoc) {
    const data = FirestoreClient.fromFirestoreDocument(rawDoc);
    if (!data) return;

    const docName = rawDoc.name;
    const docUpdateTime = rawDoc.updateTime;
    const currentStatus = data.notificationStatus || 'PENDING';
    const currentAttempts = data.notificationAttemptCount || 0;
    const nowIso = new Date().toISOString();

    // 1. Evaluasi apakah dokumen memerlukan proses pengiriman
    let isCandidate = false;

    if (currentStatus === 'PENDING') {
      isCandidate = true;
    } else if (currentStatus === 'FAILED' && currentAttempts < CONFIG.MAX_NOTIFICATION_ATTEMPTS) {
      isCandidate = true;
    } else if (currentStatus === 'SENDING') {
      // Stale recovery: cek jika sudah > 15 menit
      const lastAttemptMs = data.lastNotificationAttemptAt ? new Date(data.lastNotificationAttemptAt).getTime() : 0;
      const ageMs = Date.now() - lastAttemptMs;
      if (ageMs > 15 * 60 * 1000 && currentAttempts < CONFIG.MAX_NOTIFICATION_ATTEMPTS) {
        Logger.log(`[PollerService] ⚠️ Recovering stale SENDING request: ${data.requestId} (Age: ${Math.round(ageMs/60000)}m)`);
        isCandidate = true;
      }
    }

    if (!isCandidate) {
      return; // Sudah SENT, VALIDATION_FAILED, atau HARD_FAILED
    }

    Logger.log(`[PollerService] Processing request: ${data.requestId} (Status: ${currentStatus}, Attempt: ${currentAttempts})`);

    // 2. Validasi Data Skema
    const validation = this.validateRequestData(data);
    if (!validation.isValid) {
      Logger.log(`[PollerService] ❌ Validation failed for ${data.requestId}: ${validation.reason}`);
      this._updateStatusTerminal(docName, docUpdateTime, 'VALIDATION_FAILED', validation.reason);
      return;
    }

    // 3. Batas Maksimal Percobaan (Hard Failure Guard)
    if (currentAttempts >= CONFIG.MAX_NOTIFICATION_ATTEMPTS) {
      Logger.log(`[PollerService] ❌ Max attempts reached for ${data.requestId}`);
      this._updateStatusTerminal(docName, docUpdateTime, 'HARD_FAILED', `Max attempts reached (${CONFIG.MAX_NOTIFICATION_ATTEMPTS})`);
      return;
    }

    const validatedData = validation.data;

    // 4. Pastikan Approval Token tersedia di collection approval_tokens
    let tokenId = validatedData.notificationTokenId;
    if (!tokenId) {
      tokenId = this.generateApprovalToken(validatedData.requestId);
      validatedData.notificationTokenId = tokenId;
      const tokenDocPath = `projects/${CONFIG.PROJECT_ID}/databases/(default)/documents/approval_tokens/${tokenId}`;
      const expiresAtIso = new Date(Date.now() + CONFIG.TOKEN_TTL_HOURS * 3600 * 1000).toISOString();

      const tokenWrite = {
        update: {
          name: tokenDocPath,
          fields: FirestoreClient.toFirestoreFields({
            tokenId: tokenId,
            requestId: validatedData.requestId,
            userId: validatedData.userId,
            used: false,
            usedAt: null,
            createdAt: nowIso,
            expiresAt: expiresAtIso
          })
        },
        currentDocument: { exists: false }
      };

      const tokenCommit = FirestoreClient.commit([tokenWrite]);
      if (!tokenCommit.isSuccess) {
        Logger.log(`[PollerService] ❌ Failed to create approval token for ${validatedData.requestId}`);
        return;
      }
    }

    // 5. Transisi Atomik: PENDING/FAILED -> SENDING (dengan precondition updateTime)
    const newAttemptCount = currentAttempts + 1;
    const sendingWrite = {
      update: {
        name: docName,
        fields: {
          ...rawDoc.fields,
          notificationStatus: { stringValue: 'SENDING' },
          notificationTokenId: { stringValue: tokenId },
          notificationAttemptCount: { integerValue: newAttemptCount.toString() },
          lastNotificationAttemptAt: { timestampValue: nowIso }
        }
      },
      currentDocument: { updateTime: docUpdateTime }
    };

    const sendingCommit = FirestoreClient.commit([sendingWrite]);
    if (!sendingCommit.isSuccess) {
      Logger.log(`[PollerService] ⚠️ Precondition failed for ${validatedData.requestId} (Document modified concurrently). Skipping.`);
      return;
    }

    // 6. Eksekusi Pengiriman Email Notifikasi via GmailApp
    try {
      EmailService.sendAdminNotification(validatedData);
      Logger.log(`[PollerService] ✅ Email successfully sent for ${validatedData.requestId}. Updating to SENT.`);

      // Update State: SENDING -> SENT
      const sentWrite = {
        update: {
          name: docName,
          fields: {
            ...rawDoc.fields,
            notificationStatus: { stringValue: 'SENT' },
            notificationTokenId: { stringValue: tokenId },
            notificationAttemptCount: { integerValue: newAttemptCount.toString() },
            lastNotificationAttemptAt: { timestampValue: nowIso },
            notificationSentAt: { timestampValue: nowIso },
            lastNotificationError: { nullValue: null }
          }
        }
      };
      FirestoreClient.commit([sentWrite]);

    } catch (mailError) {
      Logger.log(`[PollerService] ❌ Gmail dispatch failed for ${validatedData.requestId}: ${mailError.message}`);

      // Update State: SENDING -> FAILED (Retryable)
      const failedStatus = newAttemptCount >= CONFIG.MAX_NOTIFICATION_ATTEMPTS ? 'HARD_FAILED' : 'FAILED';
      const failedWrite = {
        update: {
          name: docName,
          fields: {
            ...rawDoc.fields,
            notificationStatus: { stringValue: failedStatus },
            notificationTokenId: { stringValue: tokenId },
            notificationAttemptCount: { integerValue: newAttemptCount.toString() },
            lastNotificationAttemptAt: { timestampValue: nowIso },
            lastNotificationError: { stringValue: mailError.message || 'Unknown email error' }
          }
        }
      };
      FirestoreClient.commit([failedWrite]);
    }
  },

  /**
   * Helper internal untuk update status terminal tanpa retry (VALIDATION_FAILED / HARD_FAILED)
   */
  _updateStatusTerminal: function(docName, docUpdateTime, status, errorMsg) {
    const nowIso = new Date().toISOString();
    const write = {
      update: {
        name: docName,
        fields: {
          notificationStatus: { stringValue: status },
          lastNotificationError: { stringValue: errorMsg },
          lastNotificationAttemptAt: { timestampValue: nowIso }
        }
      }
    };
    if (docUpdateTime) {
      write.currentDocument = { updateTime: docUpdateTime };
    }
    FirestoreClient.commit([write]);
  },

  /**
   * Safe utility to reset notification state for existing PENDING_APPROVAL request and trigger resend
   */
  resetAndResendRequest: function(targetRequestId) {
    Logger.log('===============================================================');
    Logger.log('[PollerService] 🔄 Memulai Reset State Notifikasi Permohonan Existing...');
    Logger.log('===============================================================');

    // 1. Ambil dokumen
    let docs = [];
    if (targetRequestId && typeof targetRequestId === 'string' && targetRequestId.trim() !== '') {
      const doc = FirestoreClient.getDocument('trial_requests', targetRequestId.trim());
      if (doc) docs.push(doc);
    } else {
      docs = FirestoreClient.runStructuredQuery('trial_requests', {
        where: {
          fieldFilter: {
            field: { fieldPath: 'status' },
            op: 'EQUAL',
            value: { stringValue: 'PENDING_APPROVAL' }
          }
        },
        limit: 5
      });
    }

    if (!docs || docs.length === 0) {
      Logger.log('[PollerService] ❌ Tidak ditemukan dokumen trial_requests dengan status PENDING_APPROVAL.');
      return { success: false, reason: 'No pending requests found' };
    }

    const rawDoc = docs[0];
    const data = FirestoreClient.fromFirestoreDocument(rawDoc);
    const docName = rawDoc.name;
    const requestId = data.requestId;
    const userId = data.userId;
    const currentStatus = data.status;
    const currentNotificationStatus = data.notificationStatus;

    Logger.log('[PollerService] 📄 Dokumen Ditemukan:');
    Logger.log(`  - Request ID           : ${requestId}`);
    Logger.log(`  - User ID              : ${userId}`);
    Logger.log(`  - Customer Name        : ${data.customerName || '-'}`);
    Logger.log(`  - Status Utama         : ${currentStatus}`);
    Logger.log(`  - Status Notifikasi    : ${currentNotificationStatus}`);
    Logger.log(`  - Token Notifikasi Lama: ${data.notificationTokenId || 'null'}`);

    // 2. Reset notification fields (Pertahankan semua field identitas dan status utama)
    const resetWrite = {
      update: {
        name: docName,
        fields: {
          ...rawDoc.fields,
          notificationStatus: { stringValue: 'PENDING' },
          notificationTokenId: { nullValue: null },
          notificationAttemptCount: { integerValue: '0' },
          notificationSentAt: { nullValue: null },
          lastNotificationAttemptAt: { nullValue: null },
          lastNotificationError: { nullValue: null }
        }
      },
      currentDocument: { updateTime: rawDoc.updateTime }
    };

    const commitRes = FirestoreClient.commit([resetWrite]);
    if (!commitRes.isSuccess) {
      Logger.log(`[PollerService] ❌ Gagal mereset notifikasi untuk ${requestId}: ${commitRes.body}`);
      return { success: false, reason: commitRes.body };
    }

    Logger.log(`[PollerService] ✅ State notifikasi ${requestId} berhasil direset ke PENDING.`);

    // 3. Jalankan checkPendingRequests()
    Logger.log('[PollerService] 🚀 Menjalankan checkPendingRequests() untuk generate token baru & dispatch email...');
    this.checkPendingRequests();

    // 4. Verifikasi hasil akhir
    const updatedDoc = FirestoreClient.getDocument('trial_requests', requestId);
    const updatedData = FirestoreClient.fromFirestoreDocument(updatedDoc);

    Logger.log('===============================================================');
    Logger.log('[PollerService] 📊 HASIL AKHIR:');
    Logger.log(`  - Request ID           : ${updatedData.requestId}`);
    Logger.log(`  - Status Utama         : ${updatedData.status}`);
    Logger.log(`  - Status Notifikasi    : ${updatedData.notificationStatus}`);
    Logger.log(`  - Token Notifikasi Baru: ${updatedData.notificationTokenId}`);
    Logger.log('===============================================================');

    return {
      success: true,
      requestId: updatedData.requestId,
      status: updatedData.status,
      notificationStatus: updatedData.notificationStatus,
      notificationTokenId: updatedData.notificationTokenId
    };
  }
};
