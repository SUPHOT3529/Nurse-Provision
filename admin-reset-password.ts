// ============================================================================
// Supabase Edge Function: admin-reset-password  (v3.2 — สร้างบัญชี / ตั้งรหัสผ่านใหม่ / ยกเลิกบัญชี)
// ============================================================================
// ฟังก์ชันนี้รันบนเซิร์ฟเวอร์ของ Supabase ด้วยสิทธิ์ service_role (ห้ามฝัง key นี้ในหน้าเว็บเด็ดขาด)
// ใช้ทำ 2 อย่างที่ฝั่งหน้าเว็บ (anon key) ทำเองไม่ได้:
//   action = "create" : สร้างบัญชีผู้ใช้ใหม่ให้พยาบาล (ยืนยันอีเมลให้ทันที ไม่ขึ้นกับสวิตช์ Confirm email)
//                       และ "ซ่อมบัญชีค้าง" — กรณีเคยสมัครไว้แล้วแต่ขั้นตอนถัดไปล้มเหลว จนเจอ
//                       "User already registered" ตอนสร้างซ้ำ ฟังก์ชันจะตั้งรหัสผ่านใหม่และผูกเข้าองค์กรให้
//   action = "reset"  : ตั้งรหัสผ่านใหม่ให้บัญชีอื่นในองค์กรเดียวกัน (ค่าเริ่มต้นถ้าไม่ระบุ action)
//   action = "delete" : ยกเลิกบัญชีถาวร (ตอนลบพยาบาลออกจากระบบ) — ลบผู้ใช้ออกจาก Auth + โปรไฟล์ + สารบบชื่อผู้ใช้
//                       ชื่อผู้ใช้/รหัสผ่านเดิมจะใช้ไม่ได้อีก ต้องให้แอดมินสร้างบัญชีใหม่เท่านั้น
//
// วิธีติดตั้ง/อัปเดต (ผ่านหน้าเว็บ Supabase ไม่ต้องลงโปรแกรมเพิ่ม):
//   1. Supabase Dashboard → Edge Functions → admin-reset-password → แท็บ "Code"
//   2. ลบโค้ดเดิมทั้งหมด วางโค้ดไฟล์นี้แทน → กด "Deploy"
//   3. แท็บ "Settings" → ปิดสวิตช์ "Verify JWT with legacy secret" → Save changes
//      (โปรเจกต์นี้ใช้ key แบบใหม่ sb_publishable_... ถ้าเปิดสวิตช์นี้ไว้ Supabase อาจปฏิเสธคำขอ
//       ตั้งแต่หน้าประตูด้วย 401 ก่อนถึงโค้ด — ปิดได้อย่างปลอดภัย เพราะโค้ดด้านล่างตรวจสิทธิ์เองทุกครั้ง)
//
// ความปลอดภัย: ตรวจทุกครั้งว่า (1) ผู้เรียกล็อกอินจริง (2) มีบทบาท admin/head/deputy
// (3) บัญชีเป้าหมายอยู่ในองค์กรเดียวกันเท่านั้น (4) สร้างได้เฉพาะบทบาท head/deputy/nurse
// ============================================================================

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

const MANAGER_ROLES = ["admin", "head", "deputy"];
const CREATABLE_ROLES = ["head", "deputy", "nurse"];

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });

  try {
    const authHeader = req.headers.get("Authorization") || "";
    const token = authHeader.replace(/^Bearer\s+/i, "").trim();
    if (!token) return json({ error: "missing authorization" }, 401);

    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const admin = createClient(supabaseUrl, serviceKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });

    // แก้บั๊ก v1: ต้องส่ง token เข้า getUser() ตรงๆ — ฝั่งเซิร์ฟเวอร์ไม่มี session เก็บไว้
    // (v1 เรียก getUser() เปล่าๆ จึงได้ "Auth session missing" → ตอบ 401 ทุกครั้ง)
    const { data: { user: caller }, error: callerErr } = await admin.auth.getUser(token);
    if (callerErr || !caller) return json({ error: "invalid session: " + (callerErr?.message || "no user") }, 401);

    const { data: callerProfile, error: cpErr } = await admin
      .from("app_users").select("role, org_owner_id, active").eq("id", caller.id).maybeSingle();
    if (cpErr) return json({ error: "profile lookup failed: " + cpErr.message }, 500);
    // เจ้าของข้อมูลองค์กร (แอดมินคนแรก) ถือเป็น admin เสมอ แม้แถวโปรไฟล์ของตัวเองจะหายไป
    const orgOwnerId: string = callerProfile?.org_owner_id || caller.id;
    const callerRole: string = callerProfile?.role || "admin";
    const callerIsOwner = orgOwnerId === caller.id;
    if (!callerIsOwner && (!MANAGER_ROLES.includes(callerRole) || callerProfile?.active === false)) {
      return json({ error: "forbidden: only admin/head/deputy can manage accounts" }, 403);
    }

    const body = await req.json().catch(() => ({}));
    const action = (body.action as string) || "reset";

    // ------------------------------------------------------------------ create
    if (action === "create") {
      const username = String(body.username || "").trim();
      const email = String(body.email || "").trim().toLowerCase();
      const password = String(body.password || "");
      const role = String(body.role || "nurse");
      const nurseId = body.nurseId ? String(body.nurseId) : null;
      const displayName = body.displayName ? String(body.displayName) : null;
      if (!username || !email || password.length < 6) {
        return json({ error: "invalid input: username, email, password (min 6) required" }, 400);
      }
      if (!CREATABLE_ROLES.includes(role)) return json({ error: "invalid role" }, 400);

      const usernameLower = username.toLowerCase();

      // หา "ผู้ใช้เดิม" ที่ใช้อีเมลนี้อยู่แล้ว (ถ้ามี)
      let existingId: string | null = null;
      for (let page = 1; page <= 50 && !existingId; page++) {
        const { data: list, error: listErr } = await admin.auth.admin.listUsers({ page, perPage: 1000 });
        if (listErr) return json({ error: "listUsers failed: " + listErr.message }, 500);
        const hit = list.users.find((u) => (u.email || "").toLowerCase() === email);
        if (hit) existingId = hit.id;
        if (list.users.length < 1000) break;
      }
      if (existingId && existingId === caller.id) return json({ error: "cannot overwrite your own account" }, 400);

      // "องค์กรหลงทาง": บัญชีพยาบาลที่เคยถูกลบโปรไฟล์ แล้วล็อกอินด้วยแอปเวอร์ชันเก่า จนระบบสร้างให้เป็น
      // "แอดมินขององค์กรใหม่ที่มีแต่ตัวเอง" — บัญชีแบบนี้ให้แอดมินองค์กรจริงดึงกลับมาใช้ได้ (ไม่ใช่องค์กรอื่นจริงๆ)
      const isStraySelfOrg = async (uid: string | null) => {
        if (!uid) return false;
        const { data: p } = await admin.from("app_users").select("org_owner_id").eq("id", uid).maybeSingle();
        if (p && p.org_owner_id !== uid) return false;
        const { count } = await admin.from("app_users").select("id", { count: "exact", head: true }).eq("org_owner_id", uid).neq("id", uid);
        return !count;
      };
      // องค์กรที่ "ตายแล้ว" = ไม่มีสมาชิกเหลือเลย (เช่น องค์กรหลงทางของบัญชีที่ถูกลบไปแล้ว แต่แถวสารบบชื่อผู้ใช้ยังค้างอยู่)
      const isDeadOrg = async (org: string) => {
        const { count } = await admin.from("app_users").select("id", { count: "exact", head: true }).eq("org_owner_id", org);
        return !count;
      };
      let strayCleanup = false;

      const { data: dirRow } = await admin
        .from("username_directory").select("org_owner_id, email").eq("username_lower", usernameLower).maybeSingle();
      if (dirRow && dirRow.org_owner_id !== orgOwnerId) {
        if (dirRow.org_owner_id === existingId && await isStraySelfOrg(existingId)) strayCleanup = true;
        else if (usernameLower !== "admin" && await isStraySelfOrg(dirRow.org_owner_id)) {
          // ชื่อผู้ใช้นี้ถูกองค์กรหลงทาง (มีแต่เจ้าของคนเดียว) จองไว้ด้วยบัญชีอื่น (เช่น อีเมลโดเมนเก่า)
          // → ปลดชื่อผู้ใช้ออก + ปิดบัญชีหลงทางนั้น (ล็อกอินไม่ได้อีก) แล้วใช้ชื่อผู้ใช้นี้กับบัญชีที่แอดมินกำลังสร้าง
          await admin.from("username_directory").delete().eq("username_lower", usernameLower);
          await admin.from("app_users").update({ active: false }).eq("id", dirRow.org_owner_id);
          await admin.from("nurse_schedule_data").delete().eq("user_id", dirRow.org_owner_id);
        }
        else if (await isDeadOrg(dirRow.org_owner_id)) {
          // แถวสารบบค้างจากองค์กรที่ไม่มีใครเหลือแล้ว → ลบทิ้ง แล้วใช้ชื่อผู้ใช้นี้ต่อได้
          await admin.from("username_directory").delete().eq("username_lower", usernameLower);
        }
        else return json({ error: "username_taken", detail: "directory belongs to another organization (" + dirRow.org_owner_id + ")" }, 409);
      }

      // 1) สร้างผู้ใช้ใน Auth (ยืนยันอีเมลให้เลย) — ถ้ามีอยู่แล้ว (บัญชีค้าง) ใช้ id เดิมแล้วตั้งรหัสผ่านใหม่
      let userId: string | null = null;
      let created = false;
      if (!existingId) {
        const { data: cu, error: createErr } = await admin.auth.admin.createUser({ email, password, email_confirm: true });
        if (!cu?.user) return json({ error: "createUser failed: " + (createErr?.message || "unknown") }, 400);
        userId = cu.user.id; created = true;
      } else {
        userId = existingId;
        const { data: existingProfile } = await admin
          .from("app_users").select("org_owner_id").eq("id", userId).maybeSingle();
        if (existingProfile && existingProfile.org_owner_id !== orgOwnerId) {
          if (await isStraySelfOrg(userId)) strayCleanup = true;
          else return json({ error: "username_taken", detail: "account belongs to another organization" }, 409);
        }
        const { error: updErr } = await admin.auth.admin.updateUserById(userId, { password, email_confirm: true });
        if (updErr) return json({ error: "update existing user failed: " + updErr.message }, 400);
      }
      if (strayCleanup && userId) {
        // ล้าง "องค์กรหลงทาง" ของบัญชีนี้ (ข้อมูลว่าง/ข้อมูลตัวอย่างที่แอปเก่าสร้างไว้) ก่อนผูกกลับเข้าองค์กรจริง
        await admin.from("nurse_schedule_data").delete().eq("user_id", userId);
        await admin.from("username_directory").delete().eq("org_owner_id", userId);
      }

      // 2) ผูกเข้าองค์กร (เขียนด้วย service_role — ไม่ติด RLS)
      const { error: auErr } = await admin.from("app_users").upsert({
        id: userId, org_owner_id: orgOwnerId, username, role,
        nurse_id: nurseId, display_name: displayName, active: true,
      });
      if (auErr) return json({ error: "app_users write failed: " + auErr.message }, 500);

      const { error: udErr } = await admin.from("username_directory").upsert({
        username_lower: usernameLower, email, org_owner_id: orgOwnerId,
      });
      if (udErr) return json({ error: "username_directory write failed: " + udErr.message }, 500);

      return json({ ok: true, userId, repaired: !created, reclaimedStrayOrg: strayCleanup });
    }

    // ------------------------------------------------------------------ delete
    if (action === "delete") {
      const targetUserId = String(body.targetUserId || "");
      if (!targetUserId) return json({ error: "invalid input: targetUserId required" }, 400);
      if (targetUserId === caller.id || targetUserId === orgOwnerId) return json({ error: "cannot delete your own / the owner account" }, 400);
      const { data: tp } = await admin.from("app_users").select("org_owner_id, role").eq("id", targetUserId).maybeSingle();
      if (!tp) {
        // ไม่มีโปรไฟล์แล้ว — ถือว่าลบไปแล้ว (idempotent) แต่ต้องไม่ใช่ขององค์กรอื่น: ตรวจจากสารบบด้วยอีเมล
        const { data: u } = await admin.auth.admin.getUserById(targetUserId);
        if (!u?.user) return json({ ok: true, alreadyGone: true });
        const { data: dir } = await admin.from("username_directory").select("org_owner_id").eq("email", (u.user.email || "").toLowerCase()).maybeSingle();
        if (dir && dir.org_owner_id !== orgOwnerId) return json({ error: "forbidden: target account not in your organization" }, 403);
      } else {
        if (tp.org_owner_id !== orgOwnerId) return json({ error: "forbidden: target account not in your organization" }, 403);
        if (tp.role === "admin") return json({ error: "cannot delete an admin account" }, 400);
      }
      const { data: tu } = await admin.auth.admin.getUserById(targetUserId);
      const email = (tu?.user?.email || "").toLowerCase();
      if (email) {
        await admin.from("username_directory").delete().eq("email", email).eq("org_owner_id", orgOwnerId);
        await admin.from("username_directory").delete().eq("email", email).eq("org_owner_id", targetUserId); // องค์กรหลงทางของบัญชีนี้เอง
      }
      await admin.from("app_users").delete().eq("id", targetUserId);
      const { error: delErr } = await admin.auth.admin.deleteUser(targetUserId);
      if (delErr && !/not.?found/i.test(delErr.message)) return json({ error: "deleteUser failed: " + delErr.message }, 400);
      return json({ ok: true });
    }

    // ------------------------------------------------------------------- reset
    const targetUserId = body.targetUserId as string | undefined;
    const newPassword = body.newPassword as string | undefined;
    if (!targetUserId || !newPassword || newPassword.length < 6) {
      return json({ error: "invalid input: targetUserId and newPassword (min 6 chars) required" }, 400);
    }
    const { data: targetProfile } = await admin
      .from("app_users").select("org_owner_id").eq("id", targetUserId).maybeSingle();
    if (!targetProfile || targetProfile.org_owner_id !== orgOwnerId) {
      return json({ error: "forbidden: target account not in your organization" }, 403);
    }
    const { error: updateErr } = await admin.auth.admin.updateUserById(targetUserId, {
      password: newPassword, email_confirm: true,
    });
    if (updateErr) return json({ error: updateErr.message }, 400);
    return json({ ok: true });
  } catch (e) {
    return json({ error: String((e as Error)?.message || e) }, 500);
  }
});
