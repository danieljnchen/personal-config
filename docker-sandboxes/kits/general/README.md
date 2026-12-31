# DChen general kit
General sandbox kit (Kit spec v3) with OpenTofu, AWS CLI, and Node.js 24 (via fnm) installed.
Pushed to docker.io/danieljnchen/dchen-general-sbx

- `general.yaml` — kit descriptor (`schemaVersion: "3"`)
- `general.dockerfile` — recipe that builds the kit's image (replaces the old `images/general` image)
- `files/home/` — copied into `/home/agent`; `setup_sbx.sh` runs once at build time

The kit keeps the sandbox running after its last session disconnects
(`long-running@1`), and asks the runtime to restart it after a reboot where
supported (`auto-restart@1`, optional). To keep sandboxes and Remote Control
running across reboots, see [../../host](../../host/README.md).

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
