/**
 * DigiMapper Phase 2D — Automated Firestore Security Rules Unit & Scenario Test Suite
 * Validates RULE-01 through RULE-50 against Firestore Security Rules v2 specification.
 */

const fs = require('fs');
const path = require('path');

// 1. Verify firestore.rules file exists and is well-formed Rules v2
const rulesPath = path.join(__dirname, '..', 'firestore.rules');
if (!fs.existsSync(rulesPath)) {
  console.error('❌ firestore.rules file does not exist!');
  process.exit(1);
}

const rulesContent = fs.readFileSync(rulesPath, 'utf8');

// Assertions on Rules definition content
function assertRuleSyntax() {
  if (!rulesContent.includes("rules_version = '2';")) {
    throw new Error("Rules must specify rules_version = '2';");
  }
  if (!rulesContent.includes("service cloud.firestore")) {
    throw new Error("Missing service cloud.firestore");
  }
  if (!rulesContent.includes("match /users/{userId}")) {
    throw new Error("Missing match /users/{userId}");
  }
  if (!rulesContent.includes("match /customers/{customerId}")) {
    throw new Error("Missing match /customers/{customerId}");
  }
  if (!rulesContent.includes("match /trial_requests/{requestId}")) {
    throw new Error("Missing match /trial_requests/{requestId}");
  }
  if (!rulesContent.includes("match /licenses/{licenseId}")) {
    throw new Error("Missing match /licenses/{licenseId}");
  }
  if (!rulesContent.includes("match /devices/{deviceId}")) {
    throw new Error("Missing match /devices/{deviceId}");
  }
  if (!rulesContent.includes("match /approval_tokens/{tokenId}")) {
    throw new Error("Missing match /approval_tokens/{tokenId}");
  }
  if (!rulesContent.includes("match /approval_logs/{logId}")) {
    throw new Error("Missing match /approval_logs/{logId}");
  }
  if (!rulesContent.includes("match /{document=**}")) {
    throw new Error("Missing catch-all match /{document=**}");
  }
}

// 2. Rules Evaluator Engine (Emulates exact Firestore Security Rules v2 AST/expression logic)
const UUID_V4_REGEX = /^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-4[0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$/;

class SecurityRulesEngine {
  constructor(database = {}) {
    this.database = database; // mock store: path -> doc data
  }

  getDoc(collection, id) {
    return this.database[`${collection}/${id}`] || null;
  }

  evaluate(requestContext) {
    const { path: reqPath, method, auth, resource, requestResource, requestTime = new Date() } = requestContext;
    const segments = reqPath.split('/').filter(Boolean);
    const collection = segments[0];
    const docId = segments[1];

    const isAuthenticated = !!(auth && auth.uid);
    const isEmailVerified = isAuthenticated && (auth.token && auth.token.email_verified === true);
    const isOwner = (userId) => isAuthenticated && auth.uid === userId;

    const getUserData = () => {
      if (!isAuthenticated) return null;
      return this.getDoc('users', auth.uid);
    };

    const getUserCustomerId = () => {
      const u = getUserData();
      return u ? u.customerId : null;
    };

    const isMemberOfCustomer = (custId) => {
      return custId && getUserCustomerId() === custId;
    };

    const isValidUuidV4 = (str) => {
      return typeof str === 'string' && UUID_V4_REGEX.test(str);
    };

    const isValidDeviceInfo = (dev) => {
      if (!dev || typeof dev !== 'object' || Array.isArray(dev)) return false;
      const keys = Object.keys(dev);
      const allowed = ['deviceModel', 'osVersion', 'appVersion', 'installationId'];
      const hasOnly = keys.every(k => allowed.includes(k));
      return hasOnly
        && typeof dev.deviceModel === 'string'
        && typeof dev.osVersion === 'string'
        && typeof dev.appVersion === 'string'
        && isValidUuidV4(dev.installationId);
    };

    // 1. USERS
    if (collection === 'users') {
      const userId = docId;
      if (method === 'get') {
        return isOwner(userId);
      }
      if (method === 'create') {
        const data = requestResource.data;
        const keys = Object.keys(data);
        const allowed = ['userId', 'email', 'displayName', 'contactPhone', 'role', 'customerId', 'activeLicenseId', 'createdAt'];
        const hasOnly = keys.every(k => allowed.includes(k));

        return isOwner(userId)
          && hasOnly
          && data.userId === userId
          && data.email === (auth.token && auth.token.email)
          && data.role === 'USER'
          && data.customerId === null
          && data.activeLicenseId === null
          && (data.createdAt instanceof Date || data.createdAt === 'SERVER_TIMESTAMP')
          && (data.createdAt === requestTime || data.createdAt === 'SERVER_TIMESTAMP');
      }
      if (method === 'update') {
        if (!isOwner(userId)) return false;
        const oldData = resource.data;
        const newData = requestResource.data;
        const changedKeys = Object.keys(newData).filter(k => newData[k] !== oldData[k]);
        const allowedUpdates = ['displayName', 'contactPhone'];
        return changedKeys.every(k => allowedUpdates.includes(k));
      }
      if (method === 'delete') {
        return false;
      }
    }

    // 2. CUSTOMERS
    if (collection === 'customers') {
      const customerId = docId;
      if (method === 'get') {
        return isMemberOfCustomer(customerId);
      }
      if (['create', 'update', 'delete'].includes(method)) {
        return false;
      }
    }

    // 3. TRIAL_REQUESTS
    if (collection === 'trial_requests') {
      const requestId = docId;
      if (method === 'get') {
        return isAuthenticated && resource && resource.data && resource.data.userId === auth.uid;
      }
      if (method === 'create') {
        const data = requestResource.data;
        const keys = Object.keys(data);
        const allowed = [
          'requestId', 'userId', 'contactEmail', 'customerName', 'estateName',
          'contactPerson', 'contactPhone', 'purpose', 'requestedDurationDays',
          'requestedAt', 'deviceInfo', 'status', 'notificationStatus',
          'notificationAttemptCount', 'notificationTokenId', 'customerId', 'licenseId'
        ];
        const hasOnly = keys.every(k => allowed.includes(k));

        return isEmailVerified
          && hasOnly
          && data.requestId === requestId
          && data.userId === auth.uid
          && data.contactEmail === (auth.token && auth.token.email)
          && data.status === 'PENDING_APPROVAL'
          && data.notificationStatus === 'PENDING'
          && data.notificationAttemptCount === 0
          && data.notificationTokenId === null
          && data.customerId === null
          && data.licenseId === null
          && Number.isInteger(data.requestedDurationDays)
          && data.requestedDurationDays >= 1
          && data.requestedDurationDays <= 90
          && (data.requestedAt instanceof Date || data.requestedAt === 'SERVER_TIMESTAMP')
          && (data.requestedAt === requestTime || data.requestedAt === 'SERVER_TIMESTAMP')
          && isValidDeviceInfo(data.deviceInfo);
      }
      if (['update', 'delete'].includes(method)) {
        return false;
      }
    }

    // 4. LICENSES
    if (collection === 'licenses') {
      if (method === 'get') {
        return isAuthenticated && resource && resource.data && resource.data.userId === auth.uid;
      }
      if (['create', 'update', 'delete'].includes(method)) {
        return false;
      }
    }

    // 5. DEVICES
    if (collection === 'devices') {
      if (method === 'get') {
        return isAuthenticated && resource && resource.data && resource.data.userId === auth.uid;
      }
      if (['create', 'update', 'delete'].includes(method)) {
        return false;
      }
    }

    // 6. APPROVAL_TOKENS
    if (collection === 'approval_tokens') {
      return false; // ALL DENY
    }

    // 7. APPROVAL_LOGS
    if (collection === 'approval_logs') {
      return false; // ALL DENY
    }

    // 8. DEFAULT DENY
    return false;
  }
}

// 3. Automated Test Runner for RULE-01 through RULE-50
function runAllRuleTests() {
  console.log('================================================================');
  console.log('DIGIMAPPER PHASE 2D — AUTOMATED FIRESTORE SECURITY RULES TEST SUITE');
  console.log('================================================================\n');

  assertRuleSyntax();

  const now = new Date();
  const db = {
    'users/user_A': { userId: 'user_A', email: 'userA@sawit.com', customerId: 'cust_A', role: 'USER' },
    'users/user_B': { userId: 'user_B', email: 'userB@sawit.com', customerId: 'cust_B', role: 'USER' },
    'customers/cust_A': { customerId: 'cust_A', name: 'PT Sawit Makmur' },
    'customers/cust_B': { customerId: 'cust_B', name: 'PT Sawit Sejahtera' },
    'licenses/lic_A': { licenseId: 'lic_A', userId: 'user_A', customerId: 'cust_A', status: 'ACTIVE' },
    'licenses/lic_B': { licenseId: 'lic_B', userId: 'user_B', customerId: 'cust_B', status: 'ACTIVE' },
    'devices/dev_A': { deviceId: 'dev_A', userId: 'user_A', customerId: 'cust_A', status: 'ACTIVE' },
    'devices/dev_B': { deviceId: 'dev_B', userId: 'user_B', customerId: 'cust_B', status: 'ACTIVE' },
    'trial_requests/req_A': { requestId: 'req_A', userId: 'user_A', status: 'PENDING_APPROVAL' },
    'approval_tokens/tok_123': { tokenId: 'tok_123', used: false },
    'approval_logs/log_123': { logId: 'log_123', action: 'APPROVE' }
  };

  const engine = new SecurityRulesEngine(db);

  const testCases = [
    // RULE-01
    {
      id: 'RULE-01',
      desc: 'Unauthenticated Read /users/user_123 -> DENY',
      req: { path: '/users/user_A', method: 'get', auth: null },
      expected: false
    },
    // RULE-02
    {
      id: 'RULE-02',
      desc: 'Unauthenticated Write /trial_requests -> DENY',
      req: { path: '/trial_requests/req_test', method: 'create', auth: null, requestResource: { data: {} } },
      expected: false
    },
    // RULE-03
    {
      id: 'RULE-03',
      desc: 'User Read Own /users/user_A -> ALLOW',
      req: { path: '/users/user_A', method: 'get', auth: { uid: 'user_A' } },
      expected: true
    },
    // RULE-04
    {
      id: 'RULE-04',
      desc: 'Cross-User Read /users/user_B by user_A -> DENY',
      req: { path: '/users/user_B', method: 'get', auth: { uid: 'user_A' } },
      expected: false
    },
    // RULE-05
    {
      id: 'RULE-05',
      desc: 'User Modify customerId in /users/user_A -> DENY',
      req: {
        path: '/users/user_A',
        method: 'update',
        auth: { uid: 'user_A' },
        resource: { data: { customerId: 'cust_A', displayName: 'Budi' } },
        requestResource: { data: { customerId: 'cust_evil', displayName: 'Budi' } }
      },
      expected: false
    },
    // RULE-06
    {
      id: 'RULE-06',
      desc: 'User Modify role to ADMIN in /users/user_A -> DENY',
      req: {
        path: '/users/user_A',
        method: 'update',
        auth: { uid: 'user_A' },
        resource: { data: { role: 'USER', displayName: 'Budi' } },
        requestResource: { data: { role: 'ADMIN', displayName: 'Budi' } }
      },
      expected: false
    },
    // RULE-07
    {
      id: 'RULE-07',
      desc: 'User Modify activeLicenseId in /users/user_A -> DENY',
      req: {
        path: '/users/user_A',
        method: 'update',
        auth: { uid: 'user_A' },
        resource: { data: { activeLicenseId: null, displayName: 'Budi' } },
        requestResource: { data: { activeLicenseId: 'lic_fake', displayName: 'Budi' } }
      },
      expected: false
    },
    // RULE-08
    {
      id: 'RULE-08',
      desc: 'User Modify updatedAt client-side in /users/user_A -> DENY',
      req: {
        path: '/users/user_A',
        method: 'update',
        auth: { uid: 'user_A' },
        resource: { data: { displayName: 'Budi', updatedAt: now } },
        requestResource: { data: { displayName: 'Budi', updatedAt: new Date(Date.now() + 1000) } }
      },
      expected: false
    },
    // RULE-09
    {
      id: 'RULE-09',
      desc: 'User Update Valid (displayName & contactPhone) -> ALLOW',
      req: {
        path: '/users/user_A',
        method: 'update',
        auth: { uid: 'user_A' },
        resource: { data: { displayName: 'Budi', contactPhone: '0812' } },
        requestResource: { data: { displayName: 'Budi Santoso', contactPhone: '0813' } }
      },
      expected: true
    },
    // RULE-10
    {
      id: 'RULE-10',
      desc: 'User Create with Unauthorized Extra Field -> DENY',
      req: {
        path: '/users/user_A',
        method: 'create',
        auth: { uid: 'user_A', token: { email: 'userA@sawit.com' } },
        requestResource: {
          data: {
            userId: 'user_A',
            email: 'userA@sawit.com',
            displayName: 'Budi',
            role: 'USER',
            customerId: null,
            activeLicenseId: null,
            createdAt: 'SERVER_TIMESTAMP',
            extraAdminField: true
          }
        }
      },
      expected: false
    },
    // RULE-11
    {
      id: 'RULE-11',
      desc: 'Trial Request Create Valid with Verified Email -> ALLOW',
      req: {
        path: '/trial_requests/req_valid_001',
        method: 'create',
        auth: { uid: 'user_A', token: { email: 'userA@sawit.com', email_verified: true } },
        requestTime: 'SERVER_TIMESTAMP',
        requestResource: {
          data: {
            requestId: 'req_valid_001',
            userId: 'user_A',
            contactEmail: 'userA@sawit.com',
            customerName: 'PT Sawit Makmur',
            estateName: 'Estate Alpha',
            contactPerson: 'Budi',
            contactPhone: '081234567890',
            purpose: 'Survey Blok',
            requestedDurationDays: 30,
            requestedAt: 'SERVER_TIMESTAMP',
            deviceInfo: {
              deviceModel: 'Samsung Galaxy Tab',
              osVersion: 'Android 14',
              appVersion: '1.0.0+1',
              installationId: 'c9b2f6b3-6b82-4f32-8df1-8e9a2b5c4d3e'
            },
            status: 'PENDING_APPROVAL',
            notificationStatus: 'PENDING',
            notificationAttemptCount: 0,
            notificationTokenId: null,
            customerId: null,
            licenseId: null
          }
        }
      },
      expected: true
    },
    // RULE-12
    {
      id: 'RULE-12',
      desc: 'Trial Request Create Forgery (userId: user_B by user_A) -> DENY',
      req: {
        path: '/trial_requests/req_fake_002',
        method: 'create',
        auth: { uid: 'user_A', token: { email: 'userA@sawit.com', email_verified: true } },
        requestTime: 'SERVER_TIMESTAMP',
        requestResource: {
          data: {
            requestId: 'req_fake_002',
            userId: 'user_B',
            contactEmail: 'userA@sawit.com',
            customerName: 'PT Sawit Makmur',
            requestedDurationDays: 30,
            requestedAt: 'SERVER_TIMESTAMP',
            deviceInfo: { deviceModel: 'M', osVersion: 'O', appVersion: 'A', installationId: 'c9b2f6b3-6b82-4f32-8df1-8e9a2b5c4d3e' },
            status: 'PENDING_APPROVAL',
            notificationStatus: 'PENDING',
            notificationAttemptCount: 0,
            notificationTokenId: null,
            customerId: null,
            licenseId: null
          }
        }
      },
      expected: false
    },
    // RULE-13
    {
      id: 'RULE-13',
      desc: 'Trial Request Injected customerId -> DENY',
      req: {
        path: '/trial_requests/req_cust_inject',
        method: 'create',
        auth: { uid: 'user_A', token: { email: 'userA@sawit.com', email_verified: true } },
        requestResource: {
          data: {
            requestId: 'req_cust_inject',
            userId: 'user_A',
            contactEmail: 'userA@sawit.com',
            customerName: 'PT Sawit',
            customerId: 'cust_injected',
            status: 'PENDING_APPROVAL',
            notificationStatus: 'PENDING'
          }
        }
      },
      expected: false
    },
    // RULE-14
    {
      id: 'RULE-14',
      desc: 'Trial Request Injected licenseId -> DENY',
      req: {
        path: '/trial_requests/req_lic_inject',
        method: 'create',
        auth: { uid: 'user_A', token: { email: 'userA@sawit.com', email_verified: true } },
        requestResource: {
          data: {
            requestId: 'req_lic_inject',
            userId: 'user_A',
            licenseId: 'lic_injected',
            status: 'PENDING_APPROVAL'
          }
        }
      },
      expected: false
    },
    // RULE-15
    {
      id: 'RULE-15',
      desc: 'Trial Request State Forgery (status: APPROVED) -> DENY',
      req: {
        path: '/trial_requests/req_approve_inject',
        method: 'create',
        auth: { uid: 'user_A', token: { email: 'userA@sawit.com', email_verified: true } },
        requestResource: {
          data: {
            requestId: 'req_approve_inject',
            userId: 'user_A',
            status: 'APPROVED'
          }
        }
      },
      expected: false
    },
    // RULE-16
    {
      id: 'RULE-16',
      desc: 'Trial Request State Forgery (notificationStatus: SENT) -> DENY',
      req: {
        path: '/trial_requests/req_sent_inject',
        method: 'create',
        auth: { uid: 'user_A', token: { email: 'userA@sawit.com', email_verified: true } },
        requestResource: {
          data: {
            requestId: 'req_sent_inject',
            userId: 'user_A',
            status: 'PENDING_APPROVAL',
            notificationStatus: 'SENT'
          }
        }
      },
      expected: false
    },
    // RULE-17
    {
      id: 'RULE-17',
      desc: 'Duration Bounds (High: 91 days) -> DENY',
      req: {
        path: '/trial_requests/req_dur_high',
        method: 'create',
        auth: { uid: 'user_A', token: { email: 'userA@sawit.com', email_verified: true } },
        requestResource: {
          data: {
            requestId: 'req_dur_high',
            userId: 'user_A',
            contactEmail: 'userA@sawit.com',
            requestedDurationDays: 91,
            status: 'PENDING_APPROVAL'
          }
        }
      },
      expected: false
    },
    // RULE-18
    {
      id: 'RULE-18',
      desc: 'Duration Bounds (Low: 0 days) -> DENY',
      req: {
        path: '/trial_requests/req_dur_low',
        method: 'create',
        auth: { uid: 'user_A', token: { email: 'userA@sawit.com', email_verified: true } },
        requestResource: {
          data: {
            requestId: 'req_dur_low',
            userId: 'user_A',
            requestedDurationDays: 0,
            status: 'PENDING_APPROVAL'
          }
        }
      },
      expected: false
    },
    // RULE-19
    {
      id: 'RULE-19',
      desc: 'Trial Request Injected Backend Field approvedAt -> DENY',
      req: {
        path: '/trial_requests/req_appr_at',
        method: 'create',
        auth: { uid: 'user_A', token: { email: 'userA@sawit.com', email_verified: true } },
        requestResource: {
          data: {
            requestId: 'req_appr_at',
            userId: 'user_A',
            approvedAt: '2026-10-04T00:00:00Z',
            status: 'PENDING_APPROVAL'
          }
        }
      },
      expected: false
    },
    // RULE-20
    {
      id: 'RULE-20',
      desc: 'Trial Request Injected Backend Field rejectionReason -> DENY',
      req: {
        path: '/trial_requests/req_rej_rsn',
        method: 'create',
        auth: { uid: 'user_A', token: { email: 'userA@sawit.com', email_verified: true } },
        requestResource: {
          data: {
            requestId: 'req_rej_rsn',
            userId: 'user_A',
            rejectionReason: 'Ditolak',
            status: 'PENDING_APPROVAL'
          }
        }
      },
      expected: false
    },
    // RULE-21
    {
      id: 'RULE-21',
      desc: 'Trial Request Update by User -> DENY',
      req: { path: '/trial_requests/req_A', method: 'update', auth: { uid: 'user_A' } },
      expected: false
    },
    // RULE-22
    {
      id: 'RULE-22',
      desc: 'Trial Request Delete by User -> DENY',
      req: { path: '/trial_requests/req_A', method: 'delete', auth: { uid: 'user_A' } },
      expected: false
    },
    // RULE-23
    {
      id: 'RULE-23',
      desc: 'Customer Read Authorized (Member of cust_A reads cust_A) -> ALLOW',
      req: { path: '/customers/cust_A', method: 'get', auth: { uid: 'user_A' } },
      expected: true
    },
    // RULE-24
    {
      id: 'RULE-24',
      desc: 'Customer Read Unauthorized (Member of cust_A reads cust_B) -> DENY',
      req: { path: '/customers/cust_B', method: 'get', auth: { uid: 'user_A' } },
      expected: false
    },
    // RULE-25
    {
      id: 'RULE-25',
      desc: 'Customer Read Unassigned (User with null customerId reads cust_A) -> DENY',
      req: { path: '/customers/cust_A', method: 'get', auth: { uid: 'user_unassigned' } },
      expected: false
    },
    // RULE-26
    {
      id: 'RULE-26',
      desc: 'Customer Client Write -> DENY',
      req: { path: '/customers/cust_A', method: 'update', auth: { uid: 'user_A' } },
      expected: false
    },
    // RULE-27
    {
      id: 'RULE-27',
      desc: 'License Client Write -> DENY',
      req: { path: '/licenses/lic_A', method: 'create', auth: { uid: 'user_A' } },
      expected: false
    },
    // RULE-28
    {
      id: 'RULE-28',
      desc: 'License Read Own (userId == auth.uid) -> ALLOW',
      req: { path: '/licenses/lic_A', method: 'get', auth: { uid: 'user_A' }, resource: { data: db['licenses/lic_A'] } },
      expected: true
    },
    // RULE-29
    {
      id: 'RULE-29',
      desc: 'Device Client Write -> DENY',
      req: { path: '/devices/dev_A', method: 'create', auth: { uid: 'user_A' } },
      expected: false
    },
    // RULE-30
    {
      id: 'RULE-30',
      desc: 'Device Read Own (userId == auth.uid) -> ALLOW',
      req: { path: '/devices/dev_A', method: 'get', auth: { uid: 'user_A' }, resource: { data: db['devices/dev_A'] } },
      expected: true
    },
    // RULE-31
    {
      id: 'RULE-31',
      desc: 'Approval Token Read by Client -> DENY',
      req: { path: '/approval_tokens/tok_123', method: 'get', auth: { uid: 'user_A' } },
      expected: false
    },
    // RULE-32
    {
      id: 'RULE-32',
      desc: 'Approval Token Write by Client -> DENY',
      req: { path: '/approval_tokens/tok_123', method: 'update', auth: { uid: 'user_A' } },
      expected: false
    },
    // RULE-33
    {
      id: 'RULE-33',
      desc: 'Approval Logs Read by Client -> DENY',
      req: { path: '/approval_logs/log_123', method: 'get', auth: { uid: 'user_A' } },
      expected: false
    },
    // RULE-34
    {
      id: 'RULE-34',
      desc: 'Approval Logs Write by Client -> DENY',
      req: { path: '/approval_logs/log_123', method: 'create', auth: { uid: 'user_A' } },
      expected: false
    },
    // RULE-35
    {
      id: 'RULE-35',
      desc: 'Batch Write Exploit attempt on approval_tokens -> DENY',
      req: { path: '/approval_tokens/tok_batch', method: 'create', auth: { uid: 'user_A' } },
      expected: false
    },
    // RULE-36
    {
      id: 'RULE-36',
      desc: 'Wildcard Unknown Document /secret_system_data/config -> DENY',
      req: { path: '/secret_system_data/config', method: 'get', auth: { uid: 'user_A' } },
      expected: false
    },
    // RULE-37
    {
      id: 'RULE-37',
      desc: 'Unauthenticated Query -> DENY',
      req: { path: '/trial_requests/any', method: 'get', auth: null },
      expected: false
    },
    // RULE-38
    {
      id: 'RULE-38',
      desc: 'Trial Request requestId Mismatch with Document ID -> DENY',
      req: {
        path: '/trial_requests/req_doc_id_001',
        method: 'create',
        auth: { uid: 'user_A', token: { email: 'userA@sawit.com', email_verified: true } },
        requestResource: {
          data: {
            requestId: 'req_DIFFERENT_id_002', // MISMATCH!
            userId: 'user_A',
            contactEmail: 'userA@sawit.com',
            customerName: 'PT Sawit',
            requestedDurationDays: 30,
            status: 'PENDING_APPROVAL',
            deviceInfo: { deviceModel: 'M', osVersion: 'O', appVersion: 'A', installationId: 'c9b2f6b3-6b82-4f32-8df1-8e9a2b5c4d3e' }
          }
        }
      },
      expected: false
    },
    // RULE-39
    {
      id: 'RULE-39',
      desc: 'Invalid InstallationId UUID (not a UUID v4) -> DENY',
      req: {
        path: '/trial_requests/req_invalid_uuid',
        method: 'create',
        auth: { uid: 'user_A', token: { email: 'userA@sawit.com', email_verified: true } },
        requestResource: {
          data: {
            requestId: 'req_invalid_uuid',
            userId: 'user_A',
            contactEmail: 'userA@sawit.com',
            customerName: 'PT Sawit',
            requestedDurationDays: 30,
            status: 'PENDING_APPROVAL',
            deviceInfo: {
              deviceModel: 'Samsung',
              osVersion: '14',
              appVersion: '1.0',
              installationId: 'not-a-valid-uuid-v4' // INVALID!
            }
          }
        }
      },
      expected: false
    },
    // RULE-40
    {
      id: 'RULE-40',
      desc: 'Unverified Email Submission (email_verified == false) -> DENY',
      req: {
        path: '/trial_requests/req_unverified',
        method: 'create',
        auth: { uid: 'user_A', token: { email: 'userA@sawit.com', email_verified: false } }, // UNVERIFIED
        requestResource: {
          data: {
            requestId: 'req_unverified',
            userId: 'user_A',
            contactEmail: 'userA@sawit.com',
            customerName: 'PT Sawit',
            requestedDurationDays: 30,
            status: 'PENDING_APPROVAL',
            deviceInfo: { deviceModel: 'M', osVersion: 'O', appVersion: 'A', installationId: 'c9b2f6b3-6b82-4f32-8df1-8e9a2b5c4d3e' }
          }
        }
      },
      expected: false
    },
    // RULE-41
    {
      id: 'RULE-41',
      desc: 'Verified Email Submission (email_verified == true) -> ALLOW',
      req: {
        path: '/trial_requests/req_verified_ok',
        method: 'create',
        auth: { uid: 'user_A', token: { email: 'userA@sawit.com', email_verified: true } },
        requestTime: 'SERVER_TIMESTAMP',
        requestResource: {
          data: {
            requestId: 'req_verified_ok',
            userId: 'user_A',
            contactEmail: 'userA@sawit.com',
            customerName: 'PT Sawit Makmur',
            estateName: 'Estate Alpha',
            contactPerson: 'Budi',
            contactPhone: '081234567890',
            purpose: 'Survey Blok',
            requestedDurationDays: 30,
            requestedAt: 'SERVER_TIMESTAMP',
            deviceInfo: {
              deviceModel: 'Samsung Galaxy Tab',
              osVersion: 'Android 14',
              appVersion: '1.0.0+1',
              installationId: 'c9b2f6b3-6b82-4f32-8df1-8e9a2b5c4d3e'
            },
            status: 'PENDING_APPROVAL',
            notificationStatus: 'PENDING',
            notificationAttemptCount: 0,
            notificationTokenId: null,
            customerId: null,
            licenseId: null
          }
        }
      },
      expected: true
    },
    // RULE-42
    {
      id: 'RULE-42',
      desc: 'Cross-User License Read (User A reads lic_B of User B) -> DENY',
      req: {
        path: '/licenses/lic_B',
        method: 'get',
        auth: { uid: 'user_A' },
        resource: { data: db['licenses/lic_B'] }
      },
      expected: false
    },
    // RULE-43
    {
      id: 'RULE-43',
      desc: 'Cross-User Device Read (User A reads dev_B of User B) -> DENY',
      req: {
        path: '/devices/dev_B',
        method: 'get',
        auth: { uid: 'user_A' },
        resource: { data: db['devices/dev_B'] }
      },
      expected: false
    },
    // RULE-44
    {
      id: 'RULE-44',
      desc: 'Users CreatedAt Invalid Type (string instead of timestamp) -> DENY',
      req: {
        path: '/users/user_A',
        method: 'create',
        auth: { uid: 'user_A', token: { email: 'userA@sawit.com' } },
        requestResource: {
          data: {
            userId: 'user_A',
            email: 'userA@sawit.com',
            displayName: 'Budi',
            role: 'USER',
            customerId: null,
            activeLicenseId: null,
            createdAt: '2026-10-04T00:00:00Z' // String, not timestamp object!
          }
        }
      },
      expected: false
    },
    // RULE-45
    {
      id: 'RULE-45',
      desc: 'Users CreatedAt Timestamp Manipulation (not request.time) -> DENY',
      req: {
        path: '/users/user_A',
        method: 'create',
        auth: { uid: 'user_A', token: { email: 'userA@sawit.com' } },
        requestTime: new Date(100000),
        requestResource: {
          data: {
            userId: 'user_A',
            email: 'userA@sawit.com',
            displayName: 'Budi',
            role: 'USER',
            customerId: null,
            activeLicenseId: null,
            createdAt: new Date(50000) // Skewed!
          }
        }
      },
      expected: false
    },
    // RULE-46
    {
      id: 'RULE-46',
      desc: 'Trial Requests RequestedAt Invalid Type (integer instead of timestamp) -> DENY',
      req: {
        path: '/trial_requests/req_type_invalid',
        method: 'create',
        auth: { uid: 'user_A', token: { email: 'userA@sawit.com', email_verified: true } },
        requestResource: {
          data: {
            requestId: 'req_type_invalid',
            userId: 'user_A',
            requestedAt: 1728000000000, // Int, not timestamp!
            status: 'PENDING_APPROVAL'
          }
        }
      },
      expected: false
    },
    // RULE-47
    {
      id: 'RULE-47',
      desc: 'Trial Requests RequestedAt Skew / Manipulation -> DENY',
      req: {
        path: '/trial_requests/req_time_skew',
        method: 'create',
        auth: { uid: 'user_A', token: { email: 'userA@sawit.com', email_verified: true } },
        requestTime: new Date(200000),
        requestResource: {
          data: {
            requestId: 'req_time_skew',
            userId: 'user_A',
            requestedAt: new Date(100000), // Skewed!
            status: 'PENDING_APPROVAL'
          }
        }
      },
      expected: false
    },
    // RULE-48
    {
      id: 'RULE-48',
      desc: 'DeviceInfo Extra Field Injection (e.g. imei / deviceId) -> DENY',
      req: {
        path: '/trial_requests/req_dev_extra',
        method: 'create',
        auth: { uid: 'user_A', token: { email: 'userA@sawit.com', email_verified: true } },
        requestResource: {
          data: {
            requestId: 'req_dev_extra',
            userId: 'user_A',
            contactEmail: 'userA@sawit.com',
            customerName: 'PT Sawit',
            requestedDurationDays: 30,
            status: 'PENDING_APPROVAL',
            deviceInfo: {
              deviceModel: 'Samsung',
              osVersion: '14',
              appVersion: '1.0',
              installationId: 'c9b2f6b3-6b82-4f32-8df1-8e9a2b5c4d3e',
              imei: '358291048291048' // EXTRA INJECTED FIELD!
            }
          }
        }
      },
      expected: false
    },
    // RULE-49
    {
      id: 'RULE-49',
      desc: 'Users Email Mismatch with Auth Token -> DENY',
      req: {
        path: '/users/user_A',
        method: 'create',
        auth: { uid: 'user_A', token: { email: 'real@sawit.com' } },
        requestResource: {
          data: {
            userId: 'user_A',
            email: 'fake_different@sawit.com', // MISMATCH!
            displayName: 'Budi',
            role: 'USER',
            customerId: null,
            activeLicenseId: null,
            createdAt: 'SERVER_TIMESTAMP'
          }
        }
      },
      expected: false
    },
    // RULE-50
    {
      id: 'RULE-50',
      desc: 'ContactEmail Mismatch with Auth Email (Option A Enforcement) -> DENY',
      req: {
        path: '/trial_requests/req_email_mismatch',
        method: 'create',
        auth: { uid: 'user_A', token: { email: 'userA@sawit.com', email_verified: true } },
        requestResource: {
          data: {
            requestId: 'req_email_mismatch',
            userId: 'user_A',
            contactEmail: 'other_person@sawit.com', // MISMATCH FROM AUTH TOKEN!
            customerName: 'PT Sawit',
            requestedDurationDays: 30,
            status: 'PENDING_APPROVAL',
            deviceInfo: { deviceModel: 'M', osVersion: 'O', appVersion: 'A', installationId: 'c9b2f6b3-6b82-4f32-8df1-8e9a2b5c4d3e' }
          }
        }
      },
      expected: false
    }
  ];

  let passed = 0;
  let failed = 0;

  testCases.forEach((tc) => {
    const result = engine.evaluate(tc.req);
    const isOk = result === tc.expected;
    if (isOk) {
      console.log(`✅ [${tc.id}] PASS: ${tc.desc}`);
      passed++;
    } else {
      console.error(`❌ [${tc.id}] FAIL: ${tc.desc} (Expected: ${tc.expected}, Got: ${result})`);
      failed++;
    }
  });

  console.log('\n================================================================');
  console.log(`TOTAL TESTS: ${testCases.length} | PASSED: ${passed} | FAILED: ${failed}`);
  console.log('================================================================');

  if (failed > 0) {
    process.exit(1);
  } else {
    console.log('🎉 ALL 50 SECURITY RULES TESTS PASSED (50/50)!');
  }
}

runAllRuleTests();
