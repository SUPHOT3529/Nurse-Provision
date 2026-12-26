/**
 * ═══════════════════════════════════════════════════════════════════════════
 * Google Apps Script Bridge v3.1 — ระบบจัดเก็บไฟล์กลาง (Apps Script ⇄ Supabase) + สิทธิ์ไฟล์ KPI รายเอกสาร (A-12 Server-Side Scope Lock)
 * รองรับครบ 4 คำสั่ง: เก็บ (upload) · ดึง (list/download) · แก้ไข (update) · ลบ (delete)
 * สำหรับทุกไฟล์ในระบบ: ตารางเวร · ตารางโอที · แลกเวร · Request Day · KPI · เวชระเบียน/IC
 * ═══════════════════════════════════════════════════════════════════════════
 * วิธีติดตั้ง (ทำครั้งเดียวโดยหัวหน้าหอผู้ป่วย):
 * 1. เปิด https://script.google.com ด้วยบัญชี Google Drive ของหัวหน้าหอผู้ป่วย
 * 2. สร้างโปรเจกต์ใหม่ (หรือเปิดโปรเจกต์เดิม) → วางโค้ดนี้ทั้งหมดแทนโค้ดเดิม
 * 3. ไปที่เมนู Project Settings (⚙️) → Script Properties → Add script property:
 *    - ALLOWED_EMAIL        = อีเมล Google Drive ของหัวหน้าหอผู้ป่วย
 *    - SECRET_TOKEN         = รหัสลับเชื่อมต่อ (≥ 32 ตัวอักษร — ตรงกับในหน้า "ข้อมูลหน่วยงาน")
 *    - ROOT_FOLDER_ID       = (บังคับ) รหัสโฟลเดอร์หลักใน Google Drive (ล็อกขอบเขตฝั่งเซิร์ฟเวอร์ — ไม่อ่านจากเว็บ)
 *    - ORG_OWNER_ID         = (แนะนำ) UUID เจ้าขององค์กรใน Supabase สำหรับซิงก์ ward_files และสิทธิ์ KPI (ไม่อ่านจากเว็บ)
 *    - IC_SHEET_ID          = (สำหรับซิงก์ IC) รหัสไฟล์ Google Sheets ส่วนกลาง (ไม่อ่านจากเว็บ)
 *    - WARD_NAME            = (สำหรับซิงก์ IC) ชื่อหอผู้ป่วย/แผนกสำหรับจับแถวในชีต IC (ไม่อ่านจากเว็บ)
 *    - KPI_EDITORS          = (ไม่บังคับ) อีเมลแอดมินหอ คั่นด้วย , (เปิดดูไฟล์ KPI/เวชระเบียน_IC ได้ แก้ไฟล์ไม่ได้ · ผู้แก้มาจากหน้า ผู้รับผิดชอบ บนเว็บ)
 *    - SUPABASE_URL         = (แนะนำ) URL โปรเจกต์ Supabase เช่น https://xxxx.supabase.co
 *    - SUPABASE_SERVICE_KEY = (แนะนำ) Service Role Key ของ Supabase (เก็บเฉพาะที่นี่ ห้ามวางในหน้าเว็บ)
 * 4. (แนะนำ) กด Services (+) ด้านซ้าย → เพิ่ม "Drive API" (v3) เพื่อล็อกห้ามผู้ดูดาวน์โหลด/คัดลอก
 * 5. กด Deploy → New deployment (หรือ Manage deployments → Edit → New version) → Web app
 *    - Execute as: Me · Who has access: Anyone
 * 6. นำ Web app URL (https://script.google.com/macros/s/.../exec) ไปวางในหน้า "ข้อมูลหน่วยงาน"
 * หมายเหตุ v3.1: ไฟล์ที่กดส่งเองจากหน้าเว็บเข้าโฟลเดอร์ด้วย · ทั้งปี ("ปีงบประมาณ_2570") → โฟลเดอร์ตามชื่อโรค รวมโรคที่หัวหน้าเพิ่มเอง · ไตรมาส → เดือนสุดท้ายของไตรมาส · รายวันและช่วงที่กำหนดเอง → เดือนของวันสุดท้าย
 * หมายเหตุ v3.0: ไฟล์ที่รวมทั้งปีมีโฟลเดอร์ตามงาน เช่น "Phlebitis", "ข้อมูลรวมของหอ" (ดูจากชื่อไฟล์และปีงบในชื่อ) · ไฟล์ใหม่สร้างในโฟลเดอร์นั้น · ไฟล์เดิมที่ยังอยู่ด้านนอกอัปเดตที่เดิม ไม่ย้ายเอง · ย้ายด้วย runKpiYearPlan (ดูรายการ) → runKpiYearOne (1 ไฟล์) → runKpiYear (ที่เหลือ) · ย้ายกลับ runKpiYearBack · ไม่ลบ ไม่ทับ ไม่เปลี่ยนสิทธิ์
 * หมายเหตุ v2.9: แอดมินหอ (KPI_EDITORS) เปิดดูไฟล์ใน FILE KPI ได้ แต่แก้ไฟล์ไม่ได้ ผู้แก้คือหัวหน้าหอและพยาบาลผู้รับผิดชอบ (แอดมินที่เป็นผู้รับผิดชอบเอกสารนั้นเองยังแก้ได้) · ไฟล์เดิมที่แอดมินเป็น Editor ลดเป็น Viewer เมื่ออัปหรือซิงก์สิทธิ์ · kpi_share_sync บอกจำนวนอีเมลและไฟล์ที่แชร์ไม่สำเร็จ · อ่านรายชื่อผู้รับผิดชอบไม่ได้ = ไม่ถอดสิทธิ์ใคร
 * หมายเหตุ v2.8: ใน "FILE KPI <ปีงบ>" มีโฟลเดอร์ย่อย 12 เดือน เช่น "มกราคม 70" · ไฟล์ประจำเดือนเข้าโฟลเดอร์ของเดือนนั้นเอง (ดูจากชื่อไฟล์) · ไฟล์ไตรมาสอยู่ในเดือนสุดท้ายของไตรมาส · ไฟล์ของ 3 เอกสารที่ส่งส่วนกลางอยู่ใน "เอกสารส่วนกลาง" · ไฟล์ที่รวมทั้งปีอยู่ด้านนอก · ลิงก์เดิมใช้ได้เหมือนเดิม
 * หมายเหตุ v2.6: ไฟล์ในโฟลเดอร์ "FILE KPI <ปีงบ>" เขียนทับที่เดิม (ลิงก์และประวัติเวอร์ชันเดิม · ต้องเปิด Drive API ตามข้อ 4) · ถ้ามีคนแก้ไฟล์บน Drive เอง ระบบเก็บสำเนา "(แก้มือ …)" ก่อนเขียนทับ
 * หมายเหตุ v2.5 (R-09): คำสั่ง list กระทบยอดกับ Supabase อัตโนมัติ (อ่าน Drive อย่างเดียว · ปิดแถวที่ลบ/ถังขยะ/นอกโฟลเดอร์ด้วย soft-delete · คืน reconciled และ outOfScopeFiles เฉพาะชื่อ)
 */

function doPost(e) {
  try {
    var props = PropertiesService.getScriptProperties();
    var expectedToken = (props.getProperty('SECRET_TOKEN') || '').trim();
    var allowedEmail = (props.getProperty('ALLOWED_EMAIL') || Session.getActiveUser().getEmail() || '').trim().toLowerCase();

    if (!expectedToken || expectedToken.length < 32) {
      return jsonOut({ ok: false, error: 'SECRET_TOKEN ใน Script Properties ต้องมีอย่างน้อย 32 ตัวอักษร' });
    }

    var body = JSON.parse((e && e.postData && e.postData.contents) || '{}');
    var reqToken = String(body.token || '').trim();
    if (reqToken.length < 32 || !safeEq(reqToken, expectedToken)) {
      return jsonOut({ ok: false, error: 'รหัสลับเชื่อมต่อ (Token) ไม่ถูกต้องหรือสั้นกว่า 32 ตัวอักษร' });
    }

    // หมายเหตุ (A-12c): การตรวจ email เป็นเพียง sanity check ไม่ใช่ด่านความปลอดภัย (พยาบาลทุกคนได้รับ email จาก nsd_get) — ด่านความปลอดภัยหลักคือ SECRET_TOKEN ด้านบน
    var reqEmail = String(body.email || '').trim().toLowerCase();
    if (allowedEmail && reqEmail !== allowedEmail) {
      return jsonOut({ ok: false, error: 'อีเมล Google Drive ไม่ตรงกับบัญชีที่ได้รับอนุญาต' });
    }

    var action = String(body.action || 'upload').trim().toLowerCase();
    // A-12 (R1/R3/R4): อ่านขอบเขตจาก Script Properties ฝั่งเซิร์ฟเวอร์เท่านั้น — เพิกเฉยค่า folderId/orgOwnerId/sheetId/sheetUrl/ward จากเว็บ
    var rootId = String(props.getProperty('ROOT_FOLDER_ID') || '').trim();
    var orgOwnerId = String(props.getProperty('ORG_OWNER_ID') || '').trim();
    var wardName = String(props.getProperty('WARD_NAME') || '').trim();
    var sbCfg = getSupabaseCfg(props);

    // ── 0) ทดสอบเชื่อมต่อ (Ping) ──
    if (action === 'ping') {
      var rootOk = false;
      var rootName = '';
      if (rootId) {
        try {
          var rfPing = DriveApp.getFolderById(rootId);
          if (rfPing) {
            rootName = rfPing.getName();
            rootOk = true;
          }
        } catch (e0) {}
      }
      var icSheetIdPing = String(props.getProperty('IC_SHEET_ID') || '').trim();
      return jsonOut({
        ok: true,
        version: '3.1',
        email: allowedEmail,
        rootFolder: rootOk ? rootName : '(ยังไม่ได้ตั้งค่า ROOT_FOLDER_ID)',
        supabaseLinked: !!sbCfg,
        config: {
          root: rootOk,
          org: !!orgOwnerId,
          icSheet: !!(icSheetIdPing && wardName)
        },
        driveApi: driveApiOn(),
        actions: ['upload', 'list', 'download', 'update', 'delete', 'sheet_sync_ic', 'revoke_public', 'kpi_share_sync'],
        message: sbCfg ? 'เชื่อมต่อ Google Drive + Supabase สำเร็จ' : 'เชื่อมต่อ Google Drive สำเร็จ (โหมดซิงก์ผ่านแอป)'
      });
    }

    // R1: fail-closed ทุก action ยกเว้น ping ต้องมี ROOT_FOLDER_ID ที่เปิดโฟลเดอร์ได้จริง (ห้ามใช้ DriveApp.getRootFolder())
    if (!rootId) {
      return jsonOut({ ok: false, error: 'ROOT_FOLDER_ID ยังไม่ได้ตั้งค่า' });
    }
    var parentFolder;
    try {
      parentFolder = DriveApp.getFolderById(rootId);
    } catch (rootErr) {
      return jsonOut({ ok: false, error: 'ROOT_FOLDER_ID ยังไม่ได้ตั้งค่า' });
    }
    if (!parentFolder) {
      return jsonOut({ ok: false, error: 'ROOT_FOLDER_ID ยังไม่ได้ตั้งค่า' });
    }

    // ── 1) เก็บ (Upload / Save) ──
    if (action === 'upload') {
      if (!body.dataBase64 || !body.filename) {
        return jsonOut({ ok: false, error: 'ไม่มีข้อมูลไฟล์หรือชื่อไฟล์' });
      }
      if (String(body.dataBase64).length > 22 * 1024 * 1024) {
        return jsonOut({ ok: false, error: 'ไฟล์มีขนาดใหญ่เกิน 15 MB' });
      }
      var safeName = cleanName(body.filename, 140);
      var safeCat = cleanCat(body.category);
      var safeYm = cleanYm(body.periodYm);
      var mimeType = String(body.mimeType || 'application/octet-stream');
      if (isKpiFolder(safeCat)) return jsonOut(uploadKpiFile(parentFolder, props, sbCfg, orgOwnerId, allowedEmail, wardName, body, safeName, safeCat, mimeType));
      var targetFolder = ensureFolderPath(parentFolder, safeCat, safeYm);

      // หากมีไฟล์ชื่อเดิมในโฟลเดอร์เดียวกัน ให้แทนที่เพื่อไม่ให้ไฟล์ซ้ำซ้อน
      var existingIt = targetFolder.getFilesByName(safeName);
      var bytes = Utilities.base64Decode(body.dataBase64);
      var blob = Utilities.newBlob(bytes, mimeType, safeName);
      var file;
      if (existingIt.hasNext() && body.replace !== false) {
        var oldFile = existingIt.next();
        oldFile.setTrashed(true);
      }
      file = targetFolder.createFile(blob);

      // ตัดสินสิทธิ์บนฝั่ง Apps Script เท่านั้น (ไม่รับ openAccess หรือรายชื่ออีเมลจากฝั่งเว็บ)
      // ทุกไฟล์เป็น PRIVATE เสมอ — หมวด KPI / เวชระเบียน_IC ผู้แก้ = อีเมลจาก Supabase RPC ตาม permKey · KPI_EDITORS (แอดมินหอ) = ผู้ดู
      var isKpiCat = (safeCat === 'KPI' || safeCat === 'เวชระเบียน_IC');
      var safePermKey = cleanPermKey(body.permKey);
      var propEditors = isKpiCat ? parseEditorEmails(props.getProperty('KPI_EDITORS'), allowedEmail) : [];
      var shareWarn = null;
      var rpcEmails = [];
      if (isKpiCat && safePermKey) {
        var rpcRes = sbFetchKpiEditorEmails(sbCfg, orgOwnerId, safePermKey);
        rpcEmails = rpcRes.emails || [];
        if (rpcRes.warning) shareWarn = rpcRes.warning;
      }
      var kpiEditors = isKpiCat ? mergeEditorEmails([], rpcEmails, allowedEmail) : [];
      applyDlp(file, wardName, body.by, body.note, isKpiCat, kpiEditors);
      if (isKpiCat) giveView(file, exceptEmails(propEditors, kpiEditors), !shareWarn);
      if (isKpiCat && safePermKey) {
        setFilePermKeyProp(file, safePermKey);
      }

      var rec = buildFileRecord(file, safeCat, safeYm, targetFolder.getName(), body, safePermKey, wardName);
      var sbSynced = sbUpsertFiles(sbCfg, orgOwnerId, [rec]);
      if (!orgOwnerId && !shareWarn) shareWarn = 'org_not_configured';
      var upOut = {
        ok: true,
        fileId: rec.drive_file_id,
        name: rec.filename,
        category: rec.category,
        periodYm: rec.period_ym,
        permKey: rec.perm_key,
        folder: rec.folder_name,
        mimeType: rec.mime_type,
        sizeBytes: rec.size_bytes,
        url: rec.drive_url,
        supabaseSynced: sbSynced
      };
      if (shareWarn) upOut.warning = shareWarn;
      return jsonOut(upOut);
    }

    // ── 2) ดึง (List / Sync จาก Google Drive) ──
    if (action === 'list') {
      var filterCat = body.category && body.category !== 'all' ? cleanCat(body.category) : '';
      var limit = Math.max(10, Math.min(300, Number(body.limit) || 150));
      var items = [], months = null;
      if (isKpiFolder(filterCat)) {   // v2.7: ครบ 12 โฟลเดอร์เสมอ และเก็บไฟล์ที่ยังอยู่ด้านนอกเข้าเดือน (จำกัดเวลา รอบถัดไปทำต่อ)
        var lk = LockService.getScriptLock();
        if (lk.tryLock(3000)) { try { var kd = ensureSubFolder(parentFolder, filterCat); months = kpiMonthTidy(kd, filterCat, 6000); kpiAdminFiles(kd, parseEditorEmails(props.getProperty('KPI_EDITORS'), allowedEmail)); } catch (mErr) {} finally { lk.releaseLock(); } }
      }
      collectFolderFiles(parentFolder, filterCat, '', items, limit, wardName);
      items.sort(function (a, b) { return String(b.updated_at).localeCompare(String(a.updated_at)); });
      var sbSynced2 = sbUpsertFiles(sbCfg, orgOwnerId, items);
      var listOut = { ok: true, version: '3.1', files: items, count: items.length, supabaseSynced: sbSynced2 };
      if (months) listOut.months = months;
      if (!orgOwnerId) {
        listOut.warning = 'org_not_configured';
      } else if (items.length >= limit) {
        listOut.warning = 'list_truncated';
      } else if (sbCfg) {
        var recOut = reconcileWardFiles(sbCfg, orgOwnerId, parentFolder, filterCat, items);
        if (!recOut.ok) {
          listOut.warning = 'reconcile_fetch_failed';
        } else {
          listOut.reconciled = recOut.reconciled;
          listOut.outOfScopeFiles = recOut.outOfScopeFiles;
        }
      }
      return jsonOut(listOut);
    }

    // ── 2b) ดึงเนื้อหาไฟล์ (Download Base64 สำหรับเปิดดู/ดาวน์โหลด) ──
    if (action === 'download') {
      var dlId = String(body.fileId || '').trim();
      if (!dlId) return jsonOut({ ok: false, error: 'ไม่ระบุ fileId' });
      var fDl = DriveApp.getFileById(dlId);
      if (!isFileInRoot(fDl, parentFolder)) return jsonOut({ ok: false, error: 'ไม่อนุญาตให้เข้าถึงไฟล์นอกโฟลเดอร์หน่วยงาน' });
      if (fDl.isTrashed()) return jsonOut({ ok: false, error: 'ไฟล์นี้ถูกลบไปแล้ว' });
      var bDl = fDl.getBlob();
      return jsonOut({
        ok: true,
        fileId: fDl.getId(),
        name: fDl.getName(),
        mimeType: bDl.getContentType() || fDl.getMimeType(),
        sizeBytes: fDl.getSize(),
        url: fDl.getUrl(),
        dataBase64: Utilities.base64Encode(bDl.getBytes())
      });
    }

    // ── 3) แก้ไข (Update: เปลี่ยนชื่อ / ย้ายหมวด / แก้หมายเหตุ) ──
    if (action === 'update') {
      var upId = String(body.fileId || '').trim();
      if (!upId) return jsonOut({ ok: false, error: 'ไม่ระบุ fileId ที่ต้องการแก้ไข' });
      var fUp = DriveApp.getFileById(upId);
      if (!isFileInRoot(fUp, parentFolder)) return jsonOut({ ok: false, error: 'ไม่อนุญาตให้แก้ไขไฟล์นอกโฟลเดอร์หน่วยงาน' });
      if (fUp.isTrashed()) return jsonOut({ ok: false, error: 'ไม่สามารถแก้ไขไฟล์ที่อยู่ในถังขยะได้' });

      if (body.newName) {
        fUp.setName(cleanName(body.newName, 140));
      }
      var nextCat = body.newCategory ? cleanCat(body.newCategory) : cleanCat(body.category);
      var nextYm = body.newPeriodYm !== undefined ? cleanYm(body.newPeriodYm) : cleanYm(body.periodYm);
      var kSub = kpiMonthDir(nextCat, fUp.getName()); if (isKpiFolder(nextCat)) nextYm = '';   // v2.7
      if (!kSub && (kSub = kpiYearDir(nextCat, fUp.getName()))) { var upP = fUp.getParents(), upT = liveDir(parentFolder, nextCat); if (upT && upP.hasNext() && upP.next().getId() === upT.getId()) kSub = ''; }   // v3.0: ไฟล์รายปีที่ยังอยู่ด้านนอก = อยู่ที่เดิม
      var targetF = ensureFolderPath(parentFolder, nextCat, kSub || nextYm), tName = kSub ? nextCat + '/' + kSub : targetF.getName();
      if (body.newCategory || body.newPeriodYm !== undefined) {
        try { fUp.moveTo(targetF); } catch (mvErr) {}
      }
      if (body.note !== undefined) {
        fUp.setDescription(buildDesc(wardName, body.by, body.note));
      }

      var patch = {
        filename: fUp.getName(),
        category: nextCat,
        period_ym: nextYm || null,
        folder_name: tName,
        note: body.note !== undefined ? String(body.note || '').slice(0, 300) : undefined,
        updated_by: String(body.by || '').slice(0, 80),
        updated_at: new Date().toISOString()
      };
      var sbPatched = sbPatchFile(sbCfg, orgOwnerId, upId, patch);
      var updOut = {
        ok: true,
        fileId: fUp.getId(),
        name: fUp.getName(),
        category: nextCat,
        periodYm: nextYm,
        folder: tName,
        url: fUp.getUrl(),
        supabaseSynced: sbPatched
      };
      if (!orgOwnerId) updOut.warning = 'org_not_configured';
      return jsonOut(updOut);
    }

    // ── 4) ลบ (Delete / Move to Trash) ──
    if (action === 'delete') {
      var delId = String(body.fileId || '').trim();
      if (!delId) return jsonOut({ ok: false, error: 'ไม่ระบุ fileId ที่ต้องการลบ' });
      var fDel = DriveApp.getFileById(delId);
      if (!isFileInRoot(fDel, parentFolder)) return jsonOut({ ok: false, error: 'ไม่อนุญาตให้ลบไฟล์นอกโฟลเดอร์หน่วยงาน' });
      var delName = fDel.getName();
      fDel.setTrashed(true);
      var sbDel = sbPatchFile(sbCfg, orgOwnerId, delId, {
        deleted_at: new Date().toISOString(),
        updated_by: String(body.by || '').slice(0, 80),
        updated_at: new Date().toISOString()
      });
      var delOut = { ok: true, fileId: delId, name: delName, trashed: true, supabaseSynced: sbDel };
      if (!orgOwnerId) delOut.warning = 'org_not_configured';
      return jsonOut(delOut);
    }

    // ── 5) สแกนและซิงก์ยอด IC / HAI ลง Google Sheets ส่วนกลางตามชื่อแผนกอัตโนมัติ ──
    if (action === 'sheet_sync_ic') {
      return jsonOut(handleSheetSyncIc(body, props));
    }

    // ── 6) ปิดสิทธิ์สาธารณะ (ANYONE / ANYONE_WITH_LINK) ของไฟล์เดิมในโฟลเดอร์หน่วยงานทั้งหมด (รันซ้ำได้) ──
    if (action === 'revoke_public') {
      return jsonOut(revokePublicInFolder(parentFolder));
    }

    // ── 7) ซิงก์สิทธิ์ Editor ของไฟล์ KPI ตาม permKey (เพิ่มผู้รับผิดชอบใหม่ + ถอนผู้ที่เลิกมอบหมาย) ──
    if (action === 'kpi_share_sync') {
      return jsonOut(handleKpiShareSync(parentFolder, props, sbCfg, orgOwnerId, allowedEmail, body));
    }

    return jsonOut({ ok: false, error: 'ไม่รองรับคำสั่ง: ' + action });
  } catch (err) {
    return jsonOut({ ok: false, error: String(err && err.message ? err.message : err) });
  }
}

/* ── v2.6: โฟลเดอร์ FILE KPI <ปีงบ> ── */
function isKpiFolder(cat) { return /^FILE KPI \d{4}$/.test(String(cat || '')); }
/* ── v2.7: โฟลเดอร์ย่อยรายเดือน ── */
var KPI_MONTH_TH = ['มกราคม', 'กุมภาพันธ์', 'มีนาคม', 'เมษายน', 'พฤษภาคม', 'มิถุนายน', 'กรกฎาคม', 'สิงหาคม', 'กันยายน', 'ตุลาคม', 'พฤศจิกายน', 'ธันวาคม'];
var KPI_CEN_DIR = 'เอกสารส่วนกลาง';   // ไฟล์ของ 3 เอกสารที่ส่งส่วนกลาง (แผลกดทับ · IC · Nursing Outcome) รวมทุกเดือน/ไตรมาสไว้ที่เดียว
var KPI_CEN_RE = /^(?:(?:ยกเลิก_)?(?:ร่าง|ส่ง)_(?:HAPI|IC|Outcome)_|KPI_แผลกดทับ_|MED error|FALLING|Readmit|พึงพอใจผู้ใช้บริการ|NursingOutcome_|ลงยอด)/;
function kpiMonthNames(cat) {   // ต.ค. ปีก่อน → ก.ย. ของปีงบ
  var fy = Number(String(cat).slice(-4)), out = [];
  for (var i = 0; i < 12; i++) { var m = (i + 9) % 12; out.push(KPI_MONTH_TH[m] + ' ' + String(m >= 9 ? fy - 1 : fy).slice(-2)); }
  return out;
}
function kpiMonthDir(cat, name) {   // ชื่อไฟล์ → ชื่อโฟลเดอร์เดือน ('' = ไฟล์รายปี หรือไม่ใช่ของปีงบนี้)
  if (!isKpiFolder(cat)) return '';
  var n = String(name || ''), y = 0, m = 0, r; if (n.normalize) n = n.normalize('NFC');
  if (KPI_CEN_RE.test(n)) return KPI_CEN_DIR;
  if ((r = /^(?:ยกเลิก_)?(?:ร่าง|ส่ง)_.+?_(\d{4})-(0[1-9]|1[0-2]|Q[1-4])(?=[_. ])/.exec(n))) {
    if (r[2].charAt(0) === 'Q') { m = [12, 3, 6, 9][Number(r[2].charAt(1)) - 1]; y = m === 12 ? Number(r[1]) - 1 : Number(r[1]); }
    else { y = Number(r[1]); m = Number(r[2]); }
  } else if ((r = /_Q([1-4])_(\d{4})(?=[_. ])/.exec(n))) { m = [12, 3, 6, 9][Number(r[1]) - 1]; y = m === 12 ? Number(r[2]) - 1 : Number(r[2]); }
  else if ((r = new RegExp('_(' + KPI_MONTH_TH.join('|') + ')_(\\d{4})(?=[_. ])').exec(n))) { m = KPI_MONTH_TH.indexOf(r[1]) + 1; y = Number(r[2]); }
  else if ((r = /_ไตรมาส_([1-4])_ปีงบ_(\d{4})(?=[_. ])/.exec(n))) { m = [12, 3, 6, 9][Number(r[1]) - 1]; y = m === 12 ? Number(r[2]) - 1 : Number(r[2]); }   // v3.1: กดส่งเองจากหน้าไตรมาส
  else if ((r = /_(?:รายวัน|\d{1,2}_\d{1,2}_\d{4}_–)_\d{1,2}_(\d{1,2})_(\d{4})(?=[_. ])/.exec(n)) && Number(r[1]) <= 12) { m = Number(r[1]); y = Number(r[2]); }   // v3.1: รายวัน / ช่วงที่กำหนดเอง ใช้วันสุดท้าย
  if (!m) return '';
  var s = KPI_MONTH_TH[m - 1] + ' ' + String(y).slice(-2);
  return (m >= 10 ? y + 1 : y) === Number(String(cat).slice(-4)) ? s : '';
}
/* ── v3.0: ไฟล์ที่รวมทั้งปี → โฟลเดอร์ตามงาน (เลขปีงบในชื่อต้องตรงกับโฟลเดอร์ FILE KPI) ── */
var KPI_INFO_DIR = 'ข้อมูลรวมของหอ';
var KPI_YEAR_DIRS = [
  [/^(?:ข้อมูลรวม|Service_Profile)_.*ปีงบ(\d{4})(?=[_. ])/, KPI_INFO_DIR],
  [/^สถิติรายบุคคล_.*ปีงบ(\d{4})(?=[_. ])/, 'สถิติรายบุคคล'],   // แยกจากข้อมูลรวม เพราะแอดมินหอไม่มีสิทธิ์เปิด
  [/^รายงาน_Phlebitis_(\d{4})(?=[_. ])/, 'Phlebitis'],
  [/^สถิติปี(\d{2})(?=[_. ])/, 'สถิติหอผู้ป่วย'],
  [/^สรุปงานบริหารความเสี่ยง_(?:.*_)?(\d{2})(?=[. ])/, 'บริหารความเสี่ยง'],
  [/^DM_.*ปีงบ(\d{4})(?=[_. ])/, 'เบาหวาน (DM)'],
  [/^(?:KPI_)?ServicePlan_STEMI_.*ปีงบ(\d{4})(?=[_. ])/, 'STEMI ACS'],
  [/^KPI_Stroke_HA_.*ปีงบ(\d{4})(?=[_. ])/, 'Stroke HA'],
  [/^PC_.*ปีงบ(\d{4})(?=[_. ])/, 'Palliative Care']
];
function kpiYearDir(cat, name) {   // ชื่อไฟล์ → โฟลเดอร์ตามงาน ('' = ไม่ใช่ไฟล์รายปี หรือเป็นของปีงบอื่น)
  if (!isKpiFolder(cat) || kpiMonthDir(cat, name)) return '';
  var n = String(name || ''), r; if (n.normalize) n = n.normalize('NFC');
  for (var i = 0; i < KPI_YEAR_DIRS.length; i++) if ((r = KPI_YEAR_DIRS[i][0].exec(n))) return r[1] === String(cat).slice(-r[1].length) ? KPI_YEAR_DIRS[i][1] : '';
  if (!(r = /^KPI_(.+?)(?:_(?:ทะเบียนผู้ป่วย|รวมทั้งหมด|ตารางตัวชี้วัด))?_ปีงบประมาณ_(\d{4})(?=[_. ])/.exec(n)) || r[2] !== String(cat).slice(-4)) return '';   // v3.1: ชื่อโรคในชื่อไฟล์ = ชื่อโฟลเดอร์
  var d = cleanName(r[1].replace(/_+/g, ' '), 80);
  return kpiMonthNames(cat).concat(KPI_CEN_DIR).indexOf(d) < 0 ? d : '';
}
function liveDir(parent, name) { for (var it = parent.getFoldersByName(name); it.hasNext();) { var d = it.next(); if (!d.isTrashed()) return d; } return null; }
function kpiYearMove(mode) {   // mode: plan = ดูอย่างเดียว · one = 1 ไฟล์ · all = ทั้งหมด · back = ย้ายกลับไปด้านนอก · ไม่ลบ ไม่ทับ ไม่แตะสิทธิ์
  var lock = LockService.getScriptLock(); if (!lock.tryLock(30000)) { Logger.log('มีเครื่องอื่นกำลังซิงก์ ลองใหม่'); return null; }
  try {
    var t0 = Date.now(), out = { mode: mode, moved: [], left: [] }, root = DriveApp.getFolderById(String(PropertiesService.getScriptProperties().getProperty('ROOT_FOLDER_ID') || '').trim());
    for (var it = root.getFolders(); it.hasNext();) {
      var top = it.next(), cat = top.getName(), L = [], from = [top]; if (top.isTrashed() || !isKpiFolder(cat)) continue;
      if (mode === 'back') { from = []; for (var h = top.getFolders(); h.hasNext();) { var hd = h.next(); if (!hd.isTrashed()) from.push(hd); } }   // v3.1: รวมโฟลเดอร์โรคที่เพิ่มเอง
      from.forEach(function (d) { for (var g = d.getFiles(); g.hasNext();) { var f = g.next(), s = f.isTrashed() ? '' : kpiYearDir(cat, f.getName()); if (s && (mode !== 'back' || d.getName() === s)) L.push([f, s]); } });
      for (var i = 0; i < L.length; i++) {
        var q = L[i][0], nm = q.getName(), to = mode === 'back' ? top : liveDir(top, L[i][1]), tx = q.getId().slice(0, 6) + ' ' + nm + ' > ' + cat + (mode === 'back' ? '' : '/' + L[i][1]);
        if (to && firstLive(to, nm)) { out.left.push(tx + ' (มีชื่อนี้แล้ว)'); continue; }
        if (mode === 'plan') { out.moved.push(tx); continue; }
        if (Date.now() - t0 > 240000 || (mode === 'one' && out.moved.length)) { out.left.push(tx); continue; }
        try { q.moveTo(to || top.createFolder(L[i][1])); out.moved.push(tx); } catch (mvErr) { out.left.push(tx + ' (ย้ายไม่ได้)'); }
      }
    }
    Logger.log('kpiYear ' + JSON.stringify(out, null, 1)); return out;
  } finally { lock.releaseLock(); }
}
/** รันเองจากหน้าแก้ไขสคริปต์เท่านั้น (เว็บเรียกไม่ได้) */
function runKpiYearPlan() { return kpiYearMove('plan'); }
function runKpiYearOne() { return kpiYearMove('one'); }
function runKpiYear() { return kpiYearMove('all'); }
function runKpiYearBack() { return kpiYearMove('back'); }
function firstLive(dir, name) { for (var it = dir.getFilesByName(name); it.hasNext();) { var f = it.next(); if (!f.isTrashed()) return f; } return null; }
function ensureKpiMonths(dir, cat) {   // สร้างโฟลเดอร์ที่ยังขาดให้ครบ 12 เดือน + เอกสารส่วนกลาง
  var have = {}, made = 0, names = kpiMonthNames(cat).concat(KPI_CEN_DIR);
  for (var it = dir.getFolders(); it.hasNext();) { var d = it.next(); if (!d.isTrashed() && !have[d.getName()]) have[d.getName()] = d; }
  for (var i = 0; i < names.length; i++) if (!have[names[i]]) { have[names[i]] = dir.createFolder(names[i]); made++; }
  return { dirs: have, made: made };
}
function kpiMonthTidy(dir, cat, ms) {   // ย้ายไฟล์ประจำเดือนที่ยังอยู่ด้านนอกเข้าโฟลเดอร์เดือน · ไม่ลบ ไม่ทับ · ms = เวลาที่ใช้ได้
  var t0 = Date.now(), e = ensureKpiMonths(dir, cat), L = [], out = { made: e.made, moved: 0, left: 0 };
  for (var it = dir.getFiles(); it.hasNext();) { var f = it.next(), s = f.isTrashed() ? '' : kpiMonthDir(cat, f.getName()); if (s) L.push([f, e.dirs[s]]); }
  var cd = e.dirs[KPI_CEN_DIR]; for (var k = 0, N = kpiMonthNames(cat); k < 12; k++) for (var g = e.dirs[N[k]].getFiles(); g.hasNext();) { var q = g.next(); if (!q.isTrashed() && kpiMonthDir(cat, q.getName()) === KPI_CEN_DIR) L.push([q, cd]); }   // ไฟล์ส่วนกลางที่เคยเก็บในโฟลเดอร์เดือน
  for (var i = 0; i < L.length; i++) {
    if (Date.now() - t0 > ms || firstLive(L[i][1], L[i][0].getName())) { out.left++; continue; }
    try { L[i][0].moveTo(L[i][1]); out.moved++; } catch (mvErr) { out.left++; }
  }
  return out;
}
/** รันเองได้จากหน้าแก้ไขสคริปต์: สร้างโฟลเดอร์ 12 เดือนในทุกโฟลเดอร์ FILE KPI และย้ายไฟล์เดิมเข้าเดือนของมัน (รันซ้ำได้) */
function runKpiMonths() {
  var lock = LockService.getScriptLock(); if (!lock.tryLock(30000)) { Logger.log('มีเครื่องอื่นกำลังซิงก์ ลองใหม่'); return null; }
  try {
    var res = {}, root = DriveApp.getFolderById(String(PropertiesService.getScriptProperties().getProperty('ROOT_FOLDER_ID') || '').trim());
    for (var it = root.getFolders(); it.hasNext();) { var d = it.next(); if (!d.isTrashed() && isKpiFolder(d.getName())) res[d.getName()] = kpiMonthTidy(d, d.getName(), 240000); }
    Logger.log('runKpiMonths: ' + JSON.stringify(res)); return res;
  } finally { lock.releaseLock(); }
}
function driveApiOn() { return typeof Drive !== 'undefined' && !!Drive.Files && typeof Drive.Files.update === 'function'; }
function md5Hex(bytes) {
  return Utilities.computeDigest(Utilities.DigestAlgorithm.MD5, bytes).map(function (b) { return ('0' + ((b + 256) % 256).toString(16)).slice(-2); }).join('');
}
function uploadKpiFile(root, props, sb, orgOwnerId, ownerEmail, wardName, body, name, cat, mimeType) {
  var lock = LockService.getScriptLock();
  if (!lock.tryLock(15000)) return { ok: false, error: 'มีเครื่องอื่นกำลังซิงก์ไฟล์ KPI อยู่ กรุณาลองใหม่' };
  try {
    var top = ensureSubFolder(root, cat), bytes = Utilities.base64Decode(body.dataBase64), blob = Utilities.newBlob(bytes, mimeType, name), old = null;
    if (!bytes.length) return { ok: false, error: 'ไฟล์ว่างเปล่า' };
    var sub = kpiMonthDir(cat, name), dir = sub ? ensureSubFolder(top, sub) : top, fName = sub ? cat + '/' + sub : cat;   // v2.7
    old = firstLive(dir, name);
    if (!old && sub && (old = firstLive(top, name))) { try { old.moveTo(dir); } catch (mvErr) {} }   // ไฟล์เดิมที่ยังอยู่ด้านนอก
    var yr = sub ? '' : kpiYearDir(cat, name);   // v3.0: ไฟล์รายปี หาในโฟลเดอร์ตามงานก่อน แล้วจึงด้านนอก (อยู่ที่ไหนอัปเดตที่นั่น)
    if (yr) {
      var yd = liveDir(top, yr), inYr = yd ? firstLive(yd, name) : null;
      if (inYr || !old) { old = inYr; dir = yd || top.createFolder(yr); fName = cat + '/' + yr; }
    }
    var file = null, cp = null, kept = '', inPlace = false, oldId = '';
    if (old) {
      oldId = old.getId();
      var tag = /\[md5:([0-9a-f]{32})\]/.exec(String(old.getDescription() || ''));
      if (!tag || md5Hex(old.getBlob().getBytes()) !== tag[1]) {   // ไม่ตรงกับที่ระบบเขียนไว้ = มีคนแก้บน Drive
        kept = name.replace(/(\.[A-Za-z0-9]+)?$/, ' (แก้มือ ' + Utilities.formatDate(new Date(), 'Asia/Bangkok', 'yyyy-MM-dd HH.mm') + ')$1');
        cp = old.makeCopy(kept, dir);
      }
      if (driveApiOn()) { Drive.Files.update({}, oldId, blob); file = old; inPlace = true; }
    }
    if (!file) file = dir.createFile(blob);   // สร้างไฟล์ใหม่สำเร็จก่อน จึงย้ายไฟล์เดิมลงถังขยะ
    if (old && !inPlace) old.setTrashed(true);
    var pk = cleanPermKey(body.permKey), rpc = pk ? sbFetchKpiEditorEmails(sb, orgOwnerId, pk) : { emails: [], warning: null };
    var own = mergeEditorEmails([], rpc.emails || [], ownerEmail), adm = exceptEmails(parseEditorEmails(props.getProperty('KPI_EDITORS'), ownerEmail), own);
    applyDlp(file, wardName, body.by, body.note, true, own);
    file.setDescription(buildDesc(wardName, body.by, body.note) + ' [md5:' + md5Hex(bytes) + ']');
    if (pk) setFilePermKeyProp(file, pk);
    if (pk || isKpiAdminFile(name)) { giveView(file, adm, !rpc.warning); if (cp) giveView(cp, adm, !rpc.warning); }
    var rec = buildFileRecord(file, cat, '', fName, body, pk, wardName);
    rec.size_bytes = bytes.length;
    var synced = sbUpsertFiles(sb, orgOwnerId, [rec]);
    if (old && !inPlace) sbPatchFile(sb, orgOwnerId, oldId, { deleted_at: rec.updated_at, updated_by: 'drive-sync', updated_at: rec.updated_at });
    var out = { ok: true, fileId: rec.drive_file_id, name: rec.filename, category: cat, periodYm: null, permKey: rec.perm_key, folder: fName, folderUrl: top.getUrl(),
      mimeType: rec.mime_type, sizeBytes: rec.size_bytes, url: rec.drive_url, supabaseSynced: synced, inPlace: inPlace, keptCopy: kept };
    if (rpc.warning || !orgOwnerId) out.warning = rpc.warning || 'org_not_configured';
    return out;
  } finally { lock.releaseLock(); }
}

/* ── Helper Functions ── */
function safeEq(a, b) {
  a = String(a || ''); b = String(b || '');
  var diff = a.length ^ b.length;
  var n = Math.min(a.length, b.length);
  for (var i = 0; i < n; i++) diff |= (a.charCodeAt(i) ^ b.charCodeAt(i));
  return diff === 0;
}
function isFileInRoot(file, rootFolder) {
  if (!file || !rootFolder) return false;
  var rootId = rootFolder.getId();
  if (!rootId) return false;
  var queue = [];
  var seen = {};
  var pIt = file.getParents();
  while (pIt.hasNext()) queue.push({ f: pIt.next(), d: 0 });
  while (queue.length) {
    var cur = queue.shift();
    var cid = cur.f.getId();
    if (cid === rootId) return true;
    if (seen[cid] || cur.d >= 5) continue;
    seen[cid] = true;
    var up = cur.f.getParents();
    while (up.hasNext()) queue.push({ f: up.next(), d: cur.d + 1 });
  }
  return false;
}
function cleanName(s, maxLen) {
  return String(s || 'document').replace(/[\\/:*?"<>|\r\n]+/g, '_').trim().slice(0, maxLen || 140) || 'document';
}
function cleanCat(s) {
  return String(s || 'เอกสารทั่วไป').replace(/[\\/:*?"<>|\r\n]+/g, '_').trim().slice(0, 40) || 'เอกสารทั่วไป';
}
function cleanYm(s) {
  var v = String(s || '').trim();
  return /^\d{4}-\d{2}$/.test(v) ? v : '';
}
function ensureSubFolder(parent, name) {
  for (var it = parent.getFoldersByName(name); it.hasNext();) { var d = it.next(); if (!d.isTrashed()) return d; }   // v2.6: ข้ามโฟลเดอร์ที่อยู่ในถังขยะ
  return parent.createFolder(name);
}
function ensureFolderPath(root, cat, ym) {
  var cDir = ensureSubFolder(root, cat);
  return ym ? ensureSubFolder(cDir, ym) : cDir;
}
function buildDesc(ward, by, note) {
  var base = 'จัดเก็บจากระบบตารางเวร/KPI · หน่วยงาน: ' + String(ward || '-') + ' · โดย: ' + String(by || '-');
  return note ? (base + ' · หมายเหตุ: ' + String(note).slice(0, 240)) : base;
}
function parseEditorEmails(raw, ownerEmail) {
  var list = String(raw || '').split(/[,;\s]+/);
  var seen = {}, out = [];
  var own = String(ownerEmail || '').trim().toLowerCase();
  for (var i = 0; i < list.length; i++) {
    var em = String(list[i] || '').trim().toLowerCase();
    if (!em || em === own || seen[em]) continue;
    if (/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(em)) {
      seen[em] = true;
      out.push(em);
    }
  }
  return out;
}
function applyDlp(file, ward, by, note, isKpiCat, kpiEditors) {
  file.setDescription(buildDesc(ward, by, note));
  file.setSharing(DriveApp.Access.PRIVATE, DriveApp.Permission.NONE);
  file.setShareableByEditors(false);
  if (isKpiCat && kpiEditors && kpiEditors.length) {
    for (var i = 0; i < kpiEditors.length; i++) {
      addEditorQuiet(file, kpiEditors[i]);
    }
  }
  if (!isKpiCat) {
    try {
      if (typeof Drive !== 'undefined' && Drive.Files) {
        if (typeof Drive.Files.update === 'function') {
          Drive.Files.update({ copyRequiresWriterPermission: true }, file.getId());
        } else if (typeof Drive.Files.patch === 'function') {
          Drive.Files.patch({ copyRequiresWriterPermission: true, viewersCanCopyContent: false }, file.getId());
        }
      }
    } catch (dlpErr) {}
  }
}
function revokePublicInFolder(rootFolder) {
  var stats = { ok: true, revoked: 0, scanned: 0, files: [] };
  var stack = [{ folder: rootFolder, depth: 0 }];
  while (stack.length && stats.scanned < 2000) {
    var cur = stack.pop();
    var fit = cur.folder.getFiles();
    while (fit.hasNext() && stats.scanned < 2000) {
      var f = fit.next();
      if (f.isTrashed()) continue;
      stats.scanned++;
      try {
        var acc = f.getSharingAccess();
        if (acc === DriveApp.Access.ANYONE_WITH_LINK || acc === DriveApp.Access.ANYONE) {
          f.setSharing(DriveApp.Access.PRIVATE, DriveApp.Permission.NONE);
          f.setShareableByEditors(false);
          stats.revoked++;
          if (stats.files.length < 100) stats.files.push(f.getName());
        }
      } catch (revErr) {}
    }
    if (cur.depth < 6) {
      var dit = cur.folder.getFolders();
      while (dit.hasNext()) {
        var sub = dit.next();
        if (!sub.isTrashed()) stack.push({ folder: sub, depth: cur.depth + 1 });
      }
    }
  }
  return stats;
}
/**
 * ฟังก์ชันสำหรับหัวหน้าหอกด Run โดยตรงใน Google Apps Script Editor (ไม่มีพารามิเตอร์)
 * ถอนสิทธิ์แชร์สาธารณะ (ANYONE_WITH_LINK / ANYONE) ของไฟล์เก่าทั้งหมดใน ROOT_FOLDER_ID หรือ Root
 */
function runRevokePublic() {
  var props = PropertiesService.getScriptProperties();
  var rootId = String(props.getProperty('ROOT_FOLDER_ID') || '').trim();
  if (!rootId) {
    var errRes = { ok: false, error: 'ROOT_FOLDER_ID ยังไม่ได้ตั้งค่า' };
    Logger.log('runRevokePublic: ' + JSON.stringify(errRes));
    return errRes;
  }
  var rootFolder = DriveApp.getFolderById(rootId);
  var res = revokePublicInFolder(rootFolder);
  Logger.log('runRevokePublic [' + rootFolder.getName() + ']: ' + JSON.stringify(res));
  return res;
}
function buildFileRecord(file, cat, ym, folderName, body, permKey, wardName) {
  var nowIso = new Date().toISOString();
  var pk = cleanPermKey(permKey !== undefined ? permKey : (body && body.permKey));
  return {
    drive_file_id: file.getId(),
    filename: file.getName(),
    category: cat,
    period_ym: ym || null,
    perm_key: pk || null,
    mime_type: file.getMimeType() || (body && body.mimeType) || 'application/octet-stream',
    size_bytes: file.getSize() || 0,
    folder_name: folderName || cat,
    drive_url: file.getUrl(),
    note: body && body.note ? String(body.note).slice(0, 300) : '',
    ward: wardName ? String(wardName).slice(0, 120) : '',
    uploaded_by: body && body.by ? String(body.by).slice(0, 80) : '',
    updated_by: body && body.by ? String(body.by).slice(0, 80) : '',
    updated_at: nowIso,
    deleted_at: null
  };
}
function collectFolderFiles(root, filterCat, curYm, out, limit, wardName) {
  var catIt = root.getFolders();
  while (catIt.hasNext() && out.length < limit) {
    var catDir = catIt.next();
    var catName = catDir.getName();
    if (filterCat && catName !== filterCat) continue;
    pushFilesInDir(catDir, catName, '', out, limit, wardName);
    var ymIt = catDir.getFolders();
    while (ymIt.hasNext() && out.length < limit) {
      var ymDir = ymIt.next();
      pushFilesInDir(ymDir, catName, cleanYm(ymDir.getName()), out, limit, wardName, isKpiFolder(catName) ? ymDir.getName() : '');
    }
  }
}
function pushFilesInDir(dir, catName, ym, out, limit, wardName, sub) {
  var fIt = dir.getFiles();
  var safeWard = wardName ? String(wardName).slice(0, 120) : '';
  while (fIt.hasNext() && out.length < limit) {
    var f = fIt.next();
    if (f.isTrashed()) continue;
    var rec = {
      drive_file_id: f.getId(),
      filename: f.getName(),
      category: catName,
      period_ym: ym || null,
      mime_type: f.getMimeType() || '',
      size_bytes: f.getSize() || 0,
      folder_name: ym || sub ? (catName + '/' + (ym || sub)) : catName,
      drive_url: f.getUrl(),
      updated_at: f.getLastUpdated().toISOString(),
      deleted_at: null
    };
    if (safeWard) rec.ward = safeWard;
    out.push(rec);
  }
}

/* ── R-09 (v2.5): กระทบยอดแถวใน Supabase กับ Google Drive (อ่าน Drive อย่างเดียว · soft-delete เฉพาะแถวที่ไม่มี/ถังขยะ/นอกโฟลเดอร์) ── */
function sbListActiveFiles(sb, orgOwnerId, filterCat) {
  if (!sb || !orgOwnerId) return { ok: false, rows: [] };
  try {
    var q = '?select=drive_file_id,filename,category&org_owner_id=eq.' + encodeURIComponent(String(orgOwnerId))
      + '&deleted_at=is.null&limit=1000';
    if (filterCat) {
      q += '&category=eq.' + encodeURIComponent(String(filterCat));
    }
    var res = UrlFetchApp.fetch(sb.url + '/rest/v1/ward_files' + q, {
      method: 'get',
      headers: {
        apikey: sb.key,
        Authorization: 'Bearer ' + sb.key
      },
      muteHttpExceptions: true
    });
    var code = res.getResponseCode();
    if (code < 200 || code >= 300) return { ok: false, rows: [] };
    var rows = JSON.parse(res.getContentText() || '[]');
    if (!Array.isArray(rows)) return { ok: false, rows: [] };
    return { ok: true, rows: rows };
  } catch (e) {
    return { ok: false, rows: [] };
  }
}
function reconcileWardFiles(sb, orgOwnerId, parentFolder, filterCat, listedItems) {
  var stats = { checked: 0, gone: 0, trashed: 0, outOfScope: 0, kept: 0, errors: 0, removed: 0 };
  var outOfScopeFiles = [];
  if (!sb || !orgOwnerId || !parentFolder) {
    return { ok: false, reconciled: stats, outOfScopeFiles: outOfScopeFiles };
  }
  var dbRes = sbListActiveFiles(sb, orgOwnerId, filterCat);
  if (!dbRes.ok) {
    return { ok: false };
  }
  var foundMap = {};
  for (var i = 0; i < (listedItems || []).length; i++) {
    var it = listedItems[i];
    if (it && it.drive_file_id) foundMap[String(it.drive_file_id)] = true;
  }
  var dbRows = dbRes.rows;
  var nowIso = new Date().toISOString();
  for (var j = 0; j < dbRows.length; j++) {
    var row = dbRows[j];
    var fid = row && row.drive_file_id ? String(row.drive_file_id) : '';
    if (!fid || foundMap[fid]) continue;
    stats.checked++;
    var reason = '';
    var f = null;
    try {
      f = DriveApp.getFileById(fid);
    } catch (err) {
      var msg = String(err && err.message ? err.message : err);
      if (/not found|No item with the given ID|ไม่พบ/i.test(msg)) {
        reason = 'gone';
      } else {
        stats.errors++;
        continue;
      }
    }
    if (!reason) {
      try {
        if (f.isTrashed()) {
          reason = 'trashed';
        } else if (!isFileInRoot(f, parentFolder)) {
          reason = 'outOfScope';
        } else {
          stats.kept++;
          continue;
        }
      } catch (chkErr) {
        stats.errors++;
        continue;
      }
    }
    if (reason === 'gone') stats.gone++;
    else if (reason === 'trashed') stats.trashed++;
    else if (reason === 'outOfScope') {
      stats.outOfScope++;
      if (outOfScopeFiles.length < 50) {
        var oosName = String((row && row.filename) || (f && f.getName ? f.getName() : '') || '');
        outOfScopeFiles.push({ name: oosName });
      }
    }
    var patched = sbPatchFile(sb, orgOwnerId, fid, {
      deleted_at: nowIso,
      updated_by: 'drive-sync',
      updated_at: nowIso
    });
    if (patched) stats.removed++;
  }
  return { ok: true, reconciled: stats, outOfScopeFiles: outOfScopeFiles };
}

/* ── Apps Script ⇄ Supabase Direct Sync (REST API) ── */
function getSupabaseCfg(props) {
  var url = (props.getProperty('SUPABASE_URL') || '').trim().replace(/\/+$/, '');
  var key = (props.getProperty('SUPABASE_SERVICE_KEY') || '').trim();
  return (url && key) ? { url: url, key: key } : null;
}
function sbUpsertFiles(sb, orgOwnerId, records) {
  if (!sb || !orgOwnerId || !records || !records.length) return false;
  try {
    var payload = records.map(function (r) {
      return Object.assign({ org_owner_id: String(orgOwnerId) }, r);
    });
    var res = UrlFetchApp.fetch(sb.url + '/rest/v1/ward_files?on_conflict=org_owner_id,drive_file_id', {
      method: 'post',
      contentType: 'application/json',
      headers: {
        apikey: sb.key,
        Authorization: 'Bearer ' + sb.key,
        Prefer: 'resolution=merge-duplicates,return=minimal'
      },
      payload: JSON.stringify(payload),
      muteHttpExceptions: true
    });
    return res.getResponseCode() >= 200 && res.getResponseCode() < 300;
  } catch (e) {
    return false;
  }
}
function sbPatchFile(sb, orgOwnerId, driveFileId, patchObj) {
  if (!sb || !orgOwnerId || !driveFileId) return false;
  try {
    var clean = {};
    Object.keys(patchObj).forEach(function (k) { if (patchObj[k] !== undefined) clean[k] = patchObj[k]; });
    var q = '?org_owner_id=eq.' + encodeURIComponent(String(orgOwnerId)) + '&drive_file_id=eq.' + encodeURIComponent(String(driveFileId));
    var res = UrlFetchApp.fetch(sb.url + '/rest/v1/ward_files' + q, {
      method: 'patch',
      contentType: 'application/json',
      headers: {
        apikey: sb.key,
        Authorization: 'Bearer ' + sb.key,
        Prefer: 'return=minimal'
      },
      payload: JSON.stringify(clean),
      muteHttpExceptions: true
    });
    return res.getResponseCode() >= 200 && res.getResponseCode() < 300;
  } catch (e) {
    return false;
  }
}

/* ── Task 5 (v2.2): สิทธิ์ไฟล์ KPI รายเอกสาร (perm_key) + ซิงก์ Editor อัตโนมัติ ── */
function cleanPermKey(s) {
  var v = String(s || '').trim().toLowerCase();
  return /^[a-z_]{1,32}$/.test(v) ? v : '';
}
function mergeEditorEmails(listA, listB, ownerEmail) {
  var own = String(ownerEmail || '').trim().toLowerCase();
  var seen = {}, out = [];
  var all = (listA || []).concat(listB || []);
  for (var i = 0; i < all.length; i++) {
    var em = String(all[i] || '').trim().toLowerCase();
    if (!em || em === own || seen[em]) continue;
    if (/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(em)) {
      seen[em] = true;
      out.push(em);
    }
  }
  return out;
}
var KPI_ADMIN_FILE = /^(?:ข้อมูลรวม_.*_ปีงบ\d{4}\.xlsx|Service_Profile_.*_ปีงบ\d{4}\.pdf|พึงพอใจผู้ใช้บริการ.*ปีงบ ?\d{4}(?:\.xlsx)?)$/;   // v2.9: ไฟล์รวมของปีงบ (ไม่มี permKey) · สถิติรายบุคคลไม่อยู่ในรายการนี้
function isKpiAdminFile(name) { var n = String(name || ''); return KPI_ADMIN_FILE.test(n.normalize ? n.normalize('NFC') : n); }
function emailMap(users) {
  var m = {};
  for (var i = 0; i < users.length; i++) { var e = String(users[i].getEmail() || '').trim().toLowerCase(); if (e) m[e] = true; }
  return m;
}
/* v2.9: แอดมินหอเปิดดูได้ ไม่ใช่ผู้แก้ไข */
function rolesNow(file) {   // { อีเมล: { role, id } } · อ่านไม่ได้ = null
  try {
    if (typeof Drive !== 'undefined' && Drive.Permissions && typeof Drive.Permissions.list === 'function') {
      var L = Drive.Permissions.list(file.getId(), { fields: 'permissions(id,emailAddress,role,type)' }).permissions, m = {};
      for (var i = 0; i < L.length; i++) { var e = String(L[i].emailAddress || '').trim().toLowerCase(); if (e && L[i].type === 'user') m[e] = { role: L[i].role, id: L[i].id }; }
      return m;
    }
  } catch (e0) {}
  try {
    var r = {}, ed = emailMap(file.getEditors()), vw = emailMap(file.getViewers());
    Object.keys(vw).forEach(function (k) { r[k] = { role: 'reader' }; }); Object.keys(ed).forEach(function (k) { r[k] = { role: 'writer' }; });
    return r;
  } catch (e1) { return null; }
}
function addViewerQuiet(file, email) {
  try {
    if (typeof Drive !== 'undefined' && Drive.Permissions && typeof Drive.Permissions.create === 'function') {
      Drive.Permissions.create({ type: 'user', role: 'reader', emailAddress: email }, file.getId(), { sendNotificationEmail: false }); return true;
    }
  } catch (e1) {}
  try { file.addViewer(email); return true; } catch (e2) { return false; }
}
function lowerToViewer(file, email, permId) {   // ลดไม่สำเร็จ = สิทธิ์เดิมยังอยู่ ไม่มีใครหลุดจากไฟล์
  if (permId && typeof Drive !== 'undefined' && Drive.Permissions && typeof Drive.Permissions.update === 'function') {
    try { var r = Drive.Permissions.update({ role: 'reader' }, file.getId(), permId); return !(r && r.role && r.role !== 'reader'); } catch (e0) { return false; }
  }
  try { file.removeEditor(email); } catch (e1) { return false; }
  if (!addViewerQuiet(file, email)) { addEditorQuiet(file, email); return false; }
  try { return !emailMap(file.getEditors())[email]; } catch (e2) { return false; }
}
function giveView(file, emails, lower) {   // lower=false: ไม่รู้ว่าใครเป็นผู้รับผิดชอบ จึงไม่ลดสิทธิ์ใคร
  var out = { added: 0, lowered: 0, failed: [] }; if (!emails.length) return out;
  var cur = rolesNow(file); if (!cur) { out.failed = emails.slice(); return out; }
  for (var i = 0; i < emails.length; i++) {
    var em = emails[i], c = cur[em];
    if (!c) { if (addViewerQuiet(file, em)) out.added++; else out.failed.push(em); }
    else if (c.role === 'writer' && lower) { if (lowerToViewer(file, em, c.id)) out.lowered++; else out.failed.push(em); }
  }
  return out;
}
function exceptEmails(list, not) { return list.filter(function (e) { return not.indexOf(e) < 0; }); }
function kpiAdminFiles(dir, emails) {   // ไฟล์รวมที่คนวางเองหรือคัดลอกจากปีก่อน (เช่น ชีตพึงพอใจ) แอดมินหอก็เปิดดูได้เมื่อซิงก์
  var D = [dir]; [KPI_CEN_DIR, KPI_INFO_DIR].forEach(function (n) { for (var cd = dir.getFoldersByName(n); cd.hasNext();) { var c = cd.next(); if (!c.isTrashed()) D.push(c); } });
  for (var k = 0; k < D.length; k++) for (var it = D[k].getFiles(); it.hasNext();) { var f = it.next(); if (isKpiAdminFile(f.getName()) && !f.isTrashed()) giveView(f, emails, true); }
}
function addEditorQuiet(file, email) {
  try {
    if (typeof Drive !== 'undefined' && Drive.Permissions && typeof Drive.Permissions.create === 'function') {
      Drive.Permissions.create(
        { type: 'user', role: 'writer', emailAddress: email },
        file.getId(),
        { sendNotificationEmail: false }
      );
      return true;
    }
  } catch (e1) {}
  try {
    file.addEditor(email);
    return true;
  } catch (e2) {
    return false;
  }
}
function isDriveApiV3() {
  return typeof Drive !== 'undefined' && !!Drive.Files && typeof Drive.Files.create === 'function';
}
function setFilePermKeyProp(file, permKey) {
  var pk = cleanPermKey(permKey);
  if (!pk || typeof Drive === 'undefined') return;
  try {
    if (isDriveApiV3() && typeof Drive.Files.update === 'function') {
      Drive.Files.update({ appProperties: { perm_key: pk } }, file.getId());
    } else if (Drive.Properties && typeof Drive.Properties.insert === 'function') {
      Drive.Properties.insert({ key: 'perm_key', value: pk, visibility: 'PRIVATE' }, file.getId());
    }
  } catch (e) {}
}
function getFilePermKeyProp(file) {
  if (typeof Drive === 'undefined') return '';
  try {
    if (isDriveApiV3() && Drive.Files && typeof Drive.Files.get === 'function') {
      var meta = Drive.Files.get(file.getId(), { fields: 'appProperties' });
      if (meta && meta.appProperties && meta.appProperties.perm_key) {
        return cleanPermKey(meta.appProperties.perm_key);
      }
      return '';
    }
    if (Drive.Properties && typeof Drive.Properties.get === 'function') {
      var prop = Drive.Properties.get(file.getId(), 'perm_key', { visibility: 'PRIVATE' });
      if (prop && prop.value) return cleanPermKey(prop.value);
    }
  } catch (e) {}
  return '';
}
function sbFetchKpiEditorEmails(sb, orgOwnerId, permKey) {
  if (!orgOwnerId) return { emails: [], warning: 'org_not_configured' };
  if (!sb) return { emails: [], warning: 'sb_not_configured' };
  if (!permKey) return { emails: [], warning: null };
  try {
    var res = UrlFetchApp.fetch(sb.url + '/rest/v1/rpc/kpi_doc_editor_emails_for', {
      method: 'post',
      contentType: 'application/json',
      headers: {
        apikey: sb.key,
        Authorization: 'Bearer ' + sb.key
      },
      payload: JSON.stringify({
        p_org: String(orgOwnerId),
        p_perm_key: String(permKey)
      }),
      muteHttpExceptions: true
    });
    if (res.getResponseCode() < 200 || res.getResponseCode() >= 300) {
      return { emails: [], warning: 'sb_rpc_failed' };
    }
    var arr = JSON.parse(res.getContentText() || '[]');
    var out = [];
    if (!Array.isArray(arr)) return { emails: [], warning: 'sb_rpc_failed' };   // v2.9: อ่านรายชื่อไม่ได้ = ห้ามถอดใคร
    {
      for (var i = 0; i < arr.length; i++) {
        var em = typeof arr[i] === 'string' ? arr[i] : (arr[i] && arr[i].email);
        if (em) out.push(String(em).trim().toLowerCase());
      }
    }
    return { emails: out, warning: null };
  } catch (e) {
    return { emails: [], warning: 'sb_rpc_failed' };
  }
}
function sbFetchFileIdsByPermKey(sb, orgOwnerId, permKey, limit) {
  if (!sb || !orgOwnerId || !permKey) return [];
  try {
    var q = '?org_owner_id=eq.' + encodeURIComponent(String(orgOwnerId))
      + '&perm_key=eq.' + encodeURIComponent(String(permKey))
      + '&deleted_at=is.null&select=drive_file_id&limit=' + (limit || 200);
    var res = UrlFetchApp.fetch(sb.url + '/rest/v1/ward_files' + q, {
      method: 'get',
      headers: {
        apikey: sb.key,
        Authorization: 'Bearer ' + sb.key
      },
      muteHttpExceptions: true
    });
    if (res.getResponseCode() < 200 || res.getResponseCode() >= 300) return [];
    var rows = JSON.parse(res.getContentText() || '[]');
    var ids = [];
    if (Array.isArray(rows)) {
      for (var i = 0; i < rows.length; i++) {
        if (rows[i] && rows[i].drive_file_id) ids.push(String(rows[i].drive_file_id));
      }
    }
    return ids;
  } catch (e) {
    return [];
  }
}
function collectDriveFilesByPermKey(rootFolder, permKey, seenIds, outFiles, maxFiles) {
  var targetCats = ['KPI', 'เวชระเบียน_IC'];
  var stack = [];
  var cIt = rootFolder.getFolders();
  while (cIt.hasNext()) {
    var cd = cIt.next();
    if (!cd.isTrashed() && (targetCats.indexOf(cd.getName()) >= 0 || isKpiFolder(cd.getName()))) {
      stack.push({ folder: cd, depth: 0 });
    }
  }
  while (stack.length && outFiles.length < maxFiles) {
    var cur = stack.pop();
    var fIt = cur.folder.getFiles();
    while (fIt.hasNext() && outFiles.length < maxFiles) {
      var f = fIt.next();
      if (f.isTrashed()) continue;
      var fid = f.getId();
      if (seenIds[fid]) continue;
      if (getFilePermKeyProp(f) === permKey) {
        seenIds[fid] = true;
        outFiles.push(f);
      }
    }
    if (cur.depth < 3) {
      var subIt = cur.folder.getFolders();
      while (subIt.hasNext()) {
        var sub = subIt.next();
        if (!sub.isTrashed()) stack.push({ folder: sub, depth: cur.depth + 1 });
      }
    }
  }
}
function handleKpiShareSync(parentFolder, props, sbCfg, orgOwnerId, allowedEmail, body) {
  var permKey = cleanPermKey(body.permKey);
  if (!permKey) {
    return { ok: false, error: 'permKey ไม่ถูกต้อง (ต้องเป็น a-z หรือ _ ความยาว 1–32 ตัวอักษร)' };
  }
  var MAX_FILES = 200;
  var normAllowed = String(allowedEmail || '').trim().toLowerCase();
  var propEditors = parseEditorEmails(props.getProperty('KPI_EDITORS'), normAllowed);
  var rpcRes = sbFetchKpiEditorEmails(sbCfg, orgOwnerId, permKey);
  var skipRemove = !!rpcRes.warning;
  var desired = mergeEditorEmails([], rpcRes.emails || [], normAllowed), viewers = exceptEmails(propEditors, desired), lowered = 0;   // v2.9
  var desiredMap = {};
  for (var di = 0; di < desired.length; di++) desiredMap[desired[di]] = true;

  var protectedMap = {};
  if (normAllowed) protectedMap[normAllowed] = true;
  for (var pi = 0; pi < propEditors.length; pi++) protectedMap[propEditors[pi]] = true;

  var seenIds = {};
  var targetFiles = [];
  var sbIds = sbFetchFileIdsByPermKey(sbCfg, orgOwnerId, permKey, MAX_FILES);
  for (var si = 0; si < sbIds.length && targetFiles.length < MAX_FILES; si++) {
    var fid = sbIds[si];
    if (seenIds[fid]) continue;
    try {
      var f = DriveApp.getFileById(fid);
      if (f.isTrashed()) continue;
      if (!isFileInRoot(f, parentFolder)) continue;
      seenIds[fid] = true;
      targetFiles.push(f);
    } catch (fErr) {}
  }
  if (!sbCfg || targetFiles.length === 0) {
    collectDriveFilesByPermKey(parentFolder, permKey, seenIds, targetFiles, MAX_FILES);
  }

  var added = 0, removed = 0, failMap = {}, failedFiles = 0;
  for (var fi = 0; fi < targetFiles.length; fi++) {
    var tf = targetFiles[fi];
    try {
      tf.setSharing(DriveApp.Access.PRIVATE, DriveApp.Permission.NONE);
      tf.setShareableByEditors(false);
    } catch (shErr) {}
    var ownerEmail = '';
    try {
      var ow = tf.getOwner();
      if (ow && ow.getEmail) ownerEmail = String(ow.getEmail() || '').trim().toLowerCase();
    } catch (owErr) {}

    var curMap = {};
    try {
      var eds = tf.getEditors();
      for (var ei = 0; ei < eds.length; ei++) {
        var eEm = String(eds[ei].getEmail() || '').trim().toLowerCase();
        if (eEm) curMap[eEm] = true;
      }
    } catch (edErr) {}

    var bad = false;
    for (var ai = 0; ai < desired.length; ai++) {
      var addEm = desired[ai];
      if (addEm === ownerEmail || curMap[addEm]) continue;
      if (addEditorQuiet(tf, addEm)) added++;
      else { failMap[addEm] = true; bad = true; }
    }
    var gv = giveView(tf, exceptEmails(viewers, [ownerEmail]), !skipRemove); added += gv.added; lowered += gv.lowered;
    for (var gi = 0; gi < gv.failed.length; gi++) { failMap[gv.failed[gi]] = true; bad = true; }
    if (bad) failedFiles++;
    if (!skipRemove) {
      var curKeys = Object.keys(curMap);
      for (var ri = 0; ri < curKeys.length; ri++) {
        var remEm = curKeys[ri];
        if (remEm === ownerEmail || protectedMap[remEm] || desiredMap[remEm]) continue;
        try {
          tf.removeEditor(remEm);
          removed++;
        } catch (rmErr) {}
      }
    }
  }

  var out = { ok: true, permKey: permKey, files: targetFiles.length, added: added, removed: removed, skippedRemove: skipRemove, failed: Object.keys(failMap).length, failedFiles: failedFiles, lowered: lowered };
  if (rpcRes.warning) out.warning = rpcRes.warning;
  return out;
}

function jsonOut(obj) {
  return ContentService.createTextOutput(JSON.stringify(obj))
    .setMimeType(ContentService.MimeType.JSON);
}

/* ── IC / HAI Google Sheets Auto-Scan & Direct Sync ── */
function normWardKey(s) {
  return String(s || '')
    .replace(/^(หอผู้ป่วย|แผนก|งาน|ตึก|หน่วย)\s*/i, '')
    .replace(/[\s\u200B\uFEFF]+/g, '')
    .toLowerCase();
}
function normTabKey(s) {
  return String(s || '').replace(/[\s.]+/g, '').toLowerCase();
}
function handleSheetSyncIc(body, props) {
  var ssId = String((props && props.getProperty('IC_SHEET_ID')) || '').trim();
  var ward = String((props && props.getProperty('WARD_NAME')) || '').trim();
  if (!ssId || !ward) {
    return { ok: false, error: 'IC_SHEET_ID/WARD_NAME ยังไม่ได้ตั้งค่า' };
  }
  var targetKey = normWardKey(ward);
  if (!targetKey) {
    return { ok: false, error: 'IC_SHEET_ID/WARD_NAME ยังไม่ได้ตั้งค่า' };
  }

  var ss;
  try {
    ss = SpreadsheetApp.openById(ssId);
  } catch (openErr) {
    return { ok: false, error: 'บัญชี Google Drive นี้ยังไม่มีสิทธิ์เปิด/แก้ไขไฟล์ Google Sheets ส่วนกลาง กรุณาขอสิทธิ์ Editor ก่อนครับ' };
  }
  var tabName = String(body.tabName || '').trim();
  var monthName = String(body.monthName || '').trim();
  var tabs = ss.getSheets();
  var sheet = null;
  var tKey = normTabKey(tabName);
  var mKey = normTabKey(monthName);
  for (var i = 0; i < tabs.length; i++) {
    var nm = tabs[i].getName();
    var nk = normTabKey(nm);
    if ((tKey && nk === tKey) || (mKey && nk === mKey)) { sheet = tabs[i]; break; }
  }
  if (!sheet && tKey) {
    for (var i2 = 0; i2 < tabs.length; i2++) {
      var nk2 = normTabKey(tabs[i2].getName());
      if (nk2.indexOf(tKey) >= 0) { sheet = tabs[i2]; break; }
    }
  }
  if (!sheet) return { ok: false, notFound: true, error: 'ไม่พบแท็บเดือน "' + tabName + '" ใน Google Sheets' };

  // สแกนคอลัมน์ A-B (แถว 1-60) หาแถวที่ตรงกับชื่อแผนกตัวเอง
  var maxRow = Math.min(Math.max(sheet.getLastRow(), 40), 60);
  var maxCol = Math.min(Math.max(sheet.getLastColumn(), 12), 20);
  var vals = sheet.getRange(1, 1, maxRow, maxCol).getDisplayValues();
  var matchRow = -1, matchCol = -1, matchLabel = '';

  // รอบที่ 1: ตรงชื่อแผนกแบบแม่นยำ
  for (var r = 0; r < vals.length && matchRow < 0; r++) {
    for (var c = 0; c < Math.min(2, vals[r].length); c++) {
      var ck = normWardKey(vals[r][c]);
      if (ck && ck === targetKey) {
        matchRow = r + 1; matchCol = c + 1; matchLabel = String(vals[r][c]).trim(); break;
      }
    }
  }
  // รอบที่ 2: ตรงบางส่วน (เช่น "หอผู้ป่วยอายุรกรรมชาย" กับ "อายุรกรรมชาย")
  if (matchRow < 0 && targetKey.length >= 2) {
    for (var r2 = 0; r2 < vals.length && matchRow < 0; r2++) {
      for (var c2 = 0; c2 < Math.min(2, vals[r2].length); c2++) {
        var ck2 = normWardKey(vals[r2][c2]);
        if (ck2 && ck2.length >= 2 && (ck2.indexOf(targetKey) >= 0 || targetKey.indexOf(ck2) >= 0)) {
          matchRow = r2 + 1; matchCol = c2 + 1; matchLabel = String(vals[r2][c2]).trim(); break;
        }
      }
    }
  }
  if (matchRow < 0) {
    return { ok: false, notFound: true, tabName: sheet.getName(), ward: ward, error: 'สแกนไม่พบแผนก "' + ward + '" ในแท็บ "' + sheet.getName() + '"' };
  }
  if (body.scanOnly) {
    return { ok: true, matched: true, tabName: sheet.getName(), row: matchRow, matchedLabel: matchLabel, sheetName: ss.getName() };
  }

  // ตรวจหาคอลัมน์จากหัวตาราง (แถว 1-4) พร้อมค่าเริ่มต้นมาตรฐาน
  var cols = {
    dc: matchCol + 1, days: matchCol + 2, hai: matchCol + 3, rate: matchCol + 4,
    haiCase: matchCol + 5, device: matchCol + 6, annual: matchCol + 7, icRound: matchCol + 8
  };
  var hdrLimit = Math.min(4, vals.length);
  for (var hr = 0; hr < hdrLimit; hr++) {
    for (var hc = matchCol; hc < vals[hr].length; hc++) {
      var htxt = String(vals[hr][hc] || '').trim();
      if (!htxt) continue;
      var colIdx = hc + 1;
      if (/จำหน่าย|discharge/i.test(htxt)) cols.dc = colIdx;
      else if (/วันนอน|pt\s*day/i.test(htxt)) cols.days = colIdx;
      else if (/rate|อัตรา/i.test(htxt)) cols.rate = colIdx;
      else if (/กรณีพบ|ข้อมูลผู้ป่วย/i.test(htxt)) cols.haiCase = colIdx;
      else if (/device|อุปกรณ์/i.test(htxt)) cols.device = colIdx;
      else if (/สรุปรายปี|ตัวชี้วัด/i.test(htxt)) cols.annual = colIdx;
      else if (/ic\s*round/i.test(htxt)) cols.icRound = colIdx;
      else if (/จำนวน\s*hai|^hai$|ติดเชื้อ/i.test(htxt)) cols.hai = colIdx;
    }
  }

  var rec = body.record || {};
  function setVal(col, val, keepFormula) {
    if (val === '' || val === null || typeof val === 'undefined') return;
    var rng = sheet.getRange(matchRow, col);
    if (keepFormula && rng.getFormula()) return;
    rng.setValue(val);
  }
  setVal(cols.dc, rec.dc, false);
  setVal(cols.days, rec.days, false);
  setVal(cols.hai, rec.hai, false);
  if (rec.days > 0 && rec.hai !== '' && rec.hai !== null && typeof rec.hai !== 'undefined') {
    var rateVal = Math.round((Number(rec.hai) / Number(rec.days)) * 100000) / 100;
    setVal(cols.rate, rateVal, true);
  }
  setVal(cols.haiCase, rec.haiCase, false);
  setVal(cols.device, rec.device, false);
  setVal(cols.annual, rec.annual, false);
  setVal(cols.icRound, rec.icRound, false);
  SpreadsheetApp.flush();

  return {
    ok: true,
    synced: true,
    tabName: sheet.getName(),
    row: matchRow,
    matchedLabel: matchLabel,
    sheetName: ss.getName()
  };
}
