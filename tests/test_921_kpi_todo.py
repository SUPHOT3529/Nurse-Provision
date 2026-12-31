#!/usr/bin/env python3
# .921 KPI reminders · Reviewer fixture (fake patients)
# T1 today's work merges every role   T2 due days: before the window silent, warn, overdue, months before January 2570 are backlog and never late (.948)   T3 per-document due days
# T4 popup lists only new items, once per user, waits behind another dialog   T5 menu number   T6 tag on the case   T7 open goes to the exact place
# T8 status not readable = nothing claimed as "not submitted"   T9 start-up reads only the user's own cases   T10 fits phone/tablet/desktop, light and dark   T11 one row of tabs, title never covered
# Pass = "ALL KPI-921 CASES PASSED"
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
JAN = "() => { kpiP1State.submissions = kpiP1State.submissions.map(x => Object.assign({}, x, { period_key: '2570-01' })); }"
G = "() => { const o = {}; kpiTodoList().forEach(x => { const k = x.g.replace(/^due.*/, 'due'); (o[k] = o[k] || []).push(x.k || x.rec || x.fix); }); Object.values(o).forEach(v => v.sort()); return o; }"
FIT = "() => document.documentElement.scrollWidth <= innerWidth + 1"
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'K921_FAIL {n} expected {exp}')
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '
        def page(role='owner', t='2027-01-04T10:00:00+07:00', w=390, h=844):
            cx = br.new_context(viewport={'width': w, 'height': h}, timezone_id='Asia/Bangkok'); pg = cx.new_page(); pg.clock.install(time=t); pg.errs = []; pg.on('pageerror', lambda e: pg.errs.append(str(e)))
            pg.route('**/*', lambda r: r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=SWAL) if 'sweetalert2' in r.request.url else r.continue_() if r.request.url.startswith(('file:', 'data:', 'blob:')) else r.abort())
            pg.goto('file://' + path); pg.wait_for_timeout(1500)
            if not pg.evaluate("() => typeof kpiTodoList === 'function'"): return None
            pg.evaluate(SETUP, [role, False, {}]); pg.evaluate(DATA); return pg
        def gone(pg):   # WebKit ends the closing animation later than Chromium: wait until the dialog has really gone
            for _ in range(60):
                if not pg.evaluate("() => Swal.isVisible()"): return
                pg.clock.run_for(100); pg.wait_for_timeout(100)
        def end(pg, n): C(E + n + ' errors', pg.errs, []); pg.context.close()
        pg = page()
        if not pg: print('K921_FAIL no KPI to-do list in this build'); fails.append('T0'); break
        C(E + 'T1 owner', pg.evaluate(G), {'fix': ['1'], 'ver': ['dm'], 'rej': ['dm'], 'cen': ['no'], 'chg': ['stat'], 'ev': ['1'], 'bf': ['dm', 'ic', 'no', 'pc', 'phlebitis', 'sepsis', 'stat']})
        C(E + 'T8', pg.evaluate("() => { kpiP1State.subsOk = false; const r = kpiTodoList().map(x => x.g); kpiP1State.subsOk = true; return r; }"), ['fix', 'ver', 'ev'])
        # T3 on 4 February 2570, the first month that has due dates (.948)
        pg.clock.set_fixed_time('2027-02-04T10:00:00+07:00'); pg.evaluate(JAN)
        C(E + 'T3', pg.evaluate("() => { const L = () => kpiTodoList().filter(x => /^due/.test(x.g)).map(x => x.k + '|' + x.t.split(' · ')[1]), a = L(); kpiP1State.settings.extra_json.due = { pc: [15, 0], ic: [2, 0] }; const b = L(); const t = [kpiP1DueLabel({ yBE: 2570, m: 1 }, 'pc'), kpiP1DueLabel({ yBE: 2570, m: 1 }, 'ic')]; kpiP1State.settings.extra_json = {}; return [a, b, t]; }"),
          [['pc|อีก 1 วัน', 'phlebitis|อีก 1 วัน', 'ic|อีก 1 วัน'], ['ic|เลยกำหนด 2 วัน', 'phlebitis|อีก 1 วัน'], ['ส่งหัวหน้า 15 ก.พ. 70', 'ส่งหัวหน้า 2 ก.พ. 70 · ส่วนกลาง 10 ก.พ. 70']])
        pg.clock.set_fixed_time('2027-01-04T10:00:00+07:00'); pg.evaluate(DATA)
        # T4/T5: waits behind another dialog, then once only
        pg.evaluate("() => { switchTab('dashboard'); const g = document.getElementById('authGate'), c = g.className; g.style.display = ''; g.className = ''; window.__gate = kpiTodoPop(); g.className = c; g.style.display = 'none'; Swal.fire('x'); kpiTodo.pop = true; kpiTodoDue(); }"); C(E + 'T4 waits', pg.evaluate("() => [__gate, kpiTodo.pop, Swal.getTitle().textContent]"), [False, True, 'x'])
        pg.evaluate("() => Swal.close()"); pg.clock.run_for(1500); pg.wait_for_timeout(600); gone(pg); pg.evaluate("() => kpiTodoDue()"); pg.clock.run_for(500)
        # .946: the home card already lists the same work, so no popup over it; every other page gets a short notice, the box opens on the home page without the card (.966)
        C(E + "T4 no popup over the home card (.946)", pg.evaluate("() => [kpiTodo.pop, Swal.isVisible(), document.getElementById('dashKpi').getClientRects().length > 0, document.querySelectorAll('#dashKpi [data-k], #dashKpi [data-pk]').length > 0, document.getElementById('badgeKpi').textContent]"), [False, False, True, True, "13"])
        pg.evaluate("() => { switchTab('swaps'); }"); pg.clock.run_for(1500); pg.wait_for_timeout(400); gone(pg)
        pg.evaluate("() => { kpiTodo.popped = ''; try { localStorage.removeItem(kpiTodoKey()); } catch (e) {} kpiTodo.pop = true; kpiTodoDue(); }"); pg.clock.run_for(500)
        C(E + 'T4 other page = notice only (.966)', pg.evaluate("() => [kpiTodo.pop, Swal.isVisible(), ((document.getElementById('uiToast') || {}).textContent || '').startsWith('📌 มีงาน KPI ใหม่')]"), [False, False, True])
        pg.evaluate("() => { switchTab('dashboard'); if (!document.getElementById('t966')) { const c = document.createElement('style'); c.id = 't966'; c.textContent = '#dashKpi{display:none!important}'; document.head.appendChild(c); } }"); pg.clock.run_for(1500); pg.wait_for_timeout(400); gone(pg)
        pg.evaluate("() => { kpiTodo.popped = ''; try { localStorage.removeItem(kpiTodoKey()); } catch (e) {} kpiTodo.pop = true; kpiTodoDue(); }"); pg.clock.run_for(500)
        C(E + 'T4 popup', pg.evaluate("() => [kpiTodo.pop, Swal.getTitle().textContent, document.querySelectorAll('.swal2-popup .kp1-pop .kp1-todo-item').length, document.querySelector('.swal2-popup .kp1-pop').textContent.includes('ค้างประเมิน')]"), [False, '📌 งาน KPI ของคุณ 13 รายการ', 13, True])
        C(E + 'T5', pg.evaluate("() => ['badgeKpi', 'mBadgeKpi'].map(i => document.getElementById(i).textContent + document.getElementById(i).style.display)"), ['13', '13'])
        C(E + 'T10 popup', pg.evaluate(FIT), True)
        if a.shots: pg.wait_for_timeout(700); pg.screenshot(path=f'{a.shots}/921_popup_390.png')
        # T7: open the document of that month from the popup
        pg.click('.swal2-popup .kp1-pop [data-pk="no"]'); pg.clock.run_for(2000); pg.wait_for_timeout(300)
        C(E + 'T7 doc', pg.evaluate("() => { const c = document.querySelector('#kpiWrap .kp1-dcard[data-doc=\"no\"]'), r = c && c.getBoundingClientRect(); return [curTabName, kpiView, kpiYm.yBE + '-' + kpiYm.m, !!r && r.top >= 0 && r.top < innerHeight * .5]; }"), ['kpi', 'docs', '2569-12', True])
        gone(pg); pg.evaluate("() => { kpiTodo.pop = true; kpiTodoDue(); }"); pg.clock.run_for(500); C(E + 'T4 once', pg.evaluate("() => [kpiTodo.pop, Swal.isVisible()]"), [False, False])
        pg.evaluate("() => { kpiP1State.fixRequests[0].updated_at = 'again'; kpiTodo.pop = true; kpiTodoDue(); }"); pg.clock.run_for(500); C(E + 'T4 sent back = toast only (.946)', pg.evaluate("() => [Swal.isVisible() && !!document.querySelector('.swal2-popup .kp1-pop'), document.body.textContent.includes('มีงาน KPI ใหม่ 1 รายการ')]"), [False, True])
        pg.evaluate("() => { switchTab('kpi'); kpiView = 'docs'; renderKpi(); }"); pg.clock.run_for(1500); pg.wait_for_timeout(400); gone(pg)
        C(E + 'T4 no popup over the KPI pages (.946)', pg.evaluate("() => { kpiTodo.popped = ''; try { localStorage.removeItem(kpiTodoKey()); } catch (e) {} kpiTodo.pop = true; kpiTodoDue(); return [kpiTodo.pop, Swal.isVisible(), ((document.getElementById('uiToast') || {}).textContent || '').startsWith('📌 มีงาน KPI ใหม่ ' + kpiTodoRows(kpiTodoList().filter(x => !x.late), 1).length + ' รายการ') || [document.getElementById('uiToast').textContent, !!document.querySelector('#kpiWrap .kp1-td-h, #kpiWrap .kp1-one946')]]; }"), [False, False, True])
        pg.evaluate("() => { switchTab('dashboard'); if (!document.getElementById('t966')) { const c = document.createElement('style'); c.id = 't966'; c.textContent = '#dashKpi{display:none!important}'; document.head.appendChild(c); } }"); pg.clock.run_for(1500); pg.wait_for_timeout(400); gone(pg)
        pg.evaluate("() => { kpiTodo.popped = ''; try { localStorage.removeItem(kpiTodoKey()); } catch (e) {} kpiTodo.pop = true; kpiTodoDue(); }"); pg.clock.run_for(500)
        pg.click('.swal2-popup .kp1-pop [data-k="p1-td"][data-id]'); pg.clock.run_for(2000); pg.wait_for_timeout(300); C(E + 'T7 case', pg.evaluate("() => [!!document.querySelector('.swal2-popup, .kpi-sheet, #kpiWrap form, #kpiWrap [data-k=\"reg-close\"]') || kpiView]"), [True])
        end(pg, 'owner')
        pg = page('head'); C(E + 'T1 head', pg.evaluate(G), {'wait': ['pi', 'sepsis'], 'bf': ['_stemi', '_stroke', 'pi', 'risk']})
        pg.evaluate(JAN)
        for t, exp in (('2027-02-01', 0), ('2027-02-02', 1), ('2027-02-20', 1)):
            pg.clock.set_fixed_time(t + 'T10:00:00+07:00'); C(E + 'T2 ' + t, pg.evaluate("() => { const s = kpiP1State.submissions; kpiP1State.submissions = s.filter(x => x.perm_key !== '_stroke'); const L = kpiTodoList().filter(x => x.k === '_stroke' && /^due/.test(x.g)); kpiP1State.submissions = s; return [L.length, L.some(x => x.p < '2570-01')]; }"), [exp, False])
        end(pg, 'head')
        pg = page('nurse', '2027-01-29T10:00:00+07:00'); C(E + 'T1 nurse', pg.evaluate("() => kpiTodoList().map(x => [x.g, x.rec, x.t])"), [['fix', '3', '🔔 แจ้งแก้'], ['ev', '3', '⚠️ ค้างประเมินเดือนนี้ · อีก 2 วันสิ้นเดือน']])
        C(E + 'T13 month end popup', pg.evaluate("() => kpiTodoList().filter(x => !x.late).length"), 2)
        C(E + 'T6', pg.evaluate("() => kpiRows.map(r => /แจ้งแก้/.test(kpiRoTag(r)))"), [False, False, True, False])
        C(E + 'T4 bar on screen', pg.evaluate("() => { localStorage.clear(); switchTab('kpi'); kpiView = 'my'; renderKpi(); const f = Swal.fire; let n = 0; Swal.fire = () => { n++; }; const r = kpiTodoPop(); Swal.fire = f; return [r, n, JSON.parse(localStorage.getItem(kpiTodoKey())).length > 0]; }"), [True, 0, True])
        C(E + 'T9', pg.evaluate("""async () => { const q = []; kpiRows = null; kpiDaily = new Map(); kpiTodo.at = 0; kpiTodo.uid = ''; const T = { pi_records: [{ id: '3', an: 'A3', pt_name: 'x', nurse_id: __n[1], admit_date: '2026-12-06' }] };
          supabaseClient.from = t => { const c = [t], h = { get: (o, k) => k === 'then' ? (f, g) => { q.push(c.join(' ')); return Promise.resolve({ data: T[t] || [], error: null }).then(f, g); } : (...x) => { c.push(k + ':' + x.join(',')); return new Proxy({}, h); } }; return new Proxy({}, h); };
          await kpiTodoSync(); const a = q.length; await kpiTodoSync(); return [q.map(x => x.replace(__n[1], 'ME')), q.length === a, kpiTodoList().filter(x => x.g === 'ev').length, kpiRows]; }"""),
          [['pi_records select:*,[object Object] eq:org_owner_id,org-k eq:nurse_id,ME is:discharge_date, order:admit_date,[object Object] order:id range:0,999', 'pi_daily select:id,record_id,d eq:org_owner_id,org-k in:record_id,3 gte:d,2027-01-01'], True, 1, None])
        end(pg, 'nurse')
        for w, h in ((390, 844), (820, 1180), (1366, 768), (1920, 992)):
            for role in ('owner', 'head'):
                pg = page(role, w=w, h=h); pg.evaluate("() => { switchTab('kpi'); }"); pg.wait_for_timeout(300)
                for v in ('my', 'dash'):
                    if v == 'my' and role == 'head': continue
                    for dk in (False, True):
                        pg.evaluate("([v, d]) => { document.documentElement.classList.toggle('dk', d); kpiView = v; renderKpi(); }", [v, dk]); pg.clock.run_for(1500); pg.wait_for_timeout(200)
                        C(E + f'T10 {w} {role} {v} {dk}', pg.evaluate("() => [document.documentElement.scrollWidth <= innerWidth + 1, document.querySelectorAll('#kpiWrap .kp1-td-h, #kpiWrap .kp1-one946').length, [...document.querySelectorAll('#kpiWrap .kp1-todo-item')].every(e => e.scrollWidth <= e.clientWidth + 1)]"), [True, 1, True])
                        if a.shots: pg.screenshot(path=f"{a.shots}/921_{role}_{v}_{w}{'_dk' if dk else ''}.png")
                C(E + f'T11 {w} {role}', pg.evaluate("() => { const V = e => e && e.getClientRects().length > 0, t = document.querySelector('.kpi-head .sh-ttl').getBoundingClientRect(), top = document.elementFromPoint(t.left + t.width / 2, t.top + t.height / 2); return [[...document.querySelectorAll('[role=tablist]')].filter(e => V(e) && e.querySelector('[data-v=\"reg\"]')).length, !!top.closest('.sh-ttl') && !Swal.isVisible()]; }"), [1, True])
                if role == 'head':
                    pg.evaluate("() => { document.documentElement.classList.remove('dk'); kpiView = 'cfg'; renderKpi(); }"); pg.clock.run_for(500); pg.evaluate("() => { const d = document.querySelector('.kp1-dued'); d.open = true; d.scrollIntoView(); }")
                    C(E + f'T10 cfg {w}', pg.evaluate("() => [document.documentElement.scrollWidth <= innerWidth + 1, document.querySelectorAll('[data-due]').length]"), [True, 15])
                    if a.shots: pg.screenshot(path=f'{a.shots}/921_cfg_{w}.png')
                    pg.evaluate("() => { window.__up1 = null; supabaseClient.from = t => ({ upsert: async x => { if (t === 'kpi_doc_settings') __up1 = x; return { data: [x], error: null }; }, select: () => ({ eq: () => ({ maybeSingle: async () => ({ data: null, error: null }) }) }) }); document.querySelector('[data-due=\"dm\"]').value = 7; document.getElementById('kp1HeadDay').value = 6; document.querySelector('[data-k=\"cf-save\"]').click(); }"); pg.clock.run_for(2000); pg.wait_for_timeout(400)
                    C(E + f'T3 save {w}', pg.evaluate("() => __up1 && [__up1.extra_json.head_due_day || __up1.head_due_day, __up1.extra_json.due]"), [6, {'dm': [7, 0]}])
                end(pg, f'{role} {w}')
        br.close()
if fails: raise SystemExit('FAILED: ' + ', '.join(fails))
print('ALL KPI-921 CASES PASSED')
