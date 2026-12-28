# skipper: symptom, checks, fix

This file covers Skipper apps: the `skipper` command and `mctl app` (they are the same commands), the Skipper tools of the MCP server, and the web console.
It covers the compose file, the pool, the host budget, releases, preview, rollback, the registry, secrets, GitHub deploys and app limits.
Placeholders: `<pool>` (pool name or ID), `<org-id>` (organization), `<app>` (app name), `<N>` (release number), `<service>` (service name in the compose file).
Several organizations: add `--org <org-id>` to every `mctl` line (SKILL.md Rule 4).
Texts are for mctl 0.34.0. A line marked UNTESTED was not run against a live pool.

Exit codes of `mctl app`: 0 done. 1 error or failed release. 2 usage error. 3 sign-in or access refused. 4 not found. 5 not finished (release in flight, URL not ready, timeout).
An issue line has this shape: `code (field): what was found; what to do. Run: command`.
`mctl app` needs mctl 0.33.1 or later. Install or update: `pipx install multicloud-cli`.

| Case | You see (first sign) | Door |
|---|---|---|
| S12 | Public app answers `403` and `Forbidden: invalid Host header "<name>"` | curl, mctl |
| S120 | `No compose.yaml here` or `No such compose file` (exit 2) | mctl, skipper |
| S121 | `mctl app doctor` or `up` shows stops, `N services ok, N notices, N stops` | mctl, skipper, MCP |
| S122 | `app/pool-required`, `app/pool-mismatch`, `pool/kind-unsupported`, `pool/hibernated`, `pool/not-encrypted` | mctl, skipper, MCP |
| S123 | `pool/knative-not-ready` | mctl, skipper, MCP |
| S124 | `url/host-budget` (10 new hosts per organization per 7 days) | mctl, skipper, MCP |
| S125 | `url/host-taken`, `url/host-name-invalid`, `url/ingress-disabled`, `url/edge-not-approved` | mctl, skipper |
| S126 | `Error: release <N> of <app> failed: <code> (<outcome>)` | mctl, skipper, MCP |
| S127 | Release is live but the URL is not ready; `release/url-not-ready`, `release/timeout`, `release/no-answer` | mctl, skipper |
| S128 | `image/pull-denied` and other `image/*` findings; `tier/private-image`; `registry/*`; `release/image-pull-failed` | mctl, skipper, MCP |
| S129 | `secret/not-set` and secret name or size errors | mctl, skipper, MCP |
| S130 | `release/in-flight`, `release/rate-limited`, `release/org-in-flight`, `release/too-large`, `app/limit` | mctl, skipper, MCP |
| S131 | Preview and promote errors: `release/preview-needs-live`, `release/no-preview` | mctl, skipper, MCP |
| S132 | Rollback errors: `release/no-rollback-target`, `release/outside-window`, `release/image-gone` | mctl, skipper, MCP |
| S133 | GitHub deploy refused: `github/trust-paused`, `auth/github-not-trusted` | mctl, GitHub Actions |
| S134 | `app/not-found`, `app/name-mismatch`, `request/invalid-app-name` | mctl, skipper, MCP |
| S135 | `mctl app logs` errors: `app/no-release`, `service/not-found`, `logs/too-many-followers` | mctl, skipper, MCP |
| S136 | Deploy refused for credentials: `auth/key-missing`, `auth/key-invalid`, `auth/scope-missing` (exit 3) | mctl, skipper, MCP |

Other areas:
- Sign-in, organization and API key problems: see reference/access.md (S1).
- Payment gate (`deploy/payment-gate`): see reference/quota-billing.md.
- Knative on a pool and pool status: see reference/pools.md.
- Extend pools: see reference/extend.md.
- MCP, web console and plugin problems that are not about a Skipper app: see reference/mcp-console.md.

---

## S12 Public app answers 403 `invalid Host header`

**You see** (door: curl or the browser; `mctl app logs`): a public Skipper or Knative app deploys, can show as ready, and answers `403` on its public URL.
Knative's proxy runs next to the app and calls it on `127.0.0.1`, with a `Host` header that is not a local name.
Go MCP servers refuse exactly that (DNS rebinding protection): the official `github.com/modelcontextprotocol/go-sdk` 1.4.0 and later (SSE: 1.6.0 and later) and `github.com/mark3labs/mcp-go` 0.56.0 and later.
Other servers can have a similar `Host` check.

**Check**

```bash
curl -sS -i -X POST https://<public-host>/<mcp-path> \
  -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' \
  -d '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"check","version":"1"}}}'  # UNTESTED against a pool
mctl app logs --json --tail 200  # UNTESTED against a pool. Skipper app, in the folder of the app
```

**Bad:** `403` and `Forbidden: invalid Host header "<name>"`. `<name>` is the `Host` that the app received: the public host name, or an internal name that ends in `.svc.cluster.local` (the exact pattern can differ).
A `403` without this text can be the app's own sign-in rule: read the app log before you change anything.

**Cause:** the app checks the `Host` header against a list of its own and the list lacks the public name or the internal name.

**Fix** (a change in the customer's code; ask first). Set in the `environment` of the Compose service (Knative: `env` of the container): `PUBLIC_HOST` = the public host name without `https://`, and `INTERNAL_HOST` = the exact `Host` name that the app received (it is in the 403 text).
Allow both: which one the app receives depends on the platform version of the pool.
Set both variables: an unset one puts an empty name in the list, and the app then answers 403 to every real request, as it did before.
Add the service name (below `mcp`) if other services in the pool call the app.

mcp-go 1.6.0 and later:

```go
h := server.NewStreamableHTTPServer(s, server.WithAllowedHosts(
  os.Getenv("PUBLIC_HOST"), os.Getenv("INTERNAL_HOST"), "mcp"))
// SSE transport: server.WithSSEAllowedHosts
```

Official go-sdk (it has no list of allowed hosts): turn its check off and add your own list.

```go
h := mcp.NewStreamableHTTPHandler(getServer, // SSE transport: set the same field in mcp.SSEOptions (UNTESTED)
  &mcp.StreamableHTTPOptions{DisableLocalhostProtection: true})
log.Fatal(http.ListenAndServe(":"+os.Getenv("PORT"),
  onlyHosts(h, os.Getenv("PUBLIC_HOST"), os.Getenv("INTERNAL_HOST"), "mcp")))

func onlyHosts(next http.Handler, allowed ...string) http.Handler {
  return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
    host, _, err := net.SplitHostPort(r.Host)
    if err != nil {
      host = r.Host // no port
    }
    if host == "" || !slices.Contains(allowed, host) { // "" also when a variable is not set
      http.Error(w, "forbidden host", http.StatusForbidden)
      return
    }
    next.ServeHTTP(w, r)
  })
}
```

mcp-go 0.56.0 to 1.5.x: upgrade, or use `server.WithDisableLocalhostProtection(true)` (SSE: `server.WithSSEDisableLocalhostProtection(true)`) with `onlyHosts`. Never turn a check off without a list of your own.

An image that the customer cannot change: go-sdk reads `MCPGODEBUG=disablelocalhostprotection=1` from the environment (this removes the protection; say so).
Tested with 1.7.0 only. Versions 1.4.0 to 1.7.x have it; 1.8.0 and later do not (UNTESTED). For other versions, escalate.

Then deploy again (Skipper: `mctl app up --json`; the `mctl app` commands need mctl 0.33.1 or later) and run the check again.

**Escalate:** the app log shows no refused request, or the `403` stays although the quoted name is in the list.

```bash
scripts/support-bundle.sh --app <app> --no-cluster
```

Add the `403` response headers and body (no tokens), the Go module version of the MCP library, and the name that the `403` text quotes.

---

## S120 `mctl app` or `skipper` runs outside the compose folder

**You see** (door: mctl, skipper; exit 2):
- `Error: No compose.yaml here. Run in the folder of your compose file, or pass --file FILE.`
- `Error: No compose.yaml here, so mctl does not know the app. Pass --app NAME, or run in the folder of your compose file.`
- `Error: No such compose file: <path>`
- `Error: Could not find an app name. Pass --app NAME.`

**Check**

```bash
pwd && ls compose.yaml compose.yml docker-compose.yaml docker-compose.yml   # good: one of the four names exists in this folder; bad: "No such file" for all four
mctl app ps --all-apps --json                                               # good: lists your apps and their names
```

**Cause:** the command looks for the compose file in the current folder only. The app name comes from `--app`, else the `name:` key of the compose file, else the folder name. A command that needs no compose file (`ps`, `releases`, `logs`, `promote`, `rollback`, `down`, `secret`) still needs `--app` when no compose file is here.

**Fix:** change to the folder of the compose file, or pass the file and the name. This changes no state.

```bash
mctl app ps --app <app>
mctl app doctor --file <path-to>/compose.yaml --app <app>
```

**Escalate:** no. This is a usage error. If the file exists and the error stays, send the output of `mctl --version` and `ls -la` of the folder to support@multicloud.io.

---

## S121 `doctor` or `up` stops on the compose file

**You see** (door: mctl, skipper, MCP tool `check_app`): the summary line `N services ok, N notices, N stops`, exit 1. Each finding has the shape `<code> (<field>): <found>; <fix>. Run: <command>`.
Stop codes (the file cannot deploy):
- File and keys: `compose/key-unsupported`, `compose/no-services`, `compose/configs-unsupported`, `compose/run-once-unsupported`, `compose/unknown-key`, `compose/not-yaml`.
- Not resolved: `compose/variable-unresolved`, `compose/include-unresolved`, `compose/env-file-unresolved`, `compose/extends-unresolved`, `compose/not-resolved`.
- Mounts and state: `mount/host-path`, `state/database-image`, `state/named-volume`.
- Public service and ports: `net/public-ambiguous`, `net/public-not-http`, `net/public-no-port`, `net/public-many-ports`, `net/port-env-mismatch`, `net/port-range-too-wide`, `net/port-reserved` (reserved ports: 8008, 8012, 8013, 8022, 9090, 9091).
- Names: `name/service-not-dns`, `name/label-too-long`, `name/reserved`, `app/name-invalid`.
- Images and security: `image/missing-for-build`, `image/registry-token-expires`, `security/privileged`.
- Skipper keys: `skipper/public-unknown-service`, `skipper/scale-invalid`, `resources/value-invalid`.
- `internal/compiler-error` (a fault of the platform).

Notices do not stop a release. The common ones: `net/no-public-service` (no URL will exist), `net/localhost-reference` (a service calls another through `localhost`), `secret/literal-in-environment` (a secret value is in the file), `secret/not-checked` (doctor knew no app name, or the file needs stored secrets it could not check) and `image/pool-rules-not-checked` (doctor ran without `--pool`).

**Check** (read-only; `up --dry-run` runs every release check and applies nothing)

```bash
mctl app doctor --json                        # good: stops is 0; bad: a finding with code, field and fix
mctl app doctor --pool <pool> --json          # adds the pool registry rules
docker compose config >/dev/null && echo ok   # good: ok; bad: a variable or include error
mctl app up --dry-run --pool <pool>           # good: no stop; no release is made
```

**Cause:** the compose file uses a feature that Skipper does not run, or Skipper cannot decide what the file means. Examples: a database image or a named volume (Skipper stores no durable state), a host path mount, privileged mode, two public services, a port in the reserved list, or a `${VAR}` that no value resolves. Without Docker, `mctl` reads the raw file and stops on every variable, include and env file.

**Fix** (a change in the compose file; no change of platform state): follow the `fix` text of each stop, then run `mctl app doctor` again. Typical changes:
- State: use an external database and store its URL as a secret (see S129).
- Public service: mark exactly one service public and give its port.
- Variables: install Docker, or resolve the values before you run the command. Pass `--raw` only to read the file as plain text.
- Security: use a numeric non-root `user:`.
- `image/missing-for-build`: a service has `build:` and no `image:`. Skipper never builds. Build the image for `linux/amd64` and `linux/arm64`, push it to a registry, and name it in `image:`. The `skipper-deploy` skill, section "Get an image", gives the steps.

**Escalate:** `internal/compiler-error`, or a stop whose `fix` you followed comes back after three rounds.

```bash
scripts/support-bundle.sh --app <app> --no-cluster
```

Add the output of `mctl app doctor --json` and the compose file with secret values removed.

---

## S122 The pool does not take the app

**You see** (door: mctl, skipper, MCP tools `deploy_app` and `check_app`). One of these codes in the issue line:
- `app/pool-required` (HTTP 422): the organization has several pools and the command has no `--pool`.
- `app/pool-mismatch` (409): the app is bound to another pool. An app binds to the pool of its first release.
- `pool/kind-unsupported` (422): `a pool of type '<x>'`. The fix text says to use a Multicloud Kubernetes Engine pool. An Extend pool or a CI pool cannot host Skipper.
- `pool/hibernated`: the pool is asleep.
- `pool/not-encrypted`: the pool is not in state `ENCRYPTED` yet.
- `pool/not-found`: no pool has that name or ID.
- `pool/deployer-not-ready`, `pool/read-not-bound`, `pool/unreachable`, `pool/secret-rejected`: the pool is not ready to take the release now (text not exact).

**Check**

```bash
mctl pool list                  # good: your pool has TYPE kubernetes and STATUS running; bad: TYPE extend or ci, or STATUS hibernated
mctl pool show <pool>           # good: Type kubernetes, Status running; bad: Hibernated since ... (a reason is shown)
mctl app ps --app <app>         # shows the pool the app is bound to
```

**Cause:** Skipper runs only on a pool of type `kubernetes`. The app needs one awake and encrypted pool, and it keeps the pool of its first release.

**Fix:**
- `app/pool-required`: add `--pool <pool>` to the command.
- `app/pool-mismatch`: use the pool of the app (`mctl app ps --app <app>`). To move an app to a pool in your own cloud account, load the skill `skipper-own-cloud`: it deploys the app under a new name on the other pool, then switches users and workers. In GitHub Actions, set `SKIPPER_POOL_ID` to the pool of the app (see S133).
- `pool/kind-unsupported`: use a pool of type `kubernetes`. Ask first: `mctl pool create --type kubernetes ...` creates a pool and starts cost. For Extend, see reference/extend.md.
- `pool/hibernated`: Ask first: `mctl pool wake <pool> --wait` changes the pool state and starts cost. If the pool does not wake, see reference/extend.md S4 (slow wake) or reference/pools.md S83.
- `pool/not-encrypted`: wait until `mctl pool show <pool> --json` shows `"encryption_at_rest": true` under `managed`, then run the command again.
- `pool/deployer-not-ready`, `pool/unreachable`, `pool/secret-rejected`: wait one minute and run the command again.

**Escalate:** one of the last three codes stays for more than 15 minutes on a pool that `mctl pool show <pool>` shows as running.

```bash
scripts/support-bundle.sh --pool <pool> --app <app> --no-cluster
```

Add the full issue line.

---

## S123 `pool/knative-not-ready`

**You see** (door: mctl, skipper, MCP tool `deploy_app`; HTTP 409): `pool/knative-not-ready`. The fix text says to enable the Knative add-on on the pool and wait until it is ready, then run the command again.

**Check**

```bash
mctl pool knative <pool>        # good: "Knative on", state ready; bad: "Knative off", or a state that is not ready
```

(The MCP tool `get_pool_knative` shows the same.)

**Cause:** Skipper runs each service as a Knative service. The pool must have the Knative add-on on, and its state must be ready.

**Fix:** Ask first. This changes the pool.

```bash
mctl pool knative <pool> --on
mctl pool knative <pool>        # run again until the state is ready, then run the deploy command again
```

The MCP tool `set_pool_knative` does the same. The `--off` option is refused while Knative services exist.
If the state does not become ready, see reference/pools.md.

**Escalate:** the state is not ready 20 minutes after `--on`.

```bash
scripts/support-bundle.sh --pool <pool> --app <app> --no-cluster
```

---

## S124 `url/host-budget`: too many new host names

**You see** (door: mctl, skipper, MCP; HTTP 429 with `Retry-After`):

```
url/host-budget (services): no host name (INGRESS_BUDGET); wait <N> seconds, then run the command again
```

The platform variant says `no host name (url/platform-host-budget)`. The longer explanation text of the platform is not shown in the issue line (text not exact).

**Check**

```bash
mctl app ps --all-apps          # lists your apps (APP, POOL, LIVE, LATEST); count them
mctl app releases --app <app>   # shows how often you made new service names
```

**Cause:** each new public service gets a host name `<service>-<app>`. One organization can create 10 new host names in 7 days (default; your error line shows the real wait). Names that you deleted still count for the 7 days, because `mctl app down` keeps the host name reserved. A second limit is shared by all organizations on the platform.

**Fix:** wait the number of seconds in the issue line, then run the command again. This changes no state.
To avoid the limit: keep service names and app names stable between releases, do not use throwaway app names for tests, and do not run `mctl app down` followed by `mctl app up` with new names. Re-use an existing app and release a new version instead.

**Escalate:** you need more than 10 new names in 7 days for a real reason, or the platform variant (`url/platform-host-budget`) stays after the wait.

```bash
scripts/support-bundle.sh --app <app> --no-cluster
```

Add the issue line, the number of apps you created in the last 7 days, and why you need them.

---

## S125 Other host name refusals

**You see** (door: mctl, skipper; the fix text says to change the service or app name or the pool setting named by the code):
- `url/host-taken` (409): the host name is reserved. Reasons: it belongs to a deleted app, or it is already in use by another app or pool. After `mctl app down`, the same `<service>-<app>` name cannot be used again on that pool.
- `url/host-name-invalid`: the host `<service>-<app>` must have 1 to 30 lowercase letters, digits or hyphens, and no blocked word. (text not exact; the catalog text says the names make a host name over 30 characters or with a blocked word)
- `url/ingress-disabled`: public URLs are off for the pool.
- `url/edge-not-approved`, `url/edge-unavailable`: the public edge of the pool is not ready for the organization.
- `url/host-failed`: the platform could not bind the host name.

**Check**

```bash
mctl app ps --all-apps          # good: the name is not used by another app; bad: an app with the same service name
mctl pool show <pool>           # good: Status running
```

**Cause:** the host name is built from the service name and the app name, and the platform checks it against its rules and against reserved names.

**Fix:** change the service name or the app name in the compose file so that `<service>-<app>` has at most 30 characters and is new, then deploy again. A new name can use host budget (see S124). For `url/ingress-disabled`, `url/edge-not-approved` and `url/edge-unavailable`, there is no customer fix.

**Escalate:** `url/ingress-disabled`, `url/edge-not-approved`, `url/edge-unavailable`, or `url/host-failed` after a second try.

```bash
scripts/support-bundle.sh --pool <pool> --app <app> --no-cluster
```

---

## S126 Release failed

**You see** (door: mctl, skipper, MCP tool `get_app_release`; exit 1):

```
Error: release <N> of <app> failed: <error_code> (<outcome>)
```

`<outcome>` is for example `reverted`: the app runs on the release that was live before. `mctl app releases` shows the same code in the column ERROR.

**Check**

```bash
mctl app releases --app <app>        # bad: STATE failed, with a code in ERROR
mctl app releases <N> --app <app>    # one release
mctl app ps --app <app>              # which release is live now
mctl app logs --app <app> --since 15m --tail 100   # read it yourself; do not paste it into a bundle
```

**Cause** (by code):
- `release/crash-loop`, `release/service-exited`: the container starts and stops. Read the log; fix the start command or its configuration.
- `release/container-config-error`: check the environment and the secrets of the service. On a pool you do not own, the image also needs a numeric non-root `USER`, or `user:` in the compose file.
- `release/image-pull-failed`: the pool cannot pull the image (wrong tag, private image, registry down). See S128.
- `release/image-gone`: the image no longer exists. Push it again, or deploy a release whose image still exists.
- `release/pod-rejected`: the pool refuses the pod. A pod that asks for host access never runs. Only a pool you own takes a pod that may run as root.
- `release/render-failed` (reason `root-user`): the service needs a non-root `user:`, or a pool that you own.
- `release/progress-deadline`, `release/deadline`, `release/revision-failed`: the service did not become ready in time.
- `release/apply-rejected`, `release/name-taken`: the pool refused an object. For `name-taken`, rename the service in the compose file and run `mctl app up` again. If the name must stay, escalate: Multicloud support checks the other object.
- `release/env-gone`: the stored values of the release are gone. Run `mctl app up` again to store the values.
- `release/queued-too-long` (outcome `reverted`): the release waited too long for a worker. Run the command again.
- `release/claim-lost`, `release/internal-error`: platform fault. Run the command again once.

**Fix:** change the compose file, the image or the secrets as the cause says, then run `mctl app up` again. This creates a new release. Ask first when the app serves live traffic.

**Escalate:** `release/internal-error`, `release/claim-lost` or `release/queued-too-long` twice in a row, or a crash loop whose log shows no error.

```bash
scripts/support-bundle.sh --app <app> --no-cluster
```

Add the release number and the error code. Do not send service log lines. If support asks for log lines, remove every token, key, password and URL with credentials first.

---

## S127 Release is live but the URL does not answer

**You see** (door: mctl, skipper; exit 5):
- `Release <N> of <app> is live, but its URL is not ready yet (<service>: <CODE>). Do not open the URL yet. Check it with: mctl app ps --app <app>` (`release/url-not-ready`).
- `Release <N> of <app> is still <state> after the timeout. Check it with: mctl app ps --app <app>` (`release/timeout`; `--timeout` default 15 minutes).
- `Release <N> of <app> was live, then a newer release replaced it.` (`release/superseded-while-waiting`).
- `No answer to the <action> of <app> within 60s. The release may exist. Check it with: mctl app releases --app <app>` (`release/no-answer`). `<action>` is `promote` or `rollback`. `mctl app up` does not give this error.
- `mctl app ps` shows `not ready (<CODE>)` in the URL column. Codes: `PENDING`, `HOST_UNKNOWN`, `NO_INGRESS`, `NO_POOL_ENDPOINTS`, `CERT_PENDING`, `NO_EDGE_NODES`, `FIREWALL_CLOSED`, `POOL_EDGE_OFF`, `DNS_PROVIDER_ERROR`, `DNS_ZONE_MISSING`.

**Check**

```bash
mctl app ps --app <app>                  # good: a URL, no "not ready"; bad: not ready (<CODE>)
mctl app releases --app <app>            # good: the newest release is live
mctl pool show <pool>                    # good: Status running
```

**Cause:** the release is applied, but the public name, the certificate or the edge of the pool is not ready. `CERT_PENDING` and `PENDING` often end alone within minutes. `NO_EDGE_NODES`, `FIREWALL_CLOSED`, `POOL_EDGE_OFF`, `DNS_PROVIDER_ERROR` and `DNS_ZONE_MISSING` mean the public edge of the pool has a fault. Exit 5 for `release/no-answer` means the request may have made a release: look before you run it again.

**Fix:** do not open the URL before `ps` shows it ready. A name that is opened too early can be cached as "no such name" for up to 30 minutes. Wait, run `mctl app ps --app <app>` again, and use `--no-wait` in scripts. Do not run `up` again when `release/no-answer` appears before you check `releases`.

**Escalate:** the code is not `PENDING` or `CERT_PENDING` and it stays more than 20 minutes, or `CERT_PENDING` stays more than 60 minutes.

```bash
scripts/support-bundle.sh --pool <pool> --app <app> --no-cluster
```

Add the `<CODE>`, the release number and the time.

---

## S128 Image or registry refused; private images

**You see** (door: mctl, skipper, MCP tool `check_app`): findings with these codes.
Stops:
- `image/pull-denied`: the registry refuses the pull. A new GitHub Container Registry (GHCR) package is private, so the first CI run stops here.
- `image/reference-invalid`: the image name is not valid.
- `image/registry-not-allowed`: the pool rules do not allow this registry.
- `image/registry-unavailable`: the registry did not answer. Run the command again in one minute.
- `image/arch-unrunnable`, `image/arch-missing`: the image has no build that runs on the pool (needs `linux/amd64` and `linux/arm64`).
- `image/too-large`, `image/too-many` (hosted pool: stop above 500 MB, notice above 250 MB, compressed, per platform).
- `tier/private-image`: a shared hosted pool runs private images only for an organization with a payment. Make the image public, or add a payment.
- `registry/unsupported-host` (422, `secret set --registry`): a shared hosted pool takes tokens for `ghcr.io` and `docker.io` only.
- `registry/too-many` (422, `secret set --registry`): an app can have tokens for at most 5 registries.
- `pool/registry-policy-fixed` (409): the rules of a shared hosted pool cannot change.

Notices: `image/arch-unknown`, `image/pool-rules-not-checked` (doctor ran without `--pool`), `image/private-not-checked` (a token is stored, and doctor does not use it: not an error).
At deploy time: `release/image-pull-failed` (state of the pod: ImagePullBackOff, ErrImagePull or InvalidImageName).

**Check**

```bash
mctl app doctor --pool <pool> --json        # good: no image/* stop; bad: the code and a fix text
mctl pool registry-policy <pool>            # shows the registry rules of the pool
mctl app secret list --app <app>            # shows secret NAMES only; registry pull tokens are not listed
mctl app up --dry-run --pool <pool> --json  # reads the image with the stored token on a shared hosted pool, or a pool with image rules; applies nothing
```

**Cause:** the image cannot be pulled with what the pool has: the package is private and no pull token is stored, the registry is not allowed by the pool rules, the tag or the architecture does not exist, or the image is too large.
Private images need a pull token stored with `secret set --registry`:
- Shared hosted pool: organizations with a payment, images on `ghcr.io` or `docker.io`.
- Own pool with required platforms or a size limit: images on `ghcr.io` or `docker.io`.
- Own pool without these rules: any registry that Skipper allows (else `image/registry-not-allowed`), and the image must be pinned by digest (`image@sha256:...`).

**Fix:**
- Make the package public, or store a pull token that can only read, and only the packages of this app: each person or key that can deploy the app can run every image that the token can read. Ask first: this stores a secret on the platform. You never see, ask for or pipe a registry token. The user runs this command in their own terminal and types the token at the hidden prompt:

```bash
mctl app secret set --registry ghcr.io --username <user> --app <app> --pool <pool>
```

`--registry` is a host name such as `ghcr.io` or `docker.io`, with no `https://` and no path. `--registry` and a secret NAME exclude each other. The MCP server has no tool for registry tokens by design: use mctl. An agent must not invent a token.
Remove a token (Ask first): `mctl app secret delete --registry ghcr.io --app <app> --yes` (mctl 0.46.0 or later).
- Not found: check that the push of this tag or digest happened. A missing platform: build and push both:
  `docker buildx build --platform linux/amd64,linux/arm64 -t <image>:<tag> --push <context>`
- Pool rules, if you own the pool (Ask first): `mctl pool registry-policy <pool> --require linux/amd64,linux/arm64 | --no-require | --max-image-mb N|off | --notice-image-mb N|off | --reset`. MCP tools: `get_pool_registry_policy`, `set_pool_registry_policy`.
- Then run `mctl app up` again.

**Escalate:** `image/pull-denied` stays after a valid pull token, `image/registry-unavailable` stays more than 15 minutes, or `pool/registry-policy-fixed` blocks a change you need.

```bash
scripts/support-bundle.sh --pool <pool> --app <app> --no-cluster
```

Add the image name without credentials, the registry host and the finding code.

---

## S129 `secret/not-set` and secret errors

**You see** (door: mctl, skipper, MCP tools `set_app_secret`, `list_app_secrets`):
- `secret/not-set` (422), field `services.<service>.secrets.<name>`: the compose file names a secret that is not stored. The fix says to run `mctl app secret set <name> --app <app> [--pool <pool>]` and run the command again.
- `request/invalid-secret-name`: a name has at most 63 characters, starts with a letter or an underscore, and then has letters, digits, `_`, `.` or `-`.
- `request/value-too-large`: a value is larger than 64 KiB.
- `secret/not-found` (404): `secret delete` names a secret that is not stored.
- `pool/deployer-not-ready`, `pool/secret-rejected`, `pool/unreachable`: the pool could not store it. See S122.

**Check**

```bash
mctl app secret list --app <app>        # good: every name that the file lists under secrets: is shown; bad: a name is missing (names only, never values)
mctl app doctor --pool <pool> --json    # good: no secret/not-set
```

**Cause:** the file asks for a secret that nobody stored on this app, or the name or the size of the value is not valid. A new secret applies from the next release.

**Fix:** Ask first (this stores a value). Read the value from stdin or a hidden prompt:

```bash
read -rs VALUE   # hidden prompt; never write VALUE=<value> on the command line
printf '%s' "$VALUE" | mctl app secret set <name> --app <app> --pool <pool>
```

Never put a value on the command line. Then run `mctl app up` again. `mctl app secret delete <name> --app <app>` needs `--yes` without a terminal.
An external database URL belongs in a secret, not in the compose file.

**Escalate:** a value stored with success and `secret/not-set` stays after a new release.

```bash
scripts/support-bundle.sh --app <app> --no-cluster
```

The bundle lists secret names only, never values.

---

## S130 Release limits and app limits

**You see** (door: mctl, skipper, MCP; the issue line carries the real limit and the wait):
- `release/in-flight` (409, exit 5): a release of this app is still pending or applying.
- `release/rate-limited` (429): too many releases in a short time (default: 10 for the organization, 20 for one app, then a steady rate per hour).
- `release/org-in-flight` (429): too many apps of the organization apply at the same time (default 20; retry in about 30 seconds).
- `release/too-large` (413 or 422): a size cap is over, for example `services>20`. Defaults: request body 256 KiB, services 20, public services 10, environment 1 MiB, rendered objects 200. Limits can differ per environment: read the limit in the error.
- `app/limit` (429): the organization has the maximum of apps (default 50; retry in about 3600 seconds). The fix says to delete an app you no longer use: `mctl app ps --all-apps` lists them, `mctl app down` deletes one.

**Check**

```bash
mctl app releases --app <app>      # good: no release with STATE pending or applying; bad: one is still running
mctl app ps --all-apps             # count of apps
```

**Cause:** the platform limits releases, size and apps for each organization to protect the shared system.

**Fix:**
- `release/in-flight`: wait until the release finishes, then run the command again. Do not start another release.
- `release/rate-limited`, `release/org-in-flight`: wait for the `Retry-After` time, then run the command again.
- `release/too-large`: reduce the number of services, public services or environment values (move large values to secrets).
- `app/limit`: Ask first. `mctl app down --app <app>` deletes an app and its data on the pool. It also keeps the host names reserved (see S124). Check the name twice.

A rollback does not use the size caps (see S132).

**Escalate:** you need a higher limit for a real workload, or `release/in-flight` stays more than 30 minutes.

```bash
scripts/support-bundle.sh --app <app> --no-cluster
```

Add the issue line and the number of apps and services.

---

## S131 Preview and promote errors

**You see** (door: mctl, skipper, MCP tool `promote_app`):
- `release/preview-needs-live`: a preview (`mctl app up --preview`) needs a live release first.
- `release/preview-new-service`: a preview cannot add a service that the live release does not have.
- `release/preview-no-public`: a preview needs a public service.
- `release/no-preview` (409): `promote` finds no open preview.
- `release/not-a-preview` (409): the number you gave is not a preview.
- `release/not-found` (404): the release number does not exist.

**Check**

```bash
mctl app releases --app <app>    # good: a row with PREVIEW yes for the number you promote; bad: no such row
mctl app ps --app <app>          # which release is live
```

**Cause:** a preview is a copy for test. It has the rules above. `mctl app promote [N]` promotes the open preview by default. The number can be `3` or `v3`. A failed promote reverts, and the preview stays.

**Fix:** deploy a normal release first, then `mctl app up --preview`. Add new services in a normal release. Promote with the number of a preview: `mctl app promote <N> --app <app>`. Promote changes the live app. Ask first.

**Escalate:** a promote fails with `release/internal-error`.

```bash
scripts/support-bundle.sh --app <app> --no-cluster
```

---

## S132 Rollback errors

**You see** (door: mctl, skipper, MCP tool `rollback_app`):
- `release/no-rollback-target` (409): no earlier release was live.
- `release/outside-window`: the number is not one of the last 10 releases of the app (the list of `mctl app releases`).
- `release/already-live`: the release is live now.
- `release/never-live`: the release never became live.
- `release/image-gone`: the image of the target was deleted.
- Image findings (S128): the pool rules are stricter now than when the release was made.

**Check**

```bash
mctl app releases --app <app>    # good: the target is in the last 10 releases and was live once
```

**Cause:** a rollback makes a new release that copies one of the last 10 releases of the app, and that release must have been live (`release/never-live` otherwise). It skips the size caps and the release rate limit (`release/rate-limited`), but it runs the registry check again under the current pool rules. The default target is the release before the live one.

**Fix:** Ask first (the live app changes): `mctl app rollback <N> --app <app>` with a number from the list. If the image is gone, deploy a new release from an image that exists.

**Escalate:** `release/internal-error` on rollback.

```bash
scripts/support-bundle.sh --app <app> --no-cluster
```

---

## S133 GitHub Actions deploy refused

**You see** (door: GitHub Actions workflow, mctl):
- `github/trust-paused` (403): the trust is paused because the person who set it no longer holds the deploy grant. This appears only after a trust matched the token.
- `auth/github-token-invalid` (401): the OIDC token is not valid.
- `auth/github-not-trusted` (403): no trust matches the repository, ref and workflow.
- `github/trust-not-found` (404): the app has no trust.
- `github/oidc-not-enabled` (404): GitHub deploy is off in this environment. Deploy with an API key that has the `deploy` scope.
- `github/trust-needs-owner` (403): a member or an AI sign-in tried to manage a trust.
- `request/invalid-repository`, `request/invalid-ref`, `request/invalid-workflow`: the trust values are not valid.
- `app/pool-mismatch` (409): the workflow deploys to another pool. Set `SKIPPER_POOL_ID` to the pool of the app.

**Check**

```bash
mctl app github-trust show <app>    # good: shows repository, ref and workflow that match the failing run; bad: not found, or other values
```

Check the workflow file yourself: it needs `permissions: id-token: write`, and the audience that `mctl app github-trust show <app>` prints.

**Cause:** the deploy token of GitHub must match the trust of the app, and the person who set the trust must still hold the deploy grant.

**First setup** (not a failure): the `skipper-deploy` skill, section "Deploy from GitHub Actions", gives the steps.

The workflow cannot push to `ghcr.io` when the package was first pushed from a computer: the user opens the package settings on GitHub, "Manage Actions access", adds the repository with the role Write.

**Fix:** an organization owner runs the command with their own sign-in (not an AI sign-in). Ask first (this changes who can deploy):

```bash
mctl app github-trust set <app> --repo OWNER/NAME [--ref refs/heads/main] [--workflow .github/workflows/skipper.yml]
```

A private repository needs `GH_TOKEN` in the environment of the command. Set it from a hidden prompt (`read -rs GH_TOKEN; export GH_TOKEN`). Do not print it, paste it into a chat, or write it in a file. `mctl app github-trust delete <app> --yes` removes a trust. The MCP server has no tool to set or delete a trust; `get_app_github_trust` shows it.

**Escalate:** the trust matches and the run still gets `auth/github-token-invalid`.

```bash
scripts/support-bundle.sh --app <app> --no-cluster
```

Add the workflow file and the repository name.

---

## S134 App not found, wrong name

**You see** (door: mctl, skipper, MCP): `app/not-found` (404, exit 4) with `no app named '<name>'`; `org/not-found`; `app/name-mismatch` (422: the top-level `name:` of the file differs from `--app`); `request/invalid-app-name` (400); `app/name-invalid`, `name/reserved`, `name/label-too-long`.

**Check**

```bash
mctl app ps --all-apps          # good: your app is in the list; bad: it is not
mctl auth status                # good: the right organization; with several organizations add --org <org-id>
```

**Cause:** the name is wrong, the app is in another organization, or the app was deleted. An app of another organization gives the same answer as a missing app.

**Fix:** use the exact name from `ps --all-apps`, or add `--org <org-id>`. An app name is a DNS label of at most 48 characters (lowercase letters, digits, hyphens). Make `name:` in the file and `--app` equal. For organization and sign-in problems, see reference/access.md (S1).

**Escalate:** the app shows in the console but `mctl app ps --all-apps` does not list it.

```bash
scripts/support-bundle.sh --app <app> --no-cluster
```

---

## S135 `mctl app logs` errors

**You see** (door: mctl, skipper, MCP tool `get_app_logs`): `app/no-release` (the app has no release yet), `service/not-found` (lists the services of the app), `request/invalid-since`, `logs/too-many-followers`, and the notices `pool/read-not-bound`, `pool/log-read-failed`, `pool/log-stream-broken`.

**Check**

```bash
mctl app ps --app <app>                         # good: a live release and its services
mctl app logs <service> --app <app> --tail 100 --since 10m   # good: lines; bad: an error code
```

**Cause:** the name of the service is wrong, no release exists, or the time value is not valid (use `10m`, `2h` or an RFC3339 time). `--tail` is 0 to 10000 (default 100). `-f` follows for at most 1 hour, and only a few followers can run at once. `get_app_logs` has no follow and returns at most 2000 lines.

**Fix:** use a name from `ps`, a valid `--since`, close other `-f` sessions. For `pool/read-not-bound` and `pool/log-read-failed`, wait one minute and run the command again. Do not put raw app logs into a support bundle: they can hold tokens.

**Escalate:** `pool/log-read-failed` or `pool/read-not-bound` stays more than 15 minutes on a pool that is running.

```bash
scripts/support-bundle.sh --app <app> --no-cluster
```

---

## S136 Deploy refused for credentials

**You see** (door: mctl, skipper, MCP; exit 3): `auth/key-missing` (401), `auth/key-invalid` (401), `auth/scope-missing` (403). The text of `auth/scope-missing` asks for access that includes `deploy` (sign-in), or a key with the `deploy` scope for an organization.

**Check**

```bash
mctl auth status                                  # good: signed in, organization shown
[ -n "$MULTICLOUD_API_KEY" ] && echo set          # good: set when you use a key; never print the key
```

**Cause:** no credential, a wrong or revoked key, or a credential without the `deploy` scope.

**Fix:** sign in again with `mctl auth login`, or ask an organization owner for a key with the `deploy` scope. Do not paste a key into a chat or a file. The full steps are in reference/access.md (S1).

**Escalate:** a new key with `deploy` scope still gets `auth/scope-missing`.

```bash
scripts/support-bundle.sh --app <app> --no-cluster
```

---

## Test record

**S12** (2026-12-06, on a laptop, no pool): the `403` text from go-sdk 1.9.0 and mcp-go 1.7.0 behind Knative's proxy code. The two Go examples above were built as written (go-sdk 1.9.0, mcp-go 1.7.0): `200` for the public name, the internal name and `mcp:8080`, `403` for a foreign host. `MCPGODEBUG` was checked with go-sdk 1.7.0. Not run: the `curl` and `mctl app logs` lines against a pool, the SSE options, `INTERNAL_HOST` with a real pool.

**S120 to S136** (2026-12-13): checked against mctl 0.34.0 behavior (commands, options, issue codes, texts). No command was run against a live pool. Not run: every `mctl app` line, every fix command. Texts marked "(text not exact)" were not found word for word. The numbers (10 host names in 7 days, 50 apps, 20 services) are defaults and can differ per environment: read the limit in the error.
