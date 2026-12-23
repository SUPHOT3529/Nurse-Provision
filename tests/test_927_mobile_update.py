#!/usr/bin/env python3
# .927 new version is not asked for twice + schedule/OT PDF window on a phone held upright has the full menu · Reviewer fixture (no server data)
# U1 old page kept by the browser, new version loaded once, coming back to the plain link = new version, no banner   U2 plain link still old = goes to the new one by itself, once, no loop   U3 roll back to an older build = no loop
# U4 phone 390 px: print / Drive / cancel, both switches, all settings visible, nothing wider than the screen, a switch and a setting redraw the paper   U5 plain nurse on a phone and other PDFs keep the short window   U6 wide screen unchanged
# Pass = "ALL UI-927 CASES PASSED"
import argparse, http.server, os, re, threading
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium'); ap.add_argument('--old'); ap.add_argument('--shots')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []
LIB = {k: open('/tmp/' + k, encoding='utf-8').read() for k in ('sweetalert2.all.min.js', 'jszip.min.js', 'html2canvas.min.js', 'jspdf.umd.min.js')}
strip = lambda h: re.sub(r'<script\b[^>]*\bsrc=[^>]*></script>', '', re.sub(r'<meta[^>]*Content-Security-Policy[^>]*>', '', h, count=1))   # the version text is edited below, so the CSP hashes of the copy would not match
html = strip(open(path, encoding='utf-8').read()); VER = re.search(r"const APP_VERSION = '([^']+)'", html).group(1)
ver = lambda v: html.replace(f"const APP_VERSION = '{VER}'", f"const APP_VERSION = '{v}'").encode()
OLD, NEW = '2026.1.1.1', '2027.1.1.2'
class H(http.server.BaseHTTPRequestHandler):
    live = b''; hits = []; stale = None
    def do_GET(self):
        (self.path == '/' or self.path.startswith('/?v=')) and H.hits.append(self.path); b = H.stale if H.stale and self.path == '/' else H.live
        self.send_response(200); self.send_header('Content-Type', 'text/html; charset=utf-8'); self.send_header('Cache-Control', 'max-age=600'); self.send_header('Content-Length', str(len(b))); self.end_headers()
        try: self.wfile.write(b)
        except OSError: pass
    def log_message(self, *x): pass
srv = http.server.ThreadingHTTPServer(('127.0.0.1', 0), H); threading.Thread(target=srv.serve_forever, daemon=True).start(); U = f'http://127.0.0.1:{srv.server_port}/'
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'U927_FAIL {n} expected {exp}')
V = "() => APP_VERSION"
BAN = "async () => { await checkForNewAppVersion(); return !!document.getElementById('appUpdateBanner'); }"
go = lambda pg, u: pg.goto(u, wait_until='commit')   # the page may move on by itself while it loads
def settle(pg):
    for _ in range(3): pg.wait_for_timeout(1200); pg.wait_for_load_state('load')
STATE = r"""([role, kind]) => { const g = document.getElementById('authGate'); if (g) g.style.display = 'none'; currentLocalUser = { id: 'u', role, username: 'h', active: true, nurseId: state.nurses[0].id }; window.hasEditAccess = () => role === 'head';
  state.year = 2569; state.month = 12; (state.schedV1 = state.schedV1 || {})['2569-12'] = {}; window.checkScheduleDocData = () => []; window.schedHiddenForMe = () => false; if (role !== 'head') window.isRestrictedUser = () => true; else { const g0 = gdCfg; gdCfg = () => Object.assign({}, g0(), { strict: true }); }
  state.nurses.forEach((n, j) => { for (let d = 1; d <= 31; d++) state.schedule[k(n.id, d)] = ['ช', 'บ', 'ด', 'X', 'ชบ'][(d + j) % 5]; }); exportSchedulePDF('preview', kind); }"""
READY = "() => { const b = document.getElementById('pdsPrev'); return !!(b && b._pages && b._pages.length && !b.classList.contains('busy')); }"
SEE = r"""() => { const vis = e => !!(e && e.getClientRects().length && getComputedStyle(e).visibility !== 'hidden'), q = s => document.querySelector(s), W = innerWidth, pop = q('.swal2-popup');
  return { btn: ['.swal2-confirm', '.swal2-deny', '.swal2-cancel'].map(s => vis(q('.swal2-actions ' + s))), sw: [...document.querySelectorAll('#pdsSws button')].filter(vis).length, set: ['pdsFs', 'pdsFh', 'pdsFf', 'pdsSc', 'pdsSz', 'pdsOr', 'pdsClrSeg', 'pdsFit', 'pdsMp', 'pdsMt', 'pdsReset'].filter(i => vis(document.getElementById(i))).length,
    wide: [...pop.querySelectorAll('button,select,input,.pds-box,.swp-l')].filter(e => vis(e) && !e.closest('.pds-box .pds-pg')).filter(e => { const r = e.getBoundingClientRect(); return r.left < -0.5 || r.right > W + 0.5; }).length, over: pop.scrollWidth > pop.clientWidth + 1,
    cut: (b => b.scrollWidth > b.clientWidth + 1)(q('#pdsPrev')), rows: new Set([...document.querySelectorAll('.swal2-actions .swal2-styled')].filter(vis).map(e => Math.round(e.getBoundingClientRect().top))).size,
    end: (h => { h.scrollTop = h.scrollHeight; const b = q('#pdsReset'), r = b.getBoundingClientRect(), ok = r.bottom <= innerHeight && document.elementFromPoint(r.left + r.width / 2, r.top + r.height / 2) === b; h.scrollTop = 0; return ok; })(q('.swal2-html-container')) }; }"""
FULL = {'btn': [True] * 3, 'sw': 7, 'set': 11, 'wide': 0, 'over': False, 'cut': False, 'rows': 1, 'end': True}
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '
        # ---- version (no request interception: it would switch the browser cache off)
        cx = br.new_context(viewport={'width': 390, 'height': 844}); pg = cx.new_page(); H.stale = None
        H.live = strip(open(a.old, encoding='utf-8').read()).encode() if a.old else ver(OLD); go(pg, U); settle(pg); o = pg.evaluate(V)
        H.live = ver(NEW); C(E + 'U1 banner on the old page', [pg.evaluate(BAN), o != NEW], [True, True])
        with pg.expect_navigation(): pg.evaluate("() => { appLoadNewVersion(document.querySelector('#appUpdateBanner button')); }")
        settle(pg); C(E + 'U1 loaded', [pg.evaluate(V), pg.url == U], [NEW, True])
        H.hits = []; pg.goto('about:blank'); go(pg, U); settle(pg); C(E + 'U1 coming back', [pg.evaluate(V), pg.evaluate(BAN)], [NEW, False])
        pg.goto('about:blank'); p2 = cx.new_page(); go(p2, U); settle(p2); C(E + 'U1 new tab', [p2.evaluate(V), p2.evaluate(BAN)], [NEW, False]); p2.close(); cx.close()
        cx = br.new_context(); pg = cx.new_page(); H.live = ver(NEW); H.stale = ver(OLD); go(pg, U + '?v=1'); settle(pg); pg.goto('about:blank'); H.hits = []; go(pg, U); settle(pg)
        C(E + 'U2', [pg.evaluate(V), len([h for h in H.hits if '?v=' in h]) <= 1, pg.url == U], [NEW, True, True]); cx.close()
        cx = br.new_context(); pg = cx.new_page(); H.stale = None; H.live = ver(NEW); go(pg, U + '?v=1'); settle(pg); H.live = ver(OLD); H.hits = []; pg.goto('about:blank'); go(pg, U + '?v=2'); settle(pg); pg.goto('about:blank'); go(pg, U); settle(pg)
        C(E + 'U3 roll back', [pg.evaluate(V), len(H.hits) <= 4], [OLD, True]); cx.close()
        # ---- PDF window
        def dlg(w, h, role, kind):
            cx = br.new_context(viewport={'width': w, 'height': h}, timezone_id='Asia/Bangkok', device_scale_factor=2 if w < 900 else 1); pg = cx.new_page(); pg.errs = []; pg.on('pageerror', lambda e: pg.errs.append(str(e)))
            def route(r):
                u = r.request.url
                for k, v in LIB.items():
                    if k in u: return r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=v)
                r.continue_() if u.startswith(('file:', 'data:', 'blob:')) else r.abort()
            pg.route('**/*', route); pg.goto('file://' + path); pg.wait_for_timeout(1500); pg.evaluate(STATE, [role, kind]); pg.wait_for_function(READY, timeout=60000); pg.wait_for_timeout(400); return pg
        for nm, kind in (('pay', {'ot': True, 'pay': True}), ('fest', {'ot': True, 'pay': True, 'fest': True})):
            pg = dlg(390, 844, 'head', kind); C(E + f'U4 {nm}', pg.evaluate(SEE), FULL)
            if a.shots: pg.screenshot(path=f'{a.shots}/m_{nm}.png'); pg.evaluate("() => { const c = document.querySelector('.swal2-html-container'); c.scrollTop = c.scrollHeight; }"); pg.screenshot(path=f'{a.shots}/m_{nm}_b.png')
            if fails: pg.context.close(); break
            u0 = pg.evaluate("() => document.getElementById('pdsPrev')._pages[0].url.length"); pg.click('#pdsSws button[data-v=bd]'); pg.wait_for_timeout(1500); pg.wait_for_function(READY)
            pg.select_option('#pdsOr', 'portrait'); pg.wait_for_timeout(1500); pg.wait_for_function(READY)
            C(E + f'U4 {nm} change', pg.evaluate("() => [document.querySelector('.swal2-title').textContent.trim(), document.getElementById('pdsPrev')._cfg.orient, (r => r.height > r.width)(document.querySelector('.pds-pg').getBoundingClientRect())]"), ['📄 คิดค่า บ+ด (พยาบาล) · PDF', 'portrait', True]); C(E + 'errors', pg.errs, []); pg.context.close()
        if fails: br.close(); break
        pg = dlg(360, 640, 'head', {'ot': True, 'pay': True}); C(E + 'U4 small phone', pg.evaluate(SEE), FULL); pg.context.close()
        pg = dlg(390, 844, 'nurse', {}); r = pg.evaluate(SEE); C(E + 'U5 nurse', [r['btn'], r['sw'], r['set']], [[False, True, True], 0, 0]); pg.context.close()
        for w, h in ((1366, 900), (932, 430)):
            pg = dlg(w, h, 'head', {'ot': True, 'pay': True}); r = pg.evaluate(SEE); C(E + f'U6 {w}', [r['btn'], r['sw'], r['set'], pg.evaluate("() => document.querySelector('.swal2-popup').className.includes('pds-mx')")], [[True] * 3, 7, 11, False]); pg.context.close()
        br.close()
srv.shutdown()
if fails: raise SystemExit('FAILED: ' + ', '.join(fails))
print('ALL UI-927 CASES PASSED')
