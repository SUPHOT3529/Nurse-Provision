#!/usr/bin/env python3
# .918 FILE KPI folder · Reviewer fixture (fake patients · Drive bridge simulated in the page, nothing leaves it)
# D1 first pass uploads every KPI file (xlsx/docx/pdf) with and without an owner, unique names, one folder   D2 nothing changed = no upload, also next open   D3 one document changed = only its files
# D4 the month on screen never moves, no popup, no theme flash, no document saved   D5 each month has its own content   D6 incomplete data = no upload   D7 old bridge / wrong role = no upload
# D8 failed file retried   D9 file deleted from Drive comes back   D10 valid non-blank files   D11 status bar + list on phone/desktop, not shown to nurses   D12 last fiscal year still synced in Oct-Dec
# D13 (.947) a monthly disease register sent to Drive carries the document key, so its owner can open it
# Pass = "ALL KPI-918 CASES PASSED"
import argparse, os, re, base64, io, zipfile
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium'); ap.add_argument('--shots', default=''); ap.add_argument('--dump', default='')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []
LIB = {k: open('/tmp/' + k, encoding='utf-8').read() for k in ('sweetalert2.all.min.js', 'jszip.min.js', 'html2canvas.min.js', 'jspdf.umd.min.js')}
SETUP = re.search(r'SETUP = r"""(.*?)"""', open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'test_915_kpi_link.py'), encoding='utf-8').read(), re.S).group(1)
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'K918_FAIL {n} expected {exp}')
PREP = r"""() => { state.orgInfo.ward = 'หอผู้ป่วยอายุรกรรมชาย'; state.orgInfo.hospital = 'รพ.ทดสอบ'; state.orgInfo.gdrive = { email: 't@example.com', url: 'https://script.google.com/macros/s/TEST/exec', token: 'x'.repeat(40), folderId: 'f' };
  window.hasEditAccess = () => true; window.__W = []; window.__D = {}; window.__up = []; window.__ver = '2.6'; window.__failFn = ''; window.__ym = []; window.__sw = 0; window.__dk = 0; window.__sbErr = false; window.__n5 = 0;
  const fire = Swal.fire.bind(Swal); Swal.fire = (...x) => { __sw++; return fire(...x); }; new MutationObserver(() => { __dk++; }).observe(document.documentElement, { attributes: true, attributeFilter: ['class'] });
  const R = (d, e) => { const r = Promise.resolve({ data: d, error: e || null }), h = { get: (t, k) => k === 'then' ? r.then.bind(r) : k === 'maybeSingle' || k === 'single' ? async () => ({ data: null, error: null }) : () => new Proxy({}, h) }; return new Proxy({}, h); };
  const wf = () => { let c = ''; const h = { get: (t, k) => k === 'then' ? (f, g) => Promise.resolve({ data: __W.filter(x => x.category === c), error: null }).then(f, g) : (x, y) => { if (k === 'eq' && x === 'category') c = y; return new Proxy({}, h); } }; return new Proxy({}, h); };
  supabaseClient.from = t => t === 'ward_files' ? wf() : t === 'kpi_service_profile_yearly' ? R(__sbErr ? null : [{ fy_be: 2570, metrics_json: { wl: {}, ind: {} } }], __sbErr ? { message: 'down' } : null) : t === 'pi_records' ? R(kpiRows || []) : R([]);
  gdAudit = async () => {}; const of = window.fetch; window.fetch = async (u, o) => { if (!/script\.google\.com/.test(String(u))) return of(u, o); const b = JSON.parse(o.body), J = j => ({ ok: true, json: async () => j });
    if (b.action === 'list') { __n5++; return J({ ok: true, version: __ver, files: [], supabaseSynced: true }); }
    __ym.push(JSON.stringify([kpiYm, kpiPeriod.mode, kpiDocDmM])); if (__failFn && b.filename.includes(__failFn)) return J({ ok: false, error: 'quota' });
    __up.push(b.filename); __D[b.filename] = b; __W = __W.filter(x => !(x.filename === b.filename && x.category === b.category)).concat({ filename: b.filename, note: b.note, category: b.category, drive_url: 'https://drive.example.local/' + encodeURIComponent(b.filename), updated_at: '2027-01-20T03:00:00Z' });
    return J({ ok: true, name: b.filename, fileId: 'x', url: 'https://drive.example.local/x', folderUrl: 'https://drive.example.local/folder', supabaseSynced: true }); };
  const P = (id, d, dz, x) => Object.assign({ id, an: 'AN' + id, hn: 'HN' + id, pt_name: 'ผู้ป่วย' + id, admit_date: d, nurse_id: __n[0], diseases: dz, hapi: {}, braden: 12, bi: 20 }, x);
  kpiRows = [P('1', '2026-12-03', ['_stroke'], { discharge_date: '2026-12-20', new_status: 'เกิด', new_date: '2026-12-10', new_stage: '2' }), P('2', '2027-01-04', ['_stemi'])]; kpiYm = { yBE: 2570, m: 3 }; kpiPeriod = { mode: 'q2', day: '', from: '', to: '' }; kpiDocYmApply(kpiYm); kpiP1State.subsOk = true; kpiTodoPop = () => {}; }"""
SEED = {'sepsis': {'v': '1', 'data': {'sepsis': {'2569-12': [{'name': 'เคสธันวา', 'hn': '1'}], '2570-01': [{'name': 'เคสมกรา', 'hn': '2'}]}}}, 'dm': {'v': '1', 'data': {'dm': {'2570': {'12': {'admitTotal': 7}}}}}, 'no': {'v': '1', 'data': {'no': {'2570': {'12': {'med': 3}}}}}}
RUN = "async f => { __up = []; await kpiFsRun(f); return __up.length; }"
def text(b64):
    b = base64.b64decode(b64)
    if b[:4] == b'%PDF': return b
    z = zipfile.ZipFile(io.BytesIO(b)); return ''.join(z.read(n).decode('utf-8', 'ignore') for n in z.namelist() if n.endswith('.xml'))
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '
        def page(t, w=1366, role='head'):
            cx = br.new_context(viewport={'width': w, 'height': 900}, timezone_id='Asia/Bangkok'); pg = cx.new_page(); pg.clock.install(time=t); pg.out = []; pg.errs = []; pg.on('pageerror', lambda e: pg.errs.append(str(e)))
            def route(r):
                u = r.request.url
                for k, v in LIB.items():
                    if k in u: return r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=v)
                if u.startswith(('file:', 'data:', 'blob:')): return r.continue_()
                if not re.search(r'jsdelivr|fonts\.g|supabase', u): pg.out.append(u[:70])
                r.abort()
            pg.route('**/*', route); pg.goto('file://' + path); pg.wait_for_timeout(1500)
            if not pg.evaluate("() => typeof kpiFsRun === 'function'"): return None
            pg.evaluate(SETUP, [role, False, SEED]); pg.evaluate(PREP); return pg
        pg = page('2027-01-20T10:00:00+07:00')
        if not pg: print('K918_FAIL no FILE KPI sync in this build'); fails.append('D0'); break
        n = pg.evaluate(RUN, False); L = pg.evaluate("() => kpiFs.list"); names = [x['fn'] for x in L]
        C(E + 'D1 errors', [pg.evaluate("() => kpiFs.err"), [x for x in L if x.get('err')]], ['', []])
        C(E + 'D1 all uploaded, unique, one folder', [n == len(L), len(set(names)) == len(names), pg.evaluate("() => [...new Set(Object.values(__D).map(b => b.category + '|' + b.periodYm))]")], [True, True, ['FILE KPI 2570|null']])
        C(E + 'D1 every document has files', pg.evaluate("() => KPI_P1_DOCS.map(d => d.key).filter(k => !['xlsx', 'docx'].some(x => kpiFs.list.some(f => f.pk === k && f.fn.endsWith(x))) || !kpiFs.list.some(f => f.pk === k && f.fn.endsWith('.pdf')))"), [])
        C(E + 'D1 count', [len([x for x in names if x.endswith(e)]) for e in ('.xlsx', '.docx', '.pdf')], [21, 6, 47])
        C(E + 'D4', pg.evaluate("() => [[...new Set(__ym)], JSON.stringify([kpiYm, kpiPeriod.mode, kpiDocDmM]), __sw, __dk, __log.filter(x => x[0] === 'kpi_doc_data_save').length]"), [['[{"yBE":2570,"m":3},"q2",3]'], '[{"yBE":2570,"m":3},"q2",3]', 0, 0, 0])
        D = pg.evaluate("() => Object.fromEntries(Object.entries(__D).map(([k, b]) => [k, b.dataBase64]))")
        s12, s1 = text(D['Sepsis_Form_ธันวาคม_2569.docx']), text(D['Sepsis_Form_มกราคม_2570.docx'])
        C(E + 'D5', ['เคสธันวา' in s12, 'เคสมกรา' in s12, 'เคสมกรา' in s1, 'เคสธันวา' in s1, 'ผู้ป่วย1' in text(D['KPI_แผลกดทับ_ธันวาคม_2569.xlsx']), 'ผู้ป่วย1' in text(D['KPI_แผลกดทับ_ตุลาคม_2569.xlsx'])], [True, False, True, False, True, False])
        C(E + 'D10', [k for k, v in D.items() if (lambda b: len(b) < 1500 or (k.endswith('.pdf') and (b[:4] != b'%PDF' or len(b) < 9000)))(base64.b64decode(v))], [])
        if a.dump:
            for k, v in D.items(): open(os.path.join(a.dump, k), 'wb').write(base64.b64decode(v))
        C(E + 'D2 again', pg.evaluate(RUN, True), 0)
        C(E + 'D13 owner label', pg.evaluate("async () => { const o = []; for (const g of ['_sepsis', '_dm', '_pc', '_phlebitis']) { __up = []; await kpiExportCustomDzXlsx(g, 'silent_sync'); o.push(__D[__up[0]].permKey); __W = __W.filter(x => x.filename !== __up[0]); delete __D[__up[0]]; } return [...o, kpiWorkLb('KPI_Sepsis_รายเดือน_ธันวาคม_2569.xlsx')]; }"), ['sepsis', 'dm', 'pc', 'phlebitis', 'ทะเบียนผู้ป่วยของเดือนนี้'])   # .947
        pg.evaluate("() => { kpiFs.sig = ''; kpiFs.bridge = 0; }"); pg.clock.set_system_time('2027-01-20T10:12:00+07:00'); C(E + 'D2 reopen', pg.evaluate(RUN, False), 0)
        pg.evaluate("() => { __S.dm = { v: '9', data: { dm: { '2570': { '12': { admitTotal: 8 } } } } }; }"); pg.evaluate(RUN, True)
        C(E + 'D3', pg.evaluate("() => __up.slice().sort()"), ['DM_หอผู้ป่วยอายุรกรรมชาย_ปีงบ2570.xlsx', 'ร่าง_DM_2569-12.pdf', 'ร่าง_DM_2570-01.pdf'])   # .941: one draft per month, from the changed month on
        pg.evaluate("() => { __W = __W.filter(x => x.filename !== 'MED error.xlsx'); }"); pg.evaluate(RUN, True); C(E + 'D9', pg.evaluate("() => __up"), ['MED error.xlsx'])
        pg.evaluate("() => { __S.dm = { v: '10', data: { dm: { '2570': { '12': { admitTotal: 9 } } } } }; __failFn = 'DM_'; }"); pg.evaluate(RUN, True); r1 = pg.evaluate("() => [__up.length, kpiFs.err, kpiFs.sig === '' || kpiFs.err !== '']")
        pg.evaluate("() => { __failFn = ''; kpiFs.sig = ''; }"); C(E + 'D8', [r1, pg.evaluate(RUN, False), pg.evaluate("() => kpiFs.err")], [[0, 'ส่งไม่สำเร็จ 3 ไฟล์', True], 3, ''])
        C(E + 'D6 patients', pg.evaluate("async () => { const o = kpiLoad, r = kpiRows; kpiLoad = async () => { kpiRows = []; kpiErr = 'offline'; }; __up = []; await kpiFsRun(true); const x = [__up.length, kpiFs.err]; kpiLoad = o; kpiRows = r; kpiErr = ''; return x; }"), [0, 'offline'])
        C(E + 'D6 profile', pg.evaluate("async () => { __sbErr = true; __up = []; await kpiFsRun(true); __sbErr = false; return [__up.length, kpiFs.err]; }"), [0, 'down'])
        C(E + 'D7 bridge', pg.evaluate("async () => { __W = []; __ver = undefined; __up = []; await kpiFsRun(true); return [__up.length, kpiFs.err]; }"), [0, 'ต้องอัปเดตสะพาน Google Drive เป็น v2.6 ก่อน'])
        C(E + 'D7 role', pg.evaluate("async () => { __ver = '2.6'; const u = currentLocalUser; currentLocalUser = Object.assign({}, u, { role: 'nurse', nurseId: __n[0] }); __up = []; __n5 = 0; await kpiFsRun(true); const x = [__up.length, __n5, kpiP1DocsHubHTML().bar.includes('kfsBar')]; currentLocalUser = u; return x; }"), [0, 0, False])
        C(E + 'D4 end', [pg.evaluate("() => __sw"), pg.out, pg.errs], [0, [], []]); pg.context.close()
        for w in (390, 820, 1366):
            pg = page('2027-01-20T10:00:00+07:00', w); pg.evaluate("() => { switchTab('kpi'); kpiView = 'docs'; kpiP1State.docSub = 'hub'; kpiFs.list = [{ fn: 'DM_หอผู้ป่วยอายุรกรรมชาย_ปีงบ2570.xlsx', t: 'DM', pk: 'dm', url: 'https://drive.example.local/x', at: '2027-01-20T03:00:00Z' }, { fn: 'x.pdf', t: 'Stroke', pk: '_stroke', err: 'quota' }, { fn: 'p.xlsx', t: 'สถิติ', pk: '', none: 1 }]; kpiFs.at = 1800000000000; }")
            pg.evaluate("() => renderKpi()"); pg.wait_for_timeout(500)
            fit = "s => [...document.querySelectorAll(s)].every(e => { const r = e.getBoundingClientRect(); return r.width > 0 && r.left >= 0 && r.right <= innerWidth + 1; })"
            C(E + f'D11 bar {w}', [pg.evaluate("() => document.querySelector('#kfsBar span').textContent.startsWith('✅ 1/2 ไฟล์')"), pg.evaluate(fit, '#kfsBar, #kfsBar button')], [True, True])
            if a.shots: pg.screenshot(path=f'{a.shots}/bar_{w}.png')
            pg.click('[data-k=fs-list]'); pg.wait_for_timeout(500); C(E + f'D11 list {w}', [pg.evaluate("() => document.querySelectorAll('.kfs-r').length"), pg.evaluate(fit, '.kfs-r, .kfs-r a')], [3, True])
            if a.shots: pg.screenshot(path=f'{a.shots}/list_{w}.png')
            pg.context.close()
        pg = page('2027-10-15T10:00:00+07:00'); pg.evaluate("() => { kpiYm = { yBE: 2570, m: 10 }; }"); pg.evaluate("async () => { const o = kpiFsGrab; kpiFsGrab = async j => ({ fn: j.cat + j.t + j.ym.m + Math.random(), none: 1 }); await kpiFsRun(true); kpiFsGrab = o; }")
        C(E + 'D12', pg.evaluate("() => [...new Set(kpiFs.list.map(x => x.cat))]"), ['FILE KPI 2571', 'FILE KPI 2570']); pg.context.close(); br.close()
if fails: print('FAILED', fails); raise SystemExit(1)
print('ALL KPI-918 CASES PASSED')
