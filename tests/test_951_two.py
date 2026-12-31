#!/usr/bin/env python3
# .951 two people in the same document at the same time · Reviewer fixture (fake patients, nothing leaves the page)
# T1 the merge: 12 unnamed rows stay 12, same-named rows stay, a new score lifts "NA"   T2 medical record, both save at once: both scores stay   T3 the other score arrives while my form is still the old one: it stays
# T4 my earlier saved text is not sent again over a newer one, the same box = the last one wins, clearing a box clears it   T5 the first record of a quarter by two people   T6 the monthly forms keep the box of the other person
# T9 somebody who saves again and again: my value waits and goes in by itself; when it never ends the box says what to do and the value stays on the screen
# T7 deleting from a list that is out of date deletes the row I saw   T8 a mouse click on the document chooser stays on the page, choosing switches
# Pass = "ALL KPI-951B CASES PASSED"
import argparse, os, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
SETUP = re.search(r'SETUP = r"""(.*?)"""', open(os.path.join(here, 'test_915_kpi_link.py'), encoding='utf-8').read(), re.S).group(1)
swal = open('/tmp/sweetalert2.all.min.js', encoding='utf-8').read()
HELP = r"""() => { window.W = ms => new Promise(r => setTimeout(r, ms)); kpiYm = { yBE: 2569, m: 12 }; state.orgInfo = Object.assign({}, state.orgInfo, { ward: 'ทดสอบ' }); window.K = '2570-Q1';
  window.OPEN = async tab => { try { Swal.close(); } catch (e) {} kpiDrClear(); kpiYm = { yBE: 2569, m: 12 }; /* .966: the KPI menu opens at the month of today; this test always checks December 2569 */ kpiDocTab = tab; kpiP1State.docSub = 'forms'; kpiView = 'docs'; await kpiDocCloudLoad(true); await renderKpi(); await W(30); };
  window.REC = f => { const r = { hcode: '10823', auditBy: 'ผู้ตรวจ ทดสอบ', auditDate: '2026-12-20', rows: KPI_MR_CONTENTS.map(m => ({ na: '', c: Array(m.maxC).fill('1'), note: '' })), findings: Array(9).fill('ไม่พบปัญหา'), savedAt: '2026-12-20T00:00:00.000Z' }; if (f) f(r); return r; };
  window.PUT = (k, d) => { __S[k] = { v: String(++__t), data: JSON.parse(JSON.stringify(d)) }; };          // what is in the database
  window.OTHER = (k, f) => { const d = JSON.parse(JSON.stringify((__S[k] || { data: {} }).data)); f(d); PUT(k, d); };   // somebody else saves
  window.QUIET = async () => { const k = kpiRtRender; kpiRtRender = () => {}; await kpiDocCloudLoad(true); kpiRtRender = k; };   // the figures arrive, the form on the screen is not drawn again yet
  window.PICK = async (id, v, t) => { const e = document.getElementById(id); e.value = v; e.dispatchEvent(new Event(t || 'change', { bubbles: true })); await W(t ? 520 : 60); if (kpiDocMrJob) await kpiDocMrJob; await W(30); };
  window.OKS = async p => { for (let i = 0; i < 30; i++) { if (Swal.isVisible() && Swal.getCancelButton() && Swal.getCancelButton().style.display !== 'none') { Swal.clickConfirm(); break; } await W(20); } await p; try { Swal.close(); } catch (e) {} };
  window.MR = () => __S.mr.data.mr[K]; }"""
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'K951B_FAIL {n} expected {exp}')
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '
        cx = br.new_context(viewport={'width': 1366, 'height': 844}, timezone_id='Asia/Bangkok'); pg = cx.new_page(); errs = []; pg.on('pageerror', lambda e: errs.append(str(e)))
        def route(r):
            u = r.request.url
            if 'sweetalert2.all.min.js' in u: return r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=swal)
            r.continue_() if u.startswith(('file:', 'data:', 'blob:')) else r.abort()
        pg.route('**/*', route); pg.goto('file://' + path); pg.wait_for_timeout(1500)
        def ev(js, *x):
            try: return pg.evaluate(js, *x)
            except Exception as e: return 'ERROR ' + str(e).split('\n')[0][:120]
        ev(SETUP, ['head', False, {}]); ev(HELP); ev("() => switchTab('kpi')"); pg.wait_for_timeout(300)
        C(E + 'T1 rows', ev("""() => { const mk = (x, z) => ({ rows: Array.from({ length: 12 }, (_, i) => ({ na: '', c: [i === 0 ? x : i === 5 ? z : '1', '1'], note: '' })) }); const m = kpiDocMerge(mk('1', '1'), mk('0.5', '1'), mk('1', '0.5')); return [m.rows.length, m.rows[0].c, m.rows[5].c]; }"""), [12, ['0.5', '1'], ['0.5', '1']])
        C(E + 'T1 lists', ev("""() => { const n = L => L.map(x => (x.title || x.name) + (x.v || ''));
          return [n(kpiDocMerge([{ title: 'ก' }, { title: 'ข' }], [{ title: 'ก', v: 1 }, { title: 'ข' }], [{ title: 'ก' }, { title: 'ข', v: 2 }, { title: 'ค' }])), n(kpiDocMerge([{ name: 'A' }, { name: 'A' }], [{ name: 'A' }, { name: 'A', v: 1 }], [{ name: 'A', v: 2 }, { name: 'A' }])), n(kpiDocMerge([{ name: 'A' }, { name: 'B' }], [{ name: 'A' }], [{ name: 'A' }, { name: 'B' }, { name: 'C' }]))]; }"""), [['ก1', 'ข2', 'ค'], ['A2', 'A1'], ['A', 'C']])
        C(E + 'T1 NA', ev("() => { const m = kpiDocMerge({ na: '', c: ['NA', ''] }, { na: 'NA', c: ['NA', 'NA'] }, { na: '', c: ['1', ''] }); return [m.na, m.c, kpiMrCalcRow(m, 2)]; }"), ['', ['1', 'NA'], 100])
        S = "() => [MR().rows.length, MR().rows[0].c[0], MR().rows[5].c[2], MR().findings[1], MR().rows.flatMap(r => r.c).filter(x => x !== '1').length]"
        ev("async () => { PUT('mr', { mr: { [K]: REC() } }); await OPEN('mr'); OTHER('mr', d => { d.mr[K].rows[5].c[2] = '0.5'; d.mr[K].findings[1] = 'ของคนอื่น'; }); await PICK('mr_0_0', '0.7'); }")
        C(E + 'T2 both save', ev(S), [12, '0.7', '0.5', 'ของคนอื่น', 2])
        C(E + 'T2 screen shows both', ev("async () => { await W(700); return [mr_0_0.value, mr_5_2.value, mrF_1.value]; }"), ['0.7', '0.5', 'ของคนอื่น'])
        ev("async () => { PUT('mr', { mr: { [K]: REC() } }); await OPEN('mr'); OTHER('mr', d => { d.mr[K].rows[5].c[2] = '0.5'; d.mr[K].findings[1] = 'ของคนอื่น'; }); await QUIET(); await PICK('mr_0_0', '0.7'); }")
        C(E + 'T3 old form', ev(S), [12, '0.7', '0.5', 'ของคนอื่น', 2])
        C(E + 'T4', ev("""async () => { PUT('mr', { mr: { [K]: REC() } }); await OPEN('mr'); const k = kpiRtRender, o = []; kpiRtRender = () => {}; await PICK('mr_n_0', 'ของฉัน', 'input'); o.push(MR().rows[0].note);
          OTHER('mr', d => { d.mr[K].rows[0].note = 'คนอื่นแก้ใหม่กว่า'; d.mr[K].rows[2].note = 'ก'; }); await PICK('mr_n_1', 'แถวสอง', 'input'); o.push(MR().rows[0].note, MR().rows[1].note, MR().rows[2].note);
          OTHER('mr', d => { d.mr[K].rows[1].note = 'ชนช่องเดียวกัน'; }); await PICK('mr_n_1', 'ฉันแก้หลังสุด', 'input'); o.push(MR().rows[1].note); await PICK('mr_n_1', '', 'input'); o.push(MR().rows[1].note, MR().rows.length, Object.keys(kpiDocMrPend).length, Object.keys(kpiDocMrB).length); kpiRtRender = k; return o; }"""),
          ['ของฉัน', 'คนอื่นแก้ใหม่กว่า', 'แถวสอง', 'ก', 'ฉันแก้หลังสุด', '', 12, 0, 0])
        C(E + 'T5 first record', ev("""async () => { PUT('mr', { defaultHcode: '10823' }); await OPEN('mr'); const e0 = [mr_0_0.value, mr_5_2.value]; OTHER('mr', d => { d.mr = { [K]: REC(r => { r.rows.forEach(x => x.c = x.c.map(() => '')); r.rows[5].c[2] = '0.5'; r.findings = Array(9).fill(''); }) }; }); await PICK('mr_0_0', '0.7');
          return [e0, MR().rows.length, MR().rows[0].c[0], MR().rows[5].c[2], !!MR().auditBy]; }"""), [['', ''], 12, '0.7', '0.5', True])   # the name of the auditor is one box: the last one wins
        C(E + 'T5 offline', ev("""async () => { PUT('mr', { mr: { [K]: REC() } }); await OPEN('mr'); __deny = true; await PICK('mr_0_0', '0.7'); try { Swal.close(); } catch (e) {} const a = [mr_0_0.value, Object.keys(kpiDocMrPend).length, MR().rows[0].c[0]]; __deny = false; OTHER('mr', d => { d.mr[K].rows[5].c[2] = '0.5'; }); await PICK('mr_1_0', '0.8'); return [a, MR().rows[0].c[0], MR().rows[1].c[0], MR().rows[5].c[2], Object.keys(kpiDocMrPend).length]; }"""), [['0.7', 1, '1'], '0.7', '0.8', '0.5', 0])
        BUSY = "async n => { PUT('mr', { mr: { [K]: REC() } }); await OPEN('mr'); const r0 = supabaseClient.rpc; let i = 0; supabaseClient.rpc = (f, a) => { if (f === 'kpi_doc_data_save' && i < n) { i++; OTHER('mr', d => { d.mr[K].rows[5].note = 'รอบ ' + i; }); } return r0.call(supabaseClient, f, a); }; await PICK('mr_0_0', '0.7'); const o = [MR().rows[0].c[0], MR().rows[5].note, Swal.isVisible() ? Swal.getHtmlContainer().textContent : '', mr_0_0.value]; supabaseClient.rpc = r0; try { Swal.close(); } catch (e) {} return o; }"
        C(E + 'T9 busy', ev(BUSY, 6), ['0.7', 'รอบ 6', '', '0.7'])
        C(E + 'T9 never ends', ev(BUSY, 99), ['1', 'รอบ 8', 'มีคนอื่นกำลังบันทึกเอกสารนี้พร้อมกัน ค่าที่เพิ่งกรอกยังไม่ถูกบันทึก รอสักครู่แล้วกดบันทึกอีกครั้ง', '0.7'])
        C(E + 'T9 again', ev("async () => { await kpiDocMrFlush(); return [MR().rows[0].c[0], MR().rows[5].note, Object.keys(kpiDocMrPend).length]; }"), ['0.7', 'รอบ 8', 0])
        for tab, a1, b1, fn, get in [('no', 'noMed', 'noFall', 'kpiDocNoSave', "d => { const r = d.no['2570'][12]; return [r.med, r.fall]; }"), ('stat', 'stDead', 'stRefEr', 'kpiDocStatSave', "d => { const r = d.stat['2570'].months[12]; return [r.dead, r.refEr]; }"),
              ('pc', 'pc_cancer', 'pc_chf', 'kpiDocPcSave', "d => { const r = d.pc['2570'].months[12]; return [r.cancer, r.chf]; }"), ('risk', 'rkM_A', 'rkM_B', 'kpiDocRiskSaveMonth', "d => { const r = d.risk['2570'].matrix[12]; return [r.A, r.B]; }"),
              ('dm', 'dm_admHypo', 'dm_admHyper', 'kpiDocDmSave', "d => { const r = d.dm['2570'][12]; return [r.admHypo, r.admHyper]; }"), ('ic', 'icDc', 'icDays', 'kpiDocIcSave', "d => { const r = Object.values(d.icByDept)[0]['2570'][12]; return [r.dc, r.days]; }")]:
            C(E + f'T6 {tab}', ev("""async ([tab, x, y, fn, get]) => { delete __S[tab]; const F = { kpiDocNoSave, kpiDocStatSave, kpiDocPcSave, kpiDocRiskSaveMonth, kpiDocDmSave, kpiDocIcSave }[fn], G = (0, eval)('(' + get + ')'), k = renderKpi; const nk = kpiDocAuto; kpiDocAuto = async () => 0; await OPEN(tab);
              renderKpi = async () => {}; const e = document.getElementById(x), v0 = e.value; e.value = '7'; await OKS(F()); e.value = v0; document.getElementById(y).value = '9'; renderKpi = k; const mid = G(__S[tab].data); await OKS(F()); kpiDocAuto = nk; return [mid.map(String)[0], G(__S[tab].data).map(String)]; }""", [tab, a1, b1, fn, get]), ['7', ['7', '9']])
        C(E + 'T7', ev("""async () => { const k0 = kpiDocAuto; kpiDocAuto = async () => 0; const key = kpiDocSepsisKey(2570, 12), mk = n => ({ name: n, hn: 'HN-' + n, date: '5/12/69', dxType: 'sepsis' }), nm = () => __S.sepsis.data.sepsis[key].map(x => x.name); PUT('sepsis', { sepsis: { [key]: ['A', 'B', 'C', 'D'].map(mk) } }); await OPEN('sepsis');
          OTHER('sepsis', d => { d.sepsis[key].splice(0, 1); }); await QUIET(); await OKS(kpiDocSepsisDelete(1)); const a = nm();
          PUT('risk', { risk: { 2570: { top5: { clinical: [], nonclinical: [], ic: [], med: ['ก', 'ข', 'ค'].map(t => ({ title: t, rating: 4, sev: {} })) }, matrix: {}, review3p: ['1', '2'].map(i => ({ issue: 'เรื่อง ' + i })) } } }); await OPEN('risk'); const T = () => __S.risk.data.risk['2570'];
          OTHER('risk', d => { d.risk['2570'].top5.med.splice(0, 1); d.risk['2570'].review3p.push({ issue: 'เรื่อง 3' }); }); await kpiDocRiskDelTop5('med', 1); const b = T().top5.med.map(x => x.title); OTHER('risk', d => { d.risk['2570'].review3p.push({ issue: 'เรื่อง 4' }); }); await kpiDocRiskDel3P(0); kpiDocAuto = k0; return [a, b, T().review3p.map(x => x.issue)]; }"""),
          [['C', 'D'], ['ค'], ['เรื่อง 2', 'เรื่อง 3', 'เรื่อง 4']])
        ev("async () => { PUT('mr', { mr: { [K]: REC() } }); await OPEN('mr'); }"); X = "() => [kpiDocTab, document.querySelector('#kdocTabSel').value, !!document.querySelector('.kdoc-mrt')]"
        ev("() => { const s = document.querySelector('#kdocTabSel'); s.scrollIntoView({ block: 'center' }); s.addEventListener('mousedown', e => e.preventDefault()); }"); pg.locator('#kdocTabSel').click(); pg.wait_for_timeout(150); C(E + 'T8 click', ev(X), ['mr', 'mr', True])
        pg.locator('#kdocTabSel').select_option('ic'); pg.wait_for_timeout(200); C(E + 'T8 choose', ev(X), ['ic', 'ic', False])
        C(E + 'errors', errs, []); br.close()
if fails: raise SystemExit('FAILED: ' + ', '.join(fails))
print('ALL KPI-951B CASES PASSED')
