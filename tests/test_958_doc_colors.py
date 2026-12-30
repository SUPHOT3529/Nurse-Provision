#!/usr/bin/env python3
# .958 KPI document blocks are coloured by status and the ones waiting for the head come first · Reviewer fixture (fake patients, nothing leaves the page)
# C1 colour of block and opened document per status, light/dark, glass/solid   C2 waiting documents first (head, admin, assigned nurse, search, whole-year table)   C3 readable text (4.5:1)   C4 phone and tablet: nothing cut or wider than the screen   C5 rejecting/approving moves and recolours the block   C6 computer: picking a document shows the whole panel at once, no scrollbar inside
# Pass = "ALL KPI-958 CASES PASSED" · --shots <folder> also saves pictures
import argparse, os, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium'); ap.add_argument('--shots', default='')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
rd = lambda f, n: re.search(n + r' = r"""(.*?)"""', open(os.path.join(here, f), encoding='utf-8').read(), re.S).group(1)
SETUP, DATA, HELP = rd('test_915_kpi_link.py', 'SETUP'), rd('test_949_rights.py', 'DATA'), rd('test_956_head_docs.py', 'HELP')
LIB = {k: open('/tmp/' + k, encoding='utf-8').read() for k in ('sweetalert2.all.min.js', 'jszip.min.js', 'html2canvas.min.js', 'jspdf.umd.min.js')}
STATE = {'pi': 'draft', '_stroke': 'approved', '_stemi': 'approved', 'sepsis': 'rejected', 'dm': 'waiting', 'pc': 'sent', 'stat': 'waiting', 'mr': 'waiting', 'ic': 'approved*'}
JS = r"""st => { window.FILL = o => { kpiP1State.submissions = Object.entries(o).map(([k, s]) => ({ id: 's-' + k, perm_key: k, period_key: kpiP1Pk(k, kpiP1PeriodKey(kpiYm)), status: s.replace('*', ''), version_no: 1, fy_be: 2570, submitted_by: __n[0], reviewed_by: s === 'rejected' ? 'x-head' : null, reject_reason: s === 'rejected' ? 'ตัวเลขไม่ตรง' : '', data_changed_after_approve: s.endsWith('*'), snapshot_json: {} })); }; FILL(st);
  window.SHOW = async (f, m) => { gx.mode = m || 'card'; gx.doc = ''; gx.open = false; kpiGv = '_ind_docs'; kpiView = 'docs'; kpiP1State.docSub = 'hub'; kpiP1State.hubF = f || ''; await renderKpi(); await W(60); };
  const cv = document.createElement('canvas').getContext('2d', { willReadFrequently: true }); cv.canvas.width = cv.canvas.height = 1;
  window.RGB = c => { cv.clearRect(0, 0, 1, 1); cv.fillStyle = c; cv.fillRect(0, 0, 1, 1); return [...cv.getImageData(0, 0, 1, 1).data]; };
  window.HUE = c => { const [r, g, b, al] = RGB(c), M = Math.max(r, g, b), m = Math.min(r, g, b), d = M - m; if (al < 250) return 'see-through'; if (d < 25) return 'grey'; let h = M === r ? ((g - b) / d) % 6 : M === g ? (b - r) / d + 2 : (r - g) / d + 4; h = (h * 60 + 360) % 360; return h < 12 || h > 335 ? 'red' : h < 38 ? 'orange' : h < 65 ? 'yellow' : h > 85 && h < 175 ? 'green' : 'other ' + Math.round(h); };
  window.TILES = () => [...document.querySelectorAll('#kpiWrap .gx-tile')]; window.BG = e => getComputedStyle(e).backgroundColor;
  window.LUM = c => { const f = x => (x /= 255) <= .03928 ? x / 12.92 : ((x + .055) / 1.055) ** 2.4; return .2126 * f(c[0]) + .7152 * f(c[1]) + .0722 * f(c[2]); };
  window.LOW = box => { const L = []; for (const e of box.querySelectorAll('*')) { if (![...e.childNodes].some(n => n.nodeType === 3 && n.data.trim()) || !e.offsetWidth || e.closest('.gx-c.m-fut,button:disabled')) continue; let b = null, x = e; const st = []; while (x) { const g = getComputedStyle(x); if (g.backgroundImage !== 'none') { st.length = 0; b = 'img'; break; } const c = RGB(g.backgroundColor); if (c[3]) { st.push(c); if (c[3] > 250) break; } if (x === box) break; x = x.parentElement; } if (b) continue; let o = st.pop(); if (!o) continue; while (st.length) { const t = st.pop(), k = t[3] / 255; o = o.map((v, i) => i < 3 ? v * (1 - k) + t[i] * k : 255); } const f = LUM(RGB(getComputedStyle(e).color)), g = LUM(o), r = (Math.max(f, g) + .05) / (Math.min(f, g) + .05); if (r < 4.5) L.push(e.textContent.trim().slice(0, 24) + ' ' + r.toFixed(2)); } return L; }; }"""
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'K958_FAIL {n} expected {exp}')
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '
        cx = br.new_context(viewport={'width': 1366, 'height': 900}, timezone_id='Asia/Bangkok'); pg = cx.new_page(); pg.clock.install(time='2026-12-25T10:00:00+07:00'); errs = []; pg.on('pageerror', lambda e: errs.append(str(e)))
        def route(r):
            u = r.request.url
            for k, v in LIB.items():
                if k in u: return r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=v)
            r.continue_() if u.startswith(('file:', 'data:', 'blob:')) else r.abort()
        pg.route('**/*', route); pg.goto('file://' + path); pg.wait_for_timeout(1500); ev = pg.evaluate
        if not ev("() => typeof kpiP1DocsHubHTML === 'function' && !!window.gx"): print('K958_FAIL not in this build'); fails.append('C0'); break
        ev(SETUP, ['head', False, {}]); ev(DATA); ev("() => switchTab('kpi')"); pg.wait_for_timeout(300); ev(HELP, ['pi', 'dm', 'sepsis']); ev(JS, STATE); ev("() => AS('head')")
        shot = lambda n: a.shots and (pg.wait_for_timeout(500), pg.screenshot(path=os.path.join(a.shots, n + '.png')))
        want = {'pi': 'plain', '_stroke': 'green', '_stemi': 'green', 'sepsis': 'red', 'dm': 'yellow', 'pc': 'green', 'stat': 'yellow', 'mr': 'yellow', 'ic': 'orange'}
        for dk in (0, 1):
            for lg in (1, 0):
                T = f"{'dark' if dk else 'light'} {'glass' if lg else 'solid'}"
                ev("([d, l]) => { document.documentElement.classList.toggle('dk', !!d); document.documentElement.classList.toggle('lg', !!l); }", [dk, lg]); ev("() => SHOW()"); pg.wait_for_timeout(350)
                cl = ev("() => document.documentElement.classList.contains('dk') + ' ' + document.documentElement.classList.contains('lg')"); C(E + T + ' mode', cl, f"{str(bool(dk)).lower()} {str(bool(lg)).lower()}")
                o = ev("""() => { const p = BG(TILES().find(t => t.dataset.v === 'risk')), R = {}; for (const t of TILES()) R[t.dataset.v] = BG(t) === p ? 'plain' : HUE(BG(t)); return R; }""")
                C(E + 'C1 ' + T, {k: o.get(k) for k in want}, want)
                d = ev("""async () => { const R = {}, L = []; for (const k of ['pi', '_stroke', 'sepsis', 'dm', 'ic']) { TILES().find(t => t.dataset.v === k).click(); await W(30); const c = document.querySelector('#kpiWrap .gx-di .gx-on'); if (c.dataset.doc !== k) R[k] = 'not opened'; else R[k] = k === 'pi' ? 'plain' : HUE(BG(c)); if (k !== 'pi') L.push(...LOW(c)); } return [R, [...new Set(L)]]; }""")
                C(E + 'C1 opened ' + T, d[0], {k: want[k] for k in ('pi', '_stroke', 'sepsis', 'dm', 'ic')})
                C(E + 'C3 ' + T, [ev("() => [...new Set(TILES().filter(t => !/ s-dr/.test(t.className)).flatMap(LOW))]"), d[1]], [[], []])
                ev("() => SHOW()"); ev("() => scrollTo(0, 0)"); shot(f'{eng}_1366_{T}'.replace(' ', '_'))
        ev("() => { document.documentElement.classList.remove('dk'); document.documentElement.classList.add('lg'); }")
        # C2 waiting first
        W3 = ['dm', 'mr', 'stat']; top = lambda f='': ev("async f => { await SHOW(f); return TILES().map(t => t.dataset.v); }", f)
        for who in ('head', 'admin'):
            ev("w => AS(w)", who); L = top(); C(E + 'C2 ' + who, [sorted(L[:3]), len(L), len(set(L)), ev("() => document.querySelector('#kpiWrap .gx-tile.on').dataset.v === TILES()[0].dataset.v")], [W3, 12, 12, True])
        ev("() => AS('owner')"); C(E + 'C2 nurse own', top('mine'), ['dm', 'sepsis', 'pi']); L = ev("async () => { kpiP1State.hubF = ''; await SHOW(''); return TILES().map(t => t.dataset.v); }"); C(E + 'C2 nurse all', [sorted(L[:3]), len(L)], [W3, 12])
        ev("() => AS('head')"); C(E + 'C2 filter', sorted(top('waiting')), W3); C(E + 'C2 filter rejected', top('rejected'), ['sepsis'])
        C(E + 'C2 year', ev("async () => { await SHOW('', 'year'); const r = [...document.querySelectorAll('#kpiWrap .gx-yr tbody tr button[data-gx=doc]')].map(b => b.dataset.v), c = document.querySelector('#kpiWrap .gx-yr .gx-c.m-wait'); return [r.slice(0, 3).sort(), r.length, HUE(BG(c))]; }"), [W3, 12, 'yellow']); shot(f'{eng}_year')
        # C5 a status change recolours and moves the block; nothing waiting = the usual order
        C(E + 'C5', ev("""async () => { FILL({ dm: 'rejected', stat: 'waiting', mr: 'approved' }); await SHOW(); const t = k => HUE(BG(TILES().find(x => x.dataset.v === k))), a = [TILES()[0].dataset.v, t('dm'), t('stat'), t('mr')]; FILL({}); await SHOW(); return [a, TILES().map(x => x.dataset.v).join() === KPI_P1_DOCS.filter(d => d.grp === 'dz').concat(KPI_P1_DOCS.filter(d => d.grp === 'dept')).map(d => d.key).join()]; }"""), [['stat', 'red', 'yellow', 'green'], True])
        # C4 other screens
        ev("s => FILL(s)", STATE)
        for w, h in ((320, 700), (390, 844), (820, 1180), (1024, 768), (1200, 800), (1920, 1080)):
            pg.set_viewport_size({'width': w, 'height': h}); ev("() => SHOW()"); pg.wait_for_timeout(200)
            C(E + f'C4 {w}', ev("() => [document.documentElement.scrollWidth > innerWidth + 1, TILES().filter(t => [...t.querySelectorAll('.gx-th > b,.kp1-stb,.gx-tf em')].some(e => { const r = e.getBoundingClientRect(), q = t.getBoundingClientRect(); return r.right > q.right + 1 || r.left < q.left - 1 || (e.scrollWidth > e.clientWidth + 1 && getComputedStyle(e).display !== 'inline'); })).map(t => t.dataset.v)]"), [False, []])
            if w in (390, 820): ev("() => { const g = document.querySelector('#kpiWrap .gx-tiles'); g.scrollIntoView(); }"); shot(f'{eng}_{w}')
            if w == 390: ev("async () => { TILES()[0].click(); await W(350); }"); shot(f'{eng}_390_open')
        # C6 the picked document is complete on the screen: no scrollbar inside the panel, nothing under the top bar or below the screen, nothing cut sideways
        FIT = """async far => { const bad = []; for (const k of TILES().map(t => t.dataset.v)) { await SHOW(); scrollTo(0, 0); await W(20); const t = TILES().find(x => x.dataset.v === k); if (far) t.scrollIntoView({ block: 'end' }); t.click(); await W(60); const a = document.querySelector('#kpiWrap .gx-di'), c = a.querySelector('.gx-on'), r = a.getBoundingClientRect(), x = r.left + 60, L = [];
          if (c.dataset.doc !== k) L.push('other document'); if (r.bottom > innerHeight + 1 || r.top < 0) L.push('off screen ' + Math.round(r.top) + '-' + Math.round(r.bottom)); if (!a.contains(document.elementFromPoint(x, r.top + 24)) || !a.contains(document.elementFromPoint(x, r.bottom - 14))) L.push('covered');
          for (const e of [a, ...a.querySelectorAll('.gx-on, .gx-on *')]) { if (!e.offsetWidth || e.closest('option,optgroup,svg')) continue; const g = getComputedStyle(e), q = e.getBoundingClientRect(); if (/auto|scroll/.test(g.overflowY) && e.scrollHeight > e.clientHeight + 1) L.push('scrolls ' + e.className); if (q.right > r.right + 1 || q.left < r.left - 1 || (q.bottom > r.bottom + 1 && g.position !== 'absolute')) L.push('cut ' + (e.className || e.tagName)); }
          const z = c.querySelector('.kp1-dcard-zone.wf'), n = z ? [...z.querySelectorAll('button')].filter(b => b.offsetWidth) : []; for (const b of n) { const q = b.getBoundingClientRect(); if (!b.contains(document.elementFromPoint(q.left + q.width / 2, q.top + q.height / 2)) && !b.disabled) L.push('button hidden ' + b.textContent.trim()); }
          if (L.length) bad.push(k + ': ' + [...new Set(L)].join(', ')); } return bad; }"""
        for who in ('head', 'owner', 'admin'):
            ev("w => { AS(w); kpiP1State.hubF = ''; }", who)
            for w, h in ((1396, 680), (1200, 700), (1366, 768), (1920, 950)) if who == 'head' else ((1396, 680),):
                pg.set_viewport_size({'width': w, 'height': h}); C(E + f'C6 {who} {w}x{h}', [ev(FIT, False), ev(FIT, True)], [[], []])
        ev("() => AS('head')"); pg.set_viewport_size({'width': 1396, 'height': 680}); ev("async () => { await SHOW(); scrollTo(0, 0); TILES().find(t => t.dataset.v === 'dm').click(); await W(200); }"); shot(f'{eng}_1396_open')
        C(E + 'C6 month strip', ev("async () => { document.querySelector('#kpiWrap .gx-di .gx-on .gx-ys button:not(:disabled)').click(); await W(400); const r = document.querySelector('#kpiWrap .gx-di').getBoundingClientRect(); return [document.querySelector('#kpiWrap .gx-di .gx-on').dataset.doc, r.bottom <= innerHeight + 1, r.top >= 0]; }"), ['dm', True, True])
        C(E + 'errors', errs, []); br.close()
if fails: raise SystemExit('FAILED: ' + ', '.join(fails))
print('ALL KPI-958 CASES PASSED')
