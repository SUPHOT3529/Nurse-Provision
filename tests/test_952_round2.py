#!/usr/bin/env python3
# .952 what the four roles reported · Reviewer fixture (fake people)
# N1 numbers changed while a document waits for review: nurse and head see old → new, also in the approve question; nothing shown when equal, for an old copy without numbers, or when not waiting   N2 HAPI ward totals are on the first page of the file, same as on the card   N3 approved but changed = amber label, all labels one size
# N4 the medical-record average is one number everywhere   N5 the add-patient warning is in view and goes to the empty field   N6 a case of another nurse says view only   N7 the level labels are one size   N8 transfer starts with no nurse chosen   N9 dates in the swap form stay on one line   N10 a nurse without documents sees why the list is empty   N11 the long button is one line on a phone   N12 the card redraws after the file is stored
# N13 a change of only the eligible total, or of a number that is only inside the form, is shown too   N14 buttons in the document window keep their text inside   N15 swap summary, warning and form say only what this swap does   N16 labels on the status page are one size, the approved counter leaves out changed ones   N17 sign-out time is Thai time, grey buttons are readable, no dead column button on a phone
# Pass = "ALL KPI-952B CASES PASSED"
import argparse, os, re
from playwright.sync_api import sync_playwright, Error
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium'); ap.add_argument('--shots', default='')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
rd = lambda f, n: re.search(n + r' = r"""(.*?)"""', open(os.path.join(here, f), encoding='utf-8').read(), re.S).group(1)
SETUP, DATA, HELP, LINES = rd('test_915_kpi_link.py', 'SETUP'), rd('test_949_rights.py', 'DATA'), rd('test_950_admin_view.py', 'HELP'), rd('test_952_labels.py', 'LINES')
SWAL = open('/tmp/sweetalert2.all.min.js', encoding='utf-8').read()
MORE = r"""() => { window.SUB = L => { const T = new Date().toISOString(); kpiP1State.subsOk = true; kpiP1State.submissions = L.map((x, i) => Object.assign({ id: 's' + i, period_key: '2569-12', version_no: 1, snapshot_json: {}, submitted_by: 'x', submitted_at: T, reviewed_at: T }, x)); };
  window.CARD = async k => { kpiView = 'docs'; kpiGv = '_ind_docs'; kpiP1State.docSub = 'hub'; await renderKpi(); return document.querySelector(`.kp1-dcard[data-doc=${k}]`); }; window.TX = e => e ? e.textContent.replace(/\s+/g, ' ').trim() : '';
  window.TOT = (el, rk, rd) => { kpiDocCloud.P.pi = { v: '1', data: { piTot: { 2570: { 12: { el, rk, rd } } } } }; }; window.INV = e => { const r = e.getBoundingClientRect(); return r.height > 0 && r.top >= 0 && r.bottom <= innerHeight + 1; }; }"""
def safe(ev):   # an older page without the new functions must give a clear FAIL, not a crash
    def f(*x):
        try: return ev(*x)
        except Error as e: return 'JS ' + str(e).split('\n')[0][:120]
    return f
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'K952B_FAIL {n} expected {exp}')
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '
        def page(w):
            cx = br.new_context(viewport={'width': w, 'height': 844}, has_touch=True, timezone_id='Asia/Bangkok'); pg = cx.new_page(); pg.clock.install(time='2026-12-26T19:35:00+07:00'); pg.errs = []; pg.on('pageerror', lambda e: pg.errs.append(str(e)))
            pg.route('**/*', lambda r: r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=SWAL) if 'sweetalert2' in r.request.url else r.continue_() if r.request.url.startswith(('file:', 'data:', 'blob:', 'about:')) else r.abort())
            pg.goto('file://' + path); pg.wait_for_timeout(1500); ev = pg.evaluate
            if not ev("() => typeof kpiDocCloud !== 'undefined' && typeof kpiCanEditDoc === 'function'"): return None
            ev(SETUP, ['head', False, {}]); ev("() => { window.__sf = Swal.fire.bind(Swal); window.__ca = null; }"); ev(DATA); ev("() => { kpiYm = { yBE: 2569, m: 12 }; }"); ev(HELP); ev(LINES); ev(MORE); ev("() => switchTab('kpi')"); pg.wait_for_timeout(300)
            if a.shots: pg.shot = lambda n: pg.screenshot(path=os.path.join(a.shots, f'r2_{n}_{w}.png'))
            else: pg.shot = lambda n: None
            return pg
        pg = page(390)
        if not pg: print('K952B_FAIL not in this build'); fails.append('N0'); break
        ev = safe(pg.evaluate)
        # N1
        C(E + 'N1 stored', ev("() => { kpiDocOwnersMap.pi = [__n[0]]; TOT(24, 21, 201); window.__nm = kpiP1Snapshot('pi').nums; return __nm; }"), [['ผู้ป่วยเข้าเกณฑ์ทั้งหอ', '24'], ['ผู้ป่วยเสี่ยงทั้งหอ', '21'], ['วันนอนกลุ่มเสี่ยงทั้งหอ', '201'], ['แผลใหม่', '0']])
        C(E + 'N1 equal', ev("async () => { SUB([{ perm_key: 'pi', status: 'waiting', snapshot_json: { nums: __nm } }]); return TX(await CARD('pi')).includes('เลขเปลี่ยน'); }"), False)
        for role, tail in (('head', 'ตรวจเลขล่าสุดก่อนอนุมัติ'), ('nurse', 'แจ้งหัวหน้าก่อนอนุมัติ')):
            C(E + f'N1 {role}', ev("async role => { AS(role, role === 'nurse' ? __n[0] : undefined); TOT(24, 14, 1201); const c = await CARD('pi'), e = [...c.querySelectorAll('.ks-n')].find(x => x.textContent.includes('เลขเปลี่ยน')); if (e) e.scrollIntoView({ block: 'center' }); return TX(e); }", role), '⚠️ เลขเปลี่ยนหลังส่งตรวจ: ผู้ป่วยเสี่ยงทั้งหอ 21 → 14 · วันนอนกลุ่มเสี่ยงทั้งหอ 201 → 1,201 · ' + tail); pg.shot('num_' + role)
        C(E + 'N1 not shown', ev("""() => { const s = kpiP1State.submissions[0], o = []; for (const x of [{ status: 'approved' }, { status: 'rejected' }, { snapshot_json: {} }, { snapshot_json: null }]) o.push(kpiP1NumCh('pi', Object.assign({}, s, x))); return o; }"""), ['', '', '', ''])
        C(E + 'N1 escaped', ev("() => { const s = kpiP1State.submissions[0]; return kpiP1NumCh('pi', Object.assign({}, s, { snapshot_json: { nums: [['แผลใหม่', '<img src=x>']] } })).includes('<img'); }"), False)
        C(E + 'N1 ask', ev("async () => { AS('head'); let h = ''; const o = Swal.fire; Swal.fire = async x => { h = x.html; return { isConfirmed: false }; }; const e = document.createElement('i'); e.dataset.pk = 'pi'; await kpiP1ApproveAsk(e); Swal.fire = o; return [h.includes('เลขเปลี่ยนหลังส่งตรวจ'), h.includes('21 → 14')]; }"), [True, True])
        C(E + 'N1 edit window', ev("async () => { AS('nurse', __n[0]); let h = ''; const o = Swal.fire; Swal.fire = async x => { h = x.html; return { isConfirmed: false }; }; await kpiPiTotEdit(); const a = h.includes('ส่งหัวหน้าตรวจแล้ว'); SUB([]); await kpiPiTotEdit(); Swal.fire = o; return [a, h.includes('ส่งหัวหน้าตรวจแล้ว')]; }"), [True, False])
        C(E + 'N1 all documents', ev("() => { AS('head'); return KPI_P1_DOCS.filter(d => { const n = kpiP1Snapshot(d.key).nums; return !Array.isArray(n) || !n.every(x => x.length === 2 && x.every(y => typeof y === 'string')); }).map(d => d.key); }"), [])
        # N2
        C(E + 'N2', ev("() => { TOT(24, 21, 201); const h = kpiDzBuildSumPdfPages('pi')[0], d = document.createElement('div'); d.innerHTML = h; const R = [...d.querySelectorAll('tr')].map(TX).filter(x => x.includes('ยอดรวมหอ')); return [R.length, R[0].includes('21'), R[1].includes('201'), TX(document.body).length > 0]; }"), [2, True, True, True])
        C(E + 'N2 summary page', ev("async () => { const b = []; await kpiPdfCanvas(1, { __probe: b }, { yBE: 2569, m: 12 }); return [b[0].includes('ยอดรวมหอเดือนนี้'), b[0].includes('<b>21 ราย</b>'), b[0].includes('<b>201 วัน</b>')]; }"), [True, True, True])
        # N3
        for w in (320, 390, 1366):
            pg.set_viewport_size({'width': w, 'height': 844})
            C(E + f'N3 {w}', ev("""async () => { AS('head'); SUB([{ perm_key: 'pi', status: 'waiting' }, { perm_key: 'sepsis', status: 'approved', data_changed_after_approve: true }, { perm_key: 'ic', status: 'sent', data_changed_after_approve: true }, { perm_key: 'dm', status: 'approved' }, { perm_key: 'pc', status: 'rejected' }, { perm_key: 'no', status: 'sent' }]); await CARD('pi');
              const ch = k => document.querySelector(`.kp1-dcard[data-doc=${k}] .kp1-dcard-top > .kp1-chip`), A = [...document.querySelectorAll('.kp1-dcard-top > .kp1-chip')], S = new Set(A.map(e => { const r = e.getBoundingClientRect(); return Math.round(r.width) + 'x' + Math.round(r.height); }));
              return [TX(ch('sepsis')), TX(ch('ic')), ch('sepsis').classList.contains('c-warn'), TX(ch('dm')), S.size, A.every(e => LN(e) === 1), A.length >= 12, document.documentElement.scrollWidth <= innerWidth + 1]; }"""), ['⚠️ ต้องส่งใหม่', '⚠️ ต้องส่งใหม่', True, '✅ อนุมัติแล้ว', 1, True, True, True]); pg.shot(f'badge{w}')
        pg.set_viewport_size({'width': 390, 'height': 844})
        C(E + 'N3 note', ev("() => { const b = document.querySelector('.hubn946 [data-v=chg]'); return [TX(b.parentElement).includes('2 ชุด'), LN(b)]; }"), [True, 1])
        # N4
        C(E + 'N4', ev("() => [kpiMrAvg([91.67, 91.66, 91.665]), kpiMrAvg([100, 100, 75]), kpiMrAvg([91.665]), kpiMrAvg([]), (String(kpiDocMrSpec).match(/kpiMrAvg/g) || []).length, (String(kpiWardDocStats).match(/kpiMrAvg/g) || []).length]"), [91.67, 91.67, 91.67, None, 1, 1])
        # N7
        C(E + 'N7', ev("""() => { const d = document.createElement('div'); d.innerHTML = [{}, { L: {} }].concat(KPI_CS.map(c => ({ cs: c, csD: '2026-12-26' }))).map(kpiCsCell).join(' '); document.getElementById('kpiWrap').prepend(d); const L = [...d.children].map(e => e.getBoundingClientRect()), o = [new Set(L.map(r => Math.round(r.width))).size, new Set(L.map(r => Math.round(r.height))).size, L.length > 4, [...d.children].every(e => { const w = e.getBoundingClientRect().width; e.style.minWidth = '0'; return e.getBoundingClientRect().width <= w * .95; })]; d.remove(); return o; }"""), [1, 1, True, True])
        # N10
        C(E + 'N10', ev("async () => { AS('nurse', OT); kpiView = 'docs'; kpiP1State.docSub = 'status'; await renderKpi(); return TX(document.getElementById('kpiWrap')).includes('ยังไม่มีเอกสารที่คุณรับผิดชอบ'); }"), True)
        # N6
        C(E + 'N6', ev("""async () => { const o = []; kpiDaily = new Map(); kpiDaily.set('2', [{ rid: '2', d: '2026-12-26', at: '2026-12-26T03:00:00Z', nurse_id: __n[0], dz: {} }]); for (const id of [OT, __n[0]]) { AS('nurse', id); kpiDyR = '2'; kpiDyD = '2026-12-26'; kpiDyTab = ''; kpiView = 'daily'; await renderKpi(); const c = document.querySelector('.dy-st .kpi-chip'); o.push([TX(c), document.getElementById('dyT').disabled, document.getElementById('dyD').disabled]); } return o; }"""), [['✓ มีบันทึกแล้ว · ดูอย่างเดียว', True, False], ['✓ มีบันทึกแล้ว · แก้ไขได้', False, False]])
        C(E + 'N6 line up', ev("() => { const a = document.getElementById('dyD').getBoundingClientRect(), b = document.getElementById('dyT').getBoundingClientRect(); return Math.abs(a.top - b.top) <= 1; }"), True); pg.shot('daily')
        # N5 N8 N11 real windows
        ev("() => { Swal.fire = __sf; AS('nurse', __n[0]); kpiView = 'my'; return renderKpi(); }")
        C(E + 'N5', ev("""async () => { const b = document.createElement('button'), o = []; b.dataset.k = 'add'; document.getElementById('kpiWrap').appendChild(b); b.click(); b.remove(); await W(900); const e = document.getElementById('kfErr'), Z = (id, v) => { const x = document.getElementById(id); x.value = v; x.dispatchEvent(new Event(x.tagName === 'SELECT' ? 'change' : 'input', { bubbles: true })); };
            Swal.clickConfirm(); await W(400); o.push([TX(e), INV(e), document.activeElement.id, INV(document.activeElement)]); Z('kfAn', 'AN9'); Z('kfDzS', 'pi:1'); Swal.clickConfirm(); await W(400); o.push([TX(e).includes('BI หรือ Braden'), INV(e), document.activeElement.id, INV(document.activeElement)]); return o; }"""), [['กรุณากรอก AN', True, 'kfAn', True], [True, True, 'kfBr', True]]); pg.shot('warn')
        ev("async () => { Swal.close(); await W(500); }")
        C(E + 'N8', ev("""async () => { AS('head'); const x = kpiTransferCase(kpiRows[0]); await W(600); const t = document.getElementById('kfXferTo'), q = document.getElementById('kfXferToPerm'), r = [t.value, q.value, [...t.options].some(o => o.value === kpiRows[0].nurse_id), t.options.length > 2]; Swal.clickConfirm(); await W(300); r.push(Swal.isVisible(), !!TX(document.querySelector('.swal2-validation-message'))); return r; }"""), ['', '', False, True, True, True]); pg.shot('transfer')
        ev("async () => { Swal.close(); await W(500); }")
        for w in (320, 390):
            pg.set_viewport_size({'width': w, 'height': 844})
            C(E + f'N11 {w}', ev("""async () => { AS('nurse', __n[0]); kpiDocOwnersMap._stemi = [__n[0]]; SUB([]); kpiP1EnsureDriveEmail = async () => true; const e = document.createElement('i'); e.dataset.pk = '_stemi'; const x = kpiP1HandleAction('p1-submit', e); await W(700); const B = [...Swal.getActions().querySelectorAll('button')].filter(b => b.getClientRects().length), r = [TX(Swal.getConfirmButton()).includes('ไปดูรายการที่ค้าง'), B.length, B.every(b => LN(b) === 1 && b.scrollWidth <= b.clientWidth + 1 && b.getBoundingClientRect().right <= innerWidth)]; return r; }"""), [True, 3, True]); pg.shot('ask')
            ev("async () => { Swal.close(); await W(500); }")
            C(E + f'N9 {w}', ev("""() => { const d = document.createElement('div'), N = state.nurses.filter(x => !isHeadRole(x)), D = '2026-12-24'; d.innerHTML = swFormTable({ kind: 'swap', req_nid: N[0].id, rcv_nid: N[1].id, req_name: 'สมหญิงนามสกุลยาวมาก', req_pos: 'พยาบาลวิชาชีพ', rcv_name: 'สมชาย ใจดี', rcv_pos: 'พยาบาล', req_date: D, rcv_date: D, req_shift: 'ช', rcv_shift: 'บ', status: 'pending' }); d.style.cssText = 'padding:0 18px'; document.body.appendChild(d); const t = d.querySelector('table'), T = [...t.querySelectorAll('td:nth-child(4),td:nth-child(6)')].filter(x => x.textContent.trim()), r = [T.length > 0, T.every(x => LN(x) === 1), t.getBoundingClientRect().right <= innerWidth]; d.remove(); return r; }"""), [True, True, True])
        # N12
        C(E + 'N12', ev("() => [/kpiRtRender\\(\\)/.test(String(kpiLockRun)), /kpiFsKick\\(\\)/.test(String(kpiP1HandleAction).split(\"k === 'p1-approve'\")[1].split(\"k === 'p1-reject'\")[0])]"), [True, True])
        # N13
        C(E + 'N13 eligible', ev("() => { AS('nurse', __n[0]); TOT(24, 21, 201); const n = kpiP1Snapshot('pi'), s = { perm_key: 'pi', period_key: '2569-12', status: 'waiting', snapshot_json: n }, a = kpiP1NumCh('pi', s); TOT(30, 21, 201); return [a, kpiP1NumCh('pi', s).replace(/<[^>]*>/g, '')]; }"), ['', 'ผู้ป่วยเข้าเกณฑ์ทั้งหอ 24 → 30'])
        C(E + 'N13 form cells', ev("""() => { AS('head'); const o = []; for (const [k, f] of [['stat', (s, v) => { s.stat = { 2570: { months: { 12: { zz: v } } } }; }], ['risk', (s, v) => { s.risk = { 2570: { matrix: { 12: { zz: v, by: 'ชื่อคน' } } } }; }]]) { const st = kpiDocStore(), g = kpiDocStore; window.kpiDocStore = () => st; try { f(st, 3); const n = kpiP1Cells(k, '2569-12'), s = { perm_key: k, period_key: '2569-12', status: 'waiting', snapshot_json: { nums: kpiP1Nums(k, '2569-12'), cells: n } }, a = kpiP1NumCh(k, s); f(st, 5); o.push([k, n.zz, a, kpiP1NumCh(k, s).replace(/<[^>]*>/g, '')]); f(st, 3); } finally { window.kpiDocStore = g; } } return o; }"""), [['stat', '3', '', 'ตัวเลขในแบบฟอร์ม 1 ช่อง'], ['risk', '3', '', 'ตัวเลขในแบบฟอร์ม 1 ช่อง']])
        C(E + 'N13 no text kept', ev("() => KPI_P1_DOCS.map(d => kpiP1Cells(d.key, '2569-12')).filter(Boolean).every(o => Object.values(o).every(v => /^\\d+(\\.\\d+)?$/.test(v)))"), True)
        # N14
        for w in (320, 390):
            pg.set_viewport_size({'width': w, 'height': 844})
            for g in ('pi', '_stroke', '_stemi'):
                for r in ('head', 'nurse'):
                    C(E + f'N14 {g} {r} {w}', ev("""async ([g, r]) => { Swal.fire = __sf; for (const d of KPI_P1_DOCS) if (d.gv === g) kpiDocOwnersMap[d.key] = [__n[0]]; AS(r, r === 'nurse' ? __n[0] : undefined); kpiOpenDzDoc(g); await W(500); const B = [...document.querySelectorAll('.kdoc-acts .kpi-b')].filter(b => b.getClientRects().length), P = document.querySelector('.kdoc-acts').getBoundingClientRect(); return [B.length > 1, B.filter(b => b.scrollWidth > b.clientWidth + 1 || b.scrollHeight > b.clientHeight + 1 || LN(b) > 2 || b.getBoundingClientRect().right > P.right + 1).map(TX)]; }""", [g, r]), [True, []]); pg.shot(f'doc{g}_{r}')
                    ev("async () => { Swal.close(); await W(400); }")
        pg.set_viewport_size({'width': 390, 'height': 844})
        # N15
        C(E + 'N15', ev("""() => { const N = state.nurses.filter(x => x.active && !isHeadRole(x) && grpKey(x) === 'jad').slice(0, 2), [A, B] = N, Y = 2570, M = 1, o = []; AS('nurse', A.id);
          const K0 = state.schedule, Z = m => { state.schedule = {}; for (const [n, d, c] of m) state.schedule[kFor(Y, M, n.id, d)] = c; };
          const S = (d, x) => { swPartnerView = { yBE: Y, m: M, d, rcv: B.id, x, mt: 1 }; const e = document.createElement('div'); e.innerHTML = swPartnerHTML(); return [[...e.querySelectorAll('.swx-sl')].map(q => TX(q).replace(/^.*?· /, '')), !!e.querySelector('.sw-warnbox')]; };
          Z([[A, 20, 'ช'], [B, 20, 'บ']]); o.push(S(20, 20).slice(0, 1)[0].map(t => t.includes('→')));
          Z([[A, 20, 'ช'], [B, 20, 'บ'], [B, 19, 'ด']]); { const k = swOkModes(Y, M, A.id, B.id, 20, 20), r = S(20, 20); o.push([k.some(q => q.sA), r[0][0].includes('คงเดิม'), r[0][1].includes('→')]); }
          state.schedule = K0; swPartnerView = null; return o; }"""), [[True, True], [False, True, True]])
        C(E + 'N15 warning', ev("""() => { const N = state.nurses.filter(x => x.active && !isHeadRole(x) && grpKey(x) === 'jad').slice(0, 2), [A, B] = N, k = [swOkModes, swWarns]; let r; try { window.swOkModes = () => [{ sA: 'ช', sB: '' }, { sA: '', sB: 'บ' }]; window.swWarns = (y, m, a, b, d, x, o) => o === 'ช>' ? ['w1'] : []; r = [swWarnsPick(2570, 1, A.id, B.id, 1, 2)]; window.swWarns = () => ['w1']; r.push(swWarnsPick(2570, 1, A.id, B.id, 1, 2)); } finally { [window.swOkModes, window.swWarns] = k; } return r; }"""), [[], ['w1']])
        C(E + 'N15 form', ev("""() => { const F = (p) => { const d = document.createElement('div'); d.innerHTML = swFormTable(Object.assign({ kind: 'swap', req_nid: 'a', rcv_nid: 'b', req_name: 'ก', rcv_name: 'ข', req_date: '2026-12-31', rcv_date: '2026-12-28', status: 'wait_rcv' }, p)); return [...d.querySelectorAll('tbody tr')].map(t => [...t.querySelectorAll('td')].slice(1).map(TX)); }; return [F({ req_from: '', req_to: 'ด', rcv_from: 'ด', rcv_to: '' }), F({ req_from: 'ช', req_to: 'ด', rcv_from: 'ด', rcv_to: 'ช' })]; }"""), [[['-', '', 'ดึก', '28/12/69'], ['ดึก', '28/12/69', '', '']], [['เช้า', '31/12/69', 'ดึก', '28/12/69'], ['ดึก', '28/12/69', 'เช้า', '31/12/69']]])
        # N16
        for w in (320, 390, 1366):
            pg.set_viewport_size({'width': w, 'height': 844})
            C(E + f'N16 {w}', ev("""async () => { AS('head'); SUB([{ perm_key: 'pi', status: 'waiting' }, { perm_key: 'sepsis', status: 'approved', data_changed_after_approve: true }, { perm_key: 'dm', status: 'approved', drive_url: 'https://drive.google.com/file/d/x' }, { perm_key: 'pc', status: 'rejected' }, { perm_key: 'no', status: 'sent' }]); kpiView = 'docs'; kpiGv = '_ind_docs'; kpiP1State.docSub = 'status'; await renderKpi(); const A = [...document.querySelectorAll('.kp1-rcard .kp1-stb')], S = new Set(A.map(e => { const r = e.getBoundingClientRect(); return Math.round(r.width) + 'x' + Math.round(r.height); }));
              return [A.length >= 12, [...S].length, A.every(e => LN(e) === 1) && new Set(A.map(e => Math.round(e.getBoundingClientRect().right))).size === 1, document.documentElement.scrollWidth <= innerWidth + 1, kpiP1DocStats('2569-12').appr, (() => { const l = [...document.querySelectorAll('.kp1-rcard > a.kp1-btn')], g = A[0].getBoundingClientRect(); return l.length === 1 && l.every(e => { const r = e.getBoundingClientRect(); return Math.abs(r.right - g.right) <= 1 && Math.abs(r.width - g.width) <= 1 && LN(e) === 1; }); })()]; }"""), [True, 1, True, True, 2, True]); pg.shot(f'status{w}')
        pg.set_viewport_size({'width': 390, 'height': 844})
        # N17
        C(E + 'N17', ev("""() => { document.documentElement.classList.add('dk'); const b = document.createElement('button'); b.className = 'swal2-confirm swal2-styled'; b.setAttribute('style', 'display:inline-block;background-color: #64748b;'); document.body.appendChild(b); const c = getComputedStyle(b).color; b.remove(); return [/timeZone: 'Asia\\/Bangkok'/.test(String(sessKick)), c, getComputedStyle(document.getElementById('tglPos')).display]; }"""), [True, 'rgb(255, 255, 255)', 'none'])
        # N18
        ev("""() => { const N = state.nurses.filter(x => x.active && !isHeadRole(x) && grpKey(x) === 'jad').slice(0, 2); window.SWA = N[0]; window.SWB = N[1]; window.__k0 = state.schedule; window.__r0 = swRows;
          window.SZ = m => { state.schedule = {}; for (const [n, d, c] of m) state.schedule[kFor(2570, 1, n.id, d)] = c; };
          window.SR = p => Object.assign({ id: 9, kind: 'swap', req_nid: SWA.id, rcv_nid: SWB.id, req_name: SWA.name, rcv_name: SWB.name, req_date: '2027-01-31', rcv_date: '2027-01-28', req_from: '', req_to: 'ด', rcv_from: 'ด', rcv_to: '', status: 'wait_head', note: '' }, p);
          window.SC = r => (swShow(r) || []).map(c => [c.nid === SWA.id ? 'A' : 'B', +c.iso.slice(8), c.from, c.to].join(' '));
          window.SV = r => { const d = document.createElement('div'); d.innerHTML = [swCardHTML(r, ''), swItemHTML(r, ''), swxHeadView(r), swxReqCard(r, SWA.id), swoItemHTML(r), swPlainSummary(r), swMainTip(r, 'other', true)].join(' '); return TX(d); }; }""")
        C(E + 'N18 receive only', ev("""() => { SZ([[SWA, 31, 'ช'], [SWB, 28, 'ด']]); const r = SR(), a = SC(r), v = SV(r), rc = swRowCells(r).map(c => +c[1].slice(8)); SZ([[SWA, 31, 'ช'], [SWA, 28, 'ด']]); const q = SR({ status: 'approved', applied: true }); return [a, /31/.test(v), /28/.test(v), rc, SC(q), /31/.test(SV(q))]; }"""), [['A 28 X ด', 'B 28 ด X'], False, True, [28, 28], ['A 28 X ด', 'B 28 ด X'], False])
        C(E + 'N18 give only', ev("""() => { SZ([[SWA, 31, 'ช'], [SWB, 28, 'ด']]); const r = SR({ req_from: 'ช', req_to: '', rcv_from: '', rcv_to: 'ช' }), v = SV(r); return [SC(r), /28/.test(v), /31/.test(v)]; }"""), [['A 31 ช X', 'B 31 X ช'], False, True])
        C(E + 'N18 two days', ev("""() => { SZ([[SWA, 31, 'ช'], [SWB, 28, 'ด']]); const r = SR({ req_from: 'ช', rcv_to: 'ช' }), v = SV(r); return [SC(r), /28/.test(v), /31/.test(v)]; }"""), [['A 28 X ด', 'B 28 ด X', 'A 31 ช X', 'B 31 X ช'], True, True])
        C(E + 'N18 same day unchanged', ev("() => [swShow(SR({ rcv_date: '2027-01-31' })), swShow(SR({ rcv_nid: SWA.id })), swShow(SR({ kind: 'head' })), swShow(null)]"), [None, None, None, None])
        C(E + 'N18 marks', ev("""() => { SZ([[SWA, 31, 'ช'], [SWB, 28, 'ด']]); swRows = [SR()]; const k = Object.keys(swMainMarks(2570, 1)); swRows = __r0; return [k.length, k.every(x => x.endsWith('|28'))]; }"""), [2, True])
        C(E + 'N18 form', ev("""() => { const d = document.createElement('div'); d.innerHTML = swFormTable(SR({ req_from: 'ช', req_to: '', rcv_from: '', rcv_to: 'ช' })); return [...d.querySelectorAll('tbody tr')].map(t => [...t.querySelectorAll('td')].slice(1).map(TX)); }"""), [['เช้า', '31/1/70', '', ''], ['-', '', 'เช้า', '31/1/70']])
        # N19
        C(E + 'N19 new request', ev("""async () => { AS('nurse', SWA.id); SZ([[SWA, 31, 'ช'], [SWB, 28, 'ด']]); const K = [swCheck, swAfter, swWarns, Swal.fire, swSendGuard, supabaseClient, swLoad], o = []; let sent = null;
          const rpc = supabaseClient.rpc; try { window.swCheck = () => ''; window.swWarns = () => []; window.swLoad = async () => {}; window.swSendGuard = f => f(); supabaseClient.rpc = async (n, a) => { sent = a.p; return { data: 1 }; }; Swal.fire = async x => ({ isConfirmed: true, value: { sign: 's', note: '' } });
            for (const [sA, sB] of [['', 'ด'], ['ช', ''], ['ช', 'ด']]) { sent = null; await swConfirmRequest(2570, 1, 31, SWB.id, 28, swModeKey({ sA, sB })); o.push(sent && [sent.req_date, sent.rcv_date, /⟦doc:/.test(sent.note)]); }
          } finally { window.swCheck = K[0]; window.swWarns = K[2]; Swal.fire = K[3]; window.swSendGuard = K[4]; supabaseClient.rpc = rpc; window.swLoad = K[6]; } return o; }"""), [['2027-01-28', '2027-01-28', True], ['2027-01-31', '2027-01-31', True], ['2027-01-31', '2027-01-28', False]])
        ev("() => { state.schedule = __k0; swRows = __r0; swPartnerView = null; }")
        # N20
        C(E + 'N20 medical record cells', ev("""() => { AS('head'); const st = kpiDocStore(), g = kpiDocStore; st.mr = { '2570-Q1': { rows: [{ c: ['1', '0.5', 'NA', ''] }, { c: ['1', '1'] }] } }; window.kpiDocStore = () => st; try { const n = kpiP1Cells('mr', '2569-12'), s = { perm_key: 'mr', period_key: '2569-12', status: 'waiting', snapshot_json: { nums: kpiP1Nums('mr', '2569-12'), cells: n } }, T = () => kpiP1NumCh('mr', s).replace(/<[^>]*>/g, ''), a = T(), R = st.mr['2570-Q1'].rows; R[0].c = ['0.5', '1', 'NA', '']; const b = T(); R[0].c = ['1', '0.5', 'NA', '0']; return [n, a, b, /^คะแนนเฉลี่ย % .* → /.test(T())]; } finally { window.kpiDocStore = g; } }"""), [{'0.0': '1', '0.1': '0.5', '0.2': 'NA', '0.3': '-', '1.0': '1', '1.1': '1'}, '', 'ตัวเลขในแบบฟอร์ม 2 ช่อง', True])
        # N21
        C(E + 'N21 fixed after return', ev("""async () => { AS('nurse', __n[0]); TOT(30, 21, 201); const n = kpiP1Snapshot('pi'), at = '2099-01-01T00:00:00Z'; SUB([{ perm_key: 'pi', status: 'rejected', reject_reason: 'ยอดไม่ตรง', reviewed_at: at, snapshot_json: n }]); const T = async () => TX((await CARD('pi')).querySelector('.kp1-dcard-note small')); const o = [await T()];
          kpiDocCloud.P.pi.data.piTotAt = { 2570: { 12: '2099-01-02T00:00:00Z' } }; o.push(await T()); TOT(24, 21, 201); o.push(await T()); SUB([]); return o; }"""), ['ยังไม่มีการแก้ข้อมูลหลังตีกลับ', '✏️ แก้ยอดรวมหอหลังตีกลับแล้ว', 'เลขที่ต่างจากฉบับที่ส่ง: ผู้ป่วยเข้าเกณฑ์ทั้งหอ 30 → 24'])
        # N22
        C(E + 'N22 score and finding', ev("""() => { AS('head'); const g = kpiMrGetRec, rows = KPI_MR_CONTENTS.map(() => ({ c: Array(9).fill('1') })); rows[11].c = ['1', '1', '1', '1', '1', '0.5', '0', 'NA', '']; const f = Array(9).fill('ไม่พบปัญหา'); window.kpiMrGetRec = () => ({ rows, findings: f }); try { const a = kpiMrOdd(); f[5] = 'ขาด Nurse note'; return [a, kpiMrOdd()]; } finally { window.kpiMrGetRec = g; } }"""), [[6, 7], [7]])
        C(E + 'N22 fill the rest', ev("""() => { const d = document.createElement('div'), K = [Swal.fire, kpiDocMrAutoSave, kpiCanEditDoc]; let m = ''; d.innerHTML = [0,1,2,3,4,5,6,7,8].map(i => `<input id="mrF_${i}"><input id="mr_11_${i}" value="${i === 5 ? '0.5' : i === 6 ? '0' : '1'}">`).join(''); document.getElementById('kpiWrap').innerHTML = ''; document.body.appendChild(d); try { Swal.fire = async x => { m = x.title; }; window.kpiDocMrAutoSave = () => {}; window.kpiCanEditDoc = () => true; kpiDocMrFindingOkAll(); return [[...d.querySelectorAll('[id^=mrF_]')].map(e => e.value ? 1 : 0), m]; } finally { d.remove(); Swal.fire = K[0]; window.kpiDocMrAutoSave = K[1]; window.kpiCanEditDoc = K[2]; } }"""), [[1, 1, 1, 1, 1, 0, 0, 1, 1], 'เว้นข้อ 6, 7 ไว้'])
        # N23
        C(E + 'N23 safe default', ev("""async () => { const w = t => new Promise(r => setTimeout(r, t)), o = []; confirmAct('a', 'b', 'c', { focusCancel: true }); await w(400); o.push(document.activeElement === Swal.getCancelButton()); Swal.close(); await w(400); confirmAct('a', 'b', 'c'); await w(400); o.push(document.activeElement === Swal.getConfirmButton()); Swal.close(); await w(300); o.push((String(kpiP1HandleAction).match(/focusCancel: true/g) || []).length); return o; }"""), [True, True, 2])
        C(E + 'N23 reason in the total window', ev("""async () => { AS('nurse', __n[0]); const o = Swal.fire, R = []; let h = ''; Swal.fire = async x => { h = x.html; return { isConfirmed: false }; }; try { for (const [s, r] of [['rejected', 'ยอด<b>ไม่ตรง'], ['waiting', 'เก่า'], ['rejected', '']]) { SUB([{ perm_key: 'pi', status: s, reject_reason: r }]); await kpiPiTotEdit(); R.push([h.includes('เหตุผลที่ตีกลับ: ยอด&lt;b&gt;ไม่ตรง'), h.includes('เหตุผลที่ตีกลับ'), h.includes('ส่งหัวหน้าตรวจแล้ว')]); } } finally { Swal.fire = o; } return R; }"""), [[True, True, False], [False, False, True], [False, False, False]])
        C(E + 'errors', pg.errs, []); br.close()
print('FAILS', fails) if fails else print('ALL KPI-952B CASES PASSED')
raise SystemExit(1 if fails else 0)
