#!/usr/bin/env python3
# .925 required fields before discharge · approved PDF · disease library (owner's answers 23 Dec 2026) · Reviewer fixture (fake patients)
# Q1 the real discharge form refuses blank required fields of all 7 conditions and passes once filled   Q2 died / referred / absconded skip discharge values only, "refused treatment" does not
# Q3 conditional fields   Q4 the head changes the list in settings, only differences are kept, saved, the lock switch still works   Q5 "onset unknown" and "not indicated" are real answers, never counted
# Q6 changing the reason afterwards cannot bypass   Q7 DM home visit goes to the DM report   Q8 library: 9 items visible after being added (none hidden by the old preset list), valid targets
# P1 approved -> one PDF per approval, own file, linked to the locked copy, never repeated   P2 not for waiting / rejected / changed data   P3 server not upgraded = one try, no repeat   P4 link shown only to people allowed to open the document
# P5 locked file is not listed among the synced files   P6 refused by the server = not linked   P7 a file that cannot be made stops after two tries
# Pass = "ALL KPI-925 CASES PASSED"
import argparse, os, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium'); ap.add_argument('--shots', default='')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
LIB = {k: open('/tmp/' + k, encoding='utf-8').read() for k in ('sweetalert2.all.min.js', 'jszip.min.js', 'html2canvas.min.js', 'jspdf.umd.min.js')}
SETUP = re.search(r'SETUP = r"""(.*?)"""', open(os.path.join(here, 'test_915_kpi_link.py'), encoding='utf-8').read(), re.S).group(1)
PREP = re.search(r'PREP = r"""(.*?)"""', open(os.path.join(here, 'test_918_kpi_files.py'), encoding='utf-8').read(), re.S).group(1)
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'K925_FAIL {n} expected {exp}')
DATA = r"""() => { kpiP1State.settings = { extra_json: {} }; kpiP1State.loadedAt = 1; kpiP1CheckMonthlyEval = () => ({ ok: true }); window.__sv = [];
  const f0 = supabaseClient.from; supabaseClient.from = t => t !== 'pi_records' ? f0(t) : { update: o => ({ eq: () => ({ select: () => ({ single: async () => { __sv.push(o); return { data: Object.assign({}, window.__r, o), error: null }; } }) }) }), select: () => f0(t) };
  window.__open = async (dz, hapi, x, reason, pre) => { const r = window.__r = Object.assign({ id: 'p1', an: 'AN1', pt_name: 'ผู้ป่วย', admit_date: '2027-01-02', nurse_id: __n[0], diseases: dz, hapi, old_src: 'ไม่มี', new_status: 'ติดตามอยู่', prevent: 'ครบ' }, x || {}); kpiRows = [r]; __sv = []; const w = kpiEdit(r);
    await new Promise(s => setTimeout(s, 60)); const $ = i => document.getElementById(i); if (pre) pre($); $('kfDc').disabled = false; $('kfDc').value = '2027-01-10'; $('kfDcReas').value = reason || KPI_DC_REASONS[0]; $('kfNew').value = r.new_status === 'เกิด' ? 'เกิด' : 'ไม่เกิด'; Swal.clickConfirm(); await new Promise(s => setTimeout(s, 250));
    const e = $('kfErr') ? $('kfErr').textContent : ''; Swal.close(); await new Promise(s => setTimeout(s, 250)); return __sv.length ? 'SAVED' : e.replace(/(ไปกรอก|ดูช่อง) .*$/, '').replace('⚠️ ยังจำหน่ายไม่ได้ · ช่องที่ยังไม่ลง — ', ''); }; }"""
FULL = {'_stroke': ('stroke', dict(type='Hemorrhagic Stroke (I60-I62)', swal='ผ่าน (Normal diet)', pt='มีข้อห้ามทางการแพทย์', bi0='5', pneu='N', cauti='N', pi2='N', fall='N', bi1='0', edu='N', coc='สิ้นสุดการดูแล')),
        '_stemi': ('stemi', dict(grp='NSTEMI', reg='Y', coc='N')), '_sepsis': ('sepsis', dict(sev='sepsis', lac='N', hc='Y', atb='Y', nss='NA')), '_dm': ('dm', dict(cond='hypo', isNew='N', edu='Y', coc='N')),
        '_pc': ('pc', dict(dx='cancer', pain='N', acp='N', coc='N')), '_phlebitis': ('phlebitis', dict(grade='1', site='หลังมือขวา', ivfDays='3'))}
BLANK = {'_stroke': '🧠 Stroke HA: ชนิด Stroke, คัดกรองกลืน, กายภาพ 72 ชม., BI แรกรับ, Pneumonia, CAUTI, แผลกดทับ 2+, Fall, BI จำหน่าย, สุขศึกษา, การดูแลต่อเนื่อง', '_stemi': '❤️ STEMI/ACS: กลุ่มโรค ACS, ACS Registry, ส่งต่อ COC', '_sepsis': '🩸 Sepsis: Lactate, H/C, ATB 1 ชม., NSS',
         '_dm': '💉 DM: ภาวะหลัก, รายใหม่ / รายเดิม, สุขศึกษา, ส่งเยี่ยมบ้าน', '_pc': '🕊️ Palliative: กลุ่มโรค, ปวดปานกลาง–มาก, ACP, ส่งต่อ CoC', '_phlebitis': '🩹 Phlebitis: Grade, ตำแหน่ง, วันคาสาย'}
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '
        def page(role='head', w=390, files=False):
            cx = br.new_context(viewport={'width': w, 'height': 860}, timezone_id='Asia/Bangkok'); pg = cx.new_page(); pg.clock.install(time='2027-01-20T10:00:00+07:00'); pg.errs = []; pg.on('pageerror', lambda e: pg.errs.append(str(e)))
            def route(r):
                u = r.request.url
                for k, v in LIB.items():
                    if k in u: return r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=v)
                r.continue_() if u.startswith(('file:', 'data:', 'blob:')) else r.abort()
            pg.route('**/*', route); pg.goto('file://' + path); pg.wait_for_timeout(1500)
            if not pg.evaluate("() => typeof kpiReqMiss === 'function'"): return None
            pg.evaluate(SETUP, [role, False, {}]); pg.evaluate(PREP if files else DATA); return pg
        pg = page()
        if not pg: print('K925_FAIL no .925 functions in this build'); fails.append('Q0'); break
        op = lambda dz, hapi, x=None, reason=None: pg.evaluate("a => __open(a[0], a[1], a[2], a[3])", [dz, hapi, x, reason])
        RS = pg.evaluate('() => KPI_DC_REASONS')
        for k, (h, v) in FULL.items():
            C(E + f'Q1 {k} blank', op([k], {}), BLANK[k]); C(E + f'Q1 {k} filled', op([k], {h: v}), 'SAVED')
        C(E + 'Q1 HAPI blank', op([], {}, dict(braden=12, new_status='เกิด', new_date='2027-01-05', old_src='บ้าน')), '🩹 HAPI: BI แรกรับ, Stage แผลเดิม, ตำแหน่งแผลเดิม, Stage แผลใหม่, ตำแหน่งแผลใหม่, MDRPI, ผลประเมินแผลล่าสุด')
        C(E + 'Q1 HAPI filled', op([], {}, dict(braden=12, bi=0)), 'SAVED')
        C(E + 'Q1 two at once', op(['_dm', '_sepsis'], {'dm': FULL['_dm'][1]}), BLANK['_sepsis'])
        ST = {k: v for k, v in FULL['_stroke'][1].items() if k not in ('bi1', 'edu', 'coc')}
        C(E + 'Q2', [op(['_stroke'], {'stroke': ST}, None, r) for r in RS], ['🧠 Stroke HA: BI จำหน่าย, สุขศึกษา, การดูแลต่อเนื่อง', 'SAVED', 'SAVED', '🧠 Stroke HA: BI จำหน่าย, สุขศึกษา, การดูแลต่อเนื่อง', 'SAVED'])
        C(E + 'Q2 others still needed', op(['_stroke'], {}, None, RS[2]), BLANK['_stroke'].replace(', BI จำหน่าย, สุขศึกษา, การดูแลต่อเนื่อง', ''))
        isc = dict(FULL['_stroke'][1], type='Ischemic Stroke (I63)')
        C(E + 'Q3 stroke', [op(['_stroke'], {'stroke': isc}), op(['_stroke'], {'stroke': dict(isc, onset='2', rtpa='ได้รับยา rt-PA')}), op(['_stroke'], {'stroke': dict(isc, onsetU='Y', rtpa='ไม่ได้รับ (มีข้อห้าม/เกินเวลา)')})], ['🧠 Stroke HA: Onset ถึง รพ., rt-PA', '🧠 Stroke HA: Door to Needle, Bleeding หลัง rt-PA', 'SAVED'])
        mi = dict(grp='STEMI', reg='Y', coc='Y', gold='Y', ekg10='Y', dx20='Y')
        C(E + 'Q3 stemi', [op(['_stemi'], {'stemi': mi}), op(['_stemi'], {'stemi': dict(mi, sk='Y', pci='รพ.ชลบุรี')}), op(['_stemi'], {'stemi': dict(mi, sk='N', pci='รพ.ชลบุรี')}, None, RS[1])], ['❤️ STEMI/ACS: ยา SK, Primary PCI', '❤️ STEMI/ACS: Door to Needle, Door to Balloon', 'SAVED'])
        C(E + 'Q3 palliative', op(['_pc'], {'pc': dict(FULL['_pc'][1], pain='Y')}), '🕊️ Palliative: Opioid')
        C(E + 'Q6', pg.evaluate("a => (async () => { const r = await __open(['_stroke'], a[0], { discharge_date: '2027-01-10', new_status: 'ไม่เกิด' }, a[1]); const k = await __open(['_stroke'], Object.assign({}, a[0], { dc: { reason: a[2] } }), { discharge_date: '2027-01-10', new_status: 'ไม่เกิด' }, a[1]); return [r, k]; })()", [{'stroke': ST, 'dc': {'reason': RS[2]}}, RS[0], RS[0]]), ['🧠 Stroke HA: BI จำหน่าย, สุขศึกษา, การดูแลต่อเนื่อง', 'SAVED'])
        pg.evaluate("() => { kpiP1State.settings.extra_json.strict_discharge_guard = false; }"); C(E + 'Q4 switch off', op(['_dm'], {}), 'SAVED'); pg.evaluate("() => { kpiP1State.settings.extra_json = {}; }")
        pg.evaluate("() => { switchTab('kpi'); kpiView = 'cfg'; renderKpi(); }"); pg.wait_for_timeout(600); pg.click('#kcReq > summary')
        for k in ('_dm|dtx', '_dm|coc', '_sepsis|nss', '_sepsis|nss'): pg.click(f'[data-req="{k}"]')
        C(E + 'Q4 phone', pg.evaluate("() => { const L = [...document.querySelectorAll('#kcReq label')]; return [L.length, L.every(e => { const r = e.getBoundingClientRect(); return r.height >= 34 && r.left >= 0 && r.right <= innerWidth; })]; }"), [pg.evaluate("() => KPI_REQ.reduce((n, z) => n + z[3].length, 0)"), True])
        if a.shots: pg.locator('#kcReq').screenshot(path=f'{a.shots}/req_390.png')
        pg.evaluate("async () => { const m = Object.getPrototypeOf(document.createElement('div')); const f = supabaseClient.from; supabaseClient.from = t => t === 'kpi_doc_settings' ? { upsert: async () => ({ error: null }) } : f(t); await kpiCfgSave(); }"); pg.wait_for_timeout(300)
        C(E + 'Q4 saved', pg.evaluate("() => state.orgInfo.kpiCfg.req"), {'_dm': {'dtx': 1, 'coc': 0}}); pg.evaluate("() => { Swal.close(); kpiP1State.settings.extra_json = {}; }"); pg.wait_for_timeout(300)
        C(E + 'Q4 used', op(['_dm'], {'dm': dict(cond='hypo', isNew='N', edu='Y')}), '💉 DM: DTX ล่าสุด')
        C(E + 'Q5', pg.evaluate("""a => { const R = kpiRange({ yBE: 2570, m: 1 }), P = (id, s) => ({ id, an: id, admit_date: '2027-01-02', discharge_date: '2027-01-10', nurse_id: __n[0], diseases: ['_stroke'], hapi: { stroke: Object.assign({}, a, s) } });
          kpiRows = [P('1', { onset: '2' }), P('2', { onsetU: 'Y' })]; const c = kpiStrokeCalcRange(R); kpiRows = [P('1', { onset: '2', coc: '' })]; kpiRows[0].hapi.dc = { reason: KPI_DC_REASONS[1] }; const d = kpiStrokeCalcRange(R); return [c.on45Pct, c.miss, d.cocPct, d.miss]; }""", dict(isc, rtpa='ได้รับยา rt-PA', coc='ส่งต่อเยี่ยมบ้าน (COC)')), [100, 0, None, 0])
        C(E + 'Q5 forms', pg.evaluate("""() => { const d = document.createElement('div'); d.innerHTML = kpiStrokeFormHTML({ hapi: { stroke: { onsetU: 'Y' } } }) + kpiSepsisFormHTML({ hapi: { sepsis: { nss: 'NA' } } }) + kpiDmFormHTML({ hapi: { dm: { coc: 'N' } } }); document.body.append(d); const x = [kpiReadStrokeForm().onsetU, kpiReadSepsisForm().nss, kpiReadDmForm().coc]; d.remove(); return x; }"""), ['Y', 'NA', 'N'])
        C(E + 'Q7', pg.evaluate("() => { const P = (id, coc, note) => ({ id, an: id, hn: id, pt_name: id, admit_date: '2027-01-02', discharge_date: '2027-01-05', diseases: ['_dm'], hapi: { note, dm: { cond: 'hypo', coc } } }); kpiRows = [P('1', 'Y'), P('2', 'N', 'เยี่ยมบ้าน'), P('3', '', 'เยี่ยมบ้าน'), P('4', '')]; return kpiDocDmAutoMonth(2570, 1).visitSent; }"), 2)
        C(E + 'Q8', pg.evaluate("""async () => { kpiCfgDraft = null; const n = KPI_DZ_LIB.map(z => z.name), ids = await kpiDzFromLib(n), L = KC().dz; const c = kpiCfgD(); await kpiCfgSave(); const e = (document.getElementById('kcErr') || {}).textContent || ''; Swal.close();
          return [n.length, new Set(n).size, ids.length, L.map(z => kpiDzCode(z)), L.every(z => z.items.length >= 3 && z.items.every(i => i.id && i.label && KPI_DZ_T.some(t => t[0] === i.type))), KC().dz.length, e, kpiTg(L[2].items[0], 90), kpiTg(L[2].items[0], 96), kpiTg(L[5].items[2], 'ใช่'), kpiTg(L[3].items[0], 0.4)]; }"""), [9, 9, 9, ['Pneumonia', 'HF', 'COPD', 'AKI/CKD', 'UGIB', 'Fall', 'VAP', 'CAUTI', 'CLABSI'], True, 9, '', True, False, False, False])
        C(E + 'errors', pg.errs, []); pg.context.close()

        pg = page(files=True)
        pg.evaluate("() => { kpiFsRun = async () => {}; }")   # .940: the background sync (20 s after opening) must not add uploads of its own on a slow machine
        pg.evaluate("""() => { const S = (k, p, st, x) => Object.assign({ perm_key: k, period_key: p, status: st, version_no: 1, fy_be: 2570, reviewed_at: '2027-01-19T02:41:07Z', snapshot_json: {} }, x);
          kpiP1State.settings = { extra_json: {} }; kpiP1State.submissions = [...KPI_P1_DOCS.map(d => S(d.key, d.key === 'mr' ? '2570-03' : '2570-01', 'approved')), S('dm', '2569-12', 'waiting'), S('pc', '2569-12', 'rejected'), S('stat', '2569-12', 'approved', { data_changed_after_approve: true }), S('risk', '2569-12', 'sent', { snapshot_json: { pdf: { id: 'a', url: 'https://drive.google.com/x', v: 1 } } })];
          window.__lk = []; window.__lkErr = null; const r0 = window.__rpc; window.__rpc = async (n, q) => { if (n !== 'kpi_doc_lock_pdf') return r0(n, q); __lk.push(q); if (__lkErr) return { data: null, error: __lkErr }; const s = kpiP1State.submissions.find(x => x.perm_key === q.p_perm_key && x.period_key === q.p_period_key); return { data: Object.assign({}, s, { snapshot_json: { pdf: { id: q.p_file_id, url: q.p_url, v: q.p_version_no, at: '2027-01-20T03:00:00Z' } } }), error: null }; };
          const f0 = window.fetch; window.fetch = async (u, o) => { const r = await f0(u, o); if (!/script\\.google/.test(String(u))) return r; const j = await r.json(); if (j.fileId) { j.fileId = 'FILE_' + __up.length + '_0123456789'; j.url = 'https://drive.google.com/file/d/' + j.fileId + '/view'; } return { ok: true, json: async () => j }; };
          window.__run = async () => { __up = []; __lk = []; await kpiLockRun(() => {}); return [__up.length, __lk.length]; }; }""")
        C(E + 'P1 P2', pg.evaluate('() => __run()'), [12, 12])
        C(E + 'P1 names', pg.evaluate("() => [new Set(__up).size, __up.every(f => KPI_LOCK_RE.test(f) && / 19-01-70 09\\.41\\.07\\.pdf$/.test(f) && !/[\\\\/:*?\"<>|]/.test(f) && f.length <= 140), [...new Set(Object.values(__D).map(b => b.category))], Object.values(__D).every(b => atob(b.dataBase64.slice(0, 8)).startsWith('%PDF')), __lk.map(x => x.p_perm_key).sort().join() === KPI_P1_DOCS.map(d => d.key).sort().join()]"), [12, True, ['FILE KPI 2570'], True, True])
        pg.evaluate("() => { window.__dm = __up.find(f => f.includes('_DM_')); }")
        C(E + 'P1 again', pg.evaluate('() => __run()'), [0, 0])
        C(E + 'P5', pg.evaluate("() => { kpiYm = { yBE: 2570, m: 1 }; kpiFsM.cat = kpiFsFolder(2570); kpiFsM.org = String(currentOrgOwnerId); kpiFsM.at = Date.now(); const dm = __dm; kpiFsM.rows = [dm, 'DM_x.xlsx', dm.replace('v1', 'v2')].map((f, i) => ({ filename: f, perm_key: 'dm', drive_url: i ? 'https://drive.google.com/x' + i : kpiLockPdfOf(kpiP1SubFor('dm', '2570-01')).url, updated_at: '2027-01-20T03:00:00Z' })); const d = document.createElement('div'); d.innerHTML = kpiFsCardHTML('dm'); return [d.querySelectorAll('.ks.ok').length, d.querySelector('.ks.ok b').textContent === dm, d.querySelectorAll('.ks.no').length, d.querySelectorAll('.kfs-f').length]; }"), [1, True, 1, 1])
        pg.evaluate("() => { switchTab('kpi'); kpiYm = { yBE: 2570, m: 1 }; kpiView = 'docs'; kpiP1State.docSub = 'hub'; renderKpi(); }"); pg.wait_for_timeout(500)
        LINK = "async k => { if (window.gx && gx.on()) { gx.doc = k; gx.open = true; await renderKpi(); await new Promise(r => setTimeout(r, 350)); } const c = document.querySelector(`.kp1-dcard[data-doc=\"${k}\"]`), e = c && [...c.querySelectorAll('a.ks.ok')].find(x => x.textContent.includes((kpiP1IsCentral(k) ? 'ส่ง' : 'ใช้') + 'ไฟล์นี้ · ฉบับที่ 1')); return !!e && e.getBoundingClientRect().height > 43.9 && e.getBoundingClientRect().right <= innerWidth; }"
        C(E + 'P4 head', [pg.evaluate(LINK, k) for k in ('pi', 'dm', 'mr')], [True] * 3)
        if a.shots: pg.locator('.kp1-dcard[data-doc="dm"]').screenshot(path=f'{a.shots}/lock_390.png')
        C(E + 'P4 owner and others', pg.evaluate("() => { const u = currentLocalUser, o = n => { currentLocalUser = Object.assign({}, u, { role: 'nurse', nurseId: n }); const h = kpiFsCardHTML('dm'); currentLocalUser = u; return h.includes('drive.google'); }; return [o(__n[0]), o(__n[1])]; }"), [True, False])
        RST = "e => { __lkErr = e; kpiP1State.submissions = [{ perm_key: 'dm', period_key: '2570-01', status: 'approved', version_no: 2, fy_be: 2570, reviewed_at: '2027-01-20T02:00:00Z', snapshot_json: {} }]; }"
        pg.evaluate(RST, {'code': 'P0001', 'message': 'data_changed_resubmit'}); C(E + 'P6 P7', [pg.evaluate('() => __run()') for _ in range(3)] + [pg.evaluate("() => { const h = kpiFsCardHTML('dm'); return [h.includes('ดาวน์โหลดไปใช้ได้เลย'), h.includes('สำเนาใน Drive'), h.includes('ks ok')]; }")], [[1, 1], [1, 1], [0, 0], [True, True, False]])   # .956: the head downloads it herself, the Drive copy is still shown as pending
        pg.evaluate("() => kpiFsTry(null)"); pg.evaluate(RST, {'code': 'PGRST202', 'message': 'Could not find the function'}); C(E + 'P3', [pg.evaluate('() => __run()') for _ in range(2)], [[1, 1], [0, 0]])
        C(E + 'P approve kicks the sync', pg.evaluate("async () => { let n = 0; kpiFsKick = () => { n++; }; const e = document.createElement('i'); e.dataset.pk = 'dm'; await kpiP1HandleAction('p1-approve', e); Swal.close(); return n; }"), 1)
        C(E + 'file errors', pg.errs, []); br.close()
if fails: raise SystemExit('FAILED: ' + ', '.join(fails))
print('ALL KPI-925 CASES PASSED')
