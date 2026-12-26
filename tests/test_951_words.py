#!/usr/bin/env python3
# .951 words that puzzled the four roles · Reviewer fixture (fake patients, nothing leaves the page)
# W1 the medical record table says what "ข้อ 1-9" and the scores mean, fits the phone   W2 the heading of somebody else's document says so; the responsible nurse, head and admin keep theirs   W3 the tab of an admin who only looks is "ดูแบบฟอร์ม", a responsible admin / head / nurse keep "แบบฟอร์มกรอก"
# W4 the eye and PDF buttons do not promise an Excel file, the Excel button still names it   W5 Hcode says it is the 5-digit hospital code and warns gently when it is not; who only looks sees no fill-in buttons
# Pass = "ALL KPI-951 CASES PASSED"
import argparse, os, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
rd = lambda f, n: re.search(n + r' = r"""(.*?)"""', open(os.path.join(here, f), encoding='utf-8').read(), re.S).group(1)
SETUP, DATA, HELP = rd('test_915_kpi_link.py', 'SETUP'), rd('test_949_rights.py', 'DATA'), rd('test_950_admin_view.py', 'HELP')
LIB = {k: open('/tmp/' + k, encoding='utf-8').read() for k in ('sweetalert2.all.min.js', 'jszip.min.js', 'html2canvas.min.js', 'jspdf.umd.min.js')}
OPEN = r"""() => { window.FORM = async (r, tab, nid) => { AS(r, nid); kpiView = 'docs'; kpiGv = '_ind_docs'; kpiP1State.docSub = 'forms'; kpiDocTab = tab; await renderKpi(); await W(40); return document.querySelector('.kdoc-page'); }; }"""
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'K951_FAIL {n} expected {exp}')
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '
        cx = br.new_context(viewport={'width': 1366, 'height': 844}, timezone_id='Asia/Bangkok'); pg = cx.new_page(); pg.clock.install(time='2026-12-25T10:00:00+07:00'); errs = []; pg.on('pageerror', lambda e: errs.append(str(e)))
        def route(r):
            u = r.request.url
            for k, v in LIB.items():
                if k in u: return r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=v)
            r.continue_() if u.startswith(('file:', 'data:', 'blob:')) else r.abort()
        pg.route('**/*', route); pg.goto('file://' + path); pg.wait_for_timeout(1500); ev = pg.evaluate
        if not ev("() => typeof kpiCanEditDoc === 'function' && typeof kpiDocFilePillHTML === 'function'"): print('K951_FAIL not in this build'); fails.append('W0'); break
        ev(SETUP, ['head', False, {}]); ev(DATA); ev(HELP); ev(OPEN); ev("() => switchTab('kpi')"); pg.wait_for_timeout(300)
        for w in (390, 1366):
            pg.set_viewport_size({'width': w, 'height': 844})
            # W1, W5
            C(E + f'W1 {w}', ev("""async () => { const g = await FORM('head', 'mr'), k = g.querySelector('#mrKey'); if (!k) return 'no key'; const t = k.textContent, T = g.querySelector('.kdoc-mrt'), r = k.getBoundingClientRect(), vis = k.querySelector('.m-only').getClientRects().length > 0;
              return [['ข้อ 1–9 = เกณฑ์ข้อที่ 1–9 ของแต่ละหมวด', '1 = ผ่าน', 'ระหว่าง 0–1', '0 = ไม่ได้คะแนน', 'NA = ไม่ประเมิน', '– = ยังไม่ได้ลง'].map(x => t.includes(x)), r.bottom <= T.getBoundingClientRect().top + 1, r.left >= 0 && r.right <= innerWidth, vis, parseFloat(getComputedStyle(k).fontSize) >= 13, T.querySelectorAll('thead th[title]').length, document.documentElement.scrollWidth <= innerWidth + 1]; }"""),
              [[True] * 6, True, True, w == 390, True, 9, True])
            C(E + f'W5 {w}', ev("async () => { const g = await FORM('head', 'mr'), i = g.querySelector('#mrHcode'); return [i.closest('label').textContent.includes('รหัสโรงพยาบาล 5 หลัก'), i.getBoundingClientRect().right <= innerWidth, i.scrollWidth <= i.clientWidth + 1]; }"), [True, True, True])
        C(E + 'W5 warning', ev("async () => { const g = await FORM('head', 'mr'), i = g.querySelector('#mrHcode'), w = document.getElementById('mrHcodeW'), o = []; for (const v of ['1082', '10823', 'ABCDE', '']) { i.value = v; i.dispatchEvent(new Event('input', { bubbles: true })); o.push(w.getClientRects().length > 0); } return [o, w.textContent.includes('5 หลัก')]; }"), [[True, False, True, False], True])
        C(E + 'W3 view only', ev("async () => { const f = async (r, n) => { const g = await FORM(r, 'mr', n), v = [...g.querySelectorAll('button')].filter(b => b.getClientRects().length && /ไม่พบปัญหา/.test(b.textContent)).length; return [v > 0, [...g.querySelectorAll('.kdoc-mrt th')].some(t => t.getClientRects().length && t.textContent.includes('ทั้งแถว'))]; }; return [await f('admin'), await f('head')]; }"), [[False, False], [True, True]])
        # W1: the note tells the truth about the figures
        C(E + 'W1 figures', ev("() => [kpiMrCalcRow({ na: '', c: ['1', '1', 'NA'] }, 9), kpiMrCalcRow({ na: '', c: ['1', '0'] }, 9), kpiMrCalcRow({ na: 'NA', c: ['1'] }, 9), KPI_MR_SCORE_OPTS.filter(x => x > '0' && x < '1').every(x => +x >= 0.5 && +x <= 0.95)]"), [100, 50, None, True])
        # W2
        H = "async ([r, tab, n]) => { const g = await FORM(r, tab, n === 'own' ? __n[0] : n === 'other' ? OT : undefined); return [g.querySelector('.kdoc-top h3').textContent, g.querySelector('.kdoc-top small').textContent.includes('กรอก →')]; }"
        NO, RO, ED, LK = ['🔒 เอกสารของผู้รับผิดชอบคนอื่น', False], ['👁️ ดูแบบฟอร์มเอกสาร', False], ['📝 กรอกแบบฟอร์มเอกสาร', True], ['🔗 ลิงก์เอกสาร', False]
        for r, tab, n, x in [('nurse', 'sepsis', 'other', NO), ('nurse', 'mr', 'own', NO), ('nurse', 'ic', 'own', NO), ('nurse', 'sepsis', 'own', ED), ('nurse', 'dm', 'own', ED), ('nurse', 'links', 'own', LK), ('admin', 'mr', '', RO), ('admin', 'dm', 'own', ED), ('head', 'mr', '', ED)]: C(E + f'W2 {r} {tab} {n}', ev(H, [r, tab, n]), x)
        S = "async n => (await FORM('nurse', 'mr', n ? __n[0] : OT)).querySelector('.kdoc-top small').textContent"
        C(E + 'W2 own documents', [ev(S, 1).endswith('เลือกเอกสารของคุณจากรายการ'), ev(S, 0).endswith('ตอนนี้คุณยังไม่มีเอกสารที่ต้องกรอก')], [True, True])
        # W3
        T = "async ([r, n]) => (await FORM(r, 'mr', n ? __n[0] : undefined)).querySelector('.kp1-subtab[data-v=forms]').textContent"
        for r, n, x in [('admin', 0, '📑 ดูแบบฟอร์ม'), ('admin', 1, '📑 แบบฟอร์มกรอก'), ('head', 0, '📑 แบบฟอร์มกรอก'), ('nurse', 1, '📑 แบบฟอร์มกรอก')]: C(E + f'W3 {r} {n}', ev(T, [r, n]), x)
        # W4
        C(E + 'W4', ev("""async () => { const bad = []; let n = 0; for (const t of ['mr', 'ic', 'no', 'stat', 'pc', 'dm', 'phlebitis']) { const g = await FORM('head', t); for (const b of g.querySelectorAll('.kdoc-fbtn')) { n++; const m = b.dataset.m, xl = /\\.(xlsx?|docx?)$/i.test(b.title); if (b.title !== b.getAttribute('aria-label') || (m === 'prev' && (xl || !b.title.startsWith('ดูตัวอย่าง (PDF): '))) || (m === 'pdf' && xl) || (m === 'xls' && !xl)) bad.push(t + ' ' + b.title); } } return [n >= 20, bad]; }"""), [True, []])
        C(E + 'W3 empty finding', ev("async () => { const f = async r => { const g = await FORM(r, 'mr'), v = [...g.querySelectorAll('.kdoc-fin')]; return [v.length, v.every(x => x.placeholder.includes('กดปุ่ม')), v.every(x => x.placeholder === 'ยังไม่ได้ลง')]; }; return [await f('admin'), await f('head')]; }"), [[9, False, True], [9, True, False]])
        pg.set_viewport_size({'width': 390, 'height': 844})
        C(E + 'W2 links on the phone', ev("async () => { const g = await FORM('nurse', 'links', __n[0]); return [...g.querySelectorAll('h3,h4')].filter(h => h.getClientRects().length).map(h => h.textContent.startsWith('🔗 ลิงก์เอกสาร')); }"), [True])
        C(E + 'errors', errs, []); br.close()
if fails: raise SystemExit('FAILED: ' + ', '.join(fails))
print('ALL KPI-951 CASES PASSED')
