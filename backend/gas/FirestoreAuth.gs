/**
 * DigiMapper License Engine - Service Account Authentication
 * Generates OAuth2 Access Tokens using RS256 JWT assertion against Google OAuth.
 */

const FirestoreAuth = {
  /**
   * Mengambil access token yang valid (dari cache atau request baru)
   */
  getAccessToken: function() {
    const cache = CacheService.getScriptCache();
    const cachedToken = cache.get('FIRESTORE_OAUTH_TOKEN');
    if (cachedToken) {
      return cachedToken;
    }

    const clientEmail = getScriptProp('SA_CLIENT_EMAIL');
    const privateKey = getScriptProp('SA_PRIVATE_KEY').replace(/\\n/g, '\n');

    const now = Math.floor(Date.now() / 1000);
    const exp = now + 3600; // 1 Jam TTL

    const header = {
      alg: 'RS256',
      typ: 'JWT'
    };

    const claimSet = {
      iss: clientEmail,
      scope: CONFIG.OAUTH_SCOPE,
      aud: CONFIG.OAUTH_TOKEN_URL,
      exp: exp,
      iat: now
    };

    const encodedHeader = this._base64UrlEncode(JSON.stringify(header));
    const encodedClaimSet = this._base64UrlEncode(JSON.stringify(claimSet));
    const unsignedJwt = encodedHeader + '.' + encodedClaimSet;

    // Sign JWT menggunakan private key Service Account
    const signatureBytes = Utilities.computeRsaSha256Signature(unsignedJwt, privateKey);
    const encodedSignature = this._base64UrlEncodeBytes(signatureBytes);
    const signedJwt = unsignedJwt + '.' + encodedSignature;

    // Request Access Token
    const payload = {
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion: signedJwt
    };

    const options = {
      method: 'post',
      payload: payload,
      muteHttpExceptions: true
    };

    const response = UrlFetchApp.fetch(CONFIG.OAUTH_TOKEN_URL, options);
    const responseCode = response.getResponseCode();
    const responseText = response.getContentText();

    if (responseCode !== 200) {
      throw new Error(`[FirestoreAuth] Failed to exchange JWT for token: HTTP ${responseCode} - ${responseText}`);
    }

    const json = JSON.parse(responseText);
    const accessToken = json.access_token;
    const expiresIn = json.expires_in || 3600;

    // Simpan di cache (kurangi 60 detik untuk buffer keamanan)
    cache.put('FIRESTORE_OAUTH_TOKEN', accessToken, Math.max(60, expiresIn - 60));

    return accessToken;
  },

  /**
   * Verifikasi Keabsahan Firebase Auth ID Token menggunakan Google Identity Toolkit
   * Mengembalikan { isValid: true, uid: string, email: string, emailVerified: boolean }
   * atau { isValid: false, reason: string, errorCode: string }
   */
  verifyFirebaseIdToken: function(idToken) {
    if (!idToken || typeof idToken !== 'string' || idToken.trim().length === 0) {
      return { isValid: false, reason: 'ID Token kosong atau tidak valid', errorCode: 'AUTH_TOKEN_INVALID' };
    }

    try {
      const apiKey = getScriptProp('FIREBASE_WEB_API_KEY');
      const lookupUrl = `https://identitytoolkit.googleapis.com/v1/accounts:lookup?key=${apiKey}`;

      const options = {
        method: 'post',
        contentType: 'application/json',
        payload: JSON.stringify({ idToken: idToken.trim() }),
        muteHttpExceptions: true
      };

      const response = UrlFetchApp.fetch(lookupUrl, options);
      const statusCode = response.getResponseCode();
      const contentText = response.getContentText();

      if (statusCode !== 200) {
        return {
          isValid: false,
          reason: `Verifikasi Token Google Gagal: HTTP ${statusCode} - ${contentText}`,
          errorCode: statusCode === 400 ? 'AUTH_TOKEN_INVALID' : 'AUTH_SERVICE_UNAVAILABLE'
        };
      }

      const resJson = JSON.parse(contentText);
      const users = resJson.users;
      if (!users || !Array.isArray(users) || users.length !== 1) {
        return { isValid: false, reason: 'User tidak ditemukan pada payload Google Identity', errorCode: 'USER_NOT_FOUND' };
      }

      const user = users[0];
      const verifiedUid = user.localId;
      const email = user.email || '';
      const emailVerified = user.emailVerified === true;

      // Parse payload JWT untuk verifikasi exp, aud, dan iss
      const parts = idToken.split('.');
      if (parts.length !== 3) {
        return { isValid: false, reason: 'Format JWT ID Token tidak valid', errorCode: 'AUTH_TOKEN_MALFORMED' };
      }

      const decodedPayloadStr = Utilities.newBlob(Utilities.base64DecodeWebSafe(parts[1])).getDataAsString();
      const jwtClaims = JSON.parse(decodedPayloadStr);

      const nowSec = Math.floor(Date.now() / 1000);
      if (jwtClaims.exp && jwtClaims.exp < nowSec) {
        return { isValid: false, reason: 'Firebase ID Token telah kadaluarsa', errorCode: 'AUTH_TOKEN_EXPIRED' };
      }

      const expectedProject = CONFIG.PROJECT_ID;
      if (jwtClaims.aud && jwtClaims.aud !== expectedProject) {
        return { isValid: false, reason: `Audience Token (${jwtClaims.aud}) tidak cocok dengan Project ID (${expectedProject})`, errorCode: 'TOKEN_AUDIENCE_MISMATCH' };
      }

      const expectedIssuer = `https://securetoken.google.com/${expectedProject}`;
      if (jwtClaims.iss && jwtClaims.iss !== expectedIssuer) {
        return { isValid: false, reason: `Issuer Token (${jwtClaims.iss}) tidak valid`, errorCode: 'TOKEN_ISSUER_MISMATCH' };
      }

      return {
        isValid: true,
        uid: verifiedUid,
        email: email,
        emailVerified: emailVerified,
        claims: jwtClaims
      };
    } catch (err) {
      return {
        isValid: false,
        reason: `Kesalahan saat memverifikasi token: ${err.message || err}`,
        errorCode: 'AUTH_TOKEN_VERIFICATION_ERROR'
      };
    }
  },

  /**
   * Helper: Base64URL encode string
   */
  _base64UrlEncode: function(str) {
    return Utilities.base64EncodeWebSafe(str).replace(/=+$/, '');
  },

  /**
   * Helper: Base64URL encode byte array
   */
  _base64UrlEncodeBytes: function(bytes) {
    return Utilities.base64EncodeWebSafe(bytes).replace(/=+$/, '');
  }
};
