#!/usr/bin/env bash
# Tests for the sbx-host scripts (fake sbx and aws commands) and the general
# kit's remote-control.sh (fake claude). Run: bash tests/run-tests.sh
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
pass=0 fail=0
check() { # check DESCRIPTION COMMAND...
  if "${@:2}"; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL: $1"; [[ -n ${KEEP:-} ]] && sed "s/^/    /" "$T/log"; fi
}

setup() {
  T=$(mktemp -d)
  mkdir -p "$T/bin" "$T/homes"
  export T SBX_HOST_CONF="$T/sbx-host.conf"
  : > "$T/sandboxes"; : > "$T/log"
  # Fake sbx: records calls; `exec` runs the command locally with a
  # per-sandbox HOME.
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
        HOME="$T/homes/$name" "$@" ;;
esac
SBX
  cat > "$T/bin/aws" <<'AWS'
#!/usr/bin/env bash
# aws configure export-credentials --profile P --format process
p=$4
[[ -f $T/expired-$p ]] && { echo "Error loading SSO Token: Token for $p does not exist" >&2; exit 255; }
echo "{\"Version\":1,\"AccessKeyId\":\"AKIA$p\",\"SecretAccessKey\":\"secret$p\",\"SessionToken\":\"tok$p\",\"Expiration\":\"2027-01-01T00:00:00Z\"}"
AWS
  chmod +x "$T/bin/"*
  export PATH="$T/bin:$PATH"
}

# --- sbx-host-up ---
setup
cat > "$SBX_HOST_CONF" <<CONF
# comment line
sandbox sb0 $T/ws0 kit:v1   # trailing comment
sandbox sb1 $T/ws1 kit:v1
CONF
echo sb0 > "$T/sandboxes"
out=$("$here/bin/sbx-host-up" 2>&1); rc=$?
check "up exits 0" test $rc -eq 0
check "existing sb0 not recreated" bash -c '! grep -q "create .*--name sb0" "$T/log"'
check "missing sb1 created with kit and workspace" grep -q "sbx create --no-input --no-progress --name sb1 kit:v1 $T/ws1" "$T/log"
check "workspace dir made" test -d "$T/ws1"
check "both started detached" bash -c '[[ $(grep -c "sbx run --no-input -d --name sb[01]" "$T/log") == 2 ]]'
check "up never execs into a sandbox" bash -c '! grep -q "sbx exec" "$T/log"'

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

# --- kit: remote-control.sh ---
rc_script="$here/../kits/general/files/home/bin/remote-control.sh"
rc_setup() {
  setup
  export HOME="$T/home"; mkdir -p "$HOME/.local/bin"
  # Fake claude: records its folder and args, then exits so the loop restarts.
  printf '#!/bin/sh\necho "$PWD $*" >> "$T/claude-calls"; exit 3\n' > "$HOME/.local/bin/claude"
  chmod +x "$HOME/.local/bin/claude"
  : > "$T/claude-calls"
}
rc_setup
(timeout 2 bash "$rc_script")
check "default: runs in ~/workspace with bypassPermissions" grep -qx "$HOME/workspace remote-control --permission-mode bypassPermissions" "$T/claude-calls"
check "logs to ~/.local/state" grep -q "exited (3); restarting" "$HOME/.local/state/remote-control.log"

rc_setup
mkdir -p "$HOME/.config"
printf 'RC_WORKDIR=%s\nRC_ARGS=(--name "my rc")\n' "$T/elsewhere" > "$HOME/.config/remote-control.env"
(timeout 2 bash "$rc_script")
check "config sets folder and args" grep -qx "$T/elsewhere remote-control --name my rc" "$T/claude-calls"

rc_setup
mkdir -p "$HOME/.config"; echo RC_ENABLED=0 > "$HOME/.config/remote-control.env"
timeout 2 bash "$rc_script"; rc=$?
check "RC_ENABLED=0 exits at once" test $rc -eq 0
check "RC_ENABLED=0 never runs claude" test ! -s "$T/claude-calls"

rc_setup
(timeout 3 bash "$rc_script") & first=$!
sleep 0.5
timeout 2 bash "$rc_script"; rc=$?
wait $first
check "second copy exits at once while one runs" test $rc -eq 0
check "second copy notes it" grep -q "another remote-control.sh is running" "$HOME/.local/state/remote-control.log"

[[ -n ${KEEP:-} ]] && echo "last tmp: $T"
echo "passed $pass, failed $fail"
(( fail == 0 ))
