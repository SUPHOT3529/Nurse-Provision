#!/usr/bin/env python3
# .968 a screen drawn again must not bring back what was ticked or typed before (Safari 27 / WebKit reuses the pieces of a repeated innerHTML text) · Reviewer fixture, nothing leaves the page
# R0 the guard is in the page   R1 same text drawn 8 times, box changed by the user each time: every new box is as the page wrote it   R2 boxes the page itself writes as ticked / filled keep that   R3 what the user typed stays until the next draw
# Pass = "ALL REDRAW-968 CASES PASSED"
import argparse, os
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'R968_FAIL {n} expected {exp}')
JS = r"""([inp, how, own]) => { const H = document.createElement('div'); document.body.appendChild(H); const s = '<p><label>' + inp + '<i>' + 'y'.repeat(300) + '</i></label></p>', S = x => [x.checked, x.type === 'checkbox' || x.type === 'radio' ? '' : x.value, x.indeterminate].join('|'); const out = new Set(); let kept = 0;
 for (let i = 0; i < 8; i++) { H.innerHTML = s; const x = H.querySelector('input'); out.add(S(x)); if (how === 'click') x.click(); else if (how === 'ind') x.indeterminate = true; else x.value = how; const t = S(x); H.querySelector('i').textContent.length; if (S(x) === t && t !== own) kept++; } H.remove(); return [[...out], kept]; }"""
CASES = [('tick', '<input type="checkbox">', 'click', 'false||false'), ('ticked by the page', '<input type="checkbox" checked>', 'click', 'true||false'), ('choice', '<input type="radio" name="r968">', 'click', 'false||false'), ('half tick', '<input type="checkbox" value="2">', 'ind', 'false||false'),
         ('text', '<input type="text">', 'old', 'false||false'), ('text filled by the page', '<input type="text" value="HN 1">', 'old', 'false|HN 1|false'), ('date', '<input type="date">', '2026-12-20', 'false||false'), ('password', '<input type="password">', 'old', 'false||false'), ('number', '<input type="number" value="4">', '7', 'false|4|false')]
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '; pg = br.new_page(); errs = []; pg.on('pageerror', lambda e: errs.append(str(e)))
        pg.route('**/*', lambda r: r.continue_() if r.request.url.startswith(('file:', 'data:', 'blob:')) else r.abort()); pg.goto('file://' + path); pg.wait_for_timeout(1000)
        C(E + 'R0 guard', pg.evaluate("() => !/native code/.test(Function.prototype.toString.call(Object.getOwnPropertyDescriptor(Element.prototype, 'innerHTML').set))"), True)
        for n, inp, how, own in CASES: C(f'{E}R1 {n}', pg.evaluate(JS, [inp, how, own]), [[own], 8])
        C(E + 'R2 two choices, second one set', pg.evaluate("() => { const H = document.createElement('div'); document.body.appendChild(H); const o = []; for (let i = 0; i < 4; i++) { H.innerHTML = '<input type=radio name=z968 value=a checked><input type=radio name=z968 value=b checked><i>' + 'y'.repeat(300) + '</i>'; const l = H.querySelectorAll('input'); o.push([l[0].checked, l[1].checked].join()); l[0].click(); } H.remove(); return [...new Set(o)]; }"), ['false,true'])
        br.close()
if fails: raise SystemExit('FAILED: ' + ', '.join(fails))
print('ALL REDRAW-968 CASES PASSED')
