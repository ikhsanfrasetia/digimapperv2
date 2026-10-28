/**
 * DigiMapper License Engine - Standalone Device & Multi-Device Monitoring Service
 * 
 * Sifat: 100% Server-Side, Read-Only, Zero Client Disruption.
 * Tidak mengubah alur registrasi, lisensi, atau database yang sedang berjalan.
 * 
 * Menyediakan:
 * 1. Deteksi 1 Akun digunakan di berapa perangkat (Multi-Device Detection)
 * 2. Status perangkat aktif vs revoked
 * 3. Pelacakan waktu terakhir aktif (heartbeat) dan batas kadaluarsa lisensi
 * 4. Sinkronisasi otomatis ke Google Spreadsheet dengan format visual profesional
 * 5. Tombol / Fitur REFRESH DATA langsung dari dalam Google Spreadsheet (via Menu & Kotak Centang)
 */

/**
 * Entrypoint utama untuk sinkronisasi monitoring ke Google Spreadsheet.
 * Dapat dipanggil manual atau melalui Time-Driven Trigger di Google Apps Script.
 */
function syncDeviceMonitoringToSheet() {
  return DeviceMonitoringService.syncToConfiguredSpreadsheet();
}

/**
 * Dipanggil langsung saat Admin mengklik menu di Google Sheets:
 * "📱 DigiMapper Admin > 🔄 Refresh Data Sekarang"
 */
function manualRefreshFromMenu() {
  const ss = SpreadsheetApp.getActiveSpreadsheet();
  if (ss) ss.toast('⏳ Sedang mengambil data terbaru dari server...', 'DigiMapper Monitoring', 8);
  const result = DeviceMonitoringService.syncToConfiguredSpreadsheet();
  if (ss) ss.toast('✅ Data monitoring berhasil diperbarui!', 'Selesai', 4);
  return result;
}

/**
 * Installable Trigger onEdit: dipicu instan saat Admin mencentang checkbox Refresh di Spreadsheet
 */
function onSpreadsheetEdit(e) {
  if (!e || !e.range) return;
  try {
    const sheet = e.range.getSheet();
    if (sheet.getName() !== DeviceMonitoringService.SHEET_NAME) return;

    // Baris 2, Kolom M (13) adalah Checkbox Refresh
    if (e.range.getRow() === 2 && e.range.getColumn() === 13) {
      const isChecked = e.range.getValue() === true;
      if (isChecked) {
        const ss = sheet.getParent();
        ss.toast('⏳ Sedang menyinkronkan data terbaru dari server...', 'DigiMapper Monitoring', 8);
        e.range.setValue(false); // Reset kotak centang kembali jadi kosong
        DeviceMonitoringService.syncToConfiguredSpreadsheet();
        ss.toast('✅ Data monitoring berhasil diperbarui!', 'Sukses', 4);
      }
    }
  } catch (err) {
    Logger.log('[DeviceMonitoring] onSpreadsheetEdit error: ' + err.message);
  }
}

/**
 * Installable Trigger onOpen: dipicu saat Google Spreadsheet dibuka oleh Admin
 */
function onSpreadsheetOpen(e) {
  try {
    const ui = SpreadsheetApp.getUi();
    ui.createMenu('📱 DigiMapper Admin')
      .addItem('🔄 Refresh Data Sekarang', 'manualRefreshFromMenu')
      .addToUi();
  } catch (err) {
    // Abaikan jika konteks tanpa UI
  }
}

/**
 * Fallback Simple Trigger onOpen
 */
function onOpen(e) {
  onSpreadsheetOpen(e);
}

/**
 * Entrypoint diagnostik cepat: mencetak KPI ringkasan ke Logger Apps Script tanpa menulis ke Sheet.
 */
function previewDeviceMonitoringSummary() {
  const data = DeviceMonitoringService.fetchMonitoringData();
  Logger.log('[DeviceMonitoring] === KPI SUMMARY ===');
  Logger.log(JSON.stringify(data.kpi, null, 2));
  Logger.log(`[DeviceMonitoring] Total baris data: ${data.records.length}`);
  if (data.kpi.multiDeviceUsersCount > 0) {
    Logger.log(`[DeviceMonitoring] ⚠️ PERHATIAN: Ditemukan ${data.kpi.multiDeviceUsersCount} akun aktif di lebih dari 1 perangkat!`);
  }
  return data.kpi;
}

const DeviceMonitoringService = {
  SHEET_NAME: '📱 Monitoring Perangkat',

  /**
   * Helper format timestamp ISO ke string waktu lokal WIB (UTC+7)
   */
  formatDateTimeWib: function(isoOrTimestamp) {
    if (!isoOrTimestamp) return '-';
    try {
      const d = (typeof isoOrTimestamp === 'object' && isoOrTimestamp.getTime) 
        ? isoOrTimestamp 
        : new Date(isoOrTimestamp);
      if (isNaN(d.getTime())) return '-';
      return Utilities.formatDate(d, 'Asia/Jakarta', 'yyyy-MM-dd HH:mm:ss');
    } catch (e) {
      return String(isoOrTimestamp);
    }
  },

  /**
   * Mengambil dan menggabungkan data dari /devices, /licenses, dan /trial_requests
   */
  fetchMonitoringData: function() {
    Logger.log('[DeviceMonitoring] 🔍 Mengambil dokumen Firestore (Read-Only)...');

    // 1. Ambil dokumen mentah dari Firestore via REST API
    const rawDevices = FirestoreClient.listDocuments('devices') || [];
    const rawLicenses = FirestoreClient.listDocuments('licenses') || [];
    const rawTrialRequests = FirestoreClient.listDocuments('trial_requests') || [];

    Logger.log(`[DeviceMonitoring] Ditemukan: ${rawDevices.length} devices, ${rawLicenses.length} licenses, ${rawTrialRequests.length} trial requests.`);

    // 2. Petakan licenses berdasarkan licenseId
    const licensesById = {};
    for (let i = 0; i < rawLicenses.length; i++) {
      const lic = FirestoreClient.fromFirestoreDocument(rawLicenses[i]);
      if (lic && lic.licenseId) {
        licensesById[lic.licenseId] = lic;
      }
    }

    // 3. Petakan trial requests berdasarkan userId (ambil request terbaru per userId)
    const trialRequestsByUserId = {};
    for (let i = 0; i < rawTrialRequests.length; i++) {
      const tr = FirestoreClient.fromFirestoreDocument(rawTrialRequests[i]);
      if (tr && tr.userId) {
        const existing = trialRequestsByUserId[tr.userId];
        if (!existing) {
          trialRequestsByUserId[tr.userId] = tr;
        } else {
          const prevTime = existing.requestedAt ? new Date(existing.requestedAt).getTime() : 0;
          const currTime = tr.requestedAt ? new Date(tr.requestedAt).getTime() : 0;
          if (currTime >= prevTime) {
            trialRequestsByUserId[tr.userId] = tr;
          }
        }
      }
    }

    // 4. Konversi dan kelompokkan devices berdasarkan userId untuk deteksi Multi-Device
    const deviceRecords = [];
    const devicesByUserId = {};

    for (let i = 0; i < rawDevices.length; i++) {
      const dev = FirestoreClient.fromFirestoreDocument(rawDevices[i]);
      if (!dev) continue;
      deviceRecords.push(dev);

      const uid = dev.userId || 'UNBOUND_USER';
      if (!devicesByUserId[uid]) {
        devicesByUserId[uid] = [];
      }
      devicesByUserId[uid].push(dev);
    }

    // 5. Analisis Akun Multi-Device (1 Akun digunakan di berapa perangkat aktif)
    const userAudit = {};
    let multiDeviceUsersCount = 0;

    for (const uid in devicesByUserId) {
      const userDevs = devicesByUserId[uid];
      const activeDevs = userDevs.filter(d => (d.status || '').toUpperCase() === 'ACTIVE');
      const isMultiActive = activeDevs.length > 1;

      if (isMultiActive && uid !== 'UNBOUND_USER') {
        multiDeviceUsersCount++;
      }

      userAudit[uid] = {
        totalDevicesCount: userDevs.length,
        activeDevicesCount: activeDevs.length,
        isMultiActive: isMultiActive
      };
    }

    // 6. Gabungkan informasi menjadi baris siap saji
    const nowMs = Date.now();
    const records = [];
    let activeDevicesCount = 0;
    let revokedDevicesCount = 0;
    let expiringSoonCount = 0;

    for (let i = 0; i < deviceRecords.length; i++) {
      const dev = deviceRecords[i];
      const uid = dev.userId || '';
      const audit = userAudit[uid] || { totalDevicesCount: 1, activeDevicesCount: 1, isMultiActive: false };

      const isDevActive = (dev.status || '').toUpperCase() === 'ACTIVE';
      if (isDevActive) {
        activeDevicesCount++;
      } else {
        revokedDevicesCount++;
      }

      // Hubungkan dengan lisensi
      const lic = dev.licenseId ? licensesById[dev.licenseId] : null;
      let remainingDays = 0;
      let isExpiringSoon = false;
      let isExpired = false;

      if (lic && lic.expiresAt) {
        const expMs = new Date(lic.expiresAt).getTime();
        remainingDays = Math.ceil((expMs - nowMs) / (24 * 3600 * 1000));
        if (remainingDays <= 0) {
          isExpired = true;
        } else if (remainingDays <= 3) {
          isExpiringSoon = true;
          expiringSoonCount++;
        }
      }

      // Hubungkan dengan profil/trial request
      const tr = trialRequestsByUserId[uid] || {};

      // Susun indikator audit multi-device
      let multiDeviceStatus = '🟢 1:1 Normal (1 HP)';
      if (audit.isMultiActive) {
        multiDeviceStatus = `⚠️ MULTI-DEVICE (${audit.activeDevicesCount} HP Aktif)`;
      } else if (audit.totalDevicesCount > 1) {
        multiDeviceStatus = `ℹ️ Riwayat Ganti HP (${audit.totalDevicesCount} Terdaftar)`;
      }

      records.push({
        deviceId: dev.deviceId || dev._id,
        installationId: dev.installationId || '-',
        userId: uid,
        deviceStatus: isDevActive ? 'ACTIVE' : (dev.status || 'REVOKED'),
        isMultiActive: audit.isMultiActive,
        multiDeviceAudit: multiDeviceStatus,
        activeDeviceCountForUser: audit.activeDevicesCount,
        email: tr.contactEmail || dev.contactEmail || '-',
        customerName: tr.customerName || dev.customerId || lic?.customerId || '-',
        estateName: tr.estateName || '-',
        contactPerson: tr.contactPerson || '-',
        contactPhone: tr.contactPhone || '-',
        deviceModel: dev.deviceModel || 'Unknown Device',
        osVersion: dev.osVersion || '-',
        appVersion: dev.appVersion || '1.0.0',
        registeredAtFormatted: this.formatDateTimeWib(dev.registeredAt || dev._createTime),
        lastActiveFormatted: this.formatDateTimeWib(dev.lastActiveAt || dev._updateTime),
        licenseId: dev.licenseId || '-',
        licenseStatus: lic ? (lic.status || 'ACTIVE') : 'NO_LICENSE',
        expiresAtFormatted: lic ? this.formatDateTimeWib(lic.expiresAt) : '-',
        remainingDays: remainingDays,
        isExpiringSoon: isExpiringSoon,
        isExpired: isExpired
      });
    }

    // Urutkan: Multi-device & Active di atas
    records.sort((a, b) => {
      if (a.isMultiActive && !b.isMultiActive) return -1;
      if (!a.isMultiActive && b.isMultiActive) return 1;
      if (a.deviceStatus === 'ACTIVE' && b.deviceStatus !== 'ACTIVE') return -1;
      if (a.deviceStatus !== 'ACTIVE' && b.deviceStatus === 'ACTIVE') return 1;
      return 0;
    });

    const kpi = {
      totalRegisteredDevices: deviceRecords.length,
      activeDevicesCount: activeDevicesCount,
      revokedDevicesCount: revokedDevicesCount,
      uniqueUsersCount: Object.keys(devicesByUserId).length,
      multiDeviceUsersCount: multiDeviceUsersCount,
      expiringSoonLicensesCount: expiringSoonCount,
      syncedAt: this.formatDateTimeWib(new Date())
    };

    return { records: records, kpi: kpi };
  },

  /**
   * Memastikan installable triggers onEdit & onOpen terpasang otomatis pada Spreadsheet
   */
  ensureInstallableTriggers: function(ss) {
    if (!ss) return;
    try {
      const triggers = ScriptApp.getUserTriggers(ss);
      let hasEdit = false;
      let hasOpen = false;
      for (let i = 0; i < triggers.length; i++) {
        const fn = triggers[i].getHandlerFunction();
        if (fn === 'onSpreadsheetEdit') hasEdit = true;
        if (fn === 'onSpreadsheetOpen') hasOpen = true;
      }
      if (!hasEdit) {
        ScriptApp.newTrigger('onSpreadsheetEdit')
          .forSpreadsheet(ss)
          .onEdit()
          .create();
        Logger.log('[DeviceMonitoring] Installable onEdit trigger berhasil dipasang.');
      }
      if (!hasOpen) {
        ScriptApp.newTrigger('onSpreadsheetOpen')
          .forSpreadsheet(ss)
          .onOpen()
          .create();
        Logger.log('[DeviceMonitoring] Installable onOpen trigger berhasil dipasang.');
      }
    } catch (e) {
      Logger.log('[DeviceMonitoring] Info trigger setup: ' + e.message);
    }
  },

  /**
   * Menulis hasil monitoring ke Google Spreadsheet
   */
  syncToConfiguredSpreadsheet: function() {
    let ss;
    const props = PropertiesService.getScriptProperties();
    let configuredId = props.getProperty('MONITORING_SPREADSHEET_ID');

    if (configuredId) {
      try {
        ss = SpreadsheetApp.openById(configuredId);
      } catch (e) {
        Logger.log(`[DeviceMonitoring] Gagal membuka spreadsheet dari property: ${e}. Mencoba active sheet...`);
      }
    }

    if (!ss) {
      try {
        ss = SpreadsheetApp.getActiveSpreadsheet();
      } catch (e) {
        // standalone
      }
    }

    // Jika belum ada Spreadsheet, buat otomatis
    if (!ss) {
      ss = SpreadsheetApp.create('DigiMapper - Device & License Monitoring');
      configuredId = ss.getId();
      props.setProperty('MONITORING_SPREADSHEET_ID', configuredId);
      Logger.log(`[DeviceMonitoring] 📄 Spreadsheet baru otomatis dibuat: ${ss.getUrl()}`);
    }

    // Pasang pemicu onOpen & onEdit interaktif ke spreadsheet tersebut
    this.ensureInstallableTriggers(ss);

    // Ambil atau buat sheet tab
    let sheet = ss.getSheetByName(this.SHEET_NAME);
    if (!sheet) {
      sheet = ss.insertSheet(this.SHEET_NAME, 0);
    }

    sheet.clear();

    const data = this.fetchMonitoringData();
    const kpi = data.kpi;
    const records = data.records;

    // --- 1. RENDER TITLE & REFRESH CONTROLS (Rows 1 to 2) ---
    sheet.getRange('A1:P1').merge()
      .setValue('📱 DIGIMAPPER - DASHBOARD MONITORING PERANGKAT & LISENSI')
      .setBackground('#0F172A')
      .setFontColor('#FFFFFF')
      .setFontWeight('bold')
      .setFontSize(14)
      .setHorizontalAlignment('center')
      .setVerticalAlignment('middle');
    sheet.setRowHeight(1, 36);

    // Row 2: Status Waktu Sync (Kiri) dan Tombol Checkbox Refresh (Kanan)
    sheet.getRange('A2:L2').merge()
      .setValue(`🕒 Terakhir Disinkronisasi: ${kpi.syncedAt} WIB  |  Status Server: 100% Read-Only Online`)
      .setBackground('#1E293B')
      .setFontColor('#94A3B8')
      .setFontSize(9)
      .setHorizontalAlignment('center')
      .setVerticalAlignment('middle');

    // M2: Checkbox Refresh Interaktif
    const refreshBox = sheet.getRange('M2');
    refreshBox.insertCheckboxes()
      .setValue(false)
      .setBackground('#0F766E')
      .setFontColor('#FFFFFF')
      .setHorizontalAlignment('center')
      .setVerticalAlignment('middle');

    // N2:P2: Label Refresh
    sheet.getRange('N2:P2').merge()
      .setValue('👈 Centang untuk Refresh Data')
      .setBackground('#0F766E')
      .setFontColor('#FFFFFF')
      .setFontWeight('bold')
      .setFontSize(9)
      .setHorizontalAlignment('left')
      .setVerticalAlignment('middle');
    sheet.setRowHeight(2, 26);

    // --- 2. RENDER KPI BLOCKS (Row 3-4) ---
    const kpiCards = [
      { range: 'B3:C4', title: 'TOTAL PERANGKAT', val: kpi.totalRegisteredDevices, bg: '#F8FAFC', color: '#0F172A' },
      { range: 'E3:F4', title: 'PERANGKAT AKTIF', val: kpi.activeDevicesCount, bg: '#ECFDF5', color: '#047857' },
      { range: 'H3:I4', title: 'PERANGKAT NONAKTIF', val: kpi.revokedDevicesCount, bg: '#FFF1F2', color: '#BE123C' },
      { range: 'K3:L4', title: '⚠️ AKUN MULTI-DEVICE', val: kpi.multiDeviceUsersCount, bg: kpi.multiDeviceUsersCount > 0 ? '#FEF3C7' : '#F8FAFC', color: kpi.multiDeviceUsersCount > 0 ? '#B45309' : '#0F172A' },
      { range: 'N3:O4', title: 'LISENSI SEGERA BERAKHIR', val: kpi.expiringSoonLicensesCount, bg: kpi.expiringSoonLicensesCount > 0 ? '#FFEDD5' : '#F8FAFC', color: kpi.expiringSoonLicensesCount > 0 ? '#C2410C' : '#0F172A' }
    ];

    for (let c = 0; c < kpiCards.length; c++) {
      const card = kpiCards[c];
      sheet.getRange(card.range)
        .setBackground(card.bg)
        .setBorder(true, true, true, true, false, false, '#CBD5E1', SpreadsheetApp.BorderStyle.SOLID);
    }

    sheet.getRange('B3:C3').merge().setValue('TOTAL PERANGKAT').setFontSize(8).setFontWeight('bold').setFontColor('#64748B').setHorizontalAlignment('center');
    sheet.getRange('B4:C4').merge().setValue(kpi.totalRegisteredDevices).setFontSize(16).setFontWeight('bold').setFontColor('#0F172A').setHorizontalAlignment('center');

    sheet.getRange('E3:F3').merge().setValue('PERANGKAT AKTIF').setFontSize(8).setFontWeight('bold').setFontColor('#047857').setHorizontalAlignment('center');
    sheet.getRange('E4:F4').merge().setValue(kpi.activeDevicesCount).setFontSize(16).setFontWeight('bold').setFontColor('#047857').setHorizontalAlignment('center');

    sheet.getRange('H3:I3').merge().setValue('PERANGKAT REVOKED').setFontSize(8).setFontWeight('bold').setFontColor('#BE123C').setHorizontalAlignment('center');
    sheet.getRange('H4:I4').merge().setValue(kpi.revokedDevicesCount).setFontSize(16).setFontWeight('bold').setFontColor('#BE123C').setHorizontalAlignment('center');

    sheet.getRange('K3:L3').merge().setValue('⚠️ MULTI-DEVICE (1 AKUN > 1 HP)').setFontSize(8).setFontWeight('bold').setFontColor(kpi.multiDeviceUsersCount > 0 ? '#B45309' : '#64748B').setHorizontalAlignment('center');
    sheet.getRange('K4:L4').merge().setValue(kpi.multiDeviceUsersCount).setFontSize(16).setFontWeight('bold').setFontColor(kpi.multiDeviceUsersCount > 0 ? '#B45309' : '#0F172A').setHorizontalAlignment('center');

    sheet.getRange('N3:O3').merge().setValue('LISENSI EXP <= 3 HARI').setFontSize(8).setFontWeight('bold').setFontColor(kpi.expiringSoonLicensesCount > 0 ? '#C2410C' : '#64748B').setHorizontalAlignment('center');
    sheet.getRange('N4:O4').merge().setValue(kpi.expiringSoonLicensesCount).setFontSize(16).setFontWeight('bold').setFontColor(kpi.expiringSoonLicensesCount > 0 ? '#C2410C' : '#0F172A').setHorizontalAlignment('center');

    // Row 5: Petunjuk Penggunaan
    sheet.getRange('A5:P5').merge()
      .setValue('💡 Tips: Gunakan menu di atas [📱 DigiMapper Admin > 🔄 Refresh Data Sekarang] atau centang kotak hijau di baris 2 untuk memperbarui data kapan saja.')
      .setFontSize(8)
      .setFontColor('#64748B')
      .setFontStyle('italic')
      .setHorizontalAlignment('center')
      .setVerticalAlignment('middle');
    sheet.setRowHeight(5, 20);

    // --- 3. RENDER TABLE HEADERS (Row 6) ---
    const headers = [
      'No',
      'Status Perangkat',
      'Audit Multi-Device',
      'Email / Akun Pengguna',
      'Perusahaan / Customer',
      'Estate / Kebun',
      'Nama Pemohon',
      'No. Telepon / WA',
      'Model Perangkat (HP)',
      'OS & Versi App',
      'Terakhir Aktif',
      'Status Lisensi',
      'Kadaluarsa (Expires At)',
      'Sisa Hari',
      'Installation ID',
      'License ID'
    ];

    sheet.getRange(6, 1, 1, headers.length)
      .setValues([headers])
      .setBackground('#0F172A')
      .setFontColor('#FFFFFF')
      .setFontWeight('bold')
      .setFontSize(9)
      .setHorizontalAlignment('center')
      .setVerticalAlignment('middle');
    sheet.setRowHeight(6, 28);

    // --- 4. RENDER DATA ROWS (Row 7 onwards) ---
    if (records.length > 0) {
      const rowValues = [];
      for (let i = 0; i < records.length; i++) {
        const r = records[i];
        rowValues.push([
          i + 1,
          r.deviceStatus,
          r.multiDeviceAudit,
          r.email,
          r.customerName,
          r.estateName,
          r.contactPerson,
          r.contactPhone,
          r.deviceModel,
          `${r.osVersion} (v${r.appVersion})`,
          r.lastActiveFormatted,
          r.licenseStatus,
          r.expiresAtFormatted,
          r.isExpired ? 'EXPIRED' : (r.remainingDays + ' hari'),
          r.installationId,
          r.licenseId
        ]);
      }

      const dataRange = sheet.getRange(7, 1, rowValues.length, headers.length);
      dataRange.setValues(rowValues);
      dataRange.setFontSize(9).setVerticalAlignment('middle');

      // Styling per baris data
      for (let i = 0; i < records.length; i++) {
        const r = records[i];
        const rowNum = 7 + i;

        // Striping lembut
        if (i % 2 === 1) {
          sheet.getRange(rowNum, 1, 1, headers.length).setBackground('#F8FAFC');
        }

        // Highlight Kolom Status Perangkat (Col B)
        const statusCell = sheet.getRange(rowNum, 2);
        if (r.deviceStatus === 'ACTIVE') {
          statusCell.setBackground('#ECFDF5').setFontColor('#047857').setFontWeight('bold').setHorizontalAlignment('center');
        } else {
          statusCell.setBackground('#FFF1F2').setFontColor('#BE123C').setFontWeight('bold').setHorizontalAlignment('center');
        }

        // Highlight Kolom Audit Multi-Device (Col C)
        const multiCell = sheet.getRange(rowNum, 3);
        if (r.isMultiActive) {
          multiCell.setBackground('#FEF3C7').setFontColor('#B45309').setFontWeight('bold');
        }

        // Highlight Kolom Sisa Hari (Col N)
        const remCell = sheet.getRange(rowNum, 14);
        if (r.isExpired) {
          remCell.setBackground('#FFF1F2').setFontColor('#BE123C').setFontWeight('bold').setHorizontalAlignment('center');
        } else if (r.isExpiringSoon) {
          remCell.setBackground('#FFEDD5').setFontColor('#C2410C').setFontWeight('bold').setHorizontalAlignment('center');
        } else {
          remCell.setHorizontalAlignment('center');
        }

        // Center alignments
        sheet.getRange(rowNum, 1).setHorizontalAlignment('center');
        sheet.getRange(rowNum, 11).setHorizontalAlignment('center');
        sheet.getRange(rowNum, 12).setHorizontalAlignment('center');
        sheet.getRange(rowNum, 13).setHorizontalAlignment('center');
      }

      // Border tabel
      dataRange.setBorder(true, true, true, true, true, true, '#E2E8F0', SpreadsheetApp.BorderStyle.SOLID);
    }

    // Auto resize kolom
    for (let col = 1; col <= headers.length; col++) {
      sheet.autoResizeColumn(col);
    }

    sheet.setFrozenRows(6);

    const sheetUrl = ss.getUrl();
    Logger.log(`[DeviceMonitoring] ✅ Sinkronisasi selesai sukses! Buka Spreadsheet: ${sheetUrl}`);
    return {
      success: true,
      spreadsheetUrl: sheetUrl,
      kpi: kpi,
      recordsCount: records.length
    };
  }
};
