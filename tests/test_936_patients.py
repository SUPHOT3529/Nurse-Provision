#!/usr/bin/env python3
# .936 every account sees every patient (read-only unless it is their case), identity unreadable outside the program, access log, KPI manual, popups · Reviewer fixture (fake patients)
# P1 list read through pi_read, older database still works   P2 nurse: own cases first, others read-only, only own cases counted as work   P3 live sync and saves never show cipher text   P4 opening a case is noted once   P5 access log for head and admin only, text escaped
# P6 KPI manual opens inside the program and closes with Esc, a missing file is explained   P7 phone popups are bottom sheets unless there is something to type, swipe down closes, nothing cut off 320-430, delete is red   P8 tablet register = cards, no overflow
# Pass = "ALL KPI-936 CASES PASSED"
import argparse, json, os, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
LIB = {k: open('/tmp/' + k, encoding='utf-8').read() for k in ('sweetalert2.all.min.js', 'jszip.min.js', 'html2canvas.min.js', 'jspdf.umd.min.js')}
rd = lambda f, n: re.search(n + r' = r"""(.*?)"""', open(os.path.join(here, f), encoding='utf-8').read(), re.S).group(1)
SETUP, DATA = rd('test_915_kpi_link.py', 'SETUP'), rd('test_928_admin_roles.py', 'DATA')
MOCK = r"""old => { const { N, O } = __p, T = kpiToday(), A = +T.slice(8) > 20 ? T.slice(0, 8) + '20' : T, c = (id, nid) => ({ id, an: 'AN' + id, hn: 'HN' + id, pt_name: 'ผู้ป่วย ' + id, nurse_id: nid, admit_date: A, discharge_date: null, diseases: [], hapi: {}, new_status: 'ติดตามอยู่' });
  window.__db = [c('a1', O), c('a2', N), c('a3', O)]; window.__calls = []; window.__enc = r => Object.assign({}, r, { an: 'enc1:x' + r.id, hn: 'enc1:y', pt_name: 'enc1:z', an_h: 'h' }); kpiSeeAll = false; kpiRows = null; kpiP1SyncCloud = async () => {}; kpiDocOwnersLoad = async () => {}; kpiTodoPop = () => {};
  const res = d => { const o = { then: (f, g) => Promise.resolve({ data: d, error: null, count: d.length }).then(f, g) }; ['select', 'eq', 'or', 'is', 'in', 'gte', 'lte', 'lt', 'neq', 'order', 'limit', 'range'].forEach(k => { o[k] = () => o; }); o.single = async () => ({ data: d[0], error: null }); o.maybeSingle = async () => ({ data: null, error: null }); return o; };
  supabaseClient = { from: t => { const o = res(t === 'pi_records' ? (old ? __db.filter(r => r.nurse_id === kpiMe()) : __db.map(__enc)) : []); if (t === 'pi_records') o.update = p => { __calls.push(['update', p]); return { eq: (k, id) => ({ select: () => ({ single: async () => ({ data: __enc(Object.assign({}, __db.find(r => r.id === id), p)), error: null }) }) }) }; }; return o; },
    rpc: (n, p) => { __calls.push([n, p]); if (n === 'pi_read') { if (old) { const o = { order: () => o, range: async () => ({ data: null, error: { code: 'PGRST202', message: 'x' } }) }; return o; } return res(__db.filter(r => (!p.p_ids || p.p_ids.includes(r.id)) && (!p.p_mine || r.nurse_id === kpiMe())).map(r => Object.assign({}, r))); }
      if (n === 'pi_access_logs') return Promise.resolve({ data: [{ at: T + 'T03:00:00Z', last: T + 'T03:20:00Z', n: 3, nid: N, by: 'x', k: 'case', case: 'a1' }, { at: T + 'T02:00:00Z', last: T + 'T02:00:00Z', n: 1, nid: null, by: '<img src=x onerror=__x=1>', k: 'xls', case: null }], error: null }); return Promise.resolve({ data: null, error: null }); } }; }"""
LOGIN = "async ([r, k, v, s]) => { currentLocalUser = { id: r, role: r, username: r, active: true, nurseId: k ? __p[k] : null }; for (const i in kpiSeen) delete kpiSeen[i]; switchTab('kpi'); await kpiLoad(true); kpiYm = kpiNowYm(); kpiView = v; if (s) kpiP1State.docSub = s; await renderKpi(); }"
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'P936_FAIL {n} expected {exp}')
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '; cx = br.new_context(viewport={'width': 390, 'height': 844}, has_touch=True, timezone_id='Asia/Bangkok'); pg = cx.new_page(); errs = []; pg.on('pageerror', lambda e: errs.append(str(e))); man = {'ok': True}
        def route(r):
            u = r.request.url
            for k, v in LIB.items():
                if k in u: return r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=v)
            if u.startswith('https://kpi.test/'):
                if u.endswith('/index.html'): return r.fulfill(status=200, content_type='text/html; charset=utf-8', path=path)
                if 'kpi-manual.html' in u and man['ok']: return r.fulfill(status=200, content_type='text/html; charset=utf-8', body='<!DOCTYPE html><p id="c2-0">manual</p>')
                return r.fulfill(status=404, body='')
            r.continue_() if u.startswith(('data:', 'blob:')) else r.abort()
        pg.route('**/*', route); pg.goto('https://kpi.test/index.html'); pg.wait_for_timeout(1500)
        if not pg.evaluate("() => typeof kpiPiRead === 'function'"): print('P936_FAIL no .936 functions in this build'); fails.append('P0'); break
        pg.evaluate("() => { window.__load = kpiLoad; }"); pg.evaluate(SETUP, ['head', False, {}]); pg.evaluate(DATA); pg.evaluate("() => { kpiLoad = __load; }")
        pg.evaluate(MOCK, True); pg.evaluate(LOGIN, ['nurse', 'N', 'reg', None]); C(E + 'P1 older database', pg.evaluate("() => [kpiRows.map(r => r.pt_name), kpiSeeAll]"), [['ผู้ป่วย a2'], False])
        pg.evaluate(MOCK, False); pg.evaluate(LOGIN, ['nurse', 'N', 'reg', None]); pg.wait_for_timeout(300)
        C(E + 'P1 P2 rows', pg.evaluate("() => [kpiRows.length, kpiSeeAll, kpiRegRows().map(r => [r.id, kpiIsReadOnlyCase(r)])]"), [3, True, [['a2', False], ['a1', True], ['a3', True]]])
        C(E + 'P2 work counted', pg.evaluate("() => (document.getElementById('kpiWrap').innerText.match(/ค้างประเมินเดือนนี้ (\\d+)/) || [])[1]"), '1')
        C(E + 'P2 shown, not editable', pg.evaluate("() => { const t = document.getElementById('kpiWrap').innerText; return [/ผู้ป่วย a1/.test(t), /HNa1/.test(t), /ANa1/.test(t), [...document.querySelectorAll('#kpiWrap .kpi-cards [data-k=del]')].length]; }"), [True, True, True, pg.evaluate("() => document.querySelectorAll('#kpiWrap .kpi-cards [data-k=del][data-id=a2]').length")])
        C(E + 'P2 forced edit refused', pg.evaluate("async () => { __calls.length = 0; const f = Swal.fire; let t = ''; Swal.fire = async o => { t = o.title || ''; return {}; }; await kpiDeletePatient('a1'); Swal.fire = f; return [t, __calls.filter(x => x[0] !== 'pi_log_case').length]; }"), ['ไม่มีสิทธิ์ลบผู้ป่วยรายนี้', 0])
        C(E + 'P3 live sync', pg.evaluate("async () => { __db[0].pt_name = 'ผู้ป่วย ใหม่'; __db.push(Object.assign({}, __db[2], { id: 'a4', an: 'ANa4', pt_name: 'ผู้ป่วย a4' })); kpiRtQ = [{ eventType: 'UPDATE', new: __enc(__db[0]) }, { eventType: 'INSERT', new: __enc(__db[3]) }]; kpiRtApply(); const t0 = kpiRows.map(r => r.pt_name); await new Promise(r => setTimeout(r, 300)); return [t0, kpiRows.map(r => r.pt_name).sort(), /enc1:/.test(document.body.innerText)]; }"), [['ผู้ป่วย a1', 'ผู้ป่วย a2', 'ผู้ป่วย a3'], ['ผู้ป่วย a2', 'ผู้ป่วย a3', 'ผู้ป่วย a4', 'ผู้ป่วย ใหม่'], False])
        C(E + 'P3 saved row', pg.evaluate("() => { const r = kpiRows.find(x => x.id === 'a2'), n = kpiPlain(__enc(Object.assign({}, r, { note: 'n' })), r); return [n.pt_name, n.an, n.hn, n.note, kpiPlain(Object.assign({}, r, { pt_name: 'ตรง' }), r).pt_name]; }"), ['ผู้ป่วย a2', 'ANa2', 'HNa2', 'n', 'ตรง'])
        C(E + 'P4 noted once', pg.evaluate("() => { __calls.length = 0; const r = kpiRows.find(x => x.id === 'a1'); kpiDailyDlg(r); kpiDailyDlg(r); return __calls.filter(x => x[0] === 'pi_log_case').map(x => x[1].p_id); }"), ['a1'])
        for r, k in (('admin', None), ('head', 'H')):
            pg.evaluate("() => { kpiAl.at = 0; kpiAl.L = null; kpiAl.open = ''; }"); pg.evaluate(LOGIN, [r, k, 'docs', 'errors']); pg.wait_for_timeout(500)
            pg.evaluate("() => document.querySelector('[data-gx=lt][data-v=al]').click()"); pg.wait_for_timeout(500); pg.evaluate("() => document.querySelector('[data-k=p1-al]').click()"); pg.wait_for_timeout(300)
            C(E + f'P5 {r}', pg.evaluate("() => { const b = document.getElementById('kpiAlBox'), t = b.innerText; return [b.querySelectorAll('.g5-a').length, /เปิดเคส 1/.test(t), /AN ANa1/.test(t), /Excel 1/.test(t), b.querySelectorAll('img').length, window.__x || 0]; }"), [2, True, True, True, 0, 0])
        pg.evaluate(LOGIN, ['nurse', 'N', 'docs', 'errors']); pg.wait_for_timeout(300); C(E + 'P5 nurse', pg.evaluate("() => { __calls.length = 0; const h = kpiAlHTML(); return [h, __calls.length, !!document.getElementById('kpiAlBox')]; }"), ['', 0, False])
        for r, k in (('nurse', 'N'), ('head', 'H')):
            pg.evaluate("([r, k]) => { currentLocalUser = { id: r, role: r, username: r, active: true, nurseId: __p[k] }; switchTab('help'); manGo('kpi'); }", [r, k]); pg.wait_for_timeout(300)
            C(E + f'P6 topic {r}', pg.evaluate("() => [document.querySelectorAll('#man-kpi .kman-g button').length === KPI_MAN.reduce((n, c) => n + c[1].length, 0), KPI_MAN.length, document.documentElement.scrollWidth <= innerWidth]"), [True, 7, True])
        pg.click('#man-kpi [data-ev-click-0="c2-0"]'); pg.wait_for_selector('#kpiMan iframe'); pg.wait_for_timeout(400)
        C(E + 'P6 open', [pg.evaluate("() => { const r = document.getElementById('kpiMan').getBoundingClientRect(); return [document.querySelector('#kpiMan iframe').src.endsWith('#c2-0'), innerWidth - r.width <= 16, r.height === innerHeight]; }"), pg.frames[-1].evaluate("() => document.body.innerText")], [[True, True, True], 'manual'])
        pg.keyboard.press('Escape'); C(E + 'P6 closed', pg.evaluate("() => !!document.getElementById('kpiMan')"), False)
        man['ok'] = False; pg.click('#man-kpi [data-ev-click-0="c0"]'); pg.wait_for_timeout(600); C(E + 'P6 missing', pg.evaluate("() => [Swal.getTitle().textContent, !!document.getElementById('kpiMan')]"), ['เปิดคู่มือ KPI ไม่ได้', False]); pg.evaluate("() => Swal.close()"); pg.wait_for_timeout(400)
        SHEET = "() => { const e = Swal.getPopup(), r = e.getBoundingClientRect(); return [e.classList.contains('sw-sheet'), Math.abs(innerHeight - r.bottom) < 2 && innerWidth - r.width <= 16]; }"
        pg.evaluate("() => { window.__r = null; confirmAct('ลบ?', 'x', '🗑 ลบ').then(x => { __r = x.isConfirmed; }); }"); pg.wait_for_timeout(500); pg.wait_for_function("() => { const q = Swal.getPopup(); return q && !q.getAnimations().some(a => a.playState !== 'finished'); }", timeout=5000); C(E + 'P7 confirm', [pg.evaluate(SHEET), pg.evaluate("() => getComputedStyle(Swal.getConfirmButton()).backgroundColor")], [[True, True], 'rgb(220, 38, 38)'])
        pg.evaluate("() => { const e = Swal.getPopup(), y = e.getBoundingClientRect().top + 12, t = (n, dy) => { const o = { identifier: 1, target: e, clientX: 100, clientY: y + dy }; let v; try { v = new TouchEvent(n, { bubbles: true, touches: n === 'touchend' ? [] : [new Touch(o)], changedTouches: [new Touch(o)] }); } catch (x) { v = new Event(n, { bubbles: true }); v.touches = n === 'touchend' ? [] : [o]; v.changedTouches = [o]; } e.dispatchEvent(v); }; t('touchstart', 0); t('touchmove', 60); t('touchmove', 140); t('touchend', 140); }"); pg.wait_for_timeout(600); C(E + 'P7 swipe', pg.evaluate("() => [Swal.isVisible(), __r]"), [False, False])
        pg.evaluate("() => { showError('ผิดพลาด', 'x'); }"); pg.wait_for_timeout(400); C(E + 'P7 Thai button', pg.evaluate("() => { const t = Swal.getConfirmButton().textContent; Swal.close(); return t; }"), 'ตกลง'); pg.wait_for_timeout(400); pg.evaluate("() => { confirmAct('ส่ง?', 'x', 'ส่ง'); }"); pg.wait_for_timeout(400); C(E + 'P7 not red', pg.evaluate("() => getComputedStyle(Swal.getConfirmButton()).backgroundColor"), 'rgb(8, 145, 178)'); pg.evaluate("() => Swal.close()"); pg.wait_for_timeout(300)
        pg.evaluate("() => { Swal.fire({ title: 'x', html: '<input id=\"zz\">' }); }"); pg.wait_for_timeout(400); C(E + 'P7 typing stays a dialog', pg.evaluate(SHEET)[0], False); pg.evaluate("() => Swal.close()"); pg.wait_for_timeout(300)
        for w in (320, 360, 375, 390, 402, 411, 430):
            pg.set_viewport_size({'width': w, 'height': 844}); pg.evaluate("() => docsSheet()"); pg.wait_for_timeout(450); pg.wait_for_function("() => { const q = Swal.getPopup(); return q && !q.getAnimations().some(a => a.playState !== 'finished'); }", timeout=5000)
            C(E + f'P7 documents {w}', pg.evaluate("() => { const q = Swal.getPopup(), L = [...q.querySelectorAll('.xb')].filter(e => e.offsetWidth).map(e => e.getBoundingClientRect()); return [L.length > 5, L.every(r => r.left >= 0 && r.right <= innerWidth && r.height >= 38)]; }"), [True, True]); pg.evaluate("() => Swal.close()"); pg.wait_for_timeout(300)
        for w in (820, 1024):
            pg.set_viewport_size({'width': w, 'height': 1100}); pg.evaluate(LOGIN, ['head', 'H', 'reg', None]); pg.wait_for_timeout(400)
            C(E + f'P8 {w}', pg.evaluate("() => [[...document.querySelectorAll('#kpiWrap .kpi-xw')].every(e => !e.offsetWidth), new Set([...document.querySelector('#kpiWrap .kpi-cards').children].filter(e => e.offsetWidth).map(e => Math.round(e.getBoundingClientRect().left))).size, document.documentElement.scrollWidth <= innerWidth]"), [True, 2, True])
        C(E + 'errors', errs, []); br.close()
if fails: raise SystemExit('FAILED: ' + ', '.join(fails))
print('ALL KPI-936 CASES PASSED')
