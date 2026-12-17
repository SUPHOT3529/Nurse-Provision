#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -lt 1 ]; then
  echo "Usage: $0 <repo_root> [--self-test]" >&2
  exit 2
fi

REPO_ROOT="$(cd "$1" && pwd)"
SELF_TEST="${2:-}"

check_repo() {
  local dir="$1"

  # G1: base_manifest_891.sha256
  if ! (cd "$dir" && sha256sum -c --quiet tests/base_manifest_891.sha256 >/dev/null 2>&1); then
    echo "PROTECTED_FAIL manifest"
    return 1
  fi

  # G2: audit.yml without the 2 allowed WO-4 steps must match base 891 (WO-4 · Reviewer) sha256
  local ay_sha
  ay_sha="$(cd "$dir" && awk -v n1="      - name: Negative bug-catching test (AF-01 / AF-02 against Reference/index_890_5bdadff.html)" -v n2="      - name: Negative bug-catching test (AF-04 full install omitting part1_a11_active_role_2569-12.sql)" '/^      - name: /{skip=($0==n1||$0==n2)} /^  [a-z]/{skip=0} !skip' .github/workflows/audit.yml | sha256sum | awk '{print $1}')"
  if [ "$ay_sha" != "0c5d8c31cefcb6f48e21be054c65b5e0df1bf71ed52612a20a536e5ff63663af" ]; then
    echo "PROTECTED_FAIL audit.yml"
    return 1
  fi

  # G3: head -n 303 tests/_run_all.sh must match base 891 (WO-4 · Reviewer) sha256
  local ra_sha
  ra_sha="$(cd "$dir" && head -n 303 tests/_run_all.sh | sha256sum | awk '{print $1}')"
  if [ "$ra_sha" != "4b059d31e0b6a6be94a46ce71a79cd7be85f3beabe59d9d3691a87d2a7310cb2" ]; then
    echo "PROTECTED_FAIL _run_all.sh head303"
    return 1
  fi

  # G4: all checks passed
  echo "PROTECTED BLOCKS OK"
  return 0
}

if [ "$SELF_TEST" = "--self-test" ]; then
  TMP_DIR="$(mktemp -d)"
  trap 'rm -rf "$TMP_DIR"' EXIT

  # Case 1: delete first "            for eng in chromium webkit; do" in audit.yml -> PROTECTED_FAIL audit.yml
  rm -rf "$TMP_DIR/c1" && cp -a "$REPO_ROOT" "$TMP_DIR/c1"
  awk '!done && $0=="            for eng in chromium webkit; do"{done=1; next} {print}' "$TMP_DIR/c1/.github/workflows/audit.yml" > "$TMP_DIR/c1/.github/workflows/audit.yml.tmp"
  mv "$TMP_DIR/c1/.github/workflows/audit.yml.tmp" "$TMP_DIR/c1/.github/workflows/audit.yml"
  set +e
  OUT1="$(check_repo "$TMP_DIR/c1" 2>&1)"
  RC1=$?
  set -e
  if [ "$RC1" -eq 0 ] || ! echo "$OUT1" | grep -q "PROTECTED_FAIL audit.yml"; then
    echo "SELF_TEST_FAIL case1 rc=$RC1 out=$OUT1" >&2
    exit 1
  fi

  # Case 2: prepend '#' to line 114 of tests/_run_all.sh -> PROTECTED_FAIL _run_all.sh head303
  rm -rf "$TMP_DIR/c2" && cp -a "$REPO_ROOT" "$TMP_DIR/c2"
  sed -i '114s/^/#/' "$TMP_DIR/c2/tests/_run_all.sh"
  set +e
  OUT2="$(check_repo "$TMP_DIR/c2" 2>&1)"
  RC2=$?
  set -e
  if [ "$RC2" -eq 0 ] || ! echo "$OUT2" | grep -q "PROTECTED_FAIL _run_all.sh head303"; then
    echo "SELF_TEST_FAIL case2 rc=$RC2 out=$OUT2" >&2
    exit 1
  fi

  # Case 3: append 1 space to end of setup.sql -> PROTECTED_FAIL manifest
  rm -rf "$TMP_DIR/c3" && cp -a "$REPO_ROOT" "$TMP_DIR/c3"
  printf ' ' >> "$TMP_DIR/c3/setup.sql"
  set +e
  OUT3="$(check_repo "$TMP_DIR/c3" 2>&1)"
  RC3=$?
  set -e
  if [ "$RC3" -eq 0 ] || ! echo "$OUT3" | grep -q "PROTECTED_FAIL manifest"; then
    echo "SELF_TEST_FAIL case3 rc=$RC3 out=$OUT3" >&2
    exit 1
  fi

  echo "PROTECTED BLOCKS SELF-TEST OK"
  exit 0
fi

check_repo "$REPO_ROOT"
