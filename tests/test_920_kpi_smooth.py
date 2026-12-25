#!/usr/bin/env python3
# .920 KPI menu without freezing or page reload · Reviewer fixture (fake patients · Drive bridge simulated in the page, nothing leaves it)
# G1 picture memory is given back (peak held < 120 MB in a full sync, was 450)   G2 only the document is copied, not the whole app; pages stay as sharp and full as a full copy   G3 nothing left in the page, screen style untouched
# G4 Excel/Word go first, PDFs after   G5 a touch pauses PDF work   G6 a file that killed the page twice is skipped on this device; the button tries again   G7 a file sent by hand is not made and sent again
# Pass = "ALL KPI-920 CASES PASSED"
import argparse, os, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
src = lambda f: open(os.path.join(here, f), encoding='utf-8').read()
LIB = {k: open('/tmp/' + k, encoding='utf-8').read() for k in ('sweetalert2.all.min.js', 'jszip.min.js', 'html2canvas.min.js', 'jspdf.umd.min.js')}
SETUP = re.search(r'SETUP = r"""(.*?)"""', src('test_915_kpi_link.py'), re.S).group(1); PREP = re.search(r'PREP = r"""(.*?)"""', src('test_918_kpi_files.py'), re.S).group(1)
SEED = {'dm': {'v': '1', 'data': {'dm': {'2570': {'12': {'admitTotal': 7}}}}}, 'risk': {'v': '1', 'data': {}}}
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'K920_FAIL {n} expected {exp}')
WATCH = r"""() => { const P = HTMLCanvasElement.prototype, W = Object.getOwnPropertyDescriptor(P, 'width'), H = Object.getOwnPropertyDescriptor(P, 'height'); window.__live = new Set(); window.__peak = 0;
  Object.defineProperty(P, 'height', { configurable: true, get() { return H.get.call(this); }, set(v) { H.set.call(this, v); __live.add(this); let q = 0; __live.forEach(x => { q += W.get.call(x) * H.get.call(x) * 4 / 1e6; }); __peak = Math.max(__peak, q); } });
  const h = window.html2canvas; window.__nodes = []; window.html2canvas = (e, o) => h(e, Object.assign({}, o, { onclone: d => { __nodes.push(d.getElementsByTagName('*').length); return o.onclone && o.onclone(d); } })); }"""
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '
        def page():
            cx = br.new_context(viewport={'width': 390, 'height': 844}, timezone_id='Asia/Bangkok'); pg = cx.new_page(); pg.clock.install(time='2027-01-20T10:00:00+07:00'); pg.errs = []; pg.on('pageerror', lambda e: pg.errs.append(str(e)))
            def route(r):
                u = r.request.url
                for k, v in LIB.items():
                    if k in u: return r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=v)
                r.continue_() if u.startswith(('file:', 'data:', 'blob:')) else r.abort()
            pg.route('**/*', route); pg.goto('file://' + path); pg.wait_for_timeout(1500)
            if not pg.evaluate("() => typeof kpiShot === 'function'"): return None
            pg.evaluate('() => { kpiFs.busy = true; }')   # .945: hold the background sync until G1 asks for one, or a slow machine starts it first and G1 is skipped
            pg.evaluate(SETUP, ['head', False, SEED]); pg.evaluate(PREP); pg.evaluate("() => { switchTab('kpi'); kpiView = 'docs'; kpiGv = '_ind_docs'; renderKpi(); }"); return pg
        pg = page()
        if not pg: print('K920_FAIL no light document picture in this build'); fails.append('G0'); break
        # G2: same picture as a full copy of the page made by the library alone
        g2 = pg.evaluate(r"""async () => { const el = document.createElement('div'); el.className = 'kdoc-pds-doc'; el.style.cssText = 'position:absolute;left:-99999px;top:0;width:900px;background:#fff;color:#0f172a;font-family:"TH Sarabun New";font-size:15px;padding:18px';
          el.innerHTML = '<style>.kdoc-pds-doc td{border:1px solid #475569;padding:4px}</style><h3>หัวข้อเอกสาร KPI ๑๒๓</h3><table class="kp-tbl"><thead><tr><th>ตัวชี้วัด</th><th>ค่า</th></tr></thead><tbody><tr><td class="l">อัตราการเกิดแผลกดทับ</td><td class="ok">92.5</td></tr></tbody></table>'; document.body.appendChild(el);
          const o = { scale: 2, backgroundColor: '#fff', logging: false, scrollX: 0, scrollY: 0, windowWidth: 900 }, cs = () => { const s = getComputedStyle(document.querySelector('.kp1-dcard')); return [...s].map(k => s.getPropertyValue(k)).join('|'); };
          const px = c => { const d = c.getContext('2d').getImageData(0, 0, c.width, c.height).data; let h = 0, n = 0; for (let i = 0; i < d.length; i += 4) { const v = d[i] << 16 | d[i + 1] << 8 | d[i + 2]; h = (Math.imul(h, 31) + v) | 0; if (v !== 0xffffff) n++; } return [c.width, c.height, h, n > 1500]; };
          const n0 = document.querySelectorAll('style').length, c0 = cs(), q = kpiShot(el, o), c1 = cs(), a = px(await q), b = px(await html2canvas(el, o)); el.remove(); return [JSON.stringify(a) === JSON.stringify(b), a[3], c0 === c1, document.querySelectorAll('style').length === n0 - 1]; }""")
        C(E + 'G2 same picture / G3 page untouched', g2, [True, True, True, True])
        pg.evaluate(WATCH); pg.evaluate("async () => { kpiFs.busy = false; __up = []; await kpiFsRun(true); }")
        r = pg.evaluate("() => ({ err: kpiFs.err, peak: __peak, nodes: Math.max(...__nodes), app: document.getElementsByTagName('*').length, up: __up, left: __live.size && [...__live].reduce((q, x) => q + x.width * x.height * 4 / 1e6, 0), key: localStorage.getItem('kfs_try') })")
        print('   peak MB', round(r['peak']), 'left', round(r['left']), 'nodes', r['nodes'], 'app', r['app'])
        C(E + 'G1', [r['err'], r['peak'] < 120, r['left'] < 40], ['', True, True]); C(E + 'G2 small copy', r['nodes'] < r['app'] / 2, True)
        pdf = [f.endswith('.pdf') for f in r['up']]; C(E + 'G4', [len(pdf) > 60, pdf == sorted(pdf), r['key']], [True, True, '{}'])
        # G6
        fn = 'ร่าง_DM_2570-01.pdf'
        pg.evaluate("fn => { __W = __W.filter(x => x.filename !== fn); localStorage.setItem('kfs_try', JSON.stringify({ [fn]: 2 })); kpiFs.sig = ''; }", fn)
        g = pg.evaluate("async fn => { __up = []; await kpiFsRun(false); return [__up.length, !!(kpiFs.list.find(x => x.fn === fn) || {}).err]; }", fn); h = pg.evaluate("async () => { __up = []; await kpiFsRun(true); return [__up, kpiFs.err]; }"); C(E + 'G6', [g, h], [[0, True], [[fn], '']])
        # G7: by hand, then the sync finds it already up to date
        pg.evaluate("() => { __S.dm = { v: '9', data: { dm: { '2570': { '12': { admitTotal: 8 } } } } }; kpiDocCloud.at = 0; }"); pg.evaluate("async () => { await kpiDocCloudLoad(true); __up = []; Swal.fire = async () => ({}); await kpiDocDmFileAction('drive'); }")
        x1 = pg.evaluate("() => __up"); pg.evaluate("async () => { __up = []; kpiFs.sig = ''; await kpiFsRun(false); }"); C(E + 'G7', [x1, pg.evaluate("() => __up")], [['DM_หอผู้ป่วยอายุรกรรมชาย_ปีงบ2570.xlsx'], [fn, 'ร่าง_DM_2569-12.pdf']])
        # G5
        pg.evaluate("fn => { __W = __W.filter(x => x.filename !== fn); kpiFs.sig = ''; __up = []; kpiFsTap = Date.now() + 5000; window.__done = 0; kpiFsRun(false).then(() => { __done = 1; }); }", fn); pg.wait_for_timeout(1500); s1 = pg.evaluate("() => __up.length")
        for _ in range(60):
            pg.clock.run_for(1000); pg.wait_for_timeout(60)
            if pg.evaluate("() => __done"): break
        C(E + 'G5', [s1, pg.evaluate("() => __up")], [0, [fn]]); C(E + 'errors', pg.errs, []); pg.context.close(); br.close()
if fails: print('FAILED', fails); raise SystemExit(1)
print('ALL KPI-920 CASES PASSED')
