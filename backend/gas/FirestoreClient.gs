/**
 * DigiMapper License Engine - Firestore REST API Client
 * Wraps Firestore REST v1 endpoints with authentication, typed conversions, and atomic commits.
 */

const FirestoreClient = {
  /**
   * Mengambil satu dokumen berdasarkan path
   */
  getDocument: function(collection, docId) {
    const token = FirestoreAuth.getAccessToken();
    const url = `${CONFIG.FIRESTORE_BASE_URL}/${collection}/${docId}`;

    const options = {
      method: 'get',
      headers: {
        'Authorization': 'Bearer ' + token,
        'Content-Type': 'application/json'
      },
      muteHttpExceptions: true
    };

    const response = UrlFetchApp.fetch(url, options);
    const code = response.getResponseCode();

    if (code === 200) {
      return JSON.parse(response.getContentText());
    } else if (code === 404) {
      return null;
    } else {
      throw new Error(`[FirestoreClient] getDocument failed (${code}): ${response.getContentText()}`);
    }
  },

  /**
   * Menjalankan structured query pada koleksi
   */
  runStructuredQuery: function(collectionId, structuredQuery) {
    const token = FirestoreAuth.getAccessToken();
    const url = `https://firestore.googleapis.com/v1/projects/${CONFIG.PROJECT_ID}/databases/(default)/documents:runQuery`;

    const payload = {
      structuredQuery: {
        from: [{ collectionId: collectionId }],
        ...structuredQuery
      }
    };

    const options = {
      method: 'post',
      headers: {
        'Authorization': 'Bearer ' + token,
        'Content-Type': 'application/json'
      },
      payload: JSON.stringify(payload),
      muteHttpExceptions: true
    };

    const response = UrlFetchApp.fetch(url, options);
    const code = response.getResponseCode();

    if (code === 200) {
      const results = JSON.parse(response.getContentText());
      const docs = [];
      for (let i = 0; i < results.length; i++) {
        if (results[i].document) {
          docs.push(results[i].document);
        }
      }
      return docs;
    } else {
      throw new Error(`[FirestoreClient] runStructuredQuery failed (${code}): ${response.getContentText()}`);
    }
  },

  /**
   * Menjalankan Atomic Batch Commit (writes array)
   */
  commit: function(writes) {
    const token = FirestoreAuth.getAccessToken();
    const url = `https://firestore.googleapis.com/v1/projects/${CONFIG.PROJECT_ID}/databases/(default)/documents:commit`;

    const payload = {
      writes: writes
    };

    const options = {
      method: 'post',
      headers: {
        'Authorization': 'Bearer ' + token,
        'Content-Type': 'application/json'
      },
      payload: JSON.stringify(payload),
      muteHttpExceptions: true
    };

    const response = UrlFetchApp.fetch(url, options);
    const code = response.getResponseCode();
    const body = response.getContentText();

    return {
      statusCode: code,
      body: body,
      isSuccess: code === 200
    };
  },

  /**
   * Mengambil daftar seluruh dokumen dalam satu koleksi (dengan paginasi otomatis)
   */
  listDocuments: function(collectionId, pageSize) {
    const token = FirestoreAuth.getAccessToken();
    const size = pageSize || 300;
    const baseUrl = `${CONFIG.FIRESTORE_BASE_URL}/${collectionId}`;
    let allDocs = [];
    let pageToken = null;

    do {
      let pageUrl = `${baseUrl}?pageSize=${size}&showMissing=true`;
      if (pageToken) {
        pageUrl += `&pageToken=${encodeURIComponent(pageToken)}`;
      }

      const options = {
        method: 'get',
        headers: {
          'Authorization': 'Bearer ' + token,
          'Content-Type': 'application/json'
        },
        muteHttpExceptions: true
      };

      const response = UrlFetchApp.fetch(pageUrl, options);
      const code = response.getResponseCode();

      if (code === 200) {
        const data = JSON.parse(response.getContentText());
        if (data.documents && Array.isArray(data.documents)) {
          allDocs = allDocs.concat(data.documents);
        }
        pageToken = data.nextPageToken || null;
      } else if (code === 404) {
        return [];
      } else {
        throw new Error(`[FirestoreClient] listDocuments failed (${code}): ${response.getContentText()}`);
      }
    } while (pageToken);

    return allDocs;
  },

  /**
   * Helper: Konversi object JavaScript biasa ke format typed fields Firestore
   */
  toFirestoreFields: function(obj) {
    const fields = {};
    for (const key in obj) {
      if (!obj.hasOwnProperty(key)) continue;
      fields[key] = this._toFirestoreValue(obj[key]);
    }
    return fields;
  },

  /**
   * Helper: Konversi typed fields Firestore ke object JavaScript biasa
   */
  fromFirestoreDocument: function(doc) {
    if (!doc || !doc.fields) return null;
    const result = {
      _id: doc.name.split('/').pop(),
      _name: doc.name,
      _createTime: doc.createTime,
      _updateTime: doc.updateTime
    };

    for (const key in doc.fields) {
      result[key] = this._fromFirestoreValue(doc.fields[key]);
    }
    return result;
  },

  _toFirestoreValue: function(val) {
    if (val === null || val === undefined) {
      return { nullValue: null };
    }
    if (typeof val === 'boolean') {
      return { booleanValue: val };
    }
    if (typeof val === 'number') {
      if (Number.isInteger(val)) {
        return { integerValue: val.toString() };
      }
      return { doubleValue: val };
    }
    if (typeof val === 'string') {
      // Deteksi ISO Timestamp string
      if (/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}/.test(val)) {
        return { timestampValue: val };
      }
      return { stringValue: val };
    }
    if (Array.isArray(val)) {
      return {
        arrayValue: {
          values: val.map(item => this._toFirestoreValue(item))
        }
      };
    }
    if (typeof val === 'object') {
      return {
        mapValue: {
          fields: this.toFirestoreFields(val)
        }
      };
    }
    return { stringValue: String(val) };
  },

  _fromFirestoreValue: function(valObj) {
    if (!valObj) return null;
    if ('stringValue' in valObj) return valObj.stringValue;
    if ('integerValue' in valObj) return parseInt(valObj.integerValue, 10);
    if ('doubleValue' in valObj) return valObj.doubleValue;
    if ('booleanValue' in valObj) return valObj.booleanValue;
    if ('timestampValue' in valObj) return valObj.timestampValue;
    if ('nullValue' in valObj) return null;
    if ('arrayValue' in valObj) {
      const arr = valObj.arrayValue.values || [];
      return arr.map(item => this._fromFirestoreValue(item));
    }
    if ('mapValue' in valObj) {
      const map = {};
      const fields = valObj.mapValue.fields || {};
      for (const k in fields) {
        map[k] = this._fromFirestoreValue(fields[k]);
      }
      return map;
    }
    return null;
  }
};
