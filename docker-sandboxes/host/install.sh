#!/usr/bin/env bash
# Install the sbx-host scripts and systemd user units for the current user.
# Safe to run again after pulling changes. Doesn't need root.
set -euo pipefail
src=$(cd "$(dirname "$0")" && pwd)
bin=$HOME/.local/bin
units=${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user
conf_dir=${XDG_CONFIG_HOME:-$HOME/.config}/sbx-host

mkdir -p "$bin" "$units" "$conf_dir"
install -m 755 "$src"/bin/sbx-host-up "$src"/bin/sbx-host-aws-creds "$bin"/
install -m 644 "$src"/bin/sbx-host-lib.sh "$bin"/
install -m 644 "$src"/systemd/* "$units"/

if [[ ! -e $conf_dir/sbx-host.conf ]]; then
  install -m 600 "$src"/sbx-host.conf.example "$conf_dir"/sbx-host.conf
  echo "Created $conf_dir/sbx-host.conf: edit it, then run this script again."
  exit 0
fi

systemctl --user daemon-reload
systemctl --user enable sbx-host-up.service sbx-host-aws-creds.timer
echo "Installed and enabled sbx-host-up.service and sbx-host-aws-creds.timer."

if [[ $(loginctl show-user "$USER" --property=Linger --value 2>/dev/null) != yes ]]; then
  echo "To start them at boot without logging in, run once: sudo loginctl enable-linger $USER"
fi
echo "Start now with: systemctl --user start sbx-host-up.service sbx-host-aws-creds.timer"
