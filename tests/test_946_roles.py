#!/usr/bin/env python3
# .946 four roles, simulator round 1 · Reviewer fixture (fake patients)
# A stored values outside the list stay visible and are never dropped on save   B out of range numbers stop the save   C missing clinical status is pointed at   D fix request shown on the case page
# E discharge blocked: buttons lead to the missing form and the typed date comes back   F blank central totals lead the owner to the form, nothing is sent   G popup, badge and tab show the same number   H save bar stays on screen on a phone   I add and edit from "my cases"
# Pass = "ALL KPI-946 CASES PASSED"
import argparse, os, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium'); ap.add_argument('--shots', default='')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
SETUP = re.search(r'SETUP = r"""(.*?)"""', open(os.path.join(here, 'test_915_kpi_link.py'), encoding='utf-8').read(), re.S).group(1)
SWAL = open('/tmp/sweetalert2.all.min.js', encoding='utf-8').read()
DATA = r"""() => { const P = (id, own, d, x) => Object.assign({ id, an: 'AN' + id, hn: 'HN' + id, pt_name: 'ผู้ป่วย' + id, admit_date: d, nurse_id: __n[own], diseases: ['pi'], hapi: {}, braden: 12, bi: 20 }, x);
  kpiRows = [P('1', 0, '2026-12-03'), P('2', 0, '2026-12-05'), P('3', 1, '2026-12-06'), P('4', 0, '2026-12-01', { discharge_date: '2026-12-20' })]; kpiDaily = new Map([['2', [{ id: 'd1', record_id: '2', d: kpiRange(kpiNowYm()).lo }]]]);
  const F = (id, st, k, c, own) => ({ id, status: st, perm_key: k, case_id: c, target_nurse: __n[own], note: 'แก้ระยะแผล', updated_at: 'u' + id }), S = (k, p, st, x) => Object.assign({ perm_key: k, period_key: p, status: st, version_no: 1, submitted_by: 'zz' }, x);
  Object.assign(kpiP1State, { subsOk: true, settings: { head_due_day: 5, default_due_day: 10, warn_days: 3, extra_json: {} }, fixRequests: [F(1, 'open', 'pi', '1', 0), F(2, 'fixed_pending_verify', 'dm', '3', 1), F(3, 'open', 'pi', '3', 1)],
    submissions: [S('sepsis', '2569-12', 'waiting'), S('dm', '2569-12', 'rejected'), S('no', '2569-12', 'approved'), S('stat', '2569-12', 'approved', { data_changed_after_approve: true }), S('_stroke', '2569-12', 'approved'), S('_stemi', '2569-12', 'approved'), S('mr', '2569-12', 'approved'), S('risk', '2569-12', 'approved'), S('pi', '2569-12', 'waiting')] }); }"""
ST = "{ type: 'Ischemic Stroke (I63)', rtpa: 'ค่าเก่า', extra: 'X', bi0: '9', swal: '', pt: '' }"
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'K946_FAIL {n} expected {exp}')
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '
        def page(role='owner', t='2027-01-04T10:00:00+07:00', w=390, h=844):
            cx = br.new_context(viewport={'width': w, 'height': h}, timezone_id='Asia/Bangkok'); pg = cx.new_page(); pg.clock.install(time=t); pg.errs = []; pg.on('pageerror', lambda e: pg.errs.append(str(e)))
            pg.route('**/*', lambda r: r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=SWAL) if 'sweetalert2' in r.request.url else r.continue_() if r.request.url.startswith(('file:', 'data:', 'blob:')) else r.abort())
            pg.goto('file://' + path); pg.wait_for_timeout(1500)
            if not pg.evaluate("() => typeof kpiDyFit === 'function'"): return None
            pg.evaluate(SETUP, [role, False, {}]); pg.evaluate(DATA); return pg
        def go(pg, ms=500): pg.clock.run_for(ms); pg.wait_for_timeout(150)
        for w in (390, 1366):
            pg = page('owner', w=w, h=800)
            if not pg: print('K946_FAIL no .946 case page in this build'); fails.append('0'); break
            pg.evaluate("() => { switchTab('kpi'); }"); go(pg, 900); pg.evaluate(DATA); pg.evaluate("() => { Swal.close(); kpiRows[0].diseases = ['pi', '_stroke']; kpiRows[0].hapi = { stroke: " + ST + " }; kpiView = 'my'; renderKpi(); }"); go(pg)
            C(E + f'G {w}', pg.evaluate("() => { const n = kpiTodoList().length, t = document.querySelector('#kpiWrap .kp1-td-h .kp1-dot').textContent; kpiTodoBadge(kpiTodoList()); return [+t === n, +document.getElementById('badgeKpi').textContent === n]; }"), [True, True])
            C(E + f'I {w}', pg.evaluate("() => [document.querySelectorAll('.my-add [data-k=add]').length, document.querySelectorAll('.my-ac [data-k=edit]').length > 0, document.documentElement.scrollWidth <= innerWidth + 1]"), [1, True, True])
            pg.evaluate("() => { kpiDailyDlg(kpiRows[0], null); }"); go(pg)
            C(E + f'D {w}', pg.evaluate("() => [kpiDyTab, document.querySelectorAll('.dy-bn.fx [data-k=p1-fix-done]').length, document.documentElement.scrollWidth <= innerWidth + 1]"), ['_stroke', 1, True])
            C(E + f'A {w}', pg.evaluate("() => [stRtpa.value, stBi0.value, kpiMg({ extra: 'X', a: 1 }, { a: '', b: undefined }), document.querySelectorAll('[data-dyt=_stroke] .dy-nd').length > 0]"), ['ค่าเก่า', '9', {'extra': 'X', 'a': ''}, True])
            pg.evaluate("() => { kpiDailySave(); }"); go(pg); C(E + f'C {w}', pg.evaluate("() => [document.querySelector('.dy-cs').classList.contains('kpi-need'), document.getElementById('dyErr').textContent.includes('Clinical status')]"), [True, True])
            pg.evaluate("() => { Swal.close(); }"); go(pg, 1200); pg.evaluate("() => { document.querySelector('.dy-cs input').click(); stBi0.value = '45'; __log.length = 0; kpiDailySave(); }"); go(pg); C(E + f'B {w}', pg.evaluate("() => [/0–20/.test(document.getElementById('dyErr').textContent), __log.length]"), [True, 0])
            pg.evaluate("() => { Swal.close(); }"); go(pg, 1200); [pg.wait_for_timeout(500) for _ in range(12) if pg.evaluate("() => { const ok = scrollY > 300 && window.__okY === scrollY; window.__okY = scrollY; if (scrollY <= 300) { document.activeElement.blur(); scrollTo(0, 900); } return !ok; }")]
            pg.wait_for_function("() => !document.querySelector('.swal2-container')", timeout=20000)   # a busy machine: the closed message is still fading over the button
            C(E + f'H {w}', pg.evaluate("() => { const b = document.querySelector('.kpi-head-sticky [data-k=dy-save]').getBoundingClientRect(), T = ['.content-topbar', '.m-topbar'].map(q => document.querySelector(q)).filter(Boolean).map(e => e.getBoundingClientRect().bottom), q = document.elementFromPoint(b.left + b.width / 2, b.top + b.height / 2); return [scrollY > 300, b.top >= Math.max(0, ...T) - 1, b.bottom < innerHeight, !!q && !!q.closest('[data-k=dy-save]')]; }"), [True, True, True, True])
            pg.evaluate("() => { document.querySelectorAll('.dy-cs input').forEach(i => i.checked = false); kpiDailySave(); }"); go(pg); pg.evaluate("() => { Swal.close(); }"); go(pg, 1500); pg.wait_for_timeout(300)
            C(E + f'H2 {w}', pg.evaluate("() => { const l = document.querySelector('.dy-cs label') || document.querySelector('.dy-cs'), r = l.getBoundingClientRect(); return r.top >= document.querySelector('.kpi-head-sticky').getBoundingClientRect().bottom && r.bottom <= innerHeight; }"), True)
            pg.evaluate("() => { Object.assign(kpiRows[0], { new_status: 'เกิด', new_date: '2027-01-03', new_stage: '2', new_site: 'ก้นกบ', bi: 5, braden: 12 }); renderKpi(); }"); go(pg)
            C(E + f'N {w}', pg.evaluate("() => { const t = document.querySelector('[data-k=dytab][data-v=pi] .dy-ms').textContent, s = document.querySelector('[data-k=dytab][data-v=_stroke] .dy-ms'), n = +s.textContent.match(/\\d+/)[0], e = document.querySelector('[data-dyt=_stroke] .dy-nd select'); e.value = [...e.options].map(o => o.value).find(Boolean); e.dispatchEvent(new Event('change', { bubbles: true })); return [t, /MDRPI/.test(document.querySelector('.dy-bn.pi').textContent), n - +s.textContent.match(/\\d+/)[0]]; }"), ['ว่าง 1', True, 1])
            pg.evaluate("() => { document.querySelector('[data-k=dy-pi]').click(); }"); go(pg, 1200); pg.wait_for_timeout(600); go(pg, 600); C(E + f'N2 {w}', pg.evaluate("() => [document.querySelectorAll('#kfPi .dy-nd').length, !!kfDev.closest('.dy-nd'), document.querySelector('.swal2-deny') ? getComputedStyle(document.querySelector('.swal2-deny')).order : '9']"), [1, True, '9'])
            pg.evaluate("() => { Swal.clickCancel(); }"); go(pg, 1200); pg.evaluate("() => { Object.assign(kpiRows[0], { new_status: 'ติดตามอยู่', new_date: null, new_stage: null, new_site: null }); }")
            pg.evaluate("() => { stBi0.value = '9'; kpiEdit(kpiRows[0]); }"); go(pg, 900); pg.wait_for_timeout(400)
            pg.evaluate("() => { kfDc.value = kpiToday(); kfDcReas.value = kfDcReas.options[1].value; kfNote.value = 'จำไว้'; for (const i of [kfDc, kfDcReas]) i.dispatchEvent(new Event('change', { bubbles: true })); kpiDaily.set('1', ['2026-12-05', '2027-01-03'].map((d, i) => ({ id: 'x' + i, record_id: '1', d }))); Swal.clickConfirm(); }"); go(pg, 600)
            C(E + f'E1 {w}', pg.evaluate("() => [[...document.querySelectorAll('#kfErr [data-go]')].map(b => b.dataset.go), kpiRows[0].discharge_date == null]"), [['_stroke'], True])
            pg.evaluate("() => { document.querySelector('#kfErr [data-go=_stroke]').click(); }"); go(pg, 900); C(E + f'E2 {w}', pg.evaluate("() => [kpiView, kpiDyTab, document.querySelectorAll('.dy-bn.dc').length]"), ['daily', '_stroke', 1])
            pg.wait_for_timeout(400); go(pg, 600); pg.evaluate("() => { document.querySelector('[data-k=dc-back]').click(); }"); go(pg, 900); pg.wait_for_timeout(400); C(E + f'E3 {w}', pg.evaluate("() => [kfDc.value === kpiToday(), !!kfDcReas.value, kfNote.value]"), [True, True, 'จำไว้'])
            pg.evaluate("() => { Swal.clickCancel(); }"); go(pg, 900); pg.wait_for_timeout(300); C(E + f'E4 {w}', pg.evaluate("() => [kpiDcBack, document.querySelectorAll('.dy-bn.dc').length]"), [None, 0])
            pg.evaluate("async () => { __log.length = 0; const f = Swal.fire; Swal.fire = async () => ({ isConfirmed: true }); window.__c = await kpiCentralDlg('ic', '2569-12'); Swal.fire = f; }"); go(pg); C(E + f'F {w}', pg.evaluate("() => [__c, __log.filter(x => /central_sent/.test(x[0])).length]"), [False, 0])
            C(E + f'errors {w}', pg.errs, []); pg.context.close()
        br.close()
if fails: print('FAILED: ' + ', '.join(fails)); raise SystemExit(1)
print('ALL KPI-946 CASES PASSED')
