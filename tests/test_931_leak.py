#!/usr/bin/env python3
# .931 KPI data-leak points · Reviewer fixture (invented patients, Drive bridge is played back)
# L1 yearly backup (all patients): nurse refused, never saved to the device, uploaded copy has no Drive connection secret   L2 strict mode: no device download of the Service Profile or KPI files of the vault, general files and non-strict mode as before   L3 IC document refers to a patient by HN/AN, never by name
# Pass = "ALL LEAK-931 CASES PASSED"
import argparse, os, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
LIB = {k: open('/tmp/' + k, encoding='utf-8').read() for k in ('sweetalert2.all.min.js', 'jszip.min.js', 'html2canvas.min.js', 'jspdf.umd.min.js')}
SETUP = re.search(r'SETUP = r"""(.*?)"""', open(os.path.join(here, 'test_915_kpi_link.py'), encoding='utf-8').read(), re.S).group(1)
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'L931_FAIL {n} expected {exp}')
FAKE = r"""() => { window.__s = []; window.__u = []; window.__a = []; saveAs = (b, n) => { __s.push(n); }; gdAudit = (k, f, c, ok, d) => { __a.push([k, ok, d || '']); };
  gdUpload = async (b, fn) => { __u.push([fn, fn.endsWith('.json') ? await b.text() : '']); return { ok: true, url: 'https://drive.google.com/file/d/x/view', name: fn, fileId: 'x' }; }; kpiP1SyncCloud = async () => {}; window.open = () => null; window.__T = 'T'.repeat(40);
  window.__gd = (link, strict) => { state.orgInfo = Object.assign({}, state.orgInfo, { gdrive: { email: 'head@example.local', url: 'https://script.google.com/macros/s/abc/exec', token: link ? __T : '', strict } }); };
  const y = kpiFyBe() - 543; kpiRows = [{ id: '1', hn: '11111', an: '22222', pt_name: 'สมมติ ทดสอบ', admit_date: (y - 1) + '-11-01', diseases: ['_stroke'], hapi: { stroke: { cauti: 'Y' } } }, { id: '2', hn: '', an: '33333', pt_name: 'ตัวอย่าง สอง', admit_date: (y - 1) + '-11-02', diseases: ['_stroke'], hapi: { stroke: { pneu: 'Y' } } }];
  window.__pick = async (f, btn) => { __s.length = __u.length = __a.length = 0; const p = f(); await new Promise(r => setTimeout(r, 500)); const pop = Swal.getPopup(); const t = pop ? pop.innerText : ''; if (btn === 'ok') Swal.clickConfirm(); else Swal.close(); await new Promise(r => setTimeout(r, 700)); return t; }; }"""
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '; cx = br.new_context(viewport={'width': 390, 'height': 844}, timezone_id='Asia/Bangkok'); pg = cx.new_page(); errs = []; pg.on('pageerror', lambda e: errs.append(str(e)))
        def route(r):
            u = r.request.url
            for k, v in LIB.items():
                if k in u: return r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=v)
            r.continue_() if u.startswith(('file:', 'data:', 'blob:')) else r.abort()
        pg.route('**/*', route); pg.goto('file://' + path); pg.wait_for_timeout(1200); ev = pg.evaluate
        ev(SETUP, ['head', False, {}]); ev(FAKE)
        ARC = "async b => { await __pick(() => { kpiSpArchiveBackup(); }, 'ok'); const t = Swal.isVisible() ? Swal.getPopup().innerText : ''; Swal.close(); return [__s.length, __u.length, __a.map(x => x.join('|')).join(), t.replace(/\\s+/g, ' ')]; }"
        for strict in (False, True):
            ev("s => __gd(false, s)", strict); r = ev(ARC); C(E + f'L1 Drive off strict={strict}', [r[0], r[1], r[2], 'ต้องเชื่อมต่อ Google Drive' in r[3]], [0, 0, 'blocked_no_drive|false|patient_backup', True])
        ev("""() => { window.__sb = supabaseClient; const q = d => { const o = { then: (f, g) => Promise.resolve({ data: d, error: null, count: d.length }).then(f, g) }; ['select', 'eq', 'in', 'order', 'range', 'upsert'].forEach(k => { o[k] = () => o; }); return o; };   // .940: the backup reads the year from the database
          supabaseClient = Object.assign(Object.create(__sb), { from: () => q([]), rpc: f => f === 'pi_read' ? q(kpiRows) : Promise.resolve({ data: f === 'kpi_sp_archive_sig' ? { sig: 'x', cases: 0, days: 0, fixes: 0 } : {}, error: null }) }); }""")
        ev("() => __gd(true, true)"); r = ev(ARC); u = ev("() => __u[0]") or ['', '{}']; ev("() => { supabaseClient = __sb; }")
        C(E + 'L1 uploaded', [r[0], r[1], 'สมมติ ทดสอบ' in u[1], '"patients_count": 2' in u[1], 'T' * 40 in u[1], 'script.google' in u[1]], [0, 1, True, True, False, False])
        C(E + 'L1 secret still on the page', ev("() => gdCfg().token === __T"), True)
        SP = "async () => { __s.length = __a.length = 0; kpiSpExportPdf(); for (let i = 0; i < 240 && !(Swal.isVisible() && /Drive แล้ว/.test(Swal.getPopup().innerText)); i++) await new Promise(r => setTimeout(r, 250)); const c = Swal.getCancelButton(), v = !!c && getComputedStyle(c).display !== 'none'; Swal.clickCancel(); await new Promise(r => setTimeout(r, 500)); Swal.close(); return [v, __s.length, __a.map(x => x[0]).join()]; }"
        C(E + 'L2 profile strict', ev(SP), [False, 0, '']); ev("() => __gd(true, false)"); C(E + 'L2 profile open', ev(SP), [True, 1, 'local_download'])
        VO = "async ([strict, row]) => { __gd(true, strict); gdVaultRows = [Object.assign({ drive_file_id: 'v', drive_url: 'https://drive.google.com/x' }, row)]; let b = null; await __pick(() => { gdVaultOpen('v'); setTimeout(() => { const c = Swal.getConfirmButton(), d = Swal.getDenyButton(); b = [getComputedStyle(c).display !== 'none', getComputedStyle(d).display !== 'none']; }, 350); }, ''); return b; }"
        for n, st, row, exp in [('KPI xlsx', True, {'filename': 'a.xlsx', 'category': 'FILE KPI 2570'}, False), ('perm key', True, {'filename': 'a.docx', 'category': 'x', 'perm_key': 'pc'}, False), ('backup', True, {'filename': 'Backup_Snapshot_a.json', 'category': 'เอกสารทั่วไป'}, False), ('KPI pdf view', True, {'filename': 'a.pdf', 'category': 'FILE KPI 2570'}, True), ('schedule', True, {'filename': 'a.xlsx', 'category': 'ตารางเวร'}, True), ('KPI not strict', False, {'filename': 'a.xlsx', 'category': 'FILE KPI 2570'}, True)]:
            C(E + 'L2 vault ' + n, ev(VO, [st, row]), [exp, True])
        C(E + 'L3 auto', ev("() => kpiDocAutoMonth(kpiFyBe(), 11).haiCase"), 'HN 11111 (CAUTI), AN 33333 (Pneumonia)')
        C(E + 'L3 typed', ev("() => ['HN 11111 · สมมติ ทดสอบ (AN 22222)', 'HN 11111 สมมติ ทดสอบ (CAUTI)', 'ตัวอย่าง สอง (AN 33333)', 'สมมติ ทดสอบ', 'แผลผ่าตัด', ''].map(kpiNoPtName)"), ['HN 11111 (AN 22222)', 'HN 11111 (CAUTI)', '(AN 33333)', 'สมมติ ทดสอบ', 'แผลผ่าตัด', ''])
        ev(SETUP, ['nurse', False, {}]); ev(FAKE); ev("() => __gd(false, true)")
        r = ev("async () => { const t = await __pick(() => { kpiSpArchiveBackup(); }, ''); return [__s.length, __u.length, t]; }"); C(E + 'L1 nurse', [r[0], r[1], 'เฉพาะหัวหน้าหอ' in r[2]], [0, 0, True]); C(E + 'errors', errs, []); br.close()
if fails: raise SystemExit('FAILED: ' + ', '.join(fails))
print('ALL LEAK-931 CASES PASSED')
