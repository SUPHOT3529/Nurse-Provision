#!/usr/bin/env python3
# .966 fixes found by the four-role trial of .965 · Reviewer fixture, nothing leaves the page
# F1 a document changed after approval is in "ต้องตามแก้" and opens   F2 the per-person numbers are read again as soon as a document status changes (not after 60 s), and only then
# F3 a notice never covers the buttons of an open question   F4 the version is called "ฉบับที่"   F5 register: the three fields stay readable at 1200-1920   F6 late & audit easier to read
# Pass = "ALL FIXES-966 CASES PASSED"
import argparse, os, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium'); ap.add_argument('--shots', default='')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
rd = lambda f, n: re.search(n + r' = r"""(.*?)"""', open(os.path.join(here, f), encoding='utf-8').read(), re.S).group(1)
SETUP, DATA, CASE = rd('test_915_kpi_link.py', 'SETUP'), rd('test_928_admin_roles.py', 'DATA'), rd('test_934_person.py', 'CASE')
LIB = {k: open('/tmp/' + k, encoding='utf-8').read() for k in ('sweetalert2.all.min.js', 'jszip.min.js', 'html2canvas.min.js', 'jspdf.umd.min.js')}
MORE = r"""() => { const { H, O, N } = __p, T = d => d + 'T03:00:00Z', D = 'https://drive.google.com/file/d/x/view', u = (k, st, x) => Object.assign({ perm_key: k, period_key: kpiP1Pk(k, '2570-02'), status: st, version_no: 1, snapshot_json: {}, submitted_by: O, first_submitted_at: T('2027-02-20'), submitted_at: T('2027-02-20') }, x);
  Object.assign(kpiDocOwnersMap, { ic: [N], mr: [H] }); kpiTodoPop = () => {}; kpiFbarSync = async () => {}; kpiFsRun = async () => {};
  kpiP1State.submissions.push(u('dm', 'waiting'), u('sepsis', 'rejected', { reject_reason: '<img src=x onerror="window.__x=1">ตัวหารผิด', reviewed_at: T('2027-02-21'), drive_url: D }), u('pi', 'approved', { submitted_by: N, reviewed_at: T('2027-02-21'), drive_url: D }), u('no', 'sent', { submitted_by: N, reviewed_at: T('2027-02-21'), central_sent_at: T('2027-02-22'), drive_url: D }), u('stat', 'approved', { data_changed_after_approve: true, reviewed_at: T('2027-02-21'), drive_url: D }));
  const e = (id, k, p, t, by, r) => ({ id, perm_key: k, period_key: p, event_type: t, actor_nurse: by, created_at: `2027-02-0${id}T03:00:00Z`, detail_json: r ? { reason: r, version_no: 2 } : {} }); kpiP1State.events = [e(9, 'dm', '2570-01', 'submit', O), e(8, 'pi', '2570-01', 'approve', H), e(7, 'sepsis', '2569-12', 'reject', H, '<img src=x onerror="window.__x=1">')];
  kpiRows[0].pt_name = '<img src=x onerror="window.__x=1">'; Object.assign(kpiRows[2], { discharge_date: '2027-02-01', discharge_logged_at: null });
  kpiAlLoad = () => {}; const v = (nid, k, n, c) => ({ nid, by: '', k, n, case: c, at: T('2027-02-25'), last: T('2027-02-25') }); kpiAl.org = currentOrgOwnerId; kpiAl.err = ''; kpiAl.L = [v(O, 'case', 2, 'c1'), v(O, 'xls', 1, null), v(N, 'case', 1, 'c3')];
  window.G = d => { const s = kpiP1SubFor(d.key, kpiP1Pk(d.key, kpiP1PeriodKey())); return !s ? 'dr' : s.data_changed_after_approve ? 'chg' : { waiting: 'wait', rejected: 'rej', approved: 'ok', sent: 'sent' }[s.status]; }; window.$$ = q => [...document.querySelectorAll('#kpiWrap ' + q)];
  window.GO = async (r, k, sub, y, m) => { currentLocalUser = { id: r, role: r, username: r, active: true, nurseId: k ? __p[k] : null }; kpiYm = { yBE: y || 2570, m: m || 2 }; kpiView = 'docs'; kpiGv = '_ind_docs'; kpiP1State.docSub = sub; await renderKpi(); }; }"""
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'T966_FAIL {n} expected {exp}')
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '
        cx = br.new_context(viewport={'width': 1366, 'height': 768}, timezone_id='Asia/Bangkok'); pg = cx.new_page(); pg.clock.install(time='2027-02-25T10:00:00+07:00'); errs = []; pg.on('pageerror', lambda e: errs.append(str(e)))
        def route(r):
            u = r.request.url
            for k, v in LIB.items():
                if k in u: return r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=v)
            r.continue_() if u.startswith(('file:', 'data:', 'blob:')) else r.abort()
        pg.route('**/*', route); pg.goto('file://' + path); pg.wait_for_timeout(1500); ev = pg.evaluate; W = lambda t=350: pg.wait_for_timeout(t)
        if not ev("() => !!(window.gx || document.getElementById('gxKpi')) && [...document.scripts].some(s => s.textContent.includes('function stPage()'))"): print('T966_FAIL not in this build'); fails.append('T0'); break
        ev(SETUP, ['head', False, {}]); ev(DATA); ev(CASE); ev(MORE); ev("() => switchTab('kpi')"); W()
        go = lambda *x: (ev("x => GO(...x)", list(x)), W(500))
        go('head', 'H', 'errors')
        C(E + 'F1', ev("() => { const c = kpiP1State.submissions.filter(s => s.data_changed_after_approve), f = $$('.g5-f.v-chg'); return [c.length > 0, f.length === c.length, f.every(b => /ต้องส่งใหม่/.test(b.textContent)), f[0] && f[0].dataset.v === c[0].perm_key]; }"), [True] * 4)
        ev("() => $$('.g5-f.v-chg')[0]?.click()"); W(600); C(E + 'F1 opens', ev("() => { const s = kpiP1State.submissions.find(s => s.data_changed_after_approve); return [kpiP1State.docSub, $$('.gx-di .gx-on').map(e => e.dataset.doc)[0] === s.perm_key]; }"), ['hub', True])
        go('head', 'H', 'errors'); ev("() => { window.__n = 0; const f = kpiPfFetch; kpiPfFetch = x => { __n++; return f(x); }; }"); ev("() => renderKpi()"); W(); ev("() => renderKpi()"); W(); C(E + 'F2 nothing changed', ev("() => __n"), 0)
        n0 = ev("() => +$$('.g5-ti[data-v=err] b')[0].textContent"); ev("() => { const s = kpiP1State.submissions.find(s => s.status === 'waiting'); Object.assign(s, { status: 'rejected', reject_reason: 'x' }); __ev.push({ id: 98, perm_key: s.perm_key, period_key: s.period_key, event_type: 'submit', actor_nurse: __p.O, detail_json: {}, created_at: '2027-02-20T03:00:00Z' }, { id: 99, perm_key: s.perm_key, period_key: s.period_key, event_type: 'reject', actor_nurse: __p.H, detail_json: { reason: 'x' }, created_at: '2027-02-24T03:00:00Z' }); renderKpi(); }"); W(700)
        C(E + 'F2 returned now', [ev("() => __n"), ev("() => +$$('.g5-ti[data-v=err] b')[0].textContent") > n0], [1, True])
        ev("() => { kpiP1State.events = [{ id: 1, perm_key: 'sepsis', period_key: '2570-01', event_type: 'reject', created_at: '2027-02-01T03:00:00Z', detail_json: { version_no: 2, reason: 'y' } }]; }"); go('head', 'H', 'errors'); ev("() => $$('[data-gx=lt][data-v=ev]')[0].click()"); W(); C(E + 'F4', ev("() => [/ฉบับที่ 2/.test($$('.g5-ev')[0].textContent), /ส่งครั้งที่/.test($$('.g5-ev')[0].textContent)]"), [True, False])
        for w, hh in ((320, 640), (390, 844), (1366, 768)):
            pg.set_viewport_size({'width': w, 'height': hh}); ev("() => { Swal.fire({ icon: 'warning', title: 'ยังลงไม่ครบ 1 ราย', html: 'x<br>x', showCancelButton: true, showDenyButton: true, confirmButtonText: 'ไปดูรายการที่ค้าง', denyButtonText: 'ส่งตรวจเลย', cancelButtonText: 'ยกเลิก' }); uiToast('📌 มีงาน KPI ใหม่ 8 รายการ · ตีกลับแก้ ตรวจสอบเวชระเบียน', 6000); }"); W(900)
            C(E + f'F3 {w}', ev("() => { const t = document.querySelector('.ui-toast').getBoundingClientRect(), B = [...document.querySelectorAll('.swal2-actions button')].filter(b => b.offsetWidth); return [B.length, t.height > 0 && t.top >= 0, B.every(b => { const r = b.getBoundingClientRect(); return r.bottom <= t.top || r.top >= t.bottom || r.right <= t.left || r.left >= t.right; })]; }"), [3, True, True])
            ev("() => Swal.close()"); W(500)
        ev("() => { kpiView = 'reg'; renderKpi(); }"); W(600)
        for w in (1200, 1280, 1366, 1440, 1536, 1600, 1920):
            pg.set_viewport_size({'width': w, 'height': 768}); W(250); C(E + f'F5 {w}', ev("() => { const f = $$('.gx-rbar .kpi-tool > select, .gx-rbar .kpi-tool > input'); return [f.length, f.every(e => e.offsetWidth >= 128), document.documentElement.scrollWidth <= innerWidth]; }"), [3, True, True])
        # F6 easier to read (owner 31 Dec): what "on time" counts · follow-up list before the people on phones · month names in the cells on phones
        ev(DATA); ev(CASE); ev(MORE); go('head', 'H', 'errors'); C(E + 'F6 counts', ev("() => { const t = $$('.g5-ti .cn')[0].textContent; return [t.includes('ลงจำหน่าย'), t.includes('ม.ค. 70')]; }"), [True, True])
        ev("() => { gx.lt = 'fix'; Object.assign(kpiRows[0], { discharge_date: '2026-12-05', discharge_logged_at: '2026-12-25T03:00:00Z' }); Object.assign(kpiRows[1], { discharge_date: '2027-01-05', discharge_logged_at: '2027-01-25T03:00:00Z' }); }"); go('head', 'H', 'errors')
        C(E + 'F6 late before counting', ev("() => [kpiRows[0], kpiRows[1]].map(r => { const b = $$('.g5-f.v-wait').find(e => e.dataset.id === String(r.id)); return b ? /ไม่นับว่าช้าในสถิติ/.test(b.textContent) : null; })"), [True, False])
        for w, hh in ((320, 640), (390, 844), (760, 900), (1366, 768)):
            pg.set_viewport_size({'width': w, 'height': hh}); W(300); C(E + f'F6 {w}', ev("() => { const S = [...$$('.g5-2 > section')].map(s => s.getBoundingClientRect()), I = [...$$('.g5-p')[0].querySelectorAll('.g5-mo > i')], t = i => getComputedStyle(i, '::before').content.replace(/\"/g, ''); return [S[1].top < S[0].top, I.length, I.map(t).join() === [10, 11, 12, 1, 2, 3, 4, 5, 6, 7, 8, 9].map(m => THAI_MONTHS_SHORT_DOT[m - 1]).join(), I.every(i => i.scrollWidth <= i.clientWidth + 1), document.documentElement.scrollWidth <= innerWidth]; }"), [w <= 760, 12, w <= 760, True, True])
        C(E + 'errors', errs, []); br.close()
if fails: raise SystemExit('FAILED: ' + ', '.join(fails))
print('ALL FIXES-966 CASES PASSED')
