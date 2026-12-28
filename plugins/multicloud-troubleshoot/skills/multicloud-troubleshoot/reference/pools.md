# pools: symptom, checks, fix

This file covers Kubernetes pools (create, status, cost cap, kubeconfig, registry rules), Knative, CI pools (runners, GitHub App), cpu-units, credential rotation, support access and spot preemption.
Placeholders: `<pool>` is the pool name or id, `<org-id>` is the organization id, `<app>` is a Skipper app name, `<id>` is a numeric id, `<ns>` is a Kubernetes namespace.
Several organizations: add --org <org-id> to every mctl line (SKILL.md Rule 4).
Texts match mctl 0.34.0. A text marked "(text not exact)" was not checked against a live run.
Slow wake: See reference/extend.md S4. No worker: See reference/extend.md S5. Sign-in, organization and key errors: see reference/access.md. Payment gate: see reference/quota-billing.md. Cloud account not verified: see reference/cloud-accounts.md S2. Skipper apps: see reference/skipper.md.

| Case | You see (first sign) | Door |
|---|---|---|
| S13 Pod with a location label stays Pending, no node in the location | `No node will be bought for this pod: location.multicloud.io/...` | kubectl, mctl |
| S80 Pool create needs an owner sign-in | `Creating a kubernetes pool through POST /orgs/{slug}/pools needs an organization owner signed in with SSO (OAuth). An API key cannot do it.` | mctl, MCP |
| S81 Pool create refused: account, limit or name | `CLOUD_NOT_CONNECTED`, `ACCOUNT_NOT_READY`, `KUBERNETES_POOL_LIMIT` | mctl, MCP, console |
| S82 Pool create fails: platform capacity or network error | `system cluster has spare cpu-units on only N node(s)` or `To retry safely, run the same command with --idempotency-key <key>` | mctl |
| S83 Pool is degraded, provisioning or waking too long | `Status: degraded (STATE_STALE)` or `Waiting for: TCP_NOT_READY` | mctl, console, MCP |
| S84 Pool at cost cap: no new node, pods Pending | `Status: at_cost_cap` | mctl, kubectl |
| S85 Nodes disappear (spot preemption) | node missing in `mctl pool cluster <pool>`, pods restart | mctl, kubectl |
| S86 Pool update refused | `422` or `409` text such as `POOL_HAS_PEERINGS`, `ACCOUNT_HAS_NODES` | mctl, MCP |
| S87 Kubeconfig not ready, or kubectl cannot connect | `The kubeconfig of pool N is not ready yet; try again in a minute.` | mctl, kubectl |
| S88 Pool refuses an operation: hibernated, rotating or not ready | `POOL_HIBERNATED`, `ROTATION_IN_PROGRESS`, `TENANT_NOT_ENCRYPTED`, `TENANT_NOT_READY` | mctl, MCP |
| S89 Credential rotation | `Rotation <id>: FAILED (...)` | mctl, MCP |
| S90 Knative add-on not ready or blocked | `Knative on, state blocked` or `pool/knative-not-ready` | mctl, skipper, MCP |
| S91 Registry rules refuse an image or a change | `image/too-large`, `pool/registry-policy-fixed`, `max_image_mb must be 50 to 10000 or null` | mctl, skipper, MCP |
| S92 Pool delete refused | `POOL_HAS_PEERINGS` or `Refusing to delete without confirmation. Run again with --yes.` | mctl, MCP |
| S93 Pool name not found or ambiguous | `No pool named 'X'. Run: mctl pool list` | mctl |
| S94 CI pool create or update refused | `GPU classes are enabled in a later release` | mctl, MCP |
| S95 CI job stays queued | job in state `queued` in GitHub (text not exact) | GitHub, mctl |
| S96 GitHub App link lost, used or refused | `this GitHub App link has expired; re-run onboarding` | GitHub, mctl |
| S97 Pod refused or Pending because of cpu-units | `cpu-units: a container requests multicloud.io/cpu-units but has no cpu request` | kubectl |
| S98 cpu-units Auto mode, sizing or roll refused | `PLAN_REQUIRED`, `PLAN_STALE`, `POOL_ASLEEP`, `DOWNTIME_REQUIRED` | mctl, MCP |
| S99 Support access and SSH to a node | `Your IP has no SSH access to <pool>. Run: mctl ssh <node> --yes` | mctl, console |

## S13 Pod with a location label stays Pending, no node in the location

This case is for Kubernetes pools. An Extend pool has no kubeconfig, and the virtual node in your own cluster has no location labels: a pod there with a required location rule stays Pending. For an Extend pool, remove the rule from the pod and set the location on the pool (`mctl pool update <pool> --location "<expression>"`). Ask first. For other Pending pods on Extend, see reference/extend.md S5.

**You see**
- A pod with a `location.multicloud.io/*` or `multicloud.io/region` rule in `nodeSelector` or required `nodeAffinity` stays `Pending`.
- A Warning event with the reason `MulticloudUnsatisfiable`. The message starts with `No node will be bought for this pod:`, then for example:
  - `location.multicloud.io/<name>: '<value>' is not a value of this label`
  - `location.multicloud.io/<name>: it is not a location label`
  - `location.multicloud.io/<name>: no region we can buy in has this label value`
  - `location.multicloud.io/<name>: it excludes every region we can buy in`
  - `location.multicloud.io/<name>: every node we buy carries this label` (the rule uses `DoesNotExist`)
  - `location.multicloud.io/<name>: the location alias versions disagree on this label while the nodes are relabelled`
  - `the pod's constraints conflict with the constraints of cluster '<name>', so it cannot run in this cluster: ...`
  - `no catalog listing meets the pod's constraints together with the constraints and location rules of cluster '<name>'...`
- With several `nodeSelectorTerms`, the message can start with `none of the N required node-affinity terms can be met; first term:`.
- Or no such event, and the pod only says `Insufficient cpu` or similar.
- `mctl` 0.39.0 prints a note that Multicloud adds no node for location labels. The note is out of date.

**Check**
```bash
kubectl --context <pool> get events -n <ns> --field-selector involvedObject.name=<pod>     # read the events
kubectl --context <pool> -n <ns> get pod <pod> -o jsonpath='{.spec.nodeSelector}{"\n"}{.spec.affinity.nodeAffinity}{"\n"}'   # read the rules of the pod
kubectl --context <pool> get nodes -L location.multicloud.io/country,location.multicloud.io/latency-group,multicloud.io/region   # where the nodes are
mctl location affinity "<name>"       # good: YAML, no warning. bad: location/unknown-alias, or a Warning that a name has no region. Needs mctl 0.39.0 or later
mctl pool show <pool>                 # read Status, the cost, and Location and Resolved regions when the pool has a location
mctl cloud-account show <id>          # good: Regions covers the location. bad: the region is missing or in Pending regions
mctl pool diagnose <pool>             # read "Provisioning breaker"
```

An event with this reason and no location text has another cause: call `get_doc` with `kubernetes-workloads` (section "Troubleshooting a Pending pod"), or open https://multicloud.io/docs/kubernetes-workloads.

**Cause**
- Normal wait: a new node is counted after 45 seconds of Pending, then it boots in a few minutes.
- The label key or value is wrong. Values are lower case, for example `us`, not `usa`.
- The location of the pod and the location or regions of the pool do not overlap. A pod can run only where both allow.
- The connected cloud account does not allow the regions that the pod needs.
- The location is valid, but no server that meets all rules is available there, or a cost limit or node limit blocks the purchase (S84).
- The pod names a region only with `multicloud.io/region`. This key is not a location label. The platform can add a node in another region, and the pod cannot run there.

**Fix**
- Normal wait: wait 5 minutes.
- Wrong key or value: change the manifest. Get the YAML with `mctl location affinity "<expression>"`. Ask first.
- No overlap: change the rules of the pod, or change the pool location: `mctl pool update <pool> --location "<expression>"`. A pool location replaces the region lists of the pool. They do not come back when you clear the location. Ask first.
- Account regions: see reference/cloud-accounts.md S47. Ask first.
- No server: add more places to the expression with `or`, or relax another rule of the pod (GPU, size, spot). Ask first. See S83 for the breaker line and S84 for the limits.
- Raw region label: an expression of regions only gives `multicloud.io/region` again. Add a `location.multicloud.io/*` rule, for example the country, next to the region. Ask first.
- The labels never evict a running pod. A rule with `preferred` does not choose the region of a new node.
- `alias versions disagree`: wait some minutes. A message about `location alias`, `location data` or `enabled region` is on the Multicloud side: wait, then escalate.

**Escalate**
Escalate when the names are valid, the pool and the account allow the region, the pool is below its limits, and the pod stays Pending for 15 minutes. Escalate also when a new node appears outside the location of the pod. Run `bash <skill-folder>/scripts/support-bundle.sh --pool <pool> --org <org-id> --ns <ns>`. Add the events output and the rules of the pod from the check above.

## S80 Pool create needs an owner sign-in

**You see**
- mctl or MCP `create_pool` with an API key: `Creating a kubernetes pool through POST /orgs/{slug}/pools needs an organization owner signed in with SSO (OAuth). An API key cannot do it. Sign in with SSO and call create_pool again.`
- Other 401 and 403 texts for the same cause (text not exact): `Authentication required (Bearer token of an organization owner)`, `Organization owner role required`.
- Creating a Kubernetes pool, creating an Extend pool and `mctl pool kubeconfig` need an organization owner who signed in with a browser.

**Check**
```bash
mctl auth status                      # good: shows a signed-in user and the role owner. bad: shows an API key, a member role or "not signed in"
[ -n "$MULTICLOUD_API_KEY" ] && echo set   # set = an API key is in the environment and may be the one in use
```

**Cause**
The request used an API key, or a user who is not an organization owner. An API key cannot create a Kubernetes pool.

**Fix**
The organization owner runs `mctl auth login` (browser sign-in), then runs the create command again. For sign-in and role errors, see reference/access.md S1. Ask first before you change the active sign-in.

**Escalate**
Escalate when the owner is signed in and the error stays. Run `bash <skill-folder>/scripts/support-bundle.sh --org <org-id>`. Add the output of `mctl auth status` and the exact error text.

## S81 Pool create refused: account, limit or name

**You see**
- mctl or MCP `create_pool`: `CLOUD_NOT_CONNECTED` (409). The organization has no connected cloud account.
- `ACCOUNT_NOT_READY` (409): `cloud account N is <status>, not verified; a pool needs a verified account`.
- 403: `no access to cloud account N`.
- 422: `cloud accounts X and Y are both <cloud>; a pool takes one account per cloud`.
- 422: `cloud_accounts lists at most 5 accounts`.
- `KUBERNETES_POOL_LIMIT` (429). The default limit is 3 active Kubernetes pools for each organization. A hibernated pool counts. A deleted pool does not count.
- 409: `organization '<slug>' already has a pool named '<name>'` and `A cluster named '{name}' already exists in this organization.`
- 422 with a `location/...` code: the API refuses the pool location. See S86.
- Name rule: 1 to 32 lowercase letters, digits or `-`.
- Cost cap: the default is 0.20 USD per hour. The maximum is 50.

**Check**
```bash
mctl cloud-account list               # good: one account per cloud, status verified. bad: no account, or status not verified
mctl pool list                        # good: fewer than 3 active Kubernetes pools. bad: 3 or more (hibernated pools count)
```

**Cause**
The create call needs at least one verified cloud account the caller can use, at most one account per cloud, a free pool slot and a new name.

**Fix**
- No account or not verified: See reference/cloud-accounts.md S2.
- Pool limit: delete a pool you do not need (see S92). Ask first. Deletion is permanent.
- Name taken: choose another name. Ask first. This command creates a pool that can cost money. Example: `mctl pool create <new-name> --type kubernetes --cloud-account <id> --max-cost-per-hour 1`.
- To keep the limit, ask support to raise it (support@multicloud.io).

**Escalate**
Escalate when the account is verified, the pool count is below the limit, and the error stays. Run `bash <skill-folder>/scripts/support-bundle.sh --cloud-account <id> --org <org-id>`. Add the create command you ran, without any key.

## S82 Pool create fails: platform capacity or network error

**You see**
- 409: `system cluster has spare cpu-units on only N node(s); a tenant control plane needs ~X spare units on Y distinct nodes — add a system node first` (the text mentions an action only Multicloud can take).
- 503: `cannot read system-cluster capacity; try again shortly`.
- After a network error or a 5xx, mctl prints: `To retry safely, run the same command with --idempotency-key <key>`. The key is valid for 24 hours.

**Check**
```bash
mctl pool list                        # good: the new pool is in the list (the first call worked). bad: no new pool
```

**Cause**
The platform has no room for a new tenant control plane now, or the call did not finish. The customer cannot add platform capacity.

**Fix**
Wait 2 minutes. Run the same create command again with the same `--idempotency-key <key>`. The same key prevents a second pool. Do not change the command between tries. Ask first when you create a pool for the first time.

**Escalate**
Escalate when the 409 or 503 stays for 15 minutes. Run `bash <skill-folder>/scripts/support-bundle.sh --org <org-id>`. Add the full error text and the idempotency key.

## S83 Pool is degraded, provisioning or waking too long

**You see**
- `mctl pool show <pool>` or `mctl pool list`: `Status: degraded (STATE_STALE)`. The status is `degraded`, not `waking` and not `provisioning`. The state of the pool was not refreshed for 5 minutes.
- `provisioning` with a message `TCP_NOT_READY`, `LIQO_NOT_SYNCED` or `TENANT_RBAC_NOT_READY`.
- `waking` with a message `WAKE_REQUESTED`, `QUEUED_FOR_BOOTSTRAP`, `TCP_NOT_READY`, `LIQO_NOT_SYNCED`, `TENANT_RBAC_NOT_READY` or `WORKERS_BELOW_FLOOR`.
- `mctl pool diagnose <pool>` lines: `Gates: tcp_ready no`, `Waiting for: <code>`, `Provisioning breaker: capacity-starved`, `Provisioning breaker: non-capacity`, `Provisioning breaker: no-candidates`.
- Wake with a payment problem: `The pool is hibernated because the payment of your organization is suspended. The pool cannot wake until the suspension ends. Send an email to support@multicloud.io.` See reference/quota-billing.md.
- MCP `wake_pool` with `wait_seconds` returns 401 `Token expired` after about 72 seconds (text not exact). The wake can still work.

**Check**
```bash
mctl pool show <pool>                 # good: Status ready. bad: degraded, provisioning or waking, with a message
mctl pool diagnose <pool>             # read-only, never wakes the pool. Read "Waiting for" and "Provisioning breaker"
mctl pool cluster <pool>              # good: nodes listed with status Ready. bad: no nodes
mctl pool show <pool> --json          # for an agent: read the status and message fields
```
Meaning of the breaker line:
- `capacity-starved`: the clouds have no matching capacity now. Allow more clouds, regions or server types, or wait.
- `non-capacity`: a persistent problem exists with the cloud account, its credentials, its quota or the settings. Check the cloud account (reference/cloud-accounts.md S2) and quota (reference/quota-billing.md S3).
- `no-candidates`: no server type fits the settings, the constraints or the cost cap. Widen the settings (S86) or raise the cost cap (S84).

**Cause**
A start gate has not passed, the cloud cannot give nodes, or the platform did not refresh the pool state.

**Fix**
- Wait. A first start or a wake can take several minutes. For slow wake, See reference/extend.md S4.
- Start a wake: `mctl pool wake <pool> --wait --timeout 15m`. Exit codes: 0 ready, 5 timeout, 6 deleted, 1 other error. Ask first. This command changes state and starts nodes that cost money.
- For the MCP timeout, run `get_pool` to read the status. Then call `wake_pool` with `wait_seconds` 0 and poll `get_pool`. Or use `mctl pool wake <pool> --wait`.

**Escalate**
Escalate when the status is still `degraded`, `provisioning` or `waking` after 20 minutes, or when the breaker line stays `non-capacity`. Run `bash <skill-folder>/scripts/support-bundle.sh --pool <pool> --org <org-id>`. Add the output of `mctl pool diagnose <pool>` and the time the wake started.

## S84 Pool at cost cap: no new node, pods Pending

**You see**
- `mctl pool show <pool>`: `Status: at_cost_cap`. The pool counts as up. It keeps its nodes. It adds no node.
- `Cost per hour: X of Y allowed` where X is near Y.
- Pods stay `Pending`. The Kubernetes Engine guide says: the pool cannot add a node within the cost limit, the node limit or the settings.

**Check**
```bash
mctl pool show <pool>                 # good: cost per hour clearly below the limit. bad: at_cost_cap, or cost equal to the limit
mctl pool cluster <pool>              # shows "Nodes: N. Cost per hour: X of Y allowed." and one row per node
kubectl --context <pool> get pods -A --field-selector=status.phase=Pending   # bad: pods waiting
```

**Cause**
The active node cost reached `--max-cost-per-hour`, or the pool reached its node limit (`max_servers`). The pool adds no node above these limits.

**Fix**
Raise the cost limit: `mctl pool update <pool> --max-cost-per-hour <n>`. Raise the node limit: `mctl pool update <pool> --max-servers <n>` (1 to 100 on update; the MCP create call accepts 1 to 50). Ask first. Both changes can raise cost. A raise can return 402 when the organization has not passed the payment gate. See reference/quota-billing.md. For a Pending pod on an Extend pool: See reference/extend.md S5.

**Escalate**
Escalate when the cost is below the limit, the node count is below `max_servers`, and pods stay Pending for 20 minutes. Run `bash <skill-folder>/scripts/support-bundle.sh --pool <pool> --org <org-id>`. Add the output of `mctl pool diagnose <pool>` and the events of the pod: `kubectl --context <pool> get events -n <ns> --field-selector involvedObject.name=<pod>`. Do not attach the output of `describe pod`: it can show environment values.

## S85 Nodes disappear (spot preemption)

**You see**
- A node is missing from `mctl pool cluster <pool>`. Pods restart on other nodes. Some pods stay Pending for a short time.
- Data on the local disk of that node is gone.
- The Kubernetes Engine guide states: nodes are spot by default. The cloud can take a spot machine back at short notice. Kubernetes restarts the pods on other nodes. (Details of the notice time per cloud were not re-verified: text not exact.)

**Check**
```bash
mctl pool cluster <pool>              # good: the node count returns to the expected value. bad: fewer nodes than before for more than 10 minutes
kubectl --context <pool> get nodes    # good: all nodes Ready. bad: NotReady or missing nodes
kubectl --context <pool> get events -A --sort-by=.lastTimestamp | tail -20   # shows the node loss and the pod restarts
```

**Cause**
The cloud took back a spot machine. This is normal for spot capacity. It is not a Multicloud fault.

**Fix**
No customer fix for the event itself. To lower the impact:
- Run at least 2 replicas of each workload. Spread them over nodes.
- Keep state in a Persistent Volume or in an external service, not on the local disk of a node.
- For a CI pool, use the `-no-spot` label (for example `runs-on: multicloud-medium-no-spot`) or `mctl pool update <pool> --spot-policy no-spot`. Ask first. On-demand nodes cost more.
- If the pool does not add a replacement node: See S84 and S83.

**Escalate**
Escalate when no replacement node appears after 20 minutes and the pool is below its cost and node limits. Run `bash <skill-folder>/scripts/support-bundle.sh --pool <pool> --org <org-id>`. Add the time of the loss and the events output above.

## S86 Pool update refused

**You see**
- mctl: `Give at least one option to change.` (no option was given).
- mctl: `--max-servers must be a whole number from 1 to 100.`
- 422: `spot_policy, cpu_units_requests and classes apply to CI pools only`.
- 422: `this pool runs on connected cloud accounts; change its regions with settings.regions`.
- 422: `at least one cloud must stay in use`.
- 409: `this pool is deleted or being deleted; it cannot be changed`.
- 409 `POOL_HAS_PEERINGS` when you change a GPU model setting while a peering is `PENDING` or `READY`.
- 409 `ACCOUNT_HAS_NODES`: `cloud account(s) X still run N live node(s) of this pool; hibernate the pool or wait until the nodes are gone, then remove the account`.
- 422 settings: `unknown setting: X`, `min_servers (a) must not exceed max_servers (b)`, `max_risk 0 cannot be combined with spot_only true`, `X: not in the catalog: ...`, `X applies to Extend pools only`.
- 503: `the pool is being updated concurrently; retry in a moment`.
- 402 when you raise `max_servers`, `min_servers` or `max_cost_per_hour` and the organization has not passed the payment gate. See reference/quota-billing.md.
- Pool location (create and update; `--location` needs mctl 0.40.0 or later). The API answers 422 with one of these codes:
  - `location/unknown-alias`: `unknown location 'usa', did you mean 'us'?` (the hint is not always there) or `unknown region '<cloud>:<region>'`.
  - `location/syntax`: the expression cannot be read, for example `expected a location name, found '(eu'`.
  - `location/negative-only`: `each term needs at least one location without 'not'`.
  - `location/empty`: `the location matches no region that is available here`.
  - `location/conflict`: `location owns the region rules of the pool; do not give it together with regions or exclude_regions, and send location (null to clear it) to change a pool that has one`.
- 422 `this pool runs on connected cloud accounts; give settings.location, not location`, or `this pool runs on cloud keys; give location at the top level, not settings.location`.
- `location/nodes-outside`, `location/alias-empty` and `location/cleared` (after `--location null`) are warnings, not refusals. The change is saved. Tell the user each warning.

**Check**
```bash
mctl pool show <pool>                 # good: the Settings block shows the values you expect. Check "Type" (kubernetes, ci, extend)
```

**Cause**
The change does not fit the pool type, the pool state, or the allowed values. The text names the wrong setting.

**Fix**
Change the command to match the text. Examples: `mctl pool update <pool> --set min_servers=0`, `mctl pool update <pool> --reset <name>`. For `location/unknown-alias` or `location/syntax`, check the expression with `mctl location affinity "<expression>"` (it reads only; it does not check the regions of your pool). For `location/empty`, check the regions of the pool and its cloud accounts (reference/cloud-accounts.md S47). Join names with `and`, `or` and `not`, with no parentheses. `mctl pool update` places `--location` correctly in the request. Do not send region lists with a location. To use region lists again, run `--location null` first: the pool then has no region limit of its own. For a revoke of peerings, See reference/extend.md. Ask first. Every update changes state. Retry a 503 after one minute.

**Escalate**
Escalate when the values are valid and the error stays after 2 tries. Run `bash <skill-folder>/scripts/support-bundle.sh --pool <pool> --org <org-id>`. Add the exact command and error text.

## S87 Kubeconfig not ready, or kubectl cannot connect

**You see**
- `mctl pool kubeconfig <pool>`: `The kubeconfig of pool N is not ready yet; try again in a minute.` (API 409 `KUBECONFIG_NOT_READY`).
- 503 `TENANT_NOT_READY`: `The tenant kubeconfig could not be read; retry shortly`.
- `cloudflared is not installed. Install it (brew install cloudflared), then run mctl pool kubeconfig N --port P again.`
- `cloudflared stopped with exit code N.`
- `kubectl is not installed, so no context was added. Use: export KUBECONFIG=path`.
- `A context named X already exists in ... and points to another cluster. Choose another name with --context.`
- `<path> is a symbolic link; mctl does not write a kubeconfig through it. Give another --out.`
- `<path> changed while mctl merged the context; nothing was written. Run the command again.`
- `The bridge is not started. To start it, run: mctl pool kubeconfig N --port P`.
- kubectl: `connection refused`. The bridge is not running.
- Bridge error `websocket: bad handshake` (text not exact, printed by cloudflared): the credentials were renewed, so the kubeconfig is old.

**Check**
```bash
mctl pool show <pool>                 # good: Status ready. bad: hibernated or provisioning (wake first, see S83)
test -s ~/.kube/mctl-<org>-<pool-id>.yaml && echo present   # good: present. The file holds a client key: never print it
kubectl config get-contexts           # good: a context named <pool> exists
kubectl --context <pool> get nodes    # good: nodes listed. bad: connection refused (the bridge command is not running)
```

**Cause**
The pool is not ready, the local bridge command is not running, a tool is missing, or the credentials changed after a rotation.

**Fix**
Keep this command running in its own terminal: `mctl pool kubeconfig <pool>`. It writes `~/.kube/mctl-<org>-<pool id>.yaml` with mode 0600, merges a context named after the pool, and runs `cloudflared access tcp` in the foreground. kubectl then uses `127.0.0.1:<port>`. After a rotation (S89), run the command again. Use `--port N`, `--context NAME`, `--out FILE` or `--no-merge` to avoid a clash. The command needs an organization owner sign-in (S80). Ask first before you overwrite a kubeconfig.

**Escalate**
Escalate when the pool is `ready` and the kubeconfig stays not ready after 15 minutes. Run `bash <skill-folder>/scripts/support-bundle.sh --pool <pool> --org <org-id>`. Add the exact message and the output of `mctl pool diagnose <pool>`. Never attach the kubeconfig file.

## S88 Pool refuses an operation: hibernated, rotating or not ready

**You see**
- 409 `POOL_HIBERNATED`: `The pool is hibernated; wake it to use its Secrets`, `The pool is hibernated; wake it to read the GitHub App status`, `The pool is hibernated; wake it, then rotate its credentials`.
- 409 `POOL_DELETED`.
- 409 `ROTATION_IN_PROGRESS`: hibernate is blocked while a credential rotation runs.
- Secrets write: 409 `TENANT_NOT_ENCRYPTED`: `The tenant's Secrets are not encrypted at rest (state X); a static key is accepted only once the state is ENCRYPTED`.
- Secrets write: 503 `TENANT_NOT_READY`: `The tenant's secret writer is not ready yet; retry shortly`.
- Secrets write: 422 `The tenant cluster rejected the Secret (HTTP N)` and 502 `The tenant cluster refused the write (HTTP N)`.
- `mctl pool show` prints `Hibernated since` and `Hibernated reason`. `Hibernated reason: PAYMENT_SUSPENDED` means the payment gate. See reference/quota-billing.md.

**Check**
```bash
mctl pool show <pool>                 # good: Status ready. bad: hibernated, with a reason
mctl pool credentials status <pool>   # good: COMPLETED or "No credential rotation was requested for this pool". bad: REQUESTED or RUNNING
```

**Cause**
The operation needs an awake pool, no running rotation, or a tenant that finished its start. Hibernate pauses a pool. A hibernated pool keeps its cluster state. Data on a node local disk does not stay.

**Fix**
- Hibernated: `mctl pool wake <pool> --wait` (Ask first: this starts nodes that cost money). For `PAYMENT_SUSPENDED`, the pool cannot wake. Send an email to support@multicloud.io.
- Rotation running: wait until `mctl pool credentials status <pool>` shows COMPLETED, then run the operation again.
- `TENANT_NOT_ENCRYPTED` or `TENANT_NOT_READY`: wait 5 minutes, then try again. A short problem of this kind is on the Multicloud side.
- Pause a pool on purpose: `mctl pool hibernate <pool>`. It needs the ADMIN scope. Ask first.

**Escalate**
Escalate when `TENANT_NOT_ENCRYPTED` or `TENANT_NOT_READY` stays for 20 minutes. Run `bash <skill-folder>/scripts/support-bundle.sh --pool <pool> --org <org-id>`. Add the exact error and the time of the first error.

## S89 Credential rotation

**You see**
- `mctl pool credentials status <pool>`: `Rotation <id>: <status> (<message>)` and `Steps: admin_kubeconfig DONE, access_token DONE, peerings DONE`. States: `REQUESTED`, `RUNNING`, `COMPLETED`, `FAILED`.
- 404: `No credential rotation was requested for this pool` (no rotation ran).
- 409 `POOL_HIBERNATED`, `POOL_DELETED` or `ROTATION_IN_PROGRESS` when you start a rotation (S88).
- After a rotation, the old kubeconfig does not work (S87).
- For an Extend pool, each `READY` peering goes to `PENDING` and then to `READY` with a new bundle.

**Check**
```bash
mctl pool credentials status <pool>   # good: COMPLETED with all steps DONE. bad: FAILED, or a step not DONE after 15 minutes
mctl pool show <pool>                 # good: Status ready (the pool must be awake)
```

**Cause**
A rotation replaces the admin kubeconfig, the access token and the peering bundles. It needs an awake pool. The certificate authority is not rotated. Old workers keep working for a 24 hour grace period.

**Fix**
- Start: `mctl pool credentials rotate <pool>`. Ask first. The old kubeconfig stops working. MCP tools: `rotate_pool_credentials`, `get_pool_credential_rotation` (scope org:admin).
- After COMPLETED: run `mctl pool kubeconfig <pool>` again.
- Extend peerings: the new bundle must be saved once. Follow the multicloud-extend skill step save-bundle and reference/extend.md. Never print the bundle.
- After a FAILED state: run the rotate command again.

**Escalate**
Escalate when the status is `FAILED` twice, or `RUNNING` for 15 minutes. Run `bash <skill-folder>/scripts/support-bundle.sh --pool <pool> --org <org-id>`. Add the output of `mctl pool credentials status <pool>`.

## S90 Knative add-on not ready or blocked

**You see**
- `mctl pool knative <pool>` prints `Knative on, state ready`. Other states: `off`, `installing`, `removing`, `blocked`, `error`. A reason may follow in brackets, and `, N Knative service(s)`.
- Reason `CUSTOMER_KNATIVE`: the pool already runs its own Knative. Remove it, or keep the add-on off.
- Reason `REMOVAL_STUCK`.
- 422 `UNSUPPORTED_POOL`: `Knative runs only on a kubernetes pool`.
- 409 `KNATIVE_IN_USE`: `Knative has N service(s) in this pool. Delete them first.` mctl prints `Knative has N service(s) in this pool. Delete these Knative services first.`
- 409: `Another change to this add-on won; read it and try again`.
- mctl without a terminal: `Error: Refusing to turn Knative off without confirmation. Run again with --yes.`
- Skipper deploy findings: `pool/knative-not-ready` (409): enable the Knative add-on on the pool and wait until it is ready, then run the command again. `pool/kind-unsupported` (422). `pool/hibernated` (409): wake the pool, then run the command again. `pool/not-encrypted` (409): wait until the encryption state of the pool is ENCRYPTED. `pool/deployer-not-ready`: wait a minute for the pool to publish its deploy identity. `pool/not-found` (404): no such pool in your organization. `app/pool-required` (422).

**Check**
```bash
mctl pool knative <pool>              # good: state ready. bad: installing for more than 15 minutes, blocked or error
mctl pool show <pool>                 # good: Status ready (a hibernated pool gives pool/hibernated)
kubectl --context <pool> get ns | grep -i knative   # CUSTOMER_KNATIVE: a Knative of your own already runs here
```

**Cause**
The add-on is off, still installing, or blocked by a Knative that you installed yourself. Skipper refuses a deploy to a pool where Knative is not ready.

**Fix**
- Turn on: `mctl pool knative <pool> --on`. Ask first.
- Turn off: `mctl pool knative <pool> --off --yes`. Ask first. Delete the Knative services first.
- `CUSTOMER_KNATIVE`: remove your own Knative, or keep the add-on off.
- Pool hibernated: wake it (S88). Then run the skipper command again. See reference/skipper.md.
- MCP tools: `get_pool_knative`, `set_pool_knative`.

**Escalate**
Escalate when the state is `blocked` or `error` and no Knative of your own exists, or `installing` for 20 minutes. Run `bash <skill-folder>/scripts/support-bundle.sh --pool <pool> --org <org-id>`. Add the output of `mctl pool knative <pool> --json`.

## S91 Registry rules refuse an image or a change

**You see**
- Skipper deploy findings: `image/arch-missing`, `image/arch-unrunnable`, `image/too-large`, `image/pull-denied` (the registry refuses the read: no stored token, or a token that cannot read the image; see S128), `image/registry-not-allowed`, `image/registry-unavailable` (a 429, a 5xx or a timeout: the registry is busy, not a rule stop), `image/pool-rules-not-checked`.
- `mctl pool registry-policy <pool>` prints: `Kind`, `Source`, `Editable: yes|no`, `Required platforms`, `Max image size`, `Notice image size`, `Pool platforms`.
- 409 `pool/registry-policy-fixed`: `This pool follows the {hosted|platform} registry rules; they cannot be changed`.
- 422: `required_platforms must hold only linux/amd64 and linux/arm64`.
- 422: `max_image_mb must be 50 to 10000 or null`. The mctl help accepts any whole number from 1. A value below 50 passes mctl and gets 422 from the API.
- 422: `notice_image_mb must not be above max_image_mb`.
- 409: `Another change to these rules won; read them and try again`.
- mctl: `Use --require or --no-require, not both.` and `--reset cannot be combined with the other options.`

**Check**
```bash
mctl pool registry-policy <pool>      # good: Editable yes, platforms match your image. bad: Editable no, or a size below your image
```

**Cause**
The image misses a required platform, is larger than the size limit, comes from a registry the rules refuse, or needs credentials. A pool on hosted or platform rules cannot change them.

**Fix**
- Build the image for the required platforms.
- A private image: make it public, or store a registry token (see S128).
- Change the rules (Editable yes only): `mctl pool registry-policy <pool> --max-image-mb 2000` or `--require linux/arm64` or `--no-require` or `--reset`. Use `off` to remove a size limit. Ask first. Value range 50 to 10000.
- MCP tools: `get_pool_registry_policy`, `set_pool_registry_policy`.
- `image/registry-unavailable`: wait 5 minutes, then deploy again.

**Escalate**
Escalate when the image meets the rules and the finding stays. Run `bash <skill-folder>/scripts/support-bundle.sh --app <app> --no-cluster`. Add the output of `mctl pool registry-policy <pool> --json` and the image name without credentials.

## S92 Pool delete refused

For `POOL_HAS_PEERINGS` on an Extend pool, also see reference/extend.md S111.

**You see**
- mctl without a terminal: `Error: Refusing to delete without confirmation. Run again with --yes.`
- 409 `POOL_HAS_PEERINGS`: `The pool has N peering(s) that are PENDING, READY or FAILED. Revoke them first ..., then delete the pool.`
- MCP `delete_pool`: `The confirm_token is not valid for this call. Nothing was changed.` and `The confirm_token expired.` The `confirm_token` is valid for 5 minutes.
- 409 `ACCOUNT_HAS_NODES` when you remove a cloud account that still runs nodes (S86).

**Check**
```bash
mctl extend peering list <pool>       # bad: a peering of the pool is PENDING, READY or FAILED
mctl pool show <pool>                 # good: the pool and its status
```

**Cause**
The pool still has peerings, or the confirmation is missing or old. Delete is permanent. It cannot be undone.

**Fix**
Revoke the peerings first (MCP tool `delete_peering`; See reference/extend.md). Then run `mctl pool delete <pool> --yes`. Ask first. Deleted data cannot be restored. A deleted pool does not count toward the pool limit (S81).

**Escalate**
Escalate when no peering exists and the delete stays refused. Run `bash <skill-folder>/scripts/support-bundle.sh --pool <pool> --org <org-id>`. Add the exact error text.

## S93 Pool name not found or ambiguous

**You see**
- mctl (exit 4): `No pool named 'X'. Run: mctl pool list`.
- mctl: `Several pools are named 'X' (ids ...). Use the id.`
- API 404: `No such pool in this organization`.

**Check**
```bash
mctl pool list                        # good: the pool is in the list. bad: empty list or other names
mctl auth status                      # check the organization (access.md S1 covers a wrong organization)
```

**Cause**
The name has a typo, the pool is in another organization, the pool was deleted, or two pools share the name.

**Fix**
Use the pool id from `mctl pool list`. For several organizations, add `--org <org-id>` (SKILL.md Rule 4). For sign-in and organization errors, see reference/access.md S1.

**Escalate**
Escalate when the pool is missing in the right organization and it existed before. Run `bash <skill-folder>/scripts/support-bundle.sh --org <org-id>`. Add the pool name and the time it last worked.

## S94 CI pool create or update refused

**You see**
- 422: `GPU classes are enabled in a later release`. The classes `gpu-t4`, `gpu-l4`, `gpu-a10g` and `gpu-l40s` are not open. Only `small`, `medium`, `large` and `xlarge` exist.
- 422 (text not exact): `classes must be a non-empty list without duplicates`; `unknown class(es): ...`; an invalid `spot_policy`; `class_headroom` above 0 refused (only 0 is accepted); `a CI pool cannot add a cloud; create a new pool`; `give exactly one of cloud_accounts (...) and clouds`.
- `mctl pool classes` prints a table: `CLASS KIND SIZE PURCHASE ENABLED USD/H`.

**Check**
```bash
mctl pool classes                     # good: the class you want has ENABLED yes. bad: a GPU class
mctl pool show <pool>                 # shows Classes, Spot policy, CPU units requests, GitHub org
```

**Cause**
The request names a class that is not open, a duplicate, or a setting that a CI pool does not take.

**Fix**
Use open classes: `mctl pool update <pool> --classes medium,large`. Create flags: `--github-org`, `--cloud-account`, `--classes`, `--max-cost-per-hour`, `--spot-policy`, `--cpu-units-requests`, `--class-headroom 0`. Ask first. The MCP tool `list_pool_classes` lists the classes.

**Escalate**
Escalate when the request is valid and the 422 stays. Run `bash <skill-folder>/scripts/support-bundle.sh --pool <pool> --org <org-id>`. Add the command and the error text. See also the multicloud-ci-pool skill.

## S95 CI job stays queued

**You see**
- A GitHub Actions job waits in the state `queued` and no runner starts (text not exact; GitHub shows no error).

**Check**
```bash
mctl pool show <pool>                 # good: Status ready and Classes include the class of your label. bad: hibernated, or the class is missing
mctl pool diagnose <pool>             # read-only. Read "Waiting for" and "Provisioning breaker"
mctl pool cluster <pool>              # good: a node with room. bad: no node, or cost at the limit
```
Check the `runs-on` label in the workflow. The labels are `multicloud-small` (alias `multicloud-2cpu`), `multicloud-medium` (alias `multicloud-4cpu`, bare `multicloud`), `multicloud-large` (alias `multicloud-8cpu`) and `multicloud-xlarge` (alias `multicloud-16cpu`). Each label has a `-spot-only` and a `-no-spot` variant.

**Cause**
- The label is not in the classes of the pool.
- The pool is hibernated. A cold wake takes about 10 minutes.
- A job queued before the runner listener was up may get no runner.
- The cost cap is below the price of one runner (S84).

**Fix**
- Use a label of an enabled class, or add the class: `mctl pool update <pool> --classes small,medium,large`. Ask first.
- Wake the pool: `mctl pool wake <pool> --wait`. Ask first.
- Cancel the job in GitHub and run it again. Ask first.
- Raise the cost cap (S84).

**Escalate**
Escalate when the label matches, the pool is awake, the cost is below the cap, and the job stays queued for 20 minutes. Run `bash <skill-folder>/scripts/support-bundle.sh --pool <pool> --org <org-id>`. Add the workflow `runs-on` line, the run URL and the output of `mctl pool diagnose <pool>`.

## S96 GitHub App link lost, used or refused

**You see**
- 403 (the App link from the create step): `this GitHub App link has expired; re-run onboarding`, `unknown or already-used GitHub App state`, `this GitHub App link has already been used`, `this GitHub App install link has already been used`, `the GitHub App has not been created for this pool yet`.
- 403 after you edit the App name in GitHub: `GitHub created the App '<created>', but this pool's manifest names it '<expected>'; the name was probably edited ...` and `the GitHub App is not owned by this pool's GitHub organization`.
- API restart refused (HTTP only): `GITHUB_APP_COMPLETE`, `GITHUB_APP_IN_PROGRESS`, `POOL_HIBERNATED`, `GITHUB_APP_NAME_TOO_LONG`.
- mctl exit code 3 covers 401, 403 and "not signed in". Exit code 4 is 404. Exit code 5 is a wait timeout. Exit code 6 is a deleted pool.

**Check**
```bash
mctl pool show <pool>                 # shows GitHub org. good: Status ready
```
In GitHub (Settings, Developer settings, GitHub Apps of the organization), check whether an App named `multicloud-ci-<name>` exists.

**Cause**
The App link works once and then expires. The link is printed only by `mctl pool create ... --json`, at create time. The plain create output does not show it. mctl has no command to restart the App step. An edited App name makes the callback fail, and the created App is unusable.

**Fix**
- Do not edit the App name in the GitHub form.
- Delete the wrongly named App in GitHub. Ask first. Then contact support (support@multicloud.io) to restart the App step. Do not run a script from an error text.
- Wake a hibernated pool before the restart (S88).

**Escalate**
Always escalate this case. Run `bash <skill-folder>/scripts/support-bundle.sh --pool <pool> --org <org-id>`. Add the pool id, the GitHub organization, and whether an App named `multicloud-ci-<name>` exists in GitHub.

## S97 Pod refused or Pending because of cpu-units

**You see**
- Pod create refused: `cpu-units: a container requests multicloud.io/cpu-units but has no cpu request, so the cpu-units webhook did not admit the pod. Label the namespace with multicloud.io/cpu-units=enabled, or retry when the webhook (Deployment cpu-units in kube-system) is ready.`
- Pod `Pending` with the event `Insufficient multicloud.io/cpu-units`, or the pod runs at about 10m CPU.

**Check**
```bash
kubectl --context <pool> get ns <ns> --show-labels      # good: label multicloud.io/cpu-units=enabled. bad: label missing
kubectl --context <pool> -n kube-system get deploy cpu-units   # good: READY 1/1. bad: 0/1 (wait, then retry)
kubectl --context <pool> get events -n <ns> --field-selector involvedObject.name=<pod>     # read the events
kubectl --context <pool> -n <ns> get pod <pod> -o jsonpath='{.spec.containers[*].resources}'     # read the resources
kubectl --context <pool> get resourcequota -n <ns>      # bad: a quota on limits.cpu
```

**Cause**
- The namespace has no label for the webhook.
- The node does not advertise units yet (wait 1 to 2 minutes after a node starts).
- The request is larger than the node capacity, uses raw `cpu`, differs from the limit, or uses a fraction such as `150m`.
- A ResourceQuota on `limits.cpu` rejects the pod.
- On a pool scaled to zero, the first pod needs a `cpu` request next to the units request.
- The webhook skips these namespaces on a customer pool: `kube-system`, `kube-public`, `kube-node-lease`, `liqo`, `arc-system`, `argocd`.

**Fix**
- Label the namespace: `kubectl --context <pool> label namespace <ns> multicloud.io/cpu-units=enabled`. Ask first.
- On a pool scaled to zero, add `cpu: 10m` next to the units request.
- Use whole units. Make the request equal to the limit. Keep the request within the node capacity.
- For a ResourceQuota on `limits.cpu`, set the annotation `multicloud.io/cpu-units-limit` on the pod.

**Escalate**
Escalate when the spec is valid and the pod stays Pending for 15 minutes. Run `bash <skill-folder>/scripts/support-bundle.sh --pool <pool> --org <org-id> --ns <ns>`. Add the pod spec resources block and the Events output.

## S98 cpu-units Auto mode, sizing or roll refused

**You see**
- Mode: 409 `PLAN_REQUIRED`: `An up change needs the plan_hash of GET .../cpu-sizing/mode/preview ...`. 409 `PLAN_STALE`: `The plan changed since the preview (workloads or choices); preview again and confirm the new list`. mctl: `The plan changed; run again.` 422: `full_convert_raw applies to mode 'full' only`. mctl without a terminal: `Refusing to change the mode without confirmation. Run again with --yes.`
- Selection 422: `namespace '{ns}' is a system namespace; Auto never changes it`; `units of '{name}' must be 10 to {capacity} ...`; `limit_units of '{name}' must be at least units ...`; `choice 'pinned' needs containers: [...]`; `the pool's node capacity is not known yet (no usage data); pin after the first ...`.
- Roll 409: `POOL_ASLEEP` (`The pool is asleep. ...`); `MODE_ADVISE` (`Auto is off for this pool (mode advise): ...`); `NOTHING_TO_ROLL` (`No pending restart: ...`); `ROLL_ACTIVE` (`A roll of this workload is already queued or running`); `DOWNTIME_REQUIRED` (`The workload has 1 replica. ... Send allow_downtime true to accept`); `ROLL_QUEUE_FULL`. mctl: `Refusing to roll without confirmation. Run again with --yes.`
- Roll state `blocked_pdb` (reason `pdb_timeout` after 30 minutes), `stalled` (a new pod is not Ready after 15 minutes), `not_applied`, `canceled`.
- Sizing: `wait (qualifying/required h)` until 72 hours of data exist. 404 `No usage history for this workload in the window`.
- `setting_status` values: `auto_pending` (applies to new pods only), `auto_waiting_data` (under 72 hours of data), `auto_raw_kept` (a raw cpu request is kept), `auto_excluded` (excluded namespace), `auto_over_cap`, `manifest_units`, `manifest_raw`.

**Check**
```bash
mctl pool cpu-units mode <pool>                 # good: shows the mode (advise, selected or full)
mctl pool cpu-units sizing <pool> --namespace <ns>   # columns WORKLOAD CONTAINER "NOW (REQ/LIM)" P95 MAX "RECOMMENDED (REQ/LIM)" CLIPPED
mctl pool cpu-units rolls <pool>                # good: the roll is running or done. bad: blocked_pdb or stalled
kubectl --context <pool> get pdb -n <ns>        # bad: a PodDisruptionBudget with 0 allowed disruptions blocks the roll
```

**Cause**
The mode change needs a fresh preview and a confirmation. A roll needs an awake pool, mode other than `advise`, a pending change and room to restart. A single-replica workload goes down during a roll.

**Fix**
- Preview, then set: `mctl pool cpu-units mode <pool> --preview full`, then `mctl pool cpu-units mode <pool> --set full --yes`. Ask first. Preview again after `PLAN_STALE`.
- New values apply when pods are created. After `--set`, run `kubectl --context <pool> rollout restart <kind>/<name> -n <ns>`, or roll now: `mctl pool cpu-units roll <pool> <ns> <kind> <name> --yes` (add `--allow-downtime` for one replica). Ask first.
- Cancel a roll: `mctl pool cpu-units cancel <pool> <roll-id>`. Ask first. Pods that were already replaced keep their new values.
- Pin a workload: `mctl pool cpu-units select <pool> <ns> <kind> <name> --pin <container>=<units>[:<limit>]`. Ask first. Pin range: 10 units up to the node capacity. Remove it with `unselect`. Ask first.
- Wake an asleep pool first (S88). Wait for 72 hours of awake data before you trust a recommendation.
- MCP tools: `get_cpu_units_mode`, `preview_cpu_units_mode`, `set_cpu_units_mode`, `set_cpu_units_selection`, `set_cpu_units_selections`, `delete_cpu_units_selection`, `roll_cpu_units_workload`, `roll_cpu_units_workloads`, `list_cpu_units_rolls`, `cancel_cpu_units_roll`, `get_cpu_sizing`, `get_cpu_sizing_history`.

**Escalate**
Escalate when a roll stays `stalled` or `blocked_pdb` and the PodDisruptionBudget allows disruption, or when history stays empty after 72 awake hours. Run `bash <skill-folder>/scripts/support-bundle.sh --pool <pool> --org <org-id> --ns <ns>`. Add the output of `mctl pool cpu-units rolls <pool> --all`.

## S99 Support access and SSH to a node

**You see**
- Support access (you allow Multicloud support to log in): `mctl ssh support allow --pool <pool>` prints `Created consent N: support may log in to pool X until <time>` or `Extended consent N: ...`. `mctl ssh support revoke <id>` prints `Revoked consent N.`
- `--for must be between 5m and 168h, not N seconds.`
- HTTP 404 on `ssh support`: the feature is not on for your environment (ask support@multicloud.io).
- SSH to your own node: `Your IP has no SSH access to <pool>. Run: mctl ssh <node> --yes` (exit 5); `tcp/22 on <ip> did not open within 150 s (grant N). Run the command again in a minute.`; `Node N has no public IP yet (status: ...). Try again when the node is ready.`; `No node 'X'. Run: mctl ssh nodes`; `You answered no. No SSH access was opened.`; `The API sees your address as 'X', not as IPv4. SSH grants need an IPv4 source.`; ssh exit code 255.

**Check**
```bash
mctl ssh support list                 # good: a consent for the pool with state active. bad: none, or expired
mctl ssh nodes --pool <pool>          # good: node ids with a public IP
curl -4 https://checkip.amazonaws.com # your IPv4 address as a third party sees it. It must be IPv4 and match the address mctl uses
```

**Cause**
Support can log in only while a consent is active. Port 22 is closed on every node by default. mctl opens it for your IPv4 address only, and it needs up to about 2 minutes. A certificate lasts 30 minutes.

**Fix**
- Allow support: `mctl ssh support allow --pool <pool> --for 24h`. The default is 4 hours. The range is 5 minutes to 168 hours. Only an organization owner or a key with org:admin can do it. Ask first. In the console, open the pool, the Settings tab and the Support access card.
- End the access: `mctl ssh support revoke <id>`. Ask first. New certificates stop at once. A certificate already issued works up to 30 minutes.
- Log in yourself: `mctl ssh <node> --yes`. Ask first. Put ssh options after `--`. Use a network with IPv4.
- ssh exit 255: run the command again to get a new certificate.

**Escalate**
Escalate when port 22 stays closed 5 minutes after the grant, or a consent is active and support cannot log in. Run `bash <skill-folder>/scripts/support-bundle.sh --pool <pool> --org <org-id>`. Add the consent id from `mctl ssh support list` and the output of the IPv4 check.
