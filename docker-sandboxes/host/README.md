# sbx-host

Host-side setup that keeps Docker sandboxes running without anyone starting
them by hand. It runs as systemd user units, so it doesn't need root.

- **`sbx-host-up.service`** runs once at boot. For each sandbox in the
  config, it creates the sandbox if it's missing (`sbx create`), then starts
  it detached (`sbx run -d --name`). The kit then starts
  `claude remote-control` inside it (see
  [../kits/general](../kits/general/README.md)).
- **`sbx-host-aws-creds.timer`** runs 2 minutes after boot and every 10
  minutes after that. It exports each configured AWS profile's credentials
  on the host and writes them into every configured sandbox's
  `~/.aws/credentials`.

## Setup

Requirements: Ubuntu (or another systemd Linux), `sbx` signed in for your
user, the AWS CLI v2 and `python3`.

1. Run `./install.sh`. The first time, it creates
   `~/.config/sbx-host/sbx-host.conf` from `sbx-host.conf.example`.
2. Edit the config: your sandboxes and AWS profiles.
3. Run `./install.sh` again to enable the units.
4. So they start at boot without anyone logging in, run once:
   `sudo loginctl enable-linger $USER`.
5. Start them now: `systemctl --user start sbx-host-up.service sbx-host-aws-creds.timer`.

## AWS credentials and SSO

On the host, set profiles up with `aws configure sso` and sign in with
`aws sso login`. Over SSH, use `aws sso login --profile <p> --use-device-code`
and approve it in any browser.

The CLI refreshes the role credentials on its own while the SSO session
lasts. When the SSO session expires, the timer's runs fail and say which
profile needs `aws sso login`. Nothing is written while any profile fails,
so sandboxes keep their last credentials until those expire. The SSO
session length is set in IAM Identity Center.

Credentials are passed to the sandbox over stdin, so they don't show up in
process lists, and the file is written with mode 600.

## Checking on it

```
systemctl --user status sbx-host-up.service sbx-host-aws-creds.timer
journalctl --user -u sbx-host-up -u sbx-host-aws-creds
sbx-host-up            # safe to run again at any time
sbx-host-aws-creds     # refresh credentials now
```

## Tests

`bash tests/run-tests.sh` runs the scripts against fake `sbx` and `aws`
commands.
