#!/usr/bin/env python3
# .914 KPI overview shows real data only · Reviewer fixture (fake data · no network)
# D1 empty registry: no 100% / pass / 0.00 anywhere on the overview, "ไม่มีข้อมูล" shown      D2 numbers equal hand-computed values (head)
# D3 trend uses each month's own discharge figure      D4 daily census equals hand count      D5 summary page folded into overview · no way back to 'sum'
# D6 nurse sees ward totals, not a mix with own cases      D7 Service Profile: nothing written without data · real fiscal-year values · cleared field stays cleared
# D8 safety events only count sources that were filled in      D9 fits 390 / 820 / 1366 px
# Pass = "ALL KPI-914 CASES PASSED"
import argparse, os, sys, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium'); ap.add_argument('--shots', default='')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []
swal = open('/tmp/sweetalert2.all.min.js', encoding='utf-8').read() if os.path.exists('/tmp/sweetalert2.all.min.js') else ''
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'K914_FAIL {n} expected {exp}')
SETUP = r"""(role) => { const g = document.getElementById('authGate'); if (g) g.style.display = 'none';
  const hd = state.nurses.find(x => isHeadRole(x)), ns = state.nurses.filter(x => !isHeadRole(x));
  currentLocalUser = role === 'head' ? { id: 'u1', role: 'head', nurseId: hd.id, active: true, username: 'h' } : { id: 'u2', role: 'nurse', nurseId: ns[0].id, active: true, username: 'n' };
  window.shouldForcePwChange = () => false; currentUser = { id: currentLocalUser.id }; currentOrgOwnerId = 'org-k'; window.__n = ns.map(x => x.id); window.__up = [];
  supabaseClient = { from: t => ({ upsert: async p => { __up.push([t, p]); return { error: null }; }, select: () => ({ eq: async () => ({ data: [], error: null }) }) }), rpc: async () => ({ data: null, error: null }) };
  kpiP1SyncCloud = async () => kpiP1State; kpiRtStart = () => {}; kpiLoad = async () => { kpiRows = kpiRows || []; }; persistAll = async () => {}; try { localStorage.clear(); } catch (e) {} state.orgInfo = Object.assign({}, state.orgInfo, { kpiDocs: {} });
  kpiRows = []; kpiDaily.clear(); kpiYm = { yBE: 2570, m: 2 }; kpiView = 'dash'; kpiGv = 'all'; }"""
DATA = r"""() => { const n = __n, mk = (id, ad, dc, dz, x) => Object.assign({ id, an: 'AN' + id, hn: 'HN' + id, pt_name: 'ผู้ป่วยทดสอบ ' + id, admit_date: ad, discharge_date: dc, nurse_id: n[0], diseases: dz, hapi: {}, new_status: 'ติดตามอยู่', braden: 14 }, x || {});
  kpiRows = [ mk('1', '2027-02-01', null, ['_stroke'], { nurse_id: n[1] }), mk('2', '2027-02-05', '2027-02-10', ['_stemi'], { discharge_logged_at: '2027-02-11T03:00:00Z', nurse_id: n[1] }),
    mk('3', '2027-02-05', null, [], { new_status: 'เกิด', new_date: '2027-02-08', new_stage: '2' }), mk('4', '2027-01-10', '2027-01-15', [], { discharge_logged_at: '2027-02-01T03:00:00Z', nurse_id: n[1] }),
    mk('5', '2027-01-20', '2027-01-25', [], { discharge_logged_at: '2027-01-26T03:00:00Z', nurse_id: n[1] }) ];
  kpiDaily.clear(); [['1', '2027-02-03'], ['2', '2027-02-06'], ['4', '2027-01-12']].forEach(([r, d], i) => kpiDailyPut({ id: 'd' + i, record_id: r, d })); }"""
TXT = "() => document.getElementById('kpiWrap').innerText.replace(/\\u00a0/g, ' ')"   # .952: number and unit stay on one line (no-break space), the words are the same
def shot(pg, nm):
    if a.shots: pg.locator('#kpiWrap').screenshot(path=f'{a.shots}/{nm}.png')
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '
        def page(role, w=390):
            pg = br.new_page(viewport={'width': w, 'height': 860}, timezone_id='Asia/Bangkok', device_scale_factor=1.5); pg.clock.install(time='2027-02-20T10:00:00+07:00')
            pg.route('**/*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=swal) if swal and 'sweetalert2' in r.request.url else r.continue_() if r.request.url.startswith('file:') else r.abort())
            pg.errs = []; pg.on('pageerror', lambda e: pg.errs.append(str(e)))
            pg.goto('file://' + path); pg.clock.run_for(1500); pg.evaluate(SETUP, role); pg.evaluate("() => switchTab('kpi')"); pg.clock.run_for(1200); return pg
        def draw(pg): pg.evaluate("async () => { await renderKpi(); }"); pg.clock.run_for(500)
        pg = page('head'); pg.evaluate("() => { kpiView = 'dash'; kpiGv = 'all'; }"); draw(pg)
        t = pg.evaluate(TXT); C(E + 'D1 fake', [x for x in ('100%\n', '✓ ผ่านเป้า', '0.00', '✓ ปลอดภัย', '✓ ครบแล้ว') if x in t.split('เป้าหมาย vs')[0] + t.split('วินัยการบันทึก')[-1]], [])
        C(E + 'D1 none', t.count('ไม่มีข้อมูล') >= 8, True); C(E + 'D1 pass', pg.evaluate("() => { const s = kpiGrpStat('pi', kpiYm); return [s.judged, s.pass, s.pp]; }"), [0, 0, None])
        shot(pg, 'empty_390')
        pg.evaluate("async () => { const b = document.createElement('i'); b.dataset.k = 'p1-sp-save'; await kpiP1HandleAction('p1-sp-save', b); }"); C(E + 'D7 empty', pg.evaluate("() => __up.length"), 0)
        pg.evaluate("() => { try { Swal.close(); } catch (e) {} }"); pg.clock.run_for(600)
        pg.evaluate(DATA); draw(pg)
        C(E + 'D2 disc', pg.evaluate("() => { const m = kpiP1MonDisc(kpiYm); return [m.done, m.need, Math.round(m.pct), m.on, m.dc]; }"), [2, 3, 67, 1, 1])
        C(E + 'D3 trend', pg.evaluate("() => kdYmN(kpiYm, 4).map(y => { const m = kpiP1MonDisc(y); return [m.need, m.pct == null ? null : Math.round(m.pct), m.dcPct]; })"), [[0, None, None], [0, None, None], [2, 50, 50], [3, 67, 100]])
        C(E + 'D4 census', pg.evaluate("() => kpiP1DayCensus(kpiYm).map(x => x.v)"), [1] * 4 + [3] * 5 + [2] * 11)
        t = pg.evaluate(TXT); C(E + 'D2 text', [x for x in ('2/3', '67%', 'เกิดใหม่ 1 ราย', 'แผลใหม่ 1', 'ยังไม่ลง HAI, Risk E-I, Fall/Med') if x not in t], [])
        # .924: the registry holds tracked cases only → no rate until the ward's bed days are entered
        C(E + 'D2 rate not from registry', '24.39' in t, False)
        pg.evaluate("() => { const d = kpiDocStore(), w = kpiDocIcWard(d) || (d.icDept = 'W'); d.icDept = w; d.icByDept = { [w]: { '2570': { '2': { dc: 5, days: 90, hai: 2 } } } }; state.orgInfo.kpiDocs = d; }"); draw(pg)
        t = pg.evaluate(TXT); C(E + 'D2 rate from ward bed days 1/90', '11.11' in t, True); C(E + 'D8', ['3 ครั้ง' in t, 'ยังไม่ลง Risk E-I, Fall/Med' in t], [True, True])
        C(E + 'D5 entry', pg.evaluate("() => [document.querySelectorAll('[data-k=\"dz-mode\"],[data-v=\"sum\"]').length, typeof kpiSumHTML]"), [0, 'undefined'])
        pg.evaluate("() => { kpiView = 'sum'; }"); draw(pg); C(E + 'D5 redirect', pg.evaluate("() => kpiView"), 'dash')
        pg.locator('[data-k="p1-sumfold"]').click(); pg.clock.run_for(600); C(E + 'D5 fold', pg.locator('.ksum-card').count() >= 9, True)
        for g in ('pi', '_stroke', '_stemi'):
            pg.evaluate("g => { kpiGv = g; }", g); draw(pg); C(E + 'D5 ' + g, [pg.locator('[data-k="p1-sumfold"]').count(), 'แสดงผลไม่สำเร็จ' in pg.evaluate(TXT), pg.locator('.ksc').count() > 0], [1, False, True])
        pg.evaluate("() => { kpiGv = 'all'; kpiP1State.sumOpen = false; }"); draw(pg)
        for w in (390, 820, 1366):
            pg.set_viewport_size({'width': w, 'height': 860}); pg.clock.run_for(400); draw(pg)
            C(E + f'D9 {w}', pg.evaluate("() => [document.documentElement.scrollWidth <= innerWidth, [...document.querySelectorAll('#kpiWrap .kp1-box')].every(b => b.scrollWidth <= b.clientWidth + 1)]"), [True, True]); shot(pg, f'data_{w}')
        pg.evaluate("async () => { kpiP1State.spYearly = [{ fy_be: 2570, metrics_json: { stroke_caremap: '95%' } }]; await kpiP1HandleAction('p1-sp-save', document.createElement('i')); }")
        # .924 fiscal year: ward bed days entered = 90 (Feb) → 11.11 · 1 STEMI without EKG time → 0
        C(E + 'D7 real', pg.evaluate("() => { const m = __up[0][1].metrics_json; return [m.hapi, m.ind.hapi, m.stroke_caremap, 'mr_audit' in m]; }"), [11.11, 11.11, '95%', False])
        C(E + 'errors head', pg.errs, []); pg.close()
        pg = page('nurse'); pg.evaluate(DATA); pg.evaluate("""() => { kpiRows = kpiRows.filter(r => r.nurse_id === __n[0]); kpiView = 'dash'; kpiGv = 'all'; kpiWardSumGet = () => ({ bento: { active: 9, adm: 4, dc: 2, noMon: 3 }, daily: { done: 6, need: 9, pct: 66.7 },
          pi: { N: 4, active: 9, risk: 0, watched: 0, prevent: 0, newIn: 0, severe: 0, pdays: 100, rate: 0, endedN: 0, endedOk: 0, endedNew: 0 }, counts: { byDz: { _stroke: 5, _stemi: 1 } } }); }"""); draw(pg)
        t = pg.evaluate(TXT); C(E + 'D6', ['6/9' in t, '1/9' in t, 'ผู้ป่วยในทะเบียนรายวัน' in t, bool(re.search(r'Stroke[^\n]*\n+5', t))], [True, False, False, True])
        shot(pg, 'nurse_390'); C(E + 'errors nurse', pg.errs, []); pg.close(); br.close()
if fails: print(f'KPI-914 FAILED: {len(fails)} problem(s)'); sys.exit(1)
print('ALL KPI-914 CASES PASSED')
