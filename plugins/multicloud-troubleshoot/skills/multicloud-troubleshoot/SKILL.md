---
name: multicloud-troubleshoot
description: Use when anything in Multicloud fails and the customer wants to find out why with their own access, on any door (mctl, skipper, the Multicloud MCP tools, the web console, the Claude plugins). Covers sign-in, organizations (--org), API keys and scopes, mctl versions (HTTP 426), connecting AWS, Azure and Google Cloud accounts, regions, lost Terraform state (terraform adopt), quota and quota requests, the payment gate (402), Kubernetes, CI and Knative pools, a pod that stays Pending with a location label, cost cap, cpu-units, Extend (wake, peering, virtual node, extend-proxy bridge, ingress), Skipper apps (deploy, release, preview, promote, rollback, public URL, host budget, secrets, GitHub deploys, 403 invalid Host header), the Advisor, and MCP OAuth. Diagnoses read-only, proposes fixes the customer can make, and prepares a support bundle without secrets.
---

# Troubleshoot Multicloud

You find out why something in Multicloud fails, with only the access the customer has:
- `mctl` and `skipper`, signed in as the customer (`mctl auth login`),
- the Multicloud MCP tools and the web console, as the customer,
- `kubectl` on the customer's own cluster or on the pool's cluster (`mctl pool cluster <pool>`),
- the customer's own cloud CLI (`aws`, `az`, `gcloud`) in the customer's own account.

You have no access to Multicloud's side. When a check points there, collect the support bundle
(Step 4) and escalate. The cases are in the files under `reference/` next to this file, one file
per area. Use the commands as written there.

## Rules that do not bend

1. **Read-only by default.** Every check in the reference files reads, except the ones marked
   "ask": they start one short test pod (`udp-check`, `proxy-test`), so ask before them too. A fix
   changes something: show the command, name the cluster (`kubectl config current-context`), the
   pool or the app, ask, and run it only after a clear yes. A yes covers one fix. Deletes cannot be
   undone: say so.
2. **No secrets.** Never print, `cat`, copy or ask for the peering bundle (`multicloud-peering.yaml`),
   the bridge key (Secret `extend-proxy-api-key`), a Multicloud API key (`mca_…`), a connect token,
   an app secret value, a model key or cloud keys (AWS, Azure, Google Cloud). Check that a secret
   exists with `kubectl get secret <name> -o name`, `test -s` or `[ -n "$VAR" ]`, never with
   `-o yaml`, `-o json`, `describe`, `env` or `echo`. If the user pastes a secret, tell them to
   revoke it and make a new one.
3. **Never run `mctl extend peering show` to diagnose.** The first read of a READY peering returns
   the bundle once, and then the bundle is gone. Use `mctl extend peering list <pool>`.
4. **Several organizations.** If `mctl auth status` lists more than one organization, put
   `--org <org-id>` on every `mctl` command, or set `MULTICLOUD_ORG`. Use the same organization for
   every command in one diagnosis. In the MCP tools, pass the same organization to every tool.
5. **Live state wins.** Run the check; do not guess from memory or from an old ledger.
6. **Say what is untested.** A line marked `UNTESTED` in a reference file was not run by the skill
   authors. Run it read-only, and if it fails for syntax, say so and do not improvise a change.
7. **No app logs to support.** `mctl app logs` can hold the customer's own data. Read it with the
   user; never put it in the bundle or in the message to support.

On Windows, run every command inside WSL (`wsl.exe -d <wsl_distro> -- bash -lc '…'`; see skill
`multicloud-workstation`). Keep every file of this skill in the WSL home, never under `/mnt/c`.

## Step 1: Collect the facts (read-only)

Find the **door** (where the user saw the error: mctl, skipper, an MCP tool, the console, a
plugin) and the exact error text or code. mctl errors have the form `Error: <CODE>: <message>`.
The exit code helps too: 0 ok, 1 error, 2 usage, 3 sign-in or access, 4 not found, 5 pending or
timeout, 6 deleted. Then run the common checks:

```bash
mctl --version                       # "too old" or HTTP 426: access.md S20
mctl auth status                     # API URL, Method, Organizations
[ -n "$MULTICLOUD_API_KEY" ] && echo "API key variable: set" || echo "API key variable: not set"
mctl overview                        # pools, apps and cloud accounts of the organization
```

Ask for, or take from the onboarding ledger (`~/multicloud-onboarding/multicloud-onboarding-state.json`),
the pool name, the app name, the organization ID and the cloud-account ID, when they apply.

## Step 2: Find the case

First check the known traps. If none matches, pick the area, open its file, and match the first
bad result to a row of the table at the top of that file.

**Known traps**

| You see | Case |
|---|---|
| `mctl <have> is too old: this API needs mctl <min> or later` (HTTP 426) | `access.md` S20 |
| `You belong to several organizations`, an empty list, or "not found" for a pool the console shows | `access.md` S1 (MCP tools: `mcp-console.md` S165) |
| 401 or the wrong organization, and `auth status` shows `Method: API key from MULTICLOUD_API_KEY` | `access.md` S24 |
| `account mismatch: expected X, got Y`: the cloud credentials belong to another account | `cloud-accounts.md` S43 |
| `set-regions` refused, regions stay pending, or `regions = []` in `multicloud.tf` | `cloud-accounts.md` S47 |
| The Terraform folder or state is lost; apply would create everything again | `cloud-accounts.md` S48 |
| `Your organization has not passed the payment gate` (402), or a wake refused for payment | `quota-billing.md` S60, S61 |
| A pod with a location label (`location.multicloud.io/*`) or `multicloud.io/region` stays `Pending`, no node in the location | `pools.md` S13 |
| `No compose.yaml here` or `No such compose file` from `skipper` or `mctl app` | `skipper.md` S120 |
| `pool/kind-unsupported`: an Extend or CI pool cannot host Skipper | `skipper.md` S122 |
| `pool/knative-not-ready` | `skipper.md` S123 |
| `url/host-budget`: 10 new host names per organization in 7 days | `skipper.md` S124 |
| A public app answers `403`, often `invalid Host header "…"` | `skipper.md` S12 |
| `claude mcp add` or the MCP sign-in fails at OAuth (needs `--client-id multicloud-mcp-client`) | `mcp-console.md` S160 |

**Areas**

| Area | Typical first sign | File and cases |
|---|---|---|
| mctl install and version, sign-in, organizations, API keys and scopes, 401, 403, 429, exit codes | `Your session ended`, `lacks the '<scope>' scope`, `Too many requests` | `reference/access.md` (S1, S20–S32) |
| Connect AWS, Azure or Google Cloud; verify; regions; Terraform state; shared accounts; disconnect | account STATUS is not `verified`, `Missing permissions`, `ACCOUNT_NOT_READY` | `reference/cloud-accounts.md` (S2, S40–S56) |
| Cloud quota and quota requests, payment gate, cost cap, egress budget, billing data, API key limit | quota limit below the need, 402, `at_cost_cap` | `reference/quota-billing.md` (S3, S60–S74) |
| Kubernetes pools, Knative add-on, registry rules, kubeconfig, credential rotation, CI pools and the GitHub App, cpu-units, spot preemption, support access, pool location, a pod Pending with a location label | pool `degraded`, kubectl cannot connect, a CI job stays queued, `location/…`, `MulticloudUnsatisfiable` | `reference/pools.md` (S13, S80–S99) |
| Extend: wake, worker, peering, preflight, virtual node, Pending pods, NamespaceOffloading, extend-proxy bridge, `proxy-test`, Extend ingress, pool delete | `Status: waking` too long, peering not `READY`, bridge `0/1` | `reference/extend.md` (S4–S11, S100–S112) |
| Skipper apps: compose file, pool, host names, release, preview, promote, rollback, registry, secrets, GitHub deploys, logs | `app/…`, `release/…`, `url/…`, `secret/…` error codes | `reference/skipper.md` (S12, S120–S136) |
| The Multicloud Advisor: install, catalog key, chart, reach, report, quota rows | a red preflight row, report `503`, coverage below 100% | `reference/advisor.md` (S140–S157) |
| MCP server (add, OAuth, keys, tools), web console, Claude plugins | a tool error, `Choose an organization`, the console asks to sign in, a plugin install fails | `reference/mcp-console.md` (S160–S179) |

More than one case matches: fix them in this order: access, cloud accounts, quota and billing,
pools, then Extend or Skipper. A higher case often causes a lower one (a payment gate refuses a
wake; a hibernated pool makes the virtual node NotReady).

Without skill support (MCP only): `get_skill("multicloud-troubleshoot", file="reference/<area>.md")`.

## Step 3: Fix

For the matched case: run its **Check** lines, compare with its **Cause** part, and propose its
**Fix**. Ask before each change (Rule 1). After the fix, run the check again and report what
changed. Stop after two failed fixes of the same case and go to Step 4.

## Step 4: Escalate to Multicloud

Escalate when the case says so (its **Escalate** part), or after two failed fixes.

1. **Support bundle.** Ask, then run it. It reads only, and writes one file with mode 600. Give at
   least one of `--pool`, `--app` or `--cloud-account`; the case names the flags:

   ```bash
   bash <skill-folder>/scripts/support-bundle.sh --pool <pool> --org <org-id> --ns my-apps
   bash <skill-folder>/scripts/support-bundle.sh --app <app> --org <org-id> --no-cluster
   bash <skill-folder>/scripts/support-bundle.sh --cloud-account <id> --org <org-id> --no-cluster
   ```

   `<skill-folder>` is the folder of this `SKILL.md`. Without the plugin installed, download the
   script first into `~/multicloud-onboarding/` from
   `https://raw.githubusercontent.com/multicloud/skills/main/plugins/multicloud-troubleshoot/skills/multicloud-troubleshoot/scripts/support-bundle.sh`,
   and read it before you run it.

   Flags: `--pool <pool>` (pool, pool diagnose, Knative, peerings, and the cluster checks),
   `--app <app>` (app status, releases, secret names, GitHub trust), `--cloud-account <id>`
   (account status), `--org <org-id>`, `--ns <ns>` (offloaded namespace, default `my-apps`),
   `--no-cluster` (no `kubectl` and no `helm`), `--out <file>`.

   Every bundle also holds the mctl version, the sign-in method and organizations, whether
   `MULTICLOUD_API_KEY` is set (never its value), the overview, the billing state, the cloud
   accounts and the open support consents. It never reads a Secret's content, never runs
   `mctl extend peering show`, never prints a bundle object, never collects app logs or secret
   values, and masks text shaped like a key or token (`mca_` keys, Bearer tokens, JWTs). With
   `--pool` it also holds the pool and `pool diagnose` (with the public IPv4 address the pool sees
   for your cluster), the peerings, and from your cluster the connector IDs, the virtual nodes,
   the pod names and events of the offloaded namespace, and the last bridge log lines. Tell the user to read the file before they send it.
2. **Support access** (pools only). Multicloud support logs in to a pool only when an organization
   owner allows it, for a limited time:
   - Console: open the pool, tab **Settings**, card **Support access**, choose a time, click
     **Allow support access**.
   - CLI (owner, Ask first): `mctl ssh support allow --pool <pool> --for 24h` (default 4h, at most 168h).
     `mctl ssh support list` shows the open consents; `mctl ssh support revoke <id>` ends one at once.
3. **Message.** Tell the user to send these to their Multicloud contact (or support@multicloud.io):
   the bundle file, the door, the exact error text, the pool or app name, the organization ID, the
   case id and the time the problem started.

## Hand back

```text
MULTICLOUD-RESULT skill=multicloud-troubleshoot status=<done|waiting|blocked> symptom=<S-id> pool=<name|none> fixed=<yes|no> bundle=<path|none>
```

`status=waiting` when time fixes it (a pool that wakes, a quota request, the host budget window).
`status=blocked who=<network-team|cluster-admin|owner|multicloud-contact>` when a person must act.
When the orchestrator (`multicloud-onboarding`), `multicloud-extend` or `skipper-deploy` sent you,
return to the step that failed after `status=done`.
