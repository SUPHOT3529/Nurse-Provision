# Nurse-Provision

ชุดติดตั้งฐานข้อมูล ชุดทดสอบ และ CI ของระบบจัดตารางเวรพยาบาล (ส่วนที่ 1) และหลังบ้าน NURSES ADMIN HOUSE

## ลำดับติดตั้งฐานข้อมูลส่วนที่ 1 (โปรเจกต์ใหม่ · ครบชุด)

รันใน Supabase SQL Editor ทีละไฟล์ตามลำดับนี้เท่านั้น (ห้ามสลับ)

| ลำดับ | ไฟล์ | สาระสำคัญ |
|---|---|---|
| 1 | `setup.sql` | ตาราง · RLS · RPC พื้นฐาน |
| 2 | `part1_hardening_2569-12.sql` | ถอนสิทธิ์ · rate limit · doc_audit_log |
| 3 | `part1_case_access_2569-12.sql` | สิทธิ์เคสผู้ป่วยตามเจ้าของ (P1-04) |
| 4 | `part1_pi_xfer_reset_2569-12.sql` | โอนเคส / คืนเคสอัตโนมัติ |
| 5 | `part1_kpi_editor_emails_2569-12.sql` | อีเมลผู้รับผิดชอบเอกสาร KPI (P1-07) |
| 6 | `smnc_op_2569-12.sql` | คำสั่งหลังบ้านแบบลงลายมือชื่อ (P1-03) |
| 7 | `part1_case_guard_2569-12.sql` | ป้องกันลบ/โอนระหว่างโอนชั่วคราว (P1-11, P1-12) |
| 8 | `part1_live_sync_2569-12.sql` | ให้ซอร์สตรงกับระบบจริง (A-01, A-02, A-07) |
| 9 | `part1_acc_login_2569-12.sql` | เปลี่ยนชื่อผู้ใช้ในธุรกรรมเดียว (F-2) |
| 10 | `part1_pw_policy_2569-12.sql` | กฎรหัสผ่าน / บังคับเปลี่ยนรหัส (F-5) |
| 11 | `part1_bk_vault_2569-12.sql` | รหัสไฟล์สำรองใน Vault (A-06) |
| 12 | `part1_rl_ip_2569-12.sql` | rate limit ด้วย IP จริง (A-08, N-1) |
| 13 | `part1_a11_active_role_2569-12.sql` | กติกา active/role กลาง · FORCE ครบ (A-11, R-06) |
| 14 | `part1_kpi_p1_908_2569-12.sql` | ระบบเอกสาร KPI (.908) ตามที่อยู่บนระบบจริง |
| 15 | `part1_kpi_p1_fix_2569-12.sql` | แก้ระบบเอกสาร KPI (.910): แจ้งแก้ผูกเคส · ล็อกส่งตอนค้างแก้ · ข้อมูลเปลี่ยนหลังอนุมัติ · สิทธิ์อ่าน · ล้างข้อมูลปีเก่า |
| 16 | `part1_kpi_p2_2569-12.sql` | เอกสาร KPI เก็บที่ฐานข้อมูลรายเอกสาร (.915): ผู้ไม่รับผิดชอบเห็นเฉพาะยอด · ห้าม AN ซ้ำในหอเดียวกัน |
| 17 | `part1_kpi_p3_2569-12.sql` | ล้างข้อมูล/สถานะ KPI ที่กดผิด เฉพาะแอดมินหอ กู้คืนได้ 30 วัน (.923) · รองหัวหน้าใช้สิทธิ์ KPI เท่าพยาบาล · ตัวชี้วัด Stroke ไม่นับรายที่ยังไม่ลงค่า · ยอดรวมหอของ HAPI (.924) |
| 18 | `part1_kpi_p4_2569-12.sql` | คืนเคสโอนชั่วคราวที่ครบกำหนดทุก 5 นาทีด้วย pg_cron · ผูก PDF บน Drive กับสำเนาที่อนุมัติ · ตัวชี้วัด Stroke ไม่นับค่าจำหน่ายของรายที่เสียชีวิต / Refer / หนีกลับ (.925) · ย้อนกลับ `Reference/rollback_part1_kpi_p4.sql` |
| 19 | `part1_kpi_p5_2569-12.sql` | แจ้งเตือนรายคนจากหน้าเส้นทางเอกสาร KPI (.928): แอดมิน/หัวหน้าหอเตือนได้ทั้งหอ · ผู้รับผิดชอบเตือนได้เฉพาะเจ้าของเคสในเอกสารของตัวเอง · ห้ามเตือนซ้ำใน 30 นาที · ย้อนกลับ `Reference/rollback_part1_kpi_p5.sql` |

หลังติดตั้ง: แทน `__REF7__` ในฟังก์ชัน `login_email` ด้วยโดเมนอีเมลระบบของหน่วยงาน · Deploy Edge Function `admin-reset-password.ts` และ `kpi-drive-relay.ts` (ปิด Verify JWT ทั้งคู่ · ตรวจสิทธิ์ในฟังก์ชัน)

CI พิสูจน์ลำดับนี้ทุก commit: `tests/test_af04_full_install.sh` ติดตั้งข้อ 1–13 แล้วเทียบโครงสร้าง 9 หมวดกับ `Reference/live_inventory_891.json` · `tests/test_kpi_p1_install.sh` ติดตั้งครบข้อ 1–15 แล้วเทียบกับ `Reference/live_inventory_910.json` · `tests/test_kpi_p2_install.sh` ติดตั้งข้อ 1–16 แล้วเทียบกับ `Reference/live_inventory_915.json` · `tests/test_kpi_p3_install.sh` และ `tests/test_kpi_p4_install.sh` ติดตั้งข้อ 17 และ 18 ต่อจากนั้น (snapshot สร้างด้วย `tests/inventory_public.sql`)

ไฟล์ `Kpi_Phase1_Workflow_2569_12.sql` · `Kpi_Owner_Self_Email_2569_12.sql` · `Test_Kpi_Phase1_Workflow.sql` ยกเลิกแล้ว รันแล้วจะหยุดด้วย `KPI_FILE_RETIRED`

## หลังบ้าน (โปรเจกต์ NURSES ADMIN HOUSE)

รันบนโปรเจกต์หลังบ้านเท่านั้น ตามลำดับ: `backoffice_a09_n2_2569-12.sql` (A-09, N-2) → `backoffice_af05_2569-12.sql` (AF-05)

## ตัวเชื่อม Drive

`AppsScript/gdrive_bridge.gs` (v2.6) · ใช้ deployment เดียว

`kpi-drive-relay.ts` (.926): ให้เครื่องผู้รับผิดชอบเอกสาร KPI อัปเดตไฟล์ใน `FILE KPI <ปีงบ>` ได้ทันที เฉพาะเอกสารของตัวเอง · รหัส Drive อยู่ฝั่งเซิร์ฟเวอร์เท่านั้น · ปิดใช้ได้ด้วยการลบฟังก์ชันนี้ (ระบบกลับไปให้เครื่องหัวหน้าซิงก์ตามเดิม)

`kpi-sheet-link.ts` (.930): ลงยอดของหอในชีตส่วนกลาง (MED Error · Falling · Re-admit · HAPI) ผ่าน Google Sheets API · ผู้รับผิดชอบเอกสารที่อนุมัติแล้วเท่านั้น · ไม่ทับสูตร · เลขเดิมต้องยืนยัน · ต้องมี Secret `GOOGLE_SA_JSON` (ห้ามเก็บกุญแจใน repo) · ปิดใช้ได้ด้วยการลบ Secret หรือฟังก์ชันนี้ (หน้าส่งส่วนกลางกลับเป็นแบบคัดลอกวาง)

## ชุดทดสอบ

`DATABASE_URL=postgres://postgres@localhost/test_885 bash tests/_run_all.sh` · ทุกชุดต้องผ่านและห้ามมี SKIP
