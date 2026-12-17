#!/usr/bin/env node
'use strict';
// XSS static gate (WO-2 · Reviewer). Usage: node tests/xss_gate.js <index.html> <allowlist.json>
// R1: in every HTML-building template literal / '+' concatenation (has a "<tag" literal part),
//     an interpolated value that reads a TAINTED field must be wrapped directly by an ESCAPER call.
// R2: allowlist entries that no longer match any finding = FAIL (stale allowlist).
// Output: XSS_FAIL <fn> L<line> <expr> ... then exit 1 | XSS_GATE OK checked=<n> allowlisted=<m>
const fs = require('fs'), acorn = require('acorn'), walk = require('acorn-walk');
const [htmlPath, allowPath] = process.argv.slice(2);
if (!htmlPath || !allowPath) { console.error('usage: xss_gate.js <html> <allowlist.json>'); process.exit(2); }
const TAINT = /\.(name|profileName|position|docPosition|note|notes|reason|why|req_pos|rcv_pos|req_name|rcv_name|pt_name|hn|an|dx|diag|remark|comment|filename|file_name|display_name|displayName|username|hospital|ward|title|label|text|desc|detail|nick|email|staffCode|wxAmp|wxTam|wxProv|message)\b/;
const ESC = new Set(['mEsc', 'escHtml', 'esc', 'docEsc', 'q', 'xe']);
const BOOL_METHODS = new Set(['test', 'includes', 'startsWith', 'endsWith', 'has', 'some', 'every', 'indexOf', 'findIndex', 'localeCompare']);
const html = fs.readFileSync(htmlPath, 'utf8');
const allow = JSON.parse(fs.readFileSync(allowPath, 'utf8'));
if (!Array.isArray(allow)) { console.error('XSS_FAIL allowlist-not-array'); process.exit(1); }
for (const a of allow) {
  if (!a || typeof a.fn !== 'string' || typeof a.expr !== 'string' || typeof a.reason !== 'string' || a.reason.trim().length < 10) {
    console.error('XSS_FAIL allowlist-entry-invalid ' + JSON.stringify(a)); process.exit(1);
  }
}
const re = /<script(?![^>]*\bsrc=)[^>]*>([\s\S]*?)<\/script>/gi;
const findings = []; let checked = 0, m;
const norm = s => s.replace(/\s+/g, ' ').trim();
const isEscCall = e => e.type === 'CallExpression' && ESC.has(e.callee.type === 'Identifier' ? e.callee.name : '');
const hasTag = s => /<[a-zA-Z\/!]/.test(s);
// tainted(e): a TAINT member read that is NOT inside an escaper call and NOT inside a nested tag-template (checked on its own)
function tainted(n) {
  if (!n || typeof n.type !== 'string') return false;
  if (isEscCall(n)) return false;
  if (n.type === 'TemplateLiteral' && hasTag(n.quasis.map(q => q.value.raw).join(''))) return false;
  if (n.type === 'MemberExpression' && !n.computed && n.property && TAINT.test('.' + n.property.name)) return true;
  // value-flow only: guards / comparisons / boolean predicates never reach the HTML
  if (n.type === 'ConditionalExpression') return tainted(n.consequent) || tainted(n.alternate);
  if (n.type === 'LogicalExpression') return n.operator === '&&' ? tainted(n.right) : (tainted(n.left) || tainted(n.right));
  if (n.type === 'BinaryExpression' && n.operator !== '+') return false;
  if (n.type === 'UnaryExpression') return false;
  if (n.type === 'CallExpression' && n.callee.type === 'MemberExpression' && !n.callee.computed &&
      BOOL_METHODS.has(n.callee.property.name)) return false;
  for (const k of Object.keys(n)) {
    if (k === 'loc' || k === 'start' || k === 'end') continue;
    const v = n[k];
    if (Array.isArray(v)) { for (const c of v) if (c && typeof c.type === 'string' && tainted(c)) return true; }
    else if (v && typeof v.type === 'string' && tainted(v)) return true;
  }
  return false;
}
while ((m = re.exec(html))) {
  const src = m[1], line0 = html.slice(0, m.index + m[0].indexOf(src)).split('\n').length;
  let ast; try { ast = acorn.parse(src, { ecmaVersion: 'latest', locations: true }); } catch (e) { console.error('XSS_FAIL parse ' + e.message); process.exit(1); }
  const fnOf = anc => { for (let i = anc.length - 1; i >= 0; i--) { const a = anc[i];
    if (a.type === 'FunctionDeclaration' && a.id) return a.id.name;
    if (a.type === 'VariableDeclarator' && a.id && a.id.name && a.init && /Function/.test(a.init.type)) return a.id.name;
    if (a.type === 'Property' && a.key && (a.key.name || a.key.value) && a.value && /Function/.test(a.value.type)) return String(a.key.name || a.key.value);
  } return '(top)'; };
  const check = (e, anc) => {
    if (!e || e.type === 'TemplateLiteral' || e.type === 'Literal') return;
    checked++;
    if (tainted(e)) findings.push({ fn: fnOf(anc), line: line0 + e.loc.start.line - 1, expr: norm(src.slice(e.start, e.end)) });
  };
  walk.ancestor(ast, {
    TemplateLiteral(n, _s, anc) { if (hasTag(n.quasis.map(q => q.value.raw).join(''))) n.expressions.forEach(e => check(e, anc)); },
    BinaryExpression(n, _s, anc) {
      if (n.operator !== '+') return;
      const ops = []; (function flat(x) { if (x.type === 'BinaryExpression' && x.operator === '+') { flat(x.left); flat(x.right); } else ops.push(x); })(n);
      if (anc.some(a => a !== n && a.type === 'BinaryExpression' && a.operator === '+' && a.start <= n.start && a.end >= n.end && a !== n)) return;
      if (ops.some(o => o.type === 'Literal' && typeof o.value === 'string' && hasTag(o.value))) ops.forEach(o => check(o, anc));
    }
  });
}
const used = new Set(), fails = [];
for (const f of findings) {
  const i = allow.findIndex(a => a.fn === f.fn && norm(a.expr) === f.expr);
  if (i >= 0) used.add(i); else fails.push(f);
}
allow.forEach((a, i) => { if (!used.has(i)) fails.push({ fn: a.fn, line: 0, expr: 'STALE_ALLOWLIST ' + norm(a.expr) }); });
if (fails.length) { for (const f of fails) console.log(`XSS_FAIL ${f.fn} L${f.line} ${f.expr}`); console.log(`XSS_GATE FAIL count=${fails.length}`); process.exit(1); }
console.log(`XSS_GATE OK checked=${checked} allowlisted=${used.size}`);
