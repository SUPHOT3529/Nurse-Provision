#!/usr/bin/env python3
# .922 KPI three-role simulation findings · Reviewer fixture (fake patients)
# U1 saving another disease tab keeps BI/Braden/wound of that day, a failed case update is never reported as saved   U2 owner of Sepsis/DM/Palliative/Phlebitis can open the files, others cannot
# U3 temporary holder: no transfer, no delete, can return · owner cannot delete while lent   U4 "0 cases" refused when patients exist   U5 all seven conditions in registry, my cases and team
# U6 document history in Thai, Bangkok time, names   U7 no case is not "all passed"   U8 readable in dark mode   U9 document status only for the documents one is responsible for
# Pass = "ALL KPI-922 CASES PASSED"
import argparse, os, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
SETUP = re.search(r'SETUP = r"""(.*?)"""', open(os.path.join(here, 'test_915_kpi_link.py'), encoding='utf-8').read(), re.S).group(1)
SWAL = open('/tmp/sweetalert2.all.min.js', encoding='utf-8').read()
DATA = r"""() => { const P = (id, own, dz, x) => Object.assign({ id, an: 'AN' + id, hn: 'HN' + id, pt_name: 'ผู้ป่วย' + id, admit_date: '2026-12-03', nurse_id: __n[own], diseases: dz, hapi: {}, old_src: 'ไม่มี', new_status: 'ติดตามอยู่' }, x);
  kpiRows = [P('1', 0, ['_stroke', '_sepsis', '_dm', '_pc', '_phlebitis'], { bi: 8, braden: 13, hapi: { sepsis: { sev: 'shock', lac: 'Y', atb: 'N' } } }), P('2', 1, ['_dm'], { hapi: { tempTransfer: { from: __n[0], untilAt: '2027-02-01T00:00:00Z' } } })];
  kpiDailyOk = true; kpiDaily = new Map([['1', [{ id: 'd1', record_id: '1', d: kpiToday(), bi: 7, braden: 12, wound: 'แผลเดิม', stage: '2', prevent: 'ครบ', dz: { _lv: 'stable' } }]]]); kpiYm = kpiNowYm(); window.__w = []; window.__he = null;
  supabaseClient.from = t => ({ update: x => ({ eq: () => ({ select: () => ({ single: async () => __he ? { data: null, error: { message: __he } } : { data: Object.assign({}, kpiRows.find(r => r.id === '1'), x), error: null } }) }) }), upsert: x => ({ select: () => ({ single: async () => { __w.push([t, x]); return { data: Object.assign({ id: 'd1' }, x), error: null }; } }) }) }); }"""
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'K922_FAIL {n} expected {exp}')
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '
        def page(role):
            cx = br.new_context(viewport={'width': 390, 'height': 844}, timezone_id='Asia/Bangkok'); pg = cx.new_page(); pg.clock.install(time='2027-01-20T10:00:00+07:00'); pg.errs = []; pg.on('pageerror', lambda e: pg.errs.append(str(e)))
            pg.route('**/*', lambda r: r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=SWAL) if 'sweetalert2' in r.request.url else r.continue_() if r.request.url.startswith(('file:', 'data:', 'blob:')) else r.abort())
            pg.goto('file://' + path); pg.wait_for_timeout(1500)
            if not pg.evaluate("() => typeof kpiTempHolder === 'function'"): return None
            pg.evaluate(SETUP, [role, False, {}]); pg.evaluate(DATA); return pg
        pg = page('owner')
        if not pg: print('K922_FAIL no .922 fixes in this build'); fails.append('U0'); break
        SAVE = "async () => { switchTab('kpi'); kpiDyR = '1'; kpiDyD = null; kpiView = 'daily'; kpiDyTab = '_sepsis'; await renderKpi(); document.querySelector('input[name=dyCs]').click(); kpiDailySave(); for (let i = 0; i < 30; i++) await null; const x = __w.pop(); return x ? [x[1].bi, x[1].braden, x[1].wound, x[1].stage, x[1].prevent] : [Swal.getTitle().textContent]; }"
        C(E + 'U1 keep', pg.evaluate(SAVE), [7, 12, 'แผลเดิม', '2', 'ครบ'])
        C(E + 'U1 error', pg.evaluate("async () => { __he = 'down'; const r = await (" + SAVE + ")(); __he = null; Swal.close(); return r; }"), ['บันทึกไม่สำเร็จ'])
        C(E + 'U2 owner', pg.evaluate("() => ['_sepsis', '_dm', '_pc', '_phlebitis', '_stemi'].map(kpiCanAccessDzDoc)"), [True, True, True, True, False])
        C(E + 'U3 owner while lent', pg.evaluate("() => [kpiCanDeleteCase(kpiRows[1]), kpiCanTransferCase(kpiRows[1]), kpiCanDeleteCase(kpiRows[0])]"), [False, True, True])
        C(E + 'U4', pg.evaluate("async () => { __log.length = 0; kpiP1State.myDriveEmail = 'a@b.co'; const e = document.createElement('i'); e.dataset.pk = 'sepsis'; kpiP1HandleAction('p1-submit-zero', e); for (let i = 0; i < 30; i++) await null; const t = Swal.getTitle().textContent; Swal.close(); return [t, __log.filter(x => x[0] === 'kpi_doc_submit').length]; }"), ['ยืนยัน 0 เคสไม่ได้', 0])
        C(E + 'U5', pg.evaluate("() => { const r = kpiRows[0], S = kpiPtState(r), W = ['Stroke', 'Sepsis', 'DM', 'Palliative', 'Phlebitis'], has = h => W.every(w => h.includes(w)); return [has(kpiDxChips(r, S)), has(kpiMonRows(r, S)), kpiMonRows(r, S).includes('Septic Shock'), has(kpiMyCard(r, 'all').replace('เบาหวาน (DM)', 'DM')), has(kpiTeamCasePreview(r).join(' ')) ]; }"), [True] * 5)
        C(E + 'U9', pg.evaluate("() => { const T = (sub, sel) => { kpiP1State.docSub = sub; const t = document.createElement('div'); t.innerHTML = kpiP1DocsHubHTML().body; return [...t.querySelectorAll(sel)]; }; const ld = kpiP1State.subsOk; kpiP1State.subsOk = true; const st = T('status', '.g5-r').length; kpiP1State.subsOk = ld; const _ = 0, my = T('hub', '.kp1-dcard').length; kpiP1State.hubF = ''; return [st, my, T('hub', '.kp1-dcard').length, T('hub', '.kp1-dcard').filter(c => c.textContent.includes('📝 ร่าง')).length]; }"), [7, 7, 12, 7])   # .946: opens on one's own documents, "all" is one tap away
        pg.evaluate("() => { document.documentElement.classList.add('dk'); kpiView = 'my'; kpiRows[0].diseases = ['_sepsis']; renderKpi(); }"); pg.clock.run_for(800); pg.wait_for_timeout(200)
        C(E + 'U8', pg.evaluate("() => { const c = document.querySelector('.my-c'), g = getComputedStyle(c).backgroundImage; const n = (g.match(/color\\(srgb ([\\d. ]+)|rgb\\(([\\d, ]+)/g) || []).map(x => { const v = x.match(/[\\d.]+/g).map(Number); return Math.max(...v) > 1 ? v.map(y => y / 255) : v; }); return n.length > 0 && n.every(v => Math.max(...v.slice(0, 3)) < .5); }"), True)
        C(E + 'U7', pg.evaluate("() => { kpiRows = []; const h = kpiMyHTML(); return [h.includes('ครบทุกราย'), h.includes('ผ่านเป้าทุกราย'), h.includes('ยังไม่มีเคส')]; }"), [False, False, True]); C(E + 'owner errors', pg.errs, []); pg.context.close()
        pg = page('nurse')
        C(E + 'U3 holder', pg.evaluate("() => { kpiPtQuickMenu('2'); const L = [...document.querySelectorAll('[data-qm]')].map(b => b.dataset.qm); Swal.close(); return [L, /del-pt/.test(kpiDailyCell(kpiRows[1])), kpiCanAccessDzDoc('_sepsis')]; }"), [['daily', 'edit', 'ret'], False, False]); C(E + 'nurse errors', pg.errs, []); pg.context.close()
        pg = page('head')
        C(E + 'U6', pg.evaluate("() => { kpiP1State.events = [{ event_type: 'reject', perm_key: 'sepsis', period_key: '2569-12', created_at: '2027-01-01T18:30:00Z', actor_nurse: null, detail_json: { reason: 'แก้ตัวหาร', version_no: 2 } }]; kpiP1State.docSub = 'errors'; const t = document.createElement('div'); t.innerHTML = kpiP1DocsHubHTML().body; return ['ตีกลับ', 'Sepsis 1-Hr Bundle', 'ธ.ค. 69', 'ส่งครั้งที่ 2', '2/1/70', '01:30', 'แก้ตัวหาร'].filter(x => !t.querySelector('.g5-ev').textContent.includes(x)); }"), [])
        C(E + 'head errors', pg.errs, []); pg.context.close(); br.close()
if fails: raise SystemExit('FAILED: ' + ', '.join(fails))
print('ALL KPI-922 CASES PASSED')
