#!/usr/bin/env python3
# .949 months not reached yet, e-mail warning, files that could not be shared, admin = head · Reviewer fixture (fake patients · Drive simulated in the page, nothing leaves it)
# M1 STEMI report: a month that has not come yet = "-" and "ยังไม่ถึงเดือน", never 0; past months and totals stay   M2 the draft PDF of an older month stops at its own month   M3 what a person typed is kept, the automatic text is not frozen
# M4 the other STEMI / Stroke tables use a dash too   E1 only an address that is not Gmail / Hotmail gets a warning, saving is never blocked   S1 a failed share names the document, survives a reload, is tried once a day or on request, and disappears when it works
# S2 an older bridge without the new numbers still works   A1 admin sees and does the same as the head on every document   A2 neither of them submits for the responsible nurse   A3 data changed after approval: label for everyone, only the responsible nurse gets 'submit again v2', nobody can use the old copy
# Pass = "ALL KPI-949 CASES PASSED"
import argparse, json, os, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium'); ap.add_argument('--shots', default='')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
src = lambda f: open(os.path.join(here, f), encoding='utf-8').read()
SETUP = re.search(r'SETUP = r"""(.*?)"""', src('test_915_kpi_link.py'), re.S).group(1)
LIB = {k: open('/tmp/' + k, encoding='utf-8').read() for k in ('sweetalert2.all.min.js', 'jszip.min.js', 'html2canvas.min.js', 'jspdf.umd.min.js')}
DATA = r"""() => { kpiYm = kpiNowYm(); kpiDailyOk = true; kpiDaily = new Map(); state.orgInfo.ward = 'หอทดสอบ'; window.W = ms => new Promise(r => setTimeout(r, ms)); window.SHUT = () => { try { Swal.close(); } catch (e) {} };
  const P = (id, d, dz, h) => ({ id, an: 'S' + id, hn: 'H' + id, pt_name: 'ผู้ป่วย' + id, admit_date: d, nurse_id: __n[0], diseases: [dz], hapi: h });
  kpiRows = [P('1', '2026-10-05', '_stemi', { stemi: { grp: 'STEMI', coc: 'Y' } }), P('2', '2026-12-04', '_stemi', { stemi: { grp: 'STEMI', coc: 'Y' } }), P('3', '2026-10-06', '_stroke', { stroke: { type: 'Ischemic Stroke (I63)' } })]; }"""
DRIVE = r"""() => { localStorage.removeItem('kfs_share'); state.orgInfo.gdrive = { email: 't@example.com', url: 'https://script.google.com/macros/s/TEST/exec', token: 'x'.repeat(40), folderId: 'f' }; window.hasEditAccess = () => true; kpiFsIdle = async () => {}; kpiFsRun = async () => {}; window.__sh = []; window.__f = {}; window.__old = false; window.__em = { [__n[0]]: 'old@gmail.com' };
  gdCallBridge = async b => { if (b.action !== 'kpi_share_sync') return { ok: true, files: [] }; __sh.push(b.permKey); const r = { ok: true, files: 2, added: 1, removed: 0 }; if (!__old) { r.failed = __f[b.permKey] || 0; r.failedFiles = r.failed ? 2 : 0; } return r; };
  const f0 = supabaseClient.from.bind(supabaseClient); supabaseClient.from = t => t === 'kpi_doc_editor_emails' ? { select: () => ({ eq: async () => ({ data: Object.entries(__em).map(([nurse_id, email]) => ({ nurse_id, email })), error: null }) }) } : f0(t);
  Object.keys(kpiDocOwnersMap).forEach(k => delete kpiDocOwnersMap[k]); Object.assign(kpiDocOwnersMap, { sepsis: [__n[0]], dm: [__n[0]], ic: [__n[1]] });
  window.RUN = async f => { __sh = []; if (!f) kpiShareAt = 0; await kpiShareRun(() => {}, !!f); return __sh.slice().sort(); }; window.BAR = () => { const d = document.createElement('div'); d.innerHTML = kpiFsBarIn(); return d.textContent; };
  window.SAVEEM = async v => { __sh = []; kpiAssignDocOwnersModal('sepsis'); await W(400); const e = document.querySelector(`.kdo-em[data-nid="${__n[0]}"]`); e.value = v; e.dispatchEvent(new Event('input', { bubbles: true })); const h = e.parentElement.querySelector('.kdo-w').textContent; Swal.clickConfirm(); await W(900); const t = document.querySelector('.swal2-container').textContent, open = !!document.querySelector('.kdo-list'); SHUT(); await W(250); return [h, t, open]; }; }"""
RIGHTS = r"""async r => { const hd = state.nurses.find(x => isHeadRole(x)); currentLocalUser = r === 'admin' ? { id: 'a', role: 'admin', nurseId: null, active: true, username: 'a', name: 'a' } : { id: 'u1', role: 'head', nurseId: hd.id, active: true, username: 'h', name: 'h' }; kpiGv = '_ind_docs'; kpiView = 'docs'; kpiP1State.docSub = 'forms'; const o = {};
  for (const d of KPI_P1_DOCS) for (const st of ['', 'waiting', 'approved', 'rejected', 'sent']) { kpiP1State.subsOk = true; kpiP1State.submissions = st ? [{ perm_key: d.key, period_key: kpiP1Pk(d.key, kpiP1PeriodKey(kpiYm)), status: st, version_no: 1, fy_be: 2570, submitted_by: __n[0], reviewed_at: '2026-12-25T02:41:07Z', snapshot_json: {} }] : []; kpiDocTab = d.key; await renderKpi(); await W(10);
    const box = document.getElementById('kpiWrap'); o[d.key + ':' + st] = [kpiP1Doer(d.key), kpiCanSee(), kpiFsHead(), [...box.querySelectorAll('button[data-k]')].filter(b => b.getClientRects().length && !b.disabled).map(b => b.dataset.k + ':' + (b.dataset.v || b.dataset.pk || b.dataset.doc || '')).sort().join(), [...box.querySelectorAll('.kdoc-page input, .kdoc-page select, .kdoc-page textarea')].filter(e => !e.disabled && !e.readOnly).length]; } return o; }"""
CHG = r"""async () => { kpiGv = '_ind_docs'; kpiView = 'docs'; kpiP1State.docSub = 'forms'; const o = []; for (const k of ['dm', 'ic']) for (const st of ['approved', 'sent']) { const s = { perm_key: k, period_key: kpiP1Pk(k, kpiP1PeriodKey(kpiYm)), status: st, version_no: 1, fy_be: 2570, submitted_by: __n[0], reviewed_at: '2026-12-25T02:41:07Z', snapshot_json: {}, data_changed_after_approve: true };
  kpiP1State.subsOk = true; kpiP1State.submissions = [s]; kpiDocTab = k; await renderKpi(); await W(10); const t = document.getElementById('kpiWrap').textContent, d = document.createElement('div'); d.innerHTML = kpiP1FormApproveBarHTML(k); o.push([k + ':' + st, t.includes('ข้อมูลเปลี่ยนหลังอนุมัติ'), d.textContent.includes('ข้อมูลเปลี่ยนหลังอนุมัติ v1'), !!d.querySelector('[data-k="p1-submit"]') && d.textContent.includes('v2'), !!kpiSendOk(s)]); } return o; }"""
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'K949_FAIL {n} expected {exp}')
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '
        def page(role, w=1366, now='2026-12-25T10:00:00+07:00'):
            cx = br.new_context(viewport={'width': w, 'height': 844}, timezone_id='Asia/Bangkok'); pg = cx.new_page(); pg.clock.install(time=now); pg.errs = []; pg.on('pageerror', lambda e: pg.errs.append(str(e)))
            def route(r):
                u = r.request.url
                for k, v in LIB.items():
                    if k in u: return r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=v)
                r.continue_() if u.startswith(('file:', 'data:', 'blob:')) else r.abort()
            pg.route('**/*', route); pg.goto('file://' + path); pg.wait_for_timeout(1500)
            if not pg.evaluate("() => typeof kpiEmWarn === 'function' && typeof kpiNoVal === 'function'"): return None
            pg.evaluate(SETUP, [role, False, {}]); pg.evaluate(DATA); pg.evaluate("() => switchTab('kpi')"); pg.wait_for_timeout(300); return pg
        pg = page('head')
        if not pg: print('K949_FAIL not in this build'); fails.append('M0'); break
        ev = pg.evaluate; NIL = '– ไม่มีผู้ป่วย ACS ในเดือนนี้'; NY = '– ยังไม่ถึงเดือน'
        C(E + 'M1', ev("() => { const d = kpiStemiOfficialData(2570); return [d.rows[0].vals, d.rows[0].tot, d.rows.every(r => r.vals.slice(3).every(v => v === '-') && r.vals.slice(0, 3).every(v => v !== '-')), d.monthNotes.map(m => m.text).slice(1), d.monthNotes[0].hasData]; }"), [['1', '0', '1'] + ['-'] * 9, '2', True, [NIL, 'HN H2 STEMI — ผู้ป่วยได้รับการส่ง COC ทุกราย'] + [NY] * 9, True])
        C(E + 'M1 other years', ev("() => [2569, 2571].map(y => { const d = kpiStemiOfficialData(y); return [new Set(d.rows[0].vals).size, d.rows[0].vals[0], d.monthNotes[11].text]; })"), [[1, '0', NIL], [1, '-', NY]])
        C(E + 'M2', ev("() => { kpiFsCut = { yBE: 2569, m: 10 }; const d = kpiStemiOfficialData(2570); kpiFsCut = null; return [d.rows[0].vals.slice(0, 3), d.monthNotes[1].text, d.monthNotes[2].text]; }"), [['1', '-', '-'], NY, NY])
        C(E + 'M3 typed wins', ev("async (o) => { const s = kpiDocStore(); s.stemiDoc = { '2570': { cells: { 1: { 4: '7' } }, mNotes: { 1: o[0], 4: 'พิมพ์เอง', 5: o[1] } } }; await kpiDocPersist(s); const d = kpiStemiOfficialData(2570); return [d.rows[0].vals.slice(3, 6), d.monthNotes.slice(3, 6).map(m => m.text), d.monthNotes[1].text]; }", [NIL, NY]), [['-', '7', '-'], [NY, 'พิมพ์เอง', NY], NIL])
        C(E + 'M3 not frozen', ev("""async () => { const s = kpiDocStore(); s.stemiDoc = {}; await kpiDocPersist(s); kpiOpenStemiDocxModal(2570); await W(700); const m = document.querySelector('[data-sdx-m="4"]'); m.value = 'พิมพ์เอง'; m.dispatchEvent(new Event('input', { bubbles: true }));
          Swal.clickDeny(); await W(900); SHUT(); await W(250); const k = kpiDocStore().stemiDoc['2570']; return [k.mNotes, k.cells]; }"""), [{'4': 'พิมพ์เอง'}, {}])
        ev("async () => { const s = kpiDocStore(); s.stemiDoc = {}; await kpiDocPersist(s); }")
        C(E + 'M4', ev("""() => { const d = document.createElement('div'), row = (h, n, a, b) => { d.innerHTML = h; const r = [...d.querySelectorAll('tbody tr')].find(x => x.cells.length > 14 && x.cells[0].textContent === n); return [...r.cells].slice(a, b).map(c => c.textContent.trim()); };
          return [row(kpiStemiSumHTML(), '1', 3, 15), row(kpiStrokeSumHTML(), '1.1', 4, 16), row(kpiDzBuildSumPdfPages('_stroke').join(''), '1.1', 3, 15), row(kpiDzBuildSumPdfPages('_stemi').join(''), '1', 2, 14)]; }"""), [['1', '0', '1'] + ['–'] * 9, ['1', '0', '0'] + ['–'] * 9, ['1', '0', '0'] + ['–'] * 9, ['1', '0', '1'] + ['-'] * 9])
        C(E + 'E1', ev("() => ['a@gmail.com', 'A@Gmail.com ', 'a@googlemail.com', '', 'abc', 'a@hotmail.com', 'a@hotmail.co.th', 'a@icloud.com', 'a@hotmail.com.evil.example.org', 'a@outlook.com'].map(x => (kpiEmWarn(x) || '-')[0])"), ['-'] * 5 + ['ℹ', 'ℹ', '⚠', '⚠', '⚠'])
        ev(DRIVE)
        r = ev("() => SAVEEM('new@icloud.com')"); C(E + 'E1 assign window warns and saves', [r[0][:1], 'ไม่ใช่ Gmail หรือ Hotmail' in r[1], 'บันทึกผู้รับผิดชอบแล้ว' in r[1], r[2], ev("() => __sh.sort()")], ['⚠', True, True, False, ['dm', 'sepsis']])
        r = ev("() => SAVEEM('ok@gmail.com')"); C(E + 'E1 gmail is quiet', [r[0], 'ไม่ใช่ Gmail' in r[1], 'แชร์ไม่สำเร็จ' in r[1]], ['', False, False])
        C(E + 'E1 own window', ev("async () => { kpiP1PromptMyDriveEmail(); await W(400); const i = Swal.getInput(), w = document.querySelector('.swal2-popup .kdo-w'), o = []; for (const v of ['a@icloud.com', 'a@gmail.com']) { i.value = v; i.dispatchEvent(new Event('input', { bubbles: true })); o.push([w.textContent.slice(0, 1), w.getClientRects().length > 0]); } i.value = 'me@icloud.com'; Swal.clickConfirm(); await W(600); const t = document.querySelector('.swal2-container').textContent; SHUT(); await W(250); return [o, t.includes('บันทึกอีเมล Google Drive แล้ว'), t.includes('ไม่ใช่ Gmail')]; }"), [[['⚠', True], ['', False]], True, True])
        # S1
        ev("() => { __em[__n[0]] = 'ok@gmail.com'; __f = { dm: 2 }; localStorage.removeItem('kfs_share'); }")
        C(E + 'S1 named', [ev("() => RUN(true)"), 'แชร์ไม่สำเร็จ: ' + ev("() => kpiDocNm('dm')") + ' (2 คน)' in ev("() => BAR()"), ev("() => localStorage.getItem('kfs_share').includes('@')")], [['dm', 'ic', 'sepsis'] if ev("() => !!kpiShareSig('ic', __em)") else ['dm', 'sepsis'], True, False])
        C(E + 'S1 no endless retry', [ev("() => RUN(false)"), ev("() => RUN(true)"), ev("() => { const m = kpiShareMem(); m.f.dm[1] = '2026-12-24'; kpiShareMem(m); return RUN(false); }")], [[], ['dm'], ['dm']])
        r = ev("() => SAVEEM('two@gmail.com')"); C(E + 'S1 after saving', ['แชร์ไม่สำเร็จ' in r[1], 'ตรวจว่าอีเมลพิมพ์ถูก' in r[1]], [True, True])
        C(E + 'S1 fixed', ev("async () => { __em[__n[0]] = 'two@gmail.com'; __f = {}; const r = await RUN(true); return [r, BAR().includes('แชร์ไม่สำเร็จ'), await RUN(true)]; }"), [['dm'], False, []])
        C(E + 'S2 older bridge', ev("async () => { __old = true; const [h, t] = await SAVEEM('three@gmail.com'); return [t.includes('ตั้งสิทธิ์ Drive แล้ว 2 เอกสาร (4 ไฟล์)'), t.includes('แชร์ไม่สำเร็จ'), t.includes('NaN') || t.includes('undefined')]; }"), [True, False, False])
        # A1 / A2
        h, d = ev(RIGHTS, 'head'), ev(RIGHTS, 'admin'); noMy = lambda v: json.dumps(v, ensure_ascii=False).replace(',view:my', '')  # 'my cases' exists only when the account is also a nurse
        diff = [k for k in h if noMy(h[k]) != noMy(d[k])]; C(E + 'A1 admin = head', [len(h), diff, all(v[1] and v[2] for v in d.values())], [60, [], True])
        if diff: print('   head', h[diff[0]], '\n   admin', d[diff[0]])
        C(E + 'A1 decides', [k for k in ('dm', 'sepsis', 'ic') if 'p1-approve' not in d[k + ':waiting'][3] or 'p1-reject' not in d[k + ':waiting'][3]], [])
        C(E + 'A2 no submitting for the nurse', [[x[k + ':'][0], 'p1-submit:' in x[k + ':'][3]] for x in (h, d) for k in ('dm', 'sepsis', 'ic')], [[False, False]] * 6)
        C(E + 'A3 head sees the change', ev(CHG), [[k + ':' + s, True, True, False, False] for k in ('dm', 'ic') for s in ('approved', 'sent')])
        C(E + 'errors', pg.errs, []); pg.context.close()
        for role, own in (('owner', True), ('nurse', False)):
            pg = page(role); pg.evaluate("() => { Object.keys(kpiDocOwnersMap).forEach(k => delete kpiDocOwnersMap[k]); Object.assign(kpiDocOwnersMap, { dm: [__n[0]], ic: [__n[0]] }); }"); g = pg.evaluate(CHG)
            C(E + 'A3 ' + ('responsible nurse submits again' if own else 'another nurse cannot'), [[x[0], x[3], x[4]] for x in g] + ([[x[1], x[2]] for x in g] if own else []), [[k + ':' + s, own, False] for k in ('dm', 'ic') for s in ('approved', 'sent')] + ([[True, True]] * 4 if own else [])); C(E + 'errors ' + role, pg.errs, []); pg.context.close()
        for w in (390, 1366):
            pg = page('head', w); pg.evaluate(DRIVE); C(E + f'E2 fits {w}', pg.evaluate("async () => { __em[__n[0]] = 'verylongaddressofsomebody@icloud.com'; kpiAssignDocOwnersModal('sepsis'); await W(400); const l = document.querySelector('.kdo-list'), s = [...l.querySelectorAll('.kdo-w')].filter(x => x.getClientRects().length), r = [l.scrollWidth <= l.clientWidth + 1, s.length, document.documentElement.scrollWidth <= innerWidth + 1]; return r; }"), [True, 1, True])
            if a.shots: pg.screenshot(path=os.path.join(a.shots, f'e2_{w}.png'))
            pg.evaluate("() => SHUT()"); pg.wait_for_timeout(300); pg.evaluate("async () => { const m = kpiShareMem(); m.f = { dm: [1, kpiToday()], sepsis: [2, kpiToday()] }; kpiShareMem(m); kpiGv = '_ind_docs'; kpiView = 'docs'; await renderKpi(); }"); pg.wait_for_timeout(300)
            C(E + f'S1 strip {w}', pg.evaluate("() => { const b = document.getElementById('kfsBar'); return [b.textContent.includes('แชร์ไม่สำเร็จ'), b.scrollWidth <= b.clientWidth + 1, document.documentElement.scrollWidth <= innerWidth + 1]; }"), [True, True, True])
            if a.shots: pg.locator('#kfsBar').screenshot(path=os.path.join(a.shots, f'bar_{w}.png'))
            C(E + f'errors {w}', pg.errs, []); pg.context.close()
        br.close()
if fails: raise SystemExit('FAILED: ' + ', '.join(fails))
print('ALL KPI-949 CASES PASSED')
