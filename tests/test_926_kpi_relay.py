#!/usr/bin/env python3
# .926 responsible nurse updates the FILE KPI files of own documents through the relay · Reviewer fixture (fake patients, relay simulated in the page)
# Z1 no Drive secret or direct call from the nurse's device, only own documents, whole-ward files left to the head   Z2 unchanged = nothing sent, saved = sent   Z3 ward totals must be loaded before a file is built, otherwise not sent
# Z4 relay not installed = one try then quiet   Z5 nurse without a duty never syncs, approved copies stay with the head   Z6 the head still uses the direct way   Z7 busy Drive = tried again later
# Pass = "ALL KPI-926 CASES PASSED"
import argparse, os, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
LIB = {k: open('/tmp/' + k, encoding='utf-8').read() for k in ('sweetalert2.all.min.js', 'jszip.min.js', 'html2canvas.min.js', 'jspdf.umd.min.js')}
SETUP = re.search(r'SETUP = r"""(.*?)"""', open(os.path.join(here, 'test_915_kpi_link.py'), encoding='utf-8').read(), re.S).group(1)
PREP = re.search(r'PREP = r"""(.*?)"""', open(os.path.join(here, 'test_918_kpi_files.py'), encoding='utf-8').read(), re.S).group(1)
REL = r"""() => { delete state.orgInfo.gdrive.token; window.__rl = []; window.__re = null; window.hasEditAccess = () => false; kpiFsIdle = async () => {}; window.__miss = false;
  const own = { dm: [__n[0]], _stemi: [__n[0]], pi: [__n[0]] }; Object.keys(kpiDocOwnersMap).forEach(k => delete kpiDocOwnersMap[k]); Object.assign(kpiDocOwnersMap, own); kpiDocOwnersLoad = async () => {};
  const r0 = supabaseClient.rpc; supabaseClient.rpc = (n, p) => n === 'pi_ward_summary' ? Promise.resolve(__miss ? { data: null, error: { message: 'down' } } : { data: { pi: { N: 40, risk: 4 }, stemi: {}, stroke: {} }, error: null }) : r0(n, p);
  supabaseClient.functions = { invoke: async (f, { body }) => { __rl.push([f, body]); if (__re) return { data: null, error: { name: 'FunctionsHttpError', message: 'x', context: new Response(JSON.stringify({ error: __re[1] }), { status: __re[0] }) } };
    __W = __W.filter(x => x.filename !== body.filename).concat({ filename: body.filename, note: body.note, category: body.category, drive_url: 'https://drive.google.com/x', updated_at: '2027-01-20T03:00:00Z' }); return { data: { ok: true, fileId: 'F', url: 'https://drive.google.com/x' }, error: null }; } }; }"""
RUN = "async f => { __rl = []; __up = []; await kpiFsRun(f); return [__rl.length, __up.length]; }"
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'K926_FAIL {n} expected {exp}')
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '
        def page(role, relay=True):
            cx = br.new_context(viewport={'width': 1366, 'height': 900}, timezone_id='Asia/Bangkok'); pg = cx.new_page(); pg.clock.install(time='2027-01-20T10:00:00+07:00'); pg.errs = []; pg.on('pageerror', lambda e: pg.errs.append(str(e)))
            def route(r):
                u = r.request.url
                for k, v in LIB.items():
                    if k in u: return r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=v)
                r.continue_() if u.startswith(('file:', 'data:', 'blob:')) else r.abort()
            pg.route('**/*', route); pg.goto('file://' + path); pg.wait_for_timeout(1500)
            if not pg.evaluate("() => typeof kpiFsRelay === 'function'"): return None
            pg.evaluate(SETUP, [role, False, {'dm': {'v': '1', 'data': {'dm': {'2570': {'12': {'admitTotal': 7}}}}}}]); pg.evaluate(PREP)
            if relay: pg.evaluate(REL)
            pg.evaluate("async () => { await kpiDocCloudLoad(true); }"); return pg
        pg = page('owner')
        if not pg: print('K926_FAIL no .926 functions in this build'); fails.append('Z0'); break
        C(E + 'Z1 gates', pg.evaluate("() => [kpiFsHead(), kpiFsOwner(), kpiFsCan(), gdReady()]"), [False, True, True, False])
        n = pg.evaluate(RUN, True); C(E + 'Z1 sent', [n[0] > 0, n[1], pg.evaluate("() => [kpiFs.err, [...new Set(__rl.map(x => x[0] + '|' + x[1].permKey))].sort(), [...new Set(__rl.map(x => x[1].category))], __rl.some(x => /token|script\\.google/.test(Object.keys(x[1]).join())), __rl.every(x => /^ซิงก์ [a-z0-9]{4,24}$/.test(x[1].note) && x[1].dataBase64.length > 1000)]")], [True, 0, ['', ['kpi-drive-relay|_stemi', 'kpi-drive-relay|dm', 'kpi-drive-relay|pi'], ['FILE KPI 2570'], False, True]])
        C(E + 'Z1 whole-ward files', pg.evaluate("() => __rl.filter(x => x[1].permKey === 'pi' && !/รวมทั้งหมด/.test(x[1].filename)).map(x => x[1].filename)"), [])
        C(E + 'Z2 unchanged', pg.evaluate(RUN, True), [0, 0])
        pg.evaluate("() => { __S.dm = { v: '9', data: { dm: { '2570': { '12': { admitTotal: 8 } } } } }; }"); pg.evaluate(RUN, True); C(E + 'Z2 saved', pg.evaluate("() => __rl.map(x => x[1].filename.replace(/^.*\\./, '')).sort()"), ['pdf', 'xlsx'])
        C(E + 'Z3 missing totals', pg.evaluate("async () => { __miss = true; const g = kpiFsGrab; kpiFsGrab = async j => { if (j.pk === 'pi') kpiWardSumGet('2027-01-01', '2027-01-31'); return g(j); }; __W = __W.filter(x => !/รวมทั้งหมด/.test(x.filename)); __rl = []; await kpiFsRun(true); const r = [__rl.filter(x => x[1].permKey === 'pi').length, kpiFs.err !== '']; __miss = false; __rl = []; await kpiFsRun(true); kpiFsGrab = g; return [...r, __rl.filter(x => x[1].permKey === 'pi').length > 0, kpiFs.err]; }"), [0, True, True, ''])
        C(E + 'Z7', pg.evaluate("async () => { __W = __W.filter(x => !/^DM_/.test(x.filename)); __re = [503, 'drive_busy']; await kpiFsRun(true); const e = [kpiFs.err, kpiFsRelayS.off]; __re = null; __rl = []; await kpiFsRun(false); return [...e, __rl.length, kpiFs.err]; }"), ['ส่งไม่สำเร็จ 2 ไฟล์', False, 2, ''])
        C(E + 'Z5 lock', pg.evaluate("async () => { kpiP1State.submissions = [{ perm_key: 'dm', period_key: '2570-01', status: 'approved', version_no: 1, fy_be: 2570, reviewed_at: '2027-01-19T02:41:07Z', snapshot_json: {} }]; __rl = []; await kpiLockRun(() => {}); return __rl.length; }"), 0)
        C(E + 'Z4', pg.evaluate("async () => { __W = []; __re = [404, '']; __rl = []; await kpiFsRun(true); const n = __rl.length; await kpiFsRun(true); return [n, __rl.length, kpiFsCan()]; }"), [1, 1, False])
        C(E + 'owner errors', pg.errs, []); pg.context.close()
        pg = page('nurse'); C(E + 'Z5 nurse', [pg.evaluate("() => kpiFsCan()"), pg.evaluate(RUN, True)], [False, [0, 0]]); pg.context.close()
        pg = page('head', False); n = pg.evaluate("async () => { let r = 0; kpiP1State.subsOk = true; kpiTodoPop = () => {}; supabaseClient.functions = { invoke: async () => { r++; } }; __up = []; await kpiFsRun(true); return [r, __up.length > 40, kpiFs.err]; }"); C(E + 'Z6', n, [0, True, '']); C(E + 'head errors', pg.errs, []); br.close()
if fails: raise SystemExit('FAILED: ' + ', '.join(fails))
print('ALL KPI-926 CASES PASSED')
