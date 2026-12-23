#!/usr/bin/env python3
# .935 red "JS Error" banner · Reviewer fixture · served as https like the real site (WebKit hides the details of every error on file://)
# B1 an error of a script that is not part of the app (other origin, no file or line) shows no banner   B2 errors of the app itself still show the banner with file and line, also in a timer   B3 a "Script error." that does carry a file still shows
# Pass = "ALL UI-935 CASES PASSED"
import argparse
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium')
a = ap.parse_args(); HTML = open(a.html, encoding='utf-8').read() + '<script>window.__boom = () => setTimeout(() => { appBroken.x = 1; }, 0);</script>'; fails = []; URL = 'https://app.example/Hospital/'
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'B935_FAIL {n} expected {exp}')
SEE = "() => { const L = [...document.body.children].filter(e => /^⚠ JS Error/.test(e.textContent)).map(e => e.textContent); [...document.body.children].filter(e => /^⚠ JS Error/.test(e.textContent)).forEach(e => e.remove()); return L; }"
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '; cx = br.new_context(viewport={'width': 390, 'height': 844}, bypass_csp=True); pg = cx.new_page()
        pg.route('**/*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='setTimeout(() => { throw new Error("outside"); }, 0);') if 'outside.example' in r.request.url else r.fulfill(status=200, content_type='text/html; charset=utf-8', body=HTML) if r.request.url == URL else r.continue_() if r.request.url.startswith(('data:', 'blob:')) else r.abort())
        pg.goto(URL); pg.wait_for_timeout(1500); pg.evaluate(SEE)
        pg.evaluate("() => { window.__m = []; window.addEventListener('error', e => __m.push([e.message, e.filename, e.lineno])); const s = document.createElement('script'); s.src = 'https://outside.example/x.js'; document.head.appendChild(s); }"); pg.wait_for_timeout(700)
        C(E + 'B1 what the browser tells', pg.evaluate("() => __m.map(x => [/^Script error/.test(x[0]), x[1], x[2] || 0])"), [[True, '', 0]]); C(E + 'B1 banner', len(pg.evaluate(SEE)), 0)
        pg.evaluate("() => __boom()"); pg.wait_for_timeout(400)
        print(E + 'B2 raw', pg.evaluate("() => __m.slice(-1)")); L = pg.evaluate(SEE); C(E + 'B2 own error', [len(L), 'appBroken' in ''.join(L), ':?' in ''.join(L), URL in ''.join(L)], [1, True, False, True])
        pg.evaluate("() => window.dispatchEvent(new ErrorEvent('error', { message: 'Script error.', filename: 'https://x/index.html', lineno: 5 }))"); C(E + 'B3', len(pg.evaluate(SEE)), 1); br.close()
if fails: raise SystemExit('FAILED: ' + ', '.join(fails))
print('ALL UI-935 CASES PASSED')
