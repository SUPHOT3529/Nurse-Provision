#!/usr/bin/env python3
# .948 file of a document that ends at the head's approval + backlog Oct-Dec 2569 · Reviewer fixture (fake patients · Drive simulated in the page, nothing leaves it)
# G1 download button only for the responsible nurse, only after approval, never for central documents   G2 the approved PDF is saved with its own name in strict mode, logged, and can be saved again   G3 refused: other nurse, not approved, data changed, status not readable
# G4 works while the background sync is resting, waits while it builds a file   G5 to-do row until the file is downloaded   G6 every such document gives a valid PDF   G7 a document without a nurse: the head gets it
# B1 backlog = one row per document, last, never late   B2 from January 2570 the due dates count   B3 due-date chips, route map and person statistics   B4 the head sees what is missing   B5 fits phone to desktop
# Pass = "ALL KPI-948 CASES PASSED"
import argparse, os, re, base64
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium'); ap.add_argument('--shots', default='')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
src = lambda f: open(os.path.join(here, f), encoding='utf-8').read()
LIB = {k: open('/tmp/' + k, encoding='utf-8').read() for k in ('sweetalert2.all.min.js', 'jszip.min.js', 'html2canvas.min.js', 'jspdf.umd.min.js')}
SETUP = re.search(r'SETUP = r"""(.*?)"""', src('test_915_kpi_link.py'), re.S).group(1)
PREP = re.search(r'PREP = r"""(.*?)"""', src('test_918_kpi_files.py'), re.S).group(1)
DRIVE = re.search(r'DRIVE = r"""(.*?)"""', src('test_941_send_file.py'), re.S).group(1)
SEED = {'dm': {'v': '1', 'data': {'dm': {'2570': {'11': {'admitTotal': 511}, '12': {'admitTotal': 712}}}}}, 'stat': {'v': '1', 'data': {'stat': {'2570': {'months': {'11': {'total': 611, 'bedDays': 811}}}}}}, 'pc': {'v': '1', 'data': {'pc': {'2570': {'months': {'11': {'cancer': 311}}}}}}}
NEW = r"""() => { window.__s = []; window.__a = []; window.__l = []; window.saveAs = (b, n) => { __s.push([n, b]); }; gdAudit = (k, f, c, ok, d) => { __a.push([k, f, ok, d || '']); }; kpiP1LogDownload = async (k, p, f) => { __l.push([k, p, f]); }; kpiTodoPop = () => true;
  const g = state.orgInfo.gdrive || {}; state.orgInfo.gdrive = Object.assign({}, g, { strict: true }); kpiFsRelay = async () => ({ url: 'https://drive.google.com/x' }); localStorage.removeItem('kfs_got');
  window.__b = k => [...document.querySelectorAll(`.kp1-dcard[data-doc="${k}"] [data-k^="p1-"]`)].map(b => b.dataset.k).filter(x => /get|sent|submit|approve/.test(x) && x !== 'p1-submit-zero');
  window.__get = async (k, p) => { __s = []; __a = []; __l = []; const r = await new Promise(ok => { let d = 0; kpiSendGet(k, p).then(x => { d = 1; ok(x); }); const t = setInterval(() => { if (d) return clearInterval(t); const c = Swal.getConfirmButton(), q = Swal.getPopup(); if (Swal.isVisible() && c && getComputedStyle(c).display !== 'none') { window.__t = q.innerText; clearInterval(t); Swal.close(); } }, 100); }); if (Swal.isVisible()) { window.__t = Swal.getPopup().innerText; Swal.close(); } return [r, __s.map(x => x[0])]; };
  window.__todo = g => kpiTodoFor(kpiMe(), kpiCanSee()).filter(x => !g || x.g === g || x.g.startsWith(g)).map(x => [x.k, x.t, x.x, x.p, x.c]); }"""
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'K948_FAIL {n} expected {exp}')
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '
        def page(w=1366, role='owner', now='2026-12-25T10:00:00+07:00'):
            cx = br.new_context(viewport={'width': w, 'height': 900}, timezone_id='Asia/Bangkok'); pg = cx.new_page(); pg.clock.install(time=now); pg.errs = []; pg.on('pageerror', lambda e: pg.errs.append(str(e)))
            def route(r):
                u = r.request.url
                for k, v in LIB.items():
                    if k in u: return r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=v)
                r.continue_() if u.startswith(('file:', 'data:', 'blob:')) else r.abort()
            pg.route('**/*', route); pg.goto('file://' + path); pg.wait_for_timeout(1500)
            if not pg.evaluate("() => typeof kpiSendGet === 'function' && typeof kpiBfList === 'function'"): return None
            pg.evaluate(SETUP, [role, False, SEED]); pg.evaluate(PREP); pg.evaluate(DRIVE); pg.evaluate(NEW); pg.evaluate("() => { kpiYm = { yBE: 2569, m: 11 }; kpiPeriod = { mode: 'month', day: '', from: '', to: '' }; }"); return pg
        pg = page()
        if not pg: print('K948_FAIL no download of the approved file in this build'); fails.append('G0'); break
        ev = pg.evaluate; S = 'ส่ง_DM_2569-11_อนุมัติ v1 25-12-69 09.41.07.pdf'
        see = lambda k, st, x=None: ev("async ([k, st, x]) => { __sub = []; if (st) __ap(k, '2569-11', st, 1, x || {}); await kpiP1SyncCloud(true); await __show(2569, 11); return __b(k); }", [k, st, x])
        C(E + 'G1 own document', [see('dm', None), see('dm', 'waiting'), see('dm', 'rejected'), see('dm', 'approved'), see('dm', 'approved', {'data_changed_after_approve': True})], [['p1-submit'], [], ['p1-submit'], ['p1-get'], ['p1-submit']])
        C(E + 'G1 central and other nurse', [see('ic', 'approved'), see('_stroke', 'approved')], [['p1-sent'], []])
        see('dm', 'approved'); C(E + 'G5 row', ev("() => __todo('get')"), [['dm', '⬇️ อนุมัติแล้ว · โหลดไฟล์ได้', 'เบาหวาน (DM)', '2569-11', 'teal']] if ev("() => kpiDocNm('dm')") == 'เบาหวาน (DM)' else [['dm', '⬇️ อนุมัติแล้ว · โหลดไฟล์ได้', ev("() => kpiDocNm('dm')"), '2569-11', 'teal']])
        # G2: the real button
        ev("async () => { if (window.gx && gx.on()) { gx.doc = 'dm'; gx.open = true; await renderKpi(); } }"); pg.wait_for_timeout(400); pg.click('.kp1-dcard[data-doc="dm"] [data-k="p1-get"]'); pg.wait_for_function("() => __s.length && Swal.isVisible() && document.querySelector('.swal2-popup .ks-t')", timeout=60000); pg.wait_for_timeout(300)
        b = ev("async () => { const x = new Uint8Array(await __s[0][1].arrayBuffer()); let t = ''; for (let i = 0; i < x.length; i += 8192) t += String.fromCharCode(...x.subarray(i, i + 8192)); return btoa(t); }"); b = base64.b64decode(b)
        C(E + 'G2 saved', [ev("() => __s.map(x => x[0])"), b[:4] == b'%PDF', len(b) > 9000, ev("() => gdStrict ? gdStrict() : null") if ev("() => typeof gdStrict === 'function'") else True], [[S], True, True, True])
        C(E + 'G2 logged', ev("() => [__a, __l]"), [[['local_download', S, True, 'kpi_approved']], [['dm', '2569-11', S]]])
        C(E + 'G2 save again', ev("() => { const l = document.querySelector('.swal2-popup .kcx-a a'); return [l.download, l.href.startsWith('blob:'), document.querySelector('.swal2-popup .ks-t').textContent]; }"), [S, True, '✅ ไฟล์ที่อนุมัติ · ฉบับที่ 1'])
        ev("() => Swal.close()"); pg.wait_for_timeout(400); C(E + 'G5 row gone', ev("() => __todo('get')"), []); C(E + 'G5 next version', ev("async () => { __ap('dm', '2569-11', 'approved', 2, { reviewed_at: '2026-12-25T02:59:00Z' }); await kpiP1SyncCloud(true); return __todo('get').length; }"), 1)
        C(E + 'G5 old approval', ev("async () => { __ap('dm', '2569-11', 'approved', 2, { reviewed_at: '2026-12-01T02:59:00Z' }); await kpiP1SyncCloud(true); return __todo('get').length; }"), 0)
        # G3
        for n, k, st, x, tx in (('waiting', 'dm', 'waiting', {}, 'หัวหน้ายังไม่ได้อนุมัติ'), ('rejected', 'dm', 'rejected', {}, 'หัวหน้ายังไม่ได้อนุมัติ'), ('changed', 'dm', 'approved', {'data_changed_after_approve': True}, 'ข้อมูลเปลี่ยนหลังอนุมัติ')):
            r = ev("async ([k, st, x]) => { __sub = []; __ap(k, '2569-11', st, 1, x); const r = await __get(k, '2569-11'); return [...r, __t]; }", [k, st, x]); C(E + 'G3 ' + n, [r[0], r[1], tx in r[2]], [False, [], True])
        C(E + 'G3 other nurse, central', ev("async () => { __sub = []; __ap('_stroke', '2569-11', 'approved', 1); __ap('ic', '2569-11', 'approved', 1); return [await __get('_stroke', '2569-11'), await __get('ic', '2569-11'), await __get('nope', '2569-11')]; }"), [[False, []]] * 3)
        r = ev("async () => { __sub = []; __ap('dm', '2569-11', 'approved', 1); const f = kpiP1SyncCloud; kpiP1SyncCloud = async () => { kpiP1State.subsOk = false; }; const r = await __get('dm', '2569-11'); kpiP1SyncCloud = f; return [...r, __t]; }"); C(E + 'G3 status not readable', [r[0], r[1], 'อ่านสถานะเอกสารไม่สำเร็จ' in r[2]], [False, [], True])
        # G4
        C(E + 'G4 sync resting', ev("async () => { kpiFs.busy = true; kpiFsRest = 1; const r = await __get('dm', '2569-11'); kpiFs.busy = false; kpiFsRest = 0; return r; }"), [True, [S]])
        C(E + 'G4 sync building', ev("async () => { kpiFs.busy = true; let at = 0; setTimeout(() => { at = __s.length; kpiFs.busy = false; }, 1500); const r = await __get('dm', '2569-11'); return [...r, at]; }"), [True, [S], 0])
        C(E + 'G4 state left clean', ev("() => [kpiFsOwnG, kpiFsMiss, kpiFsCut, kpiFs.busy]"), ['', None, None, False])
        # G6
        for k in ('sepsis', 'phlebitis', 'pc', 'stat'):
            r = ev("async k => { __sub = []; __ap(k, '2569-11', 'approved', 1); const r = await __get(k, '2569-11'); const x = __s[0] && new Uint8Array(await __s[0][1].arrayBuffer()); return [r[0], r[1].length, r[1][0] || __t, x ? String.fromCharCode(...x.subarray(0, 4)) : '', x ? x.length > 9000 : false]; }", k); C(E + 'G6 ' + k, [r[0], r[1], r[2].startswith('ส่ง_') and '2569-11_อนุมัติ v1' in r[2], r[3], r[4]], [True, 1, True, '%PDF', True])
        # B1 (25 Dec 2569: Oct and Nov ended)
        ev("async () => { __sub = []; await kpiP1SyncCloud(true); }"); T = ev("() => __todo()"); bf = [t for t in T if t[1].startswith('📝')]; own = ev("() => KPI_P1_DOCS.filter(d => kpiP1IsMyDoc(d.key) && d.key !== 'mr').map(d => d.key).sort()")
        C(E + 'B1 one row per document', [sorted(t[0] for t in bf) == own, all(t[2].endswith('ยังไม่ส่ง ต.ค. พ.ย. 69') and t[3] == '2569-10' and t[4] == 'purp' for t in bf), T[-len(bf):] == bf, any('เลยกำหนด' in t[1] for t in T)], [True, True, True, False])
        C(E + 'B1 after one month is sent', ev("async () => { __ap('dm', '2569-10', 'waiting', 1); await kpiP1SyncCloud(true); return __todo('bf').filter(x => x[0] === 'dm').map(x => [x[2].split(' · ').pop(), x[3]]); }"), [['ยังไม่ส่ง พ.ย. 69', '2569-11']])
        C(E + 'B1 rejected and central', ev("async () => { __sub = []; __ap('dm', '2569-10', 'rejected', 1); __ap('ic', '2569-10', 'approved', 1); await kpiP1SyncCloud(true); return [...__todo('rej'), ...__todo('cen')].map(x => x[1]); }"), ['↩️ ตีกลับแก้', '🌐 ส่งส่วนกลาง'])
        ev("async () => { __sub = []; await kpiP1SyncCloud(true); await kpiTodoGo({ pk: 'dm', p: '2569-10' }); }"); pg.wait_for_timeout(500); C(E + 'B1 opens the month', ev("() => [kpiYm.yBE, kpiYm.m, !!document.querySelector('.kp1-dcard[data-doc=dm]')]"), [2569, 10, True])
        C(E + 'owner errors', pg.errs, []); pg.context.close()
        # B2 B3 (20 Feb 2570: January is late, the backlog is not)
        pg = page(1366, 'owner', '2027-02-20T10:00:00+07:00'); ev = pg.evaluate; T = ev("async () => { __sub = []; await kpiP1SyncCloud(true); return __todo(); }"); dm = [t for t in T if t[0] == 'dm']
        C(E + 'B2', [[t[1] for t in dm], [t[2].split(' · ')[-1] for t in dm][1], [t[3] for t in dm]], [['📤 ยังไม่ส่งหัวหน้า · เลยกำหนด 15 วัน', '📝 งานย้อนหลัง · ไม่นับล่าช้า'], 'ยังไม่ส่ง ต.ค. พ.ย. ธ.ค. 69', ['2570-01', '2569-10']])
        C(E + 'B3 chips', ev("() => [kpiDueTx({ yBE: 2569, m: 12 }), kpiDueTx({ yBE: 2570, m: 1 }, 'dm'), kpiDueTx({ yBE: 2569, m: 10 }, 'mr'), kpiDueTx({ yBE: 2570, m: 1 }, 'mr')]"), ['งานย้อนหลัง · ไม่นับล่าช้า', 'ครบกำหนด ส่งหัวหน้า 5 ก.พ. 70', 'งานย้อนหลัง · ไม่นับล่าช้า', 'ครบกำหนด ส่งหัวหน้า 5 เม.ย. 70'])
        C(E + 'B3 card', ev("async () => { if (window.gx) gx.doc = 'dm'; const t = async (y, m) => { await __show(y, m); return document.querySelector('.kp1-dcard[data-doc=dm] .kp1-dcard-meta').innerText.split('\\n').pop(); }; return [await t(2569, 12), await t(2570, 1)]; }"), ['งานย้อนหลัง · ไม่นับล่าช้า', 'ส่งหัวหน้า 5 ก.พ. 70'])
        C(E + 'B3 route map', ev("() => { const d = KPI_P1_DOCS.find(x => x.key === 'dm'), t = p => { const f = kpiFlow(d, p); return [f.late, f.N[1].t]; }; return [t('2569-11'), t('2570-01')]; }"), [[False, 'ยังไม่ส่ง · ไม่นับล่าช้า'], [True, 'ยังไม่ส่ง · เลย 15 วัน']])
        C(E + 'B3 person statistics', ev("""() => { const n = __n[0], c = (id, a, x) => Object.assign({ id, an: 'AN' + id, hn: 'H' + id, pt_name: id, admit_date: a, nurse_id: n, diseases: [], hapi: {} }, x), k0 = kpiRows, d0 = kpiDaily; kpiRows = [c('p1', '2026-12-02', { discharge_date: '2026-12-05', discharge_logged_at: '2026-12-29T03:00:00Z' }), c('p2', '2027-01-02', { discharge_date: '2027-01-05', discharge_logged_at: '2027-01-29T03:00:00Z' })]; kpiDaily = new Map();
          kpiP1State.submissions = [{ perm_key: 'ic', period_key: '2569-12', status: 'sent', version_no: 1, submitted_by: n, submitted_at: '2027-01-25T03:00:00Z', first_submitted_at: '2027-01-25T03:00:00Z', reviewed_at: '2027-01-09T03:00:00Z', central_sent_by: n, central_sent_at: '2027-01-28T03:00:00Z' }];
          const L = kpiPfCalc({ ev: [], fx: [] }, 2570).flatMap(w => w.L), m = {}; L.forEach(x => { m[x.p] = [...new Set([...(m[x.p] || []), x.k])].sort(); }); kpiRows = k0; kpiDaily = d0; kpiP1State.submissions = []; return [m['2569-12'] || [], (m['2570-01'] || []).includes('head'), (m['2570-01'] || []).includes('dc'), Object.keys(m).filter(p => p < '2570-01')]; }"""), [[], True, True, []])
        C(E + 'B3 errors', pg.errs, []); pg.context.close()
        # B4 + G7
        pg = page(1366, 'head', '2027-01-20T10:00:00+07:00'); ev = pg.evaluate; ev("async () => { __sub = []; __ap('dm', '2569-10', 'approved', 1); __ap('mr', '2569-12', 'waiting', 1); await kpiP1SyncCloud(true); await __show(2570, 1); }"); pg.wait_for_timeout(300)
        t = ev("() => { const d = document.querySelector('#hubBf'); d.open = true; return d.innerText; }"); C(E + 'B4 head', ['11 เอกสาร' in t, 'พ.ย. ธ.ค. 69' in t, 'ต.ค. พ.ย. ธ.ค. 69' in t, 'ไตรมาส' in t.replace('ให้ครบไตรมาส', ''), 'ไม่นับล่าช้า' in t], [True, True, True, False, True]); C(E + 'B4 who', ev("() => { const L = document.querySelector('#hubBf div').innerText.split('\\n').filter(x => x.includes('👤')), W = kpiBfList(() => true).map(x => kpiDocOwners(x.d.key).map(kpiNm).filter(n => n !== '–').join(', ') || 'ยังไม่มีผู้รับผิดชอบ'); return [L.length, L.every((x, i) => x.endsWith('👤 ' + W[i])), W.some(x => x !== 'ยังไม่มีผู้รับผิดชอบ')]; }"), [11, True, True])
        C(E + 'B4 gone when complete', ev("async () => { KPI_P1_DOCS.forEach(d => ['2569-10', '2569-11', '2569-12'].forEach(p => __ap(d.key, p, 'approved', 1))); await kpiP1SyncCloud(true); await __show(2570, 1); return document.querySelectorAll('#hubBf').length; }"), 0)
        C(E + 'G7 head downloads with or without a nurse assigned (.956)', ev("async () => { __sub = []; ['_stroke', 'dm'].forEach(k => __ap(k, '2569-11', 'approved', 1)); await kpiP1SyncCloud(true); const o = kpiDocOwnersMap._stroke; delete kpiDocOwnersMap._stroke; await __show(2569, 11); const r = [__b('_stroke'), kpiP1HasOwner('dm') ? __b('dm') : [], (await __get('_stroke', '2569-11'))[0]]; if (o) kpiDocOwnersMap._stroke = o; return r; }"), [['p1-get'], ['p1-get'], True]); C(E + 'head errors', pg.errs, []); pg.context.close()
        # B5
        FIT = "L => [L.length > 0, L.filter(e => { const q = e.getBoundingClientRect(); return q.width && (q.left < 0 || q.right > innerWidth + 1 || e.scrollWidth > e.clientWidth + 2 && getComputedStyle(e).display !== 'inline'); }).map(e => e.className + ':' + e.textContent.slice(0, 40)), document.documentElement.scrollWidth <= innerWidth]"
        for role in ('owner', 'head'):   # one page per role, resized: the hub, then (nurse) the page with the to-do rows
            pg = page(1366, role); ev = pg.evaluate; ev("async () => { __sub = []; __ap('dm', '2569-11', 'approved', 1); await kpiP1SyncCloud(true); }")
            for v, sel in (('docs', '#hubBf, #hubBf summary, #hubBf div'),) if role == 'head' else (('docs', '[data-k=p1-get]'), ('my', '.kp1-todo-item, .kp1-todo-item .kp1-chip')):
                ev("async v => { await __show(2569, 11); if (window.gx && gx.on()) { gx.doc = 'dm'; gx.open = true; await renderKpi(); } if (v !== 'docs') { kpiView = v; renderKpi(); } }", v)
                for w in (320, 390, 820, 1366):
                    pg.set_viewport_size({'width': w, 'height': 900}); pg.wait_for_timeout(300); ev("() => { document.querySelectorAll('#hubBf, .kp1-td-m, .kp1-one946').forEach(d => { d.open = true; }); const e = document.querySelector('#hubBf, [data-k=p1-get], .kp1-todo-item'); if (e) e.scrollIntoView({ block: 'center' }); }"); pg.wait_for_timeout(150)
                    C(E + f'B5 {role} {v} {w}', ev(f"s => ({FIT})([...document.querySelectorAll(s)].filter(e => e.getClientRects().length))", sel), [True, [], True])
                    if a.shots:
                        for th in ('', 'dk'): ev("t => document.documentElement.classList.toggle('dk', !!t)", th); pg.wait_for_timeout(200); pg.screenshot(path=f'{a.shots}/{role}_{v}_{w}{th}.png')
                        ev("() => document.documentElement.classList.remove('dk')")
            C(E + f'B5 {role} errors', pg.errs, []); pg.context.close()
        br.close()
if fails: print('FAILED', fails); raise SystemExit(1)
print('ALL KPI-948 CASES PASSED')
