#!/usr/bin/env python3
# .940 yearly backup and KPI figures · Reviewer fixture (fake data · no network)
# F1 yearly backup reads the whole year from the database (records, daily entries, fix requests, documents), more than one page, not from the rows on screen
# F2 nothing is marked as backed up when rows are missing, change meanwhile, Drive gives no link or the database is old   F3 purge offers only years with a check
# F4 Stroke COC % ignores patients still in the ward   F5 Palliative year total counts a person once, hand-typed extra cases stay   F6 same monthly figures for head and nurse
# F7 a cleared Service Profile field stays empty   F8 COC of Stroke cases reaches the Palliative and DM documents   F9 one goal per indicator on the page
# F10 no data is "–" or "ไม่มีข้อมูล" without a colour, real zero keeps its colour   F11 months without a roster are not staff shortage   F12 the Service Profile PDF is never cut inside a line or a row
# Pass = "ALL KPI-940 CASES PASSED"
import argparse, os, sys, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []
swal = open('/tmp/sweetalert2.all.min.js', encoding='utf-8').read() if os.path.exists('/tmp/sweetalert2.all.min.js') else ''
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'K940_FAIL {n} expected {exp}')
SETUP = r"""(role) => { const g = document.getElementById('authGate'); if (g) g.style.display = 'none';
  const hd = state.nurses.find(x => isHeadRole(x)), ns = state.nurses.filter(x => !isHeadRole(x));
  currentLocalUser = role === 'head' ? { id: 'u1', role: 'head', nurseId: hd.id, active: true, username: 'h' } : { id: 'u2', role: 'nurse', nurseId: ns[0].id, active: true, username: 'n' };
  window.shouldForcePwChange = () => false; currentUser = { id: currentLocalUser.id }; currentOrgOwnerId = 'org-k'; window.__n = ns.map(x => x.id);
  kpiP1SyncCloud = async () => kpiP1State; kpiRtStart = () => {}; kpiLoad = async () => { kpiRows = kpiRows || []; }; persistAll = async () => {}; try { localStorage.clear(); } catch (e) {} state.orgInfo = Object.assign({}, state.orgInfo, { kpiDocs: {} });
  window.mk = (id, ad, dc, dz, x) => Object.assign({ id, an: 'AN' + id, hn: 'HN' + id, pt_name: 'ผู้ป่วยทดสอบ ' + id, admit_date: ad, discharge_date: dc, nurse_id: __n[0], diseases: dz, hapi: {}, new_status: 'ติดตามอยู่', braden: null }, x || {});
  // fake server: tables with paging and filters
  window.__up = []; window.__gd = []; window.__err = {}; window.__T = { pi_daily: [], kpi_case_fix_requests: [], kpi_doc_submissions: [], kpi_service_profile_yearly: [], pi: [] };
  const Q = rows => { let R = rows.slice(), lo = 0, hi = 999; const q = { select: () => q, order: () => q, eq: (k, v) => { R = R.filter(x => x[k] === undefined || x[k] === v); return q; }, in: (k, L) => { R = R.filter(x => L.includes(x[k])); return q; }, gte: () => q, or: () => q, lte: () => q,
      range: (a, b) => { lo = a; hi = Math.min(b, a + 999); return q; }, then: (f, g) => Promise.resolve({ data: R.slice(lo, hi + 1), error: null, count: R.length }).then(f, g) }; return q; };
  window.__sig = fy => { const l = `${fy - 544}-10-01`, h = `${fy - 543}-09-30`, P = __T.pi.filter(r => r.discharge_date >= l && r.discharge_date <= h).map(r => r.id), n = t => __T[t].filter(x => P.includes(x.record_id || x.case_id)).length; return { fy_be: fy, cases: P.length, days: n('pi_daily'), fixes: n('kpi_case_fix_requests'), sig: 's' + JSON.stringify([P.length, n('pi_daily'), n('kpi_case_fix_requests'), __T.v || 0]) }; };
  supabaseClient = { from: t => Object.assign(Q(__T[t] || []), { upsert: async p => { __up.push(JSON.parse(JSON.stringify(p))); return { error: null }; } }),
    rpc: (f, p) => f === 'pi_read' ? Q(__T.pi.filter(r => (!r.discharge_date || r.discharge_date >= p.p_lo || r.admit_date >= p.p_lo) && r.admit_date <= p.p_hi)) : Promise.resolve(f === 'kpi_sp_archive_sig' ? (__err.old ? { data: null, error: { code: 'PGRST202', message: 'Could not find the function' } } : { data: __sig(p.p_fy_be), error: null }) : f === 'kpi_doc_data_get' && window.__arc ? { data: { sepsis: { v: '1f', full: true, data: { sepsis: {} } } }, error: null } : { data: null, error: null }) };
  gdReady = () => true; gdUpload = async (b, fn) => { __gd.push(JSON.parse(await b.text())); if (__err.change) __T.v = (__T.v || 0) + 1; return __err.nolink ? {} : { url: 'https://drive.google.com/file/d/x/view' }; };
  kpiRows = []; kpiDaily.clear(); kpiYm = { yBE: 2570, m: 2 }; kpiView = 'dash'; kpiGv = 'all'; }"""
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '
        def page(role='head', w=1366):
            pg = br.new_page(viewport={'width': w, 'height': 860}, timezone_id='Asia/Bangkok'); pg.clock.install(time='2027-02-20T10:00:00+07:00')
            pg.route('**/*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=swal) if swal and 'sweetalert2' in r.request.url else r.continue_() if r.request.url.startswith('file:') else r.abort())
            pg.errs = []; pg.on('pageerror', lambda e: pg.errs.append(str(e)))
            pg.goto('file://' + path); pg.clock.run_for(1500); pg.evaluate(SETUP, role); pg.evaluate("() => switchTab('kpi')"); pg.clock.run_for(1200); return pg
        def draw(pg): pg.evaluate("async () => { await renderKpi(); }"); pg.clock.run_for(500)
        def swals(pg): pg.evaluate("() => { try { Swal.close(); } catch (e) {} }"); pg.clock.run_for(700)
        # F1 – F3
        pg = page()
        pg.evaluate(r"""() => { const T = __T; for (let i = 0; i < 1100; i++) { const d = String(1 + i % 28).padStart(2, '0'); T.pi.push(mk('p' + i, `2024-03-${d}`, `2024-04-${d}`, [])); T.pi_daily.push({ id: 'd' + i, record_id: 'p' + i, d: `2024-03-${d}` }); }
          T.pi.push(mk('in', '2024-09-20', null, []), mk('next', '2024-11-01', '2024-11-09', [])); T.kpi_case_fix_requests.push({ id: 1, case_id: 'p3', perm_key: 'pi' }); T.kpi_doc_submissions.push({ perm_key: 'pi', fy_be: 2567 }, { perm_key: 'pi', fy_be: 2570 });
          kpiRows = [mk('now', '2027-02-01', null, [])]; }""")
        def archive():
            pg.evaluate("() => { __up.length = 0; __gd.length = 0; window.__arc = 1; window.__a = kpiSpArchiveBackup(); }"); pg.clock.run_for(600)
            pg.evaluate("() => { document.getElementById('sp_arc_fy').value = '2567'; document.querySelector('.swal2-confirm').click(); }")
            for _ in range(12): pg.clock.run_for(300); pg.wait_for_timeout(60)
            t = pg.evaluate("() => (document.querySelector('.swal2-popup') || {}).innerText || ''"); r = pg.evaluate("() => [__gd.map(x => [x.patients_count, (x.daily || []).length, (x.fix_requests || []).length, (x.submissions || []).length, Object.keys(x.documents || {})]), __up.map(x => [x.fy_be, x.metrics_json.archived, x.metrics_json.archived_cases, !!(x.metrics_json.archive || {}).sig])]"); swals(pg); return r, t
        C(E + 'F1 whole year', archive()[0], [[[1101, 1100, 1, 1, ['sepsis']]], [[2567, True, 1101, True]]])
        for k, w in (('change', 'กดแบ็กอัปอีกครั้ง'), ('nolink', 'ไม่ได้รับลิงก์'), ('old', 'ฐานข้อมูลยังไม่อัปเดต')):
            pg.evaluate("k => { __err = { [k]: 1 }; }", k); r, t = archive(); C(E + f'F2 {k}', [r[1], w in t], [[], True])
        pg.evaluate("() => { __err = {}; window.__o = __sig; __sig = fy => Object.assign(__o(fy), { days: 1101 }); }"); r, t = archive(); C(E + 'F2 missing rows', [r, 'ไม่ครบ' in t], [[[], []], True])
        pg.evaluate("() => { kpiP1State.spYearly = [{ fy_be: 2566, metrics_json: { archived: true, archive_drive_url: 'u' } }, { fy_be: 2567, metrics_json: { archived: true, archive_drive_url: 'u', archive: { sig: 'x' } } }]; window.__cu = currentLocalUser; currentLocalUser = { id: 'u-a', role: 'admin', nurseId: null, active: true, username: 'a' }; window.__a = kpiSpPurgeOldData(); }"); pg.clock.run_for(600)
        C(E + 'F3', pg.evaluate("() => [...document.querySelectorAll('#sp_prg_fy option')].map(o => o.value)"), ['2567']); swals(pg); pg.evaluate("() => { currentLocalUser = __cu; }")
        pg.evaluate("() => { window.__arc = 0; kpiDocCloud = { mode: '', key: '', P: {}, at: Date.now(), busy: null }; }")
        # F4
        coc = 'ส่งต่อเยี่ยมบ้าน (COC)'
        C(E + 'F4', pg.evaluate("c => { const st = (x, dc) => ({ hapi: { stroke: { coc: x }, dc: { reason: dc || '' } } }); kpiRows = [mk('a', '2027-02-01', null, ['_stroke'], st(c)), mk('b', '2027-02-02', '2027-02-08', ['_stroke'], st(c, 'เสียชีวิต')), mk('c', '2027-02-02', '2027-02-08', ['_stroke'], st('นัด F/U ติดตามต่อ'))]; const x = kpiStrokeCalcRange(kpiRange(kpiYm)); kpiRows.push(mk('d', '2027-02-03', '2027-02-09', ['_stroke'], st(c))); return [x.cocSent, x.cocPct, kpiStrokeCalcRange(kpiRange(kpiYm)).cocPct]; }", coc), [2, 0, 50])
        # F5: one person 5 months + one person 1 month, February document has 2 more typed by hand
        C(E + 'F5', pg.evaluate(r"""() => { const h = y => ({ hapi: { pc: { dx: 'cancer', acp: y, opioid: 'Y', coc: 'N' } } }); kpiRows = [mk('a', '2026-10-05', null, ['_pc'], h('Y')), mk('b', '2026-12-05', '2026-12-09', ['_pc'], h('N'))]; const s = kpiDocStore(), M = {};
          [10, 11, 12, 1, 2].forEach(m => { M[m] = kpiDocAutoPcMonth(2570, m); }); s.pc = { 2570: { months: M } }; state.orgInfo.kpiDocs = s; const f = () => { const D = kpiWardDocStats(kpiYm).pc; return [D.all, D.acp, D.opioid, D.acpPct, D.monthly.reduce((a, x) => a + x.v, 0)]; }; const x = f(); M[2].cancer += 2; const y = f(); kpiRows = []; return [x, y, f()]; }"""), [[2, 1, 2, 50, 6], [4, 1, 2, 25, 8], [8, 5, 6, 63, 8]])
        # F8
        C(E + 'F8', pg.evaluate("c => { kpiRows = [mk('a', '2027-02-01', '2027-02-09', ['_stroke', '_pc', '_dm'], { hapi: { stroke: { coc: c, palli: 'Y' } } }), mk('b', '2027-02-01', '2027-02-09', ['_stroke', '_pc', '_dm'], { hapi: { stroke: { coc: 'ส่งเข้า IMC' } } })]; return [kpiDocAutoPcMonth(2570, 2).coc, kpiDocDmAutoMonth(2570, 2).visitSent]; }", coc), [1, 1])
        # F7
        pg.evaluate("() => { kpiRows = []; kpiP1State.spYearly = [{ fy_be: 2570, metrics_json: { hapi: 2, satisfy: 85, fall: 1, keep: 1, ind: { hapi: 2, satisfy: 85, fall: 1 } } }]; __up.length = 0; window.__e = kpiSpEditModal(); }"); pg.clock.run_for(600)
        pg.evaluate("() => { ['satisfy', 'hapi'].forEach(k => { document.getElementById('sp_in_' + k).value = ''; }); document.querySelector('.swal2-confirm').click(); }"); pg.clock.run_for(900); pg.wait_for_timeout(80); swals(pg)
        C(E + 'F7', pg.evaluate("() => { const m = __up[0].metrics_json; return [m.hapi, m.satisfy, m.fall, m.keep, m.ind]; }"), [None, None, '1', 1, {'fall': '1'}])
        # F9 F10
        cards = r"""() => Object.fromEntries([...document.querySelectorAll('.ksum-card .ksum-m')].map(m => [m.closest('.ksum-card').querySelector('header b').innerText.slice(0, 12) + '|' + m.querySelector('small').innerText, [m.querySelector('b').innerText, m.querySelector('b').className.trim()]]))"""
        pg = page(); pg.evaluate("() => { kpiP1State.sumOpen = true; }"); draw(pg); G = pg.evaluate(cards)
        C(E + 'F10 empty coloured', [k for k, v in G.items() if v[1]], []); C(E + 'F10 empty cards', len(G) > 40 and sum(v[0] == '–' for v in G.values()) >= 25, True)
        C(E + 'F11 empty', pg.evaluate("() => { const t = document.querySelector('.kcor').innerText; return [/สมดุล|ขาดสะสม/.test(t), [...document.querySelectorAll('.kcor-t tbody tr')].map(r => r.children[3].innerText).join('')]; }"), [False, '––––––'])
        for g in ('pi', '_stroke', '_stemi'):
            pg.evaluate("g => { kpiGv = g; }", g); draw(pg); C(E + f'F10 {g}', pg.evaluate("() => [...document.querySelectorAll('.kd-card')].filter(c => /ตามเป้า|ผ่านทุก/.test(c.innerText) || ['#2ec4b6'].includes(c.style.getPropertyValue('--kc'))).length"), 0)
        pg.evaluate(r"""() => { kpiGv = 'all'; const s = kpiDocStore(); s.sepsis = { '2570-02': Array.from({ length: 10 }, (_, i) => ({ id: 's' + i, dxType: 'sepsis', lactateOk: 1, hcOk: 1, atbOk: i > 0, nssNoContraOk: 1 })) }; s.no = { 2570: { 2: { med: 0 } } }; s.pc = { 2570: { months: { 2: { cancer: 2, acp: 1 } } } };
          state.orgInfo.kpiDocs = s; kpiRows = [mk('x', '2027-02-02', null, [])]; }"""); draw(pg); G = pg.evaluate(cards)
        f = lambda n, t: next(v for k, v in G.items() if k.endswith('|' + n) and t in k)
        C(E + 'F9 bundle / ACP', [f('ครบ Bundle', 'ผู้ป่วยติด'), f('มี ACP', 'Pall')], [['90%', 'bad'], ['50%', 'bad']])
        C(E + 'F9 ring', pg.evaluate("() => [...document.querySelectorAll('.ksum-card .kd-ring')].map(x => x.innerText).filter(x => /Bundle/.test(x)).map(x => /เป้า 100%/.test(x))"), [True])
        C(E + 'F9 HAPI one goal', pg.evaluate("() => { const B = kpiSpBaseData(); return [KPI_GOAL.hapi, B.indicators.find(x => x.k === 'hapi').t, KPI_COND_CATALOG.find(x => x.id === 'pi').items[0].goal, (B.text.process.match(/HAPI[^)]*/) || [])[0]]; }"), [2, '≤ 2', '≤ 2 : 1,000 วันนอน', 'HAPI≤2'])
        C(E + 'F10 real zero', [f('MED ERROR', 'คุณภาพ'), f('FALLING', 'คุณภาพ'), f('แผลใหม่ในหอ', 'แผลกด')], [['0 ครั้ง', 'ok'], ['–', ''], ['0 ราย', 'ok']])
        C(E + 'errors', pg.errs, [])
        # F6
        for role in ('head', 'nurse'):
            pg = page(role); C(E + f'F6 {role}', pg.evaluate("() => { kpiSeeAll = true; kpiRows = [mk('a', '2027-02-01', null, []), mk('b', '2027-02-27', null, []), mk('c', '2027-02-02', '2027-02-05', [], { discharge_logged_at: '2027-02-06T03:00:00Z' })]; kpiDaily.clear(); [['a', 1], ['c', 2]].forEach(([r, i]) => kpiDailyPut({ id: 'd' + i, record_id: r, d: '2027-02-03' })); kpiWardSumCache['2027-02-01|2027-02-28'] = { daily: { done: 2, need: 3 } }; const m = kpiP1MonDisc(kpiYm); return [m.done, m.need, m.on, m.dc]; }"), [2, 2, 1, 1])
        # F12: every page length, cuts compared with the lines and rows of the document itself
        pg = page()
        C(E + 'F12', pg.evaluate(r"""async () => { const bad = []; let cuts = 0; window.html2canvas = () => {};
          for (const extra of [0, 3, 7, 12, 20, 33]) { const L = []; let W = 0, H = 0; const hs = [];
            kpiShot = async (el, o) => { if (o.onclone) o.onclone(document, el); const r = el.getBoundingClientRect(); W = r.width; H = r.height; const g = document.createRange(), t = document.createTreeWalker(el, NodeFilter.SHOW_TEXT);
              while (t.nextNode()) { if (!t.currentNode.data.trim()) continue; const tr = t.currentNode.parentElement.closest('tr'); if (tr) { const q = tr.getBoundingClientRect(); L.push([q.top - r.top, q.bottom - r.top]); } else { g.selectNodeContents(t.currentNode); for (const q of g.getClientRects()) if (q.width) L.push([q.top - r.top, q.bottom - r.top]); } }
              const c = document.createElement('canvas'); c.width = Math.round(W); c.height = Math.round(H); return c; };
            window.jspdf = { jsPDF: function () { this.addPage = () => {}; this.addImage = (a, b, c, d, w, h) => hs.push(h * W / w); this.output = () => new Blob(['x']); } };
            kpiP1State.spYearly = [{ fy_be: 2570, metrics_json: { text: { context: Array.from({ length: extra + 1 }, (_, i) => 'บรรทัด ' + i).join('\n') } } }];
            kpiFsWin = []; await kpiSpExportPdf(true); await kpiFsWin[0].make(); let y = 0; if (Math.abs(hs.reduce((a, b) => a + b, 0) - H) > 3) bad.push(['length', extra]);
            hs.slice(0, -1).forEach(h => { y += h; cuts++; L.forEach(q => { if (q[0] < y - 2 && q[1] > y + 2) bad.push([extra, Math.round(y), q.map(Math.round)]); }); }); }
          return [bad.slice(0, 3), cuts >= 6]; }"""), [[], True])
        C(E + 'errors 2', pg.errs, []); br.close()
if fails: print(f'{len(fails)} FAILED: {fails[:12]}'); sys.exit(1)
print('ALL KPI-940 CASES PASSED')
