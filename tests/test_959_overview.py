#!/usr/bin/env python3
# .959 KPI overview: the page of one disease uses the same layout as the overview; KPI opens at the whole overview; returned / changed documents above the approved ones · Reviewer fixture (fake patients, nothing leaves the page)
# D1 pressure ulcer, Stroke, STEMI and an added disease: new layout, right boxes per role, names not cut, nothing wider than the screen   D2 first opening = whole overview although another disease was remembered; later choices stay   D3 trend bars belong to the chosen disease, also after pressure ulcer
# D4 documents: waiting, returned, changed after approval, the rest (cards, filter by nurse, whole-year table)   D5 whole overview keeps its own layout, not wider than the screen
# D6 today's work: document name on one line and not cut, row colour = document status (same as the document tiles), readable, button at the right; patient rows keep their full text
# D7 the ward admin has the same boxes as the head, with a view-only list of the ward's documents (waiting, returned, changed; every month); no badge, no pop-up
# D8 document status not read yet = "…" and a loading note, never 0; a failed first request is repeated by itself and the numbers appear (also after an earlier full load)
# D9 the button text of a document fits the role: the admin never reads "check now / send on"   D10 the note about earlier months names the months and that it is another count
# D11 head and admin: same tab name and the same view bar, the owner has no bar; case counts always "complete / all"; the admin sees what they may do   D12 chart form: no auditor before the first save, then the person who saved; a chosen name stays
# D13 clearing data older than 2 years: button and function for the ward admin only
# Pass = "ALL KPI-959 CASES PASSED" · --shots <folder> also saves pictures
import argparse, os, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium'); ap.add_argument('--shots', default='')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
rd = lambda f, n: re.search(n + r' = r"""(.*?)"""', open(os.path.join(here, f), encoding='utf-8').read(), re.S).group(1)
SETUP, DATA, HELP = rd('test_915_kpi_link.py', 'SETUP'), rd('test_949_rights.py', 'DATA'), rd('test_956_head_docs.py', 'HELP')
LIB = {k: open('/tmp/' + k, encoding='utf-8').read() for k in ('sweetalert2.all.min.js', 'jszip.min.js', 'html2canvas.min.js', 'jspdf.umd.min.js')}
JS = r"""() => { const P = (id, d, z, h, x) => ({ id, an: 'S' + id, hn: 'H' + id, pt_name: 'ผู้ป่วย' + id, admit_date: d, nurse_id: __n[0], diseases: z ? [z] : [], hapi: h || {}, ...x });
  state.orgInfo.kpiCfg = { ...(state.orgInfo.kpiCfg || {}), dz: [{ id: 'zz959', name: 'โรคที่หอเพิ่มเอง (TST)', items: [{ id: 'i1', label: 'ประเมินครบ', type: 'yn', unit: '', opts: [], max: 0 }] }] }; window.DZ = KC().dz.find(z => z.id === 'zz959'); const S = { stroke: { type: 'Ischemic Stroke (I63)' } }, M = { stemi: { grp: 'STEMI', coc: 'Y' } }, B = { bi: 9, braden: 12 };
  kpiRows = [P('1', '2026-10-05', '_stemi', M), P('2', '2026-12-04', '_stemi', M), P('3', '2026-10-06', '_stroke', S), P('4', '2026-11-06', '_stroke', S), P('5', '2026-11-09', '_stroke', S), ...[1, 2, 3, 4, 5].map(i => P('w' + i, '2026-12-0' + i, '', {}, B)), P('z', '2026-12-08', 'zz959')];
  window.GO = async v => { kpiView = 'dash'; await renderKpi(); const s = document.querySelector('#kpiWrap [data-k=gvs]'); s.value = v; s.dispatchEvent(new Event('change', { bubbles: true })); await W(350); };
  window.BARS = () => [...document.querySelectorAll('#kpiWrap .kd-chw .bv')].map(e => e.textContent).join();
  window.LOOK = () => { const q = s => document.querySelector('#kpiWrap ' + s), D = q('.gx-dash.gx-dz'), v = innerWidth; if (!D) return ['old layout'];
    const L = []; for (const [n, s] of [['ward', '.gx-ward'], ['summary', '.kd'], ['aside', '.gx-a'], ['trend', '.kd-chw svg'], ['documents', '.gx-doc'], ['patients', '.kd-wl']]) { const e = D.querySelector(s); if (n === 'aside' && v < 1200 ? !e : !e || !e.getBoundingClientRect().width) L.push('no ' + n); }
    if (document.documentElement.scrollWidth > v + 1) L.push('page too wide'); for (const e of D.querySelectorAll('.kp1-box,.kd-card,.kd-pn,h4,button')) { const r = e.getBoundingClientRect(); if (r.width && (r.left < -1 || r.right > v + 1) && !e.closest('.kd-pills,.kp1-sw-grid')) L.push('outside ' + (e.className || e.tagName)); }
    const s = q('.kd-chw svg'); if (s && s.getBoundingClientRect().width > q('.kd-chw').getBoundingClientRect().width + 1) L.push('chart too wide'); for (const e of D.querySelectorAll('.kd-leg > div *')) if (!e.children.length && e.offsetWidth && getComputedStyle(e).display !== 'inline' && e.scrollWidth > e.clientWidth + 1) L.push('name cut ' + e.textContent); return [...new Set(L)]; };
  window.DOCS = async (f, m) => { gx.mode = m || 'card'; gx.doc = ''; gx.open = false; kpiGv = '_ind_docs'; kpiView = 'docs'; kpiP1State.docSub = 'hub'; kpiP1State.hubF = f || ''; await renderKpi(); await W(60); return m ? [...document.querySelectorAll('#kpiWrap .gx-yr tbody tr button[data-gx=doc]')].map(b => b.dataset.v) : [...document.querySelectorAll('#kpiWrap .gx-tile')].map(t => t.dataset.v); };
  window.FILL = o => { kpiP1State.submissions = Object.entries(o).map(([k, s]) => ({ id: 's-' + k, perm_key: k, period_key: kpiP1Pk(k, kpiP1PeriodKey(kpiYm)), status: s.replace('*', ''), version_no: 1, fy_be: 2570, submitted_by: __n[0], reviewed_by: s === 'rejected' ? 'x-head' : null, reject_reason: s === 'rejected' ? 'ตัวเลขไม่ตรง' : '', data_changed_after_approve: s.endsWith('*'), snapshot_json: {} })); }; }"""
TD = r"""() => { const N = __n[0], P = KPI_P1_DOCS.find(d => d.key === 'mr').name; window.TL = [['wait', 'mr', 'blue', '⏳ รอตรวจ'], ['wait', 'stat', 'blue', '⏳ รอตรวจ'], ['rej', '_stemi', 'bad', '↩️ ตีกลับแก้ · เลยกำหนดส่ง 12 วัน'], ['chg', '_stroke', 'warn', '⚠️ ข้อมูลเปลี่ยนหลังอนุมัติ'], ['get', 'pi', 'teal', '⬇️ อนุมัติแล้ว · โหลดไฟล์ได้'], ['due-3', 'dm', 'bad', '📤 ยังไม่ส่งหัวหน้า · เลยกำหนด 3 วัน']].map(([g, k, c, t]) => ({ id: g + k, g, k, c, t, p: '2569-11', x: KPI_P1_DOCS.find(d => d.key === k).name, mo: kpiP1PkTx(k, '2569-11') })).concat([{ id: 'fix:1', g: 'fix', c: 'bad', t: '🔔 แจ้งแก้', x: 'ผู้ป่วยหนึ่ง (Admit พ.ย. 69) · ' + P + ' · ขอให้ลงวันที่จำหน่ายและแนบผลตรวจให้ครบก่อนส่ง', fix: '1', rec: '1' }, { id: 'ng:1', g: 'ng', c: 'bad', t: '🔔 หัวหน้าเตือน', x: P + ' · ส่งภายในวันนี้', ng: '1', p: '2569-11', k: 'mr', mo: 'x' }]);
  window.EXP = { wait: 's-wait', rej: 's-rej', chg: 's-chg', get: 's-ok', due: 's-dr' }; kpiTodoFor = () => TL.map(x => ({ ...x })); kpiTodoList = () => kpiTodoFor();
  const cv = document.createElement('canvas').getContext('2d', { willReadFrequently: true }), rgb = c => { cv.clearRect(0, 0, 1, 1); cv.fillStyle = c; cv.fillRect(0, 0, 1, 1); return [...cv.getImageData(0, 0, 1, 1).data].map((v, i) => i === 3 ? v / 255 : v); }, mix = (a, b) => [0, 1, 2].map(i => a[i] * a[3] + b[i] * (1 - a[3])), lum = c => { const f = c.map(v => (v /= 255) <= .03928 ? v / 12.92 : ((v + .055) / 1.055) ** 2.4); return .2126 * f[0] + .7152 * f[1] + .0722 * f[2]; }, cr = (a, b) => { const x = lum(a), y = lum(b); return (Math.max(x, y) + .05) / (Math.min(x, y) + .05); };
  window.CHECK = (root, cut) => { const L = [], dk = document.documentElement.classList.contains('dk'), base = dk ? [15, 23, 42] : [240, 246, 252], T = [...root.querySelectorAll('.kp1-todo-item')], C0 = { 's-wait': '--gx-yw', 's-rej': '--gx-rd', 's-chg': '--gx-og', 's-ok': '--gx-gn' }, V = n => rgb(getComputedStyle(document.documentElement).getPropertyValue(n)).join(); let nd = 0;
    for (const e of T) { const n = e.querySelector('.td-n'), s = getComputedStyle(e), r = e.getBoundingClientRect(), t = e.textContent; if (!n) { const x = e.querySelector('.kp1-td-x'); if (x.scrollWidth > x.clientWidth + 1 || !/ขอให้ลงวันที่|ส่งภายใน/.test(t)) L.push('text lost ' + t); continue; }
      nd++; const k = [...e.classList].find(c => c.startsWith('s-')); if (C0[k] && rgb(s.backgroundColor).join() !== V(C0[k])) L.push('colour ' + k + s.backgroundColor); if (n.getClientRects().length && n.offsetHeight > parseFloat(getComputedStyle(n).lineHeight) * 1.3) L.push('two lines ' + n.textContent);
      if (cut && n.scrollWidth > n.clientWidth) L.push('cut ' + n.textContent); if (e.scrollWidth > e.clientWidth + 1) L.push('row too wide'); const b = e.querySelector('.kp1-td-b').getBoundingClientRect(); if (r.right - b.right > 16 || b.right > r.right) L.push('button not right ' + Math.round(r.right - b.right));
      const bg = mix(rgb(s.backgroundColor), base), h = e.querySelector('.kp1-chip'), hb = mix(rgb(getComputedStyle(h).backgroundColor), bg); for (const [m, el, g] of [['name', n, bg], ['month', e.querySelector('.td-m > span:last-child'), bg], ['chip', h, hb]]) { const c = cr(mix(rgb(getComputedStyle(el).color), g), g); if (c < 4.5) L.push(`contrast ${m} ${k} ${c.toFixed(1)}`); } }
    return [nd, [...new Set(L)]]; };
  window.TODO = async dk => { AS('head'); document.documentElement.classList.toggle('dk', dk); kpiGv = 'all'; kpiView = 'dash'; await renderKpi(); const b = document.querySelector('#kpiWrap .kp1-todo'); b.querySelectorAll('details').forEach(d => { d.open = true; }); await W(400); b.scrollIntoView({ block: 'start' }); scrollBy(0, -80);
    const [n, L] = CHECK(b, true), T = [...b.querySelectorAll('.kp1-todo-item')]; if (n !== 6 || T.length !== 8) L.push('rows ' + n + '/' + T.length); TL.forEach((x, i) => { const w = EXP[x.g.replace(/-?\d+$/, '')]; if (w && !T[i].classList.contains(w)) L.push('status ' + x.g + ' ' + T[i].className); }); if (document.documentElement.scrollWidth > innerWidth + 1) L.push('page too wide'); return L; };
  window.WHERE = async v => { let r; if (v === 'pop') { r = document.createElement('div'); r.className = 'kp1-pop'; r.style.cssText = 'position:fixed;left:0;top:0;width:500px;z-index:99999;background:#fff'; r.innerHTML = kpiTodoRows(TL.map(x => ({ ...x, fix: 0, ng: 0 }))).join(''); document.body.appendChild(r); } else if (v === 'home') { switchTab('dashboard'); await W(400); dashKpiPaint(); r = document.getElementById('dashKpi'); } else { AS(v === 'my' ? 'owner' : 'head'); kpiGv = 'all'; kpiView = v; await renderKpi(); await W(300); r = [...document.querySelectorAll('#kpiWrap .kp1-todo')].find(x => x.querySelector('.kp1-todo-item')); r.open = true; r.querySelectorAll('details').forEach(d => { d.open = true; }); }
    const [n, L] = CHECK(r, true), b = r.querySelector('.s-wait [data-k="p1-td"]'); if (L.length) console.log(L); const o = [n >= (v === 'home' ? 3 : 6), L.length ? L : true, !!(b && b.dataset.pk === 'mr' && b.dataset.p === '2569-11')]; if (v === 'pop') r.remove(); return o; }; }"""
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'K959_FAIL {n} expected {exp}')
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '
        cx = br.new_context(viewport={'width': 1366, 'height': 768}, timezone_id='Asia/Bangkok'); pg = cx.new_page(); pg.clock.install(time='2026-12-25T10:00:00+07:00'); errs = []; pg.on('pageerror', lambda e: errs.append(str(e)))
        def route(r):
            u = r.request.url
            for k, v in LIB.items():
                if k in u: return r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=v)
            r.continue_() if u.startswith(('file:', 'data:', 'blob:')) else r.abort()
        pg.route('**/*', route); pg.goto('file://' + path); pg.wait_for_timeout(1500); ev = pg.evaluate
        if not ev("() => typeof kpiDashHTML === 'function' && !!window.gx"): print('K959_FAIL not in this build'); fails.append('D0'); break
        ev(SETUP, ['head', False, {}]); ev(DATA); ev("() => switchTab('kpi')"); pg.wait_for_timeout(300); ev(HELP, ['pi', 'dm', 'sepsis']); ev(JS); ev("() => AS('head')")
        shot = lambda n: a.shots and pg.screenshot(path=os.path.join(a.shots, n + '.png'))
        # D2: a disease remembered on this device
        for v in ('_stroke', 'pi'):
            C(E + 'D2 ' + v, ev("""async v => { localStorage.setItem(kpiUiK(), JSON.stringify({ gv: v, srt: 'low', rng: 12 })); kpiUi = null; kpiGv = 'all'; kpiView = 'dash'; KU(); await renderKpi(); await W(100); const q = s => document.querySelector('#kpiWrap ' + s), a = [kpiGv, q('[data-k=gvs]').value, !!q('.gx-dash'), !!q('.gx-dz'), kpiRng]; await GO(v); await renderKpi(); return [...a, kpiGv, !!q('.gx-dz')]; }""", v), ['all', 'all', True, False, 12, v, True])
        ev("() => { kpiRng = 6; }")
        # D1
        Z = ['pi', '_stroke', '_stemi', 'zz959']; print('diseases', Z)
        for w, h in ((390, 844), (820, 1180), (1200, 800), (1366, 768), (1600, 900), (1760, 950), (1920, 1080)):
            pg.set_viewport_size({'width': w, 'height': h})
            for who in ('head', 'owner', 'admin') if w in (390, 1366) else ('head',): ev('w => AS(w)', who); C(E + f'D1 {w} {who}', {z: ev('async z => { await GO(z); return LOOK(); }', z) for z in Z}, {z: [] for z in Z})
            ev("() => { AS('head'); return GO('_stroke'); }"); shot(f'{eng}_{w}_stroke')
            ev("() => GO('all')"); C(E + f'D5 {w}', ev("() => [document.documentElement.scrollWidth > innerWidth + 1, !!document.querySelector('#kpiWrap .gx-dash'), !!document.querySelector('#kpiWrap .gx-dz')]"), [False, True, False]); shot(f'{eng}_{w}_all')
        # D3
        pg.set_viewport_size({'width': 1366, 'height': 768})
        T = ev("async () => { const o = {}; await GO('_stroke'); o.s1 = BARS(); await GO('_stemi'); o.m1 = BARS(); await GO('pi'); o.p1 = BARS(); await GO('_stroke'); o.s2 = BARS(); await GO('_stemi'); o.m2 = BARS(); window.dispatchEvent(new Event('resize')); await W(500); o.m3 = BARS(); return o; }"); print('bars', T)
        C(E + 'D3', [T['s1'] == T['s2'], T['m1'] == T['m2'] == T['m3'], len({T['s1'], T['m1'], T['p1']})], [True, True, 3])
        # D4
        ST = {'pi': 'approved', '_stroke': 'approved*', '_stemi': 'rejected', 'dm': 'approved', 'sepsis': 'sent*', 'pc': 'sent', 'mr': 'rejected', 'stat': 'waiting', 'ic': 'approved', 'no': 'draft'}
        G = lambda L: [sorted(L[:1]), sorted(L[1:3]), sorted(L[3:5]), len(L)]; W1 = [['stat'], ['_stemi', 'mr'], ['_stroke', 'sepsis'], 12]
        ev('s => FILL(s)', ST)
        for who in ('head', 'admin', 'owner'): ev('w => AS(w)', who); C(E + 'D4 ' + who, G(ev("() => DOCS()")), W1)
        C(E + 'D4 own', ev("() => DOCS('mine')"), ['sepsis', 'pi', 'dm']); ev("() => AS('head')"); C(E + 'D4 year', G(ev("() => DOCS('', 'year')")), W1)
        C(E + 'D4 rest keeps the usual order', ev("async () => { const L = (await DOCS()).slice(5), K = KPI_P1_DOCS.filter(d => d.grp === 'dz').concat(KPI_P1_DOCS.filter(d => d.grp === 'dept')).map(d => d.key).filter(k => L.includes(k)); return L.join() === K.join(); }"), True); shot(f'{eng}_docs')
        # D7
        X = ev("""async () => { const S = kpiP1State.submissions, q = () => [...document.querySelectorAll('#kpiWrap .kp1-todo .kp1-todo-item')], o = {}; kpiP1State.submissions = S.concat([{ ...S.find(s => s.status === 'waiting'), id: 'old', period_key: '2569-11' }]); const B = () => [...document.querySelectorAll('#kpiWrap .gx-dash h3')].filter(e => e.getClientRects().length && !e.closest('.kp1-todo')).map(e => e.textContent.trim()).join();
          AS('head'); await GO('all'); const hb = B(); AS('admin'); await GO('all'); o.same = hb === B() && hb.length > 20; const T = q(); o.cls = T.map(e => [...e.classList].find(c => c.startsWith('s-')).slice(2)).join(); o.old = T[0].textContent.includes('พ.ย. 69'); o.btn = [...new Set(T.map(e => e.querySelector('button').textContent + e.querySelectorAll('button').length))].join(); o.cnt = document.querySelector('#kpiWrap .kp1-todo .kp1-dot').textContent; o.badge = kpiTodoList().length;
          await GO('pi'); o.dz = q().map(e => [...e.classList].find(c => c.startsWith('s-')).slice(2)).join(); await GO('all'); q()[0].querySelector('button').click(); await W(600); o.open = [kpiView, gx.doc, kpiYm.m]; kpiYm = { yBE: 2569, m: 12 }; kpiP1State.submissions = []; await GO('all'); o.none = document.querySelectorAll('#kpiWrap .kp1-todo').length; kpiP1State.submissions = S; AS('head'); return o; }""")
        C(E + 'D7 admin', X, {'same': True, 'cls': 'wait,wait,rej,rej,chg,chg', 'old': True, 'btn': 'เปิด1', 'cnt': '6', 'badge': 0, 'dz': 'wait,wait', 'open': ['docs', 'stat', 11], 'none': 0})
        # D8
        X = ev("""async () => { AS('head'); const S = kpiP1State.submissions, sc = supabaseClient, og = currentOrgOwnerId, q = () => [...document.querySelectorAll('#kpiWrap .gx-doc .kp1-sw-val')].map(e => e.textContent).join(), o = {}; kpiP1State.submissions = []; kpiP1State.subsOk = false; kpiP1State.ldBad = 0; supabaseClient = sc || { from: () => ({}) }; currentOrgOwnerId = og || 'org-x';
          const w = kpiP1SyncCloud; kpiP1SyncCloud = async () => kpiP1State; await GO('all'); o.dash = [q(), document.querySelector('#kpiWrap .gx-doc').textContent.includes('กำลังโหลดสถานะ')]; await DOCS(); const t = document.querySelector('#kpiWrap .gx-tile').textContent; o.tile = [t.includes('กำลังโหลด'), /ยังไม่ส่งตรวจ|ร่าง/.test(t), !!document.querySelector('#kpiWrap .ld959')];
          kpiAll.r = 'flow'; kpiView = 'all'; await renderKpi(); o.flow = !!document.querySelector('#kpiWrap .ld959'); kpiP1State.ldBad = 1; o.bad = kpiP1LdTx(); kpiP1State.ldBad = 5; o.stop = kpiP1LdTx(); kpiP1State.ldBad = 0; kpiP1State.subsOk = true; await GO('all'); o.zero = q(); kpiP1State.submissions = S; await GO('all'); o.full = q(); await DOCS(); o.gone = !document.querySelector('#kpiWrap .ld959'); kpiP1SyncCloud = w; supabaseClient = sc; currentOrgOwnerId = og; return o; }""")
        C(E + 'D8', X, {'dash': ['…,…,…,…/3', True], 'tile': [True, False, True], 'flow': True, 'bad': '⚠️ โหลดสถานะไม่สำเร็จ กำลังลองใหม่', 'stop': '⚠️ โหลดสถานะไม่สำเร็จ กดปุ่มรีเฟรช', 'zero': '0,0,0,0/3', 'full': X['full'], 'gone': True}); C(E + 'D8 numbers', [X['full'][:1] != '0', '…' in X['full']], [True, False])
        # D9
        X = {}
        for who in ('head', 'admin'): ev('w => AS(w)', who); X[who] = ev("async () => { await DOCS(); return Object.fromEntries([...document.querySelectorAll('#kpiWrap .gx-tile')].map(t => [t.dataset.v, t.textContent])); }")
        BAD = ('ตรวจเลย', 'ส่งส่วนกลางต่อ', 'แก้แล้วส่งใหม่', 'กรอกแล้วส่งตรวจ', 'ตรวจซ้ำ'); C(E + 'D9 admin', [k + b for k, t in X['admin'].items() for b in BAD if b in t], []); C(E + 'D9 head', ['ตรวจเลย' in X['head']['stat'], 'รอหัวหน้าตรวจ' in X['admin']['stat']], [True, True])
        # D10
        C(E + 'D10', ev("async () => { AS('head'); const f = kpiBfList; kpiBfList = () => [{ d: KPI_P1_DOCS[0], L: ['2570-10', '2570-11'] }, { d: KPI_P1_DOCS[1], L: ['2570-11'] }]; await DOCS(); const t = document.querySelector('#hubBf summary').textContent; kpiBfList = f; return [/งานเดือนก่อน \\(ต\\.ค\\.–พ\\.ย\\. 69\\) ยังไม่ส่ง 2 เอกสาร/.test(t), t.includes('คนละยอดกับงวดที่เปิดอยู่')]; }"), [True, True])
        # D11
        X = {}
        for who in ('head', 'admin', 'owner'): ev('w => AS(w)', who); X[who] = ev("async () => { kpiAll.r = 'flow'; kpiAll.doc = ''; kpiView = 'all'; await renderKpi(); const b = document.querySelector('.kpi-tabs [data-v=all]'); return [b.textContent.replace(/\\s+/g, ' ').trim(), document.querySelectorAll('#kpiWrap [data-k=all-r]').length, document.querySelectorAll('#kpiWrap .adm959').length, [...document.querySelectorAll('.kfl-r[data-doc] .kfl-n[data-v=\"0\"], .kfl-r[data-doc]')].some(e => /ยังไม่ครบ \\d|ค้าง \\d+\\/|ลงครบ \\d+ เคส/.test(e.textContent)), /ลงครบ \\d+\\/\\d+ เคส/.test(document.getElementById('kflBox').textContent)]; }")
        C(E + 'D11', [X['head'][0] == X['admin'][0] == X['owner'][0], 'เส้นทาง' in X['head'][0], [x[1] for x in X.values()], [x[2] for x in X.values()], [x[3] for x in X.values()], X['head'][4]], [True, True, [5, 5, 0], [0, 1, 0], [False] * 3, True])
        C(E + 'D11 people', ev("async () => { AS('head'); kpiAll.r = 'all'; kpiView = 'all'; await renderKpi(); const n = document.querySelectorAll('.kar-p').length; kpiAll.r = 'flow'; return n > 0; }"), True)
        # D12
        C(E + 'D12', ev("""async () => { AS('owner'); const nm = currentLocalUser.name, P0 = kpiDocMrPend, B0 = kpiDocMrB, R = b => { const r = kpiMrGetRec(2574, 1); r.auditBy = b; return r; }, f0 = kpiDocMrFy, q0 = kpiDocMrQ; kpiDocMrFy = 2574; kpiDocMrQ = 1; const n = kpiMrGetRec(2574, 1).auditBy, box = kpiDocAuditorOpts('').includes('selected'); const go = b => { kpiDocMrPend = {}; kpiDocMrB = { '2574-Q1': R('') }; const r = R(b); kpiDocMrHold(r); return r.auditBy; }; const o = [n, !!nm && go('') === nm, go('ผู้ตรวจ ก')]; kpiDocMrPend = P0; kpiDocMrB = B0; kpiDocMrFy = f0; kpiDocMrQ = q0; return o; }"""), ['', True, 'ผู้ตรวจ ก'])
        # D13
        C(E + 'D13', ev("""async () => { const o = {}; for (const w of ['head', 'admin', 'owner']) { AS(w); kpiView = 'docs'; kpiP1State.docSub = 'sp'; await renderKpi(); const b = !!document.querySelector('[data-k=p1-sp-purge]'); let m = ''; if (w !== 'admin') { kpiSpPurgeOldData(); await W(400); m = (document.querySelector('.swal2-title') || {}).textContent || ''; Swal.close(); await W(300); } o[w] = [b, m]; } kpiP1State.docSub = 'hub'; AS('head'); return o; }"""), {'head': [False, 'เฉพาะแอดมินหอ'], 'admin': [True, ''], 'owner': [False, 'เฉพาะแอดมินหอ']})
        # D6
        ev(TD)
        for w, h in ((360, 780), (390, 844), (820, 1180), (1200, 800), (1366, 768), (1920, 1080)):
            pg.set_viewport_size({'width': w, 'height': h})
            for dk in (False, True): C(E + f"D6 {w} {'dark' if dk else 'light'}", ev('d => TODO(d)', dk), []); shot(f"{eng}_{w}_todo_{'dark' if dk else 'light'}")
        ev("() => document.documentElement.classList.remove('dk')")
        for v in ('dash', 'my', 'pop', 'home'): C(E + 'D6 ' + v, ev('v => WHERE(v)', v), [True, True, True])
        C(E + 'errors', errs, []); br.close()
if fails: raise SystemExit('FAILED: ' + ', '.join(fails))
print('ALL KPI-959 CASES PASSED')
