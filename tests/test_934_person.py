#!/usr/bin/env python3
# .934 per-person statistics of KPI paperwork (mistakes, lateness, which months) for the head nurse · Reviewer fixture (fake people and patients)
# S1 returned documents count for the person who submitted that round, records before an admin reset do not count, an undo brings them back   S2 late to the head / centre with the real dates, a late approval is not the owner's fault, an unsent document counts for its owner, Oct-Dec 2569 is backlog and never late (.948)   S3 a case belongs to whoever held it at that time, exempt cases do not count   S4 head and admin only, screen = Excel, tap opens the list, reading error is shown and no file is written   S5 fits 320-1366 px
# Pass = "ALL KPI-934 CASES PASSED"
import argparse, os, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
LIB = {k: open('/tmp/' + k, encoding='utf-8').read() for k in ('sweetalert2.all.min.js', 'jszip.min.js', 'html2canvas.min.js', 'jspdf.umd.min.js')}
rd = lambda f, n: re.search(n + r' = r"""(.*?)"""', open(os.path.join(here, f), encoding='utf-8').read(), re.S).group(1)
SETUP, DATA = rd('test_915_kpi_link.py', 'SETUP'), rd('test_928_admin_roles.py', 'DATA')
CASE = r"""() => { const { H, O, N } = __p, T = (d, h) => new Date(d + 'T' + (h || '10:00') + ':00+07:00').toISOString(); kpiDocOwnersMap = { dm: [O], sepsis: [O], stat: [O], pi: [N], no: [N] };
  const u = (k, p, st, x) => Object.assign({ perm_key: k, period_key: p, status: st, version_no: 1, snapshot_json: {} }, x);
  Object.assign(kpiP1State, { subsOk: true, loadedAt: Date.now(), fixRequests: [], nudges: [], events: [], settings: { head_due_day: 5, default_due_day: 10, late_dc_days: 7, admit_exempt_d: 3 }, submissions: [
    u('dm', '2569-12', 'approved', { submitted_by: O, first_submitted_at: T('2027-01-07'), submitted_at: T('2027-01-09'), reviewed_at: T('2027-01-09'), version_no: 2 }),
    u('pi', '2569-12', 'sent', { submitted_by: N, first_submitted_at: T('2027-01-04'), reviewed_at: T('2027-01-08'), central_sent_at: T('2027-01-12'), central_sent_by: N }),
    u('dm', '2570-01', 'waiting', { submitted_by: O, first_submitted_at: T('2027-02-07') }), u('sepsis', '2570-01', 'approved', { submitted_by: O, first_submitted_at: T('2027-02-05', '23:30'), reviewed_at: T('2027-02-06') }),
    u('no', '2570-01', 'sent', { submitted_by: N, first_submitted_at: T('2027-02-04'), reviewed_at: T('2027-02-08'), central_sent_at: T('2027-02-12'), central_sent_by: N }),
    u('pi', '2570-01', 'sent', { submitted_by: N, first_submitted_at: T('2027-02-03'), reviewed_at: T('2027-02-12'), central_sent_at: T('2027-02-13'), central_sent_by: N })] });
  const c = (id, nid, ad, x) => Object.assign({ id, an: 'X' + id, hn: id, pt_name: 'Patient ' + id, nurse_id: nid, admit_date: ad, discharge_date: null, diseases: [], hapi: {} }, x);
  kpiRows = [c('c1', O, '2027-01-02', { hapi: { transfers: [{ at: T('2027-02-10'), mode: 'permanent', from: N, to: O }] } }), c('c2', O, '2026-12-05', { discharge_date: '2027-01-20', discharge_logged_at: T('2027-01-30') }), c('c3', N, '2027-01-30')].map(kpiCleanRow);
  kpiDaily = new Map([['c2', [{ id: 'e1', record_id: 'c2', d: '2026-12-10', at: T('2026-12-10'), nurse_id: O }]]]);
  const e = (id, k, p, t, by, r) => ({ id, perm_key: k, period_key: p, event_type: t, actor_nurse: by, detail_json: r ? { reason: r } : {}, created_at: T('2027-01-08') });
  window.__ev = [e(1, 'sepsis', '2569-12', 'submit', O), e(2, 'sepsis', '2569-12', 'reject', H, 'ทดสอบ'), e(3, 'sepsis', '2569-12', 'admin_reset', null), e(4, 'dm', '2569-12', 'submit', O), e(5, 'dm', '2569-12', 'reject', H, 'ยอดไม่ตรง'), e(6, 'dm', '2569-12', 'submit', O)];
  window.__fx = [{ id: 1, case_id: 'c1', perm_key: 'pi', target_nurse: N, note: 'Braden ผิด', status: 'resolved', created_at: T('2027-02-08') }]; window.__err = null;
  const q = t => { const o = { select: () => o, eq: () => o, in: () => o, is: () => o, gte: () => o, lte: () => o, lt: () => o, neq: () => o, order: () => o, limit: () => o, range: async f => { const L = f ? [] : t === 'kpi_doc_events' ? __ev : t === 'kpi_case_fix_requests' ? __fx : []; return { data: L, error: __err, count: L.length }; }, then: r => r({ data: [], error: null }) }; return o; };
  currentOrgOwnerId = 'o1'; supabaseClient = { from: q }; kpiYm = { yBE: 2570, m: 2 }; }"""
AS = "async ([r, k, v]) => { currentLocalUser = { id: r, role: r, username: r, active: true, nurseId: k ? __p[k] : null }; switchTab('kpi'); kpiYm = { yBE: 2570, m: 2 }; kpiView = 'docs'; kpiP1State.docSub = 'errors'; kpiPf.at = 0; kpiPf.key = ''; await renderKpi(); }"
CALC = "async () => { const L = kpiPfCalc(await kpiPfFetch(2570), 2570); return Object.fromEntries('HON'.split('').map(k => { const w = L.find(x => String(x.n.id) === String(__p[k])); return [k, [w.jobs, w.err, w.late, w.pct, w.L.map(x => [x.p, x.k, x.days || 0].join())]]; })); }"
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'S934_FAIL {n} expected {exp}')
WANT = {'H': [0, 0, 0, None, []], 'O': [7, 1, 4, 43, ['2569-12,rej,0', '2570-01,dc,10', '2570-01,eval,0', '2570-01,head,2', '2570-01,head,15']], 'N': [7, 1, 2, 71, ['2570-01,cen,2', '2570-01,eval,0', '2570-02,fix,0']]}
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '; cx = br.new_context(viewport={'width': 390, 'height': 844}, timezone_id='Asia/Bangkok'); pg = cx.new_page(); pg.clock.install(time='2027-02-20T10:00:00+07:00'); errs = []; pg.on('pageerror', lambda e: errs.append(str(e)))
        def route(r):
            u = r.request.url
            for k, v in LIB.items():
                if k in u: return r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=v)
            r.continue_() if u.startswith(('file:', 'data:', 'blob:')) else r.abort()
        pg.route('**/*', route); pg.goto('file://' + path); pg.wait_for_timeout(1500)
        if not pg.evaluate("() => typeof kpiPfCalc === 'function'"): print('S934_FAIL no .934 functions in this build'); fails.append('S0'); break
        pg.evaluate(SETUP, ['head', False, {}]); pg.evaluate(DATA); pg.evaluate(CASE); pg.evaluate("() => { kpiTodoPop = () => {}; }")
        C(E + 'S1 S2 S3', pg.evaluate(CALC), WANT)
        pg.evaluate("() => { __ev.push({ id: 9, perm_key: 'sepsis', period_key: '2569-12', event_type: 'admin_undo', created_at: __ev[0].created_at }); }"); C(E + 'S1 undo', pg.evaluate(CALC)['O'][1], 2); pg.evaluate("() => { __ev.pop(); }")
        for r, k in (('admin', None), ('head', 'H')):
            pg.evaluate(AS, [r, k, 0]); pg.wait_for_timeout(500)
            C(E + f'S4 screen {r}', pg.evaluate("() => ['O', 'N'].map(k => [...document.querySelectorAll(`[data-k=p1-pf][data-v=\"${__p[k]}\"] :is(.q, .pc b)`)].map(e => e.textContent)).concat([[!!document.querySelector(`[data-k=p1-pf][data-v=\"${__p.H}\"]`), document.querySelector('.g5-z').textContent.includes(kpiNm(__p.H))]])"), [['งาน7', 'ผิดพลาด1', 'ล่าช้า4', 'แก้0', '43%'], ['งาน7', 'ผิดพลาด1', 'ล่าช้า2', 'แก้0', '71%'], [False, True]])
        pg.evaluate("() => document.querySelector(`[data-k=p1-pf][data-v=\"${__p.O}\"]`).click()"); pg.wait_for_timeout(300); t = pg.evaluate("() => [...document.querySelectorAll('.kpf-i')].map(e => e.innerText)"); C(E + 'S4 list', [len(t), any('ยอดไม่ตรง' in x for x in t), any('ช้า 2 วัน' in x and '5/2/70' in x for x in t), any('Patient' in x for x in t)], [5, True, True, False])
        for w in (320, 390, 820, 1366): pg.set_viewport_size({'width': w, 'height': 844}); pg.wait_for_timeout(250); C(E + f'S5 {w}', pg.evaluate("() => [document.documentElement.scrollWidth <= innerWidth, document.querySelectorAll('.g5-p').length, [...document.querySelectorAll('.g5-p')].map(e => [e.offsetHeight, e.scrollWidth - e.clientWidth]).filter(x => x[0] < 44 || x[1] > 1)]"), [True, 2, []])
        pg.set_viewport_size({'width': 390, 'height': 844})
        BOOK = "async m => { let o = null; const d = kpiDeliverDoc; kpiDeliverDoc = async b => { const z = await JSZip.loadAsync(b), P = s => new DOMParser().parseFromString(s, 'text/xml'), n = [...P(await z.file('xl/workbook.xml').async('string')).querySelectorAll('sheet')].map(e => e.getAttribute('name')), t = []; for (let i = 1; i <= n.length; i++) t.push([...P(await z.file(`xl/worksheets/sheet${i}.xml`).async('string')).querySelectorAll('row')].map(r => [...r.querySelectorAll('c')].map(e => e.textContent))); o = { n, t, nm: Object.fromEntries('HON'.split('').map(k => [k, kpiNm(__p[k])])) }; }; let e = ''; try { await kpiExportWard(m); } catch (x) { e = x.message; } kpiDeliverDoc = d; return [o, e]; }"
        b = pg.evaluate(BOOK, 'drive')[0]; nm = b['nm']; row = lambda i, k: next(r for r in b['t'][i] if nm[k] in r)
        C(E + 'S4 sheets', b['n'], ['ยอดรวมรายเดือน', 'สถานะเอกสาร', 'สถิติรายบุคคล', 'รายบุคคลรายเดือน', 'รายการรายบุคคล'])
        C(E + 'S4 person O', row(2, 'O')[2:], ['7', '1', '0', '1', '2', '0', '1', '1', '4', '43', '0', 'ธ.ค. 69 (1)', 'ม.ค. 70 (4)']); C(E + 'S4 person N', row(2, 'N')[2:], ['7', '0', '1', '1', '0', '1', '1', '0', '2', '71', '0', 'ก.พ. 70 (1)', 'ม.ค. 70 (2)'])
        C(E + 'S4 monthly', [r[2:] for r in b['t'][3] if r and r[0] == nm['O']], [['', '', '1', '0', '0'] + [''] * 7 + ['1'], ['', '', '0', '4', '0'] + [''] * 7 + ['4'], ['', '', '0', '0', '0'] + [''] * 7 + ['0']]); C(E + 'S4 details', [len(b['t'][4]) - 3, any('Patient' in x for t in b['t'] for r in t for x in r)], [8, False])
        pg.evaluate("() => { __err = { message: 'down' }; }"); C(E + 'S4 no file on error', pg.evaluate(BOOK, 'cap'), [None, 'อ่านประวัติเอกสารไม่สำเร็จ']); pg.evaluate(AS, ['head', 'H', 0]); pg.wait_for_timeout(500); C(E + 'S4 error shown', pg.evaluate("() => [document.querySelectorAll('.kpf-r,.g5-p,.g5-ti').length, document.body.innerText.includes('อ่านประวัติเอกสารไม่สำเร็จ')]"), [0, True]); pg.evaluate("() => { __err = null; }")
        pg.evaluate(AS, ['nurse', 'O', 0]); pg.wait_for_timeout(500); C(E + 'S4 nurse', pg.evaluate("() => [document.querySelectorAll('.kpf-r,.g5-p,.g5-ti').length, kpiPfHTML()]"), [0, ''])
        C(E + 'errors', errs, []); br.close()
if fails: raise SystemExit('FAILED: ' + ', '.join(fails))
print('ALL KPI-934 CASES PASSED')
