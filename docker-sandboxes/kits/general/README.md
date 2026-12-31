# DChen general kit
General sandbox kit (Kit spec v3) with OpenTofu, AWS CLI, and Node.js 24 (via fnm) installed.
Pushed to docker.io/danieljnchen/dchen-general-sbx

- `general.yaml` — kit descriptor (`schemaVersion: "3"`)
- `general.dockerfile` — recipe that builds the kit's image (replaces the old `images/general` image)
- `files/home/` — copied into `/home/agent`; `setup_sbx.sh` runs once at build time

The kit keeps the sandbox running after its last session disconnects
(`long-running@1`), and asks the runtime to restart it after a reboot where
supported (`auto-restart@1`, optional). To start sandboxes at boot and keep
their AWS credentials fresh, see [../../host](../../host/README.md).

## Remote Control

On every start, a startup hook runs `files/home/bin/remote-control.sh` in the
background. It keeps `claude remote-control` running in `~/workspace` with
`--permission-mode bypassPermissions`, restarting it if it exits, and logs to
`~/.local/state/remote-control.log`. To change the folder or arguments, or to
turn it off for one sandbox, set `RC_WORKDIR`, `RC_ARGS` or `RC_ENABLED=0` in
`~/.config/remote-control.env` inside the sandbox (see the script).

Before it can run unattended in a new sandbox, sign in to Claude there and
run `claude` once in `~/workspace` to answer the folder-trust prompt. Then
restart the sandbox, or run `bash ~/bin/remote-control.sh &`.

Example create command:
```
sbx create --name sb0 docker.io/danieljnchen/dchen-general-sbx:v0.5.0 .
```

Build and push the kit:
```
docker buildx build . -f general.yaml -t docker.io/danieljnchen/dchen-general-sbx:v0.5.0 --push
```

Override the Node.js version at build time with `--build-arg NODE_VERSION=<version>`.

Set GitHub secret:
```
sbx secret set github --command "pass-cli.exe item view --vault-name dchenstealth --item-title GitHubDChenStealthSandboxPAT --field Secret"
```
