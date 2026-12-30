#!/usr/bin/env python3
# .928 ward admin follows the KPI work of every role (head, document owner, case nurse) in one tab: document flow map + people · Reviewer fixture (fake patients)
# V1 admin and head get the map of all documents, a document owner only of their own, a case nurse has no tab; the people tabs are for the admin and the head (.959)   V2 every role is listed, a person can hold several   V3 pending work = exactly what that person's own list shows   V4 a person's page: work, document status, own cases only, no button that acts for them   V5 390 px fits, the admin gets no pop-up of other people's work   F1 the map shows every document at its real step   F2 returned / fix arrows   F3 a step opens people, history and the document card   F4 reminders: hidden without SQL p5, seen only by the target, acknowledge button   F5 filter + person / document drop-downs + 390 px   F6 a document owner reminds only case nurses, nobody reminds themselves
# Pass = "ALL KPI-928 CASES PASSED"
import argparse, os, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
LIB = {k: open('/tmp/' + k, encoding='utf-8').read() for k in ('sweetalert2.all.min.js', 'jszip.min.js', 'html2canvas.min.js', 'jspdf.umd.min.js')}
SETUP = re.search(r'SETUP = r"""(.*?)"""', open(os.path.join(here, 'test_915_kpi_link.py'), encoding='utf-8').read(), re.S).group(1)
DATA = r"""() => { const n = state.nurses.filter(x => x.active), [H, O, N] = [n.find(x => x.position === HEAD_POS), ...n.filter(x => x.position !== HEAD_POS)]; window.__p = { H: H.id, O: O.id, N: N.id };
  state.authUsers = [{ id: 'h', role: 'head', nurseId: H.id, active: true }]; kpiDocOwnersMap = { dm: [O.id], sepsis: [O.id] }; kpiDocOwnersLoad = async () => {}; kpiP1SyncCloud = async () => {}; kpiLoad = async () => {};
  const c = (id, nid) => ({ id, an: id, hn: id, pt_name: 'Case ' + id, nurse_id: nid, admit_date: '2027-01-02', discharge_date: null, diseases: [], hist: {} });
  kpiRows = [c('c1', N.id), c('c2', N.id), c('c3', O.id)].map(kpiCleanRow); kpiDaily = new Map(); kpiYm = kpiNowYm();
  const u = (k, st, x) => Object.assign({ perm_key: k, period_key: '2570-01', status: st, version_no: 1, submitted_by: O.id, snapshot_json: {} }, x);
  Object.assign(kpiP1State, { submissions: [u('dm', 'waiting'), u('sepsis', 'rejected', { reject_reason: 'x' })], subsOk: true, loadedAt: Date.now(), fixRequests: [{ id: 7, case_id: 'c1', perm_key: 'dm', target_nurse: N.id, status: 'open', note: 'fix' }] }); }"""
AS = "([r, k]) => { currentLocalUser = { id: r, role: r, username: r, active: true, nurseId: k ? __p[k] : null }; }"
IDS = "L => L.map(x => x.id).sort()"
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'K928_FAIL {n} expected {exp}')
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '; cx = br.new_context(viewport={'width': 390, 'height': 844}, timezone_id='Asia/Bangkok'); pg = cx.new_page(); pg.clock.install(time='2027-01-20T10:00:00+07:00'); errs = []; pg.on('pageerror', lambda e: errs.append(str(e)))
        def route(r):
            u = r.request.url
            for k, v in LIB.items():
                if k in u: return r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=v)
            r.continue_() if u.startswith(('file:', 'data:', 'blob:')) else r.abort()
        pg.route('**/*', route); pg.goto('file://' + path); pg.wait_for_timeout(1500)
        if not pg.evaluate("() => typeof kpiAllPeople === 'function'"): print('K928_FAIL no .928 functions in this build'); fails.append('V0'); break
        pg.evaluate(SETUP, ['admin', False, {}]); pg.evaluate(DATA); own = {}
        for r, k in (('head', 'H'), ('nurse', 'O'), ('nurse', 'N')):
            pg.evaluate(AS, [r, k]); own[k] = pg.evaluate("() => kpiTodoList().map(x => x.id).sort()")
            C(E + f'V1 {k}', pg.evaluate("async () => { switchTab('kpi'); kpiView = 'all'; kpiP1State.nudges = []; await renderKpi(); const o = [kpiView === 'all', document.querySelectorAll('.kpi-tabs [data-v=all][data-k=view]').length, [...document.querySelectorAll('.kfl-r[data-doc]')].map(e => e.dataset.doc).sort().join().replace(/^.*pi.*$/, x => x.split(',').length + ' docs'), document.querySelectorAll('[data-k=all-r]').length, document.documentElement.scrollWidth <= innerWidth]; return o; }"), {'H': [True, 1, '12 docs', 5, True], 'O': [True, 1, 'dm,sepsis', 0, True], 'N': [False, 0, '', 0, True]}[k])
            if k != 'N':
                got = []
                for v in (0, 1, 2): pg.evaluate("v => { kpiAll.doc = 'dm'; kpiAll.st = v; return renderKpi(); }", v); got.append(pg.evaluate("() => [...document.querySelectorAll('.kfl-dt [data-k=fl-bell]')].map(e => Object.keys(__p).find(k => __p[k] === e.dataset.id)).join()"))
                C(E + f'F6 {k} head buttons', pg.evaluate("() => document.querySelectorAll('.kfl-dt [data-k=p1-approve], .kfl-dt [data-k=p1-reject], .kfl-dt [data-k=cat-owners]').length"), 3 if k == 'H' else 0)
                C(E + f'F6 {k}', got, ['N', 'O', ''] if k == 'H' else ['N', '', '']); pg.evaluate("() => { kpiAll.doc = ''; delete kpiP1State.nudges; }")
        pg.evaluate("() => { delete kpiP1State.nudges; }")
        C(E + 'V3 lists are not empty', [len(own[k]) > 0 for k in 'HON'], [True] * 3)
        pg.evaluate(AS, ['admin', None]); C(E + 'V5 no pop-up', pg.evaluate("() => kpiTodoList().length"), 0)
        C(E + 'V1 admin', pg.evaluate("async () => { switchTab('kpi'); kpiView = 'all'; kpiAll.r = 'all'; await renderKpi(); return [kpiView, document.querySelectorAll('.kar-p').length, document.querySelectorAll('.kpi-tabs [data-v=all]').length]; }"), ['all', 3, 1])
        C(E + 'V2 roles', pg.evaluate("() => { const m = Object.fromEntries(kpiAllPeople().map(x => [x.id, x.roles.slice().sort().join()])); return [m[__p.H], m[__p.O], m[__p.N]]; }"), ['head', 'nurse,owner', 'nurse'])
        for k in 'HON': C(E + f'V3 {k}', pg.evaluate("k => kpiAllPeople().find(x => x.id === __p[k]).todo.map(x => x.id).sort()", k), own[k])
        for r, n in (('head', 1), ('owner', 1), ('nurse', 2), ('all', 3)): pg.click(f'[data-k="all-r"][data-v="{r}"]'); C(E + 'V2 filter ' + r, pg.evaluate("() => document.querySelectorAll('.kar-p').length"), n)
        for k, docs, cases in (('H', 12, 0), ('O', 2, 1), ('N', 0, 2)):
            pg.evaluate("k => document.querySelector(`.kar-p[data-v=\"${__p[k]}\"]`).click()", k); pg.wait_for_timeout(200)
            C(E + f'V4 {k}', pg.evaluate("() => [document.querySelectorAll('.kar-docs button').length, document.querySelectorAll('.my-c').length, [...document.querySelectorAll('#kpiWrap .kpi [data-k]')].map(e => e.dataset.k).filter(x => /submit|approve|reject|fix|save|sent|owners/.test(x)), document.documentElement.scrollWidth <= innerWidth]"), [docs, cases, [], True]); pg.click('[data-k="all-p"][data-v=""]')
        N = "d => [...document.querySelectorAll(`.kfl-r[data-doc=\"${d}\"] .kfl-n`)].map(e => e.className.replace('kfl-n ', '').replace(/s-| on/g, '').trim())"
        pg.click('[data-k="all-r"][data-v="flow"]'); pg.wait_for_timeout(200)
        C(E + 'F1 rows', pg.evaluate("() => [document.querySelectorAll('.kfl-r[data-doc]').length, document.querySelectorAll('[data-k=fl-bell]').length]"), [12, 0])
        for d, exp in (('dm', ['warn', 'ok', 'bad', 'todo', 'na']), ('sepsis', ['na', 'bad', 'todo bk', 'todo', 'na']), ('ic', ['na', 'now', 'todo', 'todo', 'todo'])):
            g = pg.evaluate(N, d); C(E + f'F1 {d}', [x.replace(' bk', '') if d == 'dm' else x for x in g], exp)
        C(E + 'F2 fix arrow', 'bk' in pg.evaluate(N, 'dm')[1], True)
        for st, u, exp in (('approved', {}, 3), ('approved', {'drive_url': 'https://drive.google.com/x'}, 5), ('approved', {'data_changed_after_approve': True}, 1), ('waiting', {'data_changed_after_approve': True}, 2), ('draft', {}, 1)):
            C(E + f'F1 step {st} {list(u)}', pg.evaluate("([st, u]) => { const L = kpiP1State.submissions, F = kpiP1State.fixRequests; kpiP1State.submissions = [Object.assign({ perm_key: 'sepsis', period_key: '2570-01', status: st, version_no: 1 }, u)]; kpiP1State.fixRequests = []; const c = kpiFlow(KPI_P1_DOCS.find(d => d.key === 'sepsis'), kpiP1PeriodKey()).cur; kpiP1State.submissions = L; kpiP1State.fixRequests = F; return c; }", [st, u]), exp)
        pg.click('.kfl-r[data-doc="dm"] .kfl-n[data-v="2"]'); pg.wait_for_timeout(200)
        C(E + 'F3 step opens, admin has no approve / return (.955)', pg.evaluate("() => [document.querySelectorAll('.kfl-dt .kfl-p').length, document.querySelectorAll('.kfl-dt .kfl-h').length, document.querySelectorAll('.kfl-dt [data-k=p1-approve], .kfl-dt [data-k=p1-reject]').length, document.documentElement.scrollWidth <= innerWidth]"), [1, 1, 0, True])
        C(E + 'F4 bell with SQL p5', pg.evaluate("async () => { kpiP1State.nudges = [{ id: 5, target_nurse: __p.N, perm_key: 'dm', period_key: '2570-01', case_id: 'c1', note: '<img src=x onerror=alert(1)>', created_at: '2027-01-20T02:00:00Z', seen_at: null }]; await renderKpi(); return [document.querySelectorAll('.kfl-dt [data-k=fl-bell]').length, document.querySelectorAll('.kfl-top [data-k=fl-bell]').length, document.querySelectorAll('#kpiWrap img[src=x]').length]; }"), [1, 1, 0])
        for r, k, n in (('nurse', 'N', 1), ('nurse', 'O', 0), ('head', 'H', 0)): pg.evaluate(AS, [r, k]); C(E + f'F4 target {k}', pg.evaluate("() => { const L = kpiTodoList().filter(x => x.ng); return [L.length, ([].concat(kpiTodoRows(L)).join('').match(/p1-ng-ok/g) || []).length]; }"), [n, n])
        pg.evaluate(AS, ['admin', None]); pg.evaluate("() => { kpiAll.doc = ''; return renderKpi(); }"); pg.click('.kfl-hub[data-v="2"]'); pg.wait_for_timeout(200); C(E + 'F5 filter', pg.evaluate("() => [...document.querySelectorAll('.kfl-r[data-doc]')].map(e => e.dataset.doc)"), ['dm'])
        pg.click('[data-k="fl-f"][data-v=""]'); D = "() => [...document.querySelectorAll('.kfl-r[data-doc]')].map(e => e.dataset.doc)"
        C(E + 'F5 people list', pg.evaluate("() => [...document.querySelectorAll('[data-k=fl-who] option')].map(o => Object.keys(__p).find(k => __p[k] === o.value) || '').sort().join()"), ',H,N,O')
        pg.select_option('[data-k="fl-who"]', pg.evaluate("() => __p.N")); pg.wait_for_timeout(200); C(E + 'F5 person', pg.evaluate(D), ['dm']); C(E + 'F5 others dimmed', pg.evaluate("() => [...document.querySelectorAll('.kfl-r[data-doc=dm] .kfl-n')].map(e => e.classList.contains('dim'))"), [False, True, True, False, False])
        pg.select_option('[data-k="fl-who"]', ''); pg.wait_for_timeout(200); pg.select_option('[data-k="fl-dc"]', 'sepsis'); pg.wait_for_timeout(200); C(E + 'F5 document', pg.evaluate(D), ['sepsis'])
        C(E + 'errors', errs, []); br.close()
if fails: raise SystemExit('FAILED: ' + ', '.join(fails))
print('ALL KPI-928 CASES PASSED')
