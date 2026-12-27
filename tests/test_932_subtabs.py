#!/usr/bin/env python3
# .932 KPI sub-tab strip and one-line headers on a phone · Reviewer fixture (fake patients)
# J1 the admin tab is named สถานะ on phone, สถานะงาน on computer (.946), one line, not cut   J2 a tapped sub-tab stays fully in view (Job Status and documents)   J3 a redraw by live sync keeps the strip where the finger left it   J4 coming back to the page shows the selected sub-tab   J5 KPI header and the extra-disease card header are one line on a phone, nothing cut off the page; the computer keeps the full words
# Pass = "ALL UI-932 CASES PASSED"
import argparse, os, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
LIB = {k: open('/tmp/' + k, encoding='utf-8').read() for k in ('sweetalert2.all.min.js', 'jszip.min.js', 'html2canvas.min.js', 'jspdf.umd.min.js')}
rd = lambda f, n: re.search(n + r' = r"""(.*?)"""', open(os.path.join(here, f), encoding='utf-8').read(), re.S).group(1)
SETUP, DATA = rd('test_915_kpi_link.py', 'SETUP'), rd('test_928_admin_roles.py', 'DATA')
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'J932_FAIL {n} expected {exp}')
NAME = "() => [...document.querySelectorAll('[role=tablist] [data-k=view][data-v=all] .kl')].filter(e => e.offsetWidth).map(e => { const r = document.createRange(); r.selectNodeContents(e); const t = r.getBoundingClientRect(), b = e.closest('button').getBoundingClientRect(); return [e.innerText, new Set([...r.getClientRects()].map(x => Math.round(x.top))).size, t.left >= b.left - 1 && t.right <= b.right + 1]; })"
ROW = "q => { const h = [...document.querySelectorAll(q)].find(e => e.offsetWidth), H = h.getBoundingClientRect(), L = [...h.querySelectorAll('.sh-ttl, .kp1-role-pill, .kpi-act, .kpi-act button, small, .kpi-b')].filter(e => e.offsetWidth).map(e => e.getBoundingClientRect()), y = L.map(r => r.top + r.height / 2); return [Math.max(...y) - Math.min(...y) < 6, L.every(r => r.left >= H.left - 1 && r.right <= H.right + 1), document.documentElement.scrollWidth <= innerWidth && H.right <= innerWidth && [...document.querySelectorAll('.kc-dzblk')].every(e => e.getBoundingClientRect().right <= document.documentElement.clientWidth - 8)]; }"
SEE = "() => { const b = document.querySelector('.kp1-subtabs'), o = b.querySelector('.on'), B = b.getBoundingClientRect(), O = o.getBoundingClientRect(); return [o.dataset.v, O.left >= B.left - 1 && O.right <= B.right + 1]; }"
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '; cx = br.new_context(viewport={'width': 390, 'height': 844}, timezone_id='Asia/Bangkok'); pg = cx.new_page(); errs = []; pg.on('pageerror', lambda e: errs.append(str(e)))
        def route(r):
            u = r.request.url
            for k, v in LIB.items():
                if k in u: return r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=v)
            r.continue_() if u.startswith(('file:', 'data:', 'blob:')) else r.abort()
        pg.route('**/*', route); pg.goto('file://' + path); pg.wait_for_timeout(1500)
        if not pg.evaluate("() => typeof kpiAllPeople === 'function'"): print('J932_FAIL no .928 functions in this build'); fails.append('J0'); break
        pg.evaluate(SETUP, ['admin', False, {}]); pg.evaluate(DATA)
        pg.evaluate("async () => { currentLocalUser = { id: 'admin', role: 'admin', username: 'admin', active: true, nurseId: null }; switchTab('kpi'); kpiView = 'all'; kpiAll.r = 'flow'; await renderKpi(); }")
        for w in (390, 320, 1366): pg.set_viewport_size({'width': w, 'height': 844}); pg.wait_for_timeout(250); C(E + f'J1 {w}', pg.evaluate(NAME), [['สถานะงาน' if w == 1366 else 'สถานะ', 1, True]])
        pg.set_viewport_size({'width': 390, 'height': 844}); pg.wait_for_timeout(250)
        for v in ('nurse', 'owner', 'head', 'nurse', 'flow', 'all'): pg.click(f'[data-k="all-r"][data-v="{v}"]'); pg.wait_for_timeout(200); C(E + f'J2 {v}', pg.evaluate(SEE), [v, True])
        pg.click('[data-k="all-r"][data-v="nurse"]'); pg.wait_for_timeout(200)
        C(E + 'J3 at the start', pg.evaluate("async () => { const b = () => document.querySelector('.kp1-subtabs'); b().scrollLeft = 0; await renderKpi(); await new Promise(r => setTimeout(r, 150)); return b().scrollLeft; }"), 0)
        C(E + 'J3 in the middle', pg.evaluate("async () => { const b = () => document.querySelector('.kp1-subtabs'); b().scrollLeft = 40; await renderKpi(); await new Promise(r => setTimeout(r, 150)); return Math.round(b().scrollLeft); }"), 40)
        pg.click('.kpi-tabs [data-v="docs"]'); pg.wait_for_timeout(300)
        for v in pg.evaluate("() => [...document.querySelectorAll('[data-k=p1-docsub]')].map(e => e.dataset.v).reverse()"): pg.click(f'[data-k="p1-docsub"][data-v="{v}"]'); pg.wait_for_timeout(200); C(E + f'J2 docs {v}', pg.evaluate(SEE), [v, True])
        pg.click('.kpi-tabs [data-v="all"]'); pg.wait_for_timeout(300); C(E + 'J4 back', pg.evaluate(SEE), ['nurse', True])
        for w in (320, 360, 375, 381, 390, 402, 411, 430):
            pg.set_viewport_size({'width': w, 'height': 844}); pg.evaluate("() => { currentLocalUser.role = 'admin'; kpiView = 'all'; return renderKpi(); }"); pg.wait_for_timeout(250); C(E + f'J5 head {w}', pg.evaluate(ROW, '.kpi-head'), [True] * 3)
            pg.evaluate("() => { currentLocalUser.role = 'head'; /* .954: only the head has the add button */ kpiView = 'cfg'; return renderKpi(); }"); pg.wait_for_timeout(250); C(E + f'J5 card {w}', pg.evaluate(ROW, '.kc-dzhead:has([data-k=cf-zadd])'), [True] * 3)
        pg.set_viewport_size({'width': 1366, 'height': 844}); pg.wait_for_timeout(250); C(E + 'J5 computer', pg.evaluate("() => { const t = document.querySelector('.kc-dzhead:has([data-k=cf-zadd])').innerText; return ['โรคเพิ่มเติมจากเอกสารใหม่', '(นอกจาก 3 โรคหลัก)', 'เพิ่มโรคจากเอกสารใหม่'].map(x => t.includes(x)); }"), [True] * 3)
        pg.set_viewport_size({'width': 390, 'height': 844}); pg.wait_for_timeout(250); C(E + 'fits', pg.evaluate("() => document.documentElement.scrollWidth <= innerWidth"), True); C(E + 'errors', errs, []); br.close()
if fails: raise SystemExit('FAILED: ' + ', '.join(fails))
print('ALL UI-932 CASES PASSED')
