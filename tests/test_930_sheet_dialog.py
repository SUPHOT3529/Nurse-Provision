#!/usr/bin/env python3
# .930 "send to central": writing the ward's cells from the dialog · Reviewer fixture (invented numbers, the server answer is played back)
# D1 link not installed = the old dialog, asked once only   D2 shows what is in the sheet, a different number needs a tick   D3 sends exactly the numbers of the send plan plus what was seen   D4 server refusal is shown and the sheet is read again   D5 390 px, text from the sheet is not run as HTML
# Pass = "ALL DLG-930 CASES PASSED"
import argparse, json, os, re
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium')
a = ap.parse_args(); path = os.path.abspath(a.html); fails = []; here = os.path.dirname(os.path.abspath(__file__))
LIB = {k: open('/tmp/' + k, encoding='utf-8').read() for k in ('sweetalert2.all.min.js', 'jszip.min.js', 'html2canvas.min.js', 'jspdf.umd.min.js')}
SETUP = re.search(r'SETUP = r"""(.*?)"""', open(os.path.join(here, 'test_915_kpi_link.py'), encoding='utf-8').read(), re.S).group(1)
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'D930_FAIL {n} expected {exp}')
FAKE = r"""() => { kpiDocNoFyData = () => ({ 1: { med: 3, days: 512, fall: 2, fallGI: 0, fallDays: 512, fallCatch: 9, readm: 4, prevDc: 88 } }); window.__q = []; window.__m = 'off'; const fail = (st, e) => ({ data: null, error: { context: new Response(JSON.stringify({ error: e }), { status: st }) } });
  supabaseClient = Object.assign(supabaseClient || {}, { functions: { invoke: async (n, { body }) => { __q.push([n, JSON.parse(JSON.stringify(body))]); if (__m === 'off') return fail(409, 'not_configured'); if (body.action === 'write' && __m === 'no') return fail(409, 'sheet_changed');
    const cur = { prevDc: '<img src=x onerror=window.__x=1>' }, done = body.action === 'write' || __m === 'done';
    return { data: { ok: true, sheets: body.sheets.map(k => ({ k, tab: 'มค70', warn: k === 'readm' ? 'ตุลาคม 2569' : '', cells: Object.keys(body.values[k]).map((key, i) => ({ key, a1: 'F' + (6 + i), cur: done ? body.values[k][key] : cur[key] || '', next: body.values[k][key], state: done ? 'same' : cur[key] ? 'diff' : 'empty' })) })) }, error: null }; } } }); }"""
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '; cx = br.new_context(viewport={'width': 390, 'height': 844}, timezone_id='Asia/Bangkok'); pg = cx.new_page(); errs = []; pg.on('pageerror', lambda e: errs.append(str(e)))
        def route(r):
            u = r.request.url
            for k, v in LIB.items():
                if k in u: return r.fulfill(status=200, content_type='application/javascript', headers={'access-control-allow-origin': '*'}, body=v)
            r.continue_() if u.startswith(('file:', 'data:', 'blob:')) else r.abort()
        pg.route('**/*', route); pg.goto('file://' + path); pg.wait_for_timeout(1200)
        if not pg.evaluate("() => typeof kpiSheetAuto === 'function'"): print('D930_FAIL no .930 functions in this build'); fails.append('D0'); break
        pg.evaluate(SETUP, ['admin', False, {}]); pg.evaluate(FAKE); OPEN = "k => { Swal.close(); kpiCentralDlg(k, '2570-01'); }"; TOP = "() => { const t = document.getElementById('kcxTop'); return t && t.innerText.replace(/\\s+/g, ' ').trim(); }"
        def op(k): pg.evaluate(OPEN, k); pg.wait_for_timeout(600)
        op('no'); op('no'); C(E + 'D1', [pg.evaluate(TOP), pg.evaluate("() => __q.length"), pg.evaluate("() => document.querySelectorAll('.kcx-s').length")], ["", 1, 5])
        pg.evaluate("() => { kpiSheetS.off = false; __m = 'on'; __q.length = 0; }"); op('no')
        C(E + 'D2', [bool(re.search('2 ชีต.*0/3 ชีต · รอติ๊กยืนยัน 1', pg.evaluate(TOP))), pg.evaluate("() => [document.querySelectorAll('[data-ov]').length, document.querySelectorAll('.kcx-au img').length, window.__x || 0]")], [True, [1, 0, 0]])
        pg.click('.kcx-c.ask'); C(E + 'D2 ticked', bool(re.search('3 ชีต', pg.evaluate(TOP))), True); C(E + 'D5', pg.evaluate("() => document.documentElement.scrollWidth <= innerWidth"), True)
        pg.evaluate("() => { __m = 'no'; }"); pg.click('#kcxGo'); pg.wait_for_timeout(500); C(E + 'D4', ['ชีตถูกแก้' in pg.evaluate(TOP), pg.evaluate("() => __q.map(x => x[1].action)")], [True, ['preview', 'write', 'preview']])
        pg.evaluate("() => { __m = 'on'; __q.length = 0; }"); pg.click('.kcx-c.ask'); pg.click('#kcxGo'); pg.wait_for_timeout(500); q = pg.evaluate("() => __q[0]")
        C(E + 'D3', [q[0], q[1]['action'], q[1]['permKey'], q[1]['periodKey'], q[1]['sheets'], q[1]['values'], q[1]['overwrite'], list(q[1]['expect']['med'].values())], ['kpi-sheet-link', 'write', 'no', '2570-01', ['med', 'fall', 'readm'], {'med': {'med': 3, 'days': 512}, 'fall': {'fall': 2, 'fallGI': 0, 'fallDays': 512, 'fallCatch': 9}, 'readm': {'readm': 4, 'prevDc': 88}}, ['readm.prevDc'], ['', '']])
        C(E + 'D3 done', '3/3 ชีต' in pg.evaluate(TOP), True)
        C(E + 'D3 HAPI keys', pg.evaluate("() => { const p = kpiCentralPlan('pi', '2570-01').find(x => x.k); return [p.ks.length === p.cells.length, p.cells.map(c => c[0].replace(/^แผลระดับ /, '')).slice(3).join()]; }"), [True, '1,2,3,4,Unstageable,DTPI,MMPI'])
        pg.evaluate("() => { __q.length = 0; }"); op('ic'); C(E + 'D1 IC stays by hand', [pg.evaluate("() => __q.length"), pg.evaluate("() => document.querySelectorAll('.kcx-go').length")], [0, 0]); C(E + 'errors', errs, []); br.close()
if fails: raise SystemExit('FAILED: ' + ', '.join(fails))
print('ALL DLG-930 CASES PASSED')
