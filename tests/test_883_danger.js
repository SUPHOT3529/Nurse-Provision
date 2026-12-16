#!/usr/bin/env node
'use strict';

const fs = require('fs');
const path = require('path');
const vm = require('vm');
const assert = require('assert');

const htmlPath = process.env.HOSPITAL_HTML || path.resolve(__dirname, '../Hospital/index.html');
const html = fs.readFileSync(htmlPath, 'utf8');

function extractFn(src, name) {
  const re = new RegExp(`(?:async\\s+)?function\\s+${name}\\s*\\(`);
  const m = re.exec(src);
  if (!m) throw new Error(`Function not found in index.html: ${name}`);
  const start = m.index;
  const braceStart = src.indexOf('{', start);
  let depth = 0, i = braceStart;
  let inSingle = false, inDouble = false, inTpl = false, inLineCmt = false, inBlockCmt = false;
  for (; i < src.length; i++) {
    const ch = src[i], nx = src[i + 1];
    if (inLineCmt) { if (ch === '\n') inLineCmt = false; continue; }
    if (inBlockCmt) { if (ch === '*' && nx === '/') { inBlockCmt = false; i++; } continue; }
    if (inSingle) { if (ch === '\\') { i++; continue; } if (ch === "'") inSingle = false; continue; }
    if (inDouble) { if (ch === '\\') { i++; continue; } if (ch === '"') inDouble = false; continue; }
    if (inTpl) {
      if (ch === '\\') { i++; continue; }
      if (ch === '`') inTpl = false;
      continue;
    }
    if (ch === '/' && nx === '/') { inLineCmt = true; i++; continue; }
    if (ch === '/' && nx === '*') { inBlockCmt = true; i++; continue; }
    if (ch === "'") { inSingle = true; continue; }
    if (ch === '"') { inDouble = true; continue; }
    if (ch === '`') { inTpl = true; continue; }
    if (ch === '{') depth++;
    else if (ch === '}') {
      depth--;
      if (depth === 0) return src.slice(start, i + 1);
    }
  }
  throw new Error(`Unclosed function body: ${name}`);
}

const fnNames = [
  'renderAccountsPage',
  'accDetailHTML',
  'accDelete',
  'accRevoke',
  'disableNurseCred',
  'deleteNurse',
  'dangerConfirm',
  'leaderDangerConfirm2',
  'isLeaderAcc',
  'accDangerTargetHTML',
  'accDeleteConfirmWord',
  'accWhoText',
  'accScrollToList',
  'revokeResultText',
  'accPeople',
  'accInitials',
  'avatarHTML',
];

const extracted = fnNames.map(n => extractFn(html, n)).join('\n\n');

function makeSandbox(overrides = {}) {
  const logs = {
    success: [],
    error: [],
    warn: [],
    info: [],
    swalCalls: [],
    revokeCalls: [],
    scrolledToList: 0,
    refreshes: 0,
  };

  const dom = {
    accPage: { innerHTML: '' },
    nurPage: { innerHTML: '' },
    accRows: {
      innerHTML: '',
      scrollIntoView: () => { logs.scrolledToList++; },
    },
    accDetail: { innerHTML: '', scrollTop: 0 },
  };
  const listEl = { scrollIntoView: () => { logs.scrolledToList++; } };

  const defaultNurses = [
    { id: 'N1', name: 'นางสาวสุภัคสร หัวหน้าหอ', staffCode: '0001', position: 'หัวหน้าหอผู้ป่วย', order: 1, active: true },
    { id: 'N2', name: 'นางสาวรองหัวหน้า ใจดี', staffCode: '0002', position: 'รองหัวหน้าหอผู้ป่วย', order: 2, active: true },
    { id: 'N3', name: 'นายทดสอบ บัญชี', staffCode: '0905', position: 'พยาบาลวิชาชีพ', order: 3, active: true },
    { id: 'N4', name: 'นางสาวสมหญิง ไม่มีรหัส', staffCode: '', position: 'พยาบาลวิชาชีพ', order: 4, active: true },
  ];
  const defaultAuth = [
    { id: 'u-head', username: 'Suphaksorn', role: 'head', nurseId: 'N1', displayName: 'นางสาวสุภัคสร หัวหน้าหอ', active: true },
    { id: 'u-dep', username: 'DeputyOne', role: 'deputy', nurseId: 'N2', displayName: 'นางสาวรองหัวหน้า ใจดี', active: true },
    { id: 'u-n3', username: 'testuser', role: 'nurse', nurseId: 'N3', displayName: 'นายทดสอบ บัญชี', active: true },
    { id: 'u-n4', username: 'somying', role: 'nurse', nurseId: 'N4', displayName: 'นางสาวสมหญิง ไม่มีรหัส', active: true },
    { id: 'admin', username: 'admin1', role: 'admin', active: true },
  ];

  // Queue of simulated user inputs / button actions for Swal.fire
  const swalActions = overrides.swalActions ? [...overrides.swalActions] : [];

  const sb = {
    console,
    setInterval,
    clearInterval,
    setTimeout,
    clearTimeout,
    requestAnimationFrame: () => {},
    window: {
      innerWidth: overrides.mobile ? 390 : 1280,
      matchMedia: () => ({ matches: !!overrides.mobile }),
    },
    document: {
      getElementById: id => dom[id] || null,
      querySelector: sel => (sel.includes('.acc-list') ? listEl : null),
      querySelectorAll: () => [],
    },
    ACC_MODE: 'admin',
    ACC_BOX: 'accPage',
    accSel: null,
    accAutoPickDone: false,
    accQuery: '',
    accFilter: 'all',
    accLastPw: null,
    LEADER_ROLES: ['head', 'deputy'],
    HEAD_POS: 'หัวหน้าหอผู้ป่วย',
    POSITIONS: {
      'หัวหน้าหอผู้ป่วย': { icon: '👑', badge: 'hd' },
      'รองหัวหน้าหอผู้ป่วย': { icon: '⭐', badge: 'dp' },
      'พยาบาลวิชาชีพ': { icon: '👩‍⚕️', badge: 'rn' },
    },
    ROLE_LABELS: {
      admin: 'แอดมิน (ดูแลกิจกรรมทั้งหมด)',
      head: 'หัวหน้าหน่วยงาน (ทุกกิจกรรม ยกเว้นออกบัญชี/รหัสผู้ใช้)',
      deputy: 'หัวหน้าหน่วยงาน (ทุกกิจกรรม ยกเว้นออกบัญชี/รหัสผู้ใช้)',
      nurse: 'ผู้ใช้งาน (พยาบาล · ผู้ช่วยพยาบาล · อื่น ๆ)',
    },
    state: {
      nurses: JSON.parse(JSON.stringify(overrides.nurses || defaultNurses)),
      authUsers: JSON.parse(JSON.stringify(overrides.authUsers || defaultAuth)),
      photos: {},
      schedule: {},
      weeklyOff: {},
      dirty: false,
    },
    supabaseClient: overrides.supabaseClient !== undefined ? overrides.supabaseClient : { rpc: async () => ({ error: null }) },
    currentUser: overrides.currentUser !== undefined ? overrides.currentUser : { id: 'admin-uuid-1' },
    currentLocalUser: { id: 'admin-uuid-1', role: 'admin', username: 'admin1' },
    isAdmin: () => true,
    accCanStaff: () => true,
    accCanManageRole: r => ['head', 'deputy', 'nurse'].includes(String(r || '').toLowerCase()),
    accCanManageTarget: acc => !acc || acc.role !== 'admin',
    accOf: nid => (sb.state.authUsers || []).find(u => u.nurseId === nid && u.active !== false && u.role !== 'admin'),
    getPosition: p => sb.POSITIONS[p] || { icon: '👩‍⚕️', badge: '' },
    isExt: n => !!(n && n.external),
    grpKey: () => 'jad',
    deriveDefaultRole: p => (p === 'หัวหน้าหอผู้ป่วย' ? 'head' : 'nurse'),
    photoOf: () => 'data:image/jpeg;base64,AAA',
    SEC_PHOTO_OK: () => true,
    mEsc: s => String(s == null ? '' : s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;').replace(/'/g, '&#39;'),
    accHeadHTML: (n) => `<div class="acc-dh"><h3>${sb.mEsc(n.name)}</h3></div>`,
    accProfileHTML: () => '<div class="acc-card">profile</div>',
    accBadgeUpdate: () => {},
    accOrphanNote: () => {},
    accFitHeight: () => {},
    renderUserAccountsList: () => {},
    refreshAllViews: () => { logs.refreshes++; },
    parseCellKey: k => ({ nid: (k.split('|')[1] || '').split('-')[0] }),
    confirmAct: async () => ({ isConfirmed: true }),
    showSuccess: (t, m) => logs.success.push({ t, m }),
    showError: (t, m) => logs.error.push({ t, m }),
    showWarn: (t, m) => logs.warn.push({ t, m }),
    showInfo: (t, m) => logs.info.push({ t, m }),
    revokeNurseAccounts: async nid => {
      logs.revokeCalls.push(nid);
      sb.state.authUsers = sb.state.authUsers.filter(u => !(u.nurseId === nid && u.role !== 'admin'));
      return { deleted: 1, deactivated: 0, failed: [] };
    },
    Swal: {
      fire: async opts => {
        if (opts && opts.didOpen && !opts.showCancelButton && !opts.input) {
          // Loading spinner
          return { isConfirmed: true };
        }
        logs.swalCalls.push(opts);
        const act = swalActions.length ? swalActions.shift() : { cancel: true };
        if (act.cancel) return { isConfirmed: false };
        if (opts && typeof opts.inputValidator === 'function') {
          const err = opts.inputValidator(act.input);
          if (err) {
            logs.swalCalls[logs.swalCalls.length - 1]._validationError = err;
            return { isConfirmed: false, validationError: err };
          }
        }
        return { isConfirmed: true, value: act.input };
      },
      close: () => {},
      showLoading: () => {},
      getConfirmButton: () => null,
    },
  };

  vm.createContext(sb);
  vm.runInContext(extracted, sb);
  return { sb, logs, dom };
}

(async () => {
  // Check APP_VERSION format (F6-6)
  assert.match(html, /^const APP_VERSION = '2026\.\d{2}\.\d{2}\.\d{3}[a-z]?';(?:\s*\/\/.*)?$/m, 'APP_VERSION must match 2026.MM.DD.NNN[a-z]');

  // ── D1: เปิดหน้าบัญชีครั้งแรก (accSel = null) → เลือกคนแรกอัตโนมัติได้ 1 ครั้ง ──
  {
    const { sb } = makeSandbox();
    assert.strictEqual(sb.accSel, null);
    assert.strictEqual(sb.accAutoPickDone, false);
    sb.renderAccountsPage('admin', 'accPage');
    assert.strictEqual(sb.accSel, 'N1', 'D1: first open should auto-pick first person (N1)');
    assert.strictEqual(sb.accAutoPickDone, true, 'D1: accAutoPickDone must be true after first open');
    // Subsequent render with accSel = null must NOT auto-pick again
    sb.accSel = null;
    sb.renderAccountsPage();
    assert.strictEqual(sb.accSel, null, 'D1: second render with accSel=null must NOT auto-pick');
    console.log('PASS D1: initial open auto-picks first person once, subsequent renders do not');
  }

  // ── D2: accDelete(nid) สำเร็จ → accSel === null หลังเรนเดอร์ · แผงรายละเอียดไม่มีปุ่มอันตรายของใครเลย ──
  {
    const { sb, dom, logs } = makeSandbox({
      mobile: true,
      swalActions: [{ input: '0905' }], // N3 staffCode
    });
    sb.renderAccountsPage('admin', 'accPage');
    sb.accSel = 'N3';
    await sb.accDelete('N3');
    assert.strictEqual(sb.accSel, null, 'D2: accSel must be null after accDelete');
    assert.ok(!sb.state.nurses.some(n => n.id === 'N3'), 'D2: N3 must be removed');
    const detailHtml = sb.accDetailHTML(sb.accSel);
    assert.ok(detailHtml.includes('เลือกรายชื่อ'), 'D2: empty detail panel should show เลือกรายชื่อ');
    assert.ok(!detailHtml.includes('ยกเลิกบัญชี') && !detailHtml.includes('ลบรายชื่อ'), 'D2: detail panel must have NO danger buttons');
    assert.ok(!dom.accPage.innerHTML.includes('ยกเลิกบัญชี') && !dom.accPage.innerHTML.includes('ลบรายชื่อ'), 'D2: rendered accPage must have NO danger buttons');
    assert.ok(logs.scrolledToList >= 1, 'D2: mobile should scroll back to list');
    console.log('PASS D2: accDelete leaves accSel=null, empty detail panel, no danger buttons, mobile scrolls to list');
  }

  // ── D3: disableNurseCred / accRevoke สำเร็จ → accSel ไม่ถูกเปลี่ยนไปเป็นคนอื่น ──
  {
    const { sb, logs } = makeSandbox({
      mobile: true,
      swalActions: [{ input: 'testuser' }],
    });
    sb.renderAccountsPage('admin', 'accPage');
    sb.accSel = 'N3';
    await sb.accRevoke('N3');
    assert.strictEqual(sb.accSel, null, 'D3: accRevoke must clear accSel to null (not switch to N1)');
    assert.notStrictEqual(sb.accSel, 'N1', 'D3: accSel must NOT jump to head nurse N1');
    assert.strictEqual(logs.revokeCalls.length, 1);

    // Also test direct disableNurseCred
    const env2 = makeSandbox({ swalActions: [{ input: 'somying' }] });
    env2.sb.renderAccountsPage('admin', 'accPage');
    env2.sb.accSel = 'N4';
    await env2.sb.disableNurseCred('N4');
    env2.sb.renderAccountsPage();
    assert.strictEqual(env2.sb.accSel, null, 'D3: direct disableNurseCred must not switch accSel to another person');
    console.log('PASS D3: accRevoke and disableNurseCred never jump accSel to another person');
  }

  // ── D4: ยกเลิกบัญชี: พิมพ์ "ยกเลิกบัญชี" → ถูกปฏิเสธ ──
  {
    const { sb, logs } = makeSandbox({
      swalActions: [{ input: 'ยกเลิกบัญชี' }],
    });
    await sb.disableNurseCred('N3');
    assert.strictEqual(logs.revokeCalls.length, 0, 'D4: generic word must NOT call revoke');
    assert.ok(logs.swalCalls[0]._validationError, 'D4: validator must reject generic word "ยกเลิกบัญชี"');
    console.log('PASS D4: revoking account rejects generic word "ยกเลิกบัญชี"');
  }

  // ── D5: ยกเลิกบัญชี: พิมพ์ชื่อผู้ใช้ของคนอื่น → ถูกปฏิเสธ ──
  {
    const { sb, logs } = makeSandbox({
      swalActions: [{ input: 'Suphaksorn' }], // N1's username while targeting N3
    });
    await sb.disableNurseCred('N3');
    assert.strictEqual(logs.revokeCalls.length, 0, 'D5: another person username must NOT pass');
    assert.ok(logs.swalCalls[0]._validationError, 'D5: validator must reject wrong username');
    console.log('PASS D5: revoking account rejects another user\'s username');
  }

  // ── D6: ยกเลิกบัญชี: พิมพ์ชื่อผู้ใช้ถูก (ตัวพิมพ์ต่างกัน) → ผ่าน ──
  {
    const { sb, logs } = makeSandbox({
      swalActions: [{ input: 'TeStUsEr' }], // N3 username is 'testuser'
    });
    const ok = await sb.disableNurseCred('N3');
    assert.strictEqual(ok, true, 'D6: case-insensitive matching username must pass');
    assert.strictEqual(logs.revokeCalls.length, 1);
    assert.strictEqual(logs.revokeCalls[0], 'N3');
    console.log('PASS D6: revoking account accepts target username case-insensitively');
  }

  // ── D7: ลบรายชื่อ: พิมพ์รหัส จนท. ถูก / ผิด → ผ่าน / ปฏิเสธ (+ fallback ไม่มีรหัส) ──
  {
    // Wrong staffCode & old generic "ลบ" -> rejected
    const bad1 = makeSandbox({ swalActions: [{ input: 'ลบ' }] });
    await bad1.sb.deleteNurse('N3');
    assert.strictEqual(bad1.logs.revokeCalls.length, 0, 'D7: generic "ลบ" must be rejected');
    assert.ok(bad1.logs.swalCalls[0]._validationError, 'D7: validator must reject "ลบ"');

    const bad2 = makeSandbox({ swalActions: [{ input: '9999' }] });
    await bad2.sb.deleteNurse('N3');
    assert.strictEqual(bad2.logs.revokeCalls.length, 0, 'D7: wrong staffCode must be rejected');
    assert.ok(bad2.logs.swalCalls[0]._validationError, 'D7: validator must reject wrong staffCode');

    // Correct staffCode -> passes
    const good = makeSandbox({ swalActions: [{ input: '0905' }] });
    const ok = await good.sb.deleteNurse('N3');
    assert.strictEqual(ok, true, 'D7: correct staffCode must pass');
    assert.ok(!good.sb.state.nurses.some(n => n.id === 'N3'), 'D7: N3 deleted');

    // No staffCode -> falls back to username ('somying')
    const noCode = makeSandbox({ swalActions: [{ input: 'SOMYING' }] });
    const ok2 = await noCode.sb.deleteNurse('N4');
    assert.strictEqual(ok2, true, 'D7: fallback to username when no staffCode must pass');

    // Neither staffCode nor account -> falls back to 'ลบรายชื่อ'
    const neither = makeSandbox({
      nurses: [{ id: 'N5', name: 'นายไม่มีอะไรเลย', staffCode: '', position: 'พยาบาลวิชาชีพ', order: 5, active: true }],
      authUsers: [],
      swalActions: [{ input: 'ลบรายชื่อ' }],
    });
    const ok3 = await neither.sb.deleteNurse('N5');
    assert.strictEqual(ok3, true, 'D7: fallback to "ลบรายชื่อ" when no staffCode and no account must pass');
    console.log('PASS D7: deleteNurse checks staffCode (pass/reject) and fallbacks correctly');
  }

  // ── D8: เป้าหมาย head และ deputy → มีกล่องยืนยันชั้นที่ 2 · กดยกเลิกชั้น 2 → ไม่เรียก Edge Function / ไม่ลบ ──
  {
    // head -> revoke cancelled at tier 2
    const h = makeSandbox({
      swalActions: [{ input: 'suphaksorn' }, { cancel: true }],
    });
    const rH = await h.sb.disableNurseCred('N1');
    assert.strictEqual(rH, false, 'D8: head cancelled at tier 2 must return false');
    assert.strictEqual(h.logs.swalCalls.length, 2, 'D8: head must trigger 2 confirmation modals');
    assert.ok(h.logs.swalCalls[1].title.includes('หัวหน้าหอ/รองหัวหน้าหอ'), 'D8: tier-2 title must mention หัวหน้าหอ/รองหัวหน้าหอ');
    assert.ok(h.logs.swalCalls[1].html.includes('สร้างบัญชีใหม่') && h.logs.swalCalls[1].html.includes('ลายเซ็น'), 'D8: tier-2 must state impact');
    assert.strictEqual(h.logs.revokeCalls.length, 0, 'D8: cancelling tier-2 must NOT call revoke');

    // deputy -> delete cancelled at tier 2
    const d = makeSandbox({
      swalActions: [{ input: '0002' }, { cancel: true }],
    });
    const rD = await d.sb.deleteNurse('N2');
    assert.strictEqual(rD, false, 'D8: deputy cancelled at tier 2 must return false');
    assert.strictEqual(d.logs.swalCalls.length, 2, 'D8: deputy must trigger 2 confirmation modals');
    assert.strictEqual(d.logs.revokeCalls.length, 0, 'D8: cancelling tier-2 must NOT call revoke');
    assert.ok(d.sb.state.nurses.some(n => n.id === 'N2'), 'D8: deputy must NOT be deleted when tier-2 cancelled');
    console.log('PASS D8: head and deputy require tier-2 red confirmation; cancelling aborts revoke/delete');
  }

  // ── D9: เป้าหมาย nurse → ไม่มีกล่องชั้นที่ 2 ──
  {
    const nRev = makeSandbox({ swalActions: [{ input: 'testuser' }] });
    const ok1 = await nRev.sb.disableNurseCred('N3');
    assert.strictEqual(ok1, true);
    assert.strictEqual(nRev.logs.swalCalls.length, 1, 'D9: nurse revoke must only show 1 modal (no tier-2)');

    const nDel = makeSandbox({ swalActions: [{ input: '0905' }] });
    const ok2 = await nDel.sb.deleteNurse('N3');
    assert.strictEqual(ok2, true);
    assert.strictEqual(nDel.logs.swalCalls.length, 1, 'D9: nurse delete must only show 1 modal (no tier-2)');
    console.log('PASS D9: nurse target skips tier-2 modal');
  }

  // ── D10: HTML ของโซนอันตราย → ไม่มี attribute open · summary มีชื่อเป้าหมาย ──
  {
    const { sb } = makeSandbox();
    const detail = sb.accDetailHTML('N1');
    const m = detail.match(/<details[^>]*class="[^"]*acc-dz[^"]*"[^>]*>([\s\S]*?)<\/details>/);
    assert.ok(m, 'D10: acc-dz details element must exist');
    const openTag = detail.match(/<details[^>]*class="[^"]*acc-dz[^"]*"[^>]*>/)[0];
    assert.ok(!/\bopen\b/i.test(openTag), 'D10: details must NOT have open attribute');
    const sum = m[1].match(/<summary>([\s\S]*?)<\/summary>/)[1];
    assert.ok(sum.includes('นางสาวสุภัคสร หัวหน้าหอ') && sum.includes('Suphaksorn'), 'D10: summary must include target name and username');
    console.log('PASS D10: danger zone is collapsed (no open) and summary names target');
  }

  // ── D11: ชื่อพยาบาลมี <img src=x onerror=alert(1)> → HTML ในกล่องยืนยันถูก escape ──
  {
    const xssName = 'นายแฮก<img src=x onerror=alert(1)>';
    const { sb, logs } = makeSandbox({
      nurses: [{ id: 'NX', name: xssName, staffCode: '8888', position: '<b>พยาบาล</b>', order: 1, active: true }],
      authUsers: [{ id: 'ux', username: 'xssuser', role: 'nurse', nurseId: 'NX', displayName: xssName, active: true }],
      swalActions: [{ cancel: true }],
    });
    await sb.deleteNurse('NX');
    const modalHtml = logs.swalCalls[0].html;
    assert.ok(!modalHtml.includes('<img src=x onerror=alert(1)>'), 'D11: raw <img> XSS payload must NOT appear in modal HTML');
    assert.ok(modalHtml.includes('&lt;img src=x onerror=alert(1)&gt;'), 'D11: XSS payload must be HTML-escaped');
    const detail = sb.accDetailHTML('NX');
    assert.ok(!detail.includes('<img src=x onerror=alert(1)>'), 'D11: raw <img> must NOT appear in accDetailHTML');
    console.log('PASS D11: XSS payload in nurse name/position is properly escaped via mEsc');
  }

  // ── D12: toast หลังลบ/ยกเลิก → มีชื่อ-นามสกุลและชื่อผู้ใช้ ──
  {
    const rev = makeSandbox({ swalActions: [{ input: 'testuser' }] });
    await rev.sb.disableNurseCred('N3');
    assert.strictEqual(rev.logs.success.length, 1);
    assert.ok(rev.logs.success[0].m.includes('นายทดสอบ บัญชี') && rev.logs.success[0].m.includes('testuser'), 'D12: revoke toast must include full name and username');

    const del = makeSandbox({ swalActions: [{ input: '0905' }] });
    await del.sb.deleteNurse('N3');
    assert.strictEqual(del.logs.success.length, 1);
    assert.ok(del.logs.success[0].m.includes('นายทดสอบ บัญชี') && del.logs.success[0].m.includes('testuser'), 'D12: delete toast must include full name and username');
    console.log('PASS D12: success toasts after revoke and delete include full name and username');
  }

  console.log('\nALL 12 ROUND .883 DANGER GUARD TESTS PASSED');
})().catch(err => {
  console.error('FAIL:', err);
  process.exit(1);
});
