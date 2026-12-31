#!/usr/bin/env python3
# .942 unsaved KPI input is kept, one save writes every disease tab that was filled · Reviewer fixture (fake patients)
# V1 switching disease tab or page keeps the input and marks the tab   V2 one save writes the touched tabs only, one log line per tab, then nothing is pending   V3 a value saved by somebody else wins and the user is told
# V4 a document form keeps its input over document and month, the save bar stays on the screen, saving clears it   V5 leaving is warned, sign-out clears, view-only input is not kept   V6 save and open the next case (.946: on its disease tab)
# V7 approval asks first (cancel = nothing sent)   V8 waiting documents first for the head, number tiles filter the cards   V9 no delete button beside "assess" · patient is deleted before history   V10 no sideways scroll on phones, large buttons
# V11 a pressure injury picked without BI and Braden is refused (it was dropped silently), a score is accepted, a patient without a condition shows the way to pick one
# Pass = "ALL KPI-942 CASES PASSED"
import argparse, os, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
src = lambda f: open(os.path.join(here, f), encoding='utf-8').read()
SETUP = re.search(r'SETUP = r"""(.*?)"""', src('test_915_kpi_link.py'), re.S).group(1)
SWAL = open('/tmp/sweetalert2.all.min.js', encoding='utf-8').read()
DATA = r"""() => { const P = (id, own, dz, x) => Object.assign({ id, an: 'AN' + id, hn: 'HN' + id, pt_name: 'ผู้ป่วย' + id, admit_date: '2026-12-03', nurse_id: __n[own], diseases: dz, hapi: {}, old_src: 'ไม่มี', new_status: 'ติดตามอยู่' }, x);
  kpiRows = [P('1', 0, ['_dm', '_stroke'], { bi: 8, braden: 13 }), P('2', 0, ['_dm'], { bi: 7, braden: 14 }), P('3', 1, ['_dm'], {})]; kpiDailyOk = true; kpiDaily = new Map(); kpiYm = kpiNowYm(); state.orgInfo.ward = 'หอทดสอบ'; window.__w = []; window.__del = []; window.__fk = false;
  supabaseClient.from = t => ({ update: x => ({ eq: (c, id) => ({ select: () => ({ single: async () => { __w.push([t, x]); return { data: Object.assign({}, kpiRows.find(r => r.id === id), x), error: null }; } }) }) }),
    upsert: x => ({ select: () => ({ single: async () => { __w.push([t, x]); return { data: Object.assign({ id: 'd' + x.record_id }, x), error: null }; } }) }),
    delete: () => ({ eq: () => { __del.push(t); const bad = __fk && t === 'pi_records' && !__del.includes('pi_daily'), r = { data: bad ? null : [{ id: 1 }], error: bad ? { code: '23503', message: 'x' } : null }; return Object.assign(Promise.resolve(r), { select: async () => r }); } }) });
  window.W = ms => new Promise(r => setTimeout(r, ms)); window.Z = (id, v) => { const e = document.getElementById(id); e.value = v; e.dispatchEvent(new Event(e.tagName === 'SELECT' ? 'change' : 'input', { bubbles: true })); }; window.V = id => (document.getElementById(id) || {}).value;
  window.OPEN = async id => { kpiDyTab = ''; kpiDyR = id; kpiDyD = null; kpiView = 'daily'; await renderKpi(); }; window.TAB = v => document.querySelector(`#dyBox [data-k="dytab"][data-v="${v}"]`).click(); window.SHOWN = () => [...document.querySelectorAll('#dyBox [data-dyt]')].filter(e => e.getClientRects().length).map(e => e.dataset.dyt);
  window.FORM = async t => { kpiView = 'docs'; kpiP1State.docSub = 'forms'; kpiDocTab = t; await renderKpi(); }; }"""
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'K942_FAIL {n} expected {exp}')
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '
        def page(role, w=390):
            cx = br.new_context(viewport={'width': w, 'height': 844}, timezone_id='Asia/Bangkok'); pg = cx.new_page(); pg.errs = []; pg.on('pageerror', lambda e: pg.errs.append(str(e)))
            pg.route('**/*', lambda r: r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=SWAL) if 'sweetalert2' in r.request.url else r.continue_() if r.request.url.startswith(('file:', 'data:', 'blob:')) else r.abort())
            pg.goto('file://' + path); pg.wait_for_timeout(1500)
            if not pg.evaluate("() => typeof kpiDrPut === 'function'"): return None
            pg.evaluate(SETUP, [role, False, {}]); pg.evaluate(DATA); pg.evaluate("() => switchTab('kpi')"); pg.wait_for_timeout(300); return pg
        pg = page('owner')
        if not pg: print('K942_FAIL no kept input in this build'); fails.append('V0'); break
        C(E + 'V1 tab', pg.evaluate("async () => { await OPEN('1'); Z('dyBi', '9'); TAB('_dm'); const s = SHOWN(); Z('dmDtx', '77'); TAB('pi'); return [s, SHOWN(), V('dyBi'), V('dmDtx'), [...document.querySelectorAll('#dyBox .drf')].map(b => b.dataset.v)]; }"), [['_dm'], ['pi'], '9', '77', ['pi', '_dm']])
        C(E + 'V1 page', pg.evaluate("async () => { kpiView = 'my'; await renderKpi(); const b = document.querySelector('.kpi-drf').textContent.includes('ผู้ป่วย1'); document.querySelector('[data-k=\"drf-go\"]').click(); await W(400); return [b, kpiView, V('dyBi'), V('dmDtx')]; }"), [True, 'daily', '9', '77'])
        C(E + 'V5 leave', pg.evaluate("() => { state.dirty = false; const e = new Event('beforeunload', { cancelable: true }); window.dispatchEvent(e); return e.defaultPrevented; }"), True)
        C(E + 'V2', pg.evaluate("async () => { __w.length = 0; document.querySelector('input[name=dyCs]').click(); document.querySelector('#dyBox [data-k=\"dy-save\"]').click(); await W(500); Swal.close(); const d = __w.find(x => x[0] === 'pi_daily')[1]; return [d.bi, d.braden, d.dz._dm.dtx, '_stroke' in d.dz, d.dz._logs.map(x => x.tab).sort(), kpiDrCount(), V('dyBi'), !!document.querySelector('.kpi-drf')]; }"), [9, 13, '77', False, ['_dm', 'pi'], 0, '9', False])
        C(E + 'V3', pg.evaluate("async () => { await OPEN('2'); Z('dyBi', '5'); kpiRows[1].bi = 11; await renderKpi(); const t = Swal.getTitle().textContent; Swal.close(); return [V('dyBi'), kpiDrCount(), t]; }"), ['11', 0, 'บางช่องมีค่าใหม่กว่าในระบบแล้ว'])
        C(E + 'V5 view only', pg.evaluate("async () => { await OPEN('3'); const e = document.querySelector('#dyBox [data-dyt] input, #dyBox [data-dyt] select'); if (e) e.dispatchEvent(new Event('input', { bubbles: true })); if (e && e.id) Z(e.id, '4'); return kpiDrCount(); }"), 0)
        C(E + 'V4', pg.evaluate("async () => { await FORM('no'); Z('noMed', '5'); await W(50); /* .950: the 0.25 s tab fade-in moves fixed boxes, wait for its real end */ await Promise.race([W(8000), Promise.all(document.getAnimations().filter(x => { const e = x.effect && x.effect.getComputedTiming(); return e && isFinite(e.endTime) && x.effect.target && x.effect.target.contains(document.querySelector('.kpi-drs')); }).map(x => x.finished.catch(() => 0)))]); const b = document.querySelector('.kpi-drs').getBoundingClientRect(), nav = document.querySelector('.m-bottomnav'), n = nav && nav.getClientRects().length ? nav.getBoundingClientRect().top : innerHeight; const y = kpiYm; kpiYm = { yBE: 2569, m: 11 }; await renderKpi(); const o = V('noMed'); await FORM('ic'); kpiYm = y; await FORM('no'); const k = V('noMed'); document.querySelector('.kpi-drs button').click(); await W(600); Swal.close(); return [b.top > 0 && b.bottom <= n, o, k, V('noMed'), kpiDrCount(), !!document.querySelector('.kpi-drs')]; }"), [True, '', '5', '5', 0, False])
        C(E + 'V6', pg.evaluate("async () => { kpiRows.push(Object.assign({}, kpiRows[1], { id: '4', an: 'AN4', pt_name: 'ผู้ป่วย4', bi: null })); await OPEN('2'); const b = document.querySelector('[data-k=\"dy-next\"]'); if (!b) return 'no button'; const n = +b.textContent.match(/\\d+/)[0]; Z('dyBi', '10'); Z('dyBr', '15'); document.querySelector('input[name=dyCs]').click(); b.click(); await W(600); Swal.close(); return [n > 0, kpiDyR, kpiView, kpiDyTab]; }"), [True, '1', 'daily', '_stroke'])   # .963: case 1 still lacks Stroke this month, so it comes next, on that tab
        C(E + 'V9 button', pg.evaluate("() => { const h = kpiDailyCell(kpiRows[0]); return [h.includes('data-k=\"del-pt\"'), h.includes('dy-open') || h.includes('ประเมิน')]; }"), [False, True])
        C(E + 'V9 order', pg.evaluate("async () => { __del.length = 0; const D = async id => { const x = kpiDeletePatient(id); await W(300); Swal.clickConfirm(); await x; await W(100); }; await D('4'); const a = __del.slice(); __del.length = 0; __fk = true; await D('2'); Swal.close(); return [a, __del, kpiRows.some(r => r.id === '2')]; }"), [['pi_records'], ['pi_records', 'pi_daily', 'pi_records'], False])
        C(E + 'V5 sign-out', pg.evaluate("async () => { await FORM('no'); Z('noMed', '8'); const n = kpiDrCount(); kpiDrClear(); return [n, kpiDrCount(), /kpiDrClear\\(\\)/.test(String(secWipeTraces)), /kpiDrClear\\(\\)/.test(String(handleSignOut))]; }"), [1, 0, True, True])
        C(E + 'V11', pg.evaluate("""async () => { const F = async (br, an) => { __w.length = 0; kpiEditDlg_(); await W(900); Z('kfAn', an); Z('kfDzS', 'pi:1'); if (br) Z('kfBr', br); Swal.clickConfirm(); await W(300); const e = (document.getElementById('kfErr') || {}).textContent || ''; if (!br) { Swal.close(); await W(400); } return e; };
          window.__ins = []; const ff = supabaseClient.from; supabaseClient.from = t => Object.assign(ff(t), { insert: x => ({ select: () => ({ single: async () => { __ins.push(x); return { data: Object.assign({ id: 'n1' }, x), error: null }; } }) }) });
          window.kpiEditDlg_ = () => { const b = document.createElement('button'); b.dataset.k = 'add'; document.getElementById('kpiWrap').appendChild(b); b.click(); b.remove(); };
          const e1 = await F('', 'NEW1'), n1 = __ins.length, e2 = await F('14', 'NEW1'); await W(500); Swal.close(); const own = kpiRows.find(r => r.id === '1'); Object.assign(own, { bi: null, braden: null, diseases: [] }); await OPEN('1'); const b = document.querySelector('.dy-nodz [data-k="edit"]');
          return [e1.includes('BI หรือ Braden'), n1, e2, __ins.map(x => x.braden), kpiRows.some(kpiPiOn), !!b]; }"""), [True, 0, '', [14], True, True])
        C(E + 'owner errors', pg.errs, []); pg.context.close()
        for w in (360, 390, 1366):
            pg = page('head', w); C(E + f'V10 {w}', pg.evaluate("""async () => { const o = []; const big = innerWidth > 760, ok = () => document.documentElement.scrollWidth <= innerWidth + 1 && [...document.querySelectorAll('#kpiWrap .kp1-btn, #kpiWrap .kp1-fbtn')].filter(e => e.getClientRects().length).every(e => big || e.getBoundingClientRect().height >= 43);
              for (const v of ['dash', 'reg', 'docs', 'team']) { kpiView = v; kpiP1State.docSub = 'hub'; await renderKpi(); await W(200); if (!ok()) o.push(v); } await OPEN('1'); if (!ok()) o.push('daily'); for (const t of ['ic', 'no', 'dm']) { await FORM(t); if (!ok()) o.push(t); } return o; }"""), [])
            if w == 390:
                pg.evaluate("() => { window.__a = []; kpiP1State.submissions = [{ id: 's1', perm_key: 'phlebitis', period_key: kpiP1Pk('phlebitis', kpiP1PeriodKey()), status: 'waiting', version_no: 2, fy_be: 2570, snapshot_json: {} }]; const f = supabaseClient.rpc; supabaseClient.rpc = (n, p) => { if (/approve|review|decide/.test(n)) __a.push(n); return f(n, p); }; }")
                C(E + 'V8', pg.evaluate("async () => { kpiView = 'docs'; kpiP1State.docSub = 'hub'; await renderKpi(); const L = () => [...document.querySelectorAll('.kp1-dcard')].map(c => c.dataset.doc), a = L(); document.querySelector('.kp1-dk-item[data-v=\"waiting\"]').click(); await W(300); const b = L(); document.querySelector('.kp1-dk-item[data-v=\"waiting\"]').click(); await W(300); return [a[0], a.length, b, L().length]; }"), ['phlebitis', 12, ['phlebitis'], 12])
                C(E + 'V7', pg.evaluate("async () => { let n = 0; const of = kpiP1HandleAction; kpiP1HandleAction = async k => { n++; }; const b = document.querySelector('[data-k=\"p1-approve\"]'); b.click(); await W(300); const q = [Swal.getTitle().textContent, Swal.getHtmlContainer().textContent.includes('Phlebitis')]; Swal.clickCancel(); await W(400); const c = n; b.click(); await W(300); Swal.clickConfirm(); await W(400); kpiP1HandleAction = of; return [q, c, n]; }"), [['อนุมัติเอกสารนี้?', True], 0, 1])
            C(E + f'head errors {w}', pg.errs, []); pg.context.close()
        br.close()
if fails: raise SystemExit('FAILED: ' + ', '.join(fails))
print('ALL KPI-942 CASES PASSED')
