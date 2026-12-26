#!/usr/bin/env python3
# .917 central submission · Reviewer fixture (fake data · every request leaving the page is recorded, nothing reaches a real sheet)
# S1 saving any document sends nothing outside (IC used to write the hospital sheet immediately)   S2 only HAPI · Nursing Outcome · IC have a send step, others finish at approval
# S3 numbers shown = saved numbers, right order for paste   S4 no patient name/HN/AN in the dialog or clipboard   S5 blank is shown as blank, never as 0, and no block copy
# S6 cancel = no status change   S7 not approved / changed after approval = refused   S8 hospital-total sheets carry the warning   S9 links: own link kept, bad link refused
# S10 NSO + VAP/CAUTI/CLABSI fields saved and reloaded   S11 deleted Stroke sheet replaced even when the old link is stored, only for people with the document right, Care Map saved   S12 counters use 3 documents   S13 fits 390/820/1366
# S14 (.947) satisfaction and NSO are optional, the 2569 files are named as last year's until the ward sets its own link
# Pass = "ALL KPI-917 CASES PASSED"
import argparse, os, sys, re, json
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium'); ap.add_argument('--shots', default='')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []
swal = open('/tmp/sweetalert2.all.min.js', encoding='utf-8').read()
SETUP = re.search(r'SETUP = r"""(.*?)"""', open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'test_915_kpi_link.py'), encoding='utf-8').read(), re.S).group(1)
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'K917_FAIL {n} expected {exp}')
PREP = r"""() => { state.orgInfo.ward = 'หอผู้ป่วยอายุรกรรมชาย'; state.orgInfo.gdrive = { email: 't@example.com', url: 'https://script.google.com/macros/s/TEST/exec', token: 'x'.repeat(40), folderId: 'f' };
  window.__clip = []; try { Object.defineProperty(navigator, 'clipboard', { configurable: true, value: { writeText: async t => { __clip.push(t); } } }); } catch (e) {}
  kpiDocOwnersMap = {}; kpiDocOwnersLoad = async () => { kpiDocOwnersMap = {}; }; kpiP1EnsureDriveEmail = async () => true;
  kpiRows = [{ id: '1', an: 'ANลับ', hn: 'HNลับ', pt_name: 'ผู้ป่วยลับ', admit_date: '2027-01-03', nurse_id: __n[0], diseases: ['_stroke'], hapi: { stroke: { cmap: 'Y' } }, braden: 12, new_status: 'เกิด', new_date: '2027-01-05', new_stage: '2' }];
  window.__sub = (k, st, chg) => { kpiP1State.submissions = (kpiP1State.submissions || []).filter(s => s.perm_key !== k).concat({ perm_key: k, period_key: '2570-01', status: st, version_no: 1, data_changed_after_approve: !!chg }); }; }"""
SENT = "k => { const b = document.createElement('i'); b.dataset.pk = k; kpiP1HandleAction('p1-sent', b); }"
DLG = "() => [...document.querySelectorAll('.kcx-s')].map(s => [s.querySelector('h4').textContent, [...s.querySelectorAll('.kcx-v')].map(v => v.querySelector('b').textContent), !!s.querySelector('.kcx-w'), !!s.querySelector('.kcx-a button')])"
MARK = "() => __log.filter(x => x[0] === 'kpi_doc_mark_central_sent').length"
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '
        for w in (390, 820, 1366):
            cx = br.new_context(viewport={'width': w, 'height': 900}, timezone_id='Asia/Bangkok'); pg = cx.new_page(); pg.clock.install(time='2027-01-20T10:00:00+07:00'); out = []
            def route(r):
                u = r.request.url
                if 'sweetalert2' in u: return r.fulfill(status=200, content_type='application/javascript', body=swal)
                if u.startswith('file:'): return r.continue_()
                out.append(u[:60]); r.abort()
            pg.route('**/*', route); pg.errs = []; pg.on('pageerror', lambda e: pg.errs.append(str(e)))
            pg.goto('file://' + path); pg.clock.run_for(1500)
            if not pg.evaluate("() => typeof kpiCentralDlg === 'function'"): print('K917_FAIL no central dialog in this build'); fails.append('S0'); break
            pg.evaluate(SETUP, ['head', False, {}]); pg.evaluate(PREP); pg.evaluate("async () => { await kpiDocCloudLoad(true); }")
            wait = lambda: (pg.clock.run_for(700), pg.wait_for_timeout(120), pg.clock.run_for(700))
            def close(): pg.evaluate("() => { try { Swal.close(); } catch (e) {} }"); wait(); [(pg.wait_for_timeout(80), pg.clock.run_for(80)) for _ in range(25) if pg.evaluate("() => !!document.querySelector('.swal2-container')")]
            pg.evaluate("() => { switchTab('kpi'); kpiView = 'docs'; kpiGv = '_ind_docs'; kpiP1State.docSub = 'forms'; kpiDocYmApply({ yBE: 2570, m: 1 }); kpiYm = { yBE: 2570, m: 1 }; }"); wait(); out.clear()
            show = lambda fn: pg.evaluate("f => { let d = document.getElementById('zzT'); if (!d) { d = document.createElement('div'); d.id = 'zzT'; document.body.appendChild(d); } d.innerHTML = window.eval(f)(); }", fn)
            show('kpiDocIcHTML'); wait()
            has = pg.evaluate("() => !!document.getElementById('icVap')")
            pg.evaluate("() => { const S = (i, v) => { const e = document.querySelector('#zzT #' + i); if (e) e.value = v; }; document.querySelectorAll('#kpiWrap #icDc').forEach(x => x.closest('section').remove()); S('icDc', 150); S('icDays', 600); S('icHai', 2); S('icCase', 'HNลับ ผู้ป่วยลับ'); S('icVap', 0); S('icVent', 12); S('icCauti', 1); S('icCath', 90); S('icClabsi', 0); kpiDocIcSave(); }"); wait(); close()
            C(E + f'S1 IC save {w}', [out[:], pg.evaluate("() => (__S.ic.data.icByDept['อายุรกรรมชาย']['2570']['1'] || {}).days")], [[], 600])
            if not has: print('K917_FAIL old build: no central dialog'); fails.append('S10'); break
            show('kpiDocNoHTML'); pg.evaluate("() => { const S = (i, v) => { document.querySelector('#zzT #' + i).value = v; }; document.querySelectorAll('#kpiWrap #noMed').forEach(x => x.closest('section').remove()); S('noMed', 0); S('noDays', 600); S('noFall', 1); S('noFallGI', 0); S('noFallCatch', 5); S('noReadm', 7); S('noPrevDc', 140); S('noSatScore', 1380); S('noSatFull', 1500); S('ns_n91', 4); S('ns_n94', 18); kpiDocNoSave(); }"); wait(); close()
            C(E + f'S10 {w}', pg.evaluate("() => { const r = __S.ic.data.icByDept['อายุรกรรมชาย']['2570']['1'], n = __S.no.data.no['2570']['1']; return [r.vap, r.ventDays, r.cauti, r.cathDays, r.clabsi, r.cvcDays, n.nso.n91, n.nso.n94, n.nso.n92]; }"), [0, 12, 1, 90, 0, '', '4', '18', ''])
            show('kpiDocNoHTML'); C(E + f'S10 reload {w}', pg.evaluate("() => { kpiDocNoSelect('nso'); return [document.querySelector('#zzT #ns_n91').value, getComputedStyle(document.querySelector('#zzT .f-nso[data-no-blk]')).display]; }"), ['4', 'block'])
            C(E + f'S13 form {w}', pg.evaluate("() => [...document.querySelectorAll('#zzT .kdoc-fcard, #zzT input')].every(e => { const r = e.getBoundingClientRect(); return !r.width || r.right <= innerWidth + 1; })"), True)
            pg.evaluate("() => { document.getElementById('zzT').remove(); }")
            C(E + f'S2 {w}', pg.evaluate("() => KPI_P1_DOCS.filter(d => { __sub(d.key, 'approved'); return kpiP1WfActs(d.key, kpiP1SubFor(d.key, '2570-01'), true).join('').includes('p1-sent'); }).map(d => d.key)"), ['pi', 'ic', 'no'])
            C(E + f'S12 {w}', pg.evaluate("() => { __sub('ic', 'sent'); __sub('dm', 'sent'); const d = kpiP1DocStats('2570-01'); __sub('ic', 'approved'); return [d.sent, d.cen, d.total]; }"), [1, 3, 12])
            pg.evaluate(SENT, 'ic'); wait(); C(E + f'S3 ic {w}', pg.evaluate(DLG), [['🦠 ลงยอด 2570', ['150', '600', '2', '3.33'], False, True], ['🦠 IC (VAP/CAUTI/CLABSI)', ['0', '12', '1', '90', '0', 'ยังไม่ลง'], True, False]])
            pg.evaluate("() => document.querySelector('.kcx-a button').click()"); wait(); C(E + f'S3 ic copy {w}', pg.evaluate("() => __clip.pop()"), '150\t600\t2')
            C(E + f'S4 ic {w}', pg.evaluate("() => /ลับ/.test(document.querySelector('.swal2-popup').innerHTML)"), False)
            C(E + f'S13 dlg {w}', pg.evaluate("() => { const b = document.querySelector('.swal2-popup').getBoundingClientRect(); return b.left >= 0 && b.right <= innerWidth && [...document.querySelectorAll('.kcx-v,.kcx-s')].every(e => e.scrollWidth <= e.clientWidth + 1); }"), True)
            JS = "() => [...document.querySelectorAll('.kcx-a > *')].every(e => { const c = getComputedStyle(e); return c.color !== c.backgroundColor && c.backgroundColor !== 'rgba(0, 0, 0, 0)' && e.getBoundingClientRect().height >= 40; })"
            for _ in range(20):   # ป๊อปอัปยังขยับอยู่ → รอให้นิ่ง
                ok = pg.evaluate(JS)
                if ok: break
                wait()
            C(E + f'S13 open button {w}', ok, True)
            if a.shots: pg.screenshot(path=f'{a.shots}/ic_{w}.png')
            n0 = pg.evaluate(MARK); pg.evaluate("() => Swal.clickCancel()"); wait(); C(E + f'S6 {w}', pg.evaluate(MARK) - n0, 0)
            pg.evaluate("() => { const d = kpiDocCloud.P.ic.data; Object.values(d.icByDept || {}).concat([d.ic || {}]).forEach(y => { const r = (y['2570'] || {})['1']; if (r) KPI_IC70_F.map(x => x[0]).concat(['dc', 'days', 'hai']).forEach(k => { if (r[k] === '' || r[k] == null) r[k] = 0; }); }); }")   # .923: every total filled
            pg.evaluate(SENT, 'ic'); wait(); pg.evaluate("() => Swal.clickConfirm()"); wait(); C(E + f'S6 confirm {w}', pg.evaluate(MARK) - n0, 1); close()
            pg.evaluate(SENT, 'no'); wait(); C(E + f'S3 no {w}', pg.evaluate(DLG), [['💊 MED Error', ['0', '600'], False, True], ['⚠️ Falling', ['1', '0', '600', '5'], False, False], ['🔄 Re-admit', ['7', '140'], False, True], ['😊 ความพึงพอใจ', ['1380', '1500'], True, False], ['👩‍⚕️ NSO', ['4', 'ยังไม่ลง', 'ยังไม่ลง', '18'] + ['ยังไม่ลง'] * 4, True, False]])
            C(E + f'S9 links {w}', pg.evaluate("() => [...document.querySelectorAll('.kcx-a a')].map(x => (x.href.match(/\\/d\\/(.{6})/) || [])[1])"), ['1-TZRF', '1qrQqt', '1WQceo', '1YTwwd', '1JOPK8'])
            if a.shots: pg.screenshot(path=f'{a.shots}/no_{w}.png')
            close(); pg.evaluate("() => { kpiDocCloud.P = Object.assign({}, kpiDocCloud.P, { pi: { v: 'p1', full: true, data: { piTot: { '2570': { '1': { el: 60, rk: 8, rd: 55 } } } } } }); }"); pg.evaluate(SENT, 'pi'); wait(); d = pg.evaluate(DLG); C(E + f'S3 pi {w}', d[1], ['📊 ยอดรายเดือน HAPI', ['60', '8', '55', '0', '1', '0', '0', '0', '0', '0'], False, True]); C(E + f'S4 pi {w}', pg.evaluate("() => /ลับ/.test(document.querySelector('.swal2-popup').innerHTML)"), False); close()
            pg.evaluate("() => { __sub('no', 'approved'); }"); pg.evaluate(SENT, 'no'); wait(); C(E + f'S14 optional {w}', pg.evaluate("() => [kpiCentralMiss(kpiCentralPlan('no', '2570-01')), [...document.querySelectorAll('.kcx-s')].map(s => s.innerText.includes('ไฟล์ปีงบ 2569')), [...document.querySelectorAll('.kcx-s small')].slice(3).map(x => x.textContent), kpiCentralPlan('no', '2569-09').filter(x => x.old).length]"), [[], [False, False, False, True, True], ['คอลัมน์ "มค 70" · ไม่บังคับกรอก'] * 2, 0])
            n0 = pg.evaluate(MARK); pg.evaluate("() => Swal.clickConfirm()"); wait(); C(E + f'S14 sent {w}', pg.evaluate(MARK) - n0, 1); close(); C(E + f'S14 own link {w}', pg.evaluate("() => { const L = kpiDocCloud.P.no.data; const o = L.noLinks; L.noLinks = { nso: 'https://example.com/n70' }; const r = kpiCentralPlan('no', '2570-01').map(x => x.old || 0); L.noLinks = o; return r; }"), [0, 0, 0, 2570, 0])
            n0 = pg.evaluate(MARK); pg.evaluate(SENT, 'sepsis'); wait(); C(E + f'S2 none {w}', [pg.evaluate(MARK) - n0, pg.evaluate("() => Swal.isVisible()")], [0, False])
            for st, chg, tx in (('waiting', False, 'ต้องให้หัวหน้าอนุมัติก่อน'), ('approved', True, 'ข้อมูลเปลี่ยนหลังอนุมัติ')):
                pg.evaluate("([s, c]) => { __sub('pi', s, c); kpiOpenDzDoc('pi'); }", [st, chg]); wait(); C(E + f'S7 no send button {st} {w}', pg.evaluate("() => [!!document.querySelector('.kdoc-pop'), !!document.getElementById('kdocSend'), document.querySelector('.swal2-popup').innerText.includes('ส่งส่วนกลางได้หลังอนุมัติ')]"), [True, False, True]); close()   # .952: the button appears only after approval
                n0 = pg.evaluate(MARK); pg.evaluate("() => { __sub('pi', 'approved'); kpiOpenDzDoc('pi'); }"); wait(); pg.evaluate("([s, c]) => { Object.assign(kpiP1State.submissions.find(x => x.perm_key === 'pi'), { status: s, data_changed_after_approve: c }); document.getElementById('kdocSend').click(); }", [st, chg]); wait(); C(E + f'S7 no mark {st} {w}', pg.evaluate(MARK) - n0, 0); C(E + f'S7 {st} {w}', tx in pg.evaluate("() => document.querySelector('.swal2-popup').innerText"), True); close()
            pg.evaluate("() => kpiOpenDzDoc('_stroke')"); wait(); C(E + f'S11 stroke {w}', pg.evaluate("() => [!!document.getElementById('kdocSend'), /1InFJlbHaKT5/.test(document.querySelector('.swal2-popup').innerHTML), /1SlIKzo7ZvSp78/.test(document.querySelector('.swal2-popup').innerHTML)]"), [False, False, True]); close()
            C(E + f'S11 stored {w}', pg.evaluate("() => { const b = u => kpiDocBuild({ strokeUrl: u }).strokeUrl; const u0 = currentLocalUser; currentLocalUser = { id: 'u9', role: 'nurse', nurseId: __n[1], active: true, username: 'n', name: 'n' }; kpiOpenDzDoc('_stroke'); const h = /1SlIKzo7ZvSp78/.test(document.querySelector('.swal2-popup').innerHTML); currentLocalUser = u0; return [/1SlIKzo/.test(b('https://docs.google.com/spreadsheets/d/1InFJlbHaKT5SbbtJE5Hr4MPL_9ZFcPeh/edit')), b('https://x.example/new'), h]; }"), [True, 'https://x.example/new', False]); close()
            C(E + f'S11 form {w}', pg.evaluate("() => { const d = document.createElement('div'); d.innerHTML = kpiStrokeFormHTML(kpiRows[0]); document.body.appendChild(d); const r = [document.getElementById('stCmap').value, kpiReadStrokeForm().cmap]; d.remove(); return r; }"), ['Y', 'Y'])
            pg.evaluate("() => { kpiDocNoEditUrl(); }"); wait(); pg.evaluate("() => { document.getElementById('cl_med').value = 'javascript:alert(1)'; Swal.clickConfirm(); }"); wait(); bad = pg.evaluate("() => !!document.querySelector('.swal2-validation-message') && Swal.isVisible()")
            pg.evaluate("() => { document.getElementById('cl_med').value = 'https://example.com/m'; Swal.clickConfirm(); }"); wait(); close(); C(E + f'S9 edit {w}', [bad, pg.evaluate("() => [kpiCentralLink('med'), kpiCentralLink('fall').includes('1qrQqt'), __S.no.data.no['2570']['1'].days]")], [True, ['https://example.com/m', True, '600']])
            C(E + f'S1 total {w}', out, []); C(E + f'errors {w}', pg.errs, []); cx.close()
        br.close()
if fails: print(f'KPI-917 FAILED: {len(fails)} problem(s)'); sys.exit(1)
print('ALL KPI-917 CASES PASSED')
