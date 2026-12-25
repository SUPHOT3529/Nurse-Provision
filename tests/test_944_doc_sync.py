#!/usr/bin/env python3
# .944 what the document owner types is complete and correct in the draft (the file the head checks and the ward sends) · Reviewer fixture (fake patients)
# D1 every field of every monthly form: save, open again = same value, and the value is printed in the draft   D2 empty = "–", never 0   D3 Med Error / Falling / HAI go to the right risk level, HAI asks for a check
# D4 Sepsis discharge detail and Phlebitis (no invented date or level) reach the draft   D5 STEMI %: cases without an answer are not counted   D6 medical record: typing and switching quarter at once keeps the quarter
# D7 one save button per form, no sideways scroll   D8 the Stroke / STEMI list on a phone is not blank
# D10 (.945) the Sepsis and risk dialogs and the Stroke / STEMI forms: no box outside the window, boxes in one row start at the same height, phone boxes at least 40 px; every Sepsis answer survives save and open again
# Pass = "ALL KPI-944 CASES PASSED"
import argparse, os, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
src = lambda f: open(os.path.join(here, f), encoding='utf-8').read()
SETUP = re.search(r'SETUP = r"""(.*?)"""', src('test_915_kpi_link.py'), re.S).group(1).replace('own = { sepsis:', 'own = { risk: [__n[0]], mr: [__n[0]], sepsis:')
LIB = {k: open('/tmp/' + k, encoding='utf-8').read() for k in ('sweetalert2.all.min.js', 'jszip.min.js', 'html2canvas.min.js', 'jspdf.umd.min.js')}
SAVE = {'ic': 'doc-ic-save', 'no': 'doc-no-save', 'stat': 'doc-stat-save', 'risk': 'doc-risk-save-m', 'dm': 'doc-dm-save', 'pc': 'doc-pc-save', 'mr': 'doc-mr-save'}
DATA = r"""() => { kpiYm = kpiNowYm(); kpiDailyOk = true; kpiDaily = new Map(); state.orgInfo.ward = 'หอทดสอบ'; window.W = ms => new Promise(r => setTimeout(r, ms));
  window.FORM = async t => { kpiGv = '_ind_docs'; kpiView = 'docs'; kpiP1State.docSub = 'forms'; kpiDocTab = t; await renderKpi(); await W(80); }; window.SHUT = () => { try { Swal.close(); } catch (e) {} };
  window.EL = () => [...document.querySelectorAll('.kdoc-page .kdoc-sec input, .kdoc-page .kdoc-sec select, .kdoc-page .kdoc-sec textarea')].filter(e => e.id && !e.readOnly && !e.disabled);
  window.PUT = (e, v) => { e.value = v; ['input', 'change'].forEach(t => e.dispatchEvent(new Event(t, { bubbles: true }))); };
  window.DRAFT = async k => { const j = kpiFsPlan(kpiFyOf(kpiYm)).find(j => j.pk === k && /kpiSendRun/.test(String(j.run)) && j.ym.m === kpiYm.m); const f = await kpiFsGrab(j); return (await f.html()).join('\n').replace(/<style[\s\S]*?<\/style>/g, ' ').replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' '); }; }"""
FILL = r"""async ([t, save]) => { await FORM(t); let n = 211; const o = {};
  EL().forEach((e, i) => { let v; if (e.tagName === 'SELECT') { const L = [...e.options].map(x => x.value).filter(x => x && !/custom/.test(x)); v = L[i % L.length] || ''; } else if (e.type === 'number') { v = String(n); n += 7; } else if (e.type === 'date') v = kpiToday(); else v = 'ทส' + e.id + 'ฮ'; PUT(e, v); o[e.id] = v; });
  await W(600); document.querySelector(`.kdoc-sec [data-k="${save}"]`).click(); await W(500); if (Swal.isVisible() && Swal.getCancelButton().offsetParent) { Swal.clickConfirm(); await W(500); } SHUT(); await FORM('sepsis'); await FORM(t);
  const back = Object.keys(o).filter(k => (document.getElementById(k) || {}).value !== o[k]), x = await DRAFT(t), d = kpiToday().split('-'), has = v => new RegExp('(^|[^\\d.])' + v.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + '($|[^\\d.])').test(x);
  const miss = Object.keys(o).filter(k => o[k] && !has(o[k]) && !(o[k] === kpiToday() && x.includes(`${+d[2]}/${+d[1]}/${+d[0] + 543}`))); return [Object.keys(o).length > 5, back, miss]; }"""
DLG = r"""async () => { const o = [], y = kpiToday().slice(0, 8) + '01', see = e => e.getClientRects().length, chk = (n, box) => { if (!box) return o.push(n + ' missing'); const r = box.getBoundingClientRect(), F = [...box.querySelectorAll('input, select, textarea')].filter(e => see(e) && e.type !== 'hidden'), rows = {};
    for (const e of F) { const q = e.getBoundingClientRect(), k = /checkbox|radio/.test(e.type); if (q.right > r.right + 1 || q.left < r.left - 1) o.push(`${n} ${e.id} outside`); if (!k && innerWidth < 600 && e.offsetHeight < 40) o.push(`${n} ${e.id} small`); const l = !k && e.tagName !== 'TEXTAREA' && e.closest('label'); if (l) (rows[Math.round(l.getBoundingClientRect().bottom)] ||= []).push(q.top); }
    if (F.length < 5) o.push(n + ' empty'); for (const t of Object.values(rows)) if (Math.max(...t) - Math.min(...t) > 3) o.push(n + ' uneven row'); if (box.scrollWidth > box.clientWidth + 1) o.push(n + ' scroll'); };
  const L = [['sepsis', () => kpiDocSepsisEditModal(-1)], ['risk', () => kpiDocRiskEditTop5('med', -1)]]; for (const [t, f] of L) { await FORM(t); f(); await W(400); chk(t, Swal.getHtmlContainer()); SHUT(); await W(250); }
  const P = (id, d) => ({ id, an: 'S' + id, hn: 'H' + id, pt_name: 'ผู้ป่วย' + id, admit_date: y, nurse_id: __n[0], diseases: [d], hapi: {} }); for (const [f, d] of [[kpiStrokeFormHTML, '_stroke'], [kpiStemiFormHTML, '_stemi']]) { const b = document.createElement('div'); b.className = 'kpi-pop'; b.innerHTML = f(P('9', d)); document.getElementById('kpiWrap').prepend(b); chk(d, b); if ([...b.querySelectorAll('select')].some(e => !e.options[e.selectedIndex].text.trim())) o.push(d + ' blank choice'); b.remove(); } return o; }"""
KEEP = r"""async () => { await FORM('sepsis'); const F = () => [...Swal.getHtmlContainer().querySelectorAll('input, select')].filter(e => e.id), val = e => e.type === 'checkbox' ? e.checked : e.value, all = () => JSON.stringify(F().map(e => [e.id, val(e)])), L = () => kpiDocSepsisList(kpiDocStore(), kpiDocSepsisFy, kpiDocSepsisM);
  kpiDocSepsisEditModal(-1); await W(300); F().forEach(e => { if (e.type === 'checkbox') e.checked = true; else if (e.tagName === 'SELECT') e.selectedIndex = e.options.length - 1; else e.value = `ทส"<${e.id}>`; }); const a = all(), n = F().length; Swal.clickConfirm(); await W(500); SHUT(); await W(250); kpiDocSepsisEditModal(L().length - 1); await W(300); const b = all(); SHUT(); return [n === 33, a === b]; }"""
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'K944_FAIL {n} expected {exp}')
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '
        def page(role, w=1366):
            cx = br.new_context(viewport={'width': w, 'height': 844}, timezone_id='Asia/Bangkok'); pg = cx.new_page(); pg.clock.install(time='2026-12-25T10:00:00+07:00'); pg.errs = []; pg.on('pageerror', lambda e: pg.errs.append(str(e)))
            def route(r):
                u = r.request.url
                for k, v in LIB.items():
                    if k in u: return r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=v)
                r.continue_() if u.startswith(('file:', 'data:', 'blob:')) else r.abort()
            pg.route('**/*', route)
            pg.goto('file://' + path); pg.wait_for_timeout(1500); pg.evaluate(SETUP, [role, False, {}]); pg.evaluate(DATA); pg.evaluate("() => switchTab('kpi')"); pg.wait_for_timeout(300); return pg
        pg = page('owner')
        if not pg.evaluate("() => typeof kpiDocP2HTML === 'function'"): print('K944_FAIL drafts are not complete in this build'); fails.append('D0'); break
        C(E + 'D2 risk', pg.evaluate("async () => { await FORM('risk'); PUT(document.getElementById('rkM_C'), '3'); document.querySelector('.kdoc-sec [data-k=\"doc-risk-save-m\"]').click(); await W(500); SHUT(); const m = kpiDocStore().risk[kpiFyOf(kpiYm)].matrix[String(kpiYm.m)]; return [m.C, m.D, m.I]; }"), [3, '', ''])
        C(E + 'D2 page', pg.evaluate("async () => (await DRAFT('no')).includes('–')"), True)
        C(E + 'D3', pg.evaluate("""async () => { const M = String(kpiYm.m), st = kpiDocStore(), fy = kpiFyOf(kpiYm); await FORM('no'); PUT(document.getElementById('noMed'), '4'); PUT(document.getElementById('noFall'), '3'); PUT(document.getElementById('noFallGI'), '1'); document.querySelector('.kdoc-sec [data-k="doc-no-save"]').click(); await W(500); SHUT();
          await FORM('ic'); PUT(document.getElementById('icDays'), '100'); PUT(document.getElementById('icHai'), '2'); document.querySelector('.kdoc-sec [data-k="doc-ic-save"]').click(); await W(500); SHUT(); await FORM('risk'); document.querySelector('[data-k="doc-risk-pull"]').click(); await W(400); const t = Swal.getHtmlContainer().textContent; SHUT(); const v = l => document.getElementById('rkM_' + l).value; return [v('G'), +v('C') > 0, +v('D') > 0, t.includes('HAI ไม่มีระดับ')]; }"""), ['1', True, True, True])
        for t, s in SAVE.items(): C(E + f'D1 {t}', pg.evaluate(FILL, [t, s]), [True, [], []])
        C(E + 'D4 sepsis', pg.evaluate("""async () => { await FORM('sepsis'); kpiDocSepsisEditModal(-1); await W(300); for (const e of document.querySelectorAll('.swal2-html-container input, .swal2-html-container select')) { if (!e.id) continue; if (e.tagName === 'SELECT') { if (/dc/i.test(e.id) && [...e.options].some(o => o.value === 'refer')) PUT(e, 'refer'); } else if (e.type !== 'number' && e.type !== 'date' && e.type !== 'checkbox' && !/date/i.test(e.id)) PUT(e, 'ทส' + e.id + 'ฮ'); }
          Swal.clickConfirm(); await W(500); SHUT(); const x = await DRAFT('sepsis'), L = kpiDocStore().sepsis[kpiDocSepsisKey(kpiFyOf(kpiYm), kpiYm.m)], r = L[L.length - 1]; return [r.dcStatus, !!r.dcDetail, x.includes(r.dcDetail), x.includes(r.name)]; }"""), ['refer', True, True, True])
        C(E + 'D4 phlebitis', pg.evaluate("""async () => { await FORM('phlebitis'); const fy = kpiFyOf(kpiYm), L = () => kpiDocPhlebitisList(kpiDocStore(), fy).length, n = L(); kpiDocPhlebitisEditModal(-1); await W(300); const g = document.getElementById('ph_grade').value; PUT(document.getElementById('ph_name'), 'ทสชื่อฮ'); PUT(document.getElementById('ph_date'), ''); Swal.clickConfirm(); await W(300); const a = L() - n, vis = Swal.isVisible();
          PUT(document.getElementById('ph_date'), kpiToday()); PUT(document.getElementById('ph_grade'), '2'); Swal.clickConfirm(); await W(500); SHUT(); return [g, a, vis, L() - n, (await DRAFT('phlebitis')).includes('ทสชื่อฮ')]; }"""), ['', 0, True, 1, True])
        C(E + 'D6', pg.evaluate("""async () => { await FORM('mr'); const q = kpiDocMrQ, o = q === 1 ? 2 : 1, e = EL().find(x => x.tagName === 'TEXTAREA' || (x.type === 'text' && x.id)), id = e.id; PUT(e, 'ทสไตรมาสฮ'); kpiDocMrQ = o; await renderKpi(); await W(700); const S = kpiDocStore().mr, f = kpiDocMrFy, h = k => JSON.stringify(S[f + '-Q' + k] || {}).includes('ทสไตรมาสฮ'); kpiDocMrQ = q; return [h(q), h(o)]; }"""), [True, False])
        C(E + 'D9', pg.evaluate("""async () => { await FORM('mr'); const r0 = __rpc, K = `${kpiDocMrFy}-Q${kpiDocMrQ}`, I = ['mr_1_0', 'mr_1_1', 'mr_2_0', 'mr_2_1', 'mr_3_0', 'mr_3_1'], pick = (id, n) => { const e = document.getElementById(id), L = [...e.options].map(x => x.value).filter(x => x && !/custom/.test(x)); e.value = L[n % L.length]; e.dispatchEvent(new Event('change', { bubbles: true })); return e.value; };
          __rpc = async (n, p) => { if (n === 'kpi_doc_data_save') await W(220); return r0(n, p); }; const want = []; for (let i = 0; i < I.length; i++) { want.push(pick(I[i], i + 1)); await W(90); } await W(1500); const at = () => { const r = kpiDocStore().mr[K].rows; return I.map(x => { const [, a, b] = x.split('_'); return r[a].c[b]; }); }, scr = () => I.map(x => document.getElementById(x).value), a = [String(at()) === String(want), String(scr()) === String(want)];
          __deny = true; const v = pick('mr_1_0', 3); await W(700); const t = Swal.isVisible(); SHUT(); await W(300); const b = document.getElementById('mr_1_0').value === v, warn = document.getElementById('mrAutoSt').textContent.includes('ยังไม่ได้บันทึก'); __deny = false; document.querySelector('.kdoc-sec [data-k="doc-mr-save"]').click(); await W(700); SHUT(); return [...a, t, b, warn, at()[0] === v]; }"""), [True, True, True, True, True, True])
        C(E + 'D5', pg.evaluate("""() => { const y = kpiToday().slice(0, 8) + '01', P = (id, s) => ({ id, an: 'S' + id, hn: 'H' + id, pt_name: 'ผู้ป่วย' + id, admit_date: y, nurse_id: __n[0], diseases: ['_stemi'], hapi: { stemi: Object.assign({ grp: 'STEMI' }, s) } });
          const L = [P('1', { ekg10: 'Y', dx20: 'Y', coc: 'Y' }), P('2', { ekg10: 'N', dx20: '', coc: '' }), P('3', {})], c = (kpiRows = L, kpiWardSumCache = {}, kpiStemiCalcRange({ lo: y, hi: kpiToday() })); return [c.stemi, c.ekg10, c.ekgD, c.dxD, c.cocD]; }"""), [3, 1, 2, 1, 1])
        C(E + 'owner errors', pg.errs, []); pg.context.close()
        for w in (390, 820, 1366):
            pg = page('owner', w); C(E + f'D7 {w}', pg.evaluate("""async S => { const o = []; for (const [t, k] of Object.entries(S)) { await FORM(t); const n = [...document.querySelectorAll(`#kpiWrap [data-k="${k}"]`)].filter(e => e.getClientRects().length).length; if (n !== 1) o.push([t, n]); if (document.documentElement.scrollWidth > innerWidth + 1) o.push(t + ' scroll'); } return o; }""", SAVE), [])
            if w < 900: C(E + f'D8 {w}', pg.evaluate("""async () => { const y = kpiToday().slice(0, 8) + '01', P = (id, d, h) => ({ id, an: 'S' + id, hn: 'H' + id, pt_name: 'ผู้ป่วย' + id, admit_date: y, nurse_id: __n[0], diseases: [d], hapi: h, old_src: 'ไม่มี', new_status: 'ติดตามอยู่' }), o = []; kpiRows = [P('1', '_stroke', { stroke: { type: 'Ischemic Stroke (I63)' } }), P('2', '_stemi', { stemi: { grp: 'STEMI' } })];
              for (const [g, n] of [['_stroke', 'ผู้ป่วย1'], ['_stemi', 'ผู้ป่วย2']]) { kpiGv = g; kpiView = 'reg'; await renderKpi(); await W(200); o.push([...document.querySelectorAll('#kpiWrap *')].some(e => !e.children.length && e.textContent.includes(n) && e.getClientRects().length)); } return o; }"""), [True, True])
            C(E + f'D10 {w}', pg.evaluate(DLG), [])
            if w == 390: C(E + 'D10 save', pg.evaluate(KEEP), [True, True])
            C(E + f'errors {w}', pg.errs, []); pg.context.close()
        br.close()
if fails: raise SystemExit('FAILED: ' + ', '.join(fails))
print('ALL KPI-944 CASES PASSED')
