#!/usr/bin/env python3
# .963 four small fixes on screen · Reviewer fixture (fake patients, nothing leaves the page)
# T1 the number at the KPI menu = the numbers on the tabs "documents" + "my cases", also with documents of earlier months; the documents tab counts the document rows of the to-do list
# T2 KPI overview: long texts in the list of missed targets stay inside their row at every computer width; up to 6 rows need no scrolling   T3 patient form: the Braden level is a small label on the line   T4 manual shows sick leave as ป
# Pass = "ALL SMALL-963 CASES PASSED" · --shots <folder> also saves pictures
import argparse, os, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium'); ap.add_argument('--shots', default='')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
rd = lambda f, n: re.search(n + r' = r"""(.*?)"""', open(os.path.join(here, f), encoding='utf-8').read(), re.S).group(1)
SETUP, DATA, HELP, JS = rd('test_915_kpi_link.py', 'SETUP'), rd('test_949_rights.py', 'DATA'), rd('test_956_head_docs.py', 'HELP'), rd('test_961_overview_swap.py', 'JS')
LIB = {k: open('/tmp/' + k, encoding='utf-8').read() for k in ('sweetalert2.all.min.js', 'jszip.min.js', 'html2canvas.min.js', 'jspdf.umd.min.js')}
MORE = r"""() => { window.TABS = async (who, L) => { AS(who); shRestore(); const T = '2026-12-24T02:00:00Z'; kpiP1State.subsOk = true; kpiP1State.submissions = L.map(([k, p, st, chg], i) => ({ id: 's' + i, perm_key: k, period_key: kpiP1Pk(k, p), status: st, version_no: 1, fy_be: 2570, submitted_by: __n[0], submitted_at: T, reviewed_at: T, data_changed_after_approve: !!chg, snapshot_json: {} }));
    kpiGv = 'all'; kpiView = 'docs'; await renderKpi(); await W(80); kpiTodoBadge(); const n = v => { const b = document.querySelector('.kpi-head .kpi-seg [data-v="' + v + '"] .kp1-dot'); return b ? +b.textContent : 0; }, m = +(document.getElementById('badgeKpi').textContent || 0);
    const rows = kpiTodoRows(kpiTodoList().filter(x => !x.rec), 1).length; return { menu: m, docs: n('docs'), my: n('my'), rows }; };
  window.LONG = n => { const f = q('.gx-fail .kg-fl'), r = f.querySelector('.kg-fr'), X = [['แผลใหม่ในหอ', '🩹 แผลกดทับ (HAPI) · เป้า 0 ราย', '2 ราย'], ['Braden ≤16 ไม่เกิดแผล', '🩹 แผลกดทับ (HAPI) · เป้า 100%', '90.5%'], ['คัดกรองภาวะกลืนลำบากก่อนให้อาหารหรือน้ำทางปาก', '🧠 Stroke HA · เป้า ≥ 100%', '33.3%'], ['ALOS (วัน)', '🧠 Stroke HA · เป้า ≤ 4 วัน', '6.5'], ['ส่งต่อ COC', '🧠 Stroke HA · เป้า ≥ 100%', '33.3%'], ['ตรวจสอบเวชระเบียนครบถ้วนตามเกณฑ์', '📋 MR Audit ไตรมาส 1 · เป้า 85%', '80.25%']];
    const C = [...Array(n)].map((_, i) => { const c = r.cloneNode(true), x = X[i % 6]; c.querySelector('b').textContent = x[0]; c.querySelector('small').textContent = x[1]; c.querySelector('em').textContent = x[2]; return c; }); f.replaceChildren(...C); const B = q('.gx-fail'); if (B.classList.contains('few') || n > 6) B.classList.toggle('few', n <= 6); B.style.setProperty('--gx-fr', Math.min(3, Math.ceil(n / 2))); };
  window.ROWOK = n => { const f = q('.gx-fail .kg-fl'), L = [], b = q('.gx-fail').getBoundingClientRect(); if (n <= 6 && f.scrollHeight > f.clientHeight + 1) L.push('scroll ' + f.scrollHeight + '/' + f.clientHeight);
    [...f.children].forEach((r, i, A) => { const z = r.getBoundingClientRect(); for (const e of r.querySelectorAll('b,small,em')) { const t = e.getBoundingClientRect(); if (t.top < z.top - .5 || t.bottom > z.bottom + .5 || t.right > z.right + .5) L.push('text outside ' + e.textContent.slice(0, 20)); } if (n <= 6 && z.bottom > b.bottom + .5) L.push('row outside the box'); A.slice(i + 1).forEach(o => { const y = o.getBoundingClientRect(); if (y.left < z.right - 1 && z.left < y.right - 1 && y.top < z.bottom - 1 && z.top < y.bottom - 1) L.push('rows overlap'); }); }); return [...new Set(L)]; }; }"""
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'S963_FAIL {n} expected {exp}')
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
        if not ev("() => !!window.gx"): print('S963_FAIL not in this build'); fails.append('T0'); break
        ev(SETUP, ['head', False, {}]); ev(DATA); ev("() => switchTab('kpi')"); pg.wait_for_timeout(300); ev(HELP, ['pi', 'dm', 'sepsis']); ev(JS); ev(MORE); shot = lambda n: a.shots and (pg.wait_for_timeout(300), pg.screenshot(path=os.path.join(a.shots, n + '.png')))
        two = [['_stroke', '2569-12', 'waiting'], ['_stemi', '2569-11', 'waiting'], ['pi', '2569-10', 'waiting']]; back = [['pi', '2569-12', 'rejected'], ['pi', '2569-11', 'rejected'], ['dm', '2569-12', 'approved', True]]
        for who, L in (('head', two), ('head', two + back), ('owner', back), ('owner', two)):
            x = ev("([w, l]) => TABS(w, l)", [who, L]); print(x); C(f'{E}T1 {who} {len(L)}', [x['menu'] == x['docs'] + x['my'], x['docs'] == x['rows'], x['docs'] >= (3 if who == 'head' or L is back else 0)], [True, True, True])
        shot(f'{eng}_tabs')
        x = ev("l => TABS('admin', l)", [two[0]]); C(E + 'T1 admin, this month', [x['menu'], x['docs']], [0, 1])
        ev("() => { kpiP1State.submissions = []; kpiYm = kpiNowYm(); }")
        for who in ('head', 'admin'):
            ev("w => AS(w)", who)
            for w, h in ((1200, 800), (1366, 700), (1440, 900), (1499, 800), (1500, 800), (1536, 787), (1600, 900), (1920, 1080)):
                if who == 'admin' and w not in (1200, 1366, 1536): continue   # same page as the head nurse
                pg.set_viewport_size({'width': w, 'height': h}); pg.wait_for_timeout(400); ev("SHOW")
                for n in (1, 6, 13): ev("n => LONG(n)", n); pg.wait_for_timeout(120); C(f'{E}T2 {who} {w} rows {n}', ev("n => ROWOK(n)", n), []); n > 1 and w == 1536 and shot(f'{eng}_{who}_{w}_{n}')
        for w, h in ((390, 844), (1366, 768)):
            pg.set_viewport_size({'width': w, 'height': h}); ev("() => { AS('head'); if (typeof kpiForm === 'function') kpiForm(''); else { kpiView = 'reg'; renderKpi().then(() => document.querySelector('#kpiWrap [data-k=add]').click()); } }"); pg.wait_for_selector('#kfBr', state='attached', timeout=8000); pg.wait_for_timeout(500)
            C(f'{E}T3 {w}', ev("""() => { const i = document.getElementById('kfBr'); for (let d = i.closest('details'); d; d = d.parentElement.closest('details')) d.open = true; document.getElementById('kfPi').hidden = false; i.value = '14'; i.dispatchEvent(new Event('input', { bubbles: true })); const b = document.querySelector('#kfCrit .kc-br'); if (!b) return 'no label'; b.scrollIntoView({ block: 'center' }); const r = b.getBoundingClientRect(), z = document.getElementById('kfCrit').getBoundingClientRect(), s = getComputedStyle(b); return [s.display, r.width < z.width * .6, r.height < 2.2 * parseFloat(s.fontSize)]; }"""), ['inline-block', True, True]); shot(f'{eng}_form_{w}'); ev("() => Swal.close()"); pg.wait_for_timeout(300)
        t = open(path, encoding='utf-8').read(); C(E + 'T4', ['แสดงเป็น P ทุกที่' in t, 'ป่วย (แสดงเป็น ป ทุกที่)' in t, 'เปลี่ยนเป็น P หรือ X' in t, 'ป่วย P —' in t], [False, True, False, False])
        C(E + 'errors', errs, []); br.close()
if fails: raise SystemExit('FAILED: ' + ', '.join(fails))
print('ALL SMALL-963 CASES PASSED')
