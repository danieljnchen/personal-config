# Shared helpers for the sbx-host scripts. Source this file; don't run it.

SBX_HOST_CONF="${SBX_HOST_CONF:-${XDG_CONFIG_HOME:-$HOME/.config}/sbx-host/sbx-host.conf}"

log() { printf '%s\n' "$*" >&2; }

# Print the config's lines of one kind, without the kind word and comments.
conf_lines() {
  local kind=$1
  if [[ ! -r $SBX_HOST_CONF ]]; then
    log "sbx-host: config not found: $SBX_HOST_CONF"
    return 1
  fi
  sed -e 's/#.*//' -e 's/[[:space:]]*$//' "$SBX_HOST_CONF" |
    awk -v k="$kind" '$1 == k { sub(/^[[:space:]]*[^[:space:]]+[[:space:]]+/, ""); print }'
}

# Names of the sandboxes sbx knows about, one per line.
sbx_names() {
  sbx ls --json | python3 -c '
import json, sys
for s in json.load(sys.stdin).get("sandboxes", []):
    print(s["name"])'
}
