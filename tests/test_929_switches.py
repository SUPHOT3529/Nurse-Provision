#!/usr/bin/env python3
# .929 on/off switches use a design that matches their meaning · Reviewer fixture (no server data)
# W1 every place has its switch design, role=switch and a label   W2 a click changes the stored value exactly once, also when the page redraws itself, and the new switch still moves   W3 disabled stays off limits   W4 month lock: state, aria and position agree
# W5 no movement on load, none with reduced motion   W6 390 px: nothing wider than the screen, keyboard Space works
# Pass = "ALL UI-929 CASES PASSED"
import argparse, os, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
LIB = {k: open('/tmp/' + k, encoding='utf-8').read() for k in ('sweetalert2.all.min.js', 'jszip.min.js', 'html2canvas.min.js', 'jspdf.umd.min.js')}
SETUP = re.search(r'SETUP = r"""(.*?)"""', open(os.path.join(here, 'test_915_kpi_link.py'), encoding='utf-8').read(), re.S).group(1)
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'W929_FAIL {n} expected {exp}')
SRC = open(path, encoding='utf-8').read()
C('W1 places', [len(re.findall(p, SRC)) for p in (r'stg-teleport"><input type="checkbox" role="switch" id="authRemember"', r'stg-page stg-s"><input type="checkbox" role="switch" data-k="rall-sw"', r'class="sr-sw stg \$\{kind', r'class="sr-sw stg stg-liquid"', r'class="ros-sw stg stg-hop', r'stg-bolt"><input type="checkbox" role="switch" id="orgGdStrict"', r'stg-charge"><input type="checkbox" role="switch" id="retAutoOn"', r'stg-coin"><input type="checkbox" role="switch" id="ot-', r'stg-page stg-s"><input type="checkbox" role="switch" \$\{swoOnlyDone')], [1, 1, 1, 1, 1, 1, 1, 3, 1])
if fails: raise SystemExit('FAILED: ' + ', '.join(fails))
Q = "document.querySelector('.sr-sw.stg-bolt input:not(:disabled)')"
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '
        for rm in ('no-preference', 'reduce'):
            cx = br.new_context(viewport={'width': 390, 'height': 844}, timezone_id='Asia/Bangkok', reduced_motion=rm); pg = cx.new_page(); errs = []; pg.on('pageerror', lambda e: errs.append(str(e)))
            def route(r):
                u = r.request.url
                for k, v in LIB.items():
                    if k in u: return r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=v)
                r.continue_() if u.startswith(('file:', 'data:', 'blob:')) else r.abort()
            pg.route('**/*', route); pg.goto('file://' + path); pg.wait_for_timeout(1200)
            if rm == 'no-preference': C(E + 'W5 load', pg.evaluate("() => [document.querySelectorAll('.stg > [data-moved]').length, document.getElementById('authRemember').checked]"), [0, True])
            pg.evaluate(SETUP, ['admin', False, {}]); pg.evaluate("() => { currentLocalUser = { id: 'admin', role: 'admin', username: 'admin', active: true, nurseId: null }; applyRoleVisibility(); switchTab('schedule'); openSchedRules(); }"); pg.wait_for_timeout(500)
            pg.evaluate("async () => { let k = 0, p = performance.now(); const t0 = p; while (k < 10 && p - t0 < 10000) { await new Promise(requestAnimationFrame); const x = performance.now(); k = x - p < 50 ? k + 1 : 0; p = x; } }")   # .945: click only after the window is fully open (10 smooth frames), else a slow machine draws 2 frames in all
            r = pg.evaluate("async () => { const q = () => " + Q + ", o = srObj(q().getAttribute('data-ev-change-0')), id = q().getAttribute('data-ev-change-1'), v = o[id].on, S = new Set(); let n = 0; const T = srT; window.srT = srT = (...x) => { n++; T(...x); }; q().click(); const t0 = performance.now(); while (performance.now() - t0 < 900) { await new Promise(requestAnimationFrame); S.add(getComputedStyle(q().nextElementSibling.lastElementChild).translate); } srT = T; return [!!v !== !!o[id].on, q().checked === !!o[id].on, n, S.size > 2]; }")
            C(E + f'W2 {rm}', r, [True, True, 1, rm == 'no-preference'])
            if rm == 'reduce': cx.close(); continue
            C(E + 'W1 rules', pg.evaluate("() => [[...document.querySelectorAll('.sr-row')].filter(r => r.querySelector('.sr-sw')).every(r => { const c = r.querySelector('.sr-sw').className, l = r.querySelector('.sr-swl').textContent; return /ห้าม/.test(l) ? /stg-bolt/.test(c) : /เตือน/.test(l) ? /stg-sound/.test(c) : /stg-teleport/.test(c); }), [...document.querySelectorAll('.stg > input')].every(x => x.getAttribute('role') === 'switch'), document.documentElement.scrollWidth <= innerWidth]"), [True, True, True])
            C(E + 'W3 disabled', pg.evaluate("() => { const x = document.querySelector('.sr-sw input:disabled'), v = x.checked; x.click(); return x.checked === v; }"), True)
            pg.evaluate("() => " + Q + ".focus()"); v = pg.evaluate("() => " + Q + ".checked"); pg.keyboard.press('Space'); pg.wait_for_timeout(300); C(E + 'W6 keyboard', pg.evaluate("() => " + Q + ".checked") != v, True)
            pg.evaluate("() => { if (monthLocked()) toggleMonthLock(); switchTab('schedule'); }")
            L = "async () => { const w = document.getElementById('lockSw'); w.click(); await new Promise(r => setTimeout(r, 1800)); const i = w.querySelector('i').getBoundingClientRect(), t = w.querySelector('.trk').getBoundingClientRect(); return [monthLocked(), w.getAttribute('aria-checked'), t.width === 0 || (i.left - t.left > t.right - i.right) === monthLocked()]; }"
            C(E + 'W4 lock', pg.evaluate(L), [True, 'true', True]); C(E + 'W4 unlock', pg.evaluate(L), [False, 'false', True]); C(E + 'errors', errs, []); cx.close()
        br.close()
if fails: raise SystemExit('FAILED: ' + ', '.join(fails))
print('ALL UI-929 CASES PASSED')
