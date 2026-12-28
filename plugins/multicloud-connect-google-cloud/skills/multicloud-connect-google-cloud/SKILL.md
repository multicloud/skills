---
name: multicloud-connect-google-cloud
description: Use when someone wants to connect Google Cloud (GCP) to Multicloud, give Multicloud access to a Google Cloud project, onboard Google Cloud onto Multicloud, check whether a connected GCP project is ready, or fix a "Verification failed", "missing permissions", "api:" or organization policy error on a Multicloud Google Cloud account. Drives the mctl CLI, gcloud and OpenTofu/Terraform on the user's machine, or the Multicloud MCP cloud-account tools when the agent has no shell.
---

# Connect Google Cloud to Multicloud

Multicloud runs machines in a Google Cloud project of the customer. A public Terraform module
creates a **new project** for Multicloud, links it to the customer's billing account, and lets
Multicloud sign in through workload identity federation (no service account key). Multicloud then
checks the project. You do this for the user with the `mctl` CLI, `gcloud` and their own Google
login. The result is one line: **Ready**, or the exact blocker and its fix.

Most Google Cloud problems (a missing role, an organization policy) show only after a failed apply.
This skill checks them before the apply (step 4 and step 6).

**MCP server (recommended, optional).** If the Multicloud MCP server is not connected to this AI,
offer it once before you start. It serves every Multicloud skill and the onboarding progress tools,
and it signs in through the browser with no key. For Claude Code, run (after a yes)
`claude mcp add --transport http --scope user --client-id multicloud-mcp-client --callback-port 33418 multicloud https://mcp.multicloud.io/mcp`;
the user then signs in with `/mcp`. For any other AI tool, give the entry from skill
`multicloud-workstation`, Step 5. If the user declines, continue: this skill works with `mctl` alone.
The server does not change the path: with a shell, still use `mctl`, not the MCP path.

## Rules that do not bend

1. **Never handle the API key.** Do not ask for it, do not accept it in chat, do not put it in a
   command, a file or an environment variable. If the user pastes one, tell them to revoke it on
   multicloud.io (Account → API keys) and make a new one. The user signs in or stores a key
   themselves, in their own terminal (step 2).
2. **Never handle the connect code.** Do not run `mctl cloud-account token` (it prints the code;
   that command is for people who apply by hand). `mctl cloud-account terraform apply` gets the code and
   gives it to Terraform without showing it. Never read `~/.config/multicloud/credentials`, never
   print environment variables (`env`, `printenv`, `set`), and never run `tofu`/`terraform`
   `output`, `show` or `state` in the connection folder: `mctl` runs Terraform for you.
   The same holds for Google secrets: never ask for, read, print or export Google credential
   material. For example: never read `~/.config/gcloud/application_default_credentials.json` or
   other files under `~/.config/gcloud/`, never run `gcloud auth print-access-token`,
   `gcloud auth application-default print-access-token` or `gcloud auth print-identity-token`,
   and never make or download a service account key. The user signs in to Google
   (`gcloud auth login`, `gcloud auth application-default login`) themselves.
   On the **MCP path** (no shell, below) the tools return the code: follow the code rule there.
3. **Ask before every apply.** Show what the plan creates, ask one yes/no question, and run
   `apply --yes` only after a clear yes. A yes covers one apply.
4. **One connection per project.** Run `mctl cloud-account list` before `create`. Each `create`
   for Google Cloud makes a new cloud account and a new project ID. If a GCE account of this user
   is listed with status `pending`, find its folder and continue there. Never `create --force`.
5. **Keep the folder.** The folder with `multicloud.tf` holds the Terraform state of the project.
   Without the state, a new apply cannot find the project. Never delete the folder, never move the
   state, never run `destroy` unless the user asks to disconnect: `destroy` deletes the whole
   project.
6. **A new project, always.** The module creates a new, empty project. It never uses an existing
   project, and you never change `project_id` in `multicloud.tf`. If Multicloud reports
   `PROJECT_NOT_DEDICATED`, follow the result table (step 8); never approve a shared project for
   the user.
7. **The checks only read.** Every `gcloud` command in step 4 and step 6 reads. Do not grant a
   role, change an organization policy or enable an API for the user. Print the fix; the user or
   their Google Cloud administrator runs it.

## MCP path (an agent with no shell)

Use this path only when you cannot run commands on the user's machine (for example a chat client
that has the Multicloud MCP server and no shell), or when the user asks for it. With a shell, use
`mctl` (step 1 onward): there the connect code never shows. If the server does not list
`list_cloud_accounts`, this path is not available: use `mctl`, or ask the user to update the
Multicloud connector. Google Cloud has no console link: the person runs the Terraform.

**The code rule on this path.** `create_cloud_account` and `get_cloud_account_connect_link` return
the connect code (`connect_token`). Show it once, only to the person who runs the Terraform, inside
the `export` command. Never write it into a file, a commit, a note, the ledger or the hand-back
line, and never repeat it later. Each `get_cloud_account_connect_link` call makes a new code; the
old one stops working. Rules 1, 3, 4, 5, 6 and 7 hold. No tool approves: a person runs the Terraform
with their own Google sign-in.

**Sign-in.** The writes need a person with `infra` access signed in to the connector (an organization
owner, or a member with **Cloud accounts** access), or an API key with the **Infrastructure** (`infra`) scope; `org:read` reads only. A 403 names the missing scope. The
user sets the key in their client, never in the chat (rule 1). `slug` is the organization slug:
from `create_organization`, or ask the user.

1. **Pre-checks by the person.** You cannot run `gcloud`. Give the person the commands of step 3
   (billing account, parent) and step 4 (roles) to run in their own terminal. Step 6
   (organization policies) needs `multicloud.tf`: it runs in item 4, after the person saved the file. They tell you the result; you give the fix from that step.
2. **Find.** `list_cloud_accounts(slug)`. Use the cases of step 5: `verified` → go to item 5;
   `pending` GCE row that the user started → reuse its `id` and its folder; `revoked` → stop and
   ask.
3. **Create.** `create_cloud_account(slug, cloud="GCE", regions=[...] or omit)`. Pass no
   `expected_native_id` (Multicloud makes the project ID) and no `enable_opt_in_regions`,
   `new_account_email` or `location`: the tool refuses them for GCE. Note `account.id` and the
   project ID.
4. **Connect** (Terraform only). The person saves `terraform` as `multicloud.tf` in a new folder
   and keeps that folder (rule 5). They replace the two `REPLACE-WITH-…` lines (step 5) with the
   values of item 1. With an organization, they run the step 6 checks in that folder now, before
   the plan. They sign in with `gcloud auth application-default login`. In that folder they
   run `export TF_VAR_multicloud_connect_token=<connect_token>`, `terraform init` (or `tofu`),
   `terraform plan`, and, after they read the plan (step 7 says what it creates),
   `terraform apply`. The apply errors of step 8 apply. A code that expired or was used (24 hours,
   single use): call `get_cloud_account_connect_link(slug, <id>)` for a new one.
5. **Verify.** `verify_cloud_account(slug, <id>)`.
   - Status `verified`: **Ready**.
   - Status `pending`: wait about a minute and verify again, up to 30 minutes in total; then report
     `waiting`.
   - Error 422 `VERIFY_FAILED`: show `code`, `message` and `details` (`missing`, `reason`)
     unchanged. Find the matching row in the step 8 table by meaning (`api:<service>`, the token
     exchange denials, `policy_version`), and give its fix to the person. Then verify again.
   - `approval_required` in `details` (`PROJECT_NOT_DEDICATED`): no tool accepts it. Follow the
     step 8 row; an organization owner decides, signed in with SSO.

**Disconnect** has no MCP tool. The organization owner disconnects first (**Disconnect** below, or
the console). Then the person runs `TF_VAR_multicloud_connect_token=unused terraform destroy` in the
folder, after its own yes: it deletes the whole project.

## Step 1: Check the tools

Run these and report what is missing, with the install line:

| Check | If missing |
|---|---|
| `mctl --version` (0.28.0 or later) | `uv tool install multicloud-cli` (or `pipx install multicloud-cli`); skill `multicloud-workstation` installs every tool |
| `tofu version` or `terraform version` (1.6 or later; `mctl` uses `tofu` when both exist) | OpenTofu: https://opentofu.org/docs/intro/install/ |
| `curl --version` | The module posts to Multicloud with `curl`. Install it with the system package manager. |
| `gcloud --version` | Google Cloud CLI: https://cloud.google.com/sdk/docs/install (macOS: `brew install --cask gcloud-cli`). |
| `gcloud auth list --filter=status:ACTIVE --format="value(account)"` | Prints nothing: the user runs `gcloud auth login` in their own terminal (add `--no-launch-browser` on WSL, SSH or a container). |

On Windows, run every command inside WSL (`wsl.exe -d <wsl_distro> -- bash -lc '…'`), and make the
connection folder in the WSL home folder, never under `/mnt/c` (see skill `multicloud-workstation`).

**Two Google logins.** `gcloud` commands use the `gcloud auth login` account. Terraform uses the
application default login. Both must be the same Google account, because step 4 checks the roles
of the `gcloud` account. Tell the user the account that `gcloud auth list` shows, then ask them to
run this in their own terminal, with that account, and tell you when done:

```bash
gcloud auth application-default login
```

(`--no-launch-browser` on WSL, SSH or a container.) You cannot see which account the application
default login uses, so ask the user to confirm it. Never read its file.

## Step 2: Check the Multicloud sign-in

Run `mctl auth status`.

- `The sign-in works.` (signed in with the company account) or `The key works.` (API key): continue.
- Not signed in, or the API refused it: ask the user to sign in themselves, in their own
  terminal, then tell you when done:
  `mctl auth login --no-browser`. It prints a link and a code; they open the link in any browser,
  sign in as on multicloud.io, and enter the code.
  Or with an API key instead of the company account: on multicloud.io, Account → API keys →
  New key, select **Infrastructure** (if there is no Infrastructure box, Multicloud support
  creates the key), then `mctl auth login --org <org-id> --api-key`. It asks for the key and
  hides it.
  Then run `mctl auth status` again.

`mctl auth status` prints `Organizations:` with the organization IDs of the sign-in. With one
organization, no `--org` is needed. With several, ask the user which one, and add `--org <org-id>`
to every `mctl` command. Do not guess it. Only an organization owner, a member with **Cloud accounts** (`infra`) access, or an Infrastructure API key
can connect a cloud account.

## Step 3: Get the two values

The new project needs a **billing account** and, in a company, a **parent** (the folder or the
organization that holds the project). Neither value is secret, and Multicloud does not receive
them: they stay in `multicloud.tf`.

- Billing account: `gcloud billing accounts list --filter=open=true`. The ID looks like
  `012345-6789AB-CDEF01`. More than one: the user picks.
- Parent: `gcloud organizations list`. No organization (a personal Google account): there is no
  parent; skip the parent and the organization policy checks below. With an organization:
  `gcloud resource-manager folders list --organization=<org-number>`. A folder only for Multicloud
  is best. Write the parent as `folders/<number>` or `organizations/<number>`.
- Regions: the default is every region. Pass `--region` (once for each region, GCP names such as
  `us-central1`) only when the user names regions to limit Multicloud to.

## Step 4: Pre-check the roles (before create)

The Google account of the apply needs two roles:

- `roles/billing.user` (Billing Account User) on the billing account. `roles/billing.admin` also
  works.
- `roles/resourcemanager.projectCreator` (Project Creator) on the parent. Without an organization,
  no role is needed.

Read the policies with the account from step 1 (`<user>`, for example `ana@example.com`):

```bash
gcloud billing accounts get-iam-policy <billing-id> \
  --flatten="bindings[].members" --filter="bindings.members:<user>" --format="value(bindings.role)"
gcloud resource-manager folders get-iam-policy <folder-number> \
  --flatten="bindings[].members" --filter="bindings.members:<user>" --format="value(bindings.role)"
```

For an organization parent, use `gcloud organizations get-iam-policy <org-number>` with the same
flags.

Read the result with care:

| Result | Tell the user |
|---|---|
| The expected role is listed | OK. |
| Another role is listed, or nothing | "Not found on this resource." The role can come from a group, or be inherited from the organization or a parent folder: this check does not see those. Not a blocker: show the fix and ask the user whether they have the role another way. |
| `PERMISSION_DENIED` on `get-iam-policy` | The user cannot read the policy. That does not prove the role is missing. Same as the row above. |

The fix, for the user's Google Cloud administrator (print it, do not run it):

```bash
gcloud billing accounts add-iam-policy-binding <billing-id> --member="user:<user>" --role="roles/billing.user"
gcloud resource-manager folders add-iam-policy-binding <folder-number> --member="user:<user>" --role="roles/resourcemanager.projectCreator"
```

(For an organization: `gcloud organizations add-iam-policy-binding <org-number> …` with the same
flags.)

## Step 5: Find or create the connection

Run `mctl cloud-account list`.

- A GCE account with status `verified`: run `mctl cloud-account verify <n> --wait` and go to step 8
  (the user may only want the check).
- A GCE account with status `pending` that the user started: find its folder (the one with
  `multicloud.tf` whose `account_row_id` is that number). Ask the user if you cannot find it.
  Continue at step 6 in that folder.
- Status `revoked`: that project was disconnected on purpose. Do not re-connect it on your own.
  Ask the user; a re-connect is a new `create` (a new project).
- Nothing to reuse: `create` writes `multicloud.tf` into the current directory, and a shell can
  lose its directory between commands, so make the folder and create in one command:

  ```bash
  mkdir multicloud-gcp-<name> && cd multicloud-gcp-<name> && mctl cloud-account create --cloud GCE [--region <region> ...]
  ```

  Pass no `--account`, `--opt-in-regions` or `--allow-quota-requests`: for GCE, `mctl` refuses
  them (Multicloud chooses the project ID and files no Google Cloud quota request). It prints
  `Cloud account <n> created for GCP project mc-<10 characters>. Wrote multicloud.tf.` Note `<n>`,
  the project ID and the absolute path of the folder (`<dir>`). Pass `--dir <dir>` to every
  `apply` below.

**Fill in the two values.** `multicloud.tf` has two placeholder lines:

```hcl
  billing_account     = "REPLACE-WITH-YOUR-BILLING-ACCOUNT-ID"
  parent              = "REPLACE-WITH-folders/NUMBER-OR-organizations/NUMBER"
```

Replace them with the values of step 3. Without an organization, delete the `parent` line. Change
nothing else in the file. Show the user the two changed lines.

## Step 6: Pre-check the organization policies (after create, before the plan)

Skip this step without an organization. The new project inherits the policies of the parent, so
read the effective policy on the parent. First get the AWS account of Multicloud from the file:

```bash
grep identity_account_id multicloud.tf
```

Then, for a folder parent (for an organization: `--organization=<org-number>`):

```bash
gcloud org-policies describe iam.workloadIdentityPoolAwsAccounts --folder=<folder-number> --effective
gcloud org-policies describe iam.workloadIdentityPoolProviders --folder=<folder-number> --effective
gcloud org-policies describe gcp.resourceLocations --folder=<folder-number> --effective
gcloud org-policies describe compute.vmExternalIpAccess --folder=<folder-number> --effective
```

Read each `spec.rules` (no rules, or no policy, means the Google default: allowed). The field names
below are those of the Organization Policy API (`allowAll`, `denyAll`, `values.allowedValues`,
`values.deniedValues`); if the output looks different, show it to the user and let them decide.

| Constraint | Blocks the setup when | Fix (for the user's Google Cloud administrator) |
|---|---|---|
| `iam.workloadIdentityPoolAwsAccounts` | `denyAll: true`, or `allowedValues` without the `identity_account_id`, or `deniedValues` with it | Allow the AWS account `<identity_account_id>` on the folder (or an exception for the Multicloud folder). |
| `iam.workloadIdentityPoolProviders` | `denyAll: true`, or `allowedValues` without `https://sts.amazonaws.com` (the value for an AWS provider), or `deniedValues` with it | Allow `https://sts.amazonaws.com` on the folder. |
| `gcp.resourceLocations` | `allowedValues` or `deniedValues` exclude regions that the user wants | Not a setup blocker. Tell the user: Multicloud can use only the allowed regions. Limit the connection to them with `--region`, or the administrator allows more. |
| `compute.vmExternalIpAccess` | `denyAll: true` or a list of allowed instances | Not a setup blocker. Tell the user: this policy limits which machines Multicloud can create in the project. The administrator decides. |

`PERMISSION_DENIED` on `describe`: the user cannot read the policy. Tell the user that the check
did not run, and continue: an apply that hits a policy stops with an error that names the
constraint (step 8). If you cannot read the output, show it to the user.

If the first two constraints show `denyAll: true`, or a list that clearly excludes the value, stop
before the plan: an apply would create the project and then fail on the identity pool. Report
`status=blocked who=gcp-admin`, with the fix for the administrator (print it, do not run it; use
`--organization=<org-number>` for an organization):

```bash
gcloud resource-manager org-policies allow constraints/iam.workloadIdentityPoolAwsAccounts <identity_account_id> --folder=<folder-number>
gcloud resource-manager org-policies allow constraints/iam.workloadIdentityPoolProviders https://sts.amazonaws.com --folder=<folder-number>
```

A result you cannot read with certainty is not a stop: show it to the user and let them decide.

## Step 7: Plan, ask, apply

```bash
mctl cloud-account terraform apply <n> --dir <dir> --plan-only
```

Read the plan and tell the user, in a few lines, what it creates in their Google Cloud:
the project `mc-<…>` linked to their billing account (in the parent), six enabled APIs (`sts`,
`iamcredentials`, `compute`, `iam`, `cloudresourcemanager`, `logging`), a workload identity pool
`mc-pool-<suffix>` with an AWS provider `mc-aws-<suffix>` that trusts only Multicloud's AWS
account, the service account `mc-provisioner-<suffix>` (no key), the custom role
`multicloudProvisioner_<suffix>` and some predefined roles in the new project only.
`terraform_data.connect` is the step that tells Multicloud the access exists: on a first apply it
is created, on a later apply it is replaced (each apply gets a new connect code). Both are
expected. Report anything else the plan changes or destroys. A plan that **destroys**
`google_project` deletes the project: stop and ask.

Then ask: "Create this new Google Cloud project for Multicloud, billed to <billing-id>?" Only after
a clear yes:

```bash
mctl cloud-account terraform apply <n> --dir <dir> --yes
```

This issues the connect code, runs the apply (a new project takes two to five minutes), and waits
for the check (up to 15 minutes by default). Do not interrupt it. If your command tool has a time
limit below 20 minutes, add `--timeout 300`: when the wait ends first, it exits 5, and you
continue with `mctl cloud-account verify <n> --wait --timeout 300`. Repeat it while it exits 5, up
to 30 minutes in total, then report "still pending". A new verify needs no new question; a new
apply does.

## Step 8: Report the result

The last lines of `apply` (or of `mctl cloud-account verify <n> --wait`) say what follows.
`Verification failed` comes with a `Reason:` line, a `Missing permissions:` list, or both.

**The check (verify)**, in the order Multicloud runs it: sign-in through the identity pool, the
project, the permissions, then (first check only) an empty-project check.

| Output | Tell the user | Next |
|---|---|---|
| `Ready: GCP project <id> is connected (policy version <v>).` (exit 0) | The project is ready. | Done. Create a pool to use it. |
| `Pending: …` (exit 5) | Google has not made the new access work yet. Normal for some minutes after the apply. | `mctl cloud-account verify <n> --wait` again later. |
| `Reason:` `invalid_grant`, `unauthorized_client`, `invalid_target`, `access_denied`, `PERMISSION_DENIED` or `UNAUTHENTICATED` | Multicloud cannot sign in through the identity pool. Right after the apply, Multicloud retries this by itself for about 15 minutes. Later, someone changed or deleted the pool, the provider or the service account binding. | Within 15 minutes of the apply: wait, verify again. Later: offer to apply again (step 7, a new question). |
| `Missing permissions:` with `api:<service>` (for example `api:iamcredentials.googleapis.com`) | That API is off in the project. | Offer to apply again (step 7, a new question): the module enables six APIs. If it stays off, an organization policy may block the API: the administrator checks. |
| `Missing permissions:` with permission names (for example `compute.instances.create`) | A role of the service account is missing. Someone changed the roles, or a policy blocks one. | Offer to apply again (step 7, a new question). The same list again: the user's Google Cloud administrator checks the project's IAM and organization policies. |
| `Missing permissions:` with `policy_version>=<v>` | The module in `multicloud.tf` is older than Multicloud needs. | Offer to change the module `version` in `multicloud.tf` to the version that `create` writes today (`1.0.1`) and apply again (a new question). |
| `Reason: project mismatch: …`, `Reason: pool project mismatch`, or `IDENTITY_MISMATCH` | The file or the state no longer matches the project Multicloud chose. | Do not change `project_id`. Find the original folder (rule 5) and apply again with the unchanged file. |
| `Reason: invalid permission: …` | Multicloud asks for a permission that Google does not know. A Multicloud problem. | Stop. The user contacts Multicloud support with the line. |
| `PROJECT_NOT_DEDICATED: created before connect` or `PROJECT_NOT_DEDICATED: VMs exist` | The project is older than the connection, or machines already run in it, so it is also used for other work. It waits for an approval. | Recommended: delete those machines, or make a new connection (step 5). To connect it anyway, the **organization owner** runs `mctl cloud-account accept-shared-account <n>` in their own terminal and types the GCP project ID (never run it for them). |
| `CONNECT_BODY_INVALID` | The connect call came from a file that `mctl` did not write. | Use the `multicloud.tf` of `mctl cloud-account create --cloud GCE`. |
| `CONNECT_TOKEN_GONE` | The code expired or was used. | Run step 7 again; apply gets a new code. |
| An `Error:` line and exit 3 | The sign-in may not connect cloud accounts. | An organization owner adds **Cloud accounts** (`infra`) access to the member on the Members page, or signs in, or the user stores an Infrastructure key (step 2). |

**The apply (Terraform errors, before any check).** Quote the `Error:` line. Match by meaning: the
wording of Google and Terraform errors changes between versions. Then:

| Error contains | Cause | Next |
|---|---|---|
| `could not find default credentials` | No application default login. | The user runs `gcloud auth application-default login` (step 1), then step 7 again. |
| `resourcemanager.projects.create`, or a 403 on `google_project` | The login lacks Project Creator on the parent. | Step 4 fix, by the administrator. Then step 7 again. |
| `billing.resourceAssociations.create`, or a 403 on the billing link | The login lacks Billing Account User. | Step 4 fix, by the administrator. Then step 7 again. |
| A billing error that names a quota or a limit | The billing account has reached its limit of linked projects. | The user asks Google Cloud billing support for more, or picks another billing account (edit `billing_account`). |
| `constraints/iam.workloadIdentityPoolAwsAccounts` or `constraints/iam.workloadIdentityPoolProviders` | An organization policy blocks the identity pool. | Step 6 fix, by the administrator. Then step 7 again (the project from the first apply stays in the state; do not delete it). |
| `constraints/gcp.resourceLocations` | An organization policy blocks a location. | The administrator allows it, or the user limits `regions`. |
| `A Project ID … already exists` (or HTTP 409 on `google_project`) | The project exists, but this folder's state does not know it. | Find the folder with the state (rule 5). Do not change `project_id`. |
| `post-back failed (HTTP status: …)` | The access exists, but the module could not reach Multicloud. | Check the network to the Multicloud API, then offer to apply again (step 7, a new question): it posts again with a new code. Never run the printed `mctl cloud-account connect` yourself (rule 2); the user may run it in their own terminal after `mctl cloud-account token <n>`. |
| A prompt for `var.multicloud_connect_token`, or `No value for required variable` | Terraform ran without `mctl`. | Run it only through `mctl cloud-account terraform apply`. |
| Any other error | Quote the error line. | Do not retry more than once without the user. |

`mctl cloud-account show <n>` gives the details (status, project, regions, policy version, last
check) if the user asks.

## Disconnect

Only on an explicit request, and in this order. Show the exact commands and the target first. The
user's clear request is the approval for step 1; step 2 deletes the project, so it needs its own
yes that names the project ID.

1. The user deletes the pools that use the project. Then run
   `mctl cloud-account disconnect <n> --wait --yes` (needs the organization owner's sign-in, not an
   API key; `--yes` only after the user's clear yes, because your shell has no terminal).
   Multicloud stops using the project. Wait for the status `revoked`; report any `leftovers` it
   lists.
2. Then, in the connection folder, after a yes for "Delete the Google Cloud project `<id>` with
   everything in it?":
   `TF_VAR_multicloud_connect_token=unused tofu destroy` (or `terraform destroy`). The variable has
   no default, so a bare `destroy` asks for it; the module uses the token only when it connects, so
   any value works. Google keeps a deleted project recoverable for 30 days.

A `destroy` before step 1 can leave Multicloud's records pointing at a deleted project.

## Hand back

End with one line, so an onboarding flow can continue (IDs and states only):

```text
MULTICLOUD-RESULT skill=multicloud-connect-google-cloud status=<done|waiting|blocked|failed> cloud_account_id=<n> gcp_project_id=<id> connection_dir=<absolute path> [who=<owner|gcp-admin|multicloud-contact>]
```

`waiting`: still pending. `blocked`: `who=owner` (exit 3 or `PROJECT_NOT_DEDICATED`),
`who=gcp-admin` (a role or an organization policy), `who=multicloud-contact` (a Multicloud
problem). Add `who=` only with `status=blocked`. The line has no quota fields on purpose:
Multicloud files no Google Cloud quota request (`create` refuses
`--allow-quota-requests` for GCE).
