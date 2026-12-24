#!/usr/bin/env bash
# tests/test_kpi_p7_install.sh <base_url> [--omit-p7] · .936: clone test_kp6 (README 1-20) + fake rows → part1_kpi_p7 ×2 (existing rows encrypted, same key, nothing flagged) → test_kpi_p7.sql → p1 fix, p2, p5, p6 suites still pass → rollback gives the plain rows and p6 back → p7 again · Pass = "ALL KPI-P7 INSTALL CASES PASSED"
set -euo pipefail
BASE="$1"; OMIT="${2:-}"; DIR="$(cd "$(dirname "$0")" && pwd)"; SQL_DIR="${SQL_DIR:-$DIR/..}"; ROOT="${BASE%/*}"; REF_DIR="${REF_DIR:-$DIR/../Reference}"
F="${SQL_DIR}/part1_kpi_p7_2569-12.sql"; RB="${REF_DIR}/rollback_part1_kpi_p7.sql"; for f in "$F" "$RB"; do [ -f "$f" ] || { echo "FAIL: required file not found: $f" >&2; exit 1; }; done
psql "${ROOT}/postgres" -q -v ON_ERROR_STOP=1 -c 'drop database if exists test_kp7 with (force)' -c 'create database test_kp7 template test_kp6' > /dev/null 2>&1 || { echo "FAIL: cannot clone test_kp6"; exit 1; }
q() { psql "${ROOT}/test_kp7" -v ON_ERROR_STOP=1 -Atc "$1"; }
run() { psql "${ROOT}/test_kp7" -q -v ON_ERROR_STOP=1 -f "$1" > /tmp/kp7_i.log 2>&1 || { tail -5 /tmp/kp7_i.log; echo "FAIL: $2"; exit 1; }; }
q "insert into public.pi_records (org_owner_id, an, hn, pt_name, admit_date) values ('w7', 'B-1', 'HN-B1', 'คนไข้เดิม', '2026-12-01'), ('w7', '-', null, null, '2026-12-01'), ('w8', 'b-1', '', 'คนไข้เดิม', '2026-12-01');
   insert into public.kpi_doc_data (org_owner_id, perm_key, data) values ('w7', 'sepsis', '{\"sepsis\":{\"2570\":{\"12\":[{\"an\":\"B-1\",\"n\":1.50}]}}}'), ('w7', 'no', '{\"no\":{\"2570\":{\"12\":{\"med\":1}}}}');
   insert into public.kpi_doc_submissions (org_owner_id, perm_key, period_key, fy_be, status, version_no, snapshot_json) values ('w7', 'sepsis', '2569-12', 2570, 'approved', 1, '{\"an\":[\"B-1\"],\"count\":1}');
   insert into public.kpi_reset_log (org_owner_id, by_name, reason, items) values ('w7', 'a', 'ทดสอบ', '[{\"t\":\"doc\",\"k\":\"sepsis\",\"val\":[{\"an\":\"B-1\"}]},{\"t\":\"sp\",\"val\":3}]')" > /dev/null
FN="select md5((select string_agg(p.proname || pg_get_functiondef(p.oid) || coalesce(p.proacl::text, ''), '|' order by p.proname, p.oid::regprocedure::text) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f') || (select string_agg(jobname, ',' order by jobname) from cron.job) || (select string_agg(indexdef, '|' order by indexname) from pg_indexes where schemaname = 'public') || (select string_agg(tgrelid::regclass || tgname || tgenabled::text, '|' order by tgrelid::regclass::text, tgname) from pg_trigger where not tgisinternal) || (select string_agg(table_name || column_name, '|' order by table_name, column_name) from information_schema.columns where table_schema = 'public'))"
DT="select md5((select string_agg(to_jsonb(r)::text, '|' order by id) from public.pi_records r) || (select string_agg(to_jsonb(d)::text, '|' order by org_owner_id, perm_key) from public.kpi_doc_data d) || (select string_agg(to_jsonb(s)::text, '|' order by org_owner_id, perm_key) from public.kpi_doc_submissions s) || (select string_agg(to_jsonb(l)::text, '|' order by id) from public.kpi_reset_log l))"
A=$(q "$FN"); DA=$(q "$DT")
if [ "$OMIT" != "--omit-p7" ]; then
  run "$F" "install part1_kpi_p7 round 1"; K1=$(q "select pi_key()"); D1=$(q "$DT"); run "$F" "install part1_kpi_p7 round 2"
  [ "$(q "select pi_key()")" = "$K1" ] || { echo "FAIL: key replaced on the second run"; exit 1; }; [ "$(q "$DT")" = "$D1" ] || { echo "FAIL: second run changes rows"; exit 1; }
  [ "$(q "select (select count(*) from public.pi_records r where (to_jsonb(r) - 'id')::text ~ 'HN-B1|B-1|b-1|คนไข้') + (select count(*) from public.kpi_doc_data d where data::text ~ 'B-1') + (select count(*) from public.kpi_doc_submissions where snapshot_json::text ~ 'B-1' or data_changed_after_approve) + (select count(*) from public.kpi_reset_log where items::text ~ 'B-1' or jsonb_array_length(items) <> 2)")" = 0 ] || { echo "FAIL: existing rows still readable or flagged"; exit 1; }
fi
OUT=$(psql "${ROOT}/test_kp7" -v ON_ERROR_STOP=1 -f "${DIR}/test_kpi_p7.sql" 2>&1) || { echo "$OUT" | grep -E "ERROR|NOTICE" | tail -14; echo "FAIL: test_kpi_p7.sql"; exit 1; }
echo "$OUT" | grep -E "NOTICE" | sed 's/^psql:[^ ]* //'
echo "$OUT" | grep -q "ALL KPI-P7 SQL CASES PASSED" || { echo "FAIL: test_kpi_p7.sql (missing PASS line)"; exit 1; }
for t in p1_fix p2 p5 p6; do OUT=$(psql "${ROOT}/test_kp7" -v ON_ERROR_STOP=1 -f "${DIR}/test_kpi_${t}.sql" 2>&1) || { echo "$OUT" | grep -E "ERROR" | tail -5; echo "FAIL: test_kpi_${t}.sql on p7"; exit 1; }; echo "$OUT" | grep -oE "ALL KPI-[A-Z0-9 ]+ CASES PASSED" || { echo "FAIL: test_kpi_${t}.sql on p7 (missing PASS line)"; exit 1; }; done
B=$(q "$FN"); for i in 1 2; do run "$RB" "rollback round $i"; done
[ "$(q "$DT")" = "$DA" ] || { echo "FAIL: rollback does not give the plain rows back"; exit 1; }
[ "$(q "$FN")" = "$A" ] || { echo "FAIL: rollback does not restore p6"; exit 1; }
run "$F" "install after rollback"; [ "$(q "$FN")" = "$B" ] || { echo "FAIL: reinstall differs"; exit 1; }
q "delete from public.pi_records where org_owner_id in ('w7', 'w8'); delete from public.kpi_doc_data where org_owner_id = 'w7'; delete from public.kpi_doc_submissions where org_owner_id = 'w7'; delete from public.kpi_reset_log where org_owner_id = 'w7'" > /dev/null
echo "ROLLBACK OK"; echo "ALL KPI-P7 INSTALL CASES PASSED"
