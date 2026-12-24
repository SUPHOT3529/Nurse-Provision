#!/usr/bin/env python3
# .933 file icons in the document status card of the KPI overview · Reviewer fixture (fake file rows)
# I1 admin and head get 12 documents, one file = direct link to that file, several = picker, none = not clickable   I2 the month being viewed decides the monthly file, PDF copies and other links are left out   I3 a document owner only gets own documents, a case nurse none   I4 the list read from the database appears without leaving the page   I6 ward Excel: only admin and head, same numbers as the overview card, 12 documents, future months blank, no patient data, not written when the status cannot be read, link once it is in Drive   I5 fits 320-1366 px, every icon at least 44 px high, no name cut
# Pass = "ALL KPI-933 CASES PASSED"
import argparse, os, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
LIB = {k: open('/tmp/' + k, encoding='utf-8').read() for k in ('sweetalert2.all.min.js', 'jszip.min.js', 'html2canvas.min.js', 'jspdf.umd.min.js')}
rd = lambda f, n: re.search(n + r' = r"""(.*?)"""', open(os.path.join(here, f), encoding='utf-8').read(), re.S).group(1)
SETUP, DATA = rd('test_915_kpi_link.py', 'SETUP'), rd('test_928_admin_roles.py', 'DATA')
ROWS = r"""() => { const f = (p, n, u) => ({ perm_key: p, filename: n, drive_url: u || 'https://docs.google.com/spreadsheets/d/' + encodeURIComponent(n), updated_at: '2027-01-19T02:00:00Z' });
  window.__rows = [f('stat', 'สถิติปี70.xlsx'), f('stat', 'สถิติปี70.pdf'), f('pi', 'KPI_แผลกดทับ_ธันวาคม_2569.xlsx'), f('pi', 'KPI_แผลกดทับ_มกราคม_2570.xlsx'), f('no', 'FALLING70.xlsx'), f('no', 'MED error.xlsx'), f('dm', 'DM_ปีงบ2570.xlsx'), f('sepsis', 'Sepsis_Form_มกราคม_2570.docx'), f('mr', 'ตรวจสอบเวชระเบียน_Q1.pdf'), f('risk', 'bad.xlsx', 'https://evil.example/x')];
  const q = { select: () => q, eq: () => q, is: () => q, in: () => q, gte: () => q, lte: () => q, lt: () => q, order: () => ({ range: async () => ({ data: [], error: null, count: 0 }), then: r => { window.__reads = (window.__reads || 0) + 1; r({ data: window.__rows, error: null }); } }) }; window.__client = { from: () => q, functions: null }; }"""
GO = "async ([r, k]) => { currentLocalUser = { id: r, role: r, username: r, active: true, nurseId: k ? __p[k] : null }; currentOrgOwnerId = 'o1'; supabaseClient = __client; Object.assign(kpiFsM, { at: 0, rows: [], cat: '', org: '', busy: false }); switchTab('kpi'); kpiYm = { yBE: 2570, m: 1 }; kpiView = 'dash'; kpiGv = 'all'; await renderKpi(); }"
GET = "() => [...document.querySelectorAll('.kp1-fl > *')].map(e => e.innerText.trim().split('\\n').pop() + ':' + ({ A: decodeURIComponent(e.href || '').split('/').pop(), BUTTON: '?', SPAN: '-' })[e.tagName])"
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'I933_FAIL {n} expected {exp}')
FULL = ['สถิติ:สถิติปี70.xlsx', 'HAPI:KPI_แผลกดทับ_มกราคม_2570.xlsx', 'Stroke:-', 'STEMI:-', 'Sepsis:Sepsis_Form_มกราคม_2570.docx', 'DM:DM_ปีงบ2570.xlsx', 'Palliative:-', 'Phlebitis:-', 'เวชระเบียน:-', 'IC / HAI:-', 'Outcome:?', 'ความเสี่ยง:-']
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '; cx = br.new_context(viewport={'width': 390, 'height': 844}, timezone_id='Asia/Bangkok'); pg = cx.new_page(); pg.clock.install(time='2027-01-20T10:00:00+07:00'); errs = []; pg.on('pageerror', lambda e: errs.append(str(e)))
        def route(r):
            u = r.request.url
            for k, v in LIB.items():
                if k in u: return r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=v)
            r.continue_() if u.startswith(('file:', 'data:', 'blob:')) else r.abort()
        pg.route('**/*', route); pg.goto('file://' + path); pg.wait_for_timeout(1500)
        if not pg.evaluate("() => typeof kpiFsIconsHTML === 'function'"): print('I933_FAIL no .933 functions in this build'); fails.append('I0'); break
        pg.evaluate(SETUP, ['admin', False, {}]); pg.evaluate(DATA); pg.evaluate(ROWS)
        for r, k, exp in (('admin', None, FULL), ('head', 'H', FULL), ('nurse', 'O', [x for x in FULL if x.split(':')[0] in ('Sepsis', 'DM')]), ('nurse', 'N', [])):
            pg.evaluate("() => { __reads = 0; }"); pg.evaluate(GO, [r, k]); pg.wait_for_timeout(500); C(E + f'I1 I3 I4 {r} {k}', pg.evaluate(GET), exp)
        pg.evaluate(GO, ['admin', None]); pg.wait_for_timeout(500); pg.evaluate("() => { kpiYm = { yBE: 2569, m: 12 }; return renderKpi(); }"); pg.wait_for_timeout(300)
        C(E + 'I2 december', [x for x in pg.evaluate(GET) if x[:4] in ('HAPI', 'Seps')], ['HAPI:KPI_แผลกดทับ_ธันวาคม_2569.xlsx', 'Sepsis:-']); pg.evaluate("() => { kpiYm = { yBE: 2570, m: 1 }; return renderKpi(); }"); pg.wait_for_timeout(300)
        C(E + 'I1 link', pg.evaluate("() => { const a = document.querySelector('.kp1-fl a'); return [a.target, a.rel]; }"), ['_blank', 'noopener'])
        pg.click('.kp1-fl [data-k=p1-files]'); pg.wait_for_timeout(500); C(E + 'I1 picker', pg.evaluate("() => [...Swal.getPopup().querySelectorAll('a.kfs-f')].map(e => e.querySelector('b').innerText + '|' + e.target)"), ['FALLING70.xlsx|_blank', 'MED error.xlsx|_blank']); pg.evaluate("() => Swal.close()"); pg.wait_for_timeout(400)
        for w in (320, 390, 430, 820, 1180, 1366): pg.set_viewport_size({'width': w, 'height': 844}); pg.wait_for_timeout(300); C(E + f'I5 {w}', pg.evaluate("() => { const L = [...document.querySelectorAll('.kp1-fl > *')], B = document.querySelector('.kp1-fl').closest('.kp1-box').getBoundingClientRect(); return [L.every(e => { const r = e.getBoundingClientRect(); return r.height > 43.9 && r.left >= B.left && r.right <= B.right && r.bottom <= B.bottom && e.querySelector('b').scrollWidth <= e.querySelector('b').clientWidth + 1; }), document.documentElement.scrollWidth <= innerWidth]; }"), [True, True])
        pg.set_viewport_size({'width': 390, 'height': 844}); pg.evaluate("() => { kpiRows[2].discharge_date = '2027-01-15'; kpiP1State.subsOk = true; return renderKpi(); }"); pg.wait_for_timeout(300)
        CARD = pg.evaluate("() => { const w = [...document.querySelectorAll('.kp1-wm-num')].map(e => e.innerText), s = [...document.querySelectorAll('.kp1-sw-val')].map(e => e.innerText), [d, n] = w[3].split('/'); return [w[0], w[1], w[2], n, d, w[4], ...s]; }")
        pg.evaluate("() => { window.__f = []; kpiDeliverDoc = async (b, fn, c, n, m) => { const z = await JSZip.loadAsync(b), t = async i => { const x = new DOMParser().parseFromString(await z.file(`xl/worksheets/sheet${i}.xml`).async('string'), 'text/xml'); return [...x.querySelectorAll('row')].map(r => [...r.querySelectorAll('c')].map(e => e.textContent)); }; __f.push({ fn, m, a: await t(1), b: await t(2), font: (await z.file('xl/styles.xml').async('string')).includes('TH Sarabun New') }); }; }")
        pg.click('[data-k=p1-ward]'); pg.wait_for_timeout(700); f = pg.evaluate("() => __f[0]"); a, b = f['a'], f['b']
        C(E + 'I6 file', [f['fn'].startswith('ข้อมูลรวม_') and f['fn'].endswith('_ปีงบ2570.xlsx'), f['m'], f['font'], len(a[2]), a[2][1], a[2][4]], [True, 'drive', True, 13, 'ต.ค. 69', 'ม.ค. 70'])
        C(E + 'I6 same as the card', [r[4] for r in a if len(r) == 13 and r[4] and r[0] != 'รายการ'], CARD); C(E + 'I6 future blank', [[x for x in r[5:] if x] for r in a[3:]], [[]] * len(a[3:]))
        C(E + 'I6 documents', [len(b[3:]), [r[5] for r in b[3:] if r[0].startswith(('Sepsis', 'เบาหวาน', 'Stroke'))], b[7][1] != '–', [x for r in b[3:] for x in r[6:] if x]], [12, ['ยังไม่ส่ง', 'ตีกลับแก้', 'รอตรวจ'], True, []])
        C(E + 'I6 no patient', [x for x in ('Case c1', 'Case c2', 'c1', 'c3') if any(x in y for r in a + b for y in r)], [])
        C(E + 'I6 unread status', pg.evaluate("async () => { kpiP1State.subsOk = false; __f = []; let e = ''; try { await kpiExportWard('cap'); } catch (x) { e = x.message; } kpiP1State.subsOk = true; return [__f.length, e]; }"), [0, 'อ่านสถานะเอกสารไม่สำเร็จ'])
        pg.evaluate("() => { __rows = [...__rows, { perm_key: null, filename: kpiWardFn(2570), drive_url: 'https://docs.google.com/spreadsheets/d/ward', updated_at: '2027-01-19T02:00:00Z' }, { perm_key: null, filename: 'Service_Profile.pdf', drive_url: 'https://docs.google.com/x', updated_at: '' }]; }")
        for r, k, exp in (('admin', None, 'ward'), ('head', 'H', 'ward'), ('nurse', 'O', None)): pg.evaluate(GO, [r, k]); pg.wait_for_timeout(500); C(E + f'I6 link {r}', pg.evaluate("() => { const e = document.querySelector('.kp1-fl-x'); return e && (e.href || 'button').split('/').pop(); }"), exp)
        C(E + 'I6 nurse export', pg.evaluate("async () => { __f = []; await kpiExportWard('drive'); return __f.length; }"), 0)
        C(E + 'errors', errs, []); br.close()
if fails: raise SystemExit('FAILED: ' + ', '.join(fails))
print('ALL KPI-933 CASES PASSED')
