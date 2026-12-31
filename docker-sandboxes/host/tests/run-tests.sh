#!/usr/bin/env bash
# Tests for the sbx-host scripts, using fake sbx, aws, tmux and pgrep
# commands. Run: bash tests/run-tests.sh
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
pass=0 fail=0
check() { # check DESCRIPTION COMMAND...
  if "${@:2}"; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL: $1"; [[ -n ${KEEP:-} ]] && sed "s/^/    /" "$T/log"; fi
}

setup() {
  T=$(mktemp -d)
  mkdir -p "$T/bin" "$T/inner" "$T/homes"
  export T SBX_HOST_CONF="$T/sbx-host.conf"
  : > "$T/sandboxes"; : > "$T/log"
  # Fake sbx: records calls; `exec` runs the command locally with a
  # per-sandbox HOME and the fake tmux/pgrep first on PATH.
  cat > "$T/bin/sbx" <<'SBX'
#!/usr/bin/env bash
{ printf "sbx %s" "$*" | tr "\n" " "; echo; } >> "$T/log"
case $1 in
  ls) [[ -f $T/sbx-down ]] && exit 1
      python3 -c 'import json,sys; print(json.dumps({"sandboxes":[{"name":n} for n in open(sys.argv[1]).read().split()]}))' "$T/sandboxes" ;;
  create) shift; while [[ $1 == --* ]]; do [[ $1 == --name ]] && { echo "$2" >> "$T/sandboxes"; shift; }; shift; done ;;
  run) ;;
  exec) shift; [[ $1 == -i ]] && shift; name=$1; shift
        mkdir -p "$T/homes/$name"
        HOME="$T/homes/$name" PATH="$T/inner:$PATH" "$@" ;;
esac
SBX
  cat > "$T/inner/tmux" <<'TMUX'
#!/usr/bin/env bash
echo "tmux $*" >> "$T/log"
[[ $1 == has-session ]] && [[ -f $T/tmux-has ]] && exit 0
[[ $1 == has-session ]] && exit 1
exit 0
TMUX
  printf '#!/bin/sh\n[ -f "$T/rc-running" ]\n' > "$T/inner/pgrep"
  cat > "$T/bin/aws" <<'AWS'
#!/usr/bin/env bash
# aws configure export-credentials --profile P --format process
p=$4
[[ -f $T/expired-$p ]] && { echo "Error loading SSO Token: Token for $p does not exist" >&2; exit 255; }
echo "{\"Version\":1,\"AccessKeyId\":\"AKIA$p\",\"SecretAccessKey\":\"secret$p\",\"SessionToken\":\"tok$p\",\"Expiration\":\"2027-01-01T00:00:00Z\"}"
AWS
  chmod +x "$T/bin/"* "$T/inner/"*
  export PATH="$T/bin:$PATH"
}

# --- sbx-host-up ---
setup
cat > "$SBX_HOST_CONF" <<CONF
# comment line
sandbox sb0 $T/ws0 kit:v1   # trailing comment
sandbox sb1 $T/ws1 kit:v1
remote-control sb0 /home/agent/work --permission-mode bypassPermissions --name sb0-rc
CONF
echo sb0 > "$T/sandboxes"
out=$("$here/bin/sbx-host-up" 2>&1); rc=$?
check "up exits 0" test $rc -eq 0
check "existing sb0 not recreated" bash -c '! grep -q "create .*--name sb0" "$T/log"'
check "missing sb1 created with kit and workspace" grep -q "sbx create --no-input --no-progress --name sb1 kit:v1 $T/ws1" "$T/log"
check "workspace dir made" test -d "$T/ws1"
check "both started detached" bash -c '[[ $(grep -c "sbx run --no-input -d --name sb[01]" "$T/log") == 2 ]]'
check "remote-control only in sb0" bash -c '! grep -q "sbx exec sb1" "$T/log"'
check "tmux started with workdir and args" grep -q "^tmux new-session -d -s remote-control -c /home/agent/work bash -lc" "$T/log"
check "args passed through" grep -q "^tmux new-session .* remote-control --permission-mode bypassPermissions --name sb0-rc$" "$T/log"

: > "$T/log"; touch "$T/tmux-has"
"$here/bin/sbx-host-up" >/dev/null 2>&1
check "no second tmux session if one exists" bash -c '! grep -q "^tmux new-session" "$T/log"'
rm "$T/tmux-has"; touch "$T/rc-running"; : > "$T/log"
"$here/bin/sbx-host-up" >/dev/null 2>&1
check "no tmux session if remote-control already runs elsewhere" bash -c '! grep -q "^tmux new-session" "$T/log"'

setup
echo "sandbox sb0 $T/ws0 kit:v1" > "$SBX_HOST_CONF"; touch "$T/sbx-down"
out=$(SBX_HOST_WAIT_TRIES=1 "$here/bin/sbx-host-up" 2>&1); rc=$?
check "up fails when sbx never responds" test $rc -eq 1
check "explains sbx not responding" grep -q "isn't responding" <<<"$out"

setup
rm -f "$SBX_HOST_CONF"
"$here/bin/sbx-host-up" >/dev/null 2>&1; rc=$?
check "up fails without config" test $rc -eq 1

# --- sbx-host-aws-creds ---
setup
cat > "$SBX_HOST_CONF" <<CONF
sandbox sb0 $T/ws0 kit:v1
sandbox sb1 $T/ws1 kit:v1
aws-profile prod
aws-profile dev
CONF
"$here/bin/sbx-host-aws-creds" 2>/dev/null; rc=$?
check "creds exits 0" test $rc -eq 0
f="$T/homes/sb1/.aws/credentials"
check "creds written to sb1" test -f "$f"
check "both profiles present" bash -c 'grep -q "^\[prod\]" "$0" && grep -q "^\[dev\]" "$0"' "$f"
check "session token present" grep -q "aws_session_token = tokprod" "$f"
check "creds file is mode 600" test "$(stat -c %a "$f")" = 600
check "creds not on any command line" bash -c '! grep -q secretprod "$T/log"'
before=$(cat "$f")
touch "$T/expired-dev"
out=$("$here/bin/sbx-host-aws-creds" 2>&1); rc=$?
check "creds fails when a profile is expired" test $rc -eq 1
check "says to run sso login" grep -q "aws sso login --profile dev --use-device-code" <<<"$out"
check "old creds left in place on failure" test "$(cat "$f")" = "$before"

[[ -n ${KEEP:-} ]] && echo "last tmp: $T"
echo "passed $pass, failed $fail"
(( fail == 0 ))
