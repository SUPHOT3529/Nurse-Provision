// ============================================================================
// Supabase Edge Function: admin-reset-password  (v4.6 — Phase 2 A-11 Active Rule)
// ============================================================================
// ฟังก์ชันนี้รันบนเซิร์ฟเวอร์ของ Supabase ด้วยสิทธิ์ service_role (ห้ามฝัง key นี้ในหน้าเว็บเด็ดขาด)
// ใช้ทำ 3 อย่างที่ฝั่งหน้าเว็บ (anon key) ทำเองไม่ได้:
//   action = "create" : สร้างบัญชีผู้ใช้ใหม่ให้พยาบาล (ยืนยันอีเมลให้ทันที ไม่ขึ้นกับสวิตช์ Confirm email)
//                       และซ่อมบัญชีค้างเฉพาะภายในองค์กรเดียวกันเท่านั้น
//   action = "reset"  : ตั้งรหัสผ่านใหม่ให้บัญชีอื่นในองค์กรเดียวกัน (ค่าเริ่มต้นถ้าไม่ระบุ action)
//   action = "delete" : ยกเลิกบัญชีถาวรเฉพาะในองค์กรเดียวกัน — ลบจาก Auth + โปรไฟล์ + สารบบชื่อผู้ใช้
//
// ความปลอดภัย (v4.0 → v4.6 · Verify JWT = ปิด):
//   1. CORS จำกัดเฉพาะ Origin ที่อนุญาต (ค่าเริ่มต้น https://suphot3529.github.io หรือ env ALLOWED_ORIGIN)
//   2. ไม่มีแถวโปรไฟล์ใน app_users → ตอบ 403 เสมอ ยกเว้นกรณีบูตแอดมินคนแรกที่ยืนยันได้จริง
//      (app_users ของ org นั้นยังว่าง = 0 แถว + username_directory ของอีเมลผู้เรียกไม่ติดองค์กรอื่น
//       + มีหลักฐานความเป็นเจ้าของ org ใน nurse_schedule_data หรือ username_directory ของตัวเอง)
//   3. ตัดโค้ดแตะข้อมูลข้ามองค์กรออกทั้งหมด — ชื่อผู้ใช้หรือบัญชีชนกับองค์กรอื่นตอบ 409 username_taken ทันที
//   4. ค้นหาบัญชีเดิมจาก username_directory ในองค์กรก่อน และจำกัด listUsers ไม่เกิน 5 หน้า × 200 รายการ
//   5. v4.2 (F1 Addendum): จัดการบัญชีได้เฉพาะแอดมินหอผู้ป่วย (admin-only) ร่วมกันทุก action (reset/create/repair/delete)
//      ผ่าน canManage(callerRole, targetRole): admin จัดการได้เฉพาะ head/deputy/nurse · บทบาทอื่นปฏิเสธ (403)
//      และปฏิเสธการจัดการบัญชีตัวเอง (caller.id), admin คนอื่น, หรือเจ้าของ org (org_owner_id) เสมอ
//   6. v4.3 (A-02a / A-03): ห้ามเขียนทับ username_directory ที่เป็นของบัญชีอื่นใน org เดียวกัน (409)
//      และห้าม repair บัญชี Auth ที่ไม่มีแถวผูกใน app_users หรือ username_directory ของ org ตัวเอง (409)
//   7. v4.4–v4.5 (F-5 / F-6): ตั้ง pw_admin_set = true และ pw_must_change = true ก่อนเรียก updateUserById
//      (ทั้ง reset และ repair ที่มีแถว app_users) พร้อมอ่านค่า pw_must_change เดิมไว้ก่อน และ rollback ทั้ง
//      pw_admin_set = false และ pw_must_change = ค่าเดิม หาก updateUserById ล้มเหลว (F6-3)
//      และตั้ง pw_must_change = true เสมอเมื่อสร้างหรือซ่อมบัญชีใหม่สำเร็จ
//   8. v4.6 (A-11): ผู้เรียกต้องมี app_users.active = true เท่านั้น (false / null / ไม่มีค่า = ปฏิเสธ 403)
// ============================================================================

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const MANAGER_ROLES = ["admin"];
const CREATABLE_ROLES = ["head", "deputy", "nurse"];
const MAX_LIST_PAGES = 5;
const LIST_PER_PAGE = 200;

export function canManage(callerRole: string, targetRole: string | null | undefined): boolean {
  return callerRole === "admin" && !!targetRole && CREATABLE_ROLES.includes(targetRole);
}

export function createHandler(deps?: {
  // deno-lint-ignore no-explicit-any
  createClient?: any;
  getEnv?: (key: string) => string | undefined;
}) {
  const mkClient = deps?.createClient || createClient;
  const getEnv = deps?.getEnv || ((k: string) => Deno.env.get(k));

  return async (req: Request): Promise<Response> => {
    const ALLOWED_ORIGIN = (getEnv("ALLOWED_ORIGIN") || "https://suphot3529.github.io").trim();
    const corsHeaders = {
      "Access-Control-Allow-Origin": ALLOWED_ORIGIN,
      "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
      "Access-Control-Allow-Methods": "POST, OPTIONS",
      "Vary": "Origin",
    };
    const json = (body: unknown, status = 200) =>
      new Response(JSON.stringify(body), {
        status,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });

    const reqOrigin = (req.headers.get("Origin") || "").trim();
    if (req.method === "OPTIONS") {
      if (reqOrigin && reqOrigin !== ALLOWED_ORIGIN) {
        return new Response("forbidden origin", { status: 403, headers: { "Vary": "Origin" } });
      }
      return new Response("ok", { headers: corsHeaders });
    }
    if (reqOrigin && reqOrigin !== ALLOWED_ORIGIN) {
      return json({ error: "forbidden: origin not allowed" }, 403);
    }

    try {
      const authHeader = req.headers.get("Authorization") || "";
      const token = authHeader.replace(/^Bearer\s+/i, "").trim();
      if (!token) return json({ error: "missing authorization" }, 401);

      const supabaseUrl = getEnv("SUPABASE_URL")!;
      const serviceKey = getEnv("SUPABASE_SERVICE_ROLE_KEY")!;
      const admin = mkClient(supabaseUrl, serviceKey, {
        auth: { persistSession: false, autoRefreshToken: false },
      });

      const { data: { user: caller }, error: callerErr } = await admin.auth.getUser(token);
      if (callerErr || !caller) return json({ error: "invalid session: " + (callerErr?.message || "no user") }, 401);

      const { data: callerProfile, error: cpErr } = await admin
        .from("app_users").select("role, org_owner_id, active").eq("id", caller.id).maybeSingle();
      if (cpErr) return json({ error: "profile lookup failed: " + cpErr.message }, 500);

      let orgOwnerId: string;
      let callerRole: string;

      if (!callerProfile) {
        // ไม่มีแถวใน app_users → ปฏิเสธ 403 เสมอ ยกเว้นกรณีบูตแอดมินคนแรกที่ยืนยันความเป็นเจ้าของ org ได้จริง:
        // (1) app_users ของ org_owner_id = caller.id ยังว่าง (= 0 แถว)
        // (2) อีเมลของผู้เรียกไม่ได้อยู่ใน username_directory ขององค์กรอื่น
        // (3) มีหลักฐานความเป็นเจ้าของ org อยู่แล้ว (nurse_schedule_data ของ caller.id หรือ username_directory ของ org ตัวเอง)
        const callerEmail = (caller.email || "").trim().toLowerCase();
        const { count: orgMemberCount, error: omErr } = await admin
          .from("app_users").select("id", { count: "exact", head: true }).eq("org_owner_id", caller.id);
        if (omErr) return json({ error: "bootstrap check failed: " + omErr.message }, 500);

        const { data: foreignDir } = callerEmail
          ? await admin.from("username_directory").select("org_owner_id").eq("email", callerEmail).neq("org_owner_id", caller.id).limit(1).maybeSingle()
          : { data: null };

        const { data: ownSched } = await admin
          .from("nurse_schedule_data").select("user_id").eq("user_id", caller.id).limit(1).maybeSingle();
        const { data: ownDir } = callerEmail
          ? await admin.from("username_directory").select("org_owner_id").eq("email", callerEmail).eq("org_owner_id", caller.id).limit(1).maybeSingle()
          : { data: null };

        const canBootstrapFirstAdmin = (orgMemberCount === 0) && !foreignDir && Boolean(ownSched || ownDir);
        if (!canBootstrapFirstAdmin) {
          return json({ error: "forbidden: caller profile required" }, 403);
        }
        orgOwnerId = caller.id;
        callerRole = "admin";
      } else {
        if (callerProfile.active !== true) {
          return json({ error: "forbidden: caller account is inactive" }, 403);
        }
        orgOwnerId = callerProfile.org_owner_id;
        callerRole = callerProfile.role;
        if (!orgOwnerId || !MANAGER_ROLES.includes(callerRole)) {
          return json({ error: "forbidden: only ward admin can manage accounts" }, 403);
        }
      }

      const body = await req.json().catch(() => ({}));
      const action = (body.action as string) || "reset";

      // ------------------------------------------------------------------ create
      if (action === "create") {
        const username = String(body.username || "").trim();
        const email = String(body.email || "").trim().toLowerCase();
        const password = String(body.password || "");
        const role = String(body.role || "nurse").trim().toLowerCase();
        const nurseId = body.nurseId ? String(body.nurseId) : null;
        const displayName = body.displayName ? String(body.displayName) : null;
        if (!username || !email || password.length < 6) {
          return json({ error: "invalid input: username, email, password (min 6) required" }, 400);
        }
        if (!CREATABLE_ROLES.includes(role)) return json({ error: "invalid role" }, 400);
        if (!canManage(callerRole, role)) {
          return json({ error: "forbidden: insufficient role" }, 403);
        }

        const usernameLower = username.toLowerCase();

        // ตรวจสารบบชื่อผู้ใช้ก่อนเสมอ — ห้ามแตะหรือลบข้อมูลขององค์กรอื่นเด็ดขาด
        const { data: dirRow, error: dirErr } = await admin
          .from("username_directory").select("org_owner_id, email").eq("username_lower", usernameLower).maybeSingle();
        if (dirErr) return json({ error: "directory lookup failed: " + dirErr.message }, 500);
        if (dirRow && dirRow.org_owner_id !== orgOwnerId) {
          return json({ error: "username_taken", detail: "username belongs to another organization" }, 409);
        }
        if (dirRow && dirRow.org_owner_id === orgOwnerId && String(dirRow.email || "").trim().toLowerCase() !== email) {
          return json({ error: "username_taken", detail: "username belongs to another account" }, 409);
        }

        // ตรวจอีเมลซ้ำกับองค์กรอื่นใน username_directory ก่อนเรียก Auth API
        const { data: emailDirRow, error: emailDirErr } = await admin
          .from("username_directory").select("org_owner_id, username_lower").eq("email", email).limit(1).maybeSingle();
        if (emailDirErr) return json({ error: "email directory lookup failed: " + emailDirErr.message }, 500);
        if (emailDirRow && emailDirRow.org_owner_id !== orgOwnerId) {
          return json({ error: "username_taken", detail: "email belongs to another organization" }, 409);
        }

        // ค้นหาบัญชีเดิม: ตรวจจาก app_users ในองค์กรตัวเองก่อน (escape wildcard _ / % และเทียบตัวอักษรตรงกันทุกตัว)
        let existingId: string | null = null;
        if (emailDirRow && emailDirRow.org_owner_id === orgOwnerId) {
          const targetLower = String(emailDirRow.username_lower || "").toLowerCase();
          const escapedPat = targetLower.replace(/[\\%_]/g, "\\$&");
          const { data: ownUsers } = await admin
            .from("app_users")
            .select("id, username")
            .eq("org_owner_id", orgOwnerId)
            .ilike("username", escapedPat);
          const exactOwn = (ownUsers || []).find(
            (u: { id?: string; username?: string }) => String(u.username || "").toLowerCase() === targetLower
          );
          if (exactOwn?.id) existingId = exactOwn.id;
        }

        let userId: string | null = null;
        let created = false;
        if (!existingId) {
          // ลองสร้างบัญชีใน Auth โดยตรงก่อน (ไม่ต้องวน listUsers ทุกครั้ง)
          const { data: cu, error: createErr } = await admin.auth.admin.createUser({ email, password, email_confirm: true });
          if (cu?.user) {
            userId = cu.user.id;
            created = true;
          } else if (createErr && /already|exists|registered/i.test(createErr.message)) {
            // บัญชีค้างอยู่ใน Auth — ค้นหาแบบจำกัดหน้า (ไม่เกิน MAX_LIST_PAGES × LIST_PER_PAGE)
            for (let page = 1; page <= MAX_LIST_PAGES && !existingId; page++) {
              const { data: list, error: listErr } = await admin.auth.admin.listUsers({ page, perPage: LIST_PER_PAGE });
              if (listErr) return json({ error: "listUsers failed: " + listErr.message }, 500);
              const hit = list.users.find((u: { email?: string }) => (u.email || "").toLowerCase() === email);
              if (hit) existingId = hit.id;
              if (list.users.length < LIST_PER_PAGE) break;
            }
            if (!existingId) {
              return json({ error: "username_taken", detail: "email already registered" }, 409);
            }
          } else {
            return json({ error: "createUser failed: " + (createErr?.message || "unknown") }, 400);
          }
        }

        if (!created && existingId) {
          if (existingId === caller.id) {
            return json({ error: "forbidden: cannot manage your own account" }, 403);
          }
          if (existingId === orgOwnerId) {
            return json({ error: "forbidden: cannot manage organization owner" }, 403);
          }
          userId = existingId;
          const { data: existingProfile, error: epErr } = await admin
            .from("app_users").select("org_owner_id, role, pw_must_change").eq("id", userId).maybeSingle();
          if (epErr) return json({ error: "existing profile lookup failed: " + epErr.message }, 500);
          if (existingProfile && existingProfile.org_owner_id !== orgOwnerId) {
            return json({ error: "username_taken", detail: "account belongs to another organization" }, 409);
          }
          if (existingProfile && !canManage(callerRole, existingProfile.role)) {
            return json({ error: "forbidden: insufficient role" }, 403);
          }
          const hasOrgAppUser = Boolean(existingProfile && existingProfile.org_owner_id === orgOwnerId);
          const hasOrgEmailDir = Boolean(emailDirRow && emailDirRow.org_owner_id === orgOwnerId);
          if (!hasOrgAppUser && !hasOrgEmailDir) {
            return json({ error: "username_taken", detail: "email belongs to an unlinked account" }, 409);
          }
          // F-5 / F-6 (v4.5): อ่าน pw_must_change เดิมก่อน แล้วตั้ง pw_admin_set = true, pw_must_change = true ก่อนเรียก updateUserById
          const prevPwMustChange = Boolean(existingProfile && existingProfile.pw_must_change);
          if (hasOrgAppUser) {
            const { error: flagErr } = await admin
              .from("app_users")
              .update({ pw_admin_set: true, pw_must_change: true })
              .eq("id", userId)
              .eq("org_owner_id", orgOwnerId);
            if (flagErr) return json({ error: "password policy flag update failed: " + flagErr.message }, 500);
          }
          const { error: updErr } = await admin.auth.admin.updateUserById(userId, { password, email_confirm: true });
          if (updErr) {
            if (hasOrgAppUser) {
              await admin
                .from("app_users")
                .update({ pw_admin_set: false, pw_must_change: prevPwMustChange })
                .eq("id", userId)
                .eq("org_owner_id", orgOwnerId);
            }
            return json({ error: "update existing user failed: " + updErr.message }, 400);
          }
        }

        // ผูกเข้าองค์กร (เฉพาะ orgOwnerId ของผู้เรียกเท่านั้น) + บังคับเปลี่ยนรหัสครั้งแรก (F-5)
        const { error: auErr } = await admin.from("app_users").upsert({
          id: userId, org_owner_id: orgOwnerId, username, role,
          nurse_id: nurseId, display_name: displayName, active: true,
          pw_must_change: true, pw_admin_set: false,
        });
        if (auErr) return json({ error: "app_users write failed: " + auErr.message }, 500);

        const { error: udErr } = await admin.from("username_directory").upsert({
          username_lower: usernameLower, email, org_owner_id: orgOwnerId,
        });
        if (udErr) return json({ error: "username_directory write failed: " + udErr.message }, 500);

        return json({ ok: true, userId, repaired: !created });
      }

      // ------------------------------------------------------------------ delete
      if (action === "delete") {
        const targetUserId = String(body.targetUserId || "").trim();
        if (!targetUserId) return json({ error: "invalid input: targetUserId required" }, 400);
        if (targetUserId === caller.id) {
          return json({ error: "forbidden: cannot manage your own account" }, 403);
        }
        if (targetUserId === orgOwnerId) {
          return json({ error: "forbidden: cannot manage organization owner" }, 403);
        }
        const { data: tp, error: tpErr } = await admin
          .from("app_users").select("org_owner_id, role").eq("id", targetUserId).maybeSingle();
        if (tpErr) return json({ error: "target profile lookup failed: " + tpErr.message }, 500);
        if (!tp) {
          // ไม่มีแถวใน app_users แล้ว — อนุญาตลบต่อเฉพาะแอดมินและยืนยันได้จาก username_directory ว่าเป็นสมาชิก org ตัวเองจริง
          if (callerRole !== "admin") {
            return json({ error: "forbidden: insufficient role" }, 403);
          }
          const { data: u } = await admin.auth.admin.getUserById(targetUserId);
          if (!u?.user) return json({ ok: true, alreadyGone: true });
          const { data: dir } = await admin
            .from("username_directory").select("org_owner_id").eq("email", (u.user.email || "").toLowerCase()).maybeSingle();
          if (!dir || dir.org_owner_id !== orgOwnerId) {
            return json({ error: "forbidden: target account not in your organization" }, 403);
          }
        } else {
          if (tp.org_owner_id !== orgOwnerId) {
            return json({ error: "forbidden: target account not in your organization" }, 403);
          }
          if (!canManage(callerRole, tp.role)) {
            return json({ error: "forbidden: insufficient role" }, 403);
          }
        }
        const { data: tu } = await admin.auth.admin.getUserById(targetUserId);
        const email = (tu?.user?.email || "").toLowerCase();
        if (email) {
          await admin.from("username_directory").delete().eq("email", email).eq("org_owner_id", orgOwnerId);
        }
        await admin.from("app_users").delete().eq("id", targetUserId).eq("org_owner_id", orgOwnerId);
        const { error: delErr } = await admin.auth.admin.deleteUser(targetUserId);
        if (delErr && !/not.?found/i.test(delErr.message)) return json({ error: "deleteUser failed: " + delErr.message }, 400);
        return json({ ok: true });
      }

      // ------------------------------------------------------------------- reset
      const targetUserId = String(body.targetUserId || "").trim();
      const newPassword = body.newPassword as string | undefined;
      if (!targetUserId || !newPassword || newPassword.length < 6) {
        return json({ error: "invalid input: targetUserId and newPassword (min 6 chars) required" }, 400);
      }
      if (targetUserId === caller.id) {
        return json({ error: "forbidden: cannot manage your own account" }, 403);
      }
      if (targetUserId === orgOwnerId) {
        return json({ error: "forbidden: cannot manage organization owner" }, 403);
      }
      const { data: targetProfile, error: rpErr } = await admin
        .from("app_users").select("org_owner_id, role, pw_must_change").eq("id", targetUserId).maybeSingle();
      if (rpErr) return json({ error: "target profile lookup failed: " + rpErr.message }, 500);
      if (!targetProfile || targetProfile.org_owner_id !== orgOwnerId) {
        return json({ error: "forbidden: target account not in your organization" }, 403);
      }
      if (!canManage(callerRole, targetProfile.role)) {
        return json({ error: "forbidden: insufficient role" }, 403);
      }
      // F-5 / F-6 (v4.5): อ่าน pw_must_change เดิมก่อน แล้วตั้ง pw_admin_set = true, pw_must_change = true ก่อนเรียก updateUserById
      const prevPwMustChange = Boolean(targetProfile.pw_must_change);
      const { error: flagErr } = await admin
        .from("app_users")
        .update({ pw_admin_set: true, pw_must_change: true })
        .eq("id", targetUserId)
        .eq("org_owner_id", orgOwnerId);
      if (flagErr) return json({ error: "password policy flag update failed: " + flagErr.message }, 500);

      const { error: updateErr } = await admin.auth.admin.updateUserById(targetUserId, {
        password: newPassword, email_confirm: true,
      });
      if (updateErr) {
        await admin
          .from("app_users")
          .update({ pw_admin_set: false, pw_must_change: prevPwMustChange })
          .eq("id", targetUserId)
          .eq("org_owner_id", orgOwnerId);
        return json({ error: updateErr.message }, 400);
      }
      return json({ ok: true });
    } catch (e) {
      return json({ error: String((e as Error)?.message || e) }, 500);
    }
  };
}

if (typeof Deno !== "undefined" && typeof Deno.serve === "function") {
  Deno.serve(createHandler());
}
