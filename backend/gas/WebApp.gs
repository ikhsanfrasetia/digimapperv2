/**
 * DigiMapper License Engine - Admin Review & Provisioning Web App (Phase 2C)
 * Handles token consumption, HMAC-SHA256 signed review nonces, timing-hardened passkey authentication,
 * customer binding, license provisioning, device registration, and atomic Firestore batch commits.
 */

function doGet(e) {
  return WebApp.handleGet(e);
}

function doPost(e) {
  return WebApp.handlePost(e);
}

/**
 * Top-level RPC Bridge for HTML Service (google.script.run)
 */
function processReviewAction(payload) {
  const result = WebApp.handlePost({
    postData: {
      contents: typeof payload === 'string' ? payload : JSON.stringify(payload)
    }
  });
  if (result && typeof result.getContent === 'function') {
    try {
      return JSON.parse(result.getContent());
    } catch (e) {
      return { success: false, error: result.getContent() };
    }
  }
  return result;
}

const WebApp = {
  /**
   * Konversi Byte[] ke representasi Hex string
   */
  bytesToHex: function(bytes) {
    let hex = '';
    for (let i = 0; i < bytes.length; i++) {
      let b = bytes[i];
      if (b < 0) b += 256;
      let h = b.toString(16);
      if (h.length === 1) h = '0' + h;
      hex += h;
    }
    return hex;
  },

  /**
   * Menghasilkan SHA-256 Hex string untuk token fingerprint audit log
   */
  sha256Hex: function(str) {
    const digest = Utilities.computeDigest(Utilities.DigestAlgorithm.SHA_256, str);
    return this.bytesToHex(digest);
  },

  /**
   * Menghasilkan Time-Bound Signed Review Nonce (HMAC-SHA256)
   * Format: timestamp.signatureHex
   */
  generateReviewNonce: function(tokenId, requestId) {
    const timestamp = Date.now();
    const message = `${tokenId}_${requestId}_${timestamp}`;
    const secret = getScriptProp('REVIEW_NONCE_SECRET');
    const signatureBytes = Utilities.computeHmacSha256Signature(message, secret);
    const signatureHex = this.bytesToHex(signatureBytes);
    return `${timestamp}.${signatureHex}`;
  },

  /**
   * Memverifikasi keabsahan Time-Bound Signed Review Nonce
   */
  verifyReviewNonce: function(nonceStr, tokenId, requestId) {
    if (!nonceStr || typeof nonceStr !== 'string' || !nonceStr.includes('.')) {
      return { isValid: false, reason: 'Format nonce tidak valid' };
    }

    const parts = nonceStr.split('.');
    if (parts.length !== 2) {
      return { isValid: false, reason: 'Struktur segmen nonce tidak valid' };
    }

    const timestamp = parseInt(parts[0], 10);
    const providedSig = parts[1];
    if (isNaN(timestamp)) {
      return { isValid: false, reason: 'Timestamp nonce tidak valid' };
    }

    const now = Date.now();
    const ttlMs = (CONFIG.NONCE_TTL_MINUTES || 30) * 60 * 1000;

    // Cek kadaluarsa nonce
    if (now - timestamp > ttlMs) {
      return { isValid: false, reason: 'Review nonce telah kadaluarsa (melebihi 30 menit)' };
    }

    // Cek timestamp masa depan (toleransi 60 detik skew)
    if (timestamp > now + 60 * 1000) {
      return { isValid: false, reason: 'Timestamp nonce berada di masa depan' };
    }

    let secret;
    try {
      secret = getScriptProp('REVIEW_NONCE_SECRET');
    } catch (e) {
      return { isValid: false, reason: 'Script property REVIEW_NONCE_SECRET belum dikonfigurasi' };
    }

    const message = `${tokenId}_${requestId}_${timestamp}`;
    const expectedSigBytes = Utilities.computeHmacSha256Signature(message, secret);
    const expectedSig = this.bytesToHex(expectedSigBytes);

    if (providedSig.length !== expectedSig.length) {
      return { isValid: false, reason: 'Panjang tanda tangan nonce tidak sesuai' };
    }

    // Timing-hardened XOR comparison
    let diff = 0;
    for (let i = 0; i < expectedSig.length; i++) {
      diff |= (providedSig.charCodeAt(i) ^ expectedSig.charCodeAt(i));
    }

    if (diff !== 0) {
      return { isValid: false, reason: 'Tanda tangan kriptografis nonce tidak valid' };
    }

    return { isValid: true, timestamp: timestamp };
  },

  /**
   * Verifikasi timing-hardened fixed-length SHA-256 untuk Admin Passkey
   * Melacak failedPasskeyAttempts dan mengunci token jika mencapai batas
   */
  verifyAdminPasskey: function(passkey, tokenId, rawTokenDoc) {
    let adminPasskey;
    try {
      adminPasskey = getScriptProp('ADMIN_PASSKEY');
    } catch (e) {
      throw new Error('Script property ADMIN_PASSKEY belum dikonfigurasi.');
    }

    const inputDigest = Utilities.computeDigest(Utilities.DigestAlgorithm.SHA_256, passkey || '');
    const secretDigest = Utilities.computeDigest(Utilities.DigestAlgorithm.SHA_256, adminPasskey);

    let diff = 0;
    for (let i = 0; i < 32; i++) {
      diff |= (inputDigest[i] ^ secretDigest[i]);
    }

    const isMatch = (diff === 0);

    if (isMatch) {
      return { isValid: true };
    }

    // Penanganan kegagalan passkey
    const tokenData = FirestoreClient.fromFirestoreDocument(rawTokenDoc);
    const currentFailures = (tokenData && tokenData.failedPasskeyAttempts) || 0;
    const newFailures = currentFailures + 1;
    const maxFailures = CONFIG.MAX_PASSKEY_FAILURES || 5;
    const isLocked = newFailures >= maxFailures;
    const nowIso = new Date().toISOString();

    const fieldsToUpdate = {
      ...rawTokenDoc.fields,
      failedPasskeyAttempts: { integerValue: newFailures.toString() },
      lastFailedAttemptAt: { timestampValue: nowIso }
    };

    if (isLocked) {
      fieldsToUpdate.status = { stringValue: 'LOCKED' };
      fieldsToUpdate.used = { booleanValue: true };
      fieldsToUpdate.lockedAt = { timestampValue: nowIso };
    }

    const write = {
      update: {
        name: rawTokenDoc.name,
        fields: fieldsToUpdate
      },
      currentDocument: { updateTime: rawTokenDoc.updateTime }
    };

    FirestoreClient.commit([write]);

    return {
      isValid: false,
      isLocked: isLocked,
      failureCount: newFailures,
      reason: isLocked ? 'Token terkunci permanen karena 5x percobaan passkey gagal.' : `Admin Passkey salah. (Percobaan ${newFailures}/${maxFailures})`
    };
  },

  /**
   * Format License Key: DM-TR-XXXX-XXXX-XXXX
   */
  generateLicenseKey: function() {
    const rawUuid = Utilities.getUuid().replace(/-/g, '').toUpperCase();
    const p1 = rawUuid.substring(0, 4);
    const p2 = rawUuid.substring(4, 8);
    const p3 = rawUuid.substring(8, 12);
    return `DM-TR-${p1}-${p2}-${p3}`;
  },

  /**
   * Handler GET: Pure Read-Only
   */
  handleGet: function(e) {
    try {
      const tokenId = (e && e.parameter && (e.parameter.token || e.parameter.t)) || '';
      
      if (!tokenId || !/^tok_[a-f0-9]{64}$/.test(tokenId)) {
        return this.renderErrorPage(
          'Token Tidak Valid',
          'Token persetujuan yang diberikan tidak valid atau tidak lengkap.',
          'Pastikan Anda menggunakan tautan utuh yang tercantum pada email notifikasi admin.'
        );
      }

      // Ambil dokumen approval_token dari Firestore
      const rawTokenDoc = FirestoreClient.getDocument('approval_tokens', tokenId);
      if (!rawTokenDoc) {
        return this.renderErrorPage(
          'Token Tidak Ditemukan',
          'Dokumen token tidak ditemukan pada database server.',
          'Token mungkin telah dihapus atau kadaluarsa.'
        );
      }

      const tokenData = FirestoreClient.fromFirestoreDocument(rawTokenDoc);

      if (tokenData.status === 'LOCKED') {
        return this.renderErrorPage(
          'Token Terkunci',
          'Token ini telah dikunci karena melebihi batas percobaan passkey admin yang diizinkan.',
          `Waktu penguncian: ${tokenData.lockedAt || '-'}`
        );
      }

      if (tokenData.used === true) {
        return this.renderErrorPage(
          'Token Sudah Digunakan',
          'Permohonan untuk token ini telah selesai diproses sebelumnya.',
          `Status tindakan: ${tokenData.action || 'COMPLETED'} pada ${tokenData.usedAt || '-'}`
        );
      }

      if (tokenData.expiresAt && new Date(tokenData.expiresAt).getTime() < Date.now()) {
        return this.renderErrorPage(
          'Token Kadaluarsa',
          'Masa berlaku token persetujuan ini telah berakhir.',
          `Batas waktu berlaku: ${tokenData.expiresAt}`
        );
      }

      // Ambil data trial_request terkait
      const rawRequestDoc = FirestoreClient.getDocument('trial_requests', tokenData.requestId);
      if (!rawRequestDoc) {
        return this.renderErrorPage(
          'Permohonan Tidak Ditemukan',
          `Dokumen permohonan trial dengan ID ${tokenData.requestId} tidak ditemukan.`,
          ''
        );
      }

      const requestData = FirestoreClient.fromFirestoreDocument(rawRequestDoc);
      if (requestData.status !== 'PENDING_APPROVAL') {
        return this.renderErrorPage(
          'Permohonan Telah Diproses',
          `Permohonan ini telah berstatus ${requestData.status}.`,
          `Status saat ini: ${requestData.status}`
        );
      }

      // Generate stateless time-bound review nonce
      const nonce = this.generateReviewNonce(tokenId, requestData.requestId);

      // Render ReviewPage template
      const template = HtmlService.createTemplateFromFile('ReviewPage');
      template.token = EmailService.escapeHtml(tokenId);
      template.nonce = EmailService.escapeHtml(nonce);
      template.requestId = EmailService.escapeHtml(requestData.requestId);
      template.customerName = EmailService.escapeHtml(requestData.customerName || 'N/A');
      template.estateName = EmailService.escapeHtml(requestData.estateName || '-');
      template.contactPerson = EmailService.escapeHtml(requestData.contactPerson || '-');
      template.contactEmail = EmailService.escapeHtml(requestData.contactEmail || 'N/A');
      template.contactPhone = EmailService.escapeHtml(requestData.contactPhone || '-');
      template.purpose = EmailService.escapeHtml(requestData.purpose || '-');
      template.requestedDuration = EmailService.escapeHtml(String(requestData.requestedDurationDays || 30));
      template.requestedAt = EmailService.escapeHtml(requestData.requestedAt || '-');

      const dev = requestData.deviceInfo || {};
      template.deviceModel = EmailService.escapeHtml(dev.deviceModel || 'Unknown Device');
      template.osVersion = EmailService.escapeHtml(dev.osVersion || '-');
      template.appVersion = EmailService.escapeHtml(dev.appVersion || '1.0.0+1');

      const output = template.evaluate();
      output.setTitle('DigiMapper — Admin Review Portal');
      output.setXFrameOptionsMode(HtmlService.XFrameOptionsMode.DEFAULT);
      return output;

    } catch (e) {
      return this.renderErrorPage('Kesalahan Server', 'Terjadi kesalahan internal saat memuat halaman review.', e.message);
    }
  },

  /**
   * Handler POST: Proses Otorisasi & Transaksi Atomik
   */
  handlePost: function(e) {
    const lock = LockService.getScriptLock();
    if (!lock.tryLock(CONFIG.LOCK_TIMEOUT_MS || 15000)) {
      return this._createJsonResponse({
        success: false,
        error: 'Sistem sedang memproses permohonan lain. Silakan coba kembali dalam beberapa saat.'
      });
    }

    try {
      let payload = {};
      if (e && e.postData && e.postData.contents) {
        try {
          payload = JSON.parse(e.postData.contents);
        } catch (jsonErr) {
          payload = e.parameter || {};
        }
      } else if (e && e.parameter) {
        payload = e.parameter;
      }

      const action = (payload.action || '').toUpperCase();

      // Route Phase 2H Server Device Seat Validation
      if (action === 'VALIDATE_DEVICE_SEAT') {
        return this.handleValidateDeviceSeat(payload);
      }

      const tokenId = (payload.token || '').trim();
      const nonce = (payload.nonce || '').trim();
      const requestId = (payload.requestId || '').trim();
      const passkey = payload.passkey || '';

      if (!tokenId || !/^tok_[a-f0-9]{64}$/.test(tokenId)) {
        return this._createJsonResponse({ success: false, error: 'Token format tidak valid.' });
      }

      if (action !== 'APPROVE' && action !== 'REJECT') {
        return this._createJsonResponse({ success: false, error: 'Aksi tidak dikenal (hanya APPROVE, REJECT, atau VALIDATE_DEVICE_SEAT).' });
      }

      // 1. Verifikasi Time-Bound Signed Review Nonce
      const nonceCheck = this.verifyReviewNonce(nonce, tokenId, requestId);
      if (!nonceCheck.isValid) {
        return this._createJsonResponse({ success: false, error: `Validasi Keamanan Gagal: ${nonceCheck.reason}` });
      }

      // 2. Ambil Approval Token dari Firestore
      const rawTokenDoc = FirestoreClient.getDocument('approval_tokens', tokenId);
      if (!rawTokenDoc) {
        return this._createJsonResponse({ success: false, error: 'Token approval tidak ditemukan di server.' });
      }

      const tokenData = FirestoreClient.fromFirestoreDocument(rawTokenDoc);

      // Idempotent Lost Response Recovery
      if (tokenData.used === true) {
        if (tokenData.action === action) {
          return this._createJsonResponse({
            success: true,
            message: 'Transaksi ini telah berhasil diproses sebelumnya (Idempotent Recovery).',
            action: tokenData.action,
            licenseId: tokenData.licenseId || null,
            requestId: requestId
          });
        }
        return this._createJsonResponse({
          success: false,
          error: `Token ini telah digunakan untuk aksi: ${tokenData.action || 'SELESAI'}.`
        });
      }

      if (tokenData.status === 'LOCKED') {
        return this._createJsonResponse({
          success: false,
          error: 'Token terkunci permanen karena kesalahan passkey berulang.'
        });
      }

      if (tokenData.expiresAt && new Date(tokenData.expiresAt).getTime() < Date.now()) {
        return this._createJsonResponse({ success: false, error: 'Token approval telah kadaluarsa.' });
      }

      // 3. Verifikasi Timing-Hardened Admin Passkey
      const passkeyCheck = this.verifyAdminPasskey(passkey, tokenId, rawTokenDoc);
      if (!passkeyCheck.isValid) {
        return this._createJsonResponse({
          success: false,
          error: passkeyCheck.reason,
          isLocked: passkeyCheck.isLocked
        });
      }

      // 4. Ambil Dokumen Trial Request
      const rawRequestDoc = FirestoreClient.getDocument('trial_requests', requestId);
      if (!rawRequestDoc) {
        return this._createJsonResponse({ success: false, error: `Permohonan trial ${requestId} tidak ditemukan.` });
      }

      const requestData = FirestoreClient.fromFirestoreDocument(rawRequestDoc);
      if (requestData.status !== 'PENDING_APPROVAL') {
        return this._createJsonResponse({
          success: false,
          error: `Permohonan sudah berstatus ${requestData.status}.`
        });
      }

      // 5. Eksekusi Berdasarkan Aksi
      if (action === 'APPROVE') {
        return this.handleApproveAction(payload, rawTokenDoc, rawRequestDoc);
      } else {
        return this.handleRejectAction(payload, rawTokenDoc, rawRequestDoc);
      }

    } catch (err) {
      return this._createJsonResponse({
        success: false,
        error: `Terjadi kesalahan pada server: ${err.message}`
      });
    } finally {
      lock.releaseLock();
    }
  },

  /**
   * Eksekusi Persetujuan Lisensi & Atomic 7-Write Batch Commit
   */
  handleApproveAction: function(payload, rawTokenDoc, rawRequestDoc) {
    const tokenData = FirestoreClient.fromFirestoreDocument(rawTokenDoc);
    const requestData = FirestoreClient.fromFirestoreDocument(rawRequestDoc);
    const tokenId = tokenData.tokenId || tokenData._id;
    const requestId = requestData.requestId || requestData._id;
    const userId = requestData.userId;
    const nowIso = new Date().toISOString();

    // Validasi & Hitung Durasi Lisensi (Strict integer 1..MAX_TRIAL_DURATION_DAYS, No silent fallback)
    const rawDuration = payload.durationDays;
    let durationDays = null;
    if (typeof rawDuration === 'number') {
      durationDays = rawDuration;
    } else if (typeof rawDuration === 'string' && /^-?\d+$/.test(rawDuration.trim())) {
      durationDays = parseInt(rawDuration.trim(), 10);
    }

    const maxDuration = CONFIG.MAX_TRIAL_DURATION_DAYS || 90;
    if (durationDays === null || !Number.isInteger(durationDays) || durationDays <= 0 || durationDays > maxDuration) {
      return this._createJsonResponse({
        success: false,
        error: `Durasi lisensi tidak valid (${rawDuration}). Durasi harus berupa bilangan bulat antara 1 hingga ${maxDuration} hari.`
      });
    }
    const expiresAtIso = new Date(Date.now() + durationDays * 24 * 3600 * 1000).toISOString();

    // 1. Penanganan Customer Binding
    let customerId;
    let customerWrite;
    const customerMode = (payload.customerMode || 'NEW').toUpperCase();

    if (customerMode === 'EXISTING') {
      const existingId = (payload.existingCustomerId || '').trim();
      if (!existingId) {
        return this._createJsonResponse({ success: false, error: 'Customer ID eksisting wajib diisi.' });
      }
      const existingCustDoc = FirestoreClient.getDocument('customers', existingId);
      if (!existingCustDoc) {
        return this._createJsonResponse({ success: false, error: `Customer dengan ID ${existingId} tidak ditemukan di database.` });
      }
      customerId = existingId;
      
      // Update customer eksisting dengan precondition updateTime
      customerWrite = {
        update: {
          name: existingCustDoc.name,
          fields: {
            ...existingCustDoc.fields,
            lastLicenseGrantedAt: { timestampValue: nowIso },
            updatedAt: { timestampValue: nowIso }
          }
        },
        currentDocument: { updateTime: existingCustDoc.updateTime }
      };
    } else {
      // Customer Baru: Generate ID Server-Side
      customerId = 'cust_' + Utilities.getUuid().replace(/-/g, '').substring(0, 16);
      const custDocPath = `projects/${CONFIG.PROJECT_ID}/databases/(default)/documents/customers/${customerId}`;
      customerWrite = {
        update: {
          name: custDocPath,
          fields: FirestoreClient.toFirestoreFields({
            customerId: customerId,
            name: requestData.customerName || 'New Customer',
            estateName: requestData.estateName || '-',
            contactPerson: requestData.contactPerson || '-',
            contactEmail: requestData.contactEmail || 'N/A',
            contactPhone: requestData.contactPhone || '-',
            status: 'ACTIVE',
            createdAt: nowIso,
            updatedAt: nowIso
          })
        },
        currentDocument: { exists: false }
      };
    }

    // 2. Validasi & Penentuan Device Identity (Deterministic dev_ + installationId)
    const deviceInfo = requestData.deviceInfo || {};
    const installationId = (deviceInfo.installationId || '').trim();

    // Validasi Format UUID v4
    const uuidV4Regex = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
    if (!installationId || !uuidV4Regex.test(installationId)) {
      return this._createJsonResponse({
        success: false,
        error: `Identitas Perangkat Tidak Valid: installationId wajib ada dan berformat UUID v4 yang valid (diterima: "${installationId || 'KOSONG'}").`
      });
    }

    const deviceId = 'dev_' + installationId.toLowerCase();
    const deviceDocPath = `projects/${CONFIG.PROJECT_ID}/databases/(default)/documents/devices/${deviceId}`;
    const rawDeviceDoc = FirestoreClient.getDocument('devices', deviceId);

    // 3. Buat License Record
    const licenseId = 'lic_' + Utilities.getUuid().replace(/-/g, '').substring(0, 16);
    const licenseKey = this.generateLicenseKey();
    const licenseDocPath = `projects/${CONFIG.PROJECT_ID}/databases/(default)/documents/licenses/${licenseId}`;
    const licenseWrite = {
      update: {
        name: licenseDocPath,
        fields: FirestoreClient.toFirestoreFields({
          licenseId: licenseId,
          licenseKey: licenseKey,
          customerId: customerId,
          userId: userId,
          type: 'TRIAL',
          status: 'ACTIVE',
          durationDays: durationDays,
          offlineGraceDays: CONFIG.DEFAULT_OFFLINE_GRACE_DAYS || 14,
          features: [
            'FEATURE_MAP_VIEW',
            'FEATURE_POINT_SURVEY',
            'FEATURE_TRACK_RECORD',
            'FEATURE_OFFLINE_STORAGE'
          ],
          activeDeviceId: deviceId,
          activeInstallationId: installationId.toLowerCase(),
          seatBindingVersion: 1,
          issuedAt: nowIso,
          startsAt: nowIso,
          expiresAt: expiresAtIso,
          lastVerifiedAt: nowIso
        })
      },
      currentDocument: { exists: false }
    };

    // 4. Device Binding & Document Write
    let deviceWrite;

    if (rawDeviceDoc) {
      const existingDevData = FirestoreClient.fromFirestoreDocument(rawDeviceDoc);

      // Verifikasi Kepemilikan: Device tidak boleh diambil alih oleh Customer lain
      if (existingDevData.customerId && existingDevData.customerId !== customerId) {
        return this._createJsonResponse({
          success: false,
          error: `Konflik Kepemilikan Perangkat: Perangkat (${deviceId}) sudah terikat pada Customer lain (${existingDevData.customerId}).`
        });
      }

      // Verifikasi Kepemilikan: Device tidak boleh diambil alih oleh User lain
      if (existingDevData.userId && existingDevData.userId !== userId) {
        return this._createJsonResponse({
          success: false,
          error: `Konflik Kepemilikan Perangkat: Perangkat (${deviceId}) sudah terikat pada User lain (${existingDevData.userId}).`
        });
      }

      // Active License Rebinding Guard: Periksa status lisensi yang saat ini terikat
      const currentBoundLicenseId = existingDevData.licenseId;
      if (currentBoundLicenseId) {
        const rawCurrentLicenseDoc = FirestoreClient.getDocument('licenses', currentBoundLicenseId);
        if (rawCurrentLicenseDoc) {
          const currentLicenseData = FirestoreClient.fromFirestoreDocument(rawCurrentLicenseDoc);
          const isStillActive = (currentLicenseData.status === 'ACTIVE');
          const notExpiredYet = currentLicenseData.expiresAt && (new Date(currentLicenseData.expiresAt).getTime() > Date.now());

          if (isStillActive && notExpiredYet) {
            return this._createJsonResponse({
              success: false,
              error: `Rebinding Ditolak: Perangkat (${deviceId}) masih terikat pada lisensi aktif (${currentBoundLicenseId}, status: ACTIVE, berlaku s.d. ${currentLicenseData.expiresAt}).`
            });
          }
        }
      }

      // Existing Device milik customer/user yang sama & lisensi lama EXPIRED/REVOKED: gunakan updateTime precondition
      const existingDevFields = rawDeviceDoc.fields || {};
      deviceWrite = {
        update: {
          name: rawDeviceDoc.name,
          fields: {
            ...existingDevFields,
            deviceId: { stringValue: deviceId },
            installationId: { stringValue: installationId.toLowerCase() },
            userId: { stringValue: userId },
            customerId: { stringValue: customerId },
            licenseId: { stringValue: licenseId },
            deviceModel: { stringValue: deviceInfo.deviceModel || (existingDevData.deviceModel || 'Unknown Device') },
            osVersion: { stringValue: deviceInfo.osVersion || (existingDevData.osVersion || '-') },
            appVersion: { stringValue: deviceInfo.appVersion || (existingDevData.appVersion || '1.0.0+1') },
            status: { stringValue: 'ACTIVE' },
            lastActiveAt: { timestampValue: nowIso },
            updatedAt: { timestampValue: nowIso }
          }
        },
        currentDocument: { updateTime: rawDeviceDoc.updateTime }
      };
    } else {
      // New Device: gunakan exists: false precondition
      deviceWrite = {
        update: {
          name: deviceDocPath,
          fields: FirestoreClient.toFirestoreFields({
            deviceId: deviceId,
            installationId: installationId.toLowerCase(),
            userId: userId,
            customerId: customerId,
            licenseId: licenseId,
            deviceModel: deviceInfo.deviceModel || 'Unknown Device',
            osVersion: deviceInfo.osVersion || '-',
            appVersion: deviceInfo.appVersion || '1.0.0+1',
            status: 'ACTIVE',
            registeredAt: nowIso,
            lastActiveAt: nowIso,
            updatedAt: nowIso
          })
        },
        currentDocument: { exists: false }
      };
    }

    // 4. Update / Create User Entity Binding dengan Precondition
    const userDocPath = `projects/${CONFIG.PROJECT_ID}/databases/(default)/documents/users/${userId}`;
    const rawUserDoc = FirestoreClient.getDocument('users', userId);
    let userWrite;

    if (rawUserDoc) {
      // Existing User: gunakan updateTime precondition, jangan blind overwrite
      const existingUserFields = rawUserDoc.fields || {};
      userWrite = {
        update: {
          name: rawUserDoc.name,
          fields: {
            ...existingUserFields,
            userId: { stringValue: userId },
            customerId: { stringValue: customerId },
            activeLicenseId: { stringValue: licenseId },
            email: { stringValue: requestData.contactEmail || '' },
            displayName: { stringValue: requestData.contactPerson || '' },
            role: existingUserFields.role || { stringValue: 'USER' },
            updatedAt: { timestampValue: nowIso }
          }
        },
        currentDocument: { updateTime: rawUserDoc.updateTime }
      };
    } else {
      // New User: gunakan exists: false precondition
      userWrite = {
        update: {
          name: userDocPath,
          fields: FirestoreClient.toFirestoreFields({
            userId: userId,
            customerId: customerId,
            activeLicenseId: licenseId,
            email: requestData.contactEmail || 'N/A',
            displayName: requestData.contactPerson || '-',
            role: 'USER',
            createdAt: nowIso,
            updatedAt: nowIso
          })
        },
        currentDocument: { exists: false }
      };
    }

    // 5. Update trial_requests State (PENDING_APPROVAL -> APPROVED)
    const requestWrite = {
      update: {
        name: rawRequestDoc.name,
        fields: {
          ...rawRequestDoc.fields,
          status: { stringValue: 'APPROVED' },
          licenseId: { stringValue: licenseId },
          customerId: { stringValue: customerId },
          approvedAt: { timestampValue: nowIso },
          approvedDurationDays: { integerValue: durationDays.toString() }
        }
      },
      currentDocument: { updateTime: rawRequestDoc.updateTime }
    };

    // 6. Update approval_tokens State (used = true)
    const tokenWrite = {
      update: {
        name: rawTokenDoc.name,
        fields: {
          ...rawTokenDoc.fields,
          used: { booleanValue: true },
          usedAt: { timestampValue: nowIso },
          action: { stringValue: 'APPROVED' },
          licenseId: { stringValue: licenseId }
        }
      },
      currentDocument: { updateTime: rawTokenDoc.updateTime }
    };

    // 7. Audit Log (approval_logs) — ZERO Bearer Token Plaintext
    const logId = 'log_' + Utilities.getUuid().replace(/-/g, '').substring(0, 16);
    const logDocPath = `projects/${CONFIG.PROJECT_ID}/databases/(default)/documents/approval_logs/${logId}`;
    const tokenFingerprint = this.sha256Hex(tokenId).substring(0, 16) + '...';

    const logWrite = {
      update: {
        name: logDocPath,
        fields: FirestoreClient.toFirestoreFields({
          logId: logId,
          requestId: requestId,
          licenseId: licenseId,
          customerId: customerId,
          userId: userId,
          action: 'APPROVE',
          durationDays: durationDays,
          tokenFingerprint: tokenFingerprint,
          authMechanism: 'SHARED_ADMIN_PASSKEY',
          timestamp: nowIso
        })
      },
      currentDocument: { exists: false }
    };

    // Commit 7 Writes Secara Atomik
    const batchWrites = [
      tokenWrite,
      requestWrite,
      userWrite,
      customerWrite,
      licenseWrite,
      deviceWrite,
      logWrite
    ];

    const commitRes = FirestoreClient.commit(batchWrites);
    if (!commitRes.isSuccess) {
      return this._createJsonResponse({
        success: false,
        error: `Gagal melakukan atomic commit pada database Firestore (${commitRes.statusCode}): ${commitRes.body}`
      });
    }

    return this._createJsonResponse({
      success: true,
      message: 'Lisensi trial berhasil diterbitkan dan diikat ke customer.',
      action: 'APPROVED',
      licenseId: licenseId,
      customerId: customerId,
      licenseKey: licenseKey,
      durationDays: durationDays,
      expiresAt: expiresAtIso
    });
  },

  /**
   * Eksekusi Penolakan Permohonan & Atomic 3-Write Batch Commit
   */
  handleRejectAction: function(payload, rawTokenDoc, rawRequestDoc) {
    const tokenData = FirestoreClient.fromFirestoreDocument(rawTokenDoc);
    const requestData = FirestoreClient.fromFirestoreDocument(rawRequestDoc);
    const tokenId = tokenData.tokenId || tokenData._id;
    const requestId = requestData.requestId || requestData._id;
    const rejectionReason = (payload.rejectionReason || 'Permohonan ditolak oleh Administrator.').trim();
    const nowIso = new Date().toISOString();

    // 1. Update trial_requests State (PENDING_APPROVAL -> REJECTED)
    const requestWrite = {
      update: {
        name: rawRequestDoc.name,
        fields: {
          ...rawRequestDoc.fields,
          status: { stringValue: 'REJECTED' },
          rejectionReason: { stringValue: rejectionReason },
          rejectedAt: { timestampValue: nowIso }
        }
      },
      currentDocument: { updateTime: rawRequestDoc.updateTime }
    };

    // 2. Update approval_tokens State (used = true)
    const tokenWrite = {
      update: {
        name: rawTokenDoc.name,
        fields: {
          ...rawTokenDoc.fields,
          used: { booleanValue: true },
          usedAt: { timestampValue: nowIso },
          action: { stringValue: 'REJECTED' },
          rejectionReason: { stringValue: rejectionReason }
        }
      },
      currentDocument: { updateTime: rawTokenDoc.updateTime }
    };

    // 3. Audit Log (approval_logs)
    const logId = 'log_' + Utilities.getUuid().replace(/-/g, '').substring(0, 16);
    const logDocPath = `projects/${CONFIG.PROJECT_ID}/databases/(default)/documents/approval_logs/${logId}`;
    const tokenFingerprint = this.sha256Hex(tokenId).substring(0, 16) + '...';

    const logWrite = {
      update: {
        name: logDocPath,
        fields: FirestoreClient.toFirestoreFields({
          logId: logId,
          requestId: requestId,
          action: 'REJECT',
          rejectionReason: rejectionReason,
          tokenFingerprint: tokenFingerprint,
          authMechanism: 'SHARED_ADMIN_PASSKEY',
          timestamp: nowIso
        })
      },
      currentDocument: { exists: false }
    };

    const batchWrites = [
      tokenWrite,
      requestWrite,
      logWrite
    ];

    const commitRes = FirestoreClient.commit(batchWrites);
    if (!commitRes.isSuccess) {
      return this._createJsonResponse({
        success: false,
        error: `Gagal mencatat penolakan pada Firestore (${commitRes.statusCode}): ${commitRes.body}`
      });
    }

    return this._createJsonResponse({
      success: true,
      message: 'Permohonan trial berhasil ditolak dan status diperbarui.',
      action: 'REJECTED',
      requestId: requestId,
      rejectionReason: rejectionReason
    });
  },

  /**
   * Helper response JSON
   */
  _createJsonResponse: function(obj) {
    return ContentService.createTextOutput(JSON.stringify(obj))
      .setMimeType(ContentService.MimeType.JSON);
  },

  /**
   * Phase 2H: Server-Authoritative Device Seat Validation (VALIDATE_DEVICE_SEAT)
   */
  handleValidateDeviceSeat: function(payload) {
    const lock = LockService.getScriptLock();
    const hasLock = lock.tryLock(10000); // 10-detik mutex concurrency
    if (!hasLock) {
      return this._createJsonResponse({
        success: false,
        errorCode: 'SERVER_BUSY_RETRY',
        error: 'Server sedang sibuk memproses permintaan lain. Silakan coba kembali.'
      });
    }

    try {
      const idToken = (payload.idToken || '').trim();
      const licenseId = (payload.licenseId || '').trim();
      const installationId = (payload.installationId || '').trim().toLowerCase();
      const nonce = (payload.nonce || '').trim();
      const clientTimestampMs = payload.clientTimestampMs || 0;
      const claimedUserId = (payload.userId || '').trim();

      // 1. Validasi Input Format
      if (!idToken || !licenseId || !installationId || !nonce) {
        return this._createJsonResponse({
          success: false,
          errorCode: 'INVALID_PAYLOAD',
          error: 'Parameter wajib (idToken, licenseId, installationId, nonce) tidak lengkap.'
        });
      }

      const uuidV4Regex = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
      if (!uuidV4Regex.test(installationId)) {
        return this._createJsonResponse({
          success: false,
          errorCode: 'INVALID_INSTALLATION_ID',
          error: 'Format installationId tidak valid (harus UUID v4).'
        });
      }

      // 2. Client Timestamp Skew Check (Sanity Control: max 5 menit)
      const serverNowMs = Date.now();
      const serverNowIso = new Date(serverNowMs).toISOString();
      if (clientTimestampMs > 0 && Math.abs(serverNowMs - clientTimestampMs) > 5 * 60 * 1000) {
        return this._createJsonResponse({
          success: false,
          errorCode: 'TIMESTAMP_SKEW_EXCEEDED',
          error: 'Deviasi waktu perangkat dengan server melebihi 5 menit. Harap sinkronkan jam perangkat.'
        });
      }

      // 3. Verifikasi Firebase ID Token via Centralized FirestoreAuth.gs
      const authResult = FirestoreAuth.verifyFirebaseIdToken(idToken);
      if (!authResult.isValid) {
        return this._createJsonResponse({
          success: false,
          errorCode: authResult.errorCode || 'AUTH_TOKEN_INVALID',
          error: `Otentikasi Firebase Gagal: ${authResult.reason}`
        });
      }

      const verifiedAuthUid = authResult.uid;
      if (!authResult.emailVerified) {
        return this._createJsonResponse({
          success: false,
          errorCode: 'EMAIL_NOT_VERIFIED',
          error: 'Email akun pengguna belum diverifikasi.'
        });
      }

      // Consistency Check terhadap payload.userId (jika dikirim)
      if (claimedUserId && claimedUserId !== verifiedAuthUid) {
        return this._createJsonResponse({
          success: false,
          errorCode: 'USER_IDENTITY_MISMATCH',
          error: 'User ID yang diklaim tidak cocok dengan identitas token otentikasi.'
        });
      }

      const deviceId = 'dev_' + installationId;
      const nonceHash = this.sha256Hex(nonce);

      // 4. Nonce Store & Idempotency / Replay Evaluation
      const rawNonceDoc = FirestoreClient.getDocument('attestation_nonces', nonceHash);
      if (rawNonceDoc) {
        const nonceData = FirestoreClient.fromFirestoreDocument(rawNonceDoc);
        
        // Cek apakah identity & parameter identik
        const isSameIdentity = (nonceData.verifiedUid === verifiedAuthUid &&
                                nonceData.installationId === installationId &&
                                nonceData.licenseId === licenseId);
        
        if (!isSameIdentity) {
          return this._createJsonResponse({
            success: false,
            errorCode: 'DUPLICATE_NONCE_CONFLICT_REJECTED',
            error: 'Nonce telah digunakan pada transaksi lain dengan parameter berbeda.'
          });
        }

        // Re-read current Authoritative Seat State untuk memastikan seat belum berubah
        const currentRawLic = FirestoreClient.getDocument('licenses', licenseId);
        const currentRawDev = FirestoreClient.getDocument('devices', deviceId);

        if (!currentRawLic || !currentRawDev) {
          return this._createJsonResponse({
            success: false,
            errorCode: 'SEAT_REVOKED_SINCE_INITIAL_REQUEST',
            error: 'Lisensi atau perangkat tidak ditemukan saat verifikasi retry.'
          });
        }

        const curLicData = FirestoreClient.fromFirestoreDocument(currentRawLic);
        const curDevData = FirestoreClient.fromFirestoreDocument(currentRawDev);

        const isSeatUnchanged = (curLicData.activeDeviceId === deviceId &&
                                 curLicData.seatBindingVersion === nonceData.seatBindingVersion &&
                                 curLicData.status === 'ACTIVE' &&
                                 curDevData.status === 'ACTIVE');

        if (isSeatUnchanged) {
          // Return Identical Cached Attestation (Idempotent Recovery)
          return this._createJsonResponse({
            success: true,
            action: 'VALIDATE_DEVICE_SEAT',
            serverTimeMs: serverNowMs,
            attestation: nonceData.cachedAttestation,
            signatureHex: nonceData.signatureHex
          });
        } else {
          return this._createJsonResponse({
            success: false,
            errorCode: 'SEAT_REVOKED_SINCE_INITIAL_REQUEST',
            error: 'Seat binding telah berubah atau lisensi telah direvoke sejak permintaan awal.'
          });
        }
      }

      // 5. Fresh Validation: Read Authoritative License Document
      const rawLicenseDoc = FirestoreClient.getDocument('licenses', licenseId);
      if (!rawLicenseDoc) {
        return this._createJsonResponse({
          success: false,
          errorCode: 'LICENSE_NOT_FOUND',
          error: `Dokumen lisensi ${licenseId} tidak ditemukan.`
        });
      }

      const licenseData = FirestoreClient.fromFirestoreDocument(rawLicenseDoc);
      if (licenseData.status !== 'ACTIVE') {
        return this._createJsonResponse({
          success: false,
          errorCode: 'LICENSE_INACTIVE',
          error: `Status lisensi tidak aktif (${licenseData.status}).`
        });
      }

      if (licenseData.expiresAt && new Date(licenseData.expiresAt).getTime() <= serverNowMs) {
        return this._createJsonResponse({
          success: false,
          errorCode: 'LICENSE_EXPIRED',
          error: 'Masa berlaku lisensi telah habis.'
        });
      }

      if (licenseData.userId !== verifiedAuthUid) {
        return this._createJsonResponse({
          success: false,
          errorCode: 'USER_IDENTITY_MISMATCH',
          error: 'Lisensi ini tidak terdaftar untuk pengguna yang sedang login.'
        });
      }

      // 6. Structural Single-Seat Check
      if (licenseData.activeDeviceId && licenseData.activeDeviceId !== deviceId) {
        return this._createJsonResponse({
          success: false,
          errorCode: 'SEAT_NOT_BOUND',
          error: `Lisensi ini terikat pada perangkat lain (${licenseData.activeDeviceId}).`
        });
      }

      // 7. Read Authoritative Device Document
      const rawDeviceDoc = FirestoreClient.getDocument('devices', deviceId);
      if (!rawDeviceDoc) {
        return this._createJsonResponse({
          success: false,
          errorCode: 'DEVICE_NOT_FOUND',
          error: `Perangkat (${deviceId}) belum terdaftar pada sistem.`
        });
      }

      const devData = FirestoreClient.fromFirestoreDocument(rawDeviceDoc);
      if (devData.status !== 'ACTIVE') {
        return this._createJsonResponse({
          success: false,
          errorCode: 'DEVICE_REVOKED',
          error: `Status perangkat tidak aktif (${devData.status}).`
        });
      }

      if (devData.licenseId !== licenseId) {
        return this._createJsonResponse({
          success: false,
          errorCode: 'DEVICE_LICENSE_MISMATCH',
          error: `Perangkat tidak terikat pada lisensi yang diminta (terikat ke ${devData.licenseId || 'KOSONG'}).`
        });
      }

      if (devData.userId !== verifiedAuthUid) {
        return this._createJsonResponse({
          success: false,
          errorCode: 'USER_IDENTITY_MISMATCH',
          error: 'Kepemilikan perangkat tidak cocok dengan akun pengguna.'
        });
      }

      if (licenseData.customerId && devData.customerId && licenseData.customerId !== devData.customerId) {
        return this._createJsonResponse({
          success: false,
          errorCode: 'CUSTOMER_MISMATCH',
          error: 'Customer ID lisensi dan perangkat tidak cocok.'
        });
      }

      // 8. Atomic Heartbeat Update with Precondition
      const existingDevFields = rawDeviceDoc.fields || {};
      const deviceUpdateWrite = {
        update: {
          name: rawDeviceDoc.name,
          fields: {
            ...existingDevFields,
            lastActiveAt: { timestampValue: serverNowIso }
          }
        },
        currentDocument: { updateTime: rawDeviceDoc.updateTime }
      };

      const expiresAtMs = licenseData.expiresAt ? new Date(licenseData.expiresAt).getTime() : (serverNowMs + 30 * 24 * 3600 * 1000);
      const rawFeatures = licenseData.features || [
        'FEATURE_MAP_VIEW',
        'FEATURE_OFFLINE_STORAGE',
        'FEATURE_POINT_SURVEY',
        'FEATURE_TRACK_RECORD'
      ];
      const featuresList = Array.isArray(rawFeatures) ? rawFeatures : [];

      // 9. Construct Canonical Attestation Payload
      const keyId = 'k2026_v1';
      const attestationPayload = {
        schemaVersion: 2,
        keyId: keyId,
        licenseId: licenseId,
        userId: verifiedAuthUid,
        customerId: licenseData.customerId || '',
        installationId: installationId,
        status: 'ACTIVE',
        expiresAt: expiresAtMs,
        lastValidatedAt: serverNowMs,
        offlineGraceDays: licenseData.offlineGraceDays || 14,
        features: featuresList,
        serverTimeMs: serverNowMs,
        nonce: nonce
      };

      const canonicalJsonString = this.canonicalizeAttestation(attestationPayload);

      // 10. Asymmetric RSA-SHA256 Signing
      let privateKeyPem;
      try {
        privateKeyPem = getScriptProp('ATTESTATION_PRIVATE_KEY_PEM').replace(/\\n/g, '\n');
      } catch (keyErr) {
        // Fallback ke SA_PRIVATE_KEY jika ATTESTATION_PRIVATE_KEY_PEM belum diset terpisah
        privateKeyPem = getScriptProp('SA_PRIVATE_KEY').replace(/\\n/g, '\n');
      }

      const signatureBytes = Utilities.computeRsaSha256Signature(canonicalJsonString, privateKeyPem);
      const signatureHex = this.bytesToHex(signatureBytes);

      // 11. Persist Nonce Document & Heartbeat atomically in Firestore
      const nonceDocPath = `projects/${CONFIG.PROJECT_ID}/databases/(default)/documents/attestation_nonces/${nonceHash}`;
      const expiresAtIso = new Date(serverNowMs + 5 * 60 * 1000).toISOString();
      const currentSeatVersion = licenseData.seatBindingVersion || 1;

      const nonceWrite = {
        update: {
          name: nonceDocPath,
          fields: FirestoreClient.toFirestoreFields({
            nonceHash: nonceHash,
            licenseId: licenseId,
            installationId: installationId,
            verifiedUid: verifiedAuthUid,
            seatBindingVersion: currentSeatVersion,
            requestFingerprint: this.sha256Hex(`${verifiedAuthUid}_${installationId}_${licenseId}`),
            serverTimeMs: serverNowMs,
            cachedAttestation: attestationPayload,
            signatureHex: signatureHex,
            createdAt: serverNowIso,
            expiresAt: expiresAtIso
          })
        },
        currentDocument: { exists: false }
      };

      const batchCommit = FirestoreClient.commitWrites([deviceUpdateWrite, nonceWrite]);
      if (!batchCommit.success) {
        return this._createJsonResponse({
          success: false,
          errorCode: 'STALE_PRECONDITION_FAILED',
          error: 'Gagal memperbarui status perangkat (konflik konkurensi). Silakan coba lagi.'
        });
      }

      return this._createJsonResponse({
        success: true,
        action: 'VALIDATE_DEVICE_SEAT',
        serverTimeMs: serverNowMs,
        attestation: attestationPayload,
        signatureHex: signatureHex
      });

    } catch (err) {
      return this._createJsonResponse({
        success: false,
        errorCode: 'VALIDATION_EXCEPTION',
        error: `Terjadi kesalahan saat validasi seat perangkat: ${err.message || err}`
      });
    } finally {
      lock.releaseLock();
    }
  },

  /**
   * Deterministic Canonicalization for Attestation Payload
   * Sesuai spesifikasi Phase 2H:
   * - Sorted keys lexicographically
   * - Deduplicated, trimmed, sorted features
   * - Integer epoch milliseconds
   * - UTF-8 without whitespace
   */
  canonicalizeAttestation: function(obj) {
    const rawFeatures = obj.features || [];
    const set = {};
    for (let i = 0; i < rawFeatures.length; i++) {
      if (rawFeatures[i]) {
        set[String(rawFeatures[i]).trim()] = true;
      }
    }
    const sortedFeatures = Object.keys(set).sort();

    const canonicalMap = {
      customerId: String(obj.customerId || ''),
      expiresAt: Number(obj.expiresAt || 0),
      features: sortedFeatures,
      installationId: String(obj.installationId || '').toLowerCase(),
      keyId: String(obj.keyId || 'k2026_v1'),
      lastValidatedAt: Number(obj.lastValidatedAt || 0),
      licenseId: String(obj.licenseId || ''),
      nonce: String(obj.nonce || ''),
      offlineGraceDays: Number(obj.offlineGraceDays || 14),
      schemaVersion: Number(obj.schemaVersion || 2),
      serverTimeMs: Number(obj.serverTimeMs || 0),
      status: String(obj.status || 'ACTIVE').toUpperCase(),
      userId: String(obj.userId || '')
    };

    const keys = Object.keys(canonicalMap).sort();
    const parts = [];
    for (let i = 0; i < keys.length; i++) {
      const k = keys[i];
      parts.push(JSON.stringify(k) + ':' + JSON.stringify(canonicalMap[k]));
    }
    return '{' + parts.join(',') + '}';
  },

  /**
   * Helper render error HTML page
   */
  renderErrorPage: function(title, message, details) {
    const safeTitle = EmailService.escapeHtml(title);
    const safeMessage = EmailService.escapeHtml(message);
    const safeDetails = EmailService.escapeHtml(details || '');

    const html = `
<!DOCTYPE html>
<html lang="id">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <meta name="referrer" content="no-referrer">
  <meta http-equiv="Cache-Control" content="no-store, no-cache, must-revalidate">
  <meta http-equiv="Pragma" content="no-cache">
  <meta http-equiv="Expires" content="0">
  <title>${safeTitle} — DigiMapper</title>
  <style>
    body { background-color: #0B0F19; color: #F8FAFC; font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif; display: flex; justify-content: center; align-items: center; min-height: 100vh; margin: 0; padding: 16px; }
    .card { background: #151D2E; border: 1px solid #334155; border-radius: 16px; padding: 36px 28px; max-width: 520px; width: 100%; text-align: center; box-shadow: 0 10px 25px -5px rgba(0, 0, 0, 0.5); }
    .icon { font-size: 44px; margin-bottom: 16px; }
    h1 { font-size: 20px; color: #EF4444; margin-bottom: 12px; }
    p { font-size: 14px; color: #94A3B8; line-height: 1.5; margin-bottom: 16px; }
    .details { background: #1E293B; border-radius: 8px; padding: 12px; font-size: 12px; color: #CBD5E1; word-break: break-word; font-family: monospace; }
  </style>
</head>
<body>
  <div class="card">
    <div class="icon">⚠️</div>
    <h1>${safeTitle}</h1>
    <p>${safeMessage}</p>
    ${safeDetails ? `<div class="details">${safeDetails}</div>` : ''}
  </div>
</body>
</html>
    `.trim();

    const output = HtmlService.createHtmlOutput(html);
    output.setTitle(title + ' — DigiMapper');
    output.setXFrameOptionsMode(HtmlService.XFrameOptionsMode.DEFAULT);
    return output;
  }
};
