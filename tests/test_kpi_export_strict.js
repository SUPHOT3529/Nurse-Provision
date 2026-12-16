#!/usr/bin/env node
/**
 * Unit test for Hospital/index.html — P1-08 (A-04) Strict Mode Export Guard
 * Extracts real functions (gdStrictBlockHtml, kpiStrictHideExport, kpiDeliverDoc, gdDeliver)
 * directly from Hospital/index.html and verifies:
 *  - Strict ON + non-exec (nurse): local / gdocs / drive / silent_sync / PDF Studio -> NO saveAs,
 *    gdAudit('blocked_no_drive', ...) or Drive upload only, exact U1 non-exec message
 *  - Strict OFF -> saveAs works as before
 */
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const assert = require('assert');

const htmlPath = [
  process.env.HOSPITAL_HTML,
  path.resolve(__dirname, '../Hospital/index.html'),
  path.resolve(__dirname, '../../work_881_in/Hospital/index.html'),
  path.resolve(__dirname, '../../Hospital/index.html'),
].find((p) => p && fs.existsSync(p));

if (!htmlPath) {
  throw new Error('Hospital/index.html not found (set HOSPITAL_HTML or extract alongside Hospital/index.html)');
}
const htmlText = fs.readFileSync(htmlPath, 'utf8');

function extractFn(name) {
  const re = new RegExp(`(?:async\\s+)?function\\s+${name}\\s*\\([^)]*\\)\\s*\\{`);
  const m = re.exec(htmlText);
  if (!m) throw new Error('Function not found in Hospital/index.html: ' + name);
  let i = m.index + m[0].length - 1, depth = 0, inStr = null, esc = false;
  for (; i < htmlText.length; i++) {
    const ch = htmlText[i];
    if (inStr) {
      if (esc) { esc = false; continue; }
      if (ch === '\\') { esc = true; continue; }
      if (ch === inStr) inStr = null;
      continue;
    }
    if (ch === "'" || ch === '"' || ch === '`') { inStr = ch; continue; }
    if (ch === '{') depth++;
    else if (ch === '}') { depth--; if (depth === 0) return htmlText.slice(m.index, i + 1); }
  }
  throw new Error('Unclosed function: ' + name);
}

const extracted = [
  extractFn('gdStrictBlockHtml'),
  extractFn('kpiStrictHideExport'),
  extractFn('kpiDeliverDoc'),
  extractFn('gdDeliver'),
].join('\n\n');

// Also verify PDF Studio (pdsDialog) uses kpiStrictHideExport() to hide Deny & Drive buttons
const pdsSnippet = extractFn('pdsDialog');
assert(pdsSnippet.includes('kpiStrictHideExport'), 'pdsDialog must check kpiStrictHideExport()');
assert(pdsSnippet.includes('showDenyButton: !_hideExp'), 'pdsDialog must hide Deny button when _hideExp is true');

function makeHarness({ strict = true, canEdit = false, driveReady = false, uploadFail = false }) {
  const log = { saveAs: [], audits: [], uploads: [], warns: [], errors: [], successes: [] };
  const ctx = {
    console,
    window: { open: () => ({ closed: false, document: { write: () => {} }, location: {}, close: () => {} }) },
    gdCfg: () => ({ strict, email: 'head@hospital.go.th' }),
    gdCanEdit: () => canEdit,
    gdReady: () => driveReady,
    gdNormCat: (cat) => cat || 'KPI',
    mEsc: (s) => String(s || ''),
    kpiGoogleDocsUrl: (fid) => 'https://docs.google.com/document/d/' + (fid || 'mock') + '/edit',
    kpiGdocsTrack: () => {},
    kpiGdocsGet: () => null,
    saveAs: (blob, fn) => { log.saveAs.push(fn); },
    gdAudit: (action, fn, cat, ok, detail) => { log.audits.push({ action, fn, cat, ok, detail }); },
    gdUpload: async (blob, fn, cat, extra) => {
      if (uploadFail) throw new Error('upload_failed_mock');
      log.uploads.push({ fn, cat, extra });
      return { ok: true, fileId: 'drv_1', name: fn, folder: cat, url: 'https://drive.google.com/file/d/drv_1/view' };
    },
    showWarn: (t, m) => { log.warns.push({ t, m }); },
    showError: (t, m) => { log.errors.push({ t, m }); },
    showSuccess: (t, m) => { log.successes.push({ t, m }); },
    Swal: {
      fire: async () => ({ isConfirmed: true, isDenied: false }),
      showLoading: () => {},
      close: () => {},
    },
  };
  vm.createContext(ctx);
  vm.runInContext(extracted, ctx);
  return { ctx, log };
}

async function run() {
  let passed = 0;
  async function test(name, fn) {
    await fn();
    passed++;
    console.log(`PASS [${String(passed).padStart(2, '0')}] ${name}`);
  }

  await test('1. Strict ON + non-exec + unlinked: kpiDeliverDoc(local) -> NO saveAs + gdAudit(blocked_no_drive) + U1 msg', async () => {
    const { ctx, log } = makeHarness({ strict: true, canEdit: false, driveReady: false });
    const ok = await ctx.kpiDeliverDoc(Buffer.from('x'), 'DM_2570.xlsx', 'KPI', '', 'local', 'dm', 'dm');
    assert.strictEqual(ok, false);
    assert.strictEqual(log.saveAs.length, 0);
    assert.strictEqual(log.uploads.length, 0);
    assert(log.audits.some((a) => a.action === 'blocked_no_drive'));
    assert.match(log.warns[0].m, /ส่งออกเอกสารได้เฉพาะหัวหน้า/);
  });

  await test('2. Strict ON + non-exec + unlinked: kpiDeliverDoc(gdocs) -> NO saveAs + gdAudit(blocked_no_drive)', async () => {
    const { ctx, log } = makeHarness({ strict: true, canEdit: false, driveReady: false });
    const ok = await ctx.kpiDeliverDoc(Buffer.from('x'), 'DM_2570.xlsx', 'KPI', '', 'gdocs', 'dm', 'dm');
    assert.strictEqual(ok, false);
    assert.strictEqual(log.saveAs.length, 0);
    assert(log.audits.some((a) => a.action === 'blocked_no_drive'));
  });

  await test('3. Strict ON + non-exec + unlinked: kpiDeliverDoc(drive) -> NO saveAs + gdAudit(blocked_no_drive)', async () => {
    const { ctx, log } = makeHarness({ strict: true, canEdit: false, driveReady: false });
    const ok = await ctx.kpiDeliverDoc(Buffer.from('x'), 'DM_2570.xlsx', 'KPI', '', 'drive', 'dm', 'dm');
    assert.strictEqual(ok, false);
    assert.strictEqual(log.saveAs.length, 0);
    assert(log.audits.some((a) => a.action === 'blocked_no_drive'));
  });

  await test('4. Strict ON + non-exec + unlinked: kpiDeliverDoc(silent_sync) -> NO saveAs, returns false', async () => {
    const { ctx, log } = makeHarness({ strict: true, canEdit: false, driveReady: false });
    const ok = await ctx.kpiDeliverDoc(Buffer.from('x'), 'DM_2570.xlsx', 'KPI', '', 'silent_sync', 'dm', 'dm');
    assert.strictEqual(ok, false);
    assert.strictEqual(log.saveAs.length, 0);
    assert.strictEqual(log.uploads.length, 0);
  });

  await test('5. Strict ON + non-exec + unlinked: gdDeliver (PDF Studio / general) -> NO saveAs + gdAudit(blocked_no_drive)', async () => {
    const { ctx, log } = makeHarness({ strict: true, canEdit: false, driveReady: false });
    const ok = await ctx.gdDeliver(Buffer.from('pdf'), 'Report.pdf', 'KPI', '');
    assert.strictEqual(ok, false);
    assert.strictEqual(log.saveAs.length, 0);
    assert(log.audits.some((a) => a.action === 'blocked_no_drive'));
  });

  await test('6. Strict ON + non-exec: kpiStrictHideExport() = true (hides PDF Studio Deny/Drive & export buttons)', async () => {
    const { ctx } = makeHarness({ strict: true, canEdit: false, driveReady: true });
    assert.strictEqual(ctx.kpiStrictHideExport(), true);
  });

  await test('7. Strict ON + Drive linked: kpiDeliverDoc(local) & gdDeliver -> Drive upload only, NO saveAs', async () => {
    const { ctx, log } = makeHarness({ strict: true, canEdit: false, driveReady: true });
    const ok1 = await ctx.kpiDeliverDoc(Buffer.from('x'), 'MED_error.xlsx', 'KPI', '', 'local', 'med', 'no_med');
    const ok2 = await ctx.gdDeliver(Buffer.from('pdf'), 'Schedule.pdf', 'ตารางเวร', '');
    assert.strictEqual(ok1, true);
    assert.strictEqual(ok2, true);
    assert.strictEqual(log.saveAs.length, 0, 'saveAs must NEVER be called in strict mode');
    assert.strictEqual(log.uploads.length, 2);
  });

  await test('8. Strict OFF: kpiDeliverDoc(local) & gdDeliver -> saveAs works as before + kpiStrictHideExport() = false', async () => {
    const { ctx, log } = makeHarness({ strict: false, canEdit: false, driveReady: false });
    assert.strictEqual(ctx.kpiStrictHideExport(), false);
    await ctx.kpiDeliverDoc(Buffer.from('x'), 'DM_2570.xlsx', 'KPI', '', 'local', 'dm', 'dm');
    await ctx.gdDeliver(Buffer.from('pdf'), 'Schedule.pdf', 'ตารางเวร', '');
    assert.deepStrictEqual(log.saveAs, ['DM_2570.xlsx', 'Schedule.pdf']);
    assert(log.audits.some((a) => a.action === 'local_download' && a.fn === 'Schedule.pdf'));
  });

  console.log(`\nALL ${passed} P1-08 STRICT EXPORT TESTS PASSED`);
}

run().catch((e) => { console.error(e); process.exit(1); });
