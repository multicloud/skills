# extend: symptom, checks, fix

This file covers Multicloud Extend: wake, no worker, peering (limit 10), preflight, virtual node, Pending pods, NamespaceOffloading, the extend-proxy bridge and its key, proxy-test, Extend ingress hostnames, and pool delete.
Placeholders: `<pool>` pool name, `<org-id>` organization ID, `<slug>` pool slug (the `multicloud.io/pool` label of the virtual node), `<ns>` offloaded namespace (default `my-apps`), `<id>` cloud-account ID, `<peering-id>` peering ID, `<consumer-id>` the `c-` ID of a connector, `<ctx>` kubectl context, `<fqdn>` hostname, `<join-number>` number of a join.
Several organizations: add --org <org-id> to every mctl line (SKILL.md Rule 4).
Texts match mctl 0.34.0. A line marked UNTESTED was not run by the skill authors.
Pool, bridge and peering checks read only. Use mctl 0.28.0 or later (`mctl --version`): the API refuses an older mctl with HTTP 426 (see reference/access.md S20). With an older mctl, run `uv tool upgrade multicloud-cli` or `pipx upgrade multicloud-cli`.
Error lines of mctl have the form `Error: <CODE>: <message>`. Exit codes: 0 ok, 1 other, 2 usage, 3 sign-in, 4 not found, 5 timeout, 6 gone.

| Case | You see (first sign) | Door |
|---|---|---|
| S4 Pool slow to wake or stuck | `Status: waking`, `Waiting for: <code>`, `Provisioning breaker: <code>` | mctl, MCP, console |
| S5 Pool has no worker | `Nodes: 0`, `at_cost_cap`, `Cost per hour: X of Y allowed` | mctl, MCP, kubectl |
| S6 Peering not READY, preflight fails | `SUSPENDED`, `PENDING`, `FAILED`, `pre-flight FAILED` | mctl, MCP, kubectl, helm |
| S7 Virtual node missing or NotReady | no node with `liqo.io/type=virtual-node`, `NotReady` | kubectl |
| S8 Pods Pending on the virtual node | `had untolerated taint {multicloud.io/pool: <slug>}` | kubectl |
| S9 NamespaceOffloading `NoClusterSelected` | phase `NoClusterSelected` | kubectl |
| S10 Bridge 0/1 Ready | `registration failed; backing off`, `NO_HANDSHAKE_AT_POOL` | mctl, kubectl |
| S11 `proxy-test` fails | `000`, `502`, `forward: no backend` | kubectl |
| S100 `mctl extend ...` refused (owner sign-in) | `These commands need an SSO sign-in as an owner: run mctl auth login.` | mctl |
| S101 Extend pool create refused: cloud | `CLOUD_NOT_CONNECTED`, `ACCOUNT_NOT_READY` | mctl, MCP |
| S102 Pool limit or duplicate name | `EXTEND_POOL_LIMIT` (429), `A cluster named '<name>' already exists` | mctl, MCP |
| S103 Peering create refused | `PEERING_LIMIT`, `POOL_HIBERNATED`, `POOL_DISABLED` | mctl, MCP |
| S104 Peering bundle lost or fetch returns 503 | `bundle temporarily unavailable` | mctl, MCP |
| S105 Peering revoke refuses or does nothing | `Refusing to revoke without confirmation. Run again with --yes.` | mctl, MCP |
| S106 `proxy-key create` fails | `Secret <ns>/<secret> exists in context <ctx>. Nothing was created.` | mctl, kubectl |
| S107 Ingress not available or not approved | `INGRESS_NOT_AVAILABLE`, `EDGE_NOT_ON_PLATFORM_CAPACITY` | mctl, MCP |
| S108 Ingress binding rejected | `INVALID_BINDING`, `PEERING_NOT_ACTIVE`, `INGRESS_NOT_ENABLED` | mctl, MCP |
| S109 Hostname add refused | `INVALID_HOSTNAME`, `HOSTNAME_EXISTS`, `CUSTOM_HOSTNAME_LIMIT`, `INGRESS_BUDGET` | mctl, MCP |
| S110 Host not served | `NO_INGRESS`, `CERT_PENDING`, `pending_cname`, `misconfigured` | mctl, MCP, kubectl |
| S111 Pool delete refused | `POOL_HAS_PEERINGS` | mctl, MCP |
| S112 Join with one command shows a warning or failure | `Your firewall blocks outbound UDP port 51820.` | console, kubectl |

## Extend triage (read-only)

Run these in order and report each line. Then match the first bad result to a row of the table above.

```bash
mctl pool show <pool>                        # Status, Nodes, Cost per hour
mctl extend peering list <pool>              # STATUS and MESSAGE of each peering
mctl pool diagnose <pool>                    # lifecycle, gates, bridge handshakes
kubectl config current-context
kubectl -n liqo get pods                     # connector pods Running
kubectl get nodes -l liqo.io/type=virtual-node -L multicloud.io/pool
kubectl -n multicloud-extend-proxy get pods  # bridge, if installed
```

More than one row matches: fix them in table order. A higher row often causes a lower one (a
hibernated pool makes the virtual node NotReady and the bridge 0/1).

---

## S4 Pool slow to wake, or stuck waking

**You see**
- mctl: `Status: waking` or `Status: provisioning` for a long time in `mctl pool show <pool>`.
- mctl: the status line shows `degraded (STATE_STALE)` (status, then the message in brackets). Multicloud has had no state report for the pool for more than 5 minutes.
- mctl: `mctl pool diagnose <pool>` prints `Waiting for: <code>` or `Provisioning breaker: <code>`.
- mctl: `mctl pool wake <pool> --wait` ends with `Timed out after <N>s. Last status: ... Check later with: mctl pool show <id>` (exit 5).
- mctl, MCP, console: the wake returns 402 with the text: `The pool is hibernated because the payment of your organization is suspended. The pool cannot wake until the suspension ends. Send an email to support@multicloud.io.`

**Check**

```bash
mctl pool show <pool>            # good: Status: ready. bad: waking, provisioning, degraded (STATE_STALE), hibernated
mctl pool show <pool> --json | jq '{status, status_message, node_count, hibernated_reason}'   # bad: hibernated_reason PAYMENT_SUSPENDED
mctl pool diagnose <pool>        # good: all Gates yes. bad: a line Waiting for: <code> or Provisioning breaker: <code>
```

Good: `Status: ready`. A wake normally takes 8.5 to 11 minutes. Plan for up to 20 minutes.
MCP: `get_pool` gives the same status. `mctl pool diagnose` has no MCP tool.

| Output | Meaning | Fix |
|---|---|---|
| `Status: hibernated` | The pool sleeps. The virtual node and the bridge wait. | Ask first. Run `mctl pool wake <pool> --wait --timeout 20m` (exit 0 ready, 5 timeout, 6 deleted). MCP: `wake_pool`. |
| `Hibernated reason: PAYMENT_SUSPENDED`, or the 402 text above | The payment of the organization is suspended. The pool cannot wake. | Send an email to support@multicloud.io, as the text says. See also reference/quota-billing.md. |
| `waking` or `provisioning` with the same message for less than 20 minutes | Normal. A spot reclaim on Multicloud's side can make a wake slower. | Wait. Check again once a minute. |
| `waking` or `provisioning` for more than 20 minutes, or `degraded (STATE_STALE)` | The wake is stuck on Multicloud's side. | Escalate. |
| `Provisioning breaker: capacity-starved` | The cloud has no free capacity for the server types of the pool now. | Wait. Ask Multicloud for more server types or regions. Escalate after 20 minutes. |
| `Provisioning breaker: non-capacity` or `no-candidates` | Multicloud stopped new workers after repeated failures, or no server type fits the pool settings. | Escalate. Put the value in the message. |
| `Waiting for:` `WAKE_REQUESTED`, `QUEUED_FOR_BOOTSTRAP`, `WORKERS_BELOW_FLOOR`, `TCP_NOT_READY`, `LIQO_NOT_SYNCED` or `TENANT_RBAC_NOT_READY` | The wake waits on this step. | Normal for less than 20 minutes. After 20 minutes on the same code, escalate with the code. |
| `Waiting for:` `DRAINING_WORKERS` or `CONTROL_PLANE_STOPPING` | The pool goes to sleep. | If someone hibernated the pool, or it was idle, this is normal. Wake it after it sleeps. If nobody expected it, escalate with the code. |
| `Proxy list not published: platform-deny-missing`, `policy-write-failed` or `other` | Multicloud did not publish the bridge to the pool. | Escalate with the code. |

The status `disabled` does not exist for a pool. Do not wait for it.

**Cause**
A wake starts the control plane and the first worker. It waits on the gates `tcp_ready`, `liqo_synced` and `rbac_ready`. A suspended payment or a cloud without capacity blocks the wake.

**Fix**
The fix is in the table. Waking changes state: Ask first.

**Escalate**
Escalate after 20 minutes in `waking` or `provisioning`, or when `STATE_STALE` stays. Run:

```bash
scripts/support-bundle.sh --pool <pool>        # add --org <org-id> with several organizations
```

Add to the message: the pool name, the `status_message`, the code after `Waiting for:` or `Provisioning breaker:`, and the time you started the wake.

---

## S5 Pool has no worker

**You see**
- mctl: `Nodes: 0` in `mctl pool show <pool>`.
- mctl: `Cost per hour: X of Y allowed` with X near Y, or the status `at_cost_cap` in `mctl pool list`.
- kubectl: a pod stays `Pending` on the virtual node.

A pool starts a worker only when a pod waits on the virtual node. A new worker takes about 5.5 minutes. An idle worker stops after `idle_reap_minutes` (10 by default). A default Extend pool keeps `min_servers` = 1 worker, so `Nodes: 0` on a ready pool is unusual. `Nodes: 0` with no waiting pod is normal only if `min_servers` was set to 0 (`mctl pool update <pool> --set min_servers=0`). Otherwise run `mctl pool diagnose <pool>`.

**Check**

```bash
mctl pool show <pool>                  # good: Cost per hour well below the cap. bad: X near Y
mctl pool cluster <pool>               # good: at least one node while a pod runs. bad: no node while a pod waits
kubectl -n <ns> get pods -o wide       # good: pods Running. bad: a pod Pending for the virtual node
```

MCP: `get_pool`, `get_pool_cluster`.

| Output | Meaning | Fix (ask first) |
|---|---|---|
| `Cost per hour: X of Y allowed` with X near Y, or `at_cost_cap` | The cost cap blocks a new worker. The default cap of an Extend pool is 0.2 USD per hour. This cap blocks every GPU worker. | `mctl pool update <pool> --max-cost-per-hour <usd>`. For more workers: `--max-servers <n>` (1 to 100). MCP: `update_pool`. |
| No pod waits | Nothing to run. | Start the workload. |
| A GPU pod waits, no worker after 10 minutes | GPU quota, the cost cap, or the GPU settings. | Check the cost cap first. Then see reference/quota-billing.md for GPU quota. The pool needs `accelerator_names`, and the peering needs `--gpu 1` (S103). |
| The pod waits with a scheduling error | The pod never reaches the pool. | S8. |

Changing `accelerator_names` or `excluded_accelerator_names` of a pool with a PENDING or READY peering gives `POOL_HAS_PEERINGS` (409). Revoke the peerings first (S105). Ask first: revoking cannot be undone. Then change the pool setting with `mctl pool update <pool> --set NAME=VALUE` (see `mctl pool update --help`). Ask first. Then create a new peering (S103). Ask first.

Workers in your AWS account carry the tag `multicloud-cluster-id`:

```bash
aws ec2 describe-instances --region <region> \
  --filters Name=instance-state-name,Values=pending,running Name=tag-key,Values=multicloud-cluster-id \
  --query 'Reservations[].Instances[].[InstanceId,InstanceType,InstanceLifecycle,LaunchTime]' \
  --output text                                              # UNTESTED
```

**Cause**
No pod waits, the cost cap is too low, or the pod cannot reach the pool.

**Fix**
The fix is in the table. Changing the cost cap changes state: Ask first.

**Escalate**
Escalate when `Nodes: 0`, a pod waits, the cost is below the cap, quota is enough, and 20 minutes have passed. Run:

```bash
scripts/support-bundle.sh --pool <pool> --ns <ns>
```

For a pool on your own AWS account, add `--cloud-account <id>` in a second run.

---

## S6 Peering not READY, or the preflight Job fails

**You see**
- mctl: `mctl extend peering list <pool>` shows STATUS `PENDING`, `FAILED`, `REVOKED` or `SUSPENDED`. The columns are `ID CONSUMER STATUS MESSAGE`.
- kubectl: the Job log says `Multicloud peering pre-flight FAILED: installed clusterID=<a>, bundle minted for <b>`.

**Check** (never `mctl extend peering show` here: SKILL.md Rule 3)

```bash
mctl extend peering list <pool>                               # good: STATUS READY. bad: PENDING, FAILED, REVOKED, SUSPENDED
kubectl -n liqo get jobs | grep multicloud-peering-preflight  # good: Complete 1/1. bad: 0/1 or no Job
helm get values liqo-consumer -n liqo -o json \
  | jq -r '.liqo.discovery.config.clusterID, .reflectionKick.remoteClusterID'   # good: the first line equals CONSUMER. bad: it differs
```

MCP: `list_peerings`.
Good: your peering is `READY`. The Job `multicloud-peering-preflight-<slug>-<consumer-id>` is `Complete 1/1`. Its log says `pre-flight OK: clusterID <id>`. The consumer ID (`c-` and 8 hex characters) in the CONSUMER column equals the `clusterID` of the connector.

| STATUS and MESSAGE | Fix (ask first) |
|---|---|
| `SUSPENDED`, "The pool is hibernated..." | `SUSPENDED` is a view: a READY peering of a hibernated or waking pool. Wake the pool (S4). The peering works again by itself. |
| `PENDING` | Wait. The customer guide says that a `PENDING` peering becomes `FAILED` after 20 minutes. The skill authors did not verify this limit (UNVERIFIED). |
| `FAILED`, or the bundle file is empty or lost | Revoke and create a new peering (S105, S103, skill `multicloud-extend`, stage `peering`). Revoking cannot be undone. |
| `REVOKED` | Create a new peering (S103). |
| CONSUMER differs from the connector `clusterID` | The bundle was made for another install. Create a new peering for this connector. |

The MESSAGE of a `FAILED` peering names a reason. The customer guide lists these reasons: `POOL_NOT_READY`, `LIQO_UNAVAILABLE`, `POOL_HIBERNATED`, `POOL_DISABLED`, `POOL_APISERVER_UNREACHABLE`, `IDENTITY_MINT_FAILED`, `CREDENTIALS_ROTATION`, `FEATURE_DISABLED`, `NOT_A_POOL`, `GRANT_DISABLED`, `APISERVER_ENDPOINT_UNCONFIGURED` and `INTERNAL`. A reason that names the pool state (`POOL_NOT_READY`, `POOL_HIBERNATED`) ends after S4. A reason that names Multicloud (`INTERNAL`, `IDENTITY_MINT_FAILED`) needs an escalation.

The preflight Job log:

```bash
kubectl -n liqo logs job/multicloud-peering-preflight-<slug>-<consumer-id>
```

- `Multicloud peering pre-flight FAILED: installed clusterID=<a>, bundle minted for <b>` (or `<liqo not installed>`): the connector is missing or has another ID. Run the `Install command` of the peering again (skill `multicloud-extend`, step `install-connector`). Then apply the bundle again.
- The Job never starts: `kubectl -n liqo get pods` must show the connector pods `Running` first.

A connector that you uninstalled and installed again cannot use an old bundle. Delete the old bundle objects first (`kubectl delete -f multicloud-peering.yaml`, ask first). Then revoke. Then create a new peering. Revoking first leaves Liqo objects that do not delete. If the file is gone, do not guess which objects to delete. Escalate with the peering ID.

**Cause**
The pool sleeps, the connector has another cluster ID than the bundle, or Multicloud could not finish the peering.

**Fix**
The fix is in the tables. Revoke, delete and create all change state: Ask first.

**Escalate**
Escalate when a `FAILED` message names Multicloud (for example `INTERNAL`), `PENDING` stays for more than 20 minutes on a ready pool, or the preflight Job fails twice with the right `clusterID`. Run:

```bash
scripts/support-bundle.sh --pool <pool> --ns <ns>
```

Add: the peering ID, the STATUS and MESSAGE from `mctl extend peering list <pool>`, and the preflight Job log.

---

## S7 Virtual node missing, NotReady or tainted

**You see**
- kubectl: no node in `kubectl get nodes -l liqo.io/type=virtual-node`.
- kubectl: the node shows `NotReady` or `Unknown`, or the node comes and goes.

**Check**

```bash
kubectl -n liqo get pods                                          # good: all Running. bad: CrashLoopBackOff or Pending
kubectl get nodes -l liqo.io/type=virtual-node -L multicloud.io/pool   # good: one node, Ready. bad: none, or NotReady
S=<slug>
kubectl get node "$S" -o jsonpath='{range .status.conditions[*]}{.type}={.status} {.reason}{"\n"}{end}{range .spec.taints[*]}{.key}={.value}:{.effect}{"\n"}{end}'   # good: Ready=True, only the two expected taints. bad: NetworkUnavailable=True
kubectl -n "liqo-tenant-$S" get pods                              # UNTESTED: vk-<slug>-... 1/1 Running
kubectl -n "liqo-tenant-$S" logs "deploy/vk-$S" --tail=100        # UNTESTED
```

Good: one node named `<slug>`, `Ready`, POOL column `<slug>`. Taints: only `multicloud.io/pool=<slug>:NoSchedule` and the own taint of Liqo, `virtual-node.liqo.io/not-allowed` (any value and effect).

| Output | Meaning | Fix |
|---|---|---|
| No virtual node | The bundle is not applied, or the peering is not READY. | S6. |
| `NotReady` while the pool is `hibernated` or `waking` | Normal. | S4: wake, then wait about 5 minutes. |
| `NotReady` or `Unknown` with the pool `ready` | The connector cannot reach the pool. | Check `kubectl -n liqo get pods` (all `Running`). Outbound HTTPS (443) from the cluster must be open. |
| Taint `node.kubernetes.io/network-unavailable`, condition `NetworkUnavailable=True` | A GKE cluster with routes-based networking. | Use a VPC-native cluster. Do not patch the condition. |
| The node is gone. Events say it `does not exist in the cloud provider`. | Old connector chart. | Ask first. Delete the vk pod in `liqo-tenant-<slug>` (a new vk pod starts with the node). Upgrade the connector. Never delete the VirtualNode object. |
| The node turns NotReady every one or two minutes. The vk pod has events `Preempted`. | Your cluster is full. | Free about 115m CPU on a node, or add a node. The customer guide says that chart 0.2.2 or later gives the vk pod a system priority on Kubernetes 1.36 or later, and chart 0.2.3 or later does the same for the Liqo control pods. Upgrade with `helm upgrade ... --reset-then-reuse-values`. |

**Cause**
The connector cannot reach the pool, the pool sleeps, or your cluster has no room for the vk pod.

**Fix**
The fix is in the table. Deleting a pod and upgrading a chart change state: Ask first.

**Escalate**
Escalate when the pool and the peering are `READY`, the connector pods run, outbound 443 is open, and the node stays NotReady for 10 minutes. Run:

```bash
scripts/support-bundle.sh --pool <pool> --ns <ns>
```

---

## S8 Pods Pending on the virtual node

**You see**
- kubectl: a pod in `<ns>` stays `Pending`. The event `FailedScheduling` has one of the texts below.

**Check**

```bash
kubectl -n <ns> get pods -o wide      # good: Running. bad: Pending
kubectl -n <ns> get events --field-selector reason=FailedScheduling \
  -o custom-columns=OBJ:.involvedObject.name,MSG:.message   # good: no event. bad: one of the texts below
```

| Event text | Fix (ask first) |
|---|---|
| `had untolerated taint {multicloud.io/pool: <slug>}` | Add both to the pod: toleration `multicloud.io/pool=<slug>:NoSchedule` and nodeSelector `multicloud.io/pool: <slug>`. |
| `didn't match Pod's node affinity/selector` only | The nodeSelector names another slug. A pool that you create again has a new slug. Change the manifest. |
| `Too many pods`, `Insufficient cpu` or `Insufficient memory` on the virtual node | The request is larger than the peering grant. Lower the request, or create a peering with a larger grant (S103). |
| `quota` in the message | The pod asks for a resource that the grant lacks (a GPU without `--gpu 1`), or a container has no `requests`. |
| `nvidia.com/gpu quota usage exceeded - free 0` after the pool lost a node | The old pod of the same workload shows `Completed` and holds the GPU grant. Delete the `Completed` pod: `kubectl -n <ns> delete pod <name>`. The new pod lands on the pool after 1 to 2 minutes. A pool on chart 0.3.1 or later releases the grant by itself. |
| No event, pod Pending right after a wake | Wait about 30 seconds. |
| The virtual node is NotReady | S7. |

`OffloadingBackOff` events on DaemonSet pods are normal and do not block anything. A DaemonSet on the virtual node shows desired = current + 1. This is expected.

**Cause**
The pod has no toleration or selector for the pool, or the request is larger than the grant.

**Fix**
The fix is in the table. Changing a manifest or a peering changes state: Ask first.

**Escalate**
Escalate when the event says none of the texts above and the virtual node is Ready. Run:

```bash
scripts/support-bundle.sh --pool <pool> --ns <ns>
```

---

## S9 NamespaceOffloading `NoClusterSelected`

**You see**
- kubectl: the phase of the NamespaceOffloading is `NoClusterSelected`.

**Check**

```bash
kubectl get namespaceoffloadings.offloading.liqo.io -A \
  -o custom-columns=NS:.metadata.namespace,PHASE:.status.offloadingPhase   # good: Ready. bad: NoClusterSelected
kubectl -n <ns> get namespaceoffloadings.offloading.liqo.io offloading \
  -o jsonpath='{.spec.clusterSelector.nodeSelectorTerms}'; echo   # good: a selector. bad: empty
kubectl get nodes -l liqo.io/type=virtual-node                    # good: one node. bad: none
kubectl -n liqo logs deploy/liqo-controller-manager --tail=300 \
  | grep -E 'Required value|No NamespaceMaps' | tail -n 3          # bad: one of the two texts
```

Good: PHASE `Ready`.
`NoClusterSelected` has two causes. Find the cause with the second and third commands:

| Selector (2nd command) | Virtual node (3rd) | Controller log | Cause | Fix (ask first) |
|---|---|---|---|---|
| empty | any | `spec.clusterSelector.nodeSelectorTerms: Required value` | The object has no `clusterSelector`. | Apply the NamespaceOffloading of skill `multicloud-extend` (step `offload-namespace`), with `matchExpressions: [{key: liqo.io/type, operator: In, values: [virtual-node]}]`. |
| set | none | `No NamespaceMaps are present` | No virtual node yet. | S6 and S7. The phase changes by itself when the node exists. |

`helm uninstall liqo-consumer` deletes every NamespaceOffloading. After a new install, apply it again.

**Cause**
The selector is missing, or the virtual node does not exist yet.

**Fix**
See the table. Applying an object changes state: Ask first.

**Escalate**
Escalate when the selector is set, the virtual node is Ready, and the phase stays `NoClusterSelected` for 5 minutes. Run:

```bash
scripts/support-bundle.sh --pool <pool> --ns <ns>
```

---

## S10 Bridge (extend-proxy) 0/1 Ready

**You see**
- kubectl: the bridge pods in `multicloud-extend-proxy` show `0/1`, or `CreateContainerConfigError`.
- Bridge log: `registration failed; backing off`, `registration refused for good; retry in 1 h`, or `poll failed; keeping the current peers`.
- mctl: `mctl pool diagnose <pool>` prints `Pool handshake: never` or `stale`, and a hint code such as `NO_HANDSHAKE_AT_POOL`.

A bridge replica is Ready only when two things hold: its registration with Multicloud is active, and at least one WireGuard handshake with the pool is fresh (less than 3 minutes old). The bridge sends WireGuard on UDP 51820 from a random source port to IPv4 addresses of the pool.

**Check**

```bash
mctl pool show <pool>                                   # good: ready. bad: hibernated or waking
mctl pool show <pool> --json | jq '.managed.host_firewall'   # good: true. bad: false
mctl pool diagnose <pool>                               # good: Pool handshake: fresh. bad: never or stale
kubectl -n multicloud-extend-proxy get pods             # good: 1/1 Running. bad: 0/1, CreateContainerConfigError
kubectl -n multicloud-extend-proxy get events --sort-by=.lastTimestamp \
  -o custom-columns=REASON:.reason,MSG:.message | tail -n 5   # bad: secret "extend-proxy-api-key" not found
kubectl -n multicloud-extend-proxy get secret extend-proxy-api-key -o name   # good: the name prints. bad: NotFound
kubectl -n multicloud-extend-proxy get configmap extend-proxy-config -o jsonpath='{.data.config\.yaml}'   # good: pool and peering_id are right. bad: a revoked peering
kubectl -n multicloud-extend-proxy logs deploy/extend-proxy --tail=40   # good: a registered line. bad: registration failed
```

Good: both replicas `1/1 Running`. The log has a line `registered` with `proxy_id`. `pool` and `peering_id` in the ConfigMap match `mctl extend peering list <pool>` (a `READY` peering). Never print the content of the Secret.

`pool diagnose` first. It has one block per bridge replica: `Bridge <pod> (peering <id>): <status>`. `Pool handshake` is `fresh`, `stale`, `never` or `unknown`. `Source IP` is the public IPv4 address that the pool sees for your cluster (your NAT gateway). A hint code at the end of a block names the cause. The mctl 0.13.0 test covered only the hibernated-pool case. The exact text of the other hints can differ.

| Hint code | Cause | Fix (ask first) |
|---|---|---|
| none, `Pool handshake: fresh` | The pool has a handshake from this replica. The tunnel works. | Use the table below for the other causes. |
| `POOL_NOT_RUNNING` | The pool is not running. | S4. Run `pool diagnose` again when the pool is `ready`. |
| `NO_HANDSHAKE_AT_POOL` | The pool never received a handshake from this replica. A new replica or a pool that just woke has none yet. If it stays for more than 5 minutes while the pool is `ready`, outbound UDP 51820 is blocked. | Wait 5 minutes and run `pool diagnose` again. If it stays, see "Outbound UDP 51820 blocked" below. Give the network team the time of the check. |
| `STALE_HANDSHAKE_AT_POOL` | The pool had a handshake before, but none recently. | Check that the replica runs. Then check that UDP 51820 is still allowed (a changed firewall rule or NAT gateway). |
| `REPLICA_NOT_A_PEER_YET` | The pool does not list this replica as a peer yet. | Wait 5 minutes. If it stays, escalate. |
| `POOL_NODE_AGENT_OUTDATED` | The pool nodes cannot report the handshake. The state is unknown. | Use the table below. Escalate if it does not find the cause. |
| A line `Proxy list not published: <code>` | Multicloud did not publish the bridge to the pool. | Escalate with the code. |

A block with status `REMOVING` and a `Last seen` time older than a few minutes belongs to an old pod that no longer runs. Compare its name with `kubectl -n multicloud-extend-proxy get pods`. Ignore the block when that pod is gone.

Then read the first bad result of the other checks, top to bottom:

| Output | Cause | Fix (ask first) |
|---|---|---|
| Pool `hibernated` or `waking` | The pool sleeps. | Normal. Do not act on the bridge. S4: wake the pool. The replicas become Ready by themselves. |
| `CreateContainerConfigError`, event `secret "extend-proxy-api-key" not found` | The bridge key was never saved. | An owner runs `mctl extend proxy-key create --pool <pool> --kube-context <ctx>` (S106). |
| `registration failed; backing off` with `HTTP 401` `Invalid API key` | The key is revoked or wrong. | An owner runs the same command with `--replace` (S106). |
| `registration failed; backing off` with `HOST_FIREWALL_OFF`, or `host_firewall` is `false` | The pool network is not on. | Escalate: Multicloud turns it on. The bridge retries by itself. UNTESTED. |
| `registration failed; backing off` with `POOL_HIBERNATED` or `WG_MESH_NOT_ON` | The pool is not ready yet. | Wait for S4. UNTESTED. |
| `registration failed; backing off` with `WG_PROXY_KEY_IN_USE` | The key is registered on another peering. | Use one key per peering. Make a new key with `--replace` (S106). UNTESTED. |
| `registration refused for good; retry in 1 h` with `PEERING_REVOKED` | The ConfigMap names a revoked peering. | Put the `READY` peering ID into `peering_id` (skill `multicloud-extend`, step `proxy-manifest`). Apply. Then run `kubectl -n multicloud-extend-proxy rollout restart deploy/extend-proxy`. UNTESTED. |
| `registration refused for good` with `POOL_DISABLED` | Multicloud disabled the pool. | Escalate. UNTESTED. |
| `poll failed; keeping the current peers` | The bridge cannot reach the Multicloud API. | Allow outbound HTTPS 443 from the cluster to `api.multicloud.io`. UNTESTED. |
| `cannot create the WireGuard device` or `peer sync failed` | A node or kernel problem in your cluster. | Escalate with the log. UNTESTED. |
| A `registered` line, the pool is ready, `host_firewall` is true, no error after it, and both replicas stay 0/1 for more than 3 minutes | Outbound UDP 51820 is blocked. The log does not name this cause. | See below. |

The exact text of the bridge log lines can differ from the text in this table.

**Outbound UDP 51820 blocked.** `NO_HANDSHAKE_AT_POOL` from `pool diagnose` is the pool's own proof that no handshake arrives. Use it, together with the bridge log, when you talk to the network team. To prove it from your side too, the test must end on a listener outside your network. A UDP send exits 0 even when a firewall drops the packet.

1. Start a listener on a host with a public IPv4 address: `nc -u -l 51820`.
2. Ask first. Send one packet from inside the cluster:

   ```bash
   kubectl run udp-check --rm -i --restart=Never --image=busybox:1.36 -- sh -c \
     'echo multicloud-udp-test | nc -u -w 2 <outside-ip> 51820'
   ```

3. The text `multicloud-udp-test` must arrive at the listener. `nc` that prints nothing and exits 0 proves nothing.

If you have no such host, ask the network team for a written answer. The rule they must allow: outbound UDP 51820 from every cluster node (or the NAT gateway) to any IPv4 address, from any source port, with return traffic. Nothing inbound. Then tell Multicloud the time of the test, so they can confirm on the pool side that handshakes arrive. Never invent a Multicloud test endpoint.

`kubectl rollout restart` while no replica is Ready leaves the old pods running beside the new one. This is normal: the rollout waits for a Ready pod.

**Cause**
The pool sleeps, the key is missing or wrong, the ConfigMap names a wrong peering, or a firewall blocks outbound UDP 51820.

**Fix**
The fix is in the tables. Creating a key, restarting a Deployment and changing a ConfigMap change state: Ask first.

**Escalate**
Escalate when UDP 51820 is proven open (the test text arrived), the pool and the peering are ready, `host_firewall` is true, and the replicas stay 0/1. Escalate also when `pool diagnose` shows `Pool handshake: fresh` but the replicas stay 0/1: the bridge does not see the handshake that the pool sees. Run:

```bash
scripts/support-bundle.sh --pool <pool> --ns <ns>
```

Put the bridge log and the output of `mctl pool diagnose <pool>` in the message.

---

## S11 `proxy-test` fails

**You see**
- kubectl: the curl test returns `000` and `Could not connect to server`, or `502`.
- Bridge log: `forward: no backend`, `connection refused` to an `fd00:...` address, or `node filter removed every pool pod of the Service`.

**Check** (Ask first: it starts one short pod in `default`. It is the test of skill `multicloud-extend`, step `proxy-test`, with route `vllm-pool` and port 8000.)

```bash
kubectl -n default run proxy-test --rm -i --restart=Never --image=curlimages/curl:8.10.1 -- \
  curl -sS -m 10 -o /dev/null -w '%{http_code}\n' http://vllm-pool.multicloud-extend-proxy.svc:8000/   # good: any HTTP status. bad: 000 or 502
kubectl -n <ns> get pods -o wide   # good: the pod has an IP. bad: no IP
```

Good: any HTTP status (`200`; vLLM answers `401` without its key).

| Output | Cause | Fix (ask first) |
|---|---|---|
| `000` and `Could not connect to server` | No bridge replica is Ready. | S10. |
| The workload pod has no IP in `get pods -o wide` | The pod ran before you installed connector chart 0.3.1 or later, and you did not restart it. | `kubectl -n <ns> rollout restart deployment/<name>`. For a bare pod: delete it and apply it again. |
| `502`, or the bridge log says `forward: no backend` | No pod of the target Service runs on the pool, or it has no IP. | Check the route in the ConfigMap (`namespace`, `service`, `port`). Check that the pod runs on the virtual node. |
| The bridge log says `connection refused` to an `fd00:...` address | The server listens only on IPv4. Pool pods have only an IPv6 address. | nginx: `listen [::]:80;`. vLLM: `--host ::`. Then restart the pod. |
| The bridge log says `node filter removed every pool pod of the Service` | The pool slug in the bridge config differs from the virtual node name. | Put the slug from `kubectl get nodes -l liqo.io/type=virtual-node` into the ConfigMap. |

The EndpointSlice of a Service that selects pool pods stays empty. This is normal: the bridge finds the pods itself.

**Cause**
No bridge replica is Ready, the pod has no address, or the server does not listen on IPv6.

**Fix**
The fix is in the table. Restarting a workload changes state: Ask first.

**Escalate**
Escalate when the bridge is Ready, the pod runs on the virtual node with an IPv6 address, the server listens on `::`, and the test still fails. Run:

```bash
scripts/support-bundle.sh --pool <pool> --ns <ns>
```

---

## S100 `mctl extend ...` refused: owner sign-in needed

**You see**
- mctl: `Error: ...` with the line `These commands need an SSO sign-in as an owner: run mctl auth login.` (exit 3). The commands `mctl extend create`, `peering ...`, `proxy-key ...` and `ingress ...` use owner routes. An API key gets 403 on them.

**Check**

```bash
mctl auth status                          # good: a user sign-in as an owner. bad: an API key only, or a member role
[ -n "$MULTICLOUD_API_KEY" ] && echo set  # bad: set (an API key can override the sign-in). Never print it.
```

Good: a user sign-in (SSO) as an owner of the organization. Bad: only an API key, or a member role.

**Cause**
These commands accept a sign-in token (SSO) of an owner only. An API key has no right on them.

**Fix**
Ask first. Run `mctl auth login`. An owner of the organization must sign in. A member can ask an owner to run the command. For the scope of an API key, see reference/access.md.

**Escalate**
Escalate only when the owner is signed in and the error stays. Run `scripts/support-bundle.sh --pool <pool>` and add the exact `Error:` line.

---

## S101 Extend pool create refused: cloud account

**You see**
- mctl: `mctl extend create <name>` ends with `CLOUD_NOT_CONNECTED` (409). The text starts: `You have not connected your cloud yet. An Extend pool runs on your own cloud account.`
- Other codes for the cloud account: `CLOUD_ACCOUNT_NO_ACCESS` (403), `NOT_FOUND` (404), `ACCOUNT_NOT_READY` (409), `INVALID_POOL_REQUEST` (422), `CREDENTIALS_UNAVAILABLE` (503). Only `CLOUD_NOT_CONNECTED` has an exact text here. For the others the text is not exact.

**Check**

```bash
mctl cloud-account list           # good: an account in your organization. bad: an empty list
mctl cloud-account show <id>       # good: verified. bad: not verified or missing permissions
```

MCP: `list_cloud_accounts`, `create_extend_pool`.
Good: an account with a verified state. Bad: no account, or an account that is not verified.

**Cause**
An Extend pool runs on your own cloud account. The organization has no ready account, or the `--cloud-account` ID is not yours or not verified.

**Fix**
Connect and verify the cloud account. See reference/cloud-accounts.md. Then run `mctl extend create <name> --cloud-account <id>` again. `ACCOUNT_NOT_READY` means the account is not verified yet. `CREDENTIALS_UNAVAILABLE` (503) is temporary: retry after a few minutes. Creating a pool changes state: Ask first.

**Escalate**
Escalate when the account is verified and the error stays, or `CREDENTIALS_UNAVAILABLE` stays for 15 minutes. Run:

```bash
scripts/support-bundle.sh --cloud-account <id>
```

---

## S102 Extend pool limit or duplicate name

**You see**
- mctl: `EXTEND_POOL_LIMIT` (HTTP 429): `Your organization has reached the limit of <cap> active pools. Delete a pool to create another.` The default cap is 3. Multicloud can set another cap for an organization.
- mctl: 409 `A cluster named '<name>' already exists in this organization.`
- mctl: a name error. A pool name has 1 to 40 characters from `a-z`, `0-9` and `-`, and starts and ends with a letter or digit.

**Check**

```bash
mctl pool list                 # good: fewer active pools than the cap. bad: the cap is reached (deleted pools do not count)
```

MCP: `list_pools`.

**Cause**
The organization holds the maximum number of active pools, or the name is in use.

**Fix**
Ask first. Delete a pool that you do not use (S111). Or choose another name. For a higher cap, send an email to support@multicloud.io.

**Escalate**
Escalate when the list shows fewer active pools than the cap and the error stays. Run `scripts/support-bundle.sh --pool <pool>` (use the name of one existing pool) and add the exact error.

---

## S103 Peering create refused

**You see**
mctl, MCP or console, after `mctl extend peering create <pool>`:
- 409 `PEERING_LIMIT`: `Pool '<name>' has 10 active peerings. Revoke one to create another.`
- 409 `POOL_HIBERNATED`: `Pool '<name>' is hibernated. Wake it first: POST /api/v1/extend/pools/<name>/wake.`
- 409 `POOL_DISABLED`: `Pool '<name>' is disabled.`
- 409 `PEERING_EXISTS`: `Pool '<name>' already has an active peering for consumer_cluster_id '<id>'. Revoke it first or use another consumer cluster.`
- 404 `CONSUMER_NOT_FOUND`: `No active peering with consumer_cluster_id '<id>' in your organization.`
- 404: `No pool named '<name>' in your organization.`
- 503: `Could not allocate a peering id. Retry.`
- 5xx: mctl adds `The peering may exist already. Check with: mctl extend peering list <pool>`.

**Check**

```bash
mctl pool show <pool>                  # good: ready. bad: hibernated
mctl extend peering list <pool>        # good: fewer than 10 active peerings. bad: 10 PENDING, READY or REVOKING
```

MCP: `get_pool`, `list_peerings`, `create_peering`.

**Cause**
A pool takes at most 10 active peerings. A `REVOKED` peering frees its slot. A `FAILED` peering frees it when its cleanup is done. `REVOKING` and `FAILED` with cleanup open still count. A hibernated pool takes no new peering.

**Fix**
Ask first for each step.
- `PEERING_LIMIT`: revoke one peering that you do not use (S105). Then create again.
- `POOL_HIBERNATED`: run `mctl pool wake <pool> --wait` (S4). Then create again.
- `POOL_DISABLED`: Multicloud disabled the pool. Escalate.
- `PEERING_EXISTS`: use the existing peering, or revoke it (S105) first.
- `CONSUMER_NOT_FOUND`: the `--consumer-cluster-id` must belong to a connector that you installed with an earlier peering. Check the CONSUMER column of `mctl extend peering list <pool>`. Without the option, the command makes a new consumer ID.
- 503 or 5xx: wait one minute. Run `mctl extend peering list <pool>`. Create again only when no new peering shows.
- The size of the grant: `--cpu-millicores` (100 to 1000000), `--memory-mb` (128 to 4000000), `--pods` (1 to 10000), `--ephemeral-storage-mb` (1024 to 10000000), `--gpu` (0 to 1000). A value outside the range gives an error that names the field (text not exact).
- A new peering prints `Install command: <helm>` and `Next: mctl extend peering show ...`. With `--consumer-cluster-id` (a connector that exists already), the command is a `helm upgrade` in place of a `helm install`.

**Escalate**
Escalate for `POOL_DISABLED`, or when a 503 stays for 10 minutes. Run:

```bash
scripts/support-bundle.sh --pool <pool>
```

---

## S104 Peering bundle lost, or the fetch returns 503

**You see**
- mctl: the bundle file `multicloud-peering.yaml` is missing or empty, and the peering is `READY`.
- mctl or HTTP: 503 with `bundle temporarily unavailable` on the first fetch of a READY peering. (The text is from the API route for API keys. The text on the owner route is not exact.)
- mctl: after the first fetch, `The bundle is shown only once. Save it now.`

**Check**

```bash
test -s multicloud-peering.yaml && echo "bundle file present"     # good: present. bad: no output. Do not print the file
mctl extend peering list <pool>                                    # good: READY. bad: FAILED or REVOKED
```

Never run `mctl extend peering show` to find out whether the bundle exists (SKILL.md Rule 3). The first successful read clears the bundle.

**Cause**
Multicloud gives the bundle once, at the first read of a READY peering. After that it is not stored. A failed read (503) does not clear the bundle.

**Fix**
Ask first.
- After a 503: the fetch step of skill `multicloud-extend` may run again after one minute. A failed fetch keeps the bundle.
- A lost bundle cannot return. Revoke the peering (S105). Create a new peering (S103). Fetch and save the new bundle once.

**Escalate**
Escalate when the 503 stays for 10 minutes. Run `scripts/support-bundle.sh --pool <pool>`. Never put the bundle in the message.

---

## S105 Peering revoke refuses or does nothing

**You see**
- mctl: `Error: Refusing to revoke without confirmation. Run again with --yes.` (no terminal, no `--yes`).
- mctl: `Nothing revoked.` (exit 1) after you declined the prompt.
- mctl: `Revoke started.` and the status `REVOKING` stays.
- MCP: `The confirm_token expired. Nothing was changed. Call the tool again without confirm_token to get a new token.`

**Check**

```bash
mctl extend peering list <pool>        # good: REVOKED. bad: REVOKING for a long time, or still READY
```

MCP: `list_peerings`, `delete_peering`. The MCP tool works in two steps: the first call returns a `confirm_token` that expires after 5 minutes. The second call, with the same arguments and the token, revokes.

**Cause**
`mctl extend peering delete` asks for confirmation. Revoking cannot be undone and removes the link from your cluster to the pool.

**Fix**
Ask first. Run `mctl extend peering delete <pool> <peering-id> --yes`. A `REVOKING` peering finishes by itself. Before you revoke, delete the bundle objects in your cluster if you installed them (S6).

**Escalate**
Escalate when `REVOKING` stays for 30 minutes. Run `scripts/support-bundle.sh --pool <pool>` and add the peering ID.

---

## S106 `mctl extend proxy-key create` fails

**You see**
- mctl: `Secret <ns>/<secret> exists in context <ctx>. Nothing was created. To write a new key, run again with --replace.`
- mctl: `The API answer holds no key. Nothing was written.`
- mctl: `A key named extend-proxy-<pool> may exist without a Secret. Check the console (Account, API keys) and revoke it.`
- mctl: `The Secret is unchanged. The new key <prefix> was revoked and deleted.`
- mctl: the namespace is missing, or `kubectl` is not on the PATH.
- mctl: the owner sign-in text of S100.

**Check**

```bash
command -v kubectl                                                            # good: a path. bad: no output
kubectl --context <ctx> get namespace multicloud-extend-proxy -o name        # good: the name prints. bad: NotFound
kubectl --context <ctx> -n multicloud-extend-proxy get secret extend-proxy-api-key -o name   # good: NotFound before the first create. bad: it exists (use --replace)
mctl auth status                                                              # good: signed in as an owner
```

Never print the content of the Secret.

**Cause**
The command needs: an owner sign-in, `kubectl`, the namespace `multicloud-extend-proxy` (apply the bridge manifest first), and no Secret with that name. It writes the key straight into the Secret and never shows it. The key is named `extend-proxy-<pool>`, has the scope `extend:proxy`, and works for all Extend pools of the organization.

**Fix**
Ask first.
- Missing namespace: apply the bridge manifest (skill `multicloud-extend`, step `proxy-manifest`). Then run `mctl extend proxy-key create --pool <pool> --kube-context <ctx>`.
- Secret exists, and you need a new key: add `--replace`. The command then prints `Next: kubectl --context <ctx> -n <ns> rollout restart deployment`. Run that restart. Revoke the old key in the console (Account, API keys).
- Other namespace or Secret name: add `--namespace <ns>` or `--secret <name>`.
- An orphan key (a key without a Secret): revoke it in the console (Account, API keys). Run the command again.

**Escalate**
Escalate when the owner is signed in, the namespace exists, and the error is not in the list. Run `scripts/support-bundle.sh --pool <pool>` and add the exact `Error:` line. Never paste a key.

---

## S107 Ingress not available, or not approved

**You see**
- mctl or MCP: 503 `INGRESS_NOT_AVAILABLE`: `Ingress is not available on this environment.` or `Ingress is not available right now. Retry later.`
- mctl or MCP: 409 `EDGE_NOT_ON_PLATFORM_CAPACITY`: `Ingress needs a pool on your connected cloud accounts, or an organization approved for Multicloud capacity ingress. Send an email to support@multicloud.io.`
- mctl: `Ingress: off. Turn it on with: mctl extend ingress set POOL`

**Check**

```bash
mctl extend ingress show <pool>        # good: Ingress: on. bad: Ingress: off
mctl pool show <pool>                  # good: the pool runs on your own cloud account. bad: it does not
```

MCP: `get_extend_pool_ingress`, `get_pool`.

**Cause**
A 503 means the service is not on for this environment, or it is busy. A 409 means that the pool does not run on your own connected cloud account, and the organization has no approval for Multicloud capacity ingress.

**Fix**
- 503 `Retry later`: wait and run the command again. No customer fix.
- 409: Ask first. Create the pool with `--cloud-account <id>` (S101), or send an email to support@multicloud.io for an approval.
- `Ingress: off`: Ask first. Run `mctl extend ingress set <pool> --peering-id <peering-id> --consumer-namespace <ns>`. MCP: `set_extend_pool_ingress`.

**Escalate**
Escalate when the 503 stays for 30 minutes. Run `scripts/support-bundle.sh --pool <pool>` and add the exact code.

---

## S108 Ingress binding rejected

**You see**
mctl or MCP, after `mctl extend ingress set`, `sub add` or `hostname add`:
- 422 `INVALID_BINDING`: `This pool takes mode <allowed> only.`
- 422 `INVALID_BINDING`: `consumer_namespace has at most 52 characters on a peering pool.`
- 422 `INVALID_BINDING`: `namespace and consumer_namespace differ. Send one of them.`
- 422 `INVALID_BINDING`: `peering_id is not allowed on a pool with mode direct.`, `namespace required.`, or `peering_id and consumer_namespace required.`
- 409 `PEERING_NOT_ACTIVE`: `Peering <id> is not an active peering of this pool. Use a PENDING or READY peering of this pool.`
- 409 `INGRESS_NOT_ENABLED`: `This pool has no ingress label yet. Enable ingress first: PUT .../ingress.`
- 400 `TLS_SECRET_REQUIRED`: `tls_mode customer needs tls_secret_name.`
- 400 `TLS_SECRET_NOT_ALLOWED`: `tls_secret_name is only valid with tls_mode customer.`

**Check**

```bash
mctl extend peering list <pool>        # good: the peering is PENDING or READY. bad: FAILED, REVOKED, or not in the list
mctl extend ingress show <pool>        # good: Ingress: on. bad: Ingress: off
```

**Cause**
An Extend pool takes mode `peering`: each host binds to one peering and one namespace in your cluster. The command lacks one of them, or the peering is not active, or ingress is not on yet.

**Fix**
Ask first.
- `mctl extend ingress set <pool> --peering-id <peering-id> --consumer-namespace <ns>` enables ingress and binds the pool name. Run it before `sub add` or `hostname add`.
- `mctl extend ingress sub add <pool> <name> --peering-id <peering-id> --consumer-namespace <ns>`.
- A TLS Secret of your own: `--tls-mode customer --tls-secret-name <secret>`. Use both options together, or neither.
- A namespace name has at most 52 characters.

**Escalate**
Escalate when the options are right and the error stays. Run `scripts/support-bundle.sh --pool <pool>` and add the exact code and the output of `mctl extend ingress show <pool>`.

---

## S109 Hostname add refused: name, limit or budget

**You see**
mctl or MCP, after `mctl extend ingress sub add` or `hostname add`:
- 422 `INVALID_HOSTNAME`: `The hostname must be a DNS name of at least three labels, for example app.example.com. No wildcard, no IP address.`
- 422 `CUSTOM_HOSTNAME_NOT_ALLOWED`: `Hostnames under <suffix> are not allowed. Use your own domain.` (Not allowed: `multicloud.io`, `multicloud.ing`, and internal suffixes such as `local` and `internal`.)
- 409 `HOSTNAME_EXISTS`: `The hostname <fqdn> is already used.` (sub-host) or `The hostname <fqdn> is already registered.` (custom host)
- 409 `HOSTNAME_TOMBSTONED`: `This hostname is tombstoned and cannot be bound.`
- 409 `CUSTOM_HOSTNAME_LIMIT`: `An organization has at most <n> custom hostnames.` (default 20)
- 429 `INGRESS_BUDGET`: `Your organization created too many new hostnames of this kind in the last <window> (at most <n>). Retry in <s> s.`
- 429 `url/platform-host-budget`: `New multicloud.ing hostnames are limited platform-wide to <n> per <window>, shared by all organizations; this limit is not caused by your organization alone. Retry in <s> s.`

**Check**

```bash
mctl extend ingress show <pool>                 # good: the new name is not in the list. bad: it exists already
mctl extend ingress hostname list <pool>        # good: fewer custom hosts than the limit. bad: at the limit
mctl extend ingress sub list <pool>             # good: the name is free. bad: the name exists
```

MCP: `get_extend_pool_ingress`, `add_extend_pool_custom_hostname`, `add_extend_pool_sub_hostname`.

**Cause**
The name has fewer than three labels, uses a wildcard or an IP address, is under a denied domain, or is in use. Or the organization reached the limit of custom hosts, or created too many new names in 7 days (tombstoned names count).

**Fix**
- `INVALID_HOSTNAME`, `CUSTOM_HOSTNAME_NOT_ALLOWED`: use a name under your own domain with at least three labels, for example `app.example.com`.
- `HOSTNAME_EXISTS`: choose another name, or delete the old host if it is yours (Ask first; delete and rebind need an organization admin).
- `HOSTNAME_TOMBSTONED`: a deleted sub-host name cannot be used again on this pool. Choose another name. A deleted custom host can be added again.
- `CUSTOM_HOSTNAME_LIMIT`: delete a custom host that you do not use: `mctl extend ingress hostname delete <pool> <fqdn> --yes` (Ask first).
- `INGRESS_BUDGET` and `url/platform-host-budget`: wait the time that the message gives, then try again. No customer fix.

**Escalate**
Escalate when a limit blocks real work and you need a higher value: send an email to support@multicloud.io. Run `scripts/support-bundle.sh --pool <pool>` and add the exact code and message.

---

## S110 Host not served: 404, certificate pending, CNAME not verified

**You see**
- mctl: in `mctl extend ingress show <pool>`, a host shows `host_state` `NO_INGRESS`, `CERT_PENDING`, `NO_POOL_ENDPOINTS`, `WRONG_NAMESPACE` or `ROUTE_CONFLICT`, with `cert`, `CNAME to`, `namespace`, `peering` and a hint line under the host.
- mctl: the hint for `NO_INGRESS`: `No Ingress for <fqdn> in namespace <ns> has the annotation multicloud.io/edge: "true". Add it to your Ingress.` Often with `Also check that peering <id> is READY (mctl extend peering list).`
- mctl: `mctl extend ingress hostname check <pool> <fqdn>` shows a state `pending_cname`, `verified`, `misconfigured` or `suspended`.
- Browser: the host answers 404.

**Check**

```bash
mctl extend ingress show <pool>                        # good: host_state SERVED, cert ready. bad: any other host_state
mctl extend ingress hostname check <pool> <fqdn>      # good: verified. bad: pending_cname, misconfigured (reads the stored result; no DNS lookup)
mctl extend peering list <pool>                        # good: the bound peering is READY. bad: any other status
kubectl -n <ns> get ingress \
  -o jsonpath='{range .items[*]}{.metadata.name}{" class="}{.spec.ingressClassName}{" edge="}{.metadata.annotations.multicloud\.io/edge}{"\n"}{end}'   # UNTESTED. good: class=multicloud edge=true. bad: edge= is empty
```

MCP: `get_extend_pool_ingress`, `check_extend_pool_custom_hostname`.

| You see | Cause | Fix (ask first) |
|---|---|---|
| `NO_INGRESS` | No Ingress with the annotation `multicloud.io/edge: "true"` for this host in the bound namespace, or the peering is not READY. | Add the annotation and `spec.ingressClassName: multicloud` to the Ingress. Check the peering (S6). |
| `CERT_PENDING` | The platform has not issued the certificate yet. | Wait a few minutes. For a custom host, check the CNAME. |
| `NO_POOL_ENDPOINTS` | The Service has no pod on the pool. | Pin every replica of the app to the pool (S8). |
| `WRONG_NAMESPACE` | The Ingress for the host is in another namespace than the binding. | Move the Ingress, or rebind the host: `mctl extend ingress set <pool> --peering-id <peering-id> --consumer-namespace <ns>`. |
| `ROUTE_CONFLICT` | Two Ingresses claim the same host and path. | Delete one of the rules. |
| `pending_cname` | The CNAME of the custom host is not verified yet. | Create the record that the hint names: `CNAME <fqdn> -> <target>`. Copy the target from the output of `hostname add` or `hostname check`. The check runs every 10 minutes. |
| `misconfigured` | The CNAME does not point to the target. A verified host that fails 3 checks in a row (about 3 days) also shows this. | Correct the record. Keep it after the verification. |
| `suspended` | The platform suspended the host. | Send an email to support@multicloud.io. |

The `host_state` values `NO_POOL_ENDPOINTS`, `WRONG_NAMESPACE` and `ROUTE_CONFLICT` are from the customer guide (text not exact). The guide says the CNAME target is "the pool name". The API returns the pool label name as the target. Use the target from the command output.
A certificate of your own (`--tls-mode customer`) needs a DNS-01 issue. HTTP-01 does not work. The Secret must be in the bound namespace of your cluster.

**Cause**
The edge serves only Ingress objects with the annotation, in the bound namespace, with a READY peering and pods on the pool. A custom host also needs a verified CNAME.

**Fix**
The fix is in the table. Changing an Ingress or a DNS record changes state: Ask first.

**Escalate**
Escalate when the Ingress is right, the peering is READY, the CNAME is verified, and the host stays not served for 30 minutes. Run:

```bash
scripts/support-bundle.sh --pool <pool> --ns <ns>
```

Add the output of `mctl extend ingress show <pool>`.

---

## S111 Pool delete refused

For `--yes` and the MCP `confirm_token`, see reference/pools.md S92.

**You see**
- mctl, MCP: `POOL_HAS_PEERINGS`: `The pool has N peering(s) that are PENDING, READY or FAILED. Revoke them first (DELETE .../peerings/{peering_id}), then delete the pool.`
- 409 `POOL_DELETED`: the pool was deleted already. Wake and hibernate apply only to a live pool.
- 409 `ROTATION_IN_PROGRESS` (text not exact): a credential rotation runs.
- 503: `the pool is being updated concurrently; retry in a moment`.
- MCP: `The confirm_token expired. Nothing was changed. Call the tool again without confirm_token to get a new token.`

**Check**

```bash
mctl extend peering list <pool>   # good: every peering REVOKED. bad: PENDING, READY or FAILED
mctl pool show <pool>            # good: a live pool. bad: deleting or deleted
```

MCP: `list_peerings`, `get_pool`, `delete_pool`. The MCP tool `delete_pool` works in two steps with a `confirm_token` (expires after 5 minutes). It has a `cascade` option: read the tool description before you set it.

**Cause**
A pool with active peerings cannot be deleted. Peerings must be revoked first.

**Fix**
Ask first. Deleting a pool cannot be undone: workloads on the pool stop.
1. Revoke each peering: `mctl extend peering delete <pool> <peering-id> --yes` (S105).
2. Wait until `mctl extend peering list <pool>` shows only `REVOKED`.
3. Run `mctl pool delete <pool>` (add `-y` to skip the question).
For `ROTATION_IN_PROGRESS` and the 503, wait one minute and try again.

**Escalate**
Escalate when all peerings are `REVOKED` and the delete still fails for 15 minutes. Run `scripts/support-bundle.sh --pool <pool>` and add the exact code.

---

## S112 Join with one command shows a warning or failure

**You see**
Console (the Join card of the pool page) shows six steps: answered, cluster, network, install, link, ready. A step shows a warning or a failure with one of these titles (the exact texts can differ):
- `Your cluster cannot reach the Multicloud API.`
- `Your firewall blocks outbound TCP port 443 to a required address.`
- `Your firewall blocks outbound UDP port 51820.` (a warning; the join still finishes)
- `The credentials you used are not cluster-admin.`
- `Your Kubernetes version is too old.` (Extend needs Kubernetes 1.28 or later)
- `Your cluster has too little free CPU.` (the join needs about 115 millicores free on one node)
- `Your cluster cannot pull the Multicloud images.`
- `Another Liqo installation runs on this cluster.`
- `The join link has expired.` or `The join link was already used.` (a link works for 30 minutes and one time)
- `The pool is hibernated.` or `The pool was deleted.`

**Check**

```bash
kubectl config current-context                                         # good: the cluster you want to join. bad: another cluster
kubectl -n multicloud-join get pods,jobs                               # good: the Job completes. bad: Error or Pending
kubectl -n multicloud-join logs job/join-<join-number> --tail=50      # UNTESTED. bad: an error line that names the problem
kubectl get nodes -l liqo.io/type=virtual-node                         # good: one node after the join. bad: none
```

The join number shows on the page. The page also updates by itself.

**Cause**
Each title names the cause. The join runs one Job in your cluster with cluster-admin rights for the time of the join.

**Fix**
Ask first for each step.
- TCP 443 or image pull: ask the network administrator to allow outbound TCP 443 to the Multicloud API, `registry-1.docker.io` and `ghcr.io`. In the console choose **Check again**.
- UDP 51820: ask the network administrator to allow outbound UDP 51820 to any address. Pods run on the pool without it. Calls from your cluster to pool pods need it (S10).
- Not cluster-admin, little CPU, expired or used link: use a context with cluster-admin, free CPU, or create a new command on the pool page. An owner must create it.
- Hibernated pool: wake it (S4), then choose **Join again**.
- Another Liqo installation: remove it, or join another cluster.
- A leftover right: `kubectl delete clusterrolebinding multicloud-join-<join-number>`.

**Escalate**
Escalate when the title says the pool could not link, or the join program stopped, after a second try. Run:

```bash
scripts/support-bundle.sh --pool <pool>
```

Add the title text and the join number from the page.

---

## Test record

Cases S4 to S11. Cases S100 to S112 were not run; lines marked UNTESTED were not run by the skill
authors.

Run on 2026-11-18 by the skill authors.

**Tested on a local kind cluster** (Kubernetes 1.33.1, chart `liqo-consumer` 0.3.1, bridge
`multicloud/extend-proxy:0.1.2`, a node object with the virtual-node labels and taints, no real
pool):
- S6: `kubectl -n liqo get jobs | grep …`, the `helm get values … | jq` line.
- S7: `kubectl -n liqo get pods`, the virtual-node list, the conditions-and-taints jsonpath.
- S8: both commands; the event texts `untolerated taint {multicloud.io/pool: <slug>}`, `didn't
  match Pod's node affinity/selector` and `Too many pods` are real output.
- S9: all four commands; both causes reproduced (`Required value` without a selector,
  `No NamespaceMaps are present` with a selector and no virtual node).
- S10: all `kubectl` lines; `CreateContainerConfigError` with `secret "extend-proxy-api-key" not
  found`; `registration failed; backing off` with `HTTP 401` `Invalid API key` (a made-up key);
  the rollout behaviour; `nc -u` exits 0 when the packet is dropped (sent to 192.0.2.1).
- S11: the `proxy-test` command; `000` and `Could not connect to server` with no Ready replica.
- Step 4: an earlier `scripts/support-bundle.sh`; its output was searched for keys, tokens and
  long base64 strings, and none were found. The current script (flags `--pool`, `--app`,
  `--cloud-account`) was run on 2026-12-13 with stand-in `mctl`, `kubectl` and `helm` commands
  that print a made-up key and token only: file mode 600, both values masked, a run without a
  target refused (exit 2), `--no-cluster` runs no `kubectl` or `helm`. It was not run against a
  live organization.

**Tested with `mctl` 0.12.0** (read-only, on a test organization): `auth status`, `pool list`
(with and without `--org`, with a wrong `--org`, and with an `--org` that owns no pool: an empty table, exit 0), `pool show` and `--json`, `pool cluster`,
`peering list` (`SUSPENDED`, `REVOKED`), `cloud-account list`, `cloud-account show`, `quota plan`,
`ssh support list`, `overview`; the error `Your session ended`. `mctl` prints pool states in lower
case (`hibernated`).

**Tested with `mctl` 0.13.0** on 2026-11-21 (read-only): `pool diagnose <pool>` and `--json` on a
hibernated pool (`HIBERNATED`, all gates `no`, two `REMOVING` replicas with `POOL_NOT_RUNNING`),
and on an unknown pool name (`No pool named …`). `scripts/support-bundle.sh` with the new
`pool diagnose` section: file mode 600, no keys or long base64 strings in the output. The other hint codes, the `Waiting for:`,
`Provisioning breaker:` and `Proxy list not published:` lines were not run.

**Not tested (marked `UNTESTED` or below):** every `aws` command; `mctl cloud-account verify`;
`mctl pool update`; `mctl pool wake` (it changes state); `mctl ssh support allow` and `revoke`;
`mctl extend proxy-key create`; the `liqo-tenant-<slug>` commands, the preflight Job log lines, the bridge log lines
`registered`, `HOST_FIREWALL_OFF`, `WG_*`, `PEERING_REVOKED`, `poll failed`, `forward: no
backend`, `connection refused` and `node filter …`; any check that needs a live pool.
