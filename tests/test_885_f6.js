#!/usr/bin/env node
'use strict';

/**
 * Unit tests for Phase 2 · F-6 (build 2026.12.16.885):
 *   - F6-2: onCloudAuthed profileErr fail-closed pw_must_change=true for non-admin (cache false / cache true / no cache) vs admin not forced
 *   - F6-4: showValidationMessage XSS escaping for staffCode & dupCode.name
 */
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const assert = require('assert');

const htmlPath = [
  process.env.HOSPITAL_HTML,
  path.resolve(__dirname, '../Hospital/index.html'),
  path.resolve(__dirname, '../../work_885/Hospital/index.html'),
].find((p) => p && fs.existsSync(p));
if (!htmlPath) throw new Error('Hospital/index.html not found');
const htmlText = fs.readFileSync(htmlPath, 'utf8');

function extractLineFn(name) {
  const m = htmlText.match(new RegExp(`^function ${name}\\([^\n]+$`, 'm'));
  if (!m) throw new Error('Single-line function not found: ' + name);
  return m[0];
}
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

const code = [
  extractLineFn('mEsc'),
  extractFn('shouldForcePwChange'),
  extractFn('authBack946'),
  extractFn('onCloudAuthed'),
].join('\n\n');

function makeAuthedHarness(cachedProfile, status = 0) {
  const store = new Map();
  if (cachedProfile !== null) {
    store.set('smnc_profile_cache', JSON.stringify(cachedProfile));
  }
  let forceModalOpened = 0, gateShown = 0, signedOut = 0; const msgs = [];
  let loadFromCloudCalled = 0;
  const ctx = {
    console: { ...console, error: () => {}, warn: () => {}, log: () => {} },
    LOCAL_PROFILE_CACHE_KEY: 'smnc_profile_cache',
    PENDING_KEY: 'smnc_pending',
    BASE_KEY: 'smnc_base',
    STORAGE_KEY: 'smnc_storage',
    currentUser: null,
    currentOrgOwnerId: null,
    currentLocalUser: null,
    cloudLoadedOnce: false,
    cloudWriteBlocked: false,
    cloudBase: null,
    lastKnownCloudUpdatedAt: null,
    drCloudReady: false,
    state: { dirty: false },
    localStorage: {
      getItem: (k) => (store.has(k) ? store.get(k) : null),
      setItem: (k, v) => { store.set(k, String(v)); },
      removeItem: (k) => { store.delete(k); },
    },
    location: { reload: () => {} },
    document: {
      getElementById: (id) => ({ classList: { add: () => {}, remove: () => { if (id === 'authGate') gateShown++; } } }),
      body: { classList: { add: () => {}, remove: () => {} } },
    },
    sessQuiet: false, sessStop: () => {}, setTimeout: (f) => f(), showAuthErr: (m) => msgs.push(m),
    readCloudBase: () => null,
    updateUserBadgeUI: () => {},
    applyRoleVisibility: () => {},
    openForcePwModal: () => { forceModalOpened++; return true; },
    loadFromCloud: async () => { loadFromCloudCalled++; },
    hasEditAccess: () => false,
    reqAutoApplyQuiet: () => {},
    dashIsActive: () => false,
    subscribeRealtimeSync: () => {},
    drStartPolling: () => {},
    swStartPolling: () => {},
    sessStart: () => {},
    presStart: () => {},
    rejectCancelledAccount: async () => {},
    supabaseClient: {
      auth: { signOut: async () => { signedOut++; } },
      from: () => ({
        select: () => ({
          eq: () => ({
            maybeSingle: async () => ({ data: null, error: new Error('network down'), status }),
          }),
        }),
      }),
    },
  };
  vm.createContext(ctx);
  vm.runInContext(code, ctx);
  return {
    ctx, msgs, gate: () => gateShown, signedOut: () => signedOut,
    getForceModalOpened: () => forceModalOpened,
    getLoadFromCloudCalled: () => loadFromCloudCalled,
  };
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

  // F6-2a: .946 อ่านโปรไฟล์ไม่ได้ -> ห้ามเข้าแอป กลับหน้าเข้าสู่ระบบพร้อมสาเหตุ
  await test('F6-2a. profileErr + cached nurse (false) -> blocked, back to login', async () => {
    for (const st of [0, 403]) {
      const h = makeAuthedHarness({ id: 'u-n1', orgOwnerId: 'org-1', role: 'nurse', username: 'nurse1', displayName: 'N1', nurseId: 'N1', pwMustChange: false }, st);
      await h.ctx.onCloudAuthed({ id: 'u-n1', email: 'x@ward.local' }, false);
      assert.strictEqual(h.ctx.currentLocalUser, null, 'must not keep a usable user');
      assert.strictEqual(h.ctx.currentUser, null);
      assert.strictEqual(h.getLoadFromCloudCalled(), 0, 'must block entering app');
      assert.strictEqual(h.getForceModalOpened(), 0, 'no misleading password form');
      assert.strictEqual(h.gate(), 1, 'login gate shown');
      assert.strictEqual(h.signedOut(), st === 403 ? 1 : 0);
      assert.ok(h.msgs[0].includes(st === 403 ? 'หมดเวลา' : 'เชื่อมต่อระบบไม่ได้'));
    }
  });

  // F6-2b: .946 อ่านโปรไฟล์ไม่ได้ -> ห้ามเข้าแอป กลับหน้าเข้าสู่ระบบพร้อมสาเหตุ
  await test('F6-2b. profileErr + cached nurse (true) -> blocked, back to login', async () => {
    for (const st of [0, 403]) {
      const h = makeAuthedHarness({ id: 'u-n1', orgOwnerId: 'org-1', role: 'nurse', username: 'nurse1', displayName: 'N1', nurseId: 'N1', pwMustChange: true }, st);
      await h.ctx.onCloudAuthed({ id: 'u-n1', email: 'x@ward.local' }, false);
      assert.strictEqual(h.ctx.currentLocalUser, null, 'must not keep a usable user');
      assert.strictEqual(h.ctx.currentUser, null);
      assert.strictEqual(h.getLoadFromCloudCalled(), 0, 'must block entering app');
      assert.strictEqual(h.getForceModalOpened(), 0, 'no misleading password form');
      assert.strictEqual(h.gate(), 1, 'login gate shown');
      assert.strictEqual(h.signedOut(), st === 403 ? 1 : 0);
      assert.ok(h.msgs[0].includes(st === 403 ? 'หมดเวลา' : 'เชื่อมต่อระบบไม่ได้'));
    }
  });

  // F6-2c: .946 อ่านโปรไฟล์ไม่ได้ -> ห้ามเข้าแอป กลับหน้าเข้าสู่ระบบพร้อมสาเหตุ
  await test('F6-2c. profileErr + no cache -> blocked, back to login', async () => {
    for (const st of [0, 403]) {
      const h = makeAuthedHarness(null, st);
      await h.ctx.onCloudAuthed({ id: 'u-n2', email: 'x@ward.local' }, false);
      assert.strictEqual(h.ctx.currentLocalUser, null, 'must not keep a usable user');
      assert.strictEqual(h.ctx.currentUser, null);
      assert.strictEqual(h.getLoadFromCloudCalled(), 0, 'must block entering app');
      assert.strictEqual(h.getForceModalOpened(), 0, 'no misleading password form');
      assert.strictEqual(h.gate(), 1, 'login gate shown');
      assert.strictEqual(h.signedOut(), st === 403 ? 1 : 0);
      assert.ok(h.msgs[0].includes(st === 403 ? 'หมดเวลา' : 'เชื่อมต่อระบบไม่ได้'));
    }
  });

  // F6-2d: profileErr + cached admin -> admin MUST NOT be forced
  await test('F6-2d. profileErr + cached admin -> NOT forced, loads app normally', async () => {
    const h = makeAuthedHarness({
      id: 'u-adm', orgOwnerId: 'u-adm', role: 'admin', username: 'admin', displayName: 'Admin', nurseId: null, pwMustChange: false,
    });
    await h.ctx.onCloudAuthed({ id: 'u-adm', email: 'admin@ward.local' }, false);
    assert.strictEqual(h.ctx.currentLocalUser.pwMustChange, false);
    assert.strictEqual(h.getForceModalOpened(), 0);
    assert.strictEqual(h.getLoadFromCloudCalled(), 1);
  });

  // F6-4: XSS escaping in showValidationMessage for dupCode
  await test('F6-4. showValidationMessage escapes staffCode & dupCode.name (<img src=x onerror=alert(1)>)', async () => {
    assert.ok(
      htmlText.includes('Swal.showValidationMessage(`รหัส ${mEsc(staffCode)} ซ้ำกับ ${mEsc(dupCode.name)}`)'),
      'index.html must escape both staffCode and dupCode.name with mEsc()'
    );
    const ctx = {};
    vm.createContext(ctx);
    vm.runInContext(extractLineFn('mEsc'), ctx);
    const staffCode = '<svg onload=alert(2)>';
    const dupCode = { name: '<img src=x onerror=alert(1)>' };
    const msg = `รหัส ${ctx.mEsc(staffCode)} ซ้ำกับ ${ctx.mEsc(dupCode.name)}`;
    assert.ok(!/<img\b/i.test(msg), 'raw <img tag must not appear');
    assert.ok(!/<svg\b/i.test(msg), 'raw <svg tag must not appear');
    assert.ok(msg.includes('&lt;img src=x onerror=alert(1)&gt;'), 'escaped payload must appear as literal text');
    assert.ok(msg.includes('&lt;svg onload=alert(2)&gt;'), 'escaped staffCode must appear as literal text');
  });

  // F6-1 static check: CSS z-index rule and comment present
  await test('F6-1. CSS rule .swal2-container{z-index:10050!important} with required comment', async () => {
    assert.ok(
      htmlText.includes('.swal2-container{z-index:10050!important} /* F-5: Swal ต้องอยู่เหนือ #forcePwOverlay */'),
      'required z-index rule + comment must be present'
    );
  });

  console.log(`\nALL ${passed} ROUND .885 F-6 UNIT TESTS PASSED`);
}

run();
