#!/usr/bin/env bash
# Keep `claude remote-control` running, restarting it if it exits. The kit's
# startup hook runs this in the background on every sandbox start.
#
# Optional settings in ~/.config/remote-control.env:
#   RC_ENABLED=0      don't run Remote Control in this sandbox
#   RC_WORKDIR=...    folder to run it in (default: ~/workspace)
#   RC_ARGS=(...)     arguments for `claude remote-control`, as a bash array
#                     (default: --permission-mode bypassPermissions)
#
# Output goes to ~/.local/state/remote-control.log. To stop it until the
# next start: pkill -f remote-control.sh; pkill -f '^claude remote-control'
set -uo pipefail

RC_ENABLED=1
RC_WORKDIR=$HOME/workspace
RC_ARGS=(--permission-mode bypassPermissions)
conf=$HOME/.config/remote-control.env
# shellcheck source=/dev/null
[[ -r $conf ]] && source "$conf"
[[ $RC_ENABLED == 1 ]] || exit 0

export PATH=$HOME/.local/bin:$PATH
log_dir=$HOME/.local/state
mkdir -p "$log_dir" "$RC_WORKDIR"
exec >>"$log_dir/remote-control.log" 2>&1

# Only one copy at a time: startup hooks may run more than once.
exec 9>"$log_dir/remote-control.lock"
if ! flock -n 9; then
  echo "$(date -Is) another remote-control.sh is running; exiting"
  exit 0
fi

cd "$RC_WORKDIR" || exit 1
while true; do
  echo "$(date -Is) starting claude remote-control ${RC_ARGS[*]}"
  claude remote-control "${RC_ARGS[@]}"
  rc=$?
  echo "$(date -Is) claude remote-control exited ($rc); restarting in 10s"
  sleep 10
done
