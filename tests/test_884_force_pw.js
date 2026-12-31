#!/usr/bin/env node
'use strict';

/**
 * Unit tests F1–F11 for Hospital/index.html build 2026.12.16.884 (Phase 2 · F-5)
 * Extracts real functions and HTML fragments directly from Hospital/index.html and executes them with mocked DOM + Supabase.
 */
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const assert = require('assert');

const htmlPath = [
  process.env.HOSPITAL_HTML,
  path.resolve(__dirname, '../Hospital/index.html'),
  path.resolve(__dirname, '../../work_884/Hospital/index.html'),
].find((p) => p && fs.existsSync(p));
if (!htmlPath) throw new Error('Hospital/index.html not found');
const htmlText = fs.readFileSync(htmlPath, 'utf8');
assert.match(htmlText, /^const APP_VERSION = '20\d{2}\.\d{2}\.\d{2}\.\d{3}[a-z]?';(?:\s*\/\/.*)?$/m, 'APP_VERSION must match 20YY.MM.DD.NNN[a-z]');

function extractFn(name) {
  const re = new RegExp(`(?:async\\s+)?function\\s+${name}\\s*\\([^)]*\\)\\s*\\{`);
  const m = re.exec(htmlText);
  if (!m) throw new Error('Function not found in Hospital/index.html: ' + name);
  let i = m.index + m[0].length - 1, depth = 0, inStr = null, esc = false;
  for (; i < htmlText.length; i++) {
    const ch = htmlText[i];
    if (inStr) {
      if (esc) { esc = false; continue; }
      if (ch === '\\') { esc = true; continue; }
      if (ch === inStr) inStr = null;
      continue;
    }
    if (ch === "'" || ch === '"' || ch === '`') { inStr = ch; continue; }
    if (ch === '{') depth++;
    else if (ch === '}') { depth--; if (depth === 0) return htmlText.slice(m.index, i + 1); }
  }
  throw new Error('Unclosed function: ' + name);
}

const extractedCode = [
  extractFn('validateUsername'),
  extractFn('selfPwErr'),
  extractFn('shouldForcePwChange'),
  extractFn('forcePwSetErr'),
  extractFn('forcePwToggleEye'),
  extractFn('forcePwClearDomPasswords'),
  extractFn('forcePwSignOutToLogin'),
  extractFn('forcePwVerifyStep1'),
  extractFn('forcePwValidateStep2'),
  extractFn('forcePwConfirmAndSave'),
  extractFn('forcePwWireEvents'),
  extractFn('openForcePwModal'),
  extractFn('openMyCredDialog'),
  extractFn('myAccErrText'),
  extractFn('accSelOff'),   // .946
  extractFn('accRenderList'),
].join('\n\n');

function makeElement(id, init = {}) {
  const classes = new Set(init.classes || []);
  return {
    id,
    value: init.value || '',
    type: init.type || 'text',
    textContent: '',
    innerHTML: '',
    disabled: false,
    style: { display: '' },
    listeners: {},
    classList: {
      add: (c) => classes.add(c),
      remove: (c) => classes.delete(c),
      contains: (c) => classes.has(c),
      toggle: (c, f) => (f === undefined ? (classes.has(c) ? classes.delete(c) : classes.add(c)) : (f ? classes.add(c) : classes.delete(c))),
    },
    addEventListener(ev, fn) { this.listeners[ev] = fn; },
  };
}

function makeHarness(opts = {}) {
  const els = {
    forcePwOverlay: makeElement('forcePwOverlay', { classes: ['hidden'] }),
    fpwStep1: makeElement('fpwStep1'),
    fpwStep2: makeElement('fpwStep2', { classes: ['fpw-hide'] }),
    fpwOldUser: makeElement('fpwOldUser'),
    fpwOldPw: makeElement('fpwOldPw', { type: 'password' }),
    fpwNewUser: makeElement('fpwNewUser'),
    fpwNewPw: makeElement('fpwNewPw', { type: 'password' }),
    fpwConfirmPw: makeElement('fpwConfirmPw', { type: 'password' }),
    fpwErr1: makeElement('fpwErr1'),
    fpwErr2: makeElement('fpwErr2'),
    fpwStep1Btn: makeElement('fpwStep1Btn'),
    fpwStep2Btn: makeElement('fpwStep2Btn'),
    fpwLogoutBtn1: makeElement('fpwLogoutBtn1'),
    fpwLogoutBtn2: makeElement('fpwLogoutBtn2'),
    authGate: makeElement('authGate', { classes: ['hidden'] }),
    authUsername: makeElement('authUsername'),
    authPassword: makeElement('authPassword', { type: 'password' }),
    authErr: makeElement('authErr'),
    authNotice: makeElement('authNotice'),
    userBadge: makeElement('userBadge'),
    btnLogout: makeElement('btnLogout'),
    btnMyAccount: makeElement('btnMyAccount'),
    accRows: makeElement('accRows'),
  };

  const store = new Map();
  const localStorage = {
    getItem: (k) => (store.has(k) ? store.get(k) : null),
    setItem: (k, v) => { store.set(k, String(v)); },
    removeItem: (k) => { store.delete(k); },
    _dump: () => Object.fromEntries(store.entries()),
  };

  const calls = {
    signIn: [],
    rpc: [],
    updateUser: [],
    signOut: [],
    swal: [],
    order: [],
  };

  const supabaseClient = {
    auth: {
      async signInWithPassword(args) {
        calls.signIn.push(args);
        calls.order.push('signInWithPassword');
        if (opts.signInHandler) return opts.signInHandler(args);
        return { data: { user: { id: opts.userId || 'u-nurse-1', email: opts.email || 'n1@ward.local' } }, error: null };
      },
      async updateUser(args) {
        calls.updateUser.push(args);
        calls.order.push('updateUser');
        if (opts.updateUserHandler) return opts.updateUserHandler(args);
        return { data: { user: { id: opts.userId || 'u-nurse-1' } }, error: null };
      },
      async signOut(args) {
        calls.signOut.push(args || {});
        calls.order.push('signOut');
        return { error: null };
      },
    },
    async rpc(fnName, params) {
      calls.rpc.push({ fnName, params });
      calls.order.push('rpc:' + fnName);
      if (opts.rpcHandler) return opts.rpcHandler(fnName, params);
      return { data: { ok: true, username: params.p_username }, error: null };
    },
    from(tbl) {
      return {
        select() {
          return {
            eq() {
              return {
                async maybeSingle() {
                  calls.order.push('select:' + tbl);
                  if (opts.profileCheckHandler) return opts.profileCheckHandler();
                  return { data: { pw_must_change: false }, error: null };
                },
              };
            },
          };
        },
      };
    },
  };

  const ctx = {
    console,
    setTimeout,
    clearTimeout,
    Promise,
    localStorage,
    LOCAL_PROFILE_CACHE_KEY: 'smnc_profile_cache',
    SESSION_SID_KEY: 'smnc_session_sid',
    sessQuiet: false,
    accQuery: '', accFilter: 'all', accSel: null, accLastPw: null, accDirtyParts: () => ({}),   // .946
    forcePwFailCount: 0,
    forcePwOldPassword: '',
    forcePwWired: false,
    forcePwBusy: false,
    currentLocalUser: opts.localUser || { id: 'u-nurse-1', username: 'nurse1', role: 'nurse', pwMustChange: true },
    currentUser: opts.currentUser || { id: 'u-nurse-1', email: 'nurse1@ward.local' },
    currentOrgOwnerId: 'org-1',
    state: { dirty: false, nurses: opts.nurses || [], authUsers: opts.authUsers || [] },
    mEsc: (s) => String(s == null ? '' : s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c])),
    drIsSetupError: () => false,
    supabaseClient,
    document: { getElementById: (id) => els[id] || null },
    Swal: {
      async fire(cfg) {
        calls.swal.push(cfg);
        if (opts.swalConfirm === false) return { isConfirmed: false };
        return { isConfirmed: true };
      },
    },
    accPeople: () => opts.nurses || [],
    accOf: (nid) => (opts.authUsers || []).find((u) => u.nurseId === nid) || null,
    getPosition: () => ({ badge: '' }),
    avatarHTML: () => '',
    isExt: () => false,
    accSel: null,
    renderAccountsPage: () => {},
  };

  vm.createContext(ctx);
  vm.runInContext(extractedCode, ctx);
  return { ctx, els, calls, localStorage };
}

async function run() {
  let passed = 0;
  async function test(name, fn) {
    try {
      await fn();
      passed++;
      console.log(`PASS [${String(passed).padStart(2, '0')}] ${name}`);
    } catch (e) {
      console.error(`FAIL ${name}:`, e.message);
      process.exitCode = 1;
    }
  }

  // F1: pw_must_change=true (non-admin) -> opens unclosable modal without cancel button
  await test('F1. pw_must_change=true (non-admin) -> opens force modal with no cancel button', async () => {
    const { ctx, els } = makeHarness({
      localUser: { id: 'u1', username: 'nurse1', role: 'nurse', pwMustChange: true },
    });
    assert.strictEqual(ctx.shouldForcePwChange(ctx.currentLocalUser), true);
    const opened = ctx.openForcePwModal();
    assert.strictEqual(opened, true);
    assert.strictEqual(els.forcePwOverlay.classList.contains('hidden'), false, 'overlay must be visible');
    const ovStart = htmlText.indexOf('<div id="forcePwOverlay"');
    const ovEnd = htmlText.indexOf('<div class="app-shell">', ovStart);
    const ovHtml = htmlText.slice(ovStart, ovEnd);
    assert.ok(!ovHtml.includes('ยกเลิก'), 'force modal HTML must NOT contain a cancel button');
    assert.ok(ovHtml.includes('ออกจากระบบ'), 'force modal HTML must contain logout button');
  });

  // F2: admin with pw_must_change=true -> NOT forced
  await test('F2. admin with pw_must_change=true -> NOT forced', async () => {
    const { ctx, els } = makeHarness({
      localUser: { id: 'u-adm', username: 'admin1', role: 'admin', pwMustChange: true },
    });
    assert.strictEqual(ctx.shouldForcePwChange(ctx.currentLocalUser), false);
    const opened = ctx.openForcePwModal();
    assert.strictEqual(opened, false);
    assert.strictEqual(els.forcePwOverlay.classList.contains('hidden'), true, 'overlay must stay hidden for admin');
  });

  // F3: weak password or mismatched confirm -> rejected locally without calling Supabase
  await test('F3. weak password / confirm mismatch -> rejected locally, zero Supabase calls', async () => {
    const { ctx, calls } = makeHarness();
    ctx.forcePwOldPassword = 'OldPass!123';
    const rWeak = await ctx.forcePwConfirmAndSave('nurse1', 'weak123', 'weak123');
    assert.strictEqual(rWeak.ok, false);
    assert.match(rWeak.error, /8 ตัว|พิมพ์ใหญ่/);
    const rMis = await ctx.forcePwConfirmAndSave('nurse1', 'Strong!123', 'Strong!999');
    assert.strictEqual(rMis.ok, false);
    assert.match(rMis.error, /ไม่ตรงกัน/);
    assert.strictEqual(calls.rpc.length, 0);
    assert.strictEqual(calls.updateUser.length, 0);
    assert.strictEqual(calls.swal.length, 0);
  });

  // F4: username changed -> calls self_force_username BEFORE updateUser
  await test('F4. username changed -> calls rpc(self_force_username) BEFORE auth.updateUser', async () => {
    const { ctx, calls } = makeHarness();
    ctx.forcePwOldPassword = 'OldPass!123';
    const r = await ctx.forcePwConfirmAndSave('nurse1_new', 'NewStrong!123', 'NewStrong!123');
    assert.strictEqual(r.ok, true);
    assert.strictEqual(calls.rpc.length, 1);
    assert.strictEqual(calls.rpc[0].fnName, 'self_force_username');
    assert.strictEqual(calls.rpc[0].params.p_username, 'nurse1_new');
    const idxRpc = calls.order.indexOf('rpc:self_force_username');
    const idxUpd = calls.order.indexOf('updateUser');
    assert.ok(idxRpc >= 0 && idxUpd > idxRpc, `expected rpc before updateUser, got ${calls.order.join(' -> ')}`);
  });

  // F5: updateUser returns pw_change_locked / Database error updating user -> exact Thai message (W5)
  await test('F5. pw_change_locked / Database error updating user -> exact Thai error (W5)', async () => {
    const { ctx } = makeHarness({
      updateUserHandler: async () => ({ data: null, error: { message: 'pw_change_locked' } }),
    });
    ctx.forcePwOldPassword = 'OldPass!123';
    const r = await ctx.forcePwConfirmAndSave('nurse1', 'NewStrong!123', 'NewStrong!123');
    assert.strictEqual(r.ok, false);
    assert.strictEqual(r.error, 'เปลี่ยนรหัสผ่านไม่ได้ · ต้องให้แอดมินแผนกรีเซ็ตรหัสให้ก่อน');
    assert.strictEqual(
      ctx.myAccErrText({ message: 'Database error updating user' }),
      'เปลี่ยนรหัสผ่านไม่ได้ · ต้องให้แอดมินแผนกรีเซ็ตรหัสให้ก่อน'
    );
  });

  // F6: ⚙️ menu when pwMustChange=false -> info message only, NO input fields (W4)
  await test('F6. menu ⚙️ when pwMustChange=false -> message only, NO input fields', async () => {
    const { ctx, calls } = makeHarness({
      localUser: { id: 'u1', username: 'nurse1', role: 'nurse', pwMustChange: false },
    });
    await ctx.openMyCredDialog();
    assert.strictEqual(calls.swal.length, 1);
    assert.match(calls.swal[0].html, /เปลี่ยนรหัสผ่านได้ครั้งเดียว หากต้องการเปลี่ยน ให้แอดมินแผนกรีเซ็ตรหัสให้ก่อน/);
    assert.ok(!/<input\b/i.test(calls.swal[0].html), 'must NOT contain any <input> fields');
  });

  // F7: admin UI has NO "ให้แก้บัญชีเองได้อีกครั้ง" button and DOES show "รอเปลี่ยนรหัส" badge
  await test('F7. admin UI removes allow-self-edit button and renders รอเปลี่ยนรหัส badge', async () => {
    assert.ok(!htmlText.includes('ให้แก้บัญชีเองได้อีกครั้ง'), 'button text must be completely removed');
    assert.ok(!htmlText.includes('accAllowSelfEdit'), 'accAllowSelfEdit must be completely removed');
    const { ctx, els } = makeHarness({
      nurses: [
        { id: 'N1', name: 'พยาบาล เอ', active: true, position: 'พยาบาลวิชาชีพ' },
        { id: 'N2', name: 'พยาบาล บี', active: true, position: 'พยาบาลวิชาชีพ' },
      ],
      authUsers: [
        { id: 'u1', nurseId: 'N1', username: 'nurse_a', role: 'nurse', active: true, pwMustChange: true },
        { id: 'u2', nurseId: 'N2', username: 'nurse_b', role: 'nurse', active: true, pwMustChange: false },
      ],
    });
    ctx.accRenderList();
    assert.ok(els.accRows.innerHTML.includes('รอเปลี่ยนรหัส'), 'badge รอเปลี่ยนรหัส must appear for pwMustChange=true');
    const count = (els.accRows.innerHTML.match(/รอเปลี่ยนรหัส/g) || []).length;
    assert.strictEqual(count, 1, 'badge must appear only for the user with pwMustChange=true');
  });

  // F8: Step 1 re-auth: wrong username / wrong pw / mismatched user.id -> blocked; 5 fails -> signOut
  await test('F8. Step 1 re-auth: wrong user/pw/mismatched uid blocked; 5 failures -> auto signOut', async () => {
    // 8a: wrong username
    {
      const { ctx, calls } = makeHarness();
      const r = await ctx.forcePwVerifyStep1('other_user', 'OldPass!123');
      assert.strictEqual(r.ok, false);
      assert.strictEqual(r.error, 'ชื่อผู้ใช้หรือรหัสผ่านเดิมไม่ถูกต้อง');
      assert.strictEqual(calls.signIn.length, 0, 'must not call signInWithPassword when username mismatches');
    }
    // 8b: wrong password uses currentUser.email
    {
      const { ctx, calls } = makeHarness({
        signInHandler: async () => ({ data: { user: null }, error: { message: 'Invalid login credentials' } }),
      });
      const r = await ctx.forcePwVerifyStep1('NURSE1', 'WrongPw!1');
      assert.strictEqual(r.ok, false);
      assert.strictEqual(calls.signIn.length, 1);
      assert.strictEqual(calls.signIn[0].email, 'nurse1@ward.local', 'must verify against currentUser.email');
    }
    // 8c: signInWithPassword returns different user.id -> rejected
    {
      const { ctx } = makeHarness({
        signInHandler: async () => ({ data: { user: { id: 'someone-else' } }, error: null }),
      });
      const r = await ctx.forcePwVerifyStep1('nurse1', 'OldPass!123');
      assert.strictEqual(r.ok, false);
      assert.strictEqual(r.error, 'ชื่อผู้ใช้หรือรหัสผ่านเดิมไม่ถูกต้อง');
    }
    // 8d: 5 consecutive failures -> automatic signOut
    {
      const { ctx, calls, els } = makeHarness({
        signInHandler: async () => ({ data: { user: null }, error: { message: 'Invalid' } }),
      });
      for (let i = 1; i <= 4; i++) {
        const r = await ctx.forcePwVerifyStep1('nurse1', 'BadPw!' + i);
        assert.strictEqual(r.ok, false);
        assert.strictEqual(r.signedOut, false);
        assert.strictEqual(calls.signOut.length, 0);
      }
      const r5 = await ctx.forcePwVerifyStep1('nurse1', 'BadPw!5');
      assert.strictEqual(r5.ok, false);
      assert.strictEqual(r5.signedOut, true);
      assert.strictEqual(calls.signOut.length, 1, 'must signOut on 5th consecutive failure');
      assert.strictEqual(els.authGate.classList.contains('hidden'), false, 'authGate must be shown after 5th fail');
    }
  });

  // F9: new password == old password -> rejected locally + same_password translated
  await test('F9. new password == old password -> rejected locally + same_password translated', async () => {
    const { ctx, calls } = makeHarness();
    ctx.forcePwOldPassword = 'SamePass!123';
    const r = await ctx.forcePwConfirmAndSave('nurse1', 'SamePass!123', 'SamePass!123');
    assert.strictEqual(r.ok, false);
    assert.match(r.error, /ไม่ซ้ำกับรหัสผ่านเดิม/);
    assert.strictEqual(calls.updateUser.length, 0);
    assert.strictEqual(
      ctx.myAccErrText({ message: 'same_password' }),
      'รหัสผ่านใหม่ต้องไม่ซ้ำกับรหัสผ่านเดิม'
    );
  });

  // F10: clicking "ยืนยัน" shows "โปรดจดจำ…" modal (no password shown); cancel/back -> zero Supabase calls
  await test('F10. confirm dialog shows โปรดจดจำ… (username only, no password); back -> zero Supabase calls', async () => {
    const { ctx, calls } = makeHarness({ swalConfirm: false });
    ctx.forcePwOldPassword = 'OldPass!123';
    const r = await ctx.forcePwConfirmAndSave('nurse1_new', 'NewSecret!99', 'NewSecret!99');
    assert.strictEqual(r.ok, false);
    assert.strictEqual(r.cancelled, true);
    assert.strictEqual(calls.swal.length, 1);
    assert.strictEqual(calls.swal[0].title, 'โปรดจดจำชื่อผู้ใช้และรหัสผ่านเข้าใช้งานใหม่');
    assert.ok(calls.swal[0].html.includes('nurse1_new'), 'confirm modal must show new username');
    assert.ok(!calls.swal[0].html.includes('NewSecret!99'), 'confirm modal must NEVER show password');
    assert.strictEqual(calls.rpc.length, 0);
    assert.strictEqual(calls.updateUser.length, 0);
  });

  // F11: success -> signOut + login screen with prefilled new username + blank password + no password in storage/DOM
  await test('F11. save success -> signOut + login screen prefilled username + no password in localStorage/DOM', async () => {
    const { ctx, els, calls, localStorage } = makeHarness();
    els.fpwOldPw.value = 'OldPass!123';
    els.fpwNewPw.value = 'BrandNew!456';
    els.fpwConfirmPw.value = 'BrandNew!456';
    ctx.forcePwOldPassword = 'OldPass!123';
    const r = await ctx.forcePwConfirmAndSave('nurse1_final', 'BrandNew!456', 'BrandNew!456');
    assert.strictEqual(r.ok, true);
    assert.strictEqual(calls.signOut.length, 1, 'must call signOut after save');
    assert.strictEqual(els.authGate.classList.contains('hidden'), false, 'login screen must be shown');
    assert.strictEqual(els.authUsername.value, 'nurse1_final', 'new username must be prefilled');
    assert.strictEqual(els.authPassword.value, '', 'password input must be blank');
    assert.strictEqual(els.authNotice.textContent, 'เข้าสู่ระบบด้วยบัญชีใหม่');
    assert.strictEqual(els.fpwOldPw.value, '', 'DOM old pw cleared');
    assert.strictEqual(els.fpwNewPw.value, '', 'DOM new pw cleared');
    assert.strictEqual(els.fpwConfirmPw.value, '', 'DOM confirm pw cleared');
    assert.strictEqual(ctx.forcePwOldPassword, '', 'in-memory old pw cleared');
    const lsDump = JSON.stringify(localStorage._dump());
    assert.ok(!lsDump.includes('BrandNew!456') && !lsDump.includes('OldPass!123'), 'no password in localStorage');
  });

  console.log(`\nALL ${passed} F-5 FORCE PASSWORD FRONTEND TESTS PASSED`);
}

run();
