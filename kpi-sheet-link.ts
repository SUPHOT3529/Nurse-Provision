// ============================================================================
// Supabase Edge Function: kpi-sheet-link (v1.0 — .930)
// ============================================================================
// ลงยอด KPI ของหอในชีตส่วนกลางโดยตรงผ่าน Google Sheets API (ไม่ผ่าน Apps Script) · ส่งเฉพาะตัวเลข ไม่มีชื่อ/HN/AN
// กุญแจ Google (Service Account) อยู่ใน Secret ชื่อ GOOGLE_SA_JSON ฝั่งเซิร์ฟเวอร์เท่านั้น · ยังไม่ตั้ง = ตอบ not_configured โปรแกรมใช้วิธีคัดลอกตามเดิม
// ความปลอดภัย (Verify JWT = ปิด · ตรวจเอง):
//   1. เฉพาะ Origin ของโปรแกรม  2. ผู้รับผิดชอบเอกสารนั้น (ไม่มีผู้รับผิดชอบ = หัวหน้าหอ/แอดมิน)  3. เอกสารงวดนั้นต้องอนุมัติแล้วและข้อมูลไม่เปลี่ยน
//   4. เขียนเฉพาะ MED Error · Falling · Re-admit · HAPI เฉพาะช่องของหอตัวเอง หาตำแหน่งจากชื่อหอ/เดือน/หัวข้อในชีต ไม่ตรง = ไม่เขียน
//   5. ไม่ทับสูตร · ช่องที่มีเลขอื่นอยู่ต้องยืนยันรายช่อง · ชีตถูกแก้ระหว่างนั้น = หยุด  6. อ่านกลับยืนยันทุกช่อง · บันทึกใน doc_audit_log
// ============================================================================

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const M_FULL = ["มกราคม", "กุมภาพันธ์", "มีนาคม", "เมษายน", "พฤษภาคม", "มิถุนายน", "กรกฎาคม", "สิงหาคม", "กันยายน", "ตุลาคม", "พฤศจิกายน", "ธันวาคม"];
const M_TAB = ["มค", "กพ", "มีค", "เมย", "พค", "มิย", "กค", "สค", "กย", "ตค", "พย", "ธค"];
// ชีตที่ให้หอลงยอดของตัวเอง (ชีตยอดรวมทั้งโรงพยาบาลไม่อยู่ในรายการนี้โดยตั้งใจ)
const SHEETS: Record<string, { perm: string; id: string; rows?: Record<string, RegExp> }> = {
  med: { perm: "no", id: "1-TZRFVrI17al19igKHLOOyJpmLEboXZsH6zYWrEkhvY", rows: { med: /MED\s*error/i, days: /^วันนอนรวม/ } },
  fall: { perm: "no", id: "1qrQqt4C4dNz-gvl4RJvi99t-Vo6kdYFpTrqmmS4JUlM", rows: { fall: /^จำนวน.*C\s*-\s*F/, fallGI: /^จำนวน.*G\s*-\s*I/, fallDays: /^จำนวนวันนอน/, fallCatch: /ดักจับ/ } },
  readm: { perm: "no", id: "1WQceoIqH3rmzcehDUj9NThSNtjjyXhBxfremnkkTTbo", rows: { readm: /กลับเข้ารักษา.*28/, prevDc: /จำหน่ายเดือนก่อนหน้า/ } },
  pi: { perm: "pi", id: "160R3i-JfoRFHfOvy_sBy7cvvU-hBi-jo2ThYNZCWGZo" },
};
const PI_COLS: [string, RegExp][] = [["el", /คัดเข้า/], ["rk", /ผู้ป่วยที่มีความเสี่ยง/], ["rd", /วันนอน/], ["s1", /^1$/], ["s2", /^2$/], ["s3", /^3$/], ["s4", /^4$/], ["su", /^un.*geable$/i], ["sd", /^DTPI$/i], ["sm", /^MMPI$/i]];

const wardKey = (s: unknown) => String(s ?? "").normalize("NFC").replace(/หอผู้ป่วย|แผนก|ตึก|หน่วยงาน|\s+/g, "");
const colA = (i: number) => (i >= 26 ? String.fromCharCode(64 + Math.floor(i / 26)) : "") + String.fromCharCode(65 + (i % 26));
const b64u = (b: Uint8Array) => btoa(String.fromCharCode(...b)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
class Stop extends Error {
  code: string;
  status: number;
  constructor(code: string, status: number) { super(code); this.code = code; this.status = status; }
}

type Cell = { key: string; a1: string; cur: string | number; next: number | null; state: string };

// deno-lint-ignore no-explicit-any
export function createHandler(deps?: { createClient?: any; getEnv?: (k: string) => string | undefined; fetch?: any; now?: () => number }) {
  const mkClient = deps?.createClient || createClient;
  const getEnv = deps?.getEnv || ((k: string) => Deno.env.get(k));
  const doFetch = deps?.fetch || fetch;
  const now = deps?.now || (() => Date.now());
  let tok = { v: "", exp: 0 };

  // deno-lint-ignore no-explicit-any
  const sa = (): any => {
    try { const j = JSON.parse(getEnv("GOOGLE_SA_JSON") || ""); return j && j.client_email && j.private_key ? j : null; } catch (_) { return null; }
  };
  // deno-lint-ignore no-explicit-any
  const token = async (k: any): Promise<string> => {
    if (tok.v && tok.exp > now() + 60000) return tok.v;
    const t = Math.floor(now() / 1000), enc = new TextEncoder();
    const head = b64u(enc.encode(JSON.stringify({ alg: "RS256", typ: "JWT" }))) + "." +
      b64u(enc.encode(JSON.stringify({ iss: k.client_email, scope: "https://www.googleapis.com/auth/spreadsheets", aud: "https://oauth2.googleapis.com/token", iat: t, exp: t + 3600 })));
    const der = Uint8Array.from(atob(String(k.private_key).replace(/-----[^-]+-----|\s+/g, "")), (c) => c.charCodeAt(0));
    const key = await crypto.subtle.importKey("pkcs8", der, { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"]);
    const sig = new Uint8Array(await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, enc.encode(head)));
    const r = await doFetch("https://oauth2.googleapis.com/token", {
      method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" }, signal: AbortSignal.timeout(10000),
      body: "grant_type=" + encodeURIComponent("urn:ietf:params:oauth:grant-type:jwt-bearer") + "&assertion=" + head + "." + b64u(sig),
    });
    const j = r.ok ? await r.json().catch(() => null) : null;
    if (!j?.access_token) throw new Stop("google_auth_failed", 502);
    tok = { v: String(j.access_token), exp: now() + (Number(j.expires_in) || 3600) * 1000 };
    return tok.v;
  };
  // deno-lint-ignore no-explicit-any
  const google = async (t: string, path: string, init?: any) => {
    // deno-lint-ignore no-explicit-any
    let r: any;
    try { r = await doFetch("https://sheets.googleapis.com/v4/spreadsheets/" + path, { ...init, headers: { Authorization: "Bearer " + t, "Content-Type": "application/json" }, signal: AbortSignal.timeout(15000) }); }
    catch (_) { throw new Stop("google_unreachable", 502); }
    if (r.status === 400) throw new Stop("tab_not_found", 409);
    if (r.status === 401 || r.status === 403 || r.status === 404) throw new Stop("sheet_no_access", 409);
    if (r.status === 429) throw new Stop("google_busy", 503);
    if (!r.ok) throw new Stop("google_error", 502);
    return await r.json();
  };

  // อ่านชีต → หาช่องของหอ/เดือนนั้น → เทียบค่าปัจจุบันกับค่าที่จะลง
  // deno-lint-ignore no-explicit-any
  const locate = async (t: string, k: string, id: string, ward: string, y: number, m: number, vals: any) => {
    const tab = k === "pi" ? wardKey(ward) : M_TAB[m - 1] + String(y).slice(-2), mon = `${M_FULL[m - 1]} ${y}`;
    const rg = encodeURIComponent(`'${tab}'!A1:Z24`);
    const [F, X] = await Promise.all(["FORMATTED_VALUE", "FORMULA"].map((o) => google(t, `${id}/values/${rg}?valueRenderOption=${o}`)));
    const G: string[][] = (F.values || []).map((r: unknown[]) => r.map((c) => String(c ?? "").normalize("NFC").trim()));
    const at = (r: number, c: number) => { const v = X.values?.[r]?.[c]; return v === undefined || v === null ? "" : v as string | number; };
    const pos: [string, number, number][] = [];
    let warn = "";
    const only = (L: number[]) => { if (L.length !== 1) throw new Stop("layout_changed", 409); return L[0]; };
    if (k === "pi") {
      const fy = m >= 10 ? y + 1 : y;
      if (!G.slice(0, 4).some((r) => r.some((c) => wardKey(c).includes(wardKey(ward)) && c.includes(String(fy))))) throw new Stop("layout_changed", 409);
      const row = only(G.flatMap((r, i) => (r[1] === mon ? [i] : [])));
      PI_COLS.forEach(([key, re], i) => { const c = 2 + i; if (!G.slice(3, 6).some((r) => re.test(r[c] || ""))) throw new Stop("layout_changed", 409); pos.push([key, row, c]); });
    } else {
      if (!G.slice(0, 4).some((r) => r.some((c) => c.includes("ปีงบประมาณ " + (m >= 10 ? y + 1 : y))))) throw new Stop("layout_changed", 409);
      const lb = G.slice(0, 4).flat().map((c) => (/([ก-๙]+)\s*(25\d\d)$/.exec(c.replace(/^เดือน\s*/, "")) || [])).find((x) => M_FULL.includes(x[1]));
      if (lb && `${lb[1]} ${lb[2]}` !== mon) warn = `${lb[1]} ${lb[2]}`;   // ส่วนกลางลืมแก้หัวตาราง: ยึดชื่อแท็บ แล้วแจ้งให้ผู้ส่งเห็น
      const h = only(G.slice(0, 7).flatMap((r, i) => (r.some((c) => wardKey(c) === wardKey(ward)) ? [i] : [])));
      const col = only(G[h].flatMap((c, i) => (wardKey(c) === wardKey(ward) ? [i] : [])));
      Object.entries(SHEETS[k].rows!).forEach(([key, re]) => pos.push([key, only(G.flatMap((r, i) => (i > h && (re.test(r[0] || "") || re.test(r[1] || "")) ? [i] : []))), col]));
    }
    const cells: Cell[] = pos.map(([key, r, c]) => {
      const cur = at(r, c), v = vals?.[key], next = v === null || v === undefined || v === "" ? null : Number(v);
      const state = typeof cur === "string" && cur.startsWith("=") ? "formula" : next === null ? "missing" : cur === "" ? "empty" : String(cur).trim() !== "" && Number(String(cur).replace(/,/g, "")) === next ? "same" : "diff";
      return { key, a1: colA(c) + (r + 1), cur: state === "formula" ? "=" : cur, next, state };
    });
    return { k, tab, cells, warn };
  };

  return async (req: Request): Promise<Response> => {
    const ALLOWED_ORIGIN = (getEnv("ALLOWED_ORIGIN") || "https://suphot3529.github.io").trim();
    const cors = {
      "Access-Control-Allow-Origin": ALLOWED_ORIGIN,
      "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
      "Access-Control-Allow-Methods": "POST, OPTIONS",
      "Vary": "Origin",
    };
    const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });
    const origin = (req.headers.get("Origin") || "").trim();
    if (origin && origin !== ALLOWED_ORIGIN) return json({ error: "forbidden_origin" }, 403);
    if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
    if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);

    try {
      const jwt = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "").trim();
      if (!jwt) return json({ error: "missing_authorization" }, 401);
      const db = mkClient(getEnv("SUPABASE_URL"), getEnv("SUPABASE_SERVICE_ROLE_KEY"), { auth: { persistSession: false, autoRefreshToken: false } });
      const { data: auth, error: aErr } = await db.auth.getUser(jwt);
      const uid = auth?.user?.id;
      if (aErr || !uid) return json({ error: "invalid_session" }, 401);
      const { data: me, error: mErr } = await db.from("app_users").select("org_owner_id, nurse_id, role, display_name, active").eq("id", uid).maybeSingle();
      if (mErr) return json({ error: "lookup_failed" }, 500);
      if (!me || me.active !== true || !me.org_owner_id) return json({ error: "forbidden" }, 403);
      const org = String(me.org_owner_id);

      const raw = await req.text();
      if (raw.length > 8000) return json({ error: "invalid_request" }, 400);
      // deno-lint-ignore no-explicit-any
      let b: any = null;
      try { b = JSON.parse(raw); } catch (_) { /* ตรวจด้านล่าง */ }
      const act = String(b?.action || ""), pk = String(b?.permKey || ""), pm = /^(\d{4})-(\d{2})$/.exec(String(b?.periodKey || ""));
      const y = Number(pm?.[1]), m = Number(pm?.[2]);
      const want: string[] = Array.isArray(b?.sheets) ? [...new Set(b.sheets.map(String))] as string[] : [];
      if (!["preview", "write"].includes(act) || !["pi", "no"].includes(pk) || !pm || m < 1 || m > 12 || y < 2569 || y > 2600) return json({ error: "invalid_request" }, 400);
      if (!want.length || want.some((k) => SHEETS[k]?.perm !== pk)) return json({ error: "invalid_request" }, 400);
      const V = b.values || {};
      for (const k of want) for (const v of Object.values(V[k] || {})) if (!(v === null || v === "" || (typeof v === "number" && Number.isInteger(v) && v >= 0 && v <= 99999))) return json({ error: "invalid_value" }, 400);

      const { data: own, error: oErr } = await db.from("kpi_doc_owners").select("nurse_id").eq("org_owner_id", org).eq("perm_key", pk);
      if (oErr) return json({ error: "lookup_failed" }, 500);
      const O = (own || []) as { nurse_id: string }[];
      if (O.length ? !O.some((x) => me.nurse_id && x.nurse_id === me.nurse_id) : !["admin", "head"].includes(String(me.role))) return json({ error: "forbidden_doc_owner_only" }, 403);
      const { data: sub, error: sErr } = await db.from("kpi_doc_submissions").select("status, data_changed_after_approve").eq("org_owner_id", org).eq("perm_key", pk).eq("period_key", pm[0]).maybeSingle();
      if (sErr) return json({ error: "lookup_failed" }, 500);
      if (!sub || !["approved", "sent"].includes(String(sub.status))) return json({ error: "must_be_approved_before_send" }, 409);
      if (sub.data_changed_after_approve) return json({ error: "data_changed_resubmit" }, 409);

      const key = sa();
      if (!key) return json({ error: "not_configured" }, 409);
      const { data: org0, error: wErr } = await db.from("nurse_schedule_data").select("w:data->orgInfo->>ward").eq("user_id", org).maybeSingle();
      const { data: doc, error: dErr } = await db.from("kpi_doc_data").select("data").eq("org_owner_id", org).eq("perm_key", pk).maybeSingle();
      if (wErr || dErr) return json({ error: "lookup_failed" }, 500);
      const ward = String(org0?.w || "");
      if (!wardKey(ward)) return json({ error: "ward_name_missing" }, 409);
      const links = pk === "pi" ? { pi: doc?.data?.piSheetUrl } : (doc?.data?.noLinks || {});   // ลิงก์ที่หอตั้งเอง (เช่น ไฟล์ปีงบใหม่) มาก่อนค่าเริ่มต้น
      // deno-lint-ignore no-explicit-any
      const idOf = (k: string) => (/^https:\/\/docs\.google\.com\/spreadsheets\/d\/([A-Za-z0-9_-]{20,80})/.exec(String((links as any)[k] || "").trim()) || [])[1] || SHEETS[k].id;

      const t = await token(key);
      const out = await Promise.all(want.map(async (k) => {
        try { return await locate(t, k, idOf(k), ward, y, m, V[k]); }
        catch (e) { return { k, tab: "", cells: [] as Cell[], error: e instanceof Stop ? e.code : "google_error" }; }
      }));
      if (act === "preview") return json({ ok: true, sheets: out });

      const since = new Date(now() - 600e3).toISOString();
      const { count, error: cErr } = await db.from("doc_audit_log").select("id", { count: "exact", head: true }).eq("actor_uid", uid).eq("action", "sheet_write").gte("created_at", since);
      if (cErr) return json({ error: "lookup_failed" }, 500);
      if ((count || 0) >= 60) return json({ error: "too_many_requests" }, 429);
      // ตรวจให้ครบทุกชีตก่อนเขียนช่องแรก
      const ov = new Set(Array.isArray(b.overwrite) ? b.overwrite.map(String) : []);
      for (const s of out) {
        const er = "error" in s ? s.error : "";
        if (er) return json({ error: er, sheets: out }, 409);
        for (const c of s.cells) {
          if (c.state === "missing") return json({ error: "incomplete", sheets: out }, 409);
          if (c.state === "formula") return json({ error: "cell_has_formula", sheets: out }, 409);
          if (c.state !== "same" && String(b.expect?.[s.k]?.[c.key] ?? "\u0000") !== String(c.cur)) return json({ error: "sheet_changed", sheets: out }, 409);
          if (c.state === "diff" && !ov.has(s.k + "." + c.key)) return json({ error: "needs_confirm", sheets: out }, 409);
        }
      }
      const done: string[] = [];
      for (const s of out) {
        const L = s.cells.filter((c) => c.state !== "same");
        let ok = true, why = "";
        if (L.length) {
          try {
            const r = await google(t, `${idOf(s.k)}/values:batchUpdate`, { method: "POST", body: JSON.stringify({ valueInputOption: "RAW", includeValuesInResponse: true, responseValueRenderOption: "UNFORMATTED_VALUE", data: L.map((c) => ({ range: `'${s.tab}'!${c.a1}`, values: [[c.next]] })) }) });
            ok = L.every((c, i) => r?.responses?.[i]?.updatedData?.values?.[0]?.[0] === c.next);
            if (!ok) why = "verify_failed";
          } catch (e) { ok = false; why = e instanceof Stop ? e.code : "google_error"; }
        }
        await db.from("doc_audit_log").insert({ org_owner_id: org, actor_uid: uid, actor_name: String(me.display_name || "").slice(0, 80), action: "sheet_write", category: pm[0], filename: s.k, ok, detail: (why ? why + " · " : "") + (L.map((c) => `${c.a1}: ${c.cur === "" ? "ว่าง" : c.cur}→${c.next}`).join(", ") || "ตรงอยู่แล้ว") });
        if (!ok) return json({ error: why, done }, 502);
        done.push(s.k);
      }
      return json({ ok: true, done, sheets: out.map((s) => ({ ...s, cells: s.cells.map((c) => ({ ...c, cur: c.next, state: "same" })) })) });
    } catch (e) {
      if (e instanceof Stop) return json({ error: e.code }, e.status);
      return json({ error: "internal_error" }, 500);
    }
  };
}

if (typeof Deno !== "undefined" && typeof Deno.serve === "function") {
  Deno.serve(createHandler());
}
