// ============================================================================
// Supabase Edge Function: kpi-drive-relay (v1.0 — .926)
// ============================================================================
// ให้เครื่องของพยาบาลผู้รับผิดชอบเอกสาร KPI อัปเดตไฟล์ในโฟลเดอร์ "FILE KPI <ปีงบ>" บน Drive ของหัวหน้าได้ทันที
// รหัสเชื่อมต่อ Drive อ่านจากฐานข้อมูลที่ฝั่งเซิร์ฟเวอร์เท่านั้น ไม่ส่งไปเครื่องผู้ใช้ และไม่อยู่ในคำตอบหรือข้อความผิดพลาด
// ความปลอดภัย (Verify JWT = ปิด · ตรวจเอง):
//   1. เฉพาะ Origin ของโปรแกรม  2. บัญชี active ในหอนั้น และมีชื่อเป็นผู้รับผิดชอบเอกสาร (kpi_doc_owners) นั้นจริง
//   3. เก็บไฟล์อย่างเดียว เฉพาะโฟลเดอร์ FILE KPI ปีงบนี้/ปีก่อน เฉพาะ .xlsx .docx .pdf ที่เนื้อหาตรงนามสกุล ไม่เกิน 8 MB
//   4. ห้ามทับไฟล์ของเอกสารอื่น และห้ามใช้ชื่อแบบฉบับอนุมัติ  5. ไม่เกิน 150 ครั้ง/10 นาที/คน  6. ทุกครั้งบันทึกใน doc_audit_log
// ============================================================================

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const TYPES: Record<string, [string, string]> = {
  pdf: ["application/pdf", "JVBER"],
  xlsx: ["application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", "UEsDB"],
  docx: ["application/vnd.openxmlformats-officedocument.wordprocessingml.document", "UEsDB"],
};
const MAX_B64 = Math.ceil((8 * 1024 * 1024 * 4) / 3) + 4;

// deno-lint-ignore no-explicit-any
export function createHandler(deps?: { createClient?: any; getEnv?: (k: string) => string | undefined; fetch?: any; now?: () => number }) {
  const mkClient = deps?.createClient || createClient;
  const getEnv = deps?.getEnv || ((k: string) => Deno.env.get(k));
  const doFetch = deps?.fetch || fetch;
  const now = deps?.now || (() => Date.now());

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
      if (Number(req.headers.get("Content-Length") || 0) > MAX_B64 + 4096) return json({ error: "file_too_large" }, 413);

      const db = mkClient(getEnv("SUPABASE_URL"), getEnv("SUPABASE_SERVICE_ROLE_KEY"), { auth: { persistSession: false, autoRefreshToken: false } });
      const { data: auth, error: aErr } = await db.auth.getUser(jwt);
      const uid = auth?.user?.id;
      if (aErr || !uid) return json({ error: "invalid_session" }, 401);
      const { data: me, error: mErr } = await db.from("app_users").select("org_owner_id, nurse_id, display_name, active").eq("id", uid).maybeSingle();
      if (mErr) return json({ error: "lookup_failed" }, 500);
      if (!me || me.active !== true || !me.org_owner_id || !me.nurse_id) return json({ error: "forbidden" }, 403);
      const org = String(me.org_owner_id);

      const b = await req.json().catch(() => null);
      if (!b || typeof b !== "object") return json({ error: "invalid_request" }, 400);
      const pk = String(b.permKey || "");
      const cat = String(b.category || "");
      const fn = String(b.filename || "").normalize("NFC");
      const note = String(b.note || "");
      const data = String(b.dataBase64 || "");
      const ext = (/\.([a-z]+)$/.exec(fn) || [])[1] || "";
      const th = new Date(now() + 7 * 3600e3);
      const fy = th.getUTCFullYear() + 543 + (th.getUTCMonth() >= 9 ? 1 : 0);
      if (!/^[a-zA-Z0-9_]{1,40}$/.test(pk) || (cat !== `FILE KPI ${fy}` && cat !== `FILE KPI ${fy - 1}`)) return json({ error: "invalid_request" }, 400);
      // deno-lint-ignore no-control-regex
      if (!TYPES[ext] || fn.length > 140 || fn !== fn.trim() || /[\\/:*?"<>|\u0000-\u001f]/.test(fn) || /_อนุมัติ v\d+ | \(แก้มือ /.test(fn)) return json({ error: "invalid_filename" }, 400);
      if (!/^ซิงก์ [a-z0-9]{4,24}$/.test(note)) return json({ error: "invalid_request" }, 400);
      if (data.length > MAX_B64) return json({ error: "file_too_large" }, 413);
      if (!data.startsWith(TYPES[ext][1]) || !/^[A-Za-z0-9+/]+={0,2}$/.test(data)) return json({ error: "invalid_file" }, 400);

      const { data: own, error: oErr } = await db.from("kpi_doc_owners").select("perm_key").eq("org_owner_id", org).eq("perm_key", pk).eq("nurse_id", String(me.nurse_id)).maybeSingle();
      if (oErr) return json({ error: "lookup_failed" }, 500);
      if (!own) return json({ error: "forbidden_doc_owner_only" }, 403);

      const { data: same, error: fErr } = await db.from("ward_files").select("perm_key").eq("org_owner_id", org).eq("category", cat).eq("filename", fn).is("deleted_at", null);
      if (fErr) return json({ error: "lookup_failed" }, 500);
      // deno-lint-ignore no-explicit-any
      if ((same || []).some((x: any) => String(x.perm_key || "") !== pk.toLowerCase())) return json({ error: "file_of_other_document" }, 403);

      const { count, error: cErr } = await db.from("doc_audit_log").select("id", { count: "exact", head: true }).eq("actor_uid", uid).eq("action", "relay_upload").gte("created_at", new Date(now() - 600e3).toISOString());
      if (cErr) return json({ error: "lookup_failed" }, 500);
      if ((count || 0) >= 150) return json({ error: "too_many_requests" }, 429);

      const { data: row, error: gErr } = await db.from("nurse_schedule_data").select("g:data->orgInfo->gdrive, w:data->orgInfo->>ward").eq("user_id", org).maybeSingle();
      if (gErr) return json({ error: "lookup_failed" }, 500);
      const g = row?.g || {};
      const url = String(g.url || "").trim();
      const token = String(g.token || "").trim();
      if (!/^https:\/\/script\.google\.com\/macros\/s\/[A-Za-z0-9_-]+\/exec$/.test(url) || token.length < 32) return json({ error: "drive_not_linked" }, 409);

      let ok = false, out: Record<string, unknown> | null = null, why = "";
      try {
        const r = await doFetch(url, {
          method: "POST", redirect: "follow", headers: { "Content-Type": "text/plain;charset=utf-8" }, signal: AbortSignal.timeout(90000),
          body: JSON.stringify({ action: "upload", token, email: String(g.email || "").trim(), by: String(me.display_name || ""), ward: String(row?.w || ""), filename: fn, mimeType: TYPES[ext][0], category: cat, periodYm: null, note, permKey: pk.toLowerCase(), dataBase64: data }),
        });
        const j = r.ok ? await r.json().catch(() => null) : null;
        ok = !!(j && j.ok === true && j.fileId);
        if (ok) out = { ok: true, fileId: j.fileId, name: j.name, url: j.url, folderUrl: j.folderUrl, supabaseSynced: j.supabaseSynced === true };
        else why = r.ok ? (/กำลังซิงก์/.test(String(j?.error || "")) ? "drive_busy" : "drive_rejected") : "drive_http_" + r.status;
      } catch (_) { why = "drive_unreachable"; }
      await db.from("doc_audit_log").insert({ org_owner_id: org, actor_uid: uid, actor_name: String(me.display_name || "").slice(0, 80), action: "relay_upload", category: cat, filename: fn, ok, detail: ok ? pk : pk + " " + why });
      return ok ? json(out) : json({ error: why }, why === "drive_busy" ? 503 : 502);
    } catch (_) {
      return json({ error: "internal_error" }, 500);
    }
  };
}

if (typeof Deno !== "undefined" && typeof Deno.serve === "function") {
  Deno.serve(createHandler());
}
