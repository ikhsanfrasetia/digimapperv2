/**
 * DigiMapper License Engine - Production Migration & Backfill Tool (Phase 2H)
 *
 * Scans existing Firestore /licenses and cross-references /devices to safely
 * backfill `activeDeviceId`, `activeInstallationId`, and `seatBindingVersion`.
 *
 * SAFETY INVARIANTS:
 * - Default mode is DRY-RUN (0 database mutations).
 * - Only State A (Clean 1:1 consistent binding) is auto-backfilled.
 * - State B, E, F require manual admin reconciliation and are NEVER guessed.
 * - State C and D are safe no-ops.
 * - Uses optimistic concurrency preconditions during live backfill.
 */

function runLicenseSeatMigrationDryRun() {
  return MigrateLicenseSeats.runMigration({ dryRun: true });
}

function runLicenseSeatMigrationLive(passkey) {
  return MigrateLicenseSeats.runMigration({ dryRun: false, passkey: passkey });
}

const MigrateLicenseSeats = {
  /**
   * Main Migration Routine
   */
  runMigration: function(options) {
    const isDryRun = options.dryRun !== false;
    const passkey = options.passkey || '';

    if (!isDryRun) {
      const configuredPasskey = getScriptProp('ADMIN_PASSKEY');
      if (!passkey || passkey !== configuredPasskey) {
        throw new Error('[MigrateLicenseSeats] Unauthorized: Live migration requires valid ADMIN_PASSKEY.');
      }
    }

    const lock = LockService.getScriptLock();
    const hasLock = lock.tryLock(30000);
    if (!hasLock) {
      throw new Error('[MigrateLicenseSeats] Server busy: Could not acquire global migration lock.');
    }

    try {
      const report = {
        executionTime: new Date().toISOString(),
        mode: isDryRun ? 'DRY_RUN' : 'LIVE_COMMIT',
        summary: {
          totalLicenses: 0,
          stateA_Clean: 0,
          stateB_MultipleDevices: 0,
          stateC_NoDevice: 0,
          stateD_InactiveLicense: 0,
          stateE_IdentityMismatch: 0,
          stateF_Inconsistent: 0,
          mutationsCommitted: 0
        },
        classifiedRecords: []
      };

      // 1. Fetch all licenses and all devices from Firestore
      const rawLicenses = FirestoreClient.listDocuments('licenses') || [];
      const rawDevices = FirestoreClient.listDocuments('devices') || [];

      report.summary.totalLicenses = rawLicenses.length;

      // Group devices by licenseId
      const devicesByLicense = {};
      for (let i = 0; i < rawDevices.length; i++) {
        const devDoc = rawDevices[i];
        const devData = FirestoreClient.fromFirestoreDocument(devDoc);
        const licId = devData.licenseId;
        if (licId) {
          if (!devicesByLicense[licId]) {
            devicesByLicense[licId] = [];
          }
          devicesByLicense[licId].push({ doc: devDoc, data: devData });
        }
      }

      const writesToCommit = [];

      // 2. Classify each license
      for (let i = 0; i < rawLicenses.length; i++) {
        const licDoc = rawLicenses[i];
        const licData = FirestoreClient.fromFirestoreDocument(licDoc);
        const licId = licData.licenseId || licData._id;
        const associatedDevs = devicesByLicense[licId] || [];

        let state = 'UNKNOWN';
        let proposedAction = 'NONE';
        let targetDeviceId = null;
        let targetInstallationId = null;

        if (licData.status !== 'ACTIVE') {
          state = 'STATE_D_INACTIVE_LICENSE';
          proposedAction = 'NO_OP';
          report.summary.stateD_InactiveLicense++;
        } else if (associatedDevs.length === 0) {
          state = 'STATE_C_NO_DEVICE';
          proposedAction = 'NO_OP';
          report.summary.stateC_NoDevice++;
        } else if (associatedDevs.length > 1) {
          state = 'STATE_B_MULTIPLE_DEVICES';
          proposedAction = 'REQUIRES_ADMIN_REVIEW';
          report.summary.stateB_MultipleDevices++;
        } else {
          // Exactly 1 device points to this license
          const dev = associatedDevs[0];
          const devData = dev.data;

          const isUserMatch = (devData.userId === licData.userId);
          const isCustMatch = (!licData.customerId || !devData.customerId || licData.customerId === devData.customerId);
          const isDevActive = (devData.status === 'ACTIVE');

          if (!isUserMatch || !isCustMatch) {
            state = 'STATE_E_IDENTITY_MISMATCH';
            proposedAction = 'REQUIRES_ADMIN_REVIEW';
            report.summary.stateE_IdentityMismatch++;
          } else if (!isDevActive) {
            state = 'STATE_F_INCONSISTENT';
            proposedAction = 'REQUIRES_ADMIN_REVIEW';
            report.summary.stateF_Inconsistent++;
          } else {
            // STATE A: Clean 1:1 Consistent Binding
            state = 'STATE_A_CLEAN_1_TO_1';
            targetDeviceId = devData.deviceId || ('dev_' + devData.installationId.toLowerCase());
            targetInstallationId = (devData.installationId || '').toLowerCase();

            const alreadyHasSeat = (licData.activeDeviceId === targetDeviceId && licData.seatBindingVersion);
            if (alreadyHasSeat) {
              proposedAction = 'ALREADY_MIGRATED';
            } else {
              proposedAction = 'AUTO_BACKFILL';
              report.summary.stateA_Clean++;

              if (!isDryRun) {
                const existingLicFields = licDoc.fields || {};
                const licUpdateWrite = {
                  update: {
                    name: licDoc.name,
                    fields: {
                      ...existingLicFields,
                      activeDeviceId: { stringValue: targetDeviceId },
                      activeInstallationId: { stringValue: targetInstallationId },
                      seatBindingVersion: { integerValue: 1 },
                      migratedAt: { timestampValue: report.executionTime }
                    }
                  },
                  currentDocument: { updateTime: licDoc.updateTime }
                };
                writesToCommit.push(licUpdateWrite);
              }
            }
          }
        }

        report.classifiedRecords.push({
          licenseId: licId,
          userId: licData.userId,
          status: licData.status,
          state: state,
          action: proposedAction,
          targetDeviceId: targetDeviceId
        });
      }

      // 3. Commit Writes if LIVE mode
      if (!isDryRun && writesToCommit.length > 0) {
        const commitResult = FirestoreClient.commitWrites(writesToCommit);
        if (!commitResult.success) {
          throw new Error(`[MigrateLicenseSeats] Batch commit failed: ${commitResult.error}`);
        }
        report.summary.mutationsCommitted = writesToCommit.length;
      }

      return report;
    } finally {
      lock.releaseLock();
    }
  }
};
