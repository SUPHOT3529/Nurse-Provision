#!/usr/bin/env python3
# .952 short labels stay on one line · Reviewer fixture (fake people)
# L1 the status label of every document card (5 states, long names, 1 or 2 responsible nurses) is one line, inside its card and not over the title, and the same size on every card   L2 "ไปที่เอกสาร" is one line and its list still fits   L3 the export buttons are one line   L4 nothing makes the page wider than the screen
# New look: each card is opened in the side panel and measured there; the search box takes the place of the L2 list
# Pass = "ALL KPI-952 CASES PASSED"
import argparse, os, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium'); ap.add_argument('--shots', default='')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
rd = lambda f, n: re.search(n + r' = r"""(.*?)"""', open(os.path.join(here, f), encoding='utf-8').read(), re.S).group(1)
SETUP, DATA, HELP = rd('test_915_kpi_link.py', 'SETUP'), rd('test_949_rights.py', 'DATA'), rd('test_950_admin_view.py', 'HELP')
SWAL = open('/tmp/sweetalert2.all.min.js', encoding='utf-8').read()
LINES = r"""() => { window.LN = e => { const w = document.createTreeWalker(e, 4, { acceptNode: n => n.data.trim() && !n.parentElement.closest('select') ? 1 : 2 }), L = []; let n; while (n = w.nextNode()) { const r = document.createRange(); r.selectNodeContents(n); for (const q of r.getClientRects()) if (q.width > 1) L.push([q.top, q.bottom]); }
  L.sort((a, b) => a[0] - b[0]); let k = L.length ? 1 : 0, bt = L.length ? L[0][1] : 0; for (const [a, b] of L) if (a > bt - 3) { k++; bt = b; } return k; };
  window.GXON = () => !!(window.gx && gx.on()); window.ONE = e => { if (!GXON()) return; const D = document.querySelector('.gx-docs'); D.classList.add('open'); D.querySelector('.gx-di').style.transition = 'none'; D.querySelectorAll('.gx-di .kp1-dcard').forEach(c => c.classList.toggle('gx-on', c.contains(e))); };   // new look: one card at a time in the side panel
  window.HUB = async (st, ids) => { kpiView = 'docs'; kpiGv = '_ind_docs'; kpiP1State.docSub = 'hub'; window.__o = window.__o || kpiP1SubFor; kpiP1SubFor = (k, p) => Object.assign({}, __o(k, p) || {}, { status: st }); if (ids) kpiDocOwnersMap.pi = ids; await renderKpi(); }; }"""
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'K952_FAIL {n} expected {exp}')
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '
        cx = br.new_context(viewport={'width': 393, 'height': 852}, has_touch=True, timezone_id='Asia/Bangkok'); pg = cx.new_page(); pg.clock.install(time='2026-12-26T18:35:00+07:00'); errs = []; pg.on('pageerror', lambda e: errs.append(str(e)))
        pg.route('**/*', lambda r: r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=SWAL) if 'sweetalert2' in r.request.url else r.continue_() if r.request.url.startswith(('file:', 'data:', 'blob:', 'about:')) else r.abort())
        pg.goto('file://' + path); pg.wait_for_timeout(1500); ev = pg.evaluate
        if not ev("() => typeof kpiDocCloud !== 'undefined' && typeof kpiCanEditDoc === 'function'"): print('K952_FAIL not in this build'); fails.append('L0'); break
        ev(SETUP, ['head', False, {}]); ev(DATA); ev(HELP); ev(LINES); ev("() => switchTab('kpi')"); pg.clock.run_for(600); pg.wait_for_timeout(200)
        for w in (320, 393, 1366):
            pg.set_viewport_size({'width': w, 'height': 852})
            for role in ('head', 'nurse'):
                for st in ('draft', 'waiting', 'approved', 'rejected', 'sent'):
                    r = ev("""async ([role, st]) => { AS(role, role === 'nurse' ? __n[0] : undefined); await HUB(st, [__n[0], __n[1]]); const T = [...document.querySelectorAll('.kp1-dcard-top')], bad = [], Z = new Set(); let n = 0;
                      for (const t of T) { const c = t.querySelector(':scope > .kp1-chip'); if (!c) continue; ONE(t); n++; const r = c.getBoundingClientRect(); Z.add(Math.round(r.width) + 'x' + Math.round(r.height)); const d = [...t.children].find(x => x.tagName === 'DIV' && x.querySelector('b')).getBoundingClientRect(), k = t.closest('.kp1-dcard').getBoundingClientRect(); if (LN(c) !== 1 || r.left < d.right - 1 || r.right > k.right || d.width < 90) bad.push([t.closest('.kp1-dcard').dataset.doc, LN(c), Math.round(d.width)]); }
                      return [n > 1 || role === 'nurse' && n > 0, bad, Z.size]; }""", [role, st])
                    C(E + f'L1 {w} {role} {st}', r, [True, [], 1])
            C(E + f'L2 {w}', ev("""async () => { AS('head'); await HUB('draft', [__n[0], __n[1]]); const l = document.querySelector('.hub-jmp'); if (!l && GXON()) { const q = document.querySelector('.gx-find input').getBoundingClientRect(); return [1, q.width >= 120, q.right <= innerWidth]; } const s = l.querySelector('select').getBoundingClientRect(); return [LN(l), s.width >= 120, s.right <= innerWidth]; }"""), [1, True, True])
            C(E + f'L3 {w}', ev("""() => { const o = []; document.querySelectorAll('.kp1-exp946').forEach(d => { ONE(d); d.open = true; d.querySelectorAll('.kp1-fbtn').forEach(b => { if (LN(b) !== 1 || b.getBoundingClientRect().right > innerWidth) o.push(b.textContent); }); d.open = false; }); return o; }"""), [])
            C(E + f'L4 {w}', ev("() => document.documentElement.scrollWidth <= innerWidth + 1"), True)
            if a.shots: ev("() => document.querySelector('.kp1-dcard[data-doc=pi]').scrollIntoView({ block: 'center' })"); pg.wait_for_timeout(200); pg.screenshot(path=os.path.join(a.shots, f'l952_{w}.png'))
        C(E + 'errors', errs, []); br.close()
print('FAILS', fails) if fails else print('ALL KPI-952 CASES PASSED')
raise SystemExit(1 if fails else 0)
