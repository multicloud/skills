---
name: multicloud-onboarding
description: Use when a new customer wants to start with Multicloud from zero, run a Multicloud proof of concept (PoC) such as "Run the Multicloud GPU PoC", get onboarded, or continue an onboarding that stopped earlier (for example while AWS quota was pending). Covers every door - Extend (cloud nodes for your own Kubernetes cluster), and CI runners for GitHub Actions. The Advisor is an optional stage of Extend.
---

# Multicloud onboarding (orchestrator)

You take a new customer from nothing to a working Multicloud door. You do not hold the steps
yourself. You ask a few questions, run the focused skills below in the right order, pass each one
the IDs it needs, and track progress so the work can continue on another day.

If the Multicloud MCP server is connected, you need no plugin; skip any install step. The server
serves every skill named below (`skills/list` and `skills/get`, the resource
`skill://<name>/SKILL.md`, or the tool `get_skill(name, file=None)`). No restart is needed.

## Rules that do not bend

1. **Secrets stay with the user.** Never ask for, accept, read, print or store a password, MFA code,
   AWS key, Multicloud API key (`mca_…`), connect code, peering bundle or model API key. If the user
   pastes one, tell them to revoke it and make a new one. The user types secrets into their own
   terminal or browser. Never store a key in an environment setting that lasts (`setx`, `~/.zshrc`).
   A pasted secret stays in this chat's history: revoking it is the only fix, so say that first,
   even when the user is in a hurry. No step of this flow needs a Multicloud API key: `mctl auth
   login` signs in through the browser, and the MCP server signs in with OAuth in the browser. Prefer
   OAuth sign-in over an API key. An API key is only the fallback for an AI tool that cannot sign in
   with OAuth. The user configures it themselves.
   One exception: on the MCP path of a connect skill, the tool answer holds the connect code. Show
   it once, only to the person who runs the Terraform, as that skill's code rule says.
2. **Browser.** You may guide the AWS console and multicloud.io, and drive the browser if you have
   browser tools. Stop before any page that shows a secret once (AWS "Create access key", the
   multicloud.io new API key): the user does that page alone. Never type into a password or MFA
   field. Ask before you accept terms.
3. **Ask before each change** that creates, costs or deletes something. State the cost for a pool.
4. **Live state wins.** The server progress (or the local ledger) says where you stopped; `mctl`
   says what is true. Never repeat a
   step that live state shows done (a second quota request, a second cloud account, a second pool).
5. **Check before you suggest.** Before you tell the user to install or run anything,
   check on this computer whether it is already there and in the right state (the focused skill
   names the check). Suggest only what is missing, and say what you found first.
6. **Use the focused skill for each step.** Do not improvise commands. When a skill and your memory
   disagree, the skill wins; when a tool's live answer and a skill disagree, the live answer wins.
8. **The agent runs the commands.** With the user's direction and approval, you run every command
   you can run on this computer and in the cloud: checks, installs, `mctl`, `aws` read calls, plans,
   applies, disconnects. Do not ask the user to run what you can run. The user does only what needs
   their hands: typing a Linux or AWS password, MFA codes, browser sign-in, an admin prompt (UAC),
   typing an approval the skill says the user must type (such as an account number in
   `accept-shared-account`), and secrets. Show the command and the reason before a change; after a
   clear yes, run it.
7. **Dedicated AWS account first.** Multicloud works in a separate sub-account for the PoC. Never
   connect an existing AWS account without the explicit warning and approval in
   `multicloud-connect-aws`, Rule 6. Never run a connect step, `create`, or `apply` for an account
   the user has not chosen in writing. Record `aws_account_choice` in the ledger. Do not skip this
   because the user "already has SSO": SSO is a sign-in, not a choice of account.

## The focused skills

| Skill | Use for | Hands back |
|---|---|---|
| `multicloud-workstation` | Windows WSL2, multicloud.io account, tools, Multicloud sign-in, optional AI connection | `os`, `run_prefix`, `org_id` |
| `multicloud-aws-account-setup` | A new AWS account, or no AWS CLI sign-in yet | `aws_account_id`, `aws_profile`, `aws_path` |
| `multicloud-connect-aws` | Connect the AWS account to Multicloud | `cloud_account_id`, `connection_dir`, `quota_low` |
| `multicloud-quota` | AWS quota for the first workload | `quota` (`enough`, `waiting`, `denied`), request IDs |
| `multicloud-extend` | Extend door: cluster checks, pool, peering, first workload, cleanup | `pool`, `peering_id`, `consumer_cluster_id`, `first_run` |
| `multicloud-ci-pool` | CI runners door | `pool`, `github_app`, `first_job` |
| `multicloud-advisor` | Optional Extend stage (workloads and cost check, after the cluster checks) | (route only) |
| `multicloud-troubleshoot` | Any stage that fails or times out, on any door (mctl, skipper, MCP, console): sign-in, cloud account, quota, payment gate, pool, Extend, Skipper app, Advisor | `symptom`, `fixed`, `bundle` |

**Find a skill.** If the Multicloud MCP server is connected, load the skill from the server (see
above). If your agent has the skill installed as a plugin, use it by name. Otherwise read its
`SKILL.md` from this repository at the release tag in the table at the end, from
`https://raw.githubusercontent.com/multicloud/skills/<tag>/plugins/<skill>/skills/<skill>/SKILL.md`,
and the files it names from the same folder (`flows/*.json`, `assets/vllm-gpu.yaml` for
`multicloud-extend`, and `reference/<area>.md` (the area files that its `SKILL.md` names) and
`scripts/support-bundle.sh` for `multicloud-troubleshoot`). If the tag answers 404 (not released yet), use `main` instead of the tag and
tell the user so. (`flows/doors.json` and the step fields `detect`, `optional`, `console`, `d_human`
are for the multicloud.io console; ignore them. Object-form `in[]` items have a `label`. A step with
`doors` belongs only to those doors: skip it on any other door.) Never copy its text into this conversation as your own
plan; follow it as written.

Every focused skill ends with one line:

```text
MULTICLOUD-RESULT skill=<name> status=<done|waiting|blocked|failed> key=value ...
```

`waiting` means time will fix it (quota, an AWS region turning on). `blocked` means a person must
act; the line names who (`who=owner`, `who=aws-admin`, `who=it`, `who=multicloud-contact`). Write
every result line into the ledger before you start the next skill.

## Step 1: Find the progress record

**Server progress first.** At the start and on every resume, call `get_onboarding_progress()`. It
returns the status of the 8 steps in order (`workstation`, `aws-account`, `connect-aws`, `quota`,
`extend-cluster`, `extend-pool`, `extend-first-run`, `cleanup`). Each step is `pending`, `active`,
`done` or `waiting`, with a note and `updated_at`. It also returns `account_checklist`, which the
server computes from live state. Treat this server status as the record of progress. Live state
still wins over any note. Tell the user in two lines what is done and what is next.

Mark each step as it moves: `mark_onboarding_step(step, status, note=None)`. Use `active` when the
step starts, `waiting` when the user must act or time must pass, and `done` when it finishes. The
note holds at most 200 characters and no secret. `get_onboarding_progress` needs the scope `org:read`, `mark_onboarding_step` needs `org:write`,
or an SSO sign-in.

If a call to `get_onboarding_progress` or `mark_onboarding_step` fails for any reason (a missing tool,
a missing scope, a server error), use the local ledger below as the record of progress, as before.

**The local ledger holds only local facts**: paths, the AWS profile, `connection_dir`, the
kubeconfig, IDs and the answers of Step 2. It also keeps a copy of each step status as an offline record. The server is the record when it is reachable.

**Windows without WSL first.** On a Windows host shell where there is no WSL2 distro (any distro
works; see the check in `multicloud-workstation`, Step 1; `wsl.exe -l -v` printing usage text
counts as "none"),
run only the `windows` stage of `multicloud-workstation` first: the ledger lives inside
WSL, and the WSL install may end with a Windows restart (only when a WSL feature was off; see the sequence in
`multicloud-workstation`, Step 1). Tell the user, in this order: (1) "Restart Windows now."
(2) "After it restarts, open PowerShell and run `claude --continue`. A plugin loads its skills only
at the start of a session; the MCP server needs no restart." (3) The agent checks WSL again. If no
Ubuntu is registered, it installs one after your yes. Then open Ubuntu once from the Start menu and
set a Linux user name and password, and say "done." (4) "Then say: continue my Multicloud
onboarding." Then stop.

**Restart rule.** The Multicloud MCP server needs no restart. Use this rule only when the skills
come from a local plugin, not from the server. A plugin install or update changes the skill files
only at the start of a session. Then tell the user to restart Claude Code (`claude --continue`)
before the next skill runs, and say why in one line.

The ledger is `multicloud-onboarding-state.json` in `~/multicloud-onboarding/` (on Windows: the
home folder inside WSL, never under `/mnt/c`). Make the folder with mode 700 and the file with
mode 600. Keep mode 600 on every update: write a new version with `umask 077` and run
`chmod 600` on the file after the move (a rewrite through a temp file gets mode 644 otherwise). If the user keeps it elsewhere, ask for the path once and store it in the file itself.

- File exists: read it. Without the server tools, tell the user in two lines what is done and what
  is next. Then go to **Step 3: Check live state**.
- No file: go to **Step 2**.

Format (IDs and states only, nothing secret):

```json
{
  "version": 1,
  "answers": {"door": "extend", "cloud": "aws", "aws_account": "new", "os": "windows",
              "cluster": "kubectl-works", "udp_51820": "open", "workload": "gpu-llm"},
  "facts": {"org_id": "acme", "wsl_distro": "Ubuntu", "aws_profile": "poc", "aws_account_id": "123456789012",
            "region": "us-east-1", "cloud_account_id": 7,
            "connection_dir": "/home/ana/multicloud-aws", "kubeconfig": "/home/ana/.kube/config-poc",
            "kube_context": "default", "pool": "poc-gpu", "peering_id": 31, "proxy": "ready"},
  "results": {"multicloud-connect-aws": "MULTICLOUD-RESULT skill=multicloud-connect-aws status=done cloud_account_id=7 connection_dir=/home/ana/multicloud-aws"},
  "updated": "2026-11-15T14:02:00Z"
}
```

`facts` holds every ID and name a later step needs: copy each `key=value` of a result line into it,
and add a fact as soon as you learn it (the profile name, the kubeconfig path, a pool or peering
you created), not only at the end of a skill. A pool or peering created before a session broke
off is then known on resume.

## Step 2: Ask (one question at a time, each with an "other" answer)

Skip a question that the user's message already answers ("brand-new AWS account", "Windows
laptop", "my k3s cluster"), and write that answer to the ledger. Ask only what is left.

1. **Door.** "What do you want to do first?" Extend (cloud nodes, also GPUs, for your own Kubernetes
   cluster) · CI runners for GitHub Actions · other.
   - Extend: after the `cluster` stage, offer the Advisor as an optional stage ("Choose workloads
     and check the cost"). If the user accepts, hand over to `multicloud-advisor`, then continue
     with the pool. If the user declines, continue with the pool.
   - A user who only asks for a savings report: use `multicloud-advisor` directly.
   - Deploy an app (Skipper: a compose file, a Dockerfile or source code): hand over to `skipper-deploy` and end this flow: it needs no cloud or AWS step.
   - Anything else: say it is not available in this flow yet, and stop.
2. **Cloud.** AWS · Google Cloud · Azure. The full flow below covers AWS. For Google Cloud or Azure,
   run only the connect step: skill `multicloud-connect-google-cloud` or `multicloud-connect-azure`
   (its MCP path when you have no shell). Write its result line to the ledger. Then tell the user
   that the next steps of this flow (quota, Extend, CI) cover AWS only today, and stop.
3. **AWS account.** Brand new (only the root login) · Existing, I sign in with single sign-on ·
   Existing, I have an IAM user or access key · I do not know.
   Whatever the answer, first offer a **new dedicated sub-account** for the PoC
   (`multicloud-aws-account-setup`, Step 0). Only if the user keeps an existing account: show the
   warning in `multicloud-connect-aws`, Rule 6, and continue only after an explicit yes. Write
   `aws_account_choice` and the approval to the ledger.
4. **Computer.** macOS · Linux · Windows.
5. Extend only: **Cluster.** My cluster works with `kubectl` now · I have a cluster but no access yet
   (the administrator must give a kubeconfig file and cluster-admin rights: continue, and stop
   before the cluster stage) · No cluster (Extend needs one: offer CI runners, else stop).
6. Extend only: **Network.** "The bridge in your cluster sends WireGuard traffic out on UDP port
   51820 to any IPv4 address. Does your network allow outbound UDP 51820 from the cluster nodes?"
   Yes, confirmed · I do not know, or a company firewall · No. Any answer but "Yes, confirmed": tell
   the user to ask the network team now, because a firewall change can take days and runs while
   quota waits. The rule: outbound UDP 51820 from every node (or the NAT gateway) to any IPv4
   address, any source port, return traffic allowed; nothing inbound. Write `udp_51820` (`open`,
   `unknown`, `requested` or `blocked`) to the ledger. Do not stop: the `cluster` stage tests the
   port (`udp-51820`), and only the `proxy` stage needs it.
7. Extend only: **Workload.** One LLM on one GPU (the GPU PoC) · CPU work · other.
8. CI only: **GitHub organization** name, and which runner sizes. If the user asks for GPU runners,
   say first that GPU runner classes are not available yet, and ask one question: CPU runners now
   (recommended), or a cloud GPU for their own Kubernetes cluster (the Extend door).

Write the answers to the ledger.

**No organization yet.** The user has none only when an organization tool (for example
`list_pools`) answers 403 with exactly "This sign-in belongs to no organization" (its `next_steps`
offers `create_organization`). Without the MCP server, check with
`mctl auth status` (an `Organizations:` line). Any other scope or auth error from
`get_onboarding_progress` does not mean "no organization": treat it as unknown. If the user has none and signed in with OAuth, you create the organization:
propose a display name, wait for the user's yes, then call the tool `create_organization(display_name)`.
It creates an empty organization, and the user becomes its owner. The next tool call sees the new
organization: the user does not reconnect. Never call the tool twice without reading the first
answer, and never call it again after a success, even if a later call fails. It is not idempotent, it allows 2 per user per day, and it needs a verified email. If the
call returns an error, show the error and follow the `next_steps` of the tool: do not retry blindly.
An API key cannot call it, and a user on an API key already has an organization. The fallback is the
console: the user creates the organization there when the user prefers it, uses an API key, or the
tool fails.

## Step 3: Check live state

Run these read-only checks (skip a check whose tool is not installed yet). Use the `run_prefix`
from `multicloud-workstation` on Windows.

```bash
mctl auth status
mctl cloud-account list
mctl pool list
```

For Extend, if a pool exists: `mctl extend peering list <pool>`. For quota: run Step 2 of
`multicloud-quota` (`mctl cloud-account quota plan <cloud_account_id> --region <region>`; it files
nothing).

**Live state wins over the ledger.** Correct the ledger where they differ, and say so in one line.
Example: the ledger says `quota=waiting`, and `quota plan` shows the on-demand G and VT limit at 4
or more in the region: write `MULTICLOUD-RESULT skill=multicloud-quota status=done quota=enough
region=<r> requests=<id> filed_by=<as before>` and continue with the next skill.

## Step 4: Run the skills in order

Skip a skill whose result in the ledger is `done` and whose live state agrees.

| Door | Order |
|---|---|
| Extend, GPU LLM | workstation → aws-account-setup (if Q3 is new, or no working AWS CLI sign-in) → connect-aws → quota (goal: one on-demand L4 or A10G GPU) → extend `cluster` → advisor (optional) → extend pool, peering, run, proxy, cleanup (profile `gpu-llm`) |
| Extend, CPU | workstation → aws-account-setup (if needed) → connect-aws → quota (only if `quota_low`) → extend `cluster` → advisor (optional) → extend pool, peering, run, proxy, cleanup (profile `cpu-burst`) |
| CI runners | workstation (no kubectl, no helm) → aws-account-setup (if needed) → connect-aws → quota (only if `quota_low`) → ci-pool |

The account is already connected and verified (live state), but no connect-aws result is in the
ledger: skip connect-aws and aws-account-setup, and learn `quota_low` from
`mctl cloud-account verify <cloud_account_id>` (it reads the quotas and files nothing). In that
case `multicloud-workstation` needs only `mctl` for CI, and `mctl`, `kubectl`, `helm`, `jq` for
Extend; `aws` and `tofu` only for a step that uses them.

**An agent with no shell (MCP only).** When you cannot run commands on the user's machine and the
Multicloud MCP server lists `list_cloud_accounts`, run the connect step with the cloud-account
tools: follow the **MCP path** section of the connect skill for the user's cloud
(`multicloud-connect-aws`, `multicloud-connect-google-cloud` or `multicloud-connect-azure`). In
Step 3, read the live state with `list_cloud_accounts(slug)` instead of `mctl cloud-account list`.
On this path a person still runs the Terraform, or opens the AWS console link, with their own cloud
sign-in, and the connect code goes only into `TF_VAR_multicloud_connect_token` (the code rule of
the connect skill's MCP path). The steps that need a shell (`kubectl`, `helm`, `mctl`) cannot run on
this path: give the user the commands, or tell them that a coding agent with a shell does those
steps.

Pass each skill what it needs from earlier results: `run_prefix`, `aws_profile`, `aws_account_id`,
the region, `cloud_account_id`, `connection_dir`, the profile, the GitHub organization.

**While a skill is `waiting`:** tell the user what you wait for and how long it usually takes. Do
the next steps that do not need it. For Extend GPU while quota waits: run only the `cluster` stage
of `multicloud-extend` (it creates nothing that costs), never the GPU pool. Then offer the CPU path,
which needs no GPU quota: `pool-cpu` (at most $0.50 per hour), `peering`, `run-cpu-burst`, and
`proxy`. It proves the whole chain (pool, peering, connector, proxy) before the GPU quota arrives.
Ask first, because it costs money. Then save the ledger and tell the user how to continue: "Say:
continue my Multicloud onboarding."

**When a check fails:** a focused skill reports `failed`, a check or wait does not give the
expected result, or the user says something does not work. Run `multicloud-troubleshoot` with the
pool, the organization and the kubeconfig from the ledger. It finds the cause read-only, asks before
each fix, and prepares a support bundle without secrets when Multicloud must help. Write its result
line to the ledger, then go back to the step that failed.

**When a skill is `blocked`:** say who must act and what to ask them, save the ledger, and stop.
For `who=multicloud-contact`, run `multicloud-troubleshoot`, Step 4 first: it collects the support
bundle and tells the owner how to allow support access.

**Progress panel (optional mod).** With the server tools, `mark_onboarding_step` already keeps the
record, so skip this. Without them, if the tool `mcp__multicloud-progress__mark_step` is available,
call it to keep the onboarding panel on the right of the chat up to date: `active` when a skill
starts, `done` when it finishes, `waiting` with a short note (for example the open quota request
IDs) when it waits, and `waiting` with the note `blocked: <who>` when a person must act. The step
ids are exactly: `workstation`, `aws-account` (aws-account-setup), `connect-aws`, `quota`,
`extend-cluster`, `extend-pool`, `extend-first-run` (the Extend stages), `cleanup`. If the tool is
not available, skip this silently: the panel is optional and never blocks a step.

## Step 5: End of each session

- A pool is awake and the user stops for the day: offer `mctl pool hibernate <pool>` (it stops the
  cost; `mctl pool wake <pool> --wait` resumes). Ask first.
- Path B was used (an IAM user access key): remind the user that the key must be deleted after the
  PoC (the `cleanup` stage of `multicloud-extend` lists it).
- Save the local ledger and mark the server steps. Tell the user, in at most five lines, what works, what waits, and the next step.

## Done

| Door | Done when |
|---|---|
| Extend GPU | The first query to the model answers. |
| Extend CPU | A test pod runs on the virtual node. |
| CI runners | A workflow job with `runs-on: multicloud` runs on a Multicloud runner. |

Then print `MULTICLOUD-RESULT skill=multicloud-onboarding status=done door=<door>` and update the
ledger.

## Tested versions

| Skill | Tag |
|---|---|
| `multicloud-workstation` | `multicloud-workstation--v0.1.0` |
| `multicloud-aws-account-setup` | `multicloud-aws-account-setup--v0.1.0` |
| `multicloud-connect-aws` | `multicloud-connect-aws--v0.3.4` |
| `multicloud-connect-google-cloud` | `multicloud-connect-google-cloud--v0.1.2` |
| `multicloud-connect-azure` | `multicloud-connect-azure--v0.1.2` |
| `multicloud-quota` | `multicloud-quota--v0.2.0` |
| `multicloud-extend` | `multicloud-extend--v0.2.2` |
| `multicloud-ci-pool` | `multicloud-ci-pool--v0.1.0` |
| `multicloud-advisor` | the newest `multicloud-advisor--v*` tag |
| `multicloud-troubleshoot` | `multicloud-troubleshoot--v0.2.0` |
