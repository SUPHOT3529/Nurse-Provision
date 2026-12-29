#!/usr/bin/env python3
# .957 "my cases": the borrower returns a case from its card, the owner keeps seeing a lent case and takes it back; the remove button of a disease tag is easy to tap · Reviewer fixture (fake patients, nothing leaves the page)
# M1 what each person has on "my cases"   M2 the return button calls the server once with "return", nobody else can use it   M3 the take-back button opens the dialog and sends "return"   M4 everything lent: no "ask for cases" text   T1 tag buttons 44x44 on a phone, 34x34 on a computer, one tap removes one tag
# S1 sign-out tells the server (offline) once, before the session ends; a slow or failing answer never blocks the sign-out
# Pass = "ALL KPI-957 CASES PASSED"
import argparse, os, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
rd = lambda f, n: re.search(n + r' = r"""(.*?)"""', open(os.path.join(here, f), encoding='utf-8').read(), re.S).group(1)
SETUP, DATA = rd('test_915_kpi_link.py', 'SETUP'), rd('test_949_rights.py', 'DATA')
LIB = {k: open('/tmp/' + k, encoding='utf-8').read() for k in ('sweetalert2.all.min.js', 'jszip.min.js', 'html2canvas.min.js', 'jspdf.umd.min.js')}
HELP = r"""() => { const hd = state.nurses.find(x => isHeadRole(x)); window.AS = w => { const n = w === 'head' ? hd.id : w === 'admin' ? null : __n[w]; currentLocalUser = { id: 'u-' + w, role: typeof w === 'number' ? 'nurse' : w, username: 'x' + w, name: 'x', active: true, nurseId: n }; };
  const far = new Date(Date.now() + 864e5).toISOString(), P = (id, n, tt) => ({ id, an: 'S' + id, hn: 'H' + id, pt_name: 'ผู้ป่วย' + id, admit_date: '2026-12-20', nurse_id: __n[n], diseases: [], bi: 9, braden: 14, hapi: tt ? { tempTransfer: { from: __n[0], fromName: 'เจ้าของ', to: __n[n], toName: 'ผู้รับฝาก', untilAt: far } } : {} });
  window.RESET = only => { kpiRows = only ? [P('B', 1, 1)] : [P('A', 0), P('B', 1, 1), P('C', 1)]; kpiView = 'my'; kpiMyG = 'all'; __log.length = 0; }; RESET();
  window.MY = async (w, only) => { AS(w); RESET(only); await renderKpi(); await W(40); const q = s => [...document.querySelectorAll('#kpiWrap ' + s)].map(e => e.dataset.id).join('');
    return [q('.my-g:not(.my-lent) .my-c'), q('.my-lent .my-c'), q('[data-k=xret]'), q('.my-g:not(.my-lent) [data-k=xfer]'), q('.my-lent [data-k=xfer]'), document.querySelector('#kpiWrap .kd-card b, #kpiWrap .kd-cards')?.textContent.match(/\d+/)?.[0]]; };
  window.CALLS = () => __log.filter(x => x[0] === 'pi_transfer').map(x => x[1].p_id + ':' + x[1].p_mode).join(); }"""
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'K957_FAIL {n} expected {exp}')
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch()
        for w in (390, 1366):
            E = f'[{eng} {w}] '; cx = br.new_context(viewport={'width': w, 'height': 844}, timezone_id='Asia/Bangkok'); pg = cx.new_page(); pg.clock.install(time='2026-12-25T10:00:00+07:00'); errs = []; pg.on('pageerror', lambda e: errs.append(str(e)))
            def route(r):
                u = r.request.url
                for k, v in LIB.items():
                    if k in u: return r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=v)
                r.continue_() if u.startswith(('file:', 'data:', 'blob:')) else r.abort()
            pg.route('**/*', route); pg.goto('file://' + path); pg.wait_for_timeout(1200); ev = pg.evaluate
            if not ev("() => typeof kpiLentOut === 'function'"): print('K957_FAIL not in this build'); fails.append('M0'); break
            ev(SETUP, ['head', False, {}]); ev(DATA); ev("() => switchTab('kpi')"); pg.wait_for_timeout(300); ev(HELP)
            C(E + 'M1 owner', ev('() => MY(0)')[:5], ['A', 'B', '', 'A', 'B'])
            C(E + 'M1 borrower', ev('() => MY(1)')[:5], ['BC', '', 'B', 'C', ''])
            C(E + 'M1 other nurse', ev('() => MY(2)')[:5], ['', '', '', '', ''])
            C(E + 'M1 no sideways overflow', ev("async () => { await MY(0); return document.documentElement.scrollWidth - innerWidth <= 0 }"), True)
            C(E + 'M4', ev("async () => { await MY(0, 1); const t = document.querySelector('#kpiWrap .kpi-empty').textContent; return [t.includes('ฝากไว้กับผู้อื่นทั้งหมด'), document.querySelectorAll('.my-lent .my-c').length] }"), [True, 1])
            ev('() => MY(1)'); pg.locator('#kpiWrap [data-k=xret]').click(); pg.wait_for_selector('.swal2-confirm:visible'); pg.wait_for_timeout(400); pg.locator('.swal2-confirm').click(); pg.wait_for_timeout(500); C(E + 'M2 return', ev('() => [CALLS(), kpiRows.map(r => r.id).join("")]'), ['B:return', 'AC'])
            C(E + 'M2 not the borrower', ev("""async () => { const o = []; SHUT(); await W(500); for (const w of [0, 2, 'admin']) { AS(w); RESET(); await renderKpi(); const b = document.createElement('button'); b.dataset.k = 'xret'; b.dataset.id = 'B'; document.querySelector('#kpiWrap .kpi').append(b); b.click(); await W(300); o.push(CALLS() + (Swal.isVisible() ? 'dialog' : '')); } return o; }"""), ['', '', ''])
            ev('async () => { SHUT(); await W(400); await MY(0); }'); pg.locator('#kpiWrap .my-lent [data-k=xfer]').click(); pg.wait_for_selector('#kfXferReturnNow'); pg.wait_for_timeout(400); pg.locator('#kfXferReturnNow').click(); pg.wait_for_timeout(600); C(E + 'M3 take back', ev('() => CALLS()'), 'B:return')
            ev('async () => { SHUT(); await W(400); await MY(0); }'); pg.locator('#kpiWrap [data-k=add]').click(); pg.wait_for_selector('#kfDzS'); pg.wait_for_timeout(500); pg.wait_for_function("() => { const p = document.querySelector('.swal2-popup'); return !p.getAnimations().length && Math.abs(p.getBoundingClientRect().width - p.offsetWidth) < 1 }", timeout=8000)
            for i in range(1, 5): pg.select_option('#kfDzS', index=i)
            n = pg.locator('#kfDzL .kf-ck').count(); s = 44 if w < 761 else 34
            C(E + 'T1 size', ev("() => { const L = document.getElementById('kfDzL').getBoundingClientRect(); return [...new Set([...document.querySelectorAll('#kfDzL .kf-ck button')].map(b => { const r = b.getBoundingClientRect(); return [Math.round(r.width), Math.round(r.height), r.right <= L.right + 1].join(); }))]; }"), [f'{s},{s},true'])
            b = pg.locator('#kfDzL .kf-ck button').first; b.scroll_into_view_if_needed(); x = b.bounding_box(); pg.mouse.click(x['x'] + 4, x['y'] + 4); C(E + 'T1 one tap in the corner removes one', [n >= 2, pg.locator('#kfDzL .kf-ck').count()], [True, n - 1])
            pg.evaluate("() => SHUT()"); SO = """k => { const c = supabaseClient; window.__so = []; currentUser = { id: 'u1' }; supabaseClient = Object.assign(Object.create(c || null), { rpc: n => { __so.push(n); return k === 'throw' ? (() => { throw 0 })() : k === 'hang' ? new Promise(() => {}) : k === 'fail' ? Promise.reject(1) : Promise.resolve({}) }, auth: { signOut: async () => { __so.push('OUT'); return {} } } }); }"""
            for k in ('ok', 'fail', 'throw', 'hang'):
                ev(SO, k); ev("() => { presStart(); __so.length = 0; window.__d = forcePwSignOutToLogin('', '').then(() => { window.__t = 1 }); window.__t = 0; }"); pg.wait_for_timeout(200)
                if k == 'hang': pg.clock.fast_forward(1300)
                pg.wait_for_function('() => window.__t === 1', timeout=8000); pg.wait_for_timeout(300); C(E + 'S1 offline sent once, before sign-out: ' + k, ev("() => [__so.join(), currentUser === null]"), ['pres_leave,OUT', True])
            C(E + 'page errors', errs, []); cx.close()
        br.close()
print('FAILED: ' + ', '.join(fails) if fails else 'ALL KPI-957 CASES PASSED'); raise SystemExit(bool(fails))
