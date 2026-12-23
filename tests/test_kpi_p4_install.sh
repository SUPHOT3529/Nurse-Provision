#!/usr/bin/env bash
# tests/test_kpi_p4_install.sh <base_url> [--omit-p4] · .925: clone test_kp3 (README 1-17) → part1_kpi_p4 without pg_cron, then ×2 with a cron stub → test_kpi_p4.sql → rollback restores p3 → p4 again · Pass = "ALL KPI-P4 INSTALL CASES PASSED"
set -euo pipefail
BASE="$1"; OMIT="${2:-}"; DIR="$(cd "$(dirname "$0")" && pwd)"; SQL_DIR="${SQL_DIR:-$DIR/..}"; ROOT="${BASE%/*}"; REF_DIR="${REF_DIR:-$DIR/../Reference}"
F="${SQL_DIR}/part1_kpi_p4_2569-12.sql"; RB="${REF_DIR}/rollback_part1_kpi_p4.sql"; for f in "$F" "$RB"; do [ -f "$f" ] || { echo "FAIL: required file not found: $f" >&2; exit 1; }; done
psql "${ROOT}/postgres" -q -v ON_ERROR_STOP=1 -c 'drop database if exists test_kp4 with (force)' -c 'create database test_kp4 template test_kp3' > /dev/null 2>&1 || { echo "FAIL: cannot clone test_kp3"; exit 1; }
run() { psql "${ROOT}/test_kp4" -q -v ON_ERROR_STOP=1 -f "$1" > /tmp/kp4_i.log 2>&1 || { tail -5 /tmp/kp4_i.log; echo "FAIL: $2"; exit 1; }; }
FN="select md5(string_agg(replace(pg_get_functiondef(p.oid), chr(13), ''), '|' order by p.oid::regprocedure::text)) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f'"
A=$(psql "${ROOT}/test_kp4" -Atc "$FN")
if [ "$OMIT" != "--omit-p4" ]; then run "$F" "install without pg_cron"; grep -q "KPI_P4: ไม่มี pg_cron" /tmp/kp4_i.log || { echo "FAIL: missing pg_cron notice"; exit 1; }; fi
psql "${ROOT}/test_kp4" -q -v ON_ERROR_STOP=1 <<'S' > /dev/null
create schema cron; create table cron.job (jobid bigint generated always as identity primary key, jobname text unique, schedule text, command text); create table cron.job_run_details (jobid bigint, end_time timestamptz);
create function cron.schedule(n text, s text, c text) returns bigint language sql as 'insert into cron.job (jobname, schedule, command) values (n, s, c) on conflict (jobname) do update set schedule = excluded.schedule, command = excluded.command returning jobid';
create function cron.unschedule(n text) returns boolean language sql as 'delete from cron.job where jobname = n returning true';
S
if [ "$OMIT" != "--omit-p4" ]; then for i in 1 2; do run "$F" "install part1_kpi_p4 round $i"; done; fi
OUT=$(psql "${ROOT}/test_kp4" -v ON_ERROR_STOP=1 -f "${DIR}/test_kpi_p4.sql" 2>&1) || { echo "$OUT" | grep -E "ERROR|NOTICE" | tail -14; echo "FAIL: test_kpi_p4.sql"; exit 1; }
echo "$OUT" | grep -E "NOTICE" | sed 's/^psql:[^ ]* //'
echo "$OUT" | grep -q "ALL KPI-P4 SQL CASES PASSED" || { echo "FAIL: test_kpi_p4.sql (missing PASS line)"; exit 1; }
B=$(psql "${ROOT}/test_kp4" -Atc "$FN"); for i in 1 2; do run "$RB" "rollback round $i"; done
[ "$(psql "${ROOT}/test_kp4" -Atc "$FN")" = "$A" ] && [ "$(psql "${ROOT}/test_kp4" -Atc "select count(*) from cron.job where jobname like 'kpi-auto-return%'")" = "0" ] || { echo "FAIL: rollback does not restore p3"; exit 1; }
run "$F" "install after rollback"; [ "$(psql "${ROOT}/test_kp4" -Atc "$FN")" = "$B" ] || { echo "FAIL: reinstall differs"; exit 1; }
echo "ROLLBACK OK"; echo "ALL KPI-P4 INSTALL CASES PASSED"
