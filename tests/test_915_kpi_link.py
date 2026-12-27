#!/usr/bin/env python3
# .915 KPI documents on the server + linked data · Reviewer fixture (fake data · in-memory server with the same rules as part1_kpi_p2)
# L1 server not upgraded → old behaviour kept   L2 nothing about documents stays on the device   L3 one-time import: fills gaps, never overwrites, then removes local copy
# L4 import failure keeps the local copy   L5 two devices edit the same document → both edits kept   L6 save refused → error, no "saved" message, memory unchanged
# L7 nurse without duty: totals only, no save   L8 registry → documents (discharge reason · Sepsis · DM · Phlebitis · Palliative)
# L9 form month = status bar month   L10 central send uses one status, carries the Drive file, opens only its own link   L11 one disease list everywhere = documents
# L12 duplicate AN message without patient data   L13 submit snapshot carries document totals, no identifiers   L14 no automatic Drive upload of patient data
# Pass = "ALL KPI-915 CASES PASSED"
import argparse, os, sys, json
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium'); ap.add_argument('--shots', default='')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []
swal = open('/tmp/sweetalert2.all.min.js', encoding='utf-8').read()
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'K915_FAIL {n} expected {exp}')
SETUP = r"""([role, legacy, seed]) => { const g = document.getElementById('authGate'); if (g) g.style.display = 'none';
  const hd = state.nurses.find(x => isHeadRole(x)), ns = state.nurses.filter(x => !isHeadRole(x)); window.__n = ns.map(x => x.id);
  currentLocalUser = role === 'head' ? { id: 'u1', role: 'head', nurseId: hd.id, active: true, username: 'h', name: 'หัวหน้า' } : { id: role === 'owner' ? 'u2' : 'u3', role: 'nurse', nurseId: role === 'owner' ? __n[0] : __n[1], active: true, username: role, name: role };
  window.shouldForcePwChange = () => false; currentUser = { id: currentLocalUser.id }; currentOrgOwnerId = 'org-k';
  window.__S = Object.assign({}, seed || {}); window.__log = []; window.__deny = false; window.__t = 100; const own = { sepsis: [__n[0]], dm: [__n[0]], phlebitis: [__n[0]], pc: [__n[0]], stat: [__n[0]], ic: [__n[0]], no: [__n[0]] };
  const can = p => role === 'head' || (own[p] || []).includes(currentLocalUser.nurseId), J = x => JSON.parse(JSON.stringify(x));
  window.__rpc = async (n, p) => { __log.push([n, J(p || {})]);
    if (legacy && /^kpi_doc_data/.test(n)) return { data: null, error: { code: 'PGRST202', message: 'Could not find the function public.' + n } };
    if (n === 'kpi_doc_data_get') { const o = {}; Object.keys(__S).forEach(k => { const v = __S[k].v + (can(k) ? 'f' : 'r'); if ((p.p_known || {})[k] !== v) o[k] = { v, full: can(k), data: can(k) ? J(__S[k].data) : J(__S[k].pub || {}) }; }); return { data: o, error: null }; }
    if (n === 'kpi_doc_data_save') { if (__deny || !can(p.p_perm_key)) return { data: null, error: { message: 'forbidden_doc_owner_only' } }; const c = __S[p.p_perm_key];
      if (c && c.v + 'f' !== p.p_base) return { data: { ok: false, conflict: true, v: c.v + 'f', data: J(c.data) }, error: null }; const v = String(++__t); __S[p.p_perm_key] = { v, data: J(p.p_data) }; return { data: { ok: true, v: v + 'f' }, error: null }; }
    return { data: {}, error: null }; };
  const q = () => { const r = Promise.resolve({ data: [], error: null }), h = { get: (t, k) => k === 'then' ? r.then.bind(r) : k === 'maybeSingle' || k === 'single' ? async () => ({ data: null, error: null }) : () => new Proxy({}, h) }; return new Proxy({}, h); };
  supabaseClient = { from: t => q(), rpc: (n, p) => { if (n !== 'pi_read') return __rpc(n, p); const o = { order: () => o, range: async () => ({ data: null, error: { code: 'PGRST202' } }) }; return o; }, auth: { signOut: async () => ({}) } };
  kpiP1SyncCloud = async f => { if (f) kpiDocCloud.at = 0; return kpiP1State; }; kpiRtStart = () => {}; kpiLoad = async () => { kpiRows = kpiRows || []; }; window.__pa = 0; persistAll = async () => { __pa++; };
  kpiDocOwnersLoad = async () => { kpiDocOwnersMap = own; }; kpiDocOwnersMap = own; window.confirmAct = async () => ({ isConfirmed: true });
  kpiRows = []; kpiDaily.clear(); kpiYm = { yBE: 2570, m: 1 }; kpiView = 'docs'; kpiGv = '_ind_docs'; }"""
REG = r"""() => { const mk = (id, ad, dc, dz, hapi) => ({ id, an: 'AN' + id, hn: 'HN' + id, pt_name: 'ผู้ป่วยทดสอบ ' + id, admit_date: ad, discharge_date: dc, nurse_id: __n[0], diseases: dz, hapi, new_status: 'ติดตามอยู่' });
  kpiRows = [ mk('1', '2027-01-03', '2027-01-09', ['_sepsis'], { sepsis: { sev: 'shock', lac: 'Y', hc: 'Y', atb: 'N', nss: 'Y' }, dzAt: { _sepsis: '2027-01-05 08:30' }, dc: { reason: 'เสียชีวิต (Dead)' } }),
    mk('2', '2027-01-04', '2027-01-08', ['_dm'], { dm: { cond: 'hypo', isNew: 'Y', readm: 'reHypo' }, dc: { reason: 'ส่งรักษาต่อ (Refer out)' } }),
    mk('3', '2027-01-06', null, ['_phlebitis'], { phlebitis: { grade: '3', site: 'แขน', ivfDays: '4', drug: 'KCl' } }),
    mk('4', '2027-01-06', '2027-01-07', ['_pc'], { pc: { dx: 'cancer', pain: 'Y', opioid: 'Y', acp: 'Y' }, dc: { reason: 'หนีกลับ / ไม่สมัครใจ' } }) ]; }"""
SEP = lambda nm, **k: dict({'name': nm, 'hn': 'HN-' + nm, 'date': '5/1/70', 'dxType': 'sepsis'}, **k)
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '
        def page(role, legacy=False, seed=None, local=None, w=390):
            cx = br.new_context(viewport={'width': w, 'height': 860}, timezone_id='Asia/Bangkok', device_scale_factor=1.5); pg = cx.new_page(); pg.clock.install(time='2027-01-20T10:00:00+07:00')
            pg.route('**/*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=swal) if 'sweetalert2' in r.request.url else r.continue_() if r.request.url.startswith('file:') else r.abort())
            pg.errs = []; pg.on('pageerror', lambda e: pg.errs.append(str(e)))
            pg.goto('file://' + path); pg.clock.run_for(1500); pg.evaluate(SETUP, [role, legacy, seed])
            if local: pg.evaluate("L => { localStorage.setItem('kpi_ind_docs_v1_org-k', JSON.stringify(L.docs)); if (L.cen) localStorage.setItem('kpi_central_sent_v1', JSON.stringify(L.cen)); if (L.org) state.orgInfo.kpiDocs = L.org; }", local)
            return pg
        LOAD = "async () => { if (typeof kpiDocCloudLoad !== 'function') return 'missing'; await kpiDocCloudLoad(true); return kpiDocCloud.mode; }"
        LS = "() => Object.keys(localStorage).filter(k => /kpi_ind_docs|kpi_central/.test(k) || /ลับ/.test(localStorage[k]))"
        pg = page('head', legacy=True, local={'docs': {'_at': '2027', 'dm': {'2570': {'1': {'dead': 1}}}}})
        C(E + 'L1 mode', pg.evaluate(LOAD), 'legacy'); pg.evaluate("async () => { const s = kpiDocStore(); s.dm['2570']['1'].dead = 2; await kpiDocPersist(s); }")
        C(E + 'L1 old way', pg.evaluate("() => [kpiDocStore().dm['2570']['1'].dead, !!localStorage.getItem('kpi_ind_docs_v1_org-k')]"), [2, True]); pg.context.close()

        seed = {'sepsis': {'v': '1', 'data': {'sepsis': {'2570-01': [SEP('ก')]}}, 'pub': {'sepsis': {'2570-01': [{'dxType': 'sepsis'}]}}}}
        loc = {'docs': {'_at': '2027', 'sepsis': {'2570-01': [SEP('ก', dxType='shock'), SEP('ลับข')]}, 'dm': {'2570': {'1': {'dead': 3}}}}, 'cen': [{'gid': 'sepsis', 'at': '2027-01-02', 'period': 'x', 'count': 1}], 'org': {'piFormUrl': 'https://f', 'sepsis': {'2570-01': []}}}
        pg = page('owner', seed=seed, local=loc); C(E + 'L3 mode', pg.evaluate(LOAD), 'on')
        C(E + 'L3 import', pg.evaluate("() => { const s = __S.sepsis.data; return [s.sepsis['2570-01'].map(x => x.name + x.dxType), __S.dm.data.dm['2570']['1'].dead, s.central.length, kpiCentralLog('sepsis').length]; }"), [['กsepsis', 'ลับขsepsis'], 3, 1, 1])
        C(E + 'L2 device clean', pg.evaluate(LS), []); C(E + 'L3 config kept', pg.evaluate("() => state.orgInfo.kpiDocs"), {'piFormUrl': 'https://f'})
        n0 = pg.evaluate("() => __log.length"); pg.evaluate(LOAD); C(E + 'L3 delta', pg.evaluate("n => __log.slice(n).map(x => [x[0], Object.keys(x[1].p_known || {}).sort()])", n0), [['kpi_doc_data_get', ['dm', 'sepsis']]])
        # L5 another device adds a case while this one edits
        r = pg.evaluate("""async () => { const st = kpiDocStore(), l = kpiDocSepsisList(st, 2570, 1); l[0].dcStatus = 'dead'; l.push({ name: 'ใหม่', hn: 'HN9', date: '6/1/70' });
          const c = __S.sepsis; c.data.sepsis['2570-01'].push({ name: 'อีกเครื่อง', hn: 'HN8', date: '7/1/70' }); c.data.sepsis['2570-01'][1].dxDetail = 'แก้อีกเครื่อง'; c.v = '555'; await kpiDocPersist(st);
          return __S.sepsis.data.sepsis['2570-01'].map(x => [x.name, x.dcStatus || '', x.dxDetail || '']); }""")
        C(E + 'L5 merge', r, [['ก', 'dead', ''], ['ลับข', '', 'แก้อีกเครื่อง'], ['อีกเครื่อง', '', ''], ['ใหม่', '', '']])
        C(E + 'L5 delete', pg.evaluate("async () => { const st = kpiDocStore(); st.sepsis['2570-01'].splice(1, 1); await kpiDocPersist(st); return [__S.sepsis.data.sepsis['2570-01'].map(x => x.name), kpiDocStore().sepsis['2570-01'].length]; }"), [['ก', 'อีกเครื่อง', 'ใหม่'], 3])
        r = pg.evaluate("async () => { __deny = true; const st = kpiDocStore(); st.dm['2570']['1'].dead = 99; let e = ''; try { await kpiDocPersist(st); } catch (x) { e = 'stopped'; } __deny = false; return [e, kpiDocStore().dm['2570']['1'].dead, (document.querySelector('.swal2-title') || {}).textContent]; }")
        C(E + 'L6', r, ['stopped', 3, 'บันทึกเอกสารไม่สำเร็จ']); pg.evaluate("() => Swal.close()"); pg.clock.run_for(500)
        C(E + 'L2 still clean', pg.evaluate(LS), []); C(E + 'L14', pg.evaluate("async () => { await kpiDocPatch('sepsis', d => { d.gdocs = { 'sepsis_docx_2570-01': { fileId: 'F', url: 'U', pk: '2570-01', at: '1' } }; }); window.__up = 0; gdReady = () => true; gdUpload = async () => { __up++; return {}; }; const s = kpiDocStore(); s.sepsis['2570-01'][0].noteIcu = 'x'; await kpiDocPersist(s); return __up; }"), 0)   # .918: saving never uploads by itself, the FILE KPI sync does (test_918)
        C(E + 'errors owner', pg.errs, []); pg.context.close()

        pg = page('owner', seed=seed, local=loc); pg.evaluate("() => { __deny = true; }"); pg.evaluate(LOAD); C(E + 'L4 kept', pg.evaluate("() => !!localStorage.getItem('kpi_ind_docs_v1_org-k')"), True); pg.context.close()
        pg = page('head', seed=seed, local={'docs': None, 'org': {'piFormUrl': 'https://f', 'phlebitis': {'2570': [{'name': 'ลับค', 'foundDate': '2027-01-02', 'grade': 2}]}}}); pg.evaluate(LOAD)
        C(E + 'L3 head strips blob', pg.evaluate("() => [__S.phlebitis.data.phlebitis['2570'].length, state.orgInfo.kpiDocs, __pa]"), [1, {'piFormUrl': 'https://f'}, 1]); pg.context.close()

        pg = page('nurse', seed=seed, local={'docs': {'_at': '1', 'sepsis': {'2570-01': [SEP('ลับ')]}}}); pg.evaluate(LOAD)
        C(E + 'L7', pg.evaluate("async () => { const D = kpiWardDocStats(kpiYm); let e = ''; const s = kpiDocStore(); s.sepsis['2570-01'].push({ name: 'x' }); try { await kpiDocPersist(s); } catch (x) { e = 'stopped'; } return [D.sepsis.tot, e, __S.sepsis.v, __log.filter(x => /save/.test(x[0])).length]; }"), [1, 'stopped', '1', 0])
        C(E + 'L7 device clean', pg.evaluate(LS), []); pg.context.close()

        pg = page('owner', seed={}); pg.evaluate(LOAD); pg.evaluate(REG)
        C(E + 'L8 stat', pg.evaluate("() => { const x = kpiDocStatEffMonth({}); return [x.dead, x.refEr, x.abscond, x.against, x.total, x.bedDays]; }"), [''] * 6)   # .924: ward statistics are typed, never filled from the registry
        C(E + 'L8 dm', pg.evaluate("() => { const x = kpiDocDmAutoMonth(2570, 1); return [x.admitTotal, x.newAdmit, x.admHypo, x.reHypo, x.refHypo, x.dead]; }"), [1, 1, 1, 1, 1, 0])
        C(E + 'L8 pc', pg.evaluate("() => { const x = kpiDocAutoPcMonth(2570, 1); return [x.cancer, x.acp, x.painMod, x.painOpioid, x.allOpioid]; }"), [1, 1, 1, 1, 1])
        pg.evaluate("async () => { kpiDocYmApply(kpiYm); await kpiDocSepsisPullFromDb(); await kpiDocPhlebitisPullFromDb(); }"); pg.clock.run_for(500)
        C(E + 'L8 sepsis', pg.evaluate("() => __S.sepsis.data.sepsis['2570-01'].map(x => [x.dxType, x.lactateOk, x.hcOk, x.atbOk, x.nssNoContraOk, x.newInWard, x.dxTime, x.dcStatus])"), [['shock', True, True, False, True, True, '08:30', 'dead']])
        C(E + 'L8 phlebitis', pg.evaluate("() => __S.phlebitis.data.phlebitis['2570'].map(x => [x.grade, x.site, x.ivfDays, x.antibiotic])"), [[3, 'แขน', 4, 'KCl']])
        pg.evaluate("() => { try { Swal.close(); } catch (e) {} kpiView = 'docs'; kpiDocTab = 'dm'; kpiDocYmSet(2570, 3); }"); pg.clock.run_for(500)
        C(E + 'L9', pg.evaluate("() => [kpiDocDmM, kpiDocSepsisM, kpiDocMrQ, kpiP1PeriodKey(), (kpiDocYmSet(2570, 11), [kpiP1PeriodKey(), kpiDocDmFy, kpiDocMrQ]), (kpiDocYmSet(0, 0, 3), [kpiP1PeriodKey(), kpiDocIcM])]"), [3, 3, 2, '2570-03', ['2569-11', 2570, 1], ['2570-06', 6]])
        C(E + 'L13', pg.evaluate("() => { const x = kpiP1Snapshot('sepsis', { yBE: 2570, m: 1 }); return [x.count, x.doc.tot, x.doc.shock, x.doc.dead, /ผู้ป่วยทดสอบ|HN1/.test(JSON.stringify(x))]; }"), [1, 1, 1, 1, False])
        # .917: central send = check numbers dialog first, then one status with the latest Drive file · documents without a destination never send
        pg.evaluate("async () => { kpiYm = { yBE: 2570, m: 1 }; __log.length = 0; await kpiDocPatch('ic', d => { d.gdocs = { a: { fileId: 'OLD', url: 'U0', pk: '2570-01', at: '1' }, b: { fileId: 'NEW', url: 'U1', pk: '2570-01', at: '2' }, c: { fileId: 'X', url: 'U2', pk: '2569-12', at: '9' } }; }); const f = Swal.fire, pl = kpiCentralPlan; Swal.fire = async () => ({ isConfirmed: true }); window.kpiCentralPlan = (...q) => pl(...q).map(x => ({ ...x, cells: x.cells.map(c => [c[0], c[1] === '' ? 1 : c[1], ...c.slice(2)]) })); for (const k of ['ic', 'sepsis']) { const b = document.createElement('i'); b.dataset.pk = k; await kpiP1HandleAction('p1-sent', b); } Swal.fire = f; window.kpiCentralPlan = pl; }"); pg.clock.run_for(300)   # .946: blank totals lead the owner to the form instead (test_946)
        C(E + 'L10 file', pg.evaluate("() => __log.filter(x => x[0] === 'kpi_doc_mark_central_sent').map(x => x[1])"), [{'p_perm_key': 'ic', 'p_period_key': '2570-01', 'p_drive_file_id': 'NEW', 'p_drive_url': 'U1'}])
        C(E + 'L11', pg.evaluate("() => { const d = KPI_P1_DOCS.filter(x => x.grp === 'dz').map(x => x.gv).sort().join(), b = ['pi', ...KPI_BUILTIN_DZ.map(x => x.id)].sort().join(), c = KPI_COND_CATALOG.filter(x => x.group === 'cond').map(x => x.permKey).sort().join(), k = KPI_P1_DOCS.filter(x => x.grp === 'dz').map(x => x.key).sort().join(); return [d === b, c === k, KPI_P1_DOCS.filter(x => x.grp === 'dz').length]; }"), [True, True, 7])
        C(E + 'errors reg', pg.errs, []); pg.context.close()

        for w in (390, 1366):
            pg = page('head', seed={}, w=w); pg.evaluate("() => switchTab('kpi')"); pg.clock.run_for(800); pg.evaluate(LOAD); pg.evaluate(REG)
            pg.evaluate("async () => { kpiView = 'docs'; kpiYm = { yBE: 2570, m: 1 }; kpiDocYmApply(kpiYm); await kpiDocSepsisPullFromDb(); await kpiDocPhlebitisPullFromDb(); try { Swal.close(); } catch (e) {} kpiYm = { yBE: 2570, m: 1 }; kpiView = 'dash'; kpiGv = 'all'; await renderKpi(); }"); pg.clock.run_for(900)
            t = pg.evaluate("() => document.getElementById('kpiWrap').innerText.replace(/\\u00a0/g, ' ')")
            C(E + f'L11 text {w}', [x for x in ('Sepsis 1-Hour Bundle ครบ', 'ผู้ป่วย Sepsis เสียชีวิต', 'Phlebitis Grade ≥ 3', 'ทะเบียนเดือนนี้ 1 ราย · เอกสารเดือนนี้ 1', 'เป้า ≤ 2') if x not in t], [])
            C(E + f'fit {w}', pg.evaluate("() => document.documentElement.scrollWidth <= innerWidth"), True)
            if a.shots: pg.locator('#kpiWrap').screenshot(path=f'{a.shots}/link_{w}.png')
            if w == 390:
                pg.evaluate("""() => { const e = { code: '23505', message: 'duplicate key value violates unique constraint "pi_records_org_an_uq"' }; const b = { insert: () => b, update: () => b, select: () => b, eq: () => b, single: async () => ({ data: null, error: e }) }; supabaseClient = { from: () => b, rpc: __rpc }; window.__e = []; Swal.fire = async o => (o.icon === 'error' && __e.push(o.title + '|' + String(o.html || o.text || '').replace(/<[^>]*>/g, '')), { isConfirmed: true, value: { an: 'AN1', admit_date: '2027-01-01', diseases: ['_dm'], hapi: {}, __lib: [] } });}""")
                pg.evaluate("async () => { await kpiEdit(null); }"); C(E + 'L12', pg.evaluate("() => __e"), ['AN นี้มีในทะเบียนแล้ว|AN AN1 ลงทะเบียนไว้แล้วในหอผู้ป่วย กรุณาตรวจ AN หรือติดต่อหัวหน้าหอ'])
            C(E + f'errors head {w}', pg.errs, []); pg.context.close()
        br.close()
if fails: print(f'KPI-915 FAILED: {len(fails)} problem(s)'); sys.exit(1)
print('ALL KPI-915 CASES PASSED')
