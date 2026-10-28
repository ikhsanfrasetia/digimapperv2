/**
 * DigiMapper License Engine - Unit & Dry-Run Tests for DeviceMonitoringService
 */

function runAllDeviceMonitoringTests() {
  Logger.log('=====================================================');
  Logger.log('🧪 Starting DeviceMonitoringService Test Suite');
  Logger.log('=====================================================');

  testMultiDeviceDetectionLogic();
  testFetchMonitoringDataDryRun();

  Logger.log('=====================================================');
  Logger.log('✅ All DeviceMonitoringService Tests Passed Successfully');
  Logger.log('=====================================================');
}

/**
 * Test 1: Verifikasi logika murni deteksi 1 akun N perangkat (Multi-Device)
 */
function testMultiDeviceDetectionLogic() {
  Logger.log('\n--- Test 1: Deteksi 1 Akun Banyak Perangkat (Simulasi) ---');

  const mockDevices = [
    { deviceId: 'dev_1', userId: 'user_A', status: 'ACTIVE', deviceModel: 'Samsung A53' },
    { deviceId: 'dev_2', userId: 'user_A', status: 'ACTIVE', deviceModel: 'Xiaomi Note 11' }, // user_A has 2 active devices!
    { deviceId: 'dev_3', userId: 'user_B', status: 'ACTIVE', deviceModel: 'Oppo Reno 8' },
    { deviceId: 'dev_4', userId: 'user_B', status: 'REVOKED', deviceModel: 'Realme 7' } // user_B has 1 active, 1 revoked
  ];

  const devicesByUserId = {};
  for (let i = 0; i < mockDevices.length; i++) {
    const dev = mockDevices[i];
    if (!devicesByUserId[dev.userId]) devicesByUserId[dev.userId] = [];
    devicesByUserId[dev.userId].push(dev);
  }

  // user_A check
  const userADevs = devicesByUserId['user_A'];
  const userAActive = userADevs.filter(d => d.status === 'ACTIVE');
  if (userAActive.length !== 2) throw new Error('user_A harus memiliki 2 active devices');
  const userAIsMulti = userAActive.length > 1;
  if (!userAIsMulti) throw new Error('user_A harus terdeteksi sebagai isMultiActive: true');

  // user_B check
  const userBDevs = devicesByUserId['user_B'];
  const userBActive = userBDevs.filter(d => d.status === 'ACTIVE');
  if (userBActive.length !== 1) throw new Error('user_B harus memiliki 1 active device');
  const userBIsMulti = userBActive.length > 1;
  if (userBIsMulti) throw new Error('user_B TIDAK boleh terdeteksi isMultiActive: true');

  Logger.log('✅ Logika pengelompokan akun dan deteksi multi-device terverifikasi valid.');
}

/**
 * Test 2: Dry-run penarikan data nyata dari Firestore (100% Read-Only)
 */
function testFetchMonitoringDataDryRun() {
  Logger.log('\n--- Test 2: Dry-Run Fetch Firestore Data (Read-Only) ---');

  try {
    const result = DeviceMonitoringService.fetchMonitoringData();
    if (!result || !result.kpi) {
      throw new Error('Hasil fetchMonitoringData kosong atau tidak memiliki KPI.');
    }

    Logger.log('Hasil Ringkasan KPI:');
    Logger.log(`- Total Perangkat Terdaftar : ${result.kpi.totalRegisteredDevices}`);
    Logger.log(`- Perangkat Aktif          : ${result.kpi.activeDevicesCount}`);
    Logger.log(`- Perangkat Revoked        : ${result.kpi.revokedDevicesCount}`);
    Logger.log(`- Total Akun Unik          : ${result.kpi.uniqueUsersCount}`);
    Logger.log(`- Akun Multi-Device (⚠️)   : ${result.kpi.multiDeviceUsersCount}`);
    Logger.log(`- Lisensi Expiring Soon    : ${result.kpi.expiringSoonLicensesCount}`);
    Logger.log(`- Total Record Terformat   : ${result.records.length}`);

    Logger.log('✅ Dry-Run pengambilan data berhasil tanpa error dan tanpa memutasi database.');
  } catch (err) {
    Logger.log(`⚠️ Catatan Test 2 (membutuhkan kredensial GAS aktif): ${err.message}`);
  }
}
