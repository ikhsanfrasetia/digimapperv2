/**
 * DigiMapper License Engine - Email Notification Service
 * Renders XSS-sanitized HTML email notifications and sends via GmailApp.
 * 
 * NOTE (Phase 2B): Approval tokens and action buttons are strictly excluded from emails
 * until Phase 2C Web App is deployed.
 */

const EmailService = {
  /**
   * Sanitasi string terhadap karakter XSS HTML
   */
  escapeHtml: function(str) {
    if (str === null || str === undefined) return '';
    return String(str)
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;')
      .replace(/'/g, '&#039;');
  },

  /**
   * Sanitasi string untuk subject email (mencegah header injection)
   */
  sanitizeSubject: function(str) {
    if (!str) return '';
    return String(str).replace(/[\r\n\t]+/g, ' ').trim();
  },

  /**
   * Menyusun template HTML email notifikasi permohonan trial baru
   */
  buildNotificationEmailHtml: function(data) {
    const customerName = this.escapeHtml(data.customerName || 'N/A');
    const estateName = this.escapeHtml(data.estateName || '-');
    const contactPerson = this.escapeHtml(data.contactPerson || '-');
    const contactEmail = this.escapeHtml(data.contactEmail || 'N/A');
    const contactPhone = this.escapeHtml(data.contactPhone || '-');
    const requestId = this.escapeHtml(data.requestId || 'N/A');
    const purpose = this.escapeHtml(data.purpose || '-');
    const requestedDuration = this.escapeHtml(String(data.requestedDurationDays || 30));
    const requestedAt = this.escapeHtml(data.requestedAt || new Date().toISOString());

    const deviceInfo = data.deviceInfo || {};
    const deviceModel = this.escapeHtml(deviceInfo.deviceModel || 'Unknown');
    const osVersion = this.escapeHtml(deviceInfo.osVersion || '-');
    const appVersion = this.escapeHtml(deviceInfo.appVersion || '1.0.0+1');

    let webAppUrl = '';
    try {
      const props = PropertiesService.getScriptProperties();
      webAppUrl = (props && props.getProperty('WEBAPP_URL')) || (typeof CONFIG !== 'undefined' && CONFIG.WEBAPP_URL) || '';
    } catch (e) {
      webAppUrl = (typeof CONFIG !== 'undefined' && CONFIG.WEBAPP_URL) || '';
    }

    let actionButtonHtml = '';
    if (webAppUrl && data.notificationTokenId) {
      const reviewUrl = `${webAppUrl}?token=${encodeURIComponent(data.notificationTokenId)}`;
      actionButtonHtml = `
      <div style="text-align: center; margin: 28px 0 12px 0;">
        <a href="${reviewUrl}" target="_blank" style="background-color: #10B981; color: #FFFFFF; font-weight: 700; font-size: 14px; padding: 12px 28px; text-decoration: none; border-radius: 8px; display: inline-block; box-shadow: 0 4px 6px -1px rgba(16, 185, 129, 0.4);">
          🔍 REVIEW &amp; TERBITKAN LISENSI
        </a>
      </div>
      `;
    }

    return `
<!DOCTYPE html>
<html lang="id">
<head>
  <meta charset="UTF-8">
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; background-color: #F1F5F9; color: #1E293B; margin: 0; padding: 24px 12px; }
    .card { max-width: 600px; margin: 0 auto; background: #FFFFFF; border-radius: 12px; overflow: hidden; box-shadow: 0 4px 6px -1px rgba(0, 0, 0, 0.1), 0 2px 4px -2px rgba(0, 0, 0, 0.1); border: 1px solid #E2E8F0; }
    .header { background: #0F172A; padding: 24px 28px; text-align: left; border-bottom: 3px solid #10B981; }
    .header h1 { color: #FFFFFF; font-size: 20px; margin: 0; font-weight: 700; letter-spacing: 0.5px; }
    .header p { color: #94A3B8; font-size: 13px; margin: 6px 0 0 0; }
    .content { padding: 28px; }
    .badge { display: inline-block; background: #ECFDF5; color: #059669; font-size: 11px; font-weight: 700; padding: 4px 8px; border-radius: 6px; text-transform: uppercase; margin-bottom: 16px; border: 1px solid #A7F3D0; }
    .section-title { font-size: 12px; font-weight: 700; color: #64748B; text-transform: uppercase; letter-spacing: 0.5px; margin: 20px 0 8px 0; border-bottom: 1px solid #E2E8F0; padding-bottom: 4px; }
    .info-table { width: 100%; border-collapse: collapse; margin-bottom: 12px; }
    .info-table td { padding: 7px 0; font-size: 13.5px; vertical-align: top; }
    .info-table .label { width: 36%; color: #64748B; font-weight: 500; }
    .info-table .value { width: 64%; color: #0F172A; font-weight: 600; }
    .purpose-box { background: #F8FAFC; border-left: 3px solid #3B82F6; padding: 12px 14px; font-size: 13px; color: #334155; border-radius: 0 6px 6px 0; margin-top: 8px; font-style: italic; }
    .footer { background: #F8FAFC; padding: 18px 28px; text-align: center; font-size: 12px; color: #64748B; border-top: 1px solid #E2E8F0; line-height: 1.5; }
  </style>
</head>
<body>
  <div class="card">
    <div class="header">
      <h1>🌿 DigiMapper License Engine</h1>
      <p>Notifikasi Permohonan Lisensi Trial Baru</p>
    </div>
    <div class="content">
      <span class="badge">Menunggu Review Admin</span>

      <div class="section-title">Informasi Pemohon &amp; Perusahaan</div>
      <table class="info-table">
        <tr><td class="label">ID Permohonan</td><td class="value">${requestId}</td></tr>
        <tr><td class="label">Nama Perusahaan</td><td class="value">${customerName}</td></tr>
        <tr><td class="label">Estate / Lokasi</td><td class="value">${estateName}</td></tr>
        <tr><td class="label">Nama Kontak</td><td class="value">${contactPerson}</td></tr>
        <tr><td class="label">Email Pemohon</td><td class="value"><a href="mailto:${contactEmail}" style="color: #059669; text-decoration: none;">${contactEmail}</a></td></tr>
        <tr><td class="label">No. Telepon / WA</td><td class="value">${contactPhone}</td></tr>
      </table>

      <div class="section-title">Informasi Perangkat &amp; Aplikasi</div>
      <table class="info-table">
        <tr><td class="label">Model Perangkat</td><td class="value">${deviceModel}</td></tr>
        <tr><td class="label">Sistem Operasi</td><td class="value">${osVersion}</td></tr>
        <tr><td class="label">Versi DigiMapper</td><td class="value">${appVersion}</td></tr>
        <tr><td class="label">Durasi Diajukan</td><td class="value">${requestedDuration} Hari</td></tr>
        <tr><td class="label">Waktu Pengajuan</td><td class="value">${requestedAt}</td></tr>
      </table>

      <div class="section-title">Tujuan Penggunaan</div>
      <div class="purpose-box">${purpose}</div>

      ${actionButtonHtml}
    </div>
    <div class="footer">
      Email ini dikirimkan secara otomatis oleh DigiMapper License Engine.<br>
      Persetujuan / penolakan lisensi diproses melalui Admin Review Portal.
    </div>
  </div>
</body>
</html>
    `.trim();
  },

  /**
   * Mengirim email notifikasi ke Admin
   */
  sendAdminNotification: function(data) {
    const adminEmail = getScriptProp('ADMIN_NOTIFICATION_EMAIL');
    if (!adminEmail || !adminEmail.includes('@')) {
      throw new Error('[EmailService] Invalid or missing ADMIN_NOTIFICATION_EMAIL property.');
    }

    const customerName = this.sanitizeSubject(data.customerName || 'Customer');
    const contactPerson = this.sanitizeSubject(data.contactPerson || '');
    const subjectPrefix = contactPerson ? `${customerName} (${contactPerson})` : customerName;
    const subject = `🌿 [DIGIMAPPER] Permohonan Trial Baru: ${subjectPrefix}`;

    let webAppUrl = '';
    try {
      const props = PropertiesService.getScriptProperties();
      webAppUrl = (props && props.getProperty('WEBAPP_URL')) || (typeof CONFIG !== 'undefined' && CONFIG.WEBAPP_URL) || '';
    } catch (e) {
      webAppUrl = (typeof CONFIG !== 'undefined' && CONFIG.WEBAPP_URL) || '';
    }

    const reviewUrlText = (webAppUrl && data.notificationTokenId) ? `\nReview Link  : ${webAppUrl}?token=${data.notificationTokenId}` : '';

    const htmlBody = this.buildNotificationEmailHtml(data);
    const plainTextBody = `
[DIGIMAPPER - PERMOHONAN TRIAL BARU]

ID Permohonan: ${data.requestId || '-'}
Perusahaan   : ${data.customerName || '-'}
Estate       : ${data.estateName || '-'}
Pemohon      : ${data.contactPerson || '-'}
Email        : ${data.contactEmail || '-'}
No. HP       : ${data.contactPhone || '-'}
Perangkat    : ${(data.deviceInfo && data.deviceInfo.deviceModel) || '-'} (${(data.deviceInfo && data.deviceInfo.osVersion) || '-'})
Durasi       : ${data.requestedDurationDays || 30} Hari
Tujuan       : ${data.purpose || '-'}
Waktu        : ${data.requestedAt || '-'}${reviewUrlText}
    `.trim();

    GmailApp.sendEmail(adminEmail, subject, plainTextBody, {
      htmlBody: htmlBody,
      name: 'DigiMapper License Engine'
    });

    return { success: true };
  }
};
