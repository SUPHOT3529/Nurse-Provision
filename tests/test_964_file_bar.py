#!/usr/bin/env python3
# .964 KPI documents tab: the bar of the Google Drive files (owner's picture: the time dropped to a second line) · Reviewer fixture, nothing leaves the page
# B1 "✅ 54/54 ไฟล์ · date time" is one line at every width, nothing cut or outside the bar, the two buttons side by side, no sideways scroll; one row on computers from 1366 wide
# B2 long error text may wrap but stays inside the bar   B3 both buttons still work   ·   Pass = "ALL BAR-964 CASES PASSED" · --shots <folder> also saves pictures
import argparse, os, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium'); ap.add_argument('--shots', default='')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
rd = lambda f, n: re.search(n + r' = r"""(.*?)"""', open(os.path.join(here, f), encoding='utf-8').read(), re.S).group(1)
SETUP, DATA, HELP = rd('test_915_kpi_link.py', 'SETUP'), rd('test_949_rights.py', 'DATA'), rd('test_956_head_docs.py', 'HELP')
LIB = {k: open('/tmp/' + k, encoding='utf-8').read() for k in ('sweetalert2.all.min.js', 'jszip.min.js', 'html2canvas.min.js', 'jspdf.umd.min.js')}
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'B964_FAIL {n} expected {exp}')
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
        if not ev("() => !!window.gx"): print('B964_FAIL not in this build'); fails.append('T0'); break
        ev(SETUP, ['head', False, {}]); ev(DATA); ev("() => switchTab('kpi')"); pg.wait_for_timeout(300); ev(HELP, ['pi', 'dm', 'sepsis']); shot = lambda n: a.shots and (pg.wait_for_timeout(300), pg.screenshot(path=os.path.join(a.shots, n + '.png')))
        ev("""() => { gdReady = () => true; window.BAR = err => { kpiFs.busy = false; kpiFs.err = err || ''; kpiFs.at = +new Date('2026-12-31T13:14:00+07:00'); kpiFs.list = Array.from({ length: 54 }, (_, i) => ({ url: 'https://drive.google.com/x' + i, name: 'f' + i + '.pdf' })); kpiFsPaint(); const b = document.getElementById('kfsBar'), z = b.getBoundingClientRect(), s = b.querySelector('span'), R = document.createRange(); R.selectNodeContents(s);
          const ys = [...R.getClientRects()].filter(r => r.width).map(r => r.top), one = Math.max(...ys) - Math.min(...ys) < 8, out = [...b.querySelectorAll('b,span,button')].filter(e => { const r = e.getBoundingClientRect(); return r.left < z.left - .5 || r.right > z.right + .5 || r.top < z.top - .5 || r.bottom > z.bottom + .5 || e.scrollWidth > e.clientWidth + 1 && getComputedStyle(e).display !== 'inline'; }).map(e => e.textContent);
          const [x, y] = [...b.querySelectorAll('button')].map(e => e.getBoundingClientRect()); return { txt: s.textContent, one, out, side: Math.abs(x.top - y.top) < 1, h: Math.round(z.height), page: document.documentElement.scrollWidth <= innerWidth }; }; }""")
        ev("async () => { AS('head'); kpiYm = { yBE: 2569, m: 12 }; kpiView = 'docs'; await renderKpi(); }")
        for w in (360, 390, 430, 600, 768, 1024, 1200, 1280, 1340, 1366, 1396, 1440, 1536, 1920):
            pg.set_viewport_size({'width': w, 'height': 768}); pg.wait_for_timeout(350); x = ev("BAR()"); print(w, x)
            C(f'{E}B1 {w}', [x['one'], x['out'], x['side'], x['page'], '54/54' in x['txt'] and '13:14' in x['txt'], w < 1366 or x['h'] <= 50], [True, [], True, True, True, True]); shot(f'{eng}_bar_{w}')
            y = ev("BAR('เชื่อมต่อ Google Drive ไม่สำเร็จ กรุณาลองใหม่อีกครั้งภายหลัง')"); C(f'{E}B2 {w}', [y['out'], y['side'], y['page']], [[], True, True])
        ev("BAR()"); pg.click('#kfsBar [data-k=fs-list]'); pg.wait_for_timeout(500); C(E + 'B3 list', ev("() => document.querySelectorAll('.kfs-r').length"), 54); ev("() => Swal.close()"); pg.wait_for_timeout(300)
        ev("() => { window.__run = 0; kpiFsRun = async () => { __run++; }; }"); pg.click('#kfsBar [data-k=fs-run]'); pg.wait_for_timeout(500); C(E + 'B3 sync', ev("() => __run"), 1)
        C(E + 'errors', errs, []); br.close()
if fails: raise SystemExit('FAILED: ' + ', '.join(fails))
print('ALL BAR-964 CASES PASSED')
