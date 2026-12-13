# advisor: symptom, checks, fix

This file covers the Multicloud Advisor: the Helm chart in your own cluster, the catalog API key, the port-forward to the Advisor, the readiness and preflight rows, the quota credentials per cloud, and the report.
Placeholders: `<ns>` = namespace of the Advisor (the plugin uses `advisor`), `<release>` = Helm release name (the plugin uses `advisor`; the Service and the chart-made Secret are named `<release>-advisor`), `<chart>` = `oci://registry-1.docker.io/multicloud/advisor-chart`, `<cloud>` = `aws`, `azure` or `gce`, `<org-id>` = your organization ID, `<id>` = cloud-account ID.
Several organizations: add --org <org-id> to every mctl line (SKILL.md Rule 4). The Advisor itself does not use `mctl`; only the cloud-account lines do.
Texts are the messages of Advisor chart 0.7.x and mctl 0.34.0. A line marked UNTESTED was not run by the skill authors. No case in this file was run on a live Advisor.
Every `curl` line that uses `localhost:8080` needs this port-forward in a second terminal (it only reads): `kubectl -n <ns> port-forward svc/<release>-advisor 8080:8080`. The MCP tool names in this file belong to the Advisor's own MCP server on your cluster (`http://127.0.0.1:8080/mcp/`), not to `mcp.multicloud.io`.
The support-bundle script does not read the Advisor. Where a case says "collect by hand", copy only the named output into your message, and read it first. Use `bash <skill-folder>/scripts/support-bundle.sh --cloud-account <id> --no-cluster` only when the case is about a cloud account that you connected to Multicloud.

| Case | You see (first sign) | Door |
|---|---|---|
| S140 Plugin install fails | `claude plugin marketplace add multicloud/skills` ends with a git error such as `Permission denied (publickey)` | Claude plugins |
| S141 No catalog key at install | `catalog.apiKey is required (or set catalog.existingSecret)` | kubectl, Claude plugins |
| S142 Catalog check is red | `/status.json` `checks.catalog_detail`: `invalid or missing catalog API key`, `unreachable: ...`, `catalog server error 5xx` | HTTP, console, MCP tools |
| S143 Chart will not pull | helm `not found`, or pod `ImagePullBackOff` | kubectl |
| S144 Chart refuses to render | `helm upgrade --install` stops with a message such as `quota.aws.enabled needs a credential delivery and has neither.` | kubectl |
| S145 Values schema error | `values don't meet the specifications of the schema(s)` and `additional properties '<key>' not allowed` | kubectl |
| S146 Object or release already exists | `AlreadyExists`, `invalid ownership metadata`, `cannot re-use a name that is still in use` | kubectl |
| S147 Advisor deployed by GitOps, agent says no install | `helm list` is empty, but an Advisor runs | Claude plugins, kubectl |
| S148 Cannot reach the Advisor | `curl` to `localhost:8080` fails, HTTP `421`, MCP tools missing | kubectl, MCP tools, Claude plugins |
| S149 Console says Not ready, or the report has no headline | badge `Not ready`, `status:"not_ready"`, `computable:false` | console, HTTP, MCP tools |
| S150 Coverage below 100% | badge `Partial — some nodes unpriceable`, `status:"partial"` | console, HTTP, kubectl |
| S151 Report has gaps, or figures change | `data_gaps` codes G1 to G8, `generated_at` changes | console, HTTP, MCP tools |
| S152 Right-sizing unavailable | `utilization` shows `source:"requests"`, `quality:"none"` | console, HTTP, kubectl |
| S153 Tier 3 still list price | data gap G8, `pricing_basis:"list"` | console, HTTP, kubectl |
| S154 Quota rows unknown, or cloud not configured | cloud shows `not configured`; `limit == null` rows | console, HTTP, kubectl |
| S155 Quota request problems | request missing after restart, two AWS cases, Azure `InvalidSupportPlan` or `RequestThrottled` | console, HTTP, MCP tools |
| S156 Report returns 503 | `no audit available`, `PDF rendering disabled: CHROMIUM_PATH not configured` | HTTP, console, MCP tools |
| S157 Access request, preflight rows, Google Cloud key policy | preflight row `gcp-org-policy-iam.disableServiceAccountKeyCreation` | MCP tools, Claude plugins, cloud CLI |

---

## S140 Plugin install fails

**You see**
- Door: Claude plugins (terminal). The error comes from `git` through Claude Code, not from Multicloud (text not exact). Typical lines: `Permission denied (publickey)`, `Could not read from remote repository`, `Host key verification failed`.
- Look-alikes: the plugin installs, but the skill is old; or your organization refuses the add.

**Check**
```bash
# UNTESTED
git ls-remote https://github.com/multicloud/skills HEAD     # good: one line with a hash. bad: auth or network error
claude plugin marketplace list                              # good: no `multicloud` line (first install). `multicloud` listed = a stored copy may be old
```

**Cause**
`marketplace add` clones the repository and prefers SSH. A machine without a GitHub SSH key fails, although `multicloud/skills` is public. A stored copy of the marketplace keeps the old skill until you update it. A policy of your organization (`strictKnownMarketplaces`) can also refuse the add.

**Fix**
Ask first. These commands change your Claude Code setup.
```bash
CLAUDE_CODE_PLUGIN_PREFER_HTTPS=1 claude plugin marketplace add multicloud/skills && claude plugin install multicloud-advisor@multicloud
claude plugin marketplace update multicloud     # stored copy is old
claude plugin marketplace remove multicloud     # undo (it also removes the plugin)
```
`@multicloud` is the marketplace name, not a typo. If your organization policy refuses the add, ask your Claude Code administrator. You can also use the Advisor manual install guide, which needs no plugin.

**Escalate**
Escalate when the HTTPS clone works, no policy applies, and the install still fails. No support bundle applies. Send the Claude Code version (`claude --version`), the exact error text and the output of `claude plugin marketplace list`.

---

## S141 No catalog key at install

**You see**
- Door: kubectl (`helm`). The chart stops the install with this text. Helm adds a prefix with the template path.
- `catalog.apiKey is required (or set catalog.existingSecret). Ask your Multicloud contact for a scoped catalog-access key — see the Advisor README's Install section.`
- The README is in the chart. The public guides are `docs/manual-install.md` and `docs/permissions.md` in `github.com/multicloud/skills`.

**Check**
```bash
# UNTESTED
kubectl -n <ns> get secret <name> -o name          # good: prints secret/<name>. bad: NotFound
kubectl -n <ns> get secret <name> -o jsonpath='{.data}' | jq 'keys'   # good: ["CATALOG_API_KEY"] (names only; never print the values)
helm -n <ns> get values <release> -o json | jq 'del(.catalog.apiKey)' | jq '.catalog'   # good: `existingSecret` is set
```

**Cause**
The Advisor needs a Multicloud API key with the `catalog` scope. The chart takes it inline (`catalog.apiKey`) or from an existing Secret (`catalog.existingSecret`). You gave neither. An owner of your Multicloud organization can issue a key with the `catalog` scope on the account page of `multicloud.io`. If you are not an owner, ask an owner or your Multicloud contact. For key issuing in general, see reference/access.md.

**Fix**
Ask first. This creates a namespace and a Secret. Do not pass the key with `--set` or `--from-literal`: it would land in the command line or in the Helm release record. The commands below read the key at a hidden prompt (bash).
```bash
umask 077
read -rs -p 'Catalog key (not shown): ' K; echo
printf %s "$K" > "$HOME/.multicloud-catalog-key"; unset K      # printf, not echo: no trailing newline in the key
kubectl create namespace <ns> --dry-run=client -o yaml | kubectl apply -f -
kubectl -n <ns> create secret generic advisor-catalog --from-file=CATALOG_API_KEY="$HOME/.multicloud-catalog-key" --dry-run=client -o yaml | kubectl apply -f -
helm upgrade --install <release> <chart> -n <ns> --set catalog.existingSecret=advisor-catalog
```
Delete the key file when the Advisor is Ready: `rm "$HOME/.multicloud-catalog-key"`.

**Escalate**
Escalate when you have no key and no organization owner can issue one. Send your organization ID and the email of the person who needs the key. No support bundle applies.

---

## S142 Catalog check is red

**You see**
- Door: HTTP (`/status.json`), console (badge `Not ready`), MCP tools (`get_readiness`).
- `checks.catalog_detail` has one of these texts: `invalid or missing catalog API key` | `unreachable: <reason>` | `catalog server error <5xx>` | `unexpected status <N>`. Also `checks.catalog_authenticated:false` and `status:"not_ready"`.

**Check**
```bash
# UNTESTED
curl -s localhost:8080/status.json | jq '.checks'
# Test the key from your machine without showing it. Needs the key file from S141.
printf 'X-API-Key: %s\n' "$(tr -d '\n' < "$HOME/.multicloud-catalog-key")" | curl -sS -o /dev/null --max-time 15 -H @- -w '%{http_code}\n' 'https://api.multicloud.io/api/v1/catalog/servers?per_page=1'
#   good: 200.  401: key wrong, mistyped or revoked.  403: key lacks the `catalog` scope.  000: network cannot reach the API
# Compare the length of the stored key with the file (numbers only). A difference of 1 = a trailing newline.
kubectl -n <ns> get secret <name> -o jsonpath='{.data.CATALOG_API_KEY}' | base64 -d | wc -c
wc -c < "$HOME/.multicloud-catalog-key"
```

**Cause**
The Advisor shows both HTTP 401 and HTTP 403 as `invalid or missing catalog API key`. A key that is revoked, mistyped, has a trailing newline, or lacks the `catalog` scope all look the same. The `curl` test shows the real status code: the API answers 403 with `This API key lacks the 'catalog' scope`. `unreachable` means your egress policy, a proxy, an IPv6-only route or a TLS-intercepting proxy blocks the call. A 5xx error is on the Multicloud side.

**Fix**
Ask first. Each command below changes state.
- 401 or 403: issue a new key with the `catalog` scope (see S141 and reference/access.md). Write it to the key file with `printf %s`. Then run:
  ```bash
  kubectl -n <ns> create secret generic <name> --from-file=CATALOG_API_KEY="$HOME/.multicloud-catalog-key" --dry-run=client -o yaml | kubectl apply -f -
  kubectl -n <ns> rollout restart deployment/<release>-advisor    # the Advisor reads the key at start
  ```
  A revoked key stops working within about one minute.
- `unreachable`: allow egress from the Advisor pod to `api.multicloud.io` (check NetworkPolicy, proxy and IPv6 routes).
- TLS-intercepting proxy: make a FULL CA bundle (system certificates plus your company root; a root-only bundle breaks other TLS calls). Then:
  ```bash
  kubectl -n <ns> create configmap corp-ca --from-file=ca-bundle.crt
  helm upgrade <release> <chart> -n <ns> --reset-then-reuse-values --set catalog.caBundle.existingConfigMap=corp-ca
  ```
- 5xx: wait and check again.

**Escalate**
Escalate when the key tests `200` from your machine but the pod still shows `invalid or missing catalog API key`, or when a 5xx lasts more than 30 minutes. Collect by hand: the `.checks` block, the key length from the two `wc -c` lines (a number, not the key), the HTTP status of the `curl` test, the time of the failure. Never send any character of the key.

---

## S143 Chart will not pull

**You see**
- Door: kubectl (`helm`). Helm: `Error: INSTALLATION FAILED: ... oci://registry-1.docker.io/multicloud/advisor-chart:<version>: not found` (text not exact; the words come from Helm).
- Pod: `ImagePullBackOff` or `ErrImagePull` on `multicloud/advisor:<tag>`; `kubectl rollout status` times out (text not exact).

**Check**
```bash
# UNTESTED
helm show chart <chart> --version <version> 2>&1 | grep -E '^(Pulled|Digest|version):'   # good: prints a version. bad: `not found` = this version was never published
helm show chart <chart> 2>&1 | grep -E '^(Pulled|version):'                             # newest published chart
kubectl -n <ns> describe pod -l app.kubernetes.io/name=advisor | grep -A6 Events        # the pull error text
helm show values <chart> --version <version> | grep -A3 '^image:'                       # the image tag that the chart names
```

**Cause**
The chart repository on Docker Hub is public and needs no login, so a login is not the cause. Usually the chart version that you asked for was never published (a guide can name a version that does not exist yet). A pod pull error means the image tag is missing, a registry rate limit applies, or your registry mirror or allow-list blocks Docker Hub.

**Fix**
Ask first. Leave out `--version` so Helm takes the newest published chart, or choose a version that `helm show chart` can see. If the pod cannot pull the image: copy `multicloud/advisor` into your own registry and add `--set image.repository=<mirror>/advisor`, or allow Docker Hub egress. Do not delete Secrets or the namespace.

**Escalate**
Escalate when a version named by Multicloud does not exist on the registry, or when the image tag named in the chart values cannot be pulled from Docker Hub on a clean network. Collect by hand: the chart version that you asked for, the output of both `helm show chart` lines, the pod events.

---

## S144 Chart refuses to render

**You see**
- Door: kubectl (`helm`). `helm upgrade --install` stops before it applies anything. One of these texts (the end of each message is cut here):
- `quota.aws.enabled needs a credential delivery and has neither. Either set quota.aws.workloadIdentity=true ...` (the same for `azure` and `gce`)
- `quota.azure.workloadIdentity=true also requires quota.azure.subscriptionId ...`
- `quotaRequests.<aws|azure|gce>.enabled requires quotaRequests.<cloud>.existingSecret — create a SEPARATE Secret ...`
- `quotaRequests.<cloud>.existingSecret must not be the same Secret as quota.<cloud>.existingSecret ...`
- `mcp.enabled cannot be combined with publishing the Advisor beyond the cluster, and this release does: ...`
- `mcp.enabled must be a real boolean (true or false), not the string ...`
- `securityContext.capabilities.drop is an invariant of this chart ...`

**Check**
```bash
# UNTESTED
helm template <release> <chart> -n <ns> -f your-values.yaml >/dev/null    # shows the same message; applies nothing
helm -n <ns> get values <release> -o json | jq 'walk(if type=="object" then del(.apiKey,.token,.password,.username) else . end)'   # the values; secret-like keys removed
```

**Cause**
The chart refuses to render instead of installing a feature without its credentials, or publishing the Advisor outside the cluster. The Advisor MCP endpoint has no login and is on by default. A values file that sets `ingress.enabled=true`, or a `service.type` other than `ClusterIP` or `ExternalName`, trips the publication guard even when you did not change the file.

**Fix**
Ask first. Never work around a guard.
- Credential guards: prefer workload identity (`--set quota.<cloud>.workloadIdentity=true`; Azure also needs `--set quota.azure.subscriptionId=<subscription-guid>`). If you must use a key, never type it in a command line or in chat. Write each value to a file with mode 600 at a hidden prompt (see S141), run `kubectl -n <ns> create secret generic <quota-secret> --from-file=<KEY_NAME>=<file> --dry-run=client -o yaml | kubectl apply -f -`, delete the files, then upgrade. Keys: `AWS_ACCESS_KEY_ID` + `AWS_SECRET_ACCESS_KEY` (aws); `AZURE_TENANT_ID` + `AZURE_CLIENT_ID` + `AZURE_CLIENT_SECRET` + `AZURE_SUBSCRIPTION_ID` (azure); `GCE_SA_KEY_JSON` (gce).
- Read credentials and write credentials (`quotaRequests.*`) must be two different Secrets.
- Publication guard: either `--set mcp.enabled=false`, or keep the Service internal (`service.type=ClusterIP`, `ingress.enabled=false`) and use `kubectl port-forward`.
- Boolean guard: use `--set mcp.enabled=false`, not `--set-string`.

**Escalate**
Escalate when a guard message names a value that you did not set. Collect by hand: the full error text and the `helm get values` output with secrets removed (see the second Check line).

---

## S145 Values schema error

**You see**
- Door: kubectl (`helm`). The path in the message changes.
- `Error: values don't meet the specifications of the schema(s) in the following chart(s): advisor-chart: - at '/actualPricing': additional properties 'cloud' not allowed`

**Check**
```bash
# UNTESTED
helm template <release> <chart> -n <ns> -f your-values.yaml >/dev/null    # same error, nothing applied
helm -n <ns> get values <release> -o json | jq 'walk(if type=="object" then del(.apiKey,.token,.password,.username) else . end)'   # find the stray key
```

**Cause**
Since chart 0.5.0 the chart rejects keys that it does not know. A typo, or an old key in a long-lived values file (for example `actualPricing.cloud` instead of `actualPricing.clouds`), was ignored before. The setting never worked. Some maps stay open: `serviceAccount.annotations`, `ingress.annotations`, `resources`, `introspection.resources`.

**Fix**
Ask first. Correct or delete the key that the message names. Then run:
```bash
helm upgrade <release> <chart> -n <ns> --reset-then-reuse-values -f your-values.yaml
```
A setting that you thought was active did nothing until now. Do not use `--reuse-values`: it drops values that the new chart version adds.

**Escalate**
Escalate when a documented value is rejected as unknown. Collect by hand: the chart version, the key path in the message, and the matching line of `helm show values <chart>`.

---

## S146 Object or release already exists

**You see**
- Door: kubectl (`kubectl` or `helm`). Text not exact; the words come from Kubernetes and Helm.
- `Error from server (AlreadyExists): secrets "<name>" already exists`
- `Unable to continue with install: Secret "<name>" in namespace "<ns>" exists and cannot be imported into the current release: invalid ownership metadata`
- `INSTALLATION FAILED: cannot re-use a name that is still in use`

**Check**
```bash
# UNTESTED
helm -n <ns> list                                           # releases in the namespace
helm -n <ns> get metadata <release>                         # chart version and revision
kubectl -n <ns> get secret <name> -o jsonpath='{.data}' | jq 'keys'    # key names only
kubectl -n <ns> get secret <name> -o jsonpath='{.metadata.labels}{"\n"}{.metadata.annotations.meta\.helm\.sh/release-name}'   # labels and the Helm owner only; never print all annotations of a Secret
kubectl get deploy,daemonset,svc -A | grep -i advisor       # good: judge by the image `multicloud/advisor`, not by the name
```

**Cause**
An object or a release with that name is already there. Helm does not take over an object that it did not create. The release can be an older Advisor, a release of someone else, or a failed install. A GitOps tool can also run an Advisor without a Helm record (see S147).

**Fix**
Ask first. Choose one case:
- The Secret is yours and current: reference it with `--set catalog.existingSecret=<name>`.
- The Secret is yours and old: update it in place with `kubectl -n <ns> create secret generic <name> --from-file=CATALOG_API_KEY=<file> --dry-run=client -o yaml | kubectl apply -f -`.
- The object belongs to something else: choose another release name or namespace. Do not delete it.
- An older Advisor that you want to replace: `helm upgrade <release> <chart> -n <ns> --reset-then-reuse-values -f values.yaml`.
- A failed install that you want to remove: `helm -n <ns> uninstall <release>`. Check first what the release owns. This cannot be undone.

**Escalate**
Escalate when you cannot tell who owns the object or the release. Collect by hand: the output of the `helm list` and `helm get metadata` lines.

---

## S147 Advisor deployed by GitOps, agent says no install

**You see**
- Door: Claude plugins (the agent says there is no existing install) and kubectl (`helm list` prints an empty table with exit code 0 while an Advisor runs). Text not exact.
- Look-alike: two Advisors, two introspection DaemonSets on every node, two reports that disagree.

**Check**
```bash
# UNTESTED
kubectl get deploy,daemonset,svc -A -o custom-columns='KIND:.kind,NS:.metadata.namespace,NAME:.metadata.name,HELM:.metadata.annotations.meta\.helm\.sh/release-name,GITOPS:.metadata.annotations.argocd\.argoproj\.io/tracking-id,IMAGE:.spec.template.spec.containers[*].image' | grep -iE '^KIND|advisor'
#   good: one Advisor. A value in the GITOPS column = a GitOps tool owns it. Judge by the image `multicloud/advisor`
kubectl get applications.argoproj.io -A -o custom-columns='NS:.metadata.namespace,NAME:.metadata.name,PATH:.spec.source.path,SELFHEAL:.spec.syncPolicy.automated.selfHeal' | grep -iE '^NS|advisor'   # only if you use Argo CD
```

**Cause**
A GitOps tool (for example Argo CD) renders the chart with `helm template` and applies the result. Helm has no release record then. A second install next to it succeeds without an error. With self-heal on, the tool reverts your changes in about one minute.

**Fix**
Do not run `helm upgrade` and do not install a second Advisor. Ask the owner of the Git repository to change the manifest, or point the agent at another cluster. If the agent still uses `helm list` to find an install, run `claude plugin marketplace update multicloud` (ask first).

**Escalate**
Escalate when duplicate Advisors exist and you cannot tell which one is live. Collect by hand: the output of the first `kubectl` line and the chart versions.

---

## S148 Cannot reach the Advisor

**You see**
- Door: kubectl, MCP tools, Claude plugins. Text not exact for the `kubectl` lines.
- `curl` to `localhost:8080` is refused or times out; `kubectl port-forward` prints `lost connection to pod` or `unable to listen on port 8080`.
- HTTP `421 Misdirected Request`: a request arrived with a Host name that is not `127.0.0.1`, `localhost` or `::1`.
- The MCP tools of the Advisor are not in the agent's list.

**Check**
```bash
# UNTESTED
kubectl config current-context                                                  # good: the cluster that you mean
kubectl -n <ns> get pods -l app.kubernetes.io/name=advisor,component=server    # good: server pod Running, READY 1/1
curl -s localhost:8080/healthz                                                  # good: {"status":"ok"}
curl -s localhost:8080/readyz                                                   # bad: 503 `not ready: ...` = the pod cannot load Kubernetes API configuration
curl -s localhost:8080/status.json | jq '.node_count, [.clouds[].cloud]'        # good: matches the cluster that you meant
claude mcp list                                                                 # good: `multicloud-advisor` with a URL that ends in /mcp/
```

**Cause**
`kubectl port-forward` uses one connection. It ends when the pod restarts, the computer sleeps or the network drops. A stale tunnel or a changed kubeconfig context can point at the wrong cluster. The Advisor MCP endpoint has no login, so it answers only on the loopback address: an Ingress or a LoadBalancer is refused by the chart, and a request with a real host name gets `421`. The agent client must be restarted after you register the MCP server.

**Fix**
Ask first for any command that changes the agent setup.
```bash
kubectl --context <context> -n <ns> port-forward svc/<release>-advisor 8080:8080     # one local port per cluster; run it in its own terminal
claude mcp add --transport http multicloud-advisor http://127.0.0.1:8080/mcp/        # then restart the client
```
Use the URL with the trailing slash and the host `127.0.0.1`. Never expose the Service to remove a `421`. After a drop, check the end state (`curl -s localhost:8080/build.json`, `helm -n <ns> get values <release>`) before you repeat a step.

**Escalate**
Escalate when `/healthz` fails while the pod shows Ready, or when `/readyz` keeps returning 503 after the RBAC checks in S149 pass. Collect by hand: `kubectl -n <ns> logs -l app.kubernetes.io/name=advisor,component=server --tail=200` and `kubectl -n <ns> describe pod -l app.kubernetes.io/name=advisor,component=server`. Read both before you send them.

---

## S149 Console says Not ready, or the report has no headline

**You see**
- Door: console (the Advisor console on `localhost:8080`, badge `Not ready`), HTTP, MCP tools (`get_readiness`).
- `/status.json`: `status:"not_ready"`, `computable:false`, `identified_count:0`, or `checks.nodes_listable:false`.
- `/report.json`: `default_fleet.computable:false` with a `note` that names an accelerator (a GPU model that the allowed clouds and regions do not offer).

**Check**
```bash
# UNTESTED
curl -s localhost:8080/status.json | jq '{status, computable, identified_count, node_count, checks}'
kubectl auth can-i list nodes --as=system:serviceaccount:<ns>:<release>-advisor    # good: yes
kubectl get clusterrole,clusterrolebinding | grep -i advisor                       # good: both exist
curl -s localhost:8080/report.json | jq '{computable: .default_fleet.computable, note: .default_fleet.note}'
kubectl -n <ns> logs -l app.kubernetes.io/name=advisor,component=server --tail=100 | grep 'readiness: cluster collect failed'    # a line = the Advisor cannot read the nodes
```

**Cause**
A report needs two things: the catalog answers, and at least one node with a known instance type, region and spot or on-demand status. `nodes_listable:false` means the cluster role or its binding is missing: an admission policy rejected it, or the installer could not create cluster-wide objects. The Advisor withholds the headline instead of guessing. A withheld headline does not mean "no savings": a spot node that is priced as on-demand would invent a saving of about three times.

**Fix**
Ask first.
- `nodes_listable:false`: have a cluster administrator create the ClusterRole and ClusterRoleBinding from the chart (check for an admission policy that rejected them). Then run `kubectl -n <ns> rollout restart deployment/<release>-advisor`.
- The catalog check is red: see S142.
- No node is identified: see S150.
- GPU `note`: widen the allowed clouds and regions. The Advisor prices a GPU pod only against the same accelerator model.

**Escalate**
Escalate when the RBAC checks pass, the catalog is green, the nodes carry labels, and the status stays `not_ready`. Collect by hand: the `status.json` output, and `kubectl get nodes -o custom-columns='NODE:.metadata.name,TYPE:.metadata.labels.node\.kubernetes\.io/instance-type,PROVIDER:.spec.providerID'`.

---

## S150 Coverage below 100%

**You see**
- Door: console (badge `Partial — some nodes unpriceable`), HTTP, MCP tools, kubectl.
- `/status.json`: `status:"partial"`; `clouds[].missing_spot` or `missing_type` above 0; `introspection` with `configured:true`, `reporting_nodes:0`, `silent:true`, `blocked_by_podsecurity:true`.
- Cluster events: `violates PodSecurity ... hostNetwork`.

**Check**
```bash
# UNTESTED
kubectl get nodes -o custom-columns='NODE:.metadata.name,TYPE:.metadata.labels.node\.kubernetes\.io/instance-type,PROVIDER:.spec.providerID'   # good: every TYPE has a value
curl -s localhost:8080/status.json | jq '.clouds[] | {cloud,node_count,identified,missing_type,missing_spot}, .introspection, .unidentified_nodes'
kubectl get ns <ns> -o jsonpath='{.metadata.labels}' | tr ',' '\n' | grep pod-security     # `enforce":"baseline` or `restricted` blocks the DaemonSet
kubectl -n <ns> get events --field-selector reason=FailedCreate
kubectl -n <ns> get ds
```

**Cause**
The Advisor reads spot or on-demand from four labels only: `karpenter.sh/capacity-type`, `eks.amazonaws.com/capacityType`, `cloud.google.com/gke-spot`, `kubernetes.azure.com/scalesetpriority`. A node with none of them (a self-managed group, a custom label) cannot be priced. The introspection DaemonSet fills the gaps from node metadata, but it uses `hostNetwork`, which the `baseline` and `restricted` PodSecurity levels refuse. After a pod restart the node list in memory is empty and refills in about 5 minutes. The Advisor chart grants `get` on its own namespace, so the PodSecurity level is normally readable.

**Fix**
Ask first. Choose one:
1. Label the nodes yourself. Run the ready-made commands from `unidentified_nodes[].label_commands` in `status.json` (`kubectl label node <node> <capacity-type-key>=<value>`). You must give the true spot or on-demand value.
2. Install the Advisor in a namespace with PodSecurity level `privileged`.
3. Only if every node already shows a TYPE: `helm upgrade <release> <chart> -n <ns> --reset-then-reuse-values --set introspection.enabled=false`. Do not use it while any node shows `<none>`: those nodes drop out of the report.

After a restart, wait up to 5 minutes.

**Escalate**
Escalate when labels exist, the DaemonSet runs, and nodes stay unidentified after 10 minutes. Collect by hand: `status.json` (remove the metrics URL), the `kubectl get nodes` output above, `kubectl -n <ns> get pods -l component=introspect`.

---

## S151 Report has gaps, or figures change

**You see**
- Door: console, HTTP, MCP tools (`get_report`).
- `/report.json` `data_gaps[]` with codes G1 to G8. Known texts: G1 `nodes missing instance-type label`; G2 `node families not found in catalog`; G3 `workloads without resource requests (set requests first)`; G4 `workloads on families with no benchmark data`. G5 to G8: read the `message` field.
- `generated_at` changes between two reads, or an agent quotes a number that is not on the page.

**Check**
```bash
# UNTESTED
curl -s localhost:8080/report.json | jq '.generated_at, .data_gaps'
kubectl -n <ns> logs -l app.kubernetes.io/name=advisor,component=server --tail=-1 | grep 'throttled (429)'    # a line = a build was throttled by the catalog
curl -s localhost:8080/build.json                                    # state: idle, building, ready or error
curl -s localhost:8080/report.json | jq '[.data_gaps[] | select(.code=="G6")]'    # GPU pods priced against the same model only
```

**Cause**
`ready` means that nodes were identified. It does not mean that every node and workload was priced. G2 can rise when the catalog throttled a rebuild (the catalog limits parallel queries and retries a throttled query a few times; then the instance type is dropped without an error). The Advisor keeps the report in a cache. It rebuilds on the first node report, on `POST /refresh`, on a discount change and on restart. So numbers change. GPU pods are priced against the same GPU model only (G6), by design. A number that is not in a tool result has no source.

**Fix**
Ask first for `POST /refresh`: it changes state and starts a rebuild.
- G1, G3, G7: add the instance-type label, or set resource requests. These are yours to fix.
- G2, G4, G5: the catalog coverage is on the Multicloud side. Report the family names.
- Throttle: run `curl -X POST localhost:8080/refresh` when nothing else queries the catalog. Compare G2 before and after.
- Always quote `generated_at` with each number. Discard a number that has no matching tool result. Do not run `POST /refresh` or change the discount while others use the same Advisor.

**Escalate**
Escalate when G2, G4 or G5 name a common node family, or when G2 differs between two builds and the log has no throttle line. Collect by hand: the `data_gaps` array, the family names, `generated_at`.

---

## S152 Right-sizing unavailable

**You see**
- Door: console, HTTP (`/status.json`), MCP tools, kubectl.
- `utilization` shows `source:"requests"` and `quality:"none"`, or `reachable:true`, `has_data:false` and a `detail` text (the metrics store answers but has no container CPU samples).

**Check**
```bash
# UNTESTED
curl -s localhost:8080/status.json | jq '.utilization'     # read source, quality, endpoint, reachable, has_data and detail together
kubectl get svc -A | grep -iE 'prometheus|thanos|mimir|cortex|victoria|openobserve'    # a metrics store in your cluster?
```

**Cause**
Without a PromQL metrics store the Advisor uses the declared requests only. The automatic search matches Service names and labels of Prometheus, Thanos, Mimir, Cortex, VictoriaMetrics and OpenObserve. It misses other names. A store that needs login data (not set), or the `X-Scope-OrgID` header (multi-tenant Mimir or Cortex), cannot answer. If one of four usage queries fails, the Advisor drops the whole usage map. Workloads without requests are skipped (data gap G3). The headline price uses declared requests and does not need metrics.

**Fix**
Ask first.
```bash
helm upgrade <release> <chart> -n <ns> --reset-then-reuse-values --set metrics.endpoint=http://<svc>.<store-ns>.svc:9090 --set metrics.queryPath=/api/v1/query
```
Mimir and Cortex: `--set metrics.queryPath=/prometheus/api/v1/query`. OpenObserve: `--set metrics.queryPath=/api/<org>/prometheus/api/v1/query --set metrics.org=<org>`. Login: `metrics.token` (Bearer) or `metrics.username` and `metrics.password` (Basic); use `metrics.existingSecret` so that no password lands in the command line. For header-based multi-tenancy, point at a per-tenant endpoint that does not need the header.

**Escalate**
Escalate when the endpoint is set, the login is correct, and `has_data` stays `false` although the store has container CPU metrics. Collect by hand: the `utilization` block, the store type and query path, one sample PromQL result (no secrets).

---

## S153 Tier 3 still list price

**You see**
- Door: console, HTTP, kubectl. You granted a billing read role, but the Advisor still prices at list rates.
- Data gap G8 `nodes priced at catalog list rather than from your bill — <reason per cloud>` (the diagnose title is `Nodes priced at list rather than from billing`); `clouds[].pricing_basis:"list"` or `"pending"`; `clouds[].actual_pricing.detail` text; `source` value `unavailable` or `unsupported`.

**Check**
```bash
# UNTESTED
curl -s localhost:8080/status.json | jq '.tiers.tier3_actual_pricing_clouds, [.clouds[] | {cloud, pricing_basis, actual_pricing}]'
curl -s localhost:8080/report.json | jq '[.data_gaps[] | select(.code=="G8")]'
kubectl -n <ns> get pod -l app.kubernetes.io/name=advisor,component=server -o jsonpath='{.items[0].metadata.labels}'   # AKS: label azure.workload.identity/use must be "true"
kubectl -n <ns> get sa <release>-advisor -o jsonpath='{.metadata.annotations}'    # role annotation present?
```

**Cause**
The reason depends on the cloud; read `actual_pricing.detail` first.
- AWS, Azure, Google Cloud: the ServiceAccount has no workload-identity annotation, or the cloud role does not trust your cluster's OIDC issuer.
- AKS: the pod needs the label `azure.workload.identity/use: "true"`. The chart sets it when the Azure annotation is set.
- Google Cloud: `actualPricing.gcp.exportTable` (the BigQuery billing export) is not set; or `maxBytesBilled` (default 100 GiB) is too low; or Workload Identity is not bound, so the node service account is read (the Advisor refuses that).
- Azure nodes that span two subscriptions are ambiguous.
- A bill in a currency other than USD on AWS or Azure falls back to list price.
- `--reuse-values` drops newer values. Releases up to 0.4.0 discarded `actualPricing` values.
- `unsupported` cannot be fixed with permissions.

**Fix**
Ask first.
```bash
helm upgrade <release> <chart> -n <ns> --reset-then-reuse-values --set 'actualPricing.clouds={aws}' \
  --set 'serviceAccount.annotations.eks\.amazonaws\.com/role-arn=<role-arn>'
```
For Azure the annotation is `azure.workload.identity/client-id`. For Google Cloud it is `iam.gke.io/gcp-service-account`, plus `--set actualPricing.gcp.exportTable=<PROJECT>.<DATASET>.<TABLE>`. While Tier 3 is off, state your own rate: `--set discount.mode=stated --set discount.effectiveDiscount=0.22` (the saving figure falls). Cloud role grants: see the Advisor permissions guide.

**Escalate**
Escalate when the `detail` names a cause that you already fixed and the cloud stays on list price after a refresh. Collect by hand: the `actual_pricing.detail` text per cloud, the chart version, the cloud and cluster type (EKS, AKS, GKE).

---

## S154 Quota rows unknown, or cloud not configured

**You see**
- Door: console (quota page; a cloud shows `not configured`), HTTP, kubectl.
- `/quota.json`: `per_cloud_status` not `ok`; `inventory.checks[]` rows with `limit == null` and a `source_note`, for example `aws us-east-1: throttled — limits unavailable after retries (<detail>)`, `aws <region>: limits unavailable (ConnectTimeout: ...)`, `azure <scope>: throttled — <detail> (after retries)`, `gcp <scope>: throttled — ...`.
- `inventory.disabled_regions` lists regions that your account has not enabled.

**Check**
```bash
# UNTESTED
curl -s localhost:8080/quota.json | jq '.per_cloud_status, .inventory.errors, .inventory.disabled_regions'
curl -s localhost:8080/status.json | jq '.quota.clouds[]'     # configured:false = no client. configured:true, ok:false = the probe failed; read `error`
helm -n <ns> get values <release> -o json | jq '.quota | map_values(.enabled?)'    # is `enabled` true for the cloud? Prints only the enabled flags, never a credential
kubectl -n <ns> get secret <quota-secret> -o jsonpath='{.data}' | jq 'keys'    # key names only; compare with the list in S144
curl -s localhost:8080/quota.json | jq '[.inventory.checks[] | select(.limit==null)] | .[0:5]'
aws service-quotas list-service-quotas --service-code ec2 --region <region> --max-items 1    # your own AWS account; a connect timeout = the same network block
```

**Cause**
The quota credentials are optional. Most common cause: `quota.<cloud>.enabled` is `false` (the default), so the chart sets no quota variable and the cloud shows `not configured` whatever the Secret holds. Second cause: a missing or misnamed Secret key, or a partial key set, switches that cloud off without an error. The Advisor never judges an unknown limit, so a degraded region looks the same as a region with no gaps. Unknown limits come from: a denied cloud action (one denied action can blank a region), throttling (AWS reports it in the response body with HTTP 400 or 403, not 429), or a region endpoint that your network cannot reach (a network problem, not IAM). For Azure and Google Cloud the Advisor cannot detect region enablement, so an empty `disabled_regions` there means "not checked". API-rate quotas show up but are never audited.

**Fix**
Ask first.
- If `quota.<cloud>.enabled` is false: run `helm upgrade <release> <chart> -n <ns> --reset-then-reuse-values --set quota.<cloud>.enabled=true` with `--set quota.<cloud>.workloadIdentity=true` or `--set quota.<cloud>.existingSecret=<quota-secret>`.
- Correct the Secret key names: `AWS_ACCESS_KEY_ID` + `AWS_SECRET_ACCESS_KEY` (aws); `AZURE_TENANT_ID` + `AZURE_CLIENT_ID` + `AZURE_CLIENT_SECRET` + `AZURE_SUBSCRIPTION_ID` (azure); `GCE_SA_KEY_JSON` (gce). Then run `kubectl -n <ns> rollout restart deployment/<release>-advisor`: the Advisor reads them at start.
- Run `curl -X POST localhost:8080/quota/refresh` and read the notes again.
- A note with an HTTP status = a permission gap: check that the grant works (Advisor permissions guide).
- A note with a timeout = fix network reachability, or exclude the region.
- Do not treat an empty recommendation list as coverage while the status is not `ok`.

For the quota of your own Multicloud pools, see reference/quota-billing.md.

**Escalate**
Escalate when the credentials work, no throttle or timeout note remains, and a row stays unknown after a refresh. Collect by hand: `per_cloud_status` and the first 5 degraded `source_note` values.

---

## S155 Quota request problems

**You see**
- Door: console, HTTP (`/quota/requests`), MCP tools (`plan_quota_requests`, `record_quota_outcomes`), cloud CLI.
- After a restart, `/quota/requests` without `keys=` returns nothing, or it returns 404 `quota-request submission is not enabled on this deployment`.
- AWS shows two open cases for one limit.
- Azure: the submit result has `ok:false` with `InvalidSupportPlan`, plus `portal_url` and `template_text`.
- Azure: HTTP 429 `RequestThrottled` with `retry-after: 3600` (later 86400).
- `<cloud>: write credentials not configured (quotaRequests.<cloud>)`.

**Check**
```bash
# UNTESTED
curl -s 'localhost:8080/quota/requests?keys=aws/us-east-1/<quota-code>'    # status is read live for each key
aws service-quotas list-requested-service-quota-change-history-by-quota --service-code ec2 --quota-code <quota-code> --region <region>   # your own AWS account
curl -s localhost:8080/status.json | jq '.quota'
```

**Cause**
The filed requests and their outcomes survive a restart: the Advisor keeps them in a ledger ConfigMap and shows them on the quota page. Only the default key list of `/quota/requests` (without `keys=`) is in memory and is lost on restart. `/quota/requests` answers 404 `quota-request submission is not enabled on this deployment` when `quotaRequests.<cloud>.enabled` is off. If you do not ask by key, a second submit of the same key `<cloud>/<region>/<quota_id>` opens a second AWS request (AWS has no idempotency key; Azure and Google Cloud re-file to the same resource). The Azure ticket path needs a paid support plan; with a Free or Basic plan the ticket fails later. That Azure path was never run against a live Azure subscription. Azure quota writes have their own rate limit; a retry inside the window raised a one-hour lock to 24 hours. Cloud verdicts lose detail: an AWS closed request counts as denied, and Azure shows only open or closed. Write credentials (`quotaRequests.*`) are off by default. Without them the agent files the requests from your machine.

**Fix**
Ask first for every submit and every cloud change.
- After any restart, ask by key (first Check line) before you submit again.
- Close the extra AWS case in the AWS console.
- Azure `InvalidSupportPlan`: file the request with the supplied portal link and text, or upgrade the support plan.
- Azure `RequestThrottled`: make one attempt, wait the stated time, and do not retry inside it.
- Confirm every verdict in the console of the cloud.

**Escalate**
These are cloud-side states. Escalate only when the Advisor shows a status that contradicts the cloud console for the same key. Collect by hand: the key (`<cloud>/<region>/<quota_id>`), the JSON status that the Advisor returned, the status in the cloud console.

---

## S156 Report returns 503

**You see**
- Door: HTTP, console, MCP tools.
- HTTP 503 with the build error text as `detail` (a failed build), `{"detail":"no audit available"}` (nothing built yet), or `{"detail":"no audit available: <reason>"}` (from `/repack`).
- `/report.pdf`: 503 `PDF rendering disabled: CHROMIUM_PATH not configured`, or the tail of a Chromium error.
- `/readyz`: 503 `not ready: <error>`.

**Check**
```bash
# UNTESTED
curl -s localhost:8080/build.json     # building: wait. error: read the message. idle: nothing started yet. ready: try again
curl -s -o /tmp/report.pdf -w '%{http_code}\n' localhost:8080/report.pdf; file /tmp/report.pdf | head -1    # one render only. code 200 and `PDF document` = good
head -c 400 /tmp/report.pdf                                        # only if the code is not 200: the error text. Then: rm /tmp/report.pdf
kubectl -n <ns> describe pod -l app.kubernetes.io/name=advisor,component=server | grep -A3 'Last State'    # good: no OOMKilled
```

**Cause**
A failed build returns the build error text as `detail`, without the `no audit available` prefix (usually a catalog reason). `no audit available` alone means that nothing is built yet (normal for one or two minutes after a restart), or a cache reset replaced the build while a caller waited. The PDF fails when the chart runs with `pdf.enabled=false`, when Chromium was killed for lack of memory, or when scratch space (512Mi) ran out. A loop of `POST /refresh` keeps replacing the build that it waits for.

**Fix**
Ask first for the `helm upgrade`.
- Poll `/build.json` (or the MCP tool `get_build_status`). Do not repeat the failing call.
- State `error`: start at S142.
- PDF: `helm upgrade <release> <chart> -n <ns> --reset-then-reuse-values --set pdf.enabled=true`. If the pod shows `OOMKilled`, raise `resources.limits.memory` above 1Gi.
- Render the PDF once. Do not poll it.

**Escalate**
Escalate when `/build.json` stays `error` with a message that is not about the catalog, or `OOMKilled` continues above 2Gi. Collect by hand: `build.json`, `kubectl -n <ns> logs -l app.kubernetes.io/name=advisor,component=server --tail=200`, the pod resource limits.

---

## S157 Access request, preflight rows, Google Cloud key policy

**You see**
- Door: MCP tools (`preflight`, `get_required_iam`), Claude plugins, cloud CLI.
- The agent stops and gives you an access request (this is by design: two requests per cloud account, one for pricing and one for quota).
- The agent cannot run commands, or your administrator says the request asks for too much.
- `preflight` row `gcp-org-policy-iam.disableServiceAccountKeyCreation` with detail `iam.disableServiceAccountKeyCreation is enforced -- a service-account key download will be refused`.
- Preflight rows carry `state`: `clear` | `present` | `unchecked` (`could not check:`) | `undetectable`. A `cluster-oidc-issuer` row and a `namespace-podsecurity-level` row can report that they could not check.

**Check**
```bash
# UNTESTED
gcloud resource-manager org-policies describe constraints/iam.disableServiceAccountKeyCreation --project <PROJECT> --effective   # your own Google Cloud project
```
- MCP tool `get_required_iam` with `cloud="aws"` and `capabilities=["pricing"]` (or `["quota"]`): the exact actions with one reason for each.
- MCP tool `preflight`: read the `state` and `route` of each row. `undetectable` does not mean `clear`.

**Cause**
A stop with a request that you can review is the designed behavior. A Google Cloud organization policy can refuse the download of a service-account key. The Advisor cannot detect: Azure restricted regions, Google Cloud region enablement, and the Azure support-plan tier. A refusal by the agent's own tools is not a cluster failure. Do not widen the grant to a broader managed policy.

**Fix**
Ask first. These commands change the Advisor release.
- Key policy: use workload identity. The command also enables quota reads for Google Cloud (`quota.gce.enabled=true`):
  ```bash
  helm upgrade <release> <chart> -n <ns> --reset-then-reuse-values \
    --set 'serviceAccount.annotations.iam\.gke\.io/gcp-service-account=<SA>@<PROJECT>.iam.gserviceaccount.com' \
    --set quota.gce.enabled=true \
    --set quota.gce.workloadIdentity=true
  ```
  If the cluster OIDC issuer is only an in-cluster address, this path cannot work on that cluster.
- Grant pricing and quota as two separate, scoped roles.
- If the agent cannot run commands, ask it to print the commands, read them, and run them yourself. Do not let the agent change your permission settings.

**Escalate**
Escalate when a third access request is needed for the same cloud account (a preflight defect), or when the required actions look broader than the listed reason. Collect by hand: the `preflight` output, the `get_required_iam` text for the disputed action, the cloud and cluster type. For a cloud account that is connected to Multicloud, also run `bash <skill-folder>/scripts/support-bundle.sh --cloud-account <id> --no-cluster`. See reference/cloud-accounts.md for cloud-account problems.

---

## Test record

No case in this file was run on a live Advisor by the skill authors. Every text in `**You see**` is a message of the Advisor chart 0.7.x or of the Advisor HTTP API, with mctl 0.34.0 (the chart guards, the readiness and status fields, the HTTP error texts). Texts marked "text not exact" come from Helm, Kubernetes or Claude Code. The Azure quota-ticket path (S155) was never run on a live Azure subscription, also by the skill authors. The older test records for the Extend cases (S1 to S12) are in `playbook.md` and do not cover the Advisor.
