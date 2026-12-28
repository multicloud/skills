---
name: multicloud-connect-azure
description: Use when someone wants to connect an Azure subscription to Multicloud, give Multicloud access to Azure, onboard Azure onto Multicloud, check whether a connected Azure subscription is ready, or fix a "Verification failed", "missing permissions", "provider:Microsoft.*", AADSTS, RequestDisallowedByAzure or SkuNotAvailable problem on a Multicloud Azure account. Drives the mctl CLI, the Azure CLI (az) and OpenTofu/Terraform on the user's machine, or the Multicloud MCP cloud-account tools when the agent has no shell.
---

# Connect an Azure subscription to Multicloud

Multicloud runs machines in the customer's own Azure subscription. To allow that, a public
Terraform module creates one managed identity with federated credentials (no secret, no
certificate, no key) and a custom role in the subscription, and Multicloud checks it. You do this
for the user with the `mctl` CLI, `az` and their own Azure login. The result is one line:
**Ready**, or the exact blocker and its fix.

Most Azure problems (a missing role, a location that takes no new customers, a new subscription
with almost no capacity) show only after a failed apply or an empty pool. This skill checks them
before the apply (step 4).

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
   `output`, `show` or `state` in the connection folder: `mctl` runs Terraform for you. For the
   same reason, never run `mctl cloud-account connect`: it needs the code.
   The same holds for Azure secrets: never ask for, read, print or export Azure credential
   material. For example: never read files under `~/.azure/` (the token cache, `msal_*`), never
   run `az account get-access-token`, and never make a client secret or a certificate. The user
   signs in (`az login`) themselves.
   On the **MCP path** (no shell, below) the tools return the code: follow the code rule there.
3. **Ask before every apply.** Show what the plan creates, ask one yes/no question, and run
   `apply --yes` only after a clear yes. A yes covers one apply.
4. **One connection per subscription.** Run `mctl cloud-account list` before `create`. If the
   subscription is listed, use that number and its folder. Never `create --force`.
5. **Keep the folder.** The folder with `multicloud.tf` holds the Terraform state of the identity.
   Never delete it, never move the state, never run `destroy` unless the user asks to disconnect.
6. **Dedicated subscription first (policy).** Prefer a **new subscription made only for
   Multicloud**. Do not connect a subscription that already holds other work unless the user has
   heard this warning and explicitly approves it:
   > Warning: this subscription would get a Multicloud identity and role that can start and stop
   > virtual machines, change networks and request quota. Existing workloads share the
   > subscription, its quotas and its bill. Removing the connection later means `destroy` of the
   > identity. Option: a new subscription, which keeps Multicloud apart from your current work.

   Ask one question: "Use a new dedicated subscription (recommended), or connect the existing
   subscription `<id>` after this warning?" Record `azure_subscription_choice=new|existing`, and
   `azure_existing_approved=yes` only on an explicit yes. A "yes" to another question is not an
   approval. No approval: stop with `status=blocked who=user`.
7. **The checks only read.** Every `az` command in step 4 reads. Do not assign a role, register a
   provider, or change a policy for the user without a separate yes. Print the fix.

## MCP path (an agent with no shell)

Use this path only when you cannot run commands on the user's machine (for example a chat client
that has the Multicloud MCP server and no shell), or when the user asks for it. With a shell, use
`mctl` (step 1 onward): there the connect code never shows. If the server does not list
`list_cloud_accounts`, this path is not available: use `mctl`, or ask the user to update the
Multicloud connector. Azure has no console link: the person runs the Terraform.

**The code rule on this path.** `create_cloud_account` and `get_cloud_account_connect_link` return
the connect code (`connect_token`). Show it once, only to the person who runs the Terraform, inside
the `export` command. Never write it into a file, a commit, a note, the ledger or the hand-back
line, and never repeat it later. Each `get_cloud_account_connect_link` call makes a new code; the
old one stops working. Rules 1, 3, 4, 5, 6 and 7 hold. No tool approves: a person runs the Terraform
with their own Azure sign-in.

**Sign-in.** The writes need a person with `infra` access signed in to the connector (an organization
owner, or a member with **Cloud accounts** access), or an API key with the **Infrastructure** (`infra`) scope; `org:read` reads only. A 403 names the missing scope. The
user sets the key in their client, never in the chat (rule 1). `slug` is the organization slug:
from `create_organization`, or ask the user.

1. **Pre-checks by the person.** You cannot run `az`. Give the person the commands of step 4
   (roles, existing VMs, resource providers, quota and sizes per location) to run in their own
   terminal. They tell you the result; you give the fix from that step and agree the location
   with them (step 4d).
2. **Find.** `list_cloud_accounts(slug)`. Use the cases of step 3: `verified` → go to item 5; a
   row for the same subscription → reuse its `id` and its folder; `revoked` → stop and ask.
   Rule 6 (dedicated subscription) holds before item 3.
3. **Create.** `create_cloud_account(slug, cloud="AZURE", expected_native_id="<subscription-id>",
   location="<location>", regions=[...] or omit)`. `expected_native_id` (a GUID) and `location` are
   required: `location` is the location of the Multicloud identity, the same value as `mctl`'s
   `--location`, and the tool writes it into the snippet with the `azurerm` provider block. Pass
   no `enable_opt_in_regions` or `new_account_email`. The tools cannot record the quota-request
   choice of step 5: tell the user that an organization owner allows it later
   (`mctl cloud-account quota allow <n>`). Note `account.id`.
4. **Connect** (Terraform only). The person runs `az login` as an Owner of the subscription, saves
   `terraform` as `multicloud.tf` in a new folder and keeps that folder (rule 5). In that folder
   they run `export TF_VAR_multicloud_connect_token=<connect_token>`, `terraform init` (or `tofu`),
   `terraform plan`, and, after they read the plan (step 6 says what it creates),
   `terraform apply`. The apply errors of step 7 apply. A code that expired or was used (24 hours,
   single use): call `get_cloud_account_connect_link(slug, <id>, location="<same location>")`
   for a new snippet and code.
5. **Verify.** `verify_cloud_account(slug, <id>)`.
   - Status `verified`: **Ready**. Show the `quota` steps of the answer.
   - Status `pending`: wait about a minute and verify again, up to 30 minutes in total; then report
     `waiting`. `AADSTS70021` in the first minutes is part of this wait.
   - Error 422 `VERIFY_FAILED`: show `code`, `message` and `details` (`missing`, `reason`)
     unchanged. Find the matching row in the step 7 table by meaning (`AADSTS…`, `provider:<ns>`,
     missing actions, `policy_version`), and give its fix to the person. Then verify again.
   - `approval_required` in `details` (`SUBSCRIPTION_NOT_DEDICATED`): no tool accepts it. An
     organization owner decides, signed in with SSO (step 7 row).

**Disconnect** has no MCP tool. The organization owner disconnects first (**Disconnect** below, or
the console). Then the person runs `TF_VAR_multicloud_connect_token=unused terraform destroy` in the
folder, after its own yes.

## Step 1: Check the tools

Run these and report what is missing, with the install line:

| Check | If missing |
|---|---|
| `mctl --version` (0.28.0 or later) | `uv tool install multicloud-cli` (or `pipx install multicloud-cli`); skill `multicloud-workstation` installs every tool. Older: `pipx upgrade multicloud-cli`. |
| `tofu version` or `terraform version` (1.10 or later; `mctl` uses `tofu` when both exist) | OpenTofu: https://opentofu.org/docs/intro/install/. An older version: stop and ask the user to upgrade. |
| `curl --version` (7.76 or later) | The module posts to Multicloud with `curl`. Upgrade it with the system package manager. |
| `az version` | Azure CLI: https://learn.microsoft.com/cli/azure/install-azure-cli (macOS: `brew install azure-cli`). |

On Windows, run every command inside WSL (`wsl.exe -d <wsl_distro> -- bash -lc '…'`), and make the
connection folder in the WSL home folder, never under `/mnt/c` (see skill `multicloud-workstation`).
The module needs `/bin/sh`.

**Azure sign-in.** Run:

```bash
az account show --query "{subscription:id, name:name, tenant:tenantId, user:user.name}" -o table
```

- An error (`Please run 'az login'`): the user runs `az login` in their own terminal (on WSL, SSH
  or a container: `az login --use-device-code`; several tenants: `--tenant <tenant-id>`) and tells
  you when done.
- Find the subscription: `az account list --query "[].{subscription:id, name:name, tenant:tenantId}" -o table`.
  The user picks the subscription to connect. Its ID is a GUID such as
  `0f1e2d3c-4b5a-6978-8796-a5b4c3d2e1f0`. Not listed: the login has no access to it; the user signs
  in with another account or tenant.

Terraform does not use the default subscription: `multicloud.tf` names it. Most `az` commands
below take `--subscription <id>` or a `--scope` with the subscription. Only `az vm list-skus` has
neither: it reads the default subscription (the one `az account show` prints). If that is another
subscription, ask before `az account set --subscription <id>` (it changes the user's default), or
skip the size check.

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

## Step 3: Find the connection

Run `mctl cloud-account list`.

- The subscription is listed with status `verified`: run `mctl cloud-account verify <n> --wait` and
  go to step 7 (the user may only want the check).
- Listed with status `pending`: find its folder (the one with `multicloud.tf` whose
  `account_row_id` is that number). Ask the user if you cannot find it. Go to step 6.
- Status `revoked`: **stop and ask.** Run `mctl cloud-account show <n>` and read the `Reason:` line
  to the user. A revoked account was disconnected on purpose; re-connecting needs the
  organization owner's decision and the user's explicit yes, after the warning in rule 6. A
  re-connect is a new `create` in a new folder.
- Not listed: step 4.

## Step 4: Pre-check (before create)

Run all four checks, then show the user one short table: check, result, fix. A red row with "stop"
stops before `create`.

**a. Roles of the login.** The apply creates a role and assigns it, so the login must be **Owner**
of the subscription, or hold both **User Access Administrator** and **Contributor**.

```bash
az ad signed-in-user show --query id -o tsv
az role assignment list --assignee <object-id> --scope /subscriptions/<id> --include-inherited --include-groups --query "[].roleDefinitionName" -o tsv
```

| Result | Tell the user |
|---|---|
| `Owner`, or both `User Access Administrator` and `Contributor` | OK. |
| Only `Contributor`, or neither | Stop. Contributor cannot create role assignments. The user's Azure administrator assigns the role (print it, do not run it): `az role assignment create --assignee <object-id> --role "User Access Administrator" --scope /subscriptions/<id>`. With Privileged Identity Management (PIM), the role may only be *eligible*: the user activates it first in the Azure portal. |
| `az ad signed-in-user show` fails (a service principal login, or no Microsoft Graph access) | The check did not run. Ask the user which role they have, and continue only on Owner or User Access Administrator + Contributor. |

**b. Other work in the subscription (rule 6).**

```bash
az vm list --subscription <id> --query "length(@)" -o tsv
```

Not `0`: the subscription holds virtual machines. Multicloud's first check will report
`SUBSCRIPTION_NOT_DEDICATED`. Give the rule 6 warning now and ask the rule 6 question.

**c. Resource providers.** The provider block in `multicloud.tf` registers four namespaces.

```bash
for ns in Microsoft.Compute Microsoft.ManagedIdentity Microsoft.Network Microsoft.Quota; do
  printf '%s ' "$ns"; az provider show --namespace "$ns" --subscription <id> --query registrationState -o tsv
done
```

`Registered` is OK. `NotRegistered` is usually not a blocker: the apply registers it. Registering needs
the action `Microsoft.*/register/action`. Owner and Contributor normally have it (check a asks for
one of them; User Access Administrator alone does not). A custom role, an Azure Policy or a deny
assignment can still block it: then the apply fails with `MissingSubscriptionRegistration`
(step 7). Tell the user that the apply registers
those namespaces, and that Terraform never unregisters them.
The apply needs all four. Verify checks only Compute, Network and Quota (the `provider:` rows in
step 7): `Microsoft.ManagedIdentity` matters only to the apply, which creates the identity. A
missing registration there shows as an apply error (`MissingSubscriptionRegistration`, step 7).

**d. Locations and capacity.** Two values to choose:

- `--location`: where the identity's resource group lives. One location. It does not limit where
  Multicloud runs machines.
- `--region` (optional, repeat): the locations Multicloud may use. Default: every location. The
  user can change them later with `mctl cloud-account set-regions <n> <location> ...`.

Known (live test, 2026-11-13; it changes over time): `westeurope` refused new customers
(`RequestDisallowedByAzure`); `northeurope` had no capacity for small sizes (`SkuNotAvailable`);
`swedencentral`, `germanywestcentral` and `centralus` worked. A new subscription had 10 vCPU and
3 spot vCPU per location, and 0 for the v5 families. Recommend `--location swedencentral` unless
the user has a reason for another.

For each location the user wants (at most 5), read the quota and the small sizes it can get:

```bash
az vm list-usage --location <location> --subscription <id> --query "[?name.value=='cores' || name.value=='lowPriorityCores'].{quota:name.value, used:currentValue, limit:limit}" -o table
az vm list-skus --location <location> --resource-type virtualMachines --size Standard_D2 --query '[?length(restrictions)==`0`].name' -o tsv
```

| Result | Tell the user |
|---|---|
| `lowPriorityCores` limit 3 or less | Spot capacity is very small: one small spot machine at most. Multicloud uses spot by default. Higher quota: allow quota requests (step 5), or the user asks in the Azure portal (Quotas). |
| `list-skus` prints no size | No small `Standard_D2…` size is free of restrictions there. Pick another location. |
| An error that names the location | Not a valid name: `az account list-locations --query "[].name" -o tsv` lists them. |

Azure can still refuse a location that passed these checks (`RequestDisallowedByAzure`). Only the
apply shows it; step 7 has the fix.

**Policies (advice only).** Azure Policy can block creates. List the assignments that apply:

```bash
az policy assignment list --scope /subscriptions/<id> --disable-scope-strict-match --query "[].displayName" -o tsv
```

Names such as "Allowed locations", "Not allowed resource types" or "Allowed virtual machine size
SKUs" can block Multicloud. Tell the user; their Azure administrator decides. An empty list is OK.

## Step 5: Create the connection

Ask: "Allow Multicloud to request higher Azure quotas in this subscription later, after you approve
each request?" (recommend yes: a new subscription has almost no spot quota; the CLI's own default
is no). Only an organization owner can allow it. Yes: pass `--allow-quota-requests`; no: pass
`--no-allow-quota-requests`. Always pass one: your shell has no terminal, and without a flag
`mctl` takes no. The user can change it later with `mctl cloud-account quota allow <n>` or
`mctl cloud-account quota revoke <n>`.

`create` writes `multicloud.tf` into the current directory, and a shell can lose its directory
between commands, so make the folder and create in one command:

```bash
mkdir multicloud-azure-<name> && cd multicloud-azure-<name> && mctl cloud-account create --cloud AZURE --account <subscription-id> --location <location> [--region <location> ...] <--allow-quota-requests | --no-allow-quota-requests>
```

Do not pass `--opt-in-regions` or `--new-account-email`: they are AWS only, and `mctl` refuses
them. It prints `Cloud account <n> created for Azure subscription <id>. Wrote multicloud.tf.` Note
`<n>` and the absolute path of the folder (`<dir>`). Pass `--dir <dir>` to every `apply` below.

`multicloud.tf` starts with a `provider "azurerm"` block for the subscription, with the lines
`resource_provider_registrations = "none"` and `resource_providers_to_register = [...]`. The user
changes nothing in the file.

## Step 6: Plan, ask, apply

```bash
mctl cloud-account terraform apply <n> --dir <dir> --plan-only
```

Read the plan and tell the user, in a few lines, what it creates in their subscription: the
resource group `mc-identity-<suffix>` in `<location>`, the managed identity
`mc-provisioner-<suffix>`, one federated credential for each Multicloud broker role (1 to 4), the
custom role `MulticloudProvisioner-<suffix>` (compute, network and quota actions; it cannot attach
an identity to a virtual machine) and its assignment to the identity at the subscription.
`terraform_data.connect` is the step that tells Multicloud the identity exists: on a first apply it
is created, on a later apply it is replaced (each apply gets a new connect code). Both are
expected. Report anything else the plan changes or destroys. The plan must not show
`azurerm_resource_provider_registration` resources: if it does, the file uses module 1.0.0 (see
the upgrade in step 7).

Then ask: "Apply this to Azure subscription <id>?" Only after a clear yes:

```bash
mctl cloud-account terraform apply <n> --dir <dir> --yes
```

This issues the connect code, runs the apply, and waits for the check (up to 15 minutes by
default). Do not interrupt it. If your command tool has a time limit below 20 minutes, add
`--timeout 300`: when the wait ends first, it exits 5, and you continue with
`mctl cloud-account verify <n> --wait --timeout 300`. Repeat it while it exits 5, up to 30
minutes in total, then report "still pending". A new verify needs no new question; a new apply
does.

## Step 7: Report the result

The last lines of `apply` (or of `mctl cloud-account verify <n> --wait`) say what follows.
`Verification failed` comes with a `Reason:` line, a `Missing permissions:` list, or both.

**The check (verify)**, in the order Multicloud runs it: sign-in through the federated credential,
the subscription and its tenant, the resource providers, the role's actions, then (first check
only) an empty-subscription check.

| Output | Tell the user | Next |
|---|---|---|
| `Ready: Azure subscription <id> is connected (policy version <v>).` (exit 0) | The subscription is ready. | Done. Create a pool to use it. |
| `Pending: …` (exit 5) | Azure has not made the new identity or role usable yet. Normal for some minutes after the apply. | `mctl cloud-account verify <n> --wait` again later. |
| `Reason: AADSTS70021` | No federated credential matches yet. Right after the apply, Entra may still copy the credential (in a test the first sign-in, 90 seconds after the create, worked), and Multicloud retries by itself. Later, someone deleted or changed the credential. | Within 15 minutes of the apply: wait, verify again. Later: offer to apply again (step 6, a new question). |
| `Reason: AADSTS700212` | The credential's audience does not match this connection. Someone changed `audience` in `multicloud.tf` or the credential. | Use the file `mctl` wrote, unchanged, and apply again (step 6, a new question). The same reason again: Multicloud support. |
| `Reason: AADSTS<other number>` | Entra refused the sign-in for another reason, for example a tenant policy. | Quote the code. The user's Azure administrator reads https://login.microsoftonline.com/error?code=<number>. |
| `Reason: subscription mismatch` or `Reason: tenant mismatch` | The identity is not in the subscription or tenant of the connection. | Check `az account show` (step 1) against the subscription of the connection, then apply again from the original folder. |
| `Reason: ACCOUNT_DETAILS_INVALID` | The identity data that Multicloud received is not valid. | Offer to apply again (step 6). The same reason again: Multicloud support. |
| `Missing permissions:` with `provider:Microsoft.Compute`, `provider:Microsoft.Network` or `provider:Microsoft.Quota` | That resource provider is not registered in the subscription. | Check that the `provider "azurerm"` block has the `resource_providers_to_register` line, then apply again. Or, after a yes (it changes the subscription): `az provider register --namespace <namespace> --subscription <id> --wait`, then verify. |
| `Missing permissions:` with action names (for example `Microsoft.Compute/virtualMachines/write`) | The role misses actions, or its assignment is gone. Right after the apply, Azure may still copy the assignment. | Within 15 minutes: verify again. Later: offer to apply again (step 6, a new question). The same list again: a deny assignment or a policy of the administrator. |
| `Missing permissions:` with `policy_version>=<v>` | The module in `multicloud.tf` is older than Multicloud needs. | Upgrade the module (below), then apply again. |
| `SUBSCRIPTION_NOT_DEDICATED` | Virtual machines run in the subscription, so it is also used for other work. It waits for an approval. | Recommended: a new subscription. To connect it anyway, the **organization owner** runs `mctl cloud-account accept-shared-account <n>` in their own terminal and types the Azure subscription ID (never run it for them). |
| `IDENTITY_MISMATCH` | The identity of this apply differs from the one Multicloud recorded. | Apply again from the original folder with the unchanged file. |
| `CONNECT_TOKEN_GONE` | The code expired or was used. | Run step 6 again; apply gets a new code. |
| An `Error:` line and exit 3 | The sign-in may not connect cloud accounts. | An organization owner adds **Cloud accounts** (`infra`) access to the member on the Members page, or signs in, or the user stores an Infrastructure key (step 2). |

**The apply (Terraform errors, before any check).** Quote the `Error:` line. Match by meaning: the
wording of Azure and Terraform errors changes between versions. Then:

| Error contains | Cause | Next |
|---|---|---|
| `az login` (for example `Please run 'az login'`) | No Azure CLI sign-in, or it expired. | The user runs `az login` (step 1), then step 6 again. |
| `AuthorizationFailed` on `Microsoft.Authorization/roleDefinitions/write` or `roleAssignments/write` | The login cannot create roles. | Stop. Step 4a fix, by the administrator. Then step 6 again. |
| `RequestDisallowedByAzure` ("not accepting new customers") | Azure takes no new customers in the identity's location. | Ask the user to choose another location (step 4d). Change only the `location = "…"` line in `multicloud.tf` to it (the line `create` wrote from `--location`), then plan again (step 6). The plan replaces the empty `mc-identity-<suffix>` group in the new location: say so in the question. No new `create`. |
| `RequestDisallowedByPolicy` | An Azure Policy assignment blocks a create. | Quote the policy name. The user's Azure administrator decides. |
| `MissingSubscriptionRegistration` | A resource provider is not registered. | As the `provider:` row above. |
| `already exists - to be managed via Terraform this resource needs to be imported` for `/providers/Microsoft.…` | The file uses module 1.0.0, which manages the registrations. | Upgrade the module (below). |
| `post-back failed (HTTP status: …)` | The identity exists, but the module could not reach Multicloud. | Check the network to the Multicloud API, then offer to apply again (step 6, a new question): it posts again with a new code. Never run the printed `mctl cloud-account connect` yourself (rule 2); the user may run it in their own terminal after `mctl cloud-account token <n>`. |
| Any other error | Quote the error line. | Do not retry more than once without the user. |

**After Ready.**

| Symptom | Cause | Next |
|---|---|---|
| A pool stays without machines; its events show `SkuNotAvailable` | Azure has no capacity for those sizes in those locations. Not an access problem. | Step 4d checks on other locations, then `mctl cloud-account set-regions <n> <location> ...` (ask first; the list is the new full list). |
| `quota LOW` lines after verify | The subscription's quota is small (new subscriptions: 3 spot vCPU per location). | Quota requests by Multicloud (step 5 question), or the user asks in the Azure portal. |

**Upgrade a folder from module 1.0.0 to 1.0.1** (two applies, each with its own question; never
both changes in one apply):

1. In `multicloud.tf`, change the module `version` to `"1.0.1"` and `required_version` to
   `">= 1.10.0"`. Do not change the `provider "azurerm"` block yet. Plan and apply (step 6). The plan
   shows the four registrations as "forget" (OpenTofu) or "no longer managed" (Terraform), never as
   destroy.
2. Add `resource_providers_to_register = ["Microsoft.Compute", "Microsoft.ManagedIdentity", "Microsoft.Network", "Microsoft.Quota"]`
   to the `provider "azurerm"` block, below `resource_provider_registrations = "none"` (add that
   line too if it is missing). Plan and apply again. The plan shows no changes to the module
   resources.

If step 1 stops with `The Resource Provider "Microsoft.Compute" is automatically registered by
Terraform`, the provider line was added too early: remove it and start again at step 1.

`mctl cloud-account show <n>` gives the details (status, subscription, tenant, identity, regions,
policy version, last check) if the user asks.

## Disconnect

Only on an explicit request, and in this order. The agent runs these commands itself: the user's
clear request is the approval, and you show the exact commands and the target number first. Ask
again only when the target or the effect changes.

1. The user deletes the pools that use the subscription. Then run
   `mctl cloud-account disconnect <n> --wait --yes` (needs the organization owner's sign-in, not an
   API key; `--yes` only after the user's clear yes, because your shell has no terminal).
   Multicloud stops using the subscription and deletes the networks it made there. Wait for the
   status `revoked`; report any `leftovers` it lists.
2. Then, in the connection folder: `TF_VAR_multicloud_connect_token=unused tofu destroy` (or
   `terraform destroy`). The variable has no default, so a bare `destroy` asks for it; the module
   uses the token only when it connects, so any value works. It deletes the role assignment, the
   role, the credentials, the identity and its resource group. The subscription stays, and the
   resource providers stay registered. A `destroy` that waits long on `Microsoft.Compute`
   "Unregistering" means module 1.0.0: stop it, upgrade (above), then destroy.

A `destroy` before step 1 can leave machines running and billed that Multicloud can no longer reach.

## Hand back

End with one line, so an onboarding flow can continue (IDs and states only):

```text
MULTICLOUD-RESULT skill=multicloud-connect-azure status=<done|waiting|blocked|failed> cloud_account_id=<n> azure_subscription_id=<id> connection_dir=<absolute path> quota_low=<none|comma-separated quota LOW lines> quota_requests_allowed=<yes|no> [who=<owner|azure-admin|user|multicloud-contact>]
```

`waiting`: still pending. `blocked`: `who=owner` (exit 3 or `SUBSCRIPTION_NOT_DEDICATED`),
`who=azure-admin` (a role, a policy or a provider), `who=user` (rule 6 without approval),
`who=multicloud-contact` (a Multicloud problem). Add `who=` only with `status=blocked`.
