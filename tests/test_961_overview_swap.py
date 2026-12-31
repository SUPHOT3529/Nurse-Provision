#!/usr/bin/env python3
# .961 / .964 KPI overview on a computer screen: trend box in the right column, level with the last row of charts; the list "missed targets" in full width below, contents fit their boxes · patient form fields level · Reviewer fixture (fake patients, nothing leaves the page)
# S1 screens from 1200 px: trend box last in the right column, its lower edge level with the case share and recording boxes; list in full width below, summary table last   S2 the list shows every row without cutting or scrolling
# S3 trend chart drawn to the size of its box, texts not smaller than 11 px, nothing outside the box; both tabs; follows a new window size   S4 numbers in both charts = the numbers the program calculated
# S5 no missed target / no data: a message instead of an empty box   S6 below 1200 px the order stays as before; crossing 1200 px puts the boxes in the right place
# S7 patient form: discharge date and reason are level, also with a date filled in; the B.E. date does not cover the label   S8 the browser notice "ResizeObserver loop" gives no red bar, a real error still does
# S9 (.962) wider letters, as Safari draws them: the labels at the left of both charts are still complete
# Pass = "ALL KPI-961S CASES PASSED"
import argparse, os, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
rd = lambda f, n: re.search(n + r' = r"""(.*?)"""', open(os.path.join(here, f), encoding='utf-8').read(), re.S).group(1)
SETUP, DATA, HELP = rd('test_915_kpi_link.py', 'SETUP'), rd('test_949_rights.py', 'DATA'), rd('test_956_head_docs.py', 'HELP')
LIB = {k: open('/tmp/' + k, encoding='utf-8').read() for k in ('sweetalert2.all.min.js', 'jszip.min.js', 'html2canvas.min.js', 'jspdf.umd.min.js')}
JS = r"""() => { const P = (id, d, z, h, x) => ({ id, an: 'S' + id, hn: 'H' + id, pt_name: 'ผู้ป่วย' + id, admit_date: d, nurse_id: __n[0], diseases: z ? [z] : [], hapi: h || {}, ...x }), S = { stroke: { type: 'Ischemic Stroke (I63)' } }, M = { stemi: { grp: 'STEMI', coc: 'Y' } }, B = { bi: 9, braden: 12 };
  window.ROWS = [P('1', '2026-10-05', '_stemi', M), P('2', '2026-12-04', '_stemi', M), P('3', '2026-10-06', '_stroke', S), P('4', '2026-11-06', '_stroke', S), P('5', '2026-11-09', '_stroke', S), ...[1, 2, 3, 4, 5].map(i => P('w' + i, '2026-12-0' + i, '', {}, B))]; kpiRows = ROWS;
  const gb = kpiP1SvgGroupedBars, sp = kpiP1SvgSpectrum; kpiP1SvgGroupedBars = function (H) { window.HH = window.HH || H; return gb.apply(this, arguments); }; kpiP1SvgSpectrum = function (L) { window.LL = window.LL || L; return sp.apply(this, arguments); };
  window.q = s => document.querySelector('#kpiWrap ' + s); window.SHOW = async () => { HH = LL = null; kpiGv = 'all'; kpiView = 'dash'; await renderKpi(); await W(500); };
  window.PLACE = () => { const f = q('.gx-fail'), t = q('.gx-tb-t'), A = q('.gx-a'), G = q('.gx-g'); return !f || !t ? 'missing' : [A.contains(f) ? 'list right' : G.contains(f) ? 'list wide' : f.parentNode === q('.gx-dash') ? 'list bottom' : '?', A.contains(t) ? 'trend right' : G.contains(t) ? 'trend wide' : '?', A.lastElementChild === t ? 'last' : ''].join(); };
  window.LIST = () => { const f = q('.gx-fail .kg-fl'), L = [], R = [...f.querySelectorAll('.kg-fr')], b = f.getBoundingClientRect(); if (!R.length) L.push('no rows'); if (f.scrollHeight > f.clientHeight + 1) L.push('scroll ' + f.scrollHeight + '/' + f.clientHeight); for (const r of R) { const z = r.getBoundingClientRect(); if (z.bottom > b.bottom + 1 || z.right > b.right + 1) L.push('outside ' + r.textContent); for (const e of r.querySelectorAll('b')) if (e.scrollWidth > e.clientWidth + 1 && getComputedStyle(e).display !== 'inline') L.push('cut ' + e.textContent); }
    const r = s => q(s).getBoundingClientRect(), F = r('.gx-fail'), D = r('.gx-dash'), T = r('.gx-tb-t'), S = q('.gx-dash > .gx-sum'), bt = ['.gx-dn', '.gx-tb-d', '.gx-tb-t'].map(s => r(s).bottom); if (Math.max(...bt) - Math.min(...bt) > 1.5) L.push('lower edges ' + bt.map(Math.round)); if (F.top < Math.max(...bt) - 1) L.push('not below the charts'); if (Math.abs(F.width - D.width) > 2) L.push('not full width');
    if (!S) L.push('no summary box'); else if (S.getBoundingClientRect().top < F.bottom - 1 || Math.abs(S.getBoundingClientRect().width - D.width) > 2) L.push('summary not last'); return L; };
  window.CHART = () => { const L = [], w = [...document.querySelectorAll('#kpiWrap .gx-tb-t .kp1-svg-wrap')].find(e => e.offsetWidth); if (!w) return ['no chart']; const s = w.querySelector('svg'), a = w.getBoundingClientRect(), b = s.getBoundingClientRect(), box = q('.gx-tb-t').getBoundingClientRect();
    if (Math.abs(a.width - b.width) > 2 || Math.abs(a.height - b.height) > 2) L.push(`size ${b.width | 0}x${b.height | 0} in ${a.width | 0}x${a.height | 0}`); if (a.height < 180) L.push('low ' + a.height); if (box.bottom - a.bottom > 24) L.push('empty below ' + (box.bottom - a.bottom)); if (Math.abs(q('.gx-g').getBoundingClientRect().bottom - box.bottom) > 2) L.push('column not filled');
    for (const t of s.querySelectorAll('text')) { const r = t.getBoundingClientRect(); if (r.left < a.left - 1 || r.right > a.right + 1 || r.top < a.top - 2 || r.bottom > a.bottom + 2) L.push('text outside ' + t.textContent); const k = b.width / s.viewBox.baseVal.width; if (parseFloat(getComputedStyle(t).fontSize) * k < 11) L.push('small ' + t.textContent); } return [...new Set(L)]; };
  window.TAB = async i => { q(`.gx-tb-t [data-gx=ov][data-v="${i}"]`).click(); await W(250); };
  window.NUM = i => { const T = [...[...document.querySelectorAll('#kpiWrap .gx-tb-t .kp1-svg-wrap')].find(e => e.offsetWidth).querySelectorAll('svg.gx-w .vl')].map(e => e.textContent).join(); const E = i ? LL.map(x => x.v) : HH.flatMap(h => [h.cmp, h.pp, h.onTime]).filter(v => v != null).map(v => Math.round(v)); return E.length > 2 && T === E.join() ? true : [T, E.join()]; };
  window.LEVEL = () => { const L = []; document.querySelectorAll('.swal2-container details').forEach(d => { d.open = true; }); const F = [...document.querySelectorAll('.swal2-container .kpi-f label>input,.swal2-container .kpi-f label>select')].filter(e => e.offsetWidth && !/checkbox|radio/.test(e.type)).map(e => ({ id: e.id, g: e.closest('.kpi-f'), r: e.getBoundingClientRect() }));
    for (const a of F) for (const b of F) if (a.g === b.g && a.r.left < b.r.left && Math.abs(a.r.top - b.r.top) > 1.5 && a.r.top < b.r.bottom && b.r.top < a.r.bottom) L.push(a.id + '/' + b.id + ' ' + Math.round(a.r.top - b.r.top));
    for (const s of document.querySelectorAll('.swal2-container label>.be946')) { if (!s.textContent || !s.offsetWidth) continue; const z = s.getBoundingClientRect(), i = s.parentNode.querySelector('input'), x = document.createRange(); x.selectNodeContents(s.parentNode); x.setEndBefore(i); const t = x.getBoundingClientRect(); if (z.left < t.right + 2 && z.top < t.bottom) L.push('covers label ' + i.id); if (z.bottom > i.getBoundingClientRect().top + 2) L.push('covers box ' + i.id); } return F.length < 6 ? ['fields ' + F.length] : L; }; }"""
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'K961S_FAIL {n} expected {exp}')
NEW, OLD = 'list bottom,trend right,last', 'list right,trend wide,'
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
        if not ev("() => typeof kpiDashHTML === 'function' && !!window.gx"): print('K961S_FAIL not in this build'); fails.append('S0'); break
        ev(SETUP, ['head', False, {}]); ev(DATA); ev("() => switchTab('kpi')"); pg.wait_for_timeout(300); ev(HELP, ['pi', 'dm', 'sepsis']); ev(JS); size = lambda w, h: (pg.set_viewport_size({'width': w, 'height': h}), pg.wait_for_timeout(500))
        for who in ('head', 'admin'):
            ev("w => AS(w)", who)
            for w, h in ((1200, 800), (1366, 768), (1440, 900), (1600, 900), (1920, 1080)):
                size(w, h); ev("SHOW"); t = f'{E}{who} {w} '
                C(t + 'S1 places', ev("PLACE()"), NEW)
                if ev("PLACE()") != NEW: continue
                C(t + 'S2 list', ev("LIST()"), [])
                for i in (0, 1): ev("i => TAB(i)", i); C(f'{t}S3 chart {i}', ev("CHART()"), []); C(f'{t}S4 numbers {i}', ev("i => NUM(i)", i), True)
                ev("TAB(0)")
        if ev("PLACE()") == NEW:
            size(1500, 850); C(E + 'S3 chart after a new window size', ev("CHART()"), []); C(E + 'S4 numbers after a new window size', ev("NUM(0)"), True)
            ev("() => { const s = document.createElement('style'); s.id = 'wide9'; s.textContent = ':root:root:root.gx #kpiWrap .gx-dash .gx-tt svg.gx-w text { letter-spacing:1.5px !important; }'; document.head.append(s); }")
            for w, h in ((1200, 800), (1440, 900), (1920, 1080)):
                size(w, h); ev("SHOW")
                for i in (0, 1): ev("i => TAB(i)", i); C(f'{E}S9 {w} wide letters {i}', ev("CHART()"), []); C(f'{E}S9 {w} numbers {i}', ev("i => NUM(i)", i), True)
                ev("TAB(0)")
            ev("() => document.getElementById('wide9').remove()"); size(1500, 850); ev("SHOW")
            ev("async () => { kpiRows = []; await SHOW(); }"); C(E + 'S5 no data', ev("() => [/\\S/.test(q('.gx-fail .kg-fl').textContent), q('.gx-fail').classList.contains('none'), /ยังไม่มีข้อมูล/.test(q('.gx-tb-t').textContent), PLACE()]"), [True, True, True, NEW]); ev("async () => { kpiRows = ROWS; await SHOW(); }")
            for w, h, x in ((820, 1180, OLD), (390, 844, OLD), (1440, 900, NEW)): size(w, h); ev("async x => { for (let i = 0; i < 40 && PLACE() !== x; i++) await W(150); }", x); C(f'{E}S6 window changed to {w}', ev("PLACE()"), x); C(f'{E}S6 {w} not wider than the screen', ev("document.documentElement.scrollWidth <= innerWidth + 1"), True)
        ev("w => AS(w)", 'head')
        for w, h in ((1366, 768), (768, 1024), (390, 844)):
            size(w, h); ev("async () => { kpiView = 'reg'; await renderKpi(); await W(200); kpiForm(''); }") if ev("typeof kpiForm === 'function'") else ev("async () => { kpiView = 'reg'; await renderKpi(); await W(200); document.querySelector('#kpiWrap [data-k=add]').click(); }")
            pg.wait_for_selector('#kfDc', state='attached', timeout=8000); pg.wait_for_timeout(400); C(f'{E}S7 {w} empty', ev("LEVEL()"), [])
            ev("() => document.querySelectorAll('.swal2-container input[type=date]').forEach(e => { e.disabled = false; e.value = '2026-12-20'; e.dispatchEvent(new Event('change', { bubbles: true })); })"); C(f'{E}S7 {w} filled', ev("() => [LEVEL(), document.querySelectorAll('.swal2-container .be946').length > 0]"), [[], True]); ev("() => Swal.close()"); pg.wait_for_timeout(300)
        BAN = "m => { dispatchEvent(new ErrorEvent('error', { message: m })); const b = [...document.body.children].find(e => /^⚠ JS Error/.test(e.textContent)); if (b) b.remove(); return !!b; }"
        C(E + 'S8 browser notice', ev(BAN, 'ResizeObserver loop completed with undelivered notifications.'), False); C(E + 'S8 real error', ev(BAN, 'Uncaught TypeError: x'), True)
        C(E + 'page errors', errs, []); br.close()
print(f'FAILED {len(fails)}' if fails else 'ALL KPI-961S CASES PASSED'); raise SystemExit(1 if fails else 0)
