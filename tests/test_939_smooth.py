#!/usr/bin/env python3
# .939 the program stays quiet while nobody touches it, light update check, same results from the faster date helpers · Reviewer fixture (fake data)
# S1 the clock changes text only: no element is added or removed and no class changes while idle   S2 no endless animation moves margins, sizes or shadows, the background lights rest on touch screens   S3 no page-wide :has rule on body, the page is still hidden while the login state is checked
# S4 update check: one small question when nothing changed, whole file once per new file, banner for a newer build, old behaviour when the server gives no tag   S5 Bangkok date and festival ranges, callers cannot change the remembered list   S6 the same photos do not redraw every page
# Pass = "ALL UI-939 CASES PASSED"
import argparse, os
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--html', required=True); ap.add_argument('--engines', default='chromium')
a = ap.parse_args(); path = os.path.abspath(a.html); src = open(path, encoding='utf-8').read(); fails = []
def C(n, got, exp):
    print(f'{n} {got}')
    if got != exp: fails.append(n); print(f'S939_FAIL {n} expected {exp}')
IDLE = """() => new Promise(res => { const o = { child: 0, cls: [], text: 0 }; const m = new MutationObserver(L => L.forEach(x => { if (x.type === 'childList') o.child++; else if (x.type === 'attributes') x.target.getAttribute('class') !== x.oldValue && o.cls.push((x.target.id || x.target.className) + ' ← ' + x.oldValue); else o.text++; }));
  m.observe(document.documentElement, { subtree: true, childList: true, characterData: true, attributes: true, attributeOldValue: true, attributeFilter: ['class'] }); setTimeout(() => { m.disconnect(); res([o.child, o.cls, o.text >= 2]); }, 3500); })"""
ANIM = """() => [...new Set(document.getAnimations().filter(x => x.playState === 'running' && x.effect.getComputedTiming().iterations === Infinity).flatMap(x => x.effect.getKeyframes().flatMap(k => Object.keys(k))).filter(k => /margin|shadow|width|height|^top$|^left$|^right$|^bottom$/i.test(k)))]"""
FEST = """() => { const r = festRangeDays(2570, 'ny', ['12-30', '01-02']); r.push('x'); const D = Date, at = t => { class M extends D { constructor(...q) { q.length ? super(...q) : super(D.parse(t)); } static now() { return D.parse(t); } } window.Date = M; const v = drBkkToday(); window.Date = D; return [v.y, v.m, v.d]; };
  return [festRangeDays(2570, 'ny', ['12-30', '01-02']), festRangeDays(2570, 'sk', null), at('2026-12-31T16:59:59Z'), at('2026-12-31T17:00:00Z'), at('2028-02-28T18:00:00Z')]; }"""
with sync_playwright() as p:
    for eng in [e.strip() for e in a.engines.split(',') if e.strip()]:
        br = getattr(p, eng).launch(); E = f'[{eng}] '
        for w, h, touch in ((390, 844, True), (1366, 768, False)):
            cx = br.new_context(viewport={'width': w, 'height': h}, has_touch=touch, timezone_id='America/New_York'); pg = cx.new_page(); pg.add_init_script("try { localStorage.setItem('smnc_theme_v2', '1'); localStorage.setItem('smnc_theme', 'light'); } catch (e) {}"); errs, net = [], []; srv = {'tag': '"t1"', 'v': None}; pg.on('pageerror', lambda e: errs.append(str(e)[:160]))
            def route(r):
                q = r.request
                if q.url.startswith('https://w.test/'):
                    if '_vc=' in q.url: net.append(q.method)
                    H = {'etag': srv['tag']} if srv['tag'] else {}
                    if q.method == 'HEAD': return r.fulfill(status=200, headers=H, content_type='text/html')
                    if '_vc=' in q.url: return r.fulfill(status=200, headers=H, content_type='text/html; charset=utf-8', body="const APP_VERSION = '" + (srv['v'] or pg.evaluate('() => APP_VERSION')) + "'")
                    return r.fulfill(status=200, headers=H, content_type='text/html; charset=utf-8', path=path)
                r.continue_() if q.url.startswith(('data:', 'blob:')) else r.abort()
            pg.route('**/*', route); pg.goto('https://w.test/index.html'); pg.wait_for_timeout(1200)
            if not pg.evaluate("() => typeof txtPut === 'function'"): print('S939_FAIL no .939 functions in this build'); fails.append('S0'); break
            pg.evaluate("() => { document.body.classList.add('auth-ready'); document.getElementById('authGate').classList.add('hidden'); window.hasEditAccess = () => true; currentLocalUser = { id: 'h', role: 'head', username: 'h', active: true, nurseId: state.nurses[0].id }; switchTab('dashboard'); }"); pg.wait_for_timeout(6500)
            L = E + f'{w} '; C(L + 'S1', pg.evaluate(IDLE), [0, [], True]); C(L + 'S2', pg.evaluate(ANIM), [])
            if eng == 'chromium' or not touch: C(L + 'S2 lights', pg.evaluate("() => document.getAnimations().filter(x => /^lgF/.test(x.animationName || '')).length"), 0 if touch else 3)
            pg.evaluate("() => document.body.classList.remove('auth-ready')"); C(L + 'S3', pg.evaluate("() => [getComputedStyle(document.querySelector('.app-shell')).visibility, getComputedStyle(document.querySelector('.m-bottomnav')).visibility, getComputedStyle(document.body).backgroundColor]"), ['hidden', 'hidden', 'rgb(238, 242, 247)'])
            pg.evaluate("() => { document.body.classList.add('auth-ready'); localStorage.removeItem('smnc_app_tag'); appTagSeen = { t: '', n: false }; }"); chk = lambda: (net.clear(), pg.evaluate("async () => [await checkForNewAppVersion(), !!document.getElementById('appUpdateBanner')]"), list(net))[1:]
            C(L + 'S4 first', chk(), ([False, False], ['HEAD', 'GET'])); C(L + 'S4 again', chk(), ([False, False], ['HEAD'])); pg.evaluate("() => { appTagSeen = { t: '', n: false }; }"); C(L + 'S4 reopened', chk(), ([False, False], ['HEAD']))
            srv.update(tag='"t2"', v='2099.01.01.999'); C(L + 'S4 newer', chk(), ([True, True], ['HEAD', 'GET'])); C(L + 'S4 newer again', chk(), ([True, True], ['HEAD'])); srv.update(tag='', v=None); C(L + 'S4 no tag', chk(), ([False, False], ['HEAD', 'GET']))
            C(L + 'S5', pg.evaluate(FEST), [['2026-12-30', '2026-12-31', '2027-01-01', '2027-01-02'], [], [2026, 12, 31], [2027, 1, 1], [2028, 2, 29]])
            C(L + 'S6', pg.evaluate("""async () => { const im = 'data:image/png;base64,iVBORw0KGgo=', rows = [{ nurse_id: 'N001', photo: im }]; supabaseClient = { from: () => ({ select: () => ({ eq: async () => ({ data: rows, error: null }) }) }) }; currentOrgOwnerId = 'o'; let n = 0; const old = refreshAllViews; refreshAllViews = () => { n++; };
              state.photos = {}; photoTableOk = false; await photoSync('r1', {}); const a1 = n; photoTableOk = false; await photoSync('r2', {}); refreshAllViews = old; supabaseClient = null; return [a1, n, Object.keys(state.photos)]; }"""), [1, 1, ['N001']])
            C(L + 'page errors', errs, []); cx.close()
        br.close()
C('S3 source', len([1 for l in src.split('\n') if l.startswith('body') and ':has(#authGate' in l]), 0)
print('ALL UI-939 CASES PASSED' if not fails else 'FAILED ' + ', '.join(fails)); raise SystemExit(1 if fails else 0)
