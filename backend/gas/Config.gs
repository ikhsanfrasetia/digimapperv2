/**
 * DigiMapper License Engine - Configuration & Constants
 * Environment: Google Apps Script
 */

const CONFIG = {
  PROJECT_ID: 'digimapper-15f39',
  FIRESTORE_BASE_URL: 'https://firestore.googleapis.com/v1/projects/digimapper-15f39/databases/(default)/documents',
  OAUTH_TOKEN_URL: 'https://oauth2.googleapis.com/token',
  OAUTH_SCOPE: 'https://www.googleapis.com/auth/datastore https://www.googleapis.com/auth/identitytoolkit',
  TOKEN_TTL_HOURS: 72,
  NONCE_TTL_MINUTES: 30,
  DEFAULT_TRIAL_DURATION_DAYS: 30,
  MAX_TRIAL_DURATION_DAYS: 90,
  DEFAULT_OFFLINE_GRACE_DAYS: 14,
  MAX_NOTIFICATION_ATTEMPTS: 3,
  MAX_PASSKEY_FAILURES: 5,
  LOCK_TIMEOUT_MS: 15000,
  WEBAPP_URL: '',
};

/**
 * Mengambil nilai Script Properties secara aman
 */
function getScriptProp(key) {
  const props = PropertiesService.getScriptProperties();
  const value = props.getProperty(key);
  if (!value) {
    throw new Error(`[Config] Missing required Script Property: ${key}`);
  }
  return value;
}

