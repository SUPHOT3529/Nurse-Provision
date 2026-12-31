#!/usr/bin/env python3
# .965 KPI documents: new layout of "ติดตามสถานะ" and "ล่าช้า & Audit" · Reviewer fixture, nothing leaves the page
# T1 every document is one row in the right state, the bar and legend add up to the rows, waiting on top, colours differ   T2 filter by state, by person, "ดูทั้งหมด"   T3 three views (steps, blocks, year), the choice is kept
# T4 a row opens that document   T5 old Drive file warns and has no link   T6 the owner of one document sees only that one, without the list of people   T7 no documents: the notice
# L1 the four figures equal the calculation, rows = people with work, the others by name   L2 tile filters people, a name opens the list   L3 to fix = returned + changed after approval + late discharge, the document opens in its own month   L4 events: filter, opens   L5 viewers   L6 names from data are never run as code
# W1 320-1920 wide, light and dark: nothing outside the page, no cut text, touch targets 44 px up to 1199   ·   Pass = "ALL TRACK-965 CASES PASSED" · --shots <folder>
import argparse, os, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium'); ap.add_argument('--shots', default='')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
rd = lambda f, n: re.search(n + r' = r"""(.*?)"""', open(os.path.join(here, f), encoding='utf-8').read(), re.S).group(1)
SETUP, DATA, CASE = rd('test_915_kpi_link.py', 'SETUP'), rd('test_928_admin_roles.py', 'DATA'), rd('test_934_person.py', 'CASE')
LIB = {k: open('/tmp/' + k, encoding='utf-8').read() for k in ('sweetalert2.all.min.js', 'jszip.min.js', 'html2canvas.min.js', 'jspdf.umd.min.js')}
MORE = r"""() => { const { H, O, N } = __p, T = d => d + 'T03:00:00Z', D = 'https://drive.google.com/file/d/x/view', u = (k, st, x) => Object.assign({ perm_key: k, period_key: kpiP1Pk(k, '2570-02'), status: st, version_no: 1, snapshot_json: {}, submitted_by: O, first_submitted_at: T('2027-02-20'), submitted_at: T('2027-02-20') }, x);
  Object.assign(kpiDocOwnersMap, { ic: [N], mr: [H] }); kpiTodoPop = () => {}; kpiFbarSync = async () => {}; kpiFsRun = async () => {};
  kpiP1State.submissions.push(u('dm', 'waiting'), u('sepsis', 'rejected', { reject_reason: '<img src=x onerror="window.__x=1">ตัวหารผิด', reviewed_at: T('2027-02-21'), drive_url: D }), u('pi', 'approved', { submitted_by: N, reviewed_at: T('2027-02-21'), drive_url: D }), u('no', 'sent', { submitted_by: N, reviewed_at: T('2027-02-21'), central_sent_at: T('2027-02-22'), drive_url: D }), u('stat', 'approved', { data_changed_after_approve: true, reviewed_at: T('2027-02-21'), drive_url: D }));
  const e = (id, k, p, t, by, r) => ({ id, perm_key: k, period_key: p, event_type: t, actor_nurse: by, created_at: `2027-02-0${id}T03:00:00Z`, detail_json: r ? { reason: r, version_no: 2 } : {} }); kpiP1State.events = [e(9, 'dm', '2570-01', 'submit', O), e(8, 'pi', '2570-01', 'approve', H), e(7, 'sepsis', '2569-12', 'reject', H, '<img src=x onerror="window.__x=1">')];
  kpiRows[0].pt_name = '<img src=x onerror="window.__x=1">'; Object.assign(kpiRows[2], { discharge_date: '2027-02-01', discharge_logged_at: null });
  kpiAlLoad = () => {}; const v = (nid, k, n, c) => ({ nid, by: '', k, n, case: c, at: T('2027-02-25'), last: T('2027-02-25') }); kpiAl.org = currentOrgOwnerId; kpiAl.err = ''; kpiAl.L = [v(O, 'case', 2, 'c1'), v(O, 'xls', 1, null), v(N, 'case', 1, 'c3')];
  window.G = d => { const s = kpiP1SubFor(d.key, kpiP1Pk(d.key, kpiP1PeriodKey())); return !s ? 'dr' : s.data_changed_after_approve ? 'chg' : { waiting: 'wait', rejected: 'rej', approved: 'ok', sent: 'sent' }[s.status]; }; window.$$ = q => [...document.querySelectorAll('#kpiWrap ' + q)];
  window.GO = async (r, k, sub, y, m) => { currentLocalUser = { id: r, role: r, username: r, active: true, nurseId: k ? __p[k] : null }; kpiYm = { yBE: y || 2570, m: m || 2 }; kpiView = 'docs'; kpiGv = '_ind_docs'; kpiP1State.docSub = sub; await renderKpi(); }; }"""
FIT = r"""() => { const L = [], q = document.createRange(); for (const e of $$('.g5-ph .g5-mo > *')) { q.selectNodeContents(e); if (e.offsetWidth && q.getBoundingClientRect().width > e.getBoundingClientRect().width + .4) L.push('month ' + e.textContent); } if (document.documentElement.scrollWidth > innerWidth) L.push('page ' + document.documentElement.scrollWidth); for (const e of $$('.g5 *')) { if (!e.offsetWidth || e.closest('.g5-sc,[aria-hidden=true]')) continue; const r = e.getBoundingClientRect(); if ((r.right > innerWidth + 1 || r.left < -1) && !(e.closest('.gx-yr') && $$('.gx-yr').some(y => [y, y.parentElement].some(q => /auto|scroll/.test(getComputedStyle(q).overflowX) && q.getBoundingClientRect().right <= innerWidth + 1)))) L.push('outside ' + (e.className || e.tagName)); if (e.matches('h3,.kp1-chip,.g5-ti b,.g5-k,.g5-p .q,.g5-tb button,.gx-seg button,.g5-e a,.g5-f em') && e.scrollWidth > e.clientWidth + 1) L.push('cut ' + e.textContent.slice(0, 24)); }
  if (innerWidth < 1200) for (const e of $$('.g5 button,.g5 a')) { if (!e.offsetWidth || e.matches('.g5-bar button') || e.closest('.gx-yr')) continue; const h = (e.matches('.g5-n') ? e.closest('.g5-r') : e).getBoundingClientRect().height; if (h < 43.5) L.push('small ' + (e.className || e.textContent) + ' ' + Math.round(h)); } return [...new Set(L)]; }"""
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'T965_FAIL {n} expected {exp}')
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '
        cx = br.new_context(viewport={'width': 1366, 'height': 768}, timezone_id='Asia/Bangkok'); pg = cx.new_page(); pg.clock.install(time='2027-02-25T10:00:00+07:00'); errs = []; pg.on('pageerror', lambda e: errs.append(str(e)))
        def route(r):
            u = r.request.url
            for k, v in LIB.items():
                if k in u: return r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=v)
            r.continue_() if u.startswith(('file:', 'data:', 'blob:')) else r.abort()
        pg.route('**/*', route); pg.goto('file://' + path); pg.wait_for_timeout(1500); ev = pg.evaluate; W = lambda t=350: pg.wait_for_timeout(t)
        if not ev("() => !!(window.gx || document.getElementById('gxKpi')) && [...document.scripts].some(s => s.textContent.includes('function stPage()'))"): print('T965_FAIL not in this build'); fails.append('T0'); break
        ev(SETUP, ['head', False, {}]); ev(DATA); ev(CASE); ev(MORE); ev("() => switchTab('kpi')"); W()
        go = lambda *x: (ev("x => GO(...x)", list(x)), W(500)); tap = lambda q: (ev("q => $$(q)[0].click()", q), W()); shot = lambda n: a.shots and pg.screenshot(path=os.path.join(a.shots, n + '.png'), full_page=True)
        # documents
        go('head', 'H', 'status'); C(E + 'T1 rows', ev("() => [$$('.g5-r').length, KPI_P1_DOCS.every(d => $$(`.g5-r[data-doc=\"${d.key}\"].v-${G(d)}`).length === 1), $$('.g5-bar button').every(b => +b.textContent === KPI_P1_DOCS.filter(d => G(d) === b.dataset.v).length), $$('.g5-bar button').reduce((s, b) => s + +b.textContent, 0), $$('.g5-r')[0].dataset.doc, $$('.g5-st h3')[0].textContent, new Set($$('.g5-bar button').map(b => getComputedStyle(b).backgroundColor)).size === $$('.g5-bar button').length]"), [12, True, True, 12, 'dm', 'อนุมัติแล้ว 2 จาก 12 ชุด', True]); shot('status')
        C(E + 'T1 step track', ev("() => ['dm', 'sepsis', 'pi', 'no'].map(k => $$(`.g5-r[data-doc=${k}] .g5-t > span`).map(e => e.className || '-').join('|').slice(0, 14))"), ['ok|ok|now w', 'ok|ok|bad', 'ok|ok|ok|now c', 'ok|ok|ok|ok'])
        for g in ('wait', 'rej', 'chg', 'ok', 'sent', 'dr'): tap(f'.g5-k[data-v={g}]'); C(E + 'T2 ' + g, ev("g => [$$('.g5-r').length === KPI_P1_DOCS.filter(d => G(d) === g).length, $$('.g5-r').every(e => e.classList.contains('v-' + g))]", g), [True, True])
        tap('.g5-k[data-v=""]'); C(E + 'T2 people', ev("() => $$('.g5-o').reduce((s, b) => s + +b.querySelector('b').textContent.split('/')[1], 0)"), 12)
        for i in range(ev("() => $$('.g5-o').length")): ev("i => $$('.g5-o')[i].click()", i); W(200); C(E + f'T2 person {i}', ev("() => { const b = $$('.g5-o.on')[0]; return $$('.g5-r').length === +b.querySelector('b').textContent.split('/')[1]; }"), True); tap('.g5-o.on')
        tap('[data-gx=sv][data-v=board]'); C(E + 'T3 blocks', ev("() => [$$('.g5-col').length, $$('.g5-col .g5-r').length, $$('.g5-col h4 span:last-child').map(e => +e.textContent), localStorage.getItem('smnc_gx_sv')]"), [5, 12, [7, 1, 2, 1, 1], 'board']); shot('blocks')
        tap('[data-gx=sv][data-v=year]'); C(E + 'T3 year', ev("() => [$$('.g5 .gx-yr tbody tr').length >= 12, $$('.g5 [data-gx=ym]').length, $$('.g5 [data-gx=sym]').length > 0]"), [True, 0, True]); ev("() => $$('.g5 [data-gx=sym]').find(b => +b.dataset.m === 1).click()"); W(700); C(E + 'T3 a month of the year', ev("() => [kpiYm.m, kpiP1State.docSub, $$('.g5-r').length, document.documentElement.classList.contains('gx-lock')]"), [1, 'status', 12, False])
        go('head', 'H', 'status'); C(E + 'T5', ev("() => ['pi', 'no', 'sepsis', 'stat', 'dm'].map(k => [$$(`.g5-r[data-doc=${k}] a[href*='drive.google']`).length, /ฉบับเก่า ห้ามใช้/.test($$(`.g5-r[data-doc=${k}]`)[0].textContent)])"), [[1, False], [1, False], [0, True], [0, True], [0, False]])
        tap('.g5-r[data-doc=pi] .g5-n'); C(E + 'T4', ev("() => [kpiP1State.docSub, $$('.gx-di .gx-on').map(e => e.dataset.doc)[0]]"), ['hub', 'pi'])
        go('nurse', 'O', 'status'); C(E + 'T6', ev("() => [$$('.g5-r').map(e => e.dataset.doc).sort().join(), $$('.g5-o').length, $$('.g5-st h3')[0].textContent]"), ['dm,sepsis,stat', 0, 'อนุมัติแล้ว 0 จาก 3 ชุด'])
        go('nurse', 'O', 'errors'); C(E + 'T6 nurse has no late page', ev("() => $$('.g5-lt').length"), 0); ev("() => { window.__o = kpiDocOwnersMap; kpiDocOwnersMap = {}; }"); go('nurse', 'O', 'status'); C(E + 'T7', ev("() => [$$('.g5-r').length, document.getElementById('kpiWrap').textContent.includes('ยังไม่มีเอกสารที่คุณรับผิดชอบ')]"), [0, True]); ev("() => { kpiDocOwnersMap = __o; }")
        # late and audit
        for r, k in (('admin', None), ('head', 'H')):
            go(r, k, 'errors'); W(400); C(E + f'L1 {r}', ev("() => { const L = kpiPfCalc(kpiPf, 2570), s = k => L.reduce((a, w) => a + w[k], 0), A = L.filter(w => w.jobs || w.L.length), z = ($$('.g5-z')[0] || {}).textContent || ''; return [['err', 'late', 'chg'].map(k => +$$(`.g5-ti[data-v=${k}] b`)[0].textContent - s(k)), $$('.g5-ti b')[0].textContent === Math.round((s('jobs') - s('late')) / s('jobs') * 100) + '%', $$('.g5-p').length === A.length && A.length > 0, L.filter(w => !A.includes(w)).every(w => z.includes(kpiNm(w.n.id)))]; }"), [[0, 0, 0], True, True, True])
        shot('late'); tap('.g5-ti[data-v=err]'); C(E + 'L2 filter', ev("() => $$('.g5-p').length === kpiPfCalc(kpiPf, 2570).filter(w => w.err).length"), True); tap('.g5-ti[data-v=err]'); tap('.g5-p'); C(E + 'L2 list', ev("() => { const b = $$('.g5-p[aria-expanded=true]'); return b.length === 1 && $$('.g5-x .kpf-i').length === kpiPfCalc(kpiPf, 2570).find(w => String(w.n.id) === b[0].dataset.v).L.length; }"), True); tap('.g5-p[aria-expanded=true]')
        tap('[data-gx=lt][data-v=fix]'); C(E + 'L3', ev("() => { const n = kpiP1State.submissions.filter(s => s.status === 'rejected' || s.data_changed_after_approve).length, d = kpiRows.filter(r => kpiP1LateDcDays(r) >= 7).length; return [n, d > 0, $$('.g5-f').length === n + d, $$('[data-gx=lt][data-v=fix]')[0].textContent === `ต้องตามแก้ ${n + d}`]; }"), [2, True, True, True])
        tap('[data-gx=lt][data-v=ev]'); C(E + 'L4', ev("() => $$('.g5-ev > button').length"), 3); tap('[data-gx=le][data-v=reject]'); C(E + 'L4 filter', ev("() => $$('.g5-ev > button').map(b => b.dataset.v)"), ['sepsis']); tap('.g5-ev > button'); W(600); C(E + 'L3 L4 opens in its month', ev("() => [kpiP1State.docSub, kpiYm.yBE, kpiYm.m, $$('.gx-di .gx-on').map(e => e.dataset.doc)[0]]"), ['hub', 2569, 12, 'sepsis'])
        go('head', 'H', 'errors'); tap('[data-gx=lt][data-v=al]'); C(E + 'L5', ev("() => $$('#kpiAlBox .g5-a em').map(e => e.innerText.replace(/\\s+/g, ' '))"), ['เปิดเคส 1 Excel 1', 'เปิดเคส 1']); tap('#kpiAlBox .g5-a'); C(E + 'L5 list', ev("() => $$('#kpiAlBox .kpf-i').length"), 2)
        C(E + 'L6', ev("() => [window.__x || 0, $$('.g5 img').length]"), [0, 0])
        # widths
        for dk in (0, 1):
            ev("d => { document.documentElement.classList.toggle('dk', !!d); }", dk)
            for w in (320, 390, 768, 1024, 1280, 1366, 1920) if dk == 0 else (390, 1366):
                pg.set_viewport_size({'width': w, 'height': 800}); out = {}
                for sub, k, vs in (('status', 'sv', ('step', 'board', 'year')), ('errors', 'lt', ('fix', 'ev', 'al'))):
                    go('head', 'H', sub)
                    for v in vs: tap(f'[data-gx={k}][data-v={v}]'); out[v] = ev(FIT); shot(f'{"dk_" if dk else ""}{v}_{w}')
                C(E + f'W1 {"dark" if dk else "light"} {w}', {k: v for k, v in out.items() if v}, {})
        C(E + 'errors', errs, []); br.close()
if fails: raise SystemExit('FAILED: ' + ', '.join(fails))
print('ALL TRACK-965 CASES PASSED')
