#!/usr/bin/env python3
# .923 KPI reset page (ward admin only) + owner's decisions of 23 Dec 2026 · Reviewer fixture (fake patients)
# V1 tab and page only for the admin   V2 suspicious items found, real entries not flagged   V3 nothing cleared without reason and confirmation word, payload carries only ticked items
# V4 medical-record audit = one period per quarter, one send button   V5 blank stroke values are not counted, missing fields listed   V6 central "sent" impossible until every total is filled
# V7 registry values flow into documents, hand-edited rows and deleted rows are left alone
# Pass = "ALL KPI-923 CASES PASSED"
import argparse, os, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
SETUP = re.search(r'SETUP = r"""(.*?)"""', open(os.path.join(here, 'test_915_kpi_link.py'), encoding='utf-8').read(), re.S).group(1)
SWAL = open('/tmp/sweetalert2.all.min.js', encoding='utf-8').read()
DATA = r"""() => { const P = (id, dz, hapi, x) => Object.assign({ id, an: 'AN' + id, hn: 'HN' + id, pt_name: 'ผู้ป่วย' + id, admit_date: '2026-12-03', nurse_id: __n[0], diseases: dz, hapi, old_src: 'ไม่มี', new_status: 'ติดตามอยู่' }, x);
  kpiRows = [P('1', ['_sepsis'], { sepsis: { sev: 'shock', lac: 'Y' }, dm: {} }), P('2', ['_stroke'], { stroke: { type: 'Ischemic Stroke (I63)' } }), P('3', ['_stroke'], { stroke: { type: 'Ischemic Stroke (I63)', onset: 2, rtpa: 'ได้รับยา rt-PA', swal: 'คัดกรองแล้ว', pt: 'ได้รับกายภาพบำบัด ภายใน 72 ชม.หลังรับไว้' } })];
  kpiDailyOk = true; kpiYm = { yBE: 2569, m: 12 }; kpiRstLoad = async () => {}; }"""
BUILD = r"""() => { kpiDocCloud.P = Object.assign({}, kpiDocCloud.P, { no: { v: 'a', full: true, data: { no: { '2570': { '12': { med: 3 }, '9': { med: 0 } } } } } });
  const S = (k, p, st, z) => ({ perm_key: k, period_key: p, status: st, version_no: 1, is_zero_case: !!z, updated_at: 'u-' + k });
  kpiRst.L = kpiRstBuild(kpiRows, [{ id: 'd1', record_id: '1', d: '2026-12-10', bi: 8, dz: { _lv: 'stable' }, updated_at: 'x1' }, { id: 'd2', record_id: '1', d: '2026-12-01', dz: { _lv: 'stable' }, updated_at: 'x2' }],
    [S('sepsis', '2569-12', 'waiting', true), S('no', '2569-12', 'approved'), S('mr', '2570-03', 'waiting'), S('stat', '2570-05', 'waiting')], [{ id: 7, case_id: 'gone', perm_key: 'sepsis', status: 'open', created_at: '2026-12-10T00:00:00Z' }], [{ fy_be: 2566, metrics_json: { archived: true, wl: { los: '0' } } }, { fy_be: 2570, metrics_json: { wl: { los: '4', occ: '0' } } }]);
  kpiRst.at = Date.now(); return kpiRst.L.filter(x => x.sus.length).map(x => x.id).sort(); }"""
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'K923_FAIL {n} expected {exp}')
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '
        def page(role):
            cx = br.new_context(viewport={'width': 390, 'height': 844}, timezone_id='Asia/Bangkok'); pg = cx.new_page(); pg.clock.install(time='2027-01-20T10:00:00+07:00'); pg.errs = []; pg.on('pageerror', lambda e: pg.errs.append(str(e)))
            pg.route('**/*', lambda r: r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=SWAL) if 'sweetalert2' in r.request.url else r.continue_() if r.request.url.startswith(('file:', 'data:', 'blob:')) else r.abort())
            pg.goto('file://' + path); pg.wait_for_timeout(1500)
            if not pg.evaluate("() => typeof kpiRstBuild === 'function'"): return None
            pg.evaluate(SETUP, [role, False, {}]); pg.evaluate(DATA); return pg
        pg = page('head')
        if not pg: print('K923_FAIL no .923 functions in this build'); fails.append('V0'); break
        TAB = "r => { currentLocalUser.role = r; kpiP1State.docSub = 'reset'; const h = kpiP1DocsHubHTML(); kpiP1State.docSub = 'hub'; return [h.bar.includes('data-v=\"reset\"'), String(h.body).includes('kpiRstBox')]; }"
        for r in ('head', 'nurse'): C(E + 'V1 ' + r, pg.evaluate(TAB, r), [False, False])
        C(E + 'V1 head act', pg.evaluate("async () => { currentLocalUser.role = 'head'; __log.length = 0; kpiRst.sel.add('x'); kpiRstAct('go', {}); for (let i = 0; i < 20; i++) await null; const t = Swal.getTitle().textContent; Swal.close(); kpiRst.sel.clear(); return [t, __log.length]; }"), ['ไม่มีสิทธิ์', 0])
        C(E + 'V1 admin', pg.evaluate(TAB, 'admin'), [True, True])
        C(E + 'V2', pg.evaluate(BUILD), sorted(['day|d2', 'doc|no|no|2570|9|', 'fix|7', 'hp|1|dm', 'sp|2570|wl|occ', 'sub|mr|2570-03', 'sub|sepsis|2569-12', 'sub|stat|2570-05']))
        C(E + 'V2 quarter is not a future period', pg.evaluate("() => kpiRst.L.find(x => x.id === 'sub|mr|2570-03').sus"), ['ส่งโดยไม่มีข้อมูลในฟอร์ม'])
        pg.clock.run_for(1000); pg.wait_for_timeout(500)
        pg.evaluate("() => { kpiRst.sel = new Set(['day|d2', 'hp|1|dm']); __log.length = 0; kpiRstAct('go', {}); }"); pg.wait_for_selector('#krsWhy', state='attached'); pg.clock.run_for(600)
        V = "() => (document.querySelector('.swal2-validation-message') || {}).textContent"
        pg.evaluate("() => Swal.clickConfirm()"); pg.clock.run_for(300); pg.wait_for_timeout(150); C(E + 'V3 reason', pg.evaluate(V), 'ใส่เหตุผล')
        pg.fill('#krsWhy', 'กดผิด'); pg.evaluate("() => Swal.clickConfirm()"); pg.clock.run_for(300); pg.wait_for_timeout(150); C(E + 'V3 word', [pg.evaluate(V), pg.evaluate("() => __log.filter(x => x[0] === 'kpi_admin_reset').length")], ['พิมพ์คำว่า ล้าง', 0])
        pg.fill('#krsOk', 'ล้าง'); pg.evaluate("() => Swal.clickConfirm()"); pg.clock.run_for(600); pg.wait_for_timeout(300)
        C(E + 'V3 payload', pg.evaluate("() => { const x = __log.find(x => x[0] === 'kpi_admin_reset'); return x && [x[1].p_items.map(i => i.t + ':' + (i.k || i.v)).sort(), x[1].p_reason]; }"), [['day:x2', 'hp:dm'], 'กดผิด'])
        pg.evaluate("() => { Swal.close(); currentLocalUser.role = 'head'; }"); pg.clock.run_for(600)
        C(E + 'V4', pg.evaluate("() => [['mr', '2569-10'], ['mr', '2570-01'], ['mr', '2570-06'], ['mr', '2570-08'], ['dm', '2570-08']].map(x => kpiP1Pk(...x)).concat([kpiP1PkTx('mr', '2569-11'), kpiP1PkTx('mr', '2570-09'), typeof kpiDocMrSendToHead])"), ['2569-12', '2570-03', '2570-06', '2570-09', '2570-08', 'ไตรมาส 1/2570', 'ไตรมาส 4/2570', 'undefined'])
        C(E + 'V5', pg.evaluate("() => { const c = kpiStrokeCalcRange(kpiRange({ yBE: 2569, m: 12 })); return [[c.on45Pct, c.rtpaPct, c.swalPct, c.ptPct, c.eduPct, c.cocPct, c.miss], kpiStrkMiss(kpiRows[1]), kpiStrkMiss(kpiRows[2])]; }"), [[100, 100, 100, 100, None, None, 1], ['เวลามาถึง', 'rt-PA', 'คัดกรองกลืน', 'กายภาพ'], []])
        def lock():
            pg.evaluate("() => { kpiCentralDlg('no', '2569-12'); }"); pg.clock.run_for(600); pg.wait_for_timeout(150)
            r = pg.evaluate("() => { const b = Swal.getConfirmButton(); return [b.disabled, b.textContent.includes('ยังลงยอดไม่ครบ')]; }"); pg.evaluate("() => Swal.close()"); pg.clock.run_for(600); return r
        C(E + 'V6 locked for admin', [pg.evaluate("() => { currentLocalUser.role = 'admin'; }"), lock()][1], [True, True]); pg.evaluate("() => { currentLocalUser.role = 'head'; }")
        # .956: the head fills in the missing totals herself; the same button never marks the document as sent
        C(E + 'V6 head fills first', pg.evaluate("""async () => { const o = kpiCentralFill, S = kpiP1State.submissions, n = __log.length, f = []; kpiP1State.submissions = [{ perm_key: 'no', period_key: '2569-12', status: 'approved', version_no: 1, snapshot_json: {} }]; window.kpiCentralFill = async k => { f.push(k); }; const p = kpiCentralDlg('no', '2569-12'); for (let i = 0; i < 30 && !Swal.isVisible(); i++) await null; const x = Swal.getPopup().textContent, t = x.includes('กรอกให้ครบก่อน') && x.includes('ต้องส่งและอนุมัติใหม่เป็นฉบับที่ 2'); Swal.clickConfirm(); const r = await p; window.kpiCentralFill = o; kpiP1State.submissions = S; return [t, r, f, __log.slice(n).filter(x => x[0] === 'kpi_doc_mark_central_sent').length]; }"""), [True, False, ['no'], 0]); pg.clock.run_for(600)
        pg.evaluate("() => { const r = { nso: {} }; ['med', 'days', 'fall', 'fallGI', 'fallDays', 'fallCatch', 'readm', 'prevDc', 'satScore', 'satFull'].forEach(k => r[k] = 0); KPI_NSO_F.forEach(([k]) => r.nso[k] = 0); kpiDocCloud.P = Object.assign({}, kpiDocCloud.P, { no: { v: 'b', full: true, data: { no: { '2570': { '12': r } } } } }); }")
        C(E + 'V6 open', lock(), [False, False])
        C(E + 'V7', pg.evaluate("""() => { kpiDocYmApply(kpiYm); const st = kpiDocStore(); st.sepsis = {}; const K = '2569-12', n1 = kpiDocSepsisPull(st, false), a1 = st.sepsis[K][0].hcOk; kpiRows[0].hapi.sepsis.hc = 'Y'; const n2 = kpiDocSepsisPull(st, false), a2 = st.sepsis[K][0].hcOk, n3 = kpiDocSepsisPull(st, false);
          delete st.sepsis[K][0].auto; kpiRows[0].hapi.sepsis.atb = 'Y'; const n4 = kpiDocSepsisPull(st, false); kpiAutoSkip(st.sepsis, K, 'HN1'); st.sepsis[K] = []; return [n1, a1, n2, a2, n3, n4, kpiDocSepsisPull(st, false), kpiDocSepsisPull(st, true)]; }"""), [1, False, 1, True, 0, 0, 0, 1])
        C(E + 'errors', pg.errs, []); br.close()
if fails: raise SystemExit('FAILED: ' + ', '.join(fails))
print('ALL KPI-923 CASES PASSED')
