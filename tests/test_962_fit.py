#!/usr/bin/env python3
# .962 KPI fits a small notebook screen · Reviewer fixture (fake patients, nothing leaves the page)
# F1 the menu in the KPI heading never covers the role label or the buttons at the right, also when "documents" and "my cases" show a number   F2 a document with a request, files and unfinished cases: the whole panel is on the screen, nothing lost or cut, patient names readable   F3 shorter documents keep the normal spacing
# Pass = "ALL FIT-962 CASES PASSED" · --shots <folder> also saves pictures
import argparse, os, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium'); ap.add_argument('--shots', default='')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
rd = lambda f, n: re.search(n + r' = r"""(.*?)"""', open(os.path.join(here, f), encoding='utf-8').read(), re.S).group(1)
SETUP, DATA, HELP = rd('test_915_kpi_link.py', 'SETUP'), rd('test_949_rights.py', 'DATA'), rd('test_956_head_docs.py', 'HELP')
LIB = {k: open('/tmp/' + k, encoding='utf-8').read() for k in ('sweetalert2.all.min.js', 'jszip.min.js', 'html2canvas.min.js', 'jspdf.umd.min.js')}
JS = r"""() => { kpiP1State.subsOk = true; const P = (i, x) => ({ id: 'f' + i, an: 'S' + i, hn: 'H' + i, pt_name: 'ผู้ป่วยสมมุติ ' + i, admit_date: '2026-12-0' + (1 + i % 8), nurse_id: __n[0], diseases: ['_stroke'], hapi: { stroke: { type: 'Ischemic Stroke (I63)' } }, ...x });
  kpiRows = [P(16), P(17), P(20)];
  window.FILES = async rows => { const c = kpiFsFolder(kpiFyOf(kpiYm)); kpiFsMineLoad = async () => { kpiFsM.rows = rows; kpiFsM.cat = c; kpiFsM.org = String(currentOrgOwnerId); kpiFsM.at = Date.now(); }; kpiFsRun = async () => {}; await kpiFsMineLoad(); };
  window.ROW = (f, k) => ({ filename: f, perm_key: k, drive_url: 'https://drive.google.com/file/d/x', updated_at: '2026-12-24T08:00:00Z', note: 'ซิงก์ a' });
  window.HEAD = async (doc, my) => { kpiGv = 'all'; kpiView = 'dash'; await renderKpi(); await W(150); const T = [...document.querySelectorAll('.kpi-head button')].filter(e => e.dataset.k === 'view' && e.offsetWidth), put = (v, n) => { const b = T.find(e => e.dataset.v === v); if (!b || !n) return; let d = b.querySelector('.kp1-dot'); if (!d) { d = document.createElement('span'); d.className = 'kp1-dot'; b.appendChild(d); } d.textContent = n; }; put('docs', doc); put('my', my); dispatchEvent(new Event('resize')); await W(50);
    const r = s => document.querySelector(s).getBoundingClientRect(), n = T[0].parentElement.getBoundingClientRect(), p = r('.kpi-head .kp1-role-pill'), a = r('.kpi-head .kpi-act'), L = []; if (n.left < p.right) L.push('covers the role ' + Math.round(p.right - n.left)); if (n.right > a.left) L.push('covers the buttons ' + Math.round(n.right - a.left)); for (const b of T) { const q = b.getBoundingClientRect(); if (q.left < n.left - 1 || q.right > n.right + 1 || b.scrollWidth > b.clientWidth + 1) L.push('cut ' + b.dataset.v); } return L; };
  window.PANEL = async k => { kpiYm = kpiNowYm(); kpiGv = '_ind_docs'; kpiView = 'docs'; kpiP1State.docSub = 'hub'; kpiP1State.hubF = ''; gx.mode = 'card'; gx.doc = ''; await renderKpi(); await W(60); scrollTo(0, 0); [...document.querySelectorAll('#kpiWrap .gx-tile')].find(t => t.dataset.v === k).click(); await W(400);
    const a = document.querySelector('#kpiWrap .gx-di'), c = a.querySelector('.gx-on'), r = a.getBoundingClientRect(), L = []; if (c.dataset.doc !== k) L.push('other document'); if (r.top < 0 || r.bottom > innerHeight + 1) L.push('off screen ' + Math.round(r.top) + '-' + Math.round(r.bottom) + ' of ' + innerHeight);
    for (const e of c.querySelectorAll('*')) { if (!e.offsetWidth || e.closest('option,svg')) continue; const q = e.getBoundingClientRect(); if (q.right > r.right + 1 || q.left < r.left - 1 || (q.bottom > r.bottom + 1 && getComputedStyle(e).position !== 'absolute')) L.push('outside ' + (e.className || e.tagName)); }
    for (const e of c.querySelectorAll('.gx-cs button b,.kp1-rcard > div,.ks-t,.ks b,.kfs-f b')) if (e.offsetWidth && e.scrollWidth > e.clientWidth + 1 && getComputedStyle(e).display !== 'inline') L.push('cut ' + e.textContent.slice(0, 30)); if (document.documentElement.scrollWidth > innerWidth + 1) L.push('page too wide'); return [a.classList.contains('gx-tight'), [...new Set(L)]]; };
  window.HAS = () => { const c = document.querySelector('#kpiWrap .gx-di .gx-on'), t = c.textContent; return ['แจ้งแก้ค้าง 1', 'ช่วยลงผลคัดกรองการกลืน', 'ปิดคำขอ', 'ส่งเอกสารนี้ได้หลังปิดคำขอครบ', 'ร่าง_Stroke_2569-12.pdf', 'KPI_Stroke_HA', 'เคสที่ยังลงไม่ครบ 3 ราย'].filter(x => !t.includes(x)).concat([...c.querySelectorAll('.gx-ys button')].filter(e => e.offsetWidth).length === 12 ? [] : ['months']); }; }"""
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'F962_FAIL {n} expected {exp}')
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
        if not ev("() => !!window.gx"): print('F962_FAIL not in this build'); fails.append('U0'); break
        ev(SETUP, ['head', False, {}]); ev(DATA); ev("() => switchTab('kpi')"); pg.wait_for_timeout(300); ev(HELP, ['pi', 'dm', 'sepsis']); ev(JS); ev("() => AS('head')")
        shot = lambda n: a.shots and (pg.wait_for_timeout(300), pg.screenshot(path=os.path.join(a.shots, n + '.png')))
        for w, h in ((1200, 800), (1280, 720), (1366, 768), (1440, 900), (1536, 730)):
            pg.set_viewport_size({'width': w, 'height': h})
            for who in ('head', 'admin', 'owner'):
                ev("w => { AS(w); shRestore(); }", who); C(E + f'F1 {who} {w}', [ev("() => HEAD('', '')"), ev("() => HEAD('12', '3')")], [[], []])
            if w == 1366: ev("() => AS('head')"); ev("() => HEAD('2', '3')"); shot(f'{eng}_head_{w}')
        # wider letters than on this computer (Safari): still nothing covered
        tag = pg.add_style_tag(content='.kpi-head *{letter-spacing:.8px!important}')
        for w in (1200, 1366, 1440): pg.set_viewport_size({'width': w, 'height': 800}); ev("() => { AS('head'); shRestore(); }"); C(E + f'F1 wide letters {w}', [ev("() => HEAD('', '')"), ev("() => HEAD('12', '3')")], [[], []])
        tag.evaluate("e => e.remove()")
        ev("""async () => { kpiYm = kpiNowYm(); await FILES([ROW('ร่าง_Stroke_2569-12.pdf', '_stroke'), ROW('KPI_Stroke_HA_ปีงบ2570.xlsx', '_stroke')]); kpiP1State.fixRequests = [{ id: 1, perm_key: '_stroke', status: 'open', target_nurse: __n[1], case_id: 'f16', note: 'ช่วยลงผลคัดกรองการกลืนและกายภาพบำบัดให้ด้วยค่ะ จะได้สรุปเอกสาร Stroke' }]; }""")
        for w, h in ((1366, 768), (1920, 950)):
            pg.set_viewport_size({'width': w, 'height': h})
            for who in ('head', 'admin'):
                ev("w => AS(w)", who); C(E + f'F2 {who} {w}x{h}', [ev("() => PANEL('_stroke')"), ev("() => HAS()")], [[w == 1366, []], []]); shot(f'{eng}_stroke_{who}_{w}')
        C(E + 'F3', ev("() => PANEL('risk')"), [False, []])
        C(E + 'errors', errs, []); br.close()
if fails: raise SystemExit('FAILED: ' + ', '.join(fails))
print('ALL FIT-962 CASES PASSED')
