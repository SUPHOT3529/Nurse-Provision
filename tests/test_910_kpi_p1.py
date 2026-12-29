#!/usr/bin/env python3
# .910 KPI-P1 client fixes · Reviewer fixture · calls the real functions of Hospital/index.html (fake data · no network)
# K1 document keys = owner keys (sepsis · dm · pc · phlebitis)          K2 discharge needs an assessment in every month of stay
# K3 admit in last N days of month → that month may move to next month   K4 sudden discharge is not exempt
# K5 buttons: head may also submit a document that has an owner (.956) · owner resubmits after change, after approval only the download (.948) · head approves waiting
# K6 todo shows only fix requests sent to me · no ward-level "แจ้งแก้" button   K7 quick menu actions call real functions
# K8 settings payload uses real column names                              K9 submit blocked while fix requests open · snapshot has AN
# Pass = "ALL KPI-P1-910 CASES PASSED" · fail = "K910_FAIL <case> ..." then exit 1
import argparse, os, sys, json
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium')
ap.add_argument('--swal', default='/tmp/sweetalert2.all.min.js')
a = ap.parse_args(); path = os.path.abspath(a.html)
swal = open(a.swal, encoding='utf-8').read() if os.path.exists(a.swal) else ''
SETUP = r"""(a) => { const [role] = a;
  const g = document.getElementById('authGate'); if (g) g.style.display = 'none';
  const hd = state.nurses.find(x => x.position === 'หัวหน้าหอผู้ป่วย') || state.nurses[0];
  const ns = state.nurses.filter(x => x.id !== hd.id).slice(0, 3);
  const roles = { head: { id: 'u-hd', role: 'head', nurseId: hd.id }, owner: { id: 'u-o', role: 'nurse', nurseId: ns[0].id }, nurse: { id: 'u-a', role: 'nurse', nurseId: ns[1].id } };
  const me = Object.assign({ username: role, name: role, active: true }, roles[role]);
  currentLocalUser = me; window.shouldForcePwChange = () => false; currentUser = { id: me.id }; currentOrgOwnerId = 'org-k';
  window.__ids = { hd: hd.id, o: ns[0].id, a: ns[1].id };
  kpiDocOwnersMap = { sepsis: [ns[0].id], pi: [], mr: [] };
  window.__up = null; window.__rpc = [];
  supabaseClient = { from: t => ({ upsert: async (p) => { window.__up = { t, p }; return { error: null }; }, select: () => ({ eq: () => ({ maybeSingle: async () => ({ data: null, error: null }), neq: async () => ({ data: [], error: null }), order: () => ({ limit: async () => ({ data: [], error: null }) }), then: r => r({ data: [], error: null }) }) }) }),
    rpc: async (n, p) => { window.__rpc.push([n, p]); return { data: {}, error: null }; } };
  kpiP1SyncCloud = async () => kpiP1State;
  kpiYm = { yBE: 2570, m: 2 };
  return true; }"""
CASE = r"""(a) => { const [admit, dc, evals, dz] = a; kpiDaily.clear();
  const r = { id: 'c1', an: 'AN1', admit_date: admit, discharge_date: dc || null, nurse_id: window.__ids.a, diseases: dz || ['_sepsis'], hapi: {} };
  (evals || []).forEach((d, i) => kpiDailyPut({ id: 'd' + i, record_id: 'c1', d }));
  kpiRows = [r]; return kpiP1CanDischarge(r); }"""
fails = []
def F(m): fails.append(m); print('K910_FAIL ' + m)
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch()
        def page(role):
            pg = br.new_page(viewport={'width': 390, 'height': 844}); pg.clock.install(time='2027-02-20T10:00:00+07:00')
            def rt(r):
                u = r.request.url
                if 'sweetalert2' in u and swal: r.fulfill(status=200, content_type='application/javascript', body=swal)
                elif u.startswith('file:'): r.continue_()
                else: r.abort()
            pg.route('**/*', rt)
            pg.goto('file://' + path); pg.clock.run_for(1500); pg.evaluate(SETUP, [role]); return pg
        pg = page('nurse')
        # K1
        keys = pg.evaluate("() => KPI_P1_DOCS.filter(d => d.grp === 'dz').map(d => d.key)")
        cat = pg.evaluate("() => KPI_COND_CATALOG.map(c => c.permKey)")
        print(f'[{eng}] K1 keys={keys}')
        if any(k not in cat for k in keys): F(f'K1 {eng} keys not in catalog {set(keys) - set(cat)}')
        # K2
        r0 = pg.evaluate(CASE, ['2027-01-05', '2027-02-10', [], None])
        r1 = pg.evaluate(CASE, ['2027-01-05', '2027-02-10', ['2027-01-07'], None])
        r2 = pg.evaluate(CASE, ['2027-01-05', '2027-02-10', ['2027-01-07', '2027-02-03'], None])
        print(f'[{eng}] K2 none={r0} jan={r1} both={r2}')
        if r0['allowed'] or len(r0['missing']) != 2: F(f'K2 {eng} no eval {r0}')
        if r1['allowed'] or len(r1['missing']) != 1: F(f'K2 {eng} Feb missing {r1}')
        if not r2['allowed']: F(f'K2 {eng} both months {r2}')
        # K3
        r3 = pg.evaluate(CASE, ['2027-01-30', '2027-02-05', ['2027-02-02'], None])
        r4 = pg.evaluate(CASE, ['2027-01-30', '2027-01-31', [], None])
        print(f'[{eng}] K3 lateAdmit={r3} sameMonth={r4}')
        if not r3['allowed']: F(f'K3 {eng} late admit should move to Feb {r3}')
        if r4['allowed']: F(f'K3 {eng} same-month discharge needs an assessment {r4}')
        # K4 discharge guard in kpiEdit validation: sudden reason no longer bypasses
        src = pg.evaluate("() => kpiP1CanDischarge.toString() + kpiEdit.toString()")
        if 'isSudden' in src or '_isSudden' in src: F(f'K4 {eng} sudden bypass still present')
        pg.close()
        # K5
        pg = page('head')
        def acts(key, sub): return pg.evaluate("([k, s]) => kpiP1WfActs(k, s, kpiCanSee()).map(h => (h.match(/data-k=\"([^\"]+)\"/) || [])[1])", [key, sub])
        a1 = acts('sepsis', None); a2 = acts('sepsis', {'status': 'waiting', 'version_no': 1, 'submitted_by': 'x'}); a3 = acts('mr', None)
        print(f'[{eng}] K5 head owned-draft={a1} owned-waiting={a2} unowned-draft={a3}')
        if a1 != ['p1-submit', 'p1-submit-zero']: F(f'K5 {eng} head must be able to submit an owned doc (.956) {a1}')
        if a2 != ['p1-approve', 'p1-reject']: F(f'K5 {eng} head waiting {a2}')
        if 'p1-submit' not in a3: F(f'K5 {eng} head unowned doc {a3}')
        pg.close()
        pg = page('owner')
        b1 = pg.evaluate("() => kpiP1WfActs('sepsis', { status: 'approved', version_no: 1, data_changed_after_approve: true }, false).join('')")
        # .917: sepsis has no central destination → finished at approval
        b2 = pg.evaluate("() => kpiP1WfActs('sepsis', { status: 'approved', version_no: 1 }, false).map(h => (h.match(/data-k=\"([^\"]+)\"/) || [])[1])")
        print(f'[{eng}] K5 owner changed={("ส่งใหม่ v2" in b1)} approved={b2}')
        if 'ส่งใหม่ v2' not in b1 or 'p1-sent' in b1: F(f'K5 {eng} owner changed doc must resubmit')
        if b2 != ['p1-get']: F(f'K5 {eng} owner approved {b2}')
        # K9
        pg.evaluate("() => { kpiP1State.fixRequests = [{ id: 1, perm_key: 'sepsis', status: 'open', case_id: 'c1', target_nurse: window.__ids.a, note: 'n' }]; window.__err = ''; const _o = Swal.fire.bind(Swal); Swal.fire = o => { if (o && o.html && /แจ้งแก้/.test(String(o.html))) window.__err = String(o.html); return _o(o); }; }")
        pg.evaluate("async () => { const el = document.createElement('button'); el.dataset.pk = 'sepsis'; window.kpiP1EnsureDriveEmail = async () => true; await kpiP1HandleAction('p1-submit', el); }")
        e9 = pg.evaluate("() => window.__err || ''"); r9 = pg.evaluate("() => window.__rpc.filter(x => x[0] === 'kpi_doc_submit').length")
        snap = pg.evaluate("() => { kpiRows = [{ id: 'c1', an: 'AN-77', admit_date: '2027-02-01', nurse_id: 'x', diseases: ['_sepsis'], hapi: {} }]; return kpiP1Snapshot('sepsis', { yBE: 2570, m: 2 }); }")
        print(f'[{eng}] K9 err={e9[:40]} rpc={r9} snap={snap.get("an")} count={snap.get("count")}')
        if r9 or 'แจ้งแก้' not in e9: F(f'K9 {eng} submit not blocked')
        if snap.get('an') != ['AN-77'] or snap.get('count') != 1: F(f'K9 {eng} snapshot {snap}')
        pg.close()
        # K6
        pg = page('nurse')
        pg.evaluate("() => { kpiRows = [{ id: 'c1', an: 'AN1', pt_name: 'ผู้ป่วยหนึ่ง', admit_date: '2027-02-01', nurse_id: window.__ids.a, diseases: ['_sepsis'], hapi: {} }]; kpiDaily.clear(); kpiDailyPut({ id: 'd', record_id: 'c1', d: '2027-02-02' }); kpiP1State.fixRequests = [{ id: 1, perm_key: 'sepsis', status: 'open', case_id: 'c1', target_nurse: window.__ids.a, note: 'แก้ A' }, { id: 2, perm_key: 'sepsis', status: 'open', case_id: 'c9', target_nurse: 'zz', note: 'ของคนอื่น' }, { id: 3, perm_key: 'sepsis', status: 'open', case_id: 'c9', target_nurse: null, note: 'ไม่มีเป้า' }]; }")
        todo = pg.evaluate("() => kpiP1MyTodoHTML()"); strip = pg.evaluate("() => kpiP1RegStripHTML()")
        print(f'[{eng}] K6 mine={"แก้ A" in todo} other={"ของคนอื่น" in todo or "ไม่มีเป้า" in todo} name={"ผู้ป่วยหนึ่ง" in todo} wardBtn={"p1-fix-new" in strip}')
        if 'แก้ A' not in todo or 'ของคนอื่น' in todo or 'ไม่มีเป้า' in todo or 'ผู้ป่วยหนึ่ง' not in todo: F(f'K6 {eng} todo filter')
        if 'p1-fix-new' in strip: F(f'K6 {eng} ward-level fix button still present')
        # K7
        pg.evaluate("() => { window.__qm = []; window.kpiDailyDlg = r => window.__qm.push('daily:' + r.id); window.kpiEdit = r => window.__qm.push('edit:' + r.id); }")
        for act in ('daily', 'edit'):
            pg.evaluate("(a) => { kpiPtQuickMenu('c1'); }", act); pg.clock.run_for(500)
            pg.evaluate("(a) => { const b = document.querySelector('.swal2-container [data-qm=\"' + a + '\"]'); if (b) b.click(); }", act); pg.clock.run_for(800)
        qm = pg.evaluate("() => window.__qm")
        print(f'[{eng}] K7 quick menu -> {qm}')
        if qm != ['daily:c1', 'edit:c1']: F(f'K7 {eng} quick menu {qm}')
        pg.close()
        # K8
        pg = page('head')
        pg.evaluate("() => { const d = document.createElement('div'); d.id = 'k8box'; d.innerHTML = kpiCfgHTML(); document.body.appendChild(d); }")
        pg.evaluate("async () => { window.persistAll = async () => true; await kpiCfgSave(); }"); pg.clock.run_for(800)
        up = pg.evaluate("() => window.__up")
        print(f'[{eng}] K8 upsert={up}')
        cols = {'org_owner_id', 'default_due_day', 'head_due_day', 'warn_days', 'admit_exempt_d', 'late_dc_days', 'extra_json'}
        if not up or set(up['p'].keys()) != cols: F(f'K8 {eng} payload {up}')
        pg.close()
        br.close()
if fails: print(f'KPI-P1-910 FAILED: {len(fails)} problem(s)'); sys.exit(1)
print('ALL KPI-P1-910 CASES PASSED')
