#!/usr/bin/env python3
# .941 one file to send per document per month · Reviewer fixture (fake patients · Drive simulated in the page, nothing leaves it)
# T1 one draft PDF per document per month (record audit: per quarter), work files are Excel/Word only   T2 the months after the chosen one are not in that month's file
# T3 approve = one sent file, draft and old-style PDFs leave the folder, hand-kept files stay   T4 data changed = old copy renamed "cancelled", new draft, approved again = version 2
# T5 a failed upload never removes an old file   T6 the card: month list, one file marked to send, cancelled copy, work files named   T7 saving a PDF to Drive opens the month's file   T8 owner's device never cleans   T9 fits phone to desktop
# Pass = "ALL KPI-941 CASES PASSED"
import argparse, os, re, base64
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium'); ap.add_argument('--shots', default=''); ap.add_argument('--dump', default='')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
src = lambda f: open(os.path.join(here, f), encoding='utf-8').read()
LIB = {k: open('/tmp/' + k, encoding='utf-8').read() for k in ('sweetalert2.all.min.js', 'jszip.min.js', 'html2canvas.min.js', 'jspdf.umd.min.js')}
SETUP = re.search(r'SETUP = r"""(.*?)"""', src('test_915_kpi_link.py'), re.S).group(1)
PREP = re.search(r'PREP = r"""(.*?)"""', src('test_918_kpi_files.py'), re.S).group(1)
SEED = {'dm': {'v': '1', 'data': {'dm': {'2570': {'11': {'admitTotal': 511}, '12': {'admitTotal': 712}}}}}, 'no': {'v': '1', 'data': {'no': {'2570': {'11': {'med': 3}, '12': {'med': 4}}}}},
        'ic': {'v': '1', 'data': {'ic': {'2570': {'11': {'dc': 50, 'days': 811, 'hai': 1}, '12': {'dc': 60, 'days': 912, 'hai': 2}}}}}, 'stat': {'v': '1', 'data': {'stat': {'2570': {'months': {'11': {'total': 611, 'bedDays': 811}, '12': {'total': 612, 'bedDays': 912}}}}}},
        'risk': {'v': '1', 'data': {'risk': {'2570': {'matrix': {'11': {'A': 411}, '12': {'A': 412}}}}}}, 'pc': {'v': '1', 'data': {'pc': {'2570': {'months': {'11': {'cancer': 311}, '12': {'cancer': 312}}}}}},
        'phlebitis': {'v': '1', 'data': {'phlebitis': {'2570': [{'name': 'x', 'site': 'NOVSITE', 'foundDate': '2026-11-09', 'grade': 2}, {'name': 'y', 'site': 'DECSITE', 'foundDate': '2026-12-09', 'grade': 1}]}}}}
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'K941_FAIL {n} expected {exp}')
DRIVE = r"""() => { let n = 0; window.__rm = []; window.__rn = []; const row = (fn, pk, note) => ({ filename: fn, perm_key: pk, note, category: 'FILE KPI 2570', drive_file_id: 'FILE_' + (++n) + '_0123456789', drive_url: 'https://drive.google.com/file/d/F' + n + '/view', updated_at: '2026-12-23T03:00:00Z' }); window.__row = row;
  const of = window.fetch; window.fetch = async (u, o) => { if (!/script\.google\.com/.test(String(u))) return of(u, o); const b = JSON.parse(o.body), J = j => ({ ok: true, json: async () => j }), byId = __W.find(x => x.drive_file_id === b.fileId);
    if (b.action === 'delete') { __rm.push(byId.filename); __W = __W.filter(x => x !== byId); return J({ ok: true, supabaseSynced: true }); }
    if (b.action === 'update') { __rn.push([byId.filename, b.newName, b.category]); byId.filename = b.newName; return J({ ok: true, supabaseSynced: true }); }
    if (b.action !== 'upload') return of(u, o); if (__failFn && b.filename.includes(__failFn)) return J({ ok: false, error: 'quota' });
    __up.push(b.filename); __D[b.filename] = b; let r = __W.find(x => x.filename === b.filename); if (!r) __W.push(r = row(b.filename, b.permKey || null, b.note)); r.note = b.note; r.updated_at = '2026-12-25T03:00:00Z';
    return J({ ok: true, name: b.filename, fileId: r.drive_file_id, url: r.drive_url, folderUrl: 'https://drive.google.com/x', supabaseSynced: true }); };
  window.__sub = []; const f0 = supabaseClient.from; supabaseClient.from = t => { if (t !== 'kpi_doc_submissions') return f0(t); const r = Promise.resolve({ data: JSON.parse(JSON.stringify(__sub)), error: null }), h = { get: (q, k) => k === 'then' ? r.then.bind(r) : () => new Proxy({}, h) }; return new Proxy({}, h); };
  const r0 = window.__rpc; window.__rpc = async (nm, q) => { if (nm !== 'kpi_doc_lock_pdf') return r0(nm, q); const s = __sub.find(x => x.perm_key === q.p_perm_key && x.period_key === q.p_period_key); s.snapshot_json = { pdf: { id: q.p_file_id, url: q.p_url, v: q.p_version_no, at: '2026-12-25T04:00:00Z' } }; return { data: JSON.parse(JSON.stringify(s)), error: null }; };
  window.__ap = (k, p, st, v, x) => { __sub = __sub.filter(s => !(s.perm_key === k && s.period_key === p)).concat(Object.assign({ perm_key: k, period_key: p, status: st, version_no: v, fy_be: 2570, reviewed_at: '2026-12-25T02:41:07Z', data_changed_after_approve: false, snapshot_json: {} }, x)); };
  kpiP1SyncCloud = async f => { if (f) kpiDocCloud.at = 0; kpiP1State.submissions = JSON.parse(JSON.stringify(__sub)); kpiP1State.subsOk = true; return kpiP1State; };
  const run = kpiFsRun; kpiFsRun = async f => f ? run(f) : undefined;   /* .945: only the runs this test asks for, no background sync in between */
  window.__go = async () => { __up = []; __rm = []; __rn = []; kpiFs.sig = ''; await kpiP1SyncCloud(true); await kpiFsRun(true); return kpiFs.err; };
  window.__show = async (y, m) => { switchTab('kpi'); kpiYm = { yBE: y, m }; kpiView = 'docs'; kpiGv = '_ind_docs'; kpiP1State.docSub = 'hub'; await kpiFsMineLoad(true); renderKpi(); };
  window.__card = k => { const c = document.querySelector(`.kp1-dcard[data-doc="${k}"]`); return [...c.querySelectorAll('.ks')].map(e => [e.className, (e.querySelector('.ks-t') || {}).textContent, (e.querySelector(':scope > b') || {}).textContent || '', e.tagName]); }; }"""
SEE = "() => [__up.filter(f => !/^ข้อมูลรวม_/.test(f)), __rm, __rn]"   # the ward summary workbook shows document status, so it is updated too
OLD = ['ลงยอด_2570_พ.ย..pdf', 'ลงยอด_IC_HAI_2570_อายุรกรรมชาย.pdf', 'MED error_พย69.pdf', 'KPI_แผลกดทับ_พฤศจิกายน_2569.pdf', 'DM_หอ_ปีงบ2570.pdf']
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '
        def page(w=1366, role='head'):
            cx = br.new_context(viewport={'width': w, 'height': 900}, timezone_id='Asia/Bangkok'); pg = cx.new_page(); pg.clock.install(time='2026-12-25T10:00:00+07:00'); pg.errs = []; pg.on('pageerror', lambda e: pg.errs.append(str(e)))
            def route(r):
                u = r.request.url
                for k, v in LIB.items():
                    if k in u: return r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=v)
                r.continue_() if u.startswith(('file:', 'data:', 'blob:')) else r.abort()
            pg.route('**/*', route); pg.goto('file://' + path); pg.wait_for_timeout(1500)
            if not pg.evaluate("() => typeof kpiSendRun === 'function'"): return None
            pg.evaluate(SETUP, [role, False, SEED]); pg.evaluate(PREP); pg.evaluate(DRIVE); pg.evaluate("() => { kpiYm = { yBE: 2569, m: 11 }; kpiPeriod = { mode: 'month', day: '', from: '', to: '' }; }"); return pg
        pg = page()
        if not pg: print('K941_FAIL no single file to send in this build'); fails.append('T0'); break
        # T5 first: one document fails, its old file stays; hand-kept and hand-edited files are never touched
        pg.evaluate("L => { L.forEach(f => __W.push(__row(f, /^DM/.test(f) ? 'dm' : /^MED/.test(f) ? 'no' : /^KPI/.test(f) ? 'pi' : 'ic', 'ซิงก์ abc123'))); __W.push(__row('ตารางของฉัน.pdf', 'ic', ''), __row('ลงยอด_2570_ต.ค. (แก้มือ 2026-12-23 10.00).pdf', 'ic', 'ซิงก์ abc123'), __row('Service_Profile_x.pdf', null, 'ซิงก์ abc123')); }", OLD)
        pg.evaluate("() => { __failFn = 'ร่าง_DM_2569-12'; }"); e1 = pg.evaluate("() => __go()"); C(E + 'T5 failed document keeps its old file', [e1, sorted(pg.evaluate("() => __rm"))], ['ส่งไม่สำเร็จ 1 ไฟล์', sorted(OLD[:4])])
        L = pg.evaluate("() => kpiFs.list.map(x => [x.pk, x.fn, x.err || ''])"); D = pg.evaluate("() => Object.fromEntries(Object.entries(__D).map(([k, b]) => [k, b.dataBase64]))")
        pg.evaluate("() => { __failFn = ''; }"); C(E + 'T5 next time', [pg.evaluate("() => __go()"), pg.evaluate("() => __up"), pg.evaluate("() => __rm")], ['', ['ร่าง_DM_2569-12.pdf'], [OLD[4]]])
        pdf = sorted(f for k, f, _ in L if k and f.endswith('.pdf')); exp = sorted([f'ร่าง_{n}_{m}.pdf' for n in ('HAPI', 'Stroke', 'STEMI', 'Sepsis', 'DM', 'Palliative', 'Phlebitis', 'IC', 'Outcome', 'สถิติหอ', 'ความเสี่ยง') for m in ('2569-10', '2569-11', '2569-12')] + ['ร่าง_เวชระเบียน_2570-Q1.pdf'])
        C(E + 'T1', pdf == exp, True); C(E + 'T1 valid', [k for k, v in D.items() if k.endswith('.pdf') and (base64.b64decode(v)[:4] != b'%PDF' or len(base64.b64decode(v)) < 9000)], [])
        if a.dump:
            for k, v in D.items(): open(os.path.join(a.dump, k), 'wb').write(base64.b64decode(v))
        # T2: what is written in each month's file
        TX = "async ([k, m]) => { const f = await kpiFsGrab({ ym: { yBE: 2569, m }, per: KPI_SEND[k].per, run: () => kpiSendRun(k, { yBE: 2569, m }) }); return (await f.html()).join(' '); }"
        for k, nov, dec in (('dm', '511', '712'), ('stat', '811', '912'), ('risk', '411', '412'), ('pc', '311', '312'), ('ic', '811', '912'), ('phlebitis', 'NOVSITE', 'DECSITE')):
            t11, t12 = pg.evaluate(TX, [k, 11]), pg.evaluate(TX, [k, 12]); C(E + f'T2 {k}', [nov in t11, dec in t11, nov in t12, dec in t12, 'ฉบับร่าง ยังไม่อนุมัติ ห้ามส่ง' in t11], [True, False, True, True, True])
        pg.evaluate("() => { window.__k = kpiRows; const P = (id, d, dz, x) => Object.assign({ id, an: 'AN' + id, hn: 'HN' + id, pt_name: id, admit_date: d, nurse_id: __n[0], diseases: dz, hapi: {}, braden: 12, bi: 20 }, x); kpiRows = [P('a', '2026-11-03', ['_stroke', '_stemi'], { discharge_date: '2026-11-09', new_status: 'เกิด', new_date: '2026-11-05', new_stage: '2' }), P('b', '2026-12-03', ['_stroke', '_stemi'], { new_status: 'เกิด', new_date: '2026-12-10', new_stage: '3' }), P('c', '2026-12-04', ['_stroke', '_stemi'])]; }")
        # patient documents: yearly totals inside the November file stop at November (1 patient, not 3)
        TOT = "([k, m]) => { kpiFsCut = m && { yBE: 2569, m }; try { if (k === 'pi') return kpiHapiFY(2570).filter(x => !x.fut).length; const b = k === '_stroke' ? kpiDzStrokeRows(2570) : kpiStemiOfficialData(2570); return [b.Y.n, b.months[1].c.n, b.months[2].c.n]; } finally { kpiFsCut = null; } }"
        C(E + 'T2 stroke stemi hapi', [pg.evaluate(TOT, [k, m]) for k in ('_stroke', '_stemi', 'pi') for m in (11, 12)], [[1, 1, 0], [3, 1, 2], [1, 1, 0], [3, 1, 2], 2, 3]); C(E + 'T2 numbers on the card', pg.evaluate("() => ['_stroke', '_stemi', 'pi'].map(k => kpiSendNums(k, { yBE: 2569, m: 12 })[k === 'pi' ? 2 : 0][1])"), [2, 2, 1]); pg.evaluate("() => { kpiRows = __k; }")
        C(E + 'T2 screen not cut', pg.evaluate("() => [kpiFsCut, kpiDocDmFyObj(kpiDocStore(), '2570')['12'].admitTotal]"), [None, 712])
        # T3
        pg.evaluate("() => { __ap('ic', '2569-11', 'approved', 1); __ap('no', '2569-11', 'approved', 1); __ap('mr', '2569-12', 'approved', 1); }"); e = pg.evaluate("() => __go()"); up = sorted(pg.evaluate(SEE)[0]); S1 = 'ส่ง_IC_2569-11_อนุมัติ v1 25-12-69 09.41.07.pdf'
        C(E + 'T3 sent', [e, up], ['', sorted([S1, S1.replace('IC', 'Outcome'), S1.replace('IC_2569-11', 'เวชระเบียน_2570-Q1')])]); C(E + 'T3 draft gone', [sorted(pg.evaluate("() => __rm")), pg.evaluate("() => __rn")], [sorted(['ร่าง_IC_2569-11.pdf', 'ร่าง_Outcome_2569-11.pdf', 'ร่าง_เวชระเบียน_2570-Q1.pdf']), []])
        C(E + 'T3 hand-kept stay', pg.evaluate("() => __W.map(x => x.filename).filter(f => /ของฉัน|แก้มือ|Service_Profile_x/.test(f)).length"), 3); C(E + 'T3 again', [pg.evaluate("() => __go()"), pg.evaluate(SEE)], ['', [[], [], []]])
        if a.dump: open(os.path.join(a.dump, 'sent_no.pdf'), 'wb').write(base64.b64decode(pg.evaluate("() => __D[Object.keys(__D).find(f => /^ส่ง_Outcome/.test(f))].dataBase64")))
        pg.evaluate("() => __show(2569, 11)"); pg.wait_for_timeout(400)
        C(E + 'T6 sent', pg.evaluate("() => __card('ic')"), [['ks ok fl', '✅ ส่งไฟล์นี้ · ฉบับที่ 1', S1, 'A']]); C(E + 'T6 draft', pg.evaluate("() => __card('dm')"), [['ks dr fl', '📝 ฉบับร่าง · ยังแก้ได้', 'ร่าง_DM_2569-11.pdf', 'A']])
        C(E + 'T6 numbers', pg.evaluate("() => [document.querySelector('[data-doc=ic] .ks').textContent.includes('วันนอน 811 · HAI 1'), document.querySelector('[data-doc=no] .ks').textContent.includes('ในไฟล์มี 5 ใบ')]"), [True, True])
        C(E + 'T6 work files named', pg.evaluate("() => [...document.querySelectorAll('[data-doc=ic] details .kfs-f')].map(e => e.querySelector('b').textContent + '|' + e.querySelector('small').textContent.split(' · ')[0]).sort()"), sorted(['ลงยอด 2570.xlsx|แบบลงยอดส่วนกลาง ทุกแผนก 12 เดือน', 'ลงยอด_IC_HAI_2570_อายุรกรรมชาย.xlsx|สรุปยอดเฉพาะหอเรา 12 เดือน', 'ตารางของฉัน.pdf|ไฟล์ที่มีคนเก็บไว้เอง', 'ลงยอด_2570_ต.ค. (แก้มือ 2026-12-23 10.00).pdf|สำเนาที่มีคนแก้ใน Drive']))
        C(E + 'T6 every work file has a meaning', pg.evaluate("() => kpiFs.list.filter(x => x.pk && !/\\.pdf$/.test(x.fn) && /คนเก็บไว้เอง/.test(kpiWorkLb(x.fn))).map(x => x.fn)"), [])
        pg.evaluate("async () => { if (window.gx && gx.on()) { gx.doc = 'ic'; gx.open = true; await renderKpi(); } }"); pg.wait_for_timeout(400); pg.select_option('[data-doc=ic] select[data-k=fs-mo]', '2570|12'); pg.wait_for_timeout(400); C(E + 'T6 month list', [pg.evaluate("() => [kpiYm.yBE, kpiYm.m]"), pg.evaluate("() => __card('ic')[0][2]"), pg.evaluate("() => __card('dm')[0][2]"), pg.evaluate("() => [...document.querySelectorAll('[data-doc=ic] option')].map(o => o.textContent)"), pg.evaluate("() => [...document.querySelectorAll('[data-doc=mr] option')].map(o => o.textContent)")], [[2569, 12], 'ร่าง_IC_2569-12.pdf', 'ร่าง_DM_2569-12.pdf', ['ธันวาคม 2569', 'พฤศจิกายน 2569', 'ตุลาคม 2569'], ['ไตรมาส 1/2570']])
        # T4
        pg.evaluate("() => { __sub.find(x => x.perm_key === 'ic').data_changed_after_approve = true; }"); e = pg.evaluate("() => __go()"); C(E + 'T4 changed', [e, pg.evaluate(SEE)], ['', [['ร่าง_IC_2569-11.pdf'], [], [[S1, 'ยกเลิก_' + S1, 'FILE KPI 2570']]]])
        pg.evaluate("() => __show(2569, 11)"); pg.wait_for_timeout(400); C(E + 'T4 card', pg.evaluate("() => __card('ic').map(x => x.slice(0, 3))"), [['ks dr fl', '📝 ฉบับร่าง · หลังแก้ไข', 'ร่าง_IC_2569-11.pdf'], ['ks no', '⛔ ห้ามใช้ · ฉบับที่ 1 (ก่อนแก้ไข)', 'ยกเลิก_' + S1]])
        pg.evaluate("() => __ap('ic', '2569-11', 'waiting', 2)"); pg.evaluate("() => __go()"); C(E + 'T4 waiting', pg.evaluate(SEE), [[], [], []])
        pg.evaluate("() => __ap('ic', '2569-11', 'approved', 2)"); pg.evaluate("() => __go()"); S2 = S1.replace('v1', 'v2'); C(E + 'T4 version 2', pg.evaluate(SEE), [[S2], ['ร่าง_IC_2569-11.pdf'], []])
        pg.evaluate("() => __show(2569, 11)"); pg.wait_for_timeout(400); C(E + 'T4 card v2', pg.evaluate("() => __card('ic').map(x => x.slice(0, 3))"), [['ks ok fl', '✅ ส่งไฟล์นี้ · ฉบับที่ 2 (หลังแก้ไข)', S2], ['ks no', '⛔ ห้ามใช้ · ฉบับที่ 1 (ก่อนแก้ไข)', 'ยกเลิก_' + S1]])
        C(E + 'T4 one file to send', pg.evaluate("() => __W.map(x => x.filename).filter(f => /^(ส่ง|ร่าง)_IC_2569-11/.test(f))"), [S2])
        pg.evaluate("() => { __ap('stat', '2569-11', 'approved', 1); kpiP1SyncCloud(true); renderKpi(); }"); C(E + 'T6 approved, file not up yet', pg.evaluate("() => __card('stat').map(x => [x[0], x[1], x[3]])"), [['ks wt', '✅ อนุมัติแล้ว · ดาวน์โหลดไปใช้ได้เลย ฉบับที่ 1', 'DIV'], ['ks dr fl', '📝 ฉบับร่างก่อนอนุมัติ · ดูได้ ห้ามส่ง', 'A']])
        # T7
        for k, tag, fn in (('ic', '✅ ไฟล์ส่ง', S2), ('dm', '📝 ฉบับร่าง ห้ามส่ง', 'ร่าง_DM_2569-11.pdf')):
            n = pg.evaluate("k => { __up = []; window.__r = kpiDeliverDoc(new Blob(['x']), 'x.pdf', 'KPI', '', 'gdocs', 'pdf', k); }", k); pg.wait_for_timeout(500); C(E + f'T7 {k}', pg.evaluate("() => [Swal.getHtmlContainer().innerText.includes(arguments[0]), __up.length]".replace('arguments[0]', repr(tag))) + [pg.evaluate("() => Swal.getHtmlContainer().querySelector('b').textContent")], [True, 0, fn]); pg.evaluate("() => Swal.close()"); pg.wait_for_timeout(300)
        pg.evaluate("() => { window.__r = kpiCentralDlg('ic', '2569-11'); }"); pg.wait_for_timeout(500); C(E + 'T7 central dialog', pg.evaluate("() => { const e = document.querySelector('.kcx .ks'); return [e.textContent.trim(), e.href === __W.find(x => /^ส่ง_IC/.test(x.filename)).drive_url]; }"), ['✅ ไฟล์ส่งของงวดนี้ · ฉบับที่ 2', True]); pg.evaluate("() => Swal.close()")
        C(E + 'errors', pg.errs, [])
        # T9
        W = pg.evaluate("() => [__W, __sub]"); pg.context.close()
        for w in (320, 390, 820, 1366):
            pg = page(w); pg.evaluate("([w, s]) => { __W = w; __sub = s; }", W); pg.evaluate("async () => { await kpiP1SyncCloud(true); await __show(2569, 11); document.querySelectorAll('.kfs-old').forEach(d => { d.open = true; }); }"); pg.wait_for_timeout(400)
            pg.evaluate("() => { if (window.gx && gx.on()) document.querySelector('.gx-docs').classList.add('open'); }"); pg.wait_for_timeout(500)
            pg.wait_for_function("() => { const d = document.querySelector('.gx-di'); return !d || !(window.gx && gx.on()) || (!d.getAnimations().length && d.getBoundingClientRect().right <= innerWidth + 1); }", timeout=20000)   # the drawer slides in on narrow screens: measure after it stops
            C(E + f'T9 {w}', pg.evaluate("() => { const L = [...document.querySelectorAll('.ks, .kfs-f, .ks-mo select')]; const one = e => { if (window.gx && gx.on()) { document.querySelector('.gx-docs').classList.add('open'); document.querySelectorAll('.gx-di .kp1-dcard').forEach(c => c.classList.toggle('gx-on', c.contains(e))); } }; return [L.length > 40, L.filter(e => { one(e); const r = e.getBoundingClientRect(), c = e.closest('.kp1-dcard').getBoundingClientRect(); return !(r.height > 43.9 && r.left >= c.left && r.right <= c.right + 1 && r.right <= innerWidth && e.scrollWidth <= e.clientWidth + 1); }).map(e => e.textContent.slice(0, 40)), document.documentElement.scrollWidth <= innerWidth]; }"), [True, [], True])
            if a.shots:
                for th in ('', 'dk'): pg.evaluate("t => { document.documentElement.classList.toggle('dk', !!t); document.querySelectorAll('.kfs-old').forEach(d => { d.open = d.closest('[data-doc=no]') != null; }); }", th); pg.wait_for_timeout(150); [pg.locator(f'.kp1-dcard[data-doc="{k}"]').screenshot(path=f'{a.shots}/{k}_{w}{th}.png') for k in ('ic', 'no', 'dm')]
            C(E + f'T9 {w} errors', pg.errs, []); pg.context.close()
        # T8
        pg = page(1366, 'owner'); pg.evaluate("([w, s]) => { __W = w; __sub = s; }", W); pg.evaluate("async () => { __rl = []; kpiFsRelay = async (b, fn) => { __rl.push(fn); return { url: 'https://drive.google.com/x' }; }; Object.defineProperty(supabaseClient, 'functions', { value: { invoke: async () => ({}) }, configurable: true }); await kpiP1SyncCloud(true); __rm = []; __rn = []; await kpiFsRun(true); }")
        C(E + 'T8', pg.evaluate("() => [__rm, __rn, __rl.some(f => /^(ส่ง|ยกเลิก)_/.test(f)), kpiFs.list.some(x => x.pk === 'pi')]"), [[], [], False, False]); C(E + 'T8 errors', pg.errs, []); pg.context.close(); br.close()
if fails: print('FAILED', fails); raise SystemExit(1)
print('ALL KPI-941 CASES PASSED')
