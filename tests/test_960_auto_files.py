#!/usr/bin/env python3
# .960 document data reaches open KPI pages by itself; draft and work files always shown; menu name of the head nurse · Reviewer fixture (fake patients, nothing leaves the page)
# U1 an owner saves a past month elsewhere: the open form and the open overview change without a click   U2 nothing changed = nothing redrawn   U3 a person who is typing is not disturbed, the new data comes after leaving the field
# U4 other menu or hidden page = no reading (hidden: the dashboard groups stop rotating too, .962)   U5 yearly figures changed elsewhere = one reload, not one per round   U6 live signal lost = the patient list is asked for changes only (count and last time), reloaded once per change and once when the signal is back, never while typing
# F1 draft and work files visible at once, each with an open button, nothing wider than the panel (computer and phone)   F2 no file yet / still reading = said in words   F3 a nurse without rights sees no files
# M1 menu, page title and guide say "บัญชีผู้ใช้งาน" for the head nurse; the admin's menu keeps its name
# Pass = "ALL KPI-960 CASES PASSED"
import argparse, os, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium'); ap.add_argument('--shots', default='')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
rd = lambda f, n: re.search(n + r' = r"""(.*?)"""', open(os.path.join(here, f), encoding='utf-8').read(), re.S).group(1)
SETUP, DATA, HELP = rd('test_915_kpi_link.py', 'SETUP'), rd('test_949_rights.py', 'DATA'), rd('test_956_head_docs.py', 'HELP')
LIB = {k: open('/tmp/' + k, encoding='utf-8').read() for k in ('sweetalert2.all.min.js', 'jszip.min.js', 'html2canvas.min.js', 'jspdf.umd.min.js')}
JS = r"""() => { kpiP1State.subsOk = true; kpiRows = kpiRows || [];
  window.GET = () => __log.filter(x => x[0] === 'kpi_doc_data_get').length; window.SEEN = () => { const b = document.querySelector('#kpiWrap'); return b.textContent + '|' + [...b.querySelectorAll('input')].map(e => e.value).join('|'); };
  window.OWNER = (dc, rk) => { const w = kpiDocIcWard(kpiDocStore()); __S.ic = { v: String(++__t), data: { icByDept: { [w]: { 2570: { 11: { dc, days: dc * 3 } } } } } }; __S.pi = { v: String(++__t), data: { piTot: { 2570: { 11: { el: rk + 9, rk, rd: rk * 2 } } } } }; };
  window.FORM = async () => { kpiYm = { yBE: 2569, m: 11 }; kpiGv = '_ind_docs'; kpiView = 'docs'; kpiP1State.docSub = 'forms'; kpiDocTab = 'ic'; kpiDocIcFy = 2570; kpiDocIcM = 11; await renderKpi(); await W(60); }; window.DASH = async () => { kpiYm = { yBE: 2569, m: 11 }; kpiGv = 'pi'; kpiView = 'dash'; await renderKpi(); await W(60); };
  window.FILES = async (rows, on = true) => { const c = kpiFsFolder(kpiFyOf(kpiYm)); kpiFsMineLoad = async () => { kpiFsM.rows = on ? rows : null; kpiFsM.cat = c; kpiFsM.org = String(currentOrgOwnerId); kpiFsM.at = on ? Date.now() : 0; }; kpiFsRun = async () => {}; await kpiFsMineLoad(); };
  window.ROW = (f, k) => ({ filename: f, perm_key: k, drive_url: 'https://drive.google.com/file/d/x', updated_at: '2026-12-24T08:00:00Z', note: 'ซิงก์ a' });
  window.PANEL = async k => { kpiYm = kpiNowYm(); kpiGv = '_ind_docs'; kpiView = 'docs'; kpiP1State.docSub = 'hub'; kpiP1State.hubF = ''; gx.mode = 'card'; await renderKpi(); await W(60); const t = [...document.querySelectorAll('#kpiWrap .gx-tile')].find(t => t.dataset.v === k); if (t) t.click(); await W(400);
    const c = document.querySelector('#kpiWrap .gx-di .gx-on') || document.querySelector(`#kpiWrap [data-doc="${k}"]`); return c; };
  window.LIST = c => { const v = e => { const r = e.getBoundingClientRect(); return r.width > 0 && r.height > 0; }, A = [...c.querySelectorAll('a.ks, a.kfs-f')].filter(v), L = []; for (const e of A) { const b = e.querySelector('.kfs-go'), r = e.getBoundingClientRect(), p = c.getBoundingClientRect(); if (!b || !v(b)) L.push('no button ' + e.textContent); else { const q = b.getBoundingClientRect(); if (q.right > r.right + 1 || q.left < r.left) L.push('button outside'); } if (r.right > p.right + 1 || r.left < p.left - 1 || e.scrollWidth > e.clientWidth + 1) L.push('row too wide ' + e.textContent); } if (document.documentElement.scrollWidth > innerWidth + 1) L.push('page too wide'); return [A.length, [...new Set(L)]]; }; }"""
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'K960_FAIL {n} expected {exp}')
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '
        cx = br.new_context(viewport={'width': 1366, 'height': 768}, timezone_id='Asia/Bangkok'); pg = cx.new_page(); pg.clock.install(time='2026-12-25T10:00:00+07:00'); errs = []; pg.on('pageerror', lambda e: errs.append(str(e)))
        def route(r):
            u = r.request.url
            for k, v in LIB.items():
                if k in u: return r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=v)
            r.continue_() if u.startswith(('file:', 'data:', 'blob:')) else r.abort()
        pg.route('**/*', route); pg.goto('file://' + path); pg.wait_for_timeout(1500); ev = pg.evaluate
        if not ev("() => typeof kpiLiveTick === 'function' && !!window.gx"): print('K960_FAIL not in this build'); fails.append('U0'); break
        ev(SETUP, ['head', False, {}]); ev(DATA); ev("() => switchTab('kpi')"); pg.wait_for_timeout(300); ev(HELP, ['pi', 'dm', 'sepsis']); ev(JS); ev("() => AS('head')")
        half = lambda use='Date.now()': (ev('() => { kpiUseAt = ' + use + '; }'), pg.clock.fast_forward(31000), pg.wait_for_timeout(500)); has = lambda *w: [x in ev("() => SEEN()") for x in w]
        def settle():   # .962: a slow computer may still be drawing the step before; count only after 1.8 s without a read or a redraw (at most 20 s)
            q = lambda: ev("() => { const c = document.querySelector('#kpiWrap').firstElementChild, k = !!(c && c._st); if (c) c._st = 1; return [GET(), k, !!kpiBusy]; }")
            last, ok = None, 0
            for _ in range(66):
                x = q(); ok = ok + 1 if x[1] and not x[2] and x[0] == last else 0; last = x[0]
                if ok >= 6: return
                pg.wait_for_timeout(300)
        ev("async () => { OWNER(411, 511); await kpiDocCloudLoad(true); await FORM(); }"); C(E + 'U1 start', has('411', '422'), [True, False])
        ev("() => OWNER(422, 522)"); half(); C(E + 'U1 form of a past month', has('411', '422'), [False, True])
        ev("() => DASH()"); C(E + 'U1 overview start', has('วันนอนหอ 1266', 'วันนอนหอ 1299'), [True, False]); ev("() => OWNER(433, 533)"); half(); C(E + 'U1 overview of a past month', has('วันนอนหอ 1266', 'วันนอนหอ 1299'), [False, True])
        settle(); n = ev("() => { document.querySelector('#kpiWrap').firstElementChild._keep = 1; return GET(); }"); half(); C(E + 'U2', [ev("() => GET()") > n, ev("() => document.querySelector('#kpiWrap').firstElementChild._keep")], [True, 1])
        ev("async () => { await FORM(); const i = [...document.querySelectorAll('#kpiWrap input')].find(e => e.type !== 'hidden' && !e.disabled && !e.readOnly && e.offsetWidth); window.IN = i; i.focus(); i.value = '7'; OWNER(444, 544); }"); half(); half()
        C(E + 'U3 typing', ev("() => [IN.isConnected, document.activeElement === IN, IN.value]"), [True, True, '7']); ev("() => IN.blur()"); pg.clock.fast_forward(3000); pg.wait_for_timeout(600); C(E + 'U3 after typing', has('444'), [True])
        ev("async () => { switchTab('dashboard'); await W(200); }"); settle(); n = ev("() => GET()"); half(); C(E + 'U4 other menu', ev("() => GET()") - n, 0)
        ev("async () => { switchTab('kpi'); await W(300); await DASH(); }"); settle(); n = ev("() => { Object.defineProperty(document, 'hidden', { configurable: true, get: () => true }); return GET(); }"); half('0'); half('0'); C(E + 'U4 hidden', ev("() => GET()") - n, 0); ev("() => { delete document.hidden; }")
        C(E + 'U5', ev("""async () => { const S = supabaseClient, f = S.from, k0 = kpiP1SyncCloud, R = []; let n = 0, at = 'a', give = true; S.from = t => { if (t !== 'kpi_service_profile_yearly') return f(t); const r = Promise.resolve({ data: [{ fy_be: 2570, updated_at: at }], error: null }), o = { select: () => o, eq: () => o, order: () => o, then: r.then.bind(r) }; return o; };
          kpiP1SyncCloud = async f => { if (!f) return; n++; if (give) kpiP1State.spYearly = [{ fy_be: 2570, updated_at: at }]; }; kpiP1State.spYearly = [{ fy_be: 2570, updated_at: 'a' }]; await kpiLiveTick(); R.push(n); at = 'b'; await kpiLiveTick(); await kpiLiveTick(); R.push(n); at = 'c'; give = false; for (let i = 0; i < 4; i++) await kpiLiveTick(); R.push(n); S.from = f; kpiP1SyncCloud = k0; return R; }"""), [0, 1, 2])
        # U6 live signal of the patient list lost
        C(E + 'U6', ev("""async () => { const S = supabaseClient, f = S.from, l0 = kpiLoad, c0 = kpiRtChan, R = []; let n = 0, q = 0, cnt = 5; S.from = t => { if (!/^pi_(records|daily)$/.test(t)) return f(t); q++; const r = Promise.resolve({ data: [{ id: 'x', updated_at: 'a' }], count: cnt, error: null }), o = { select: () => o, eq: () => o, order: () => o, limit: () => o, then: r.then.bind(r) }; return o; }; kpiLoad = async () => { n++; };
          kpiRtChan = { state: 'joined' }; await kpiLagTick(); R.push([q, n]); kpiRtChan = { state: 'errored' }; await kpiLagTick(); await kpiLagTick(); R.push(n); cnt = 6; await kpiLagTick(); R.push(n); cnt = 7; kpiRtChan = { state: 'joined' }; await kpiLagTick(); await kpiLagTick(); R.push(n); const q1 = q; await kpiLagTick(); R.push(q - q1);
          kpiRtChan = { state: 'errored' }; const e = document.createElement('input'); document.querySelector('#kpiWrap').appendChild(e); e.focus(); await kpiLagTick(); R.push(n); e.remove(); await kpiLagTick(); R.push(n); S.from = f; kpiLoad = l0; kpiRtChan = c0; return R; }"""), [[0, 0], 1, 2, 3, 0, 3, 4])
        # files
        ev("() => { kpiP1State.submissions = []; return FILES([ROW('ร่าง_เวชระเบียน_2570-Q1.pdf', 'mr'), ROW('ตรวจสอบเวชระเบียน_Q1_2570_หอทดสอบ.xlsx', 'mr'), ROW('ร่าง_Outcome_2569-12.pdf', 'no'), ...['MED error_ธค69', 'FALLING_ธค69', 'Readmit_ธค69', 'พึงพอใจ_ธค69', 'NursingOutcome_หอทดสอบ_2570'].map(f => ROW(f + '.xlsx', 'no'))]); }")
        for w, h in ((1366, 768), (390, 844)):
            pg.set_viewport_size({'width': w, 'height': h})
            for k, m in (('mr', 2), ('no', 6)):
                C(E + f'F1 {k} {w}', ev("async k => { const c = await PANEL(k); return c ? LIST(c) : 'no panel'; }", k), [m, []])
                if a.shots: pg.screenshot(path=os.path.join(a.shots, f'{eng}_{k}_{w}.png'))
            C(E + f'F2 none {w}', ev("async () => { const t = (await PANEL('stat')).textContent; return [/ยังไม่มีไฟล์ร่างใน Drive/.test(t), /ไฟล์ทำงาน · ยังไม่มีไฟล์ใน Drive/.test(t)]; }"), [True, True])
        pg.set_viewport_size({'width': 1366, 'height': 768})
        C(E + 'F3', ev("async () => { AS('none'); kpiP1State.hubF = ''; const c = await PANEL('mr'); return c ? c.querySelectorAll('.kfs-f, .ks, .kfs-old').length : 0; }"), 0); ev("() => AS('head')")
        # menu
        C(E + 'M1', ev("""async () => { const t = n => { const c = document.querySelector(`.tab-btn[data-tab=${n}]`).cloneNode(true); c.querySelectorAll('.badge').forEach(b => b.remove()); return c.textContent.replace(/\\s+/g, ' ').trim(); }; switchTab('nurses'); await W(600); return [t('nurses'), t('accounts'), [...document.querySelectorAll('h1,h2,.tb-title,[class*=title]')].filter(e => e.offsetWidth && /^(👥 )?(พยาบาล|บัญชีผู้ใช้งาน)$/u.test(e.textContent.trim())).map(e => e.textContent.trim()).join(), FP_MENU.nurses]; }"""), ['บัญชีผู้ใช้งาน', 'บุคลากรและบัญชี', '👥 บัญชีผู้ใช้งาน', 'บัญชีผู้ใช้งาน'])
        C(E + 'errors', errs, []); br.close()
if fails: raise SystemExit('FAILED: ' + ', '.join(fails))
print('ALL KPI-960 CASES PASSED')
