# cloud-accounts: symptom, checks, fix

This file covers connecting AWS, Azure and Google Cloud accounts to Multicloud: verify, degraded accounts, wrong credentials, regions, lost Terraform state, shared accounts and the pool errors `ACCOUNT_NOT_READY` and `CLOUD_NOT_CONNECTED`.
Placeholders: `<id>` is the cloud account number (from `mctl cloud-account list`), `<org-id>` is the organization slug, `<pool>` is the pool name, `<role-name>` is the AWS role name from the `Role:` line of `show`.
Several organizations: add --org <org-id> to every mctl line (SKILL.md Rule 4).
The texts match mctl 0.34.0. A line marked UNTESTED has not been run.
Cloud codes in commands: `AWS`, `GCE` (Google Cloud), `AZURE`. Never show, copy or paste a connect token. `mctl cloud-account terraform apply <id>` gets its own token and passes it to Terraform.

| Case | You see (first sign) | Door |
|---|---|---|
| S2 | Account status is not `verified`: `pending`, `degraded`, `revoked` | mctl, console, MCP |
| S40 | `Verification failed:` with `Missing permissions:` | mctl, MCP, console |
| S41 | `Pending: the role is not usable yet (...)`, exit 5 | mctl, MCP, console |
| S42 | `ACCOUNT_NOT_CONNECTED` or `This connect token is not valid any more.` | mctl, MCP, console |
| S43 | `account mismatch: expected X, got Y` (or subscription, tenant, project) | mctl, MCP |
| S44 | `ACCOUNT_HELD`: account already connected to a Multicloud organization | mctl, console |
| S45 | `The account is shared. An organization owner must accept it before it connects.` | mctl, console |
| S46 | `none of the allowed regions is enabled in the AWS account` | mctl, MCP |
| S47 | `set-regions` refused, or regions stay pending | mctl, MCP |
| S48 | Terraform folder or state lost; `multicloud.tf exists`; apply would create a second AWS account | mctl, Terraform |
| S49 | `mctl cloud-account terraform apply` fails or refuses | mctl, Terraform |
| S50 | Status `degraded`, `revoking` or `revoked` after it worked | mctl, console |
| S51 | Quick connect: link expired, stack did not complete | console, mctl |
| S52 | Google Cloud: `api:` disabled, organization policy, federation refused | mctl, gcloud |
| S53 | Azure: `provider:Microsoft.Compute`, `AADSTS` error, location or capacity | mctl, az |
| S54 | `ACCOUNT_NOT_READY` or `CLOUD_NOT_CONNECTED` on pool create | mctl, MCP |
| S55 | Disconnect or destroy is slow, refused or leaves items | mctl, Terraform |
| S56 | `cloud-account create` refused: usage error, 503 platform code | mctl, MCP |

---

## S2 Cloud account not verified

**You see**
- mctl: `mctl cloud-account list` shows STATUS `pending`, `degraded` or `revoked` instead of `verified`.
- mctl: `mctl cloud-account show <id>` prints `Status: pending`, `Status: degraded` plus a `Reason:` line, or `Status: revoked`.
- Console: the cloud account shows `Pending`, `Token expired`, `Degraded` or `Revoked`.
- A pool create fails with `ACCOUNT_NOT_READY` (409) or `CLOUD_NOT_CONNECTED` (see S54).
- MCP tools: `list_cloud_accounts`, `get_cloud_account`.

**Check**

```bash
mctl cloud-account list
mctl cloud-account show <id>
```

- good: STATUS `verified`; `show` prints `Status: verified (Ready)` and a recent `Last check`.
- bad: `pending`: the connection is not finished. Go to S41 (role not usable yet) or S42 (module not applied).
- bad: `degraded`: the last check failed; `show` prints a `Reason:` line. Go to S40 (missing permissions), S43 (wrong account), S50 (role stopped working).
- bad: `revoked`: the account is disconnected. Use another account or connect again (S55, S48).

**Cause**
The platform checks the role (AWS), the project (Google Cloud) or the identity (Azure) that the Terraform module made. The status is `verified` only when this check passes. The exit code of `mctl cloud-account verify` tells which case you have: 0 verified, 5 still pending, 1 failed.

**Fix**
Ask first: `verify` can turn on AWS opt-in regions when you add `--opt-in-regions`.

```bash
mctl cloud-account verify <id>        # UNTESTED: exit 0 verified, 5 still pending, 1 failed
```

- Exit 5: the cloud still applies the change. Run the command again in two minutes, or add `--wait`. See S41.
- Exit 1 with `Missing permissions:`: the role in your cloud account lacks permissions. Apply the module again, then verify again. See S40. The skill `multicloud-connect-aws` owns the AWS Terraform.
- Check the role from your side (the `Role:` line of `show`):

  ```bash
  aws sts get-caller-identity                                   # UNTESTED
  aws iam get-role --role-name <role-name> --query 'Role.Arn'   # UNTESTED
  ```

**Escalate**
Escalate when `verify` fails and the role and its trust policy are as Terraform made them.

```bash
bash <skill-folder>/scripts/support-bundle.sh --cloud-account <id> --org <org-id>
```

Add the full `verify` output and the output of `mctl cloud-account show <id>`. Do not add keys or tokens.

---

## S40 Verify fails: Missing permissions

**You see**
- mctl: `Verification failed: <message>` followed by `Missing permissions:` and a list, a `Fix:` line and a `Next:` line.
- Code: `VERIFY_FAILED` (HTTP 422). Message: "The role in the customer account failed the verification".
- A reason can name a policy version, for example `policy_version>=N` (text not exact).
- MCP: `verify_cloud_account` returns the same code with `details` (`missing`, `reason`).

**Check**

```bash
mctl cloud-account show <id>
grep -n 'version' multicloud.tf
tofu version        # or: terraform version
```

- good: `Policy version` and `Module version` in `show` match the module `version` in `multicloud.tf`.
- bad: `Missing permissions:` lists items, or `Policy version` is lower than the platform needs.
- bad: `tofu version` is lower than 1.10 (the AWS and Azure modules need OpenTofu or Terraform 1.10 or newer; the Google Cloud module needs 1.6 or newer).

**Cause**
The role in your cloud account lacks permissions that Multicloud needs now. The usual reason: the module is old, or a person changed the role by hand.

**Fix**
Ask first. This command changes your cloud account.

```bash
mctl cloud-account terraform apply <id>
mctl cloud-account verify <id> --wait
```

- `terraform apply` shows the plan and asks before it changes anything.
- When the `Fix:` line or the reason names a newer policy version: change the module `version` in `multicloud.tf` to the version the line names (for example `2.0.0`), then run the two commands.
- Add `--dir <folder>` when `multicloud.tf` is not in the current folder.

**Escalate**
Escalate when `Missing permissions:` stays after a successful apply and a verify with `--wait`.

```bash
bash <skill-folder>/scripts/support-bundle.sh --cloud-account <id> --org <org-id>
```

Add the `Missing permissions:` list, the module `version` and the apply output.

---

## S41 Verify says Pending: the role is not usable yet

**You see**
- mctl: `Pending: the role is not usable yet (<reason>). AWS can take up to 15 minutes to apply IAM changes.` Google Cloud and Azure say "can take some minutes" (text not exact).
- mctl with `--wait`: `Still pending after Ns. Run again later: mctl cloud-account verify <id> --wait`.
- Exit code 5. HTTP 202.
- Console: `Waiting for AWS` with a `Verify now` button.
- MCP: `verify_cloud_account` returns status `pending`.

**Check**

```bash
mctl cloud-account show <id>
```

- good: `Status: pending` for under 15 minutes after the apply, with a `Reason:` that names a service that is still starting.
- bad: `Status: pending` for more than 30 minutes. Go to S42 (the module was never applied) or S43 (wrong account).

**Cause**
The cloud needs time to spread a new role or a changed policy. The check can pass later.

**Fix**
No customer fix other than waiting. Run the check again.
Ask first. `verify` can turn on AWS opt-in regions when the account has that choice stored (see S46).

```bash
mctl cloud-account verify <id> --wait
```

- Ask first: add `--opt-in-regions` only when you want Multicloud to turn on AWS opt-in regions (see S46).
- When the reason names `service-linked roles`: wait and verify again.
- When the reason names `SERVICE_LINKED_ROLE_FAILED`: AWS did not create a service-linked role. Create it in the AWS console (IAM, Roles, Create service-linked role), then verify again.

**Escalate**
Escalate when the status stays `pending` for 30 minutes after a successful apply.

```bash
bash <skill-folder>/scripts/support-bundle.sh --cloud-account <id> --org <org-id>
```

Add the full `verify` output and the time of the apply.

---

## S42 Module not applied yet, or connect token invalid

**You see**
- mctl or MCP: `ACCOUNT_NOT_CONNECTED` (HTTP 409). Message: "The Terraform module has not connected this cloud account yet". Fix text: "Apply the Terraform module for this account first, then verify again."
- mctl, MCP or Terraform: `CONNECT_TOKEN_GONE` (HTTP 410). Message: "This connect token is not valid any more. Ask for a new connect token."
- Console: `Token expired`; or "The connect token expired. Get a new one." (text not exact in the second case).
- Console: `Waiting for terraform apply`.

**Check**

```bash
mctl cloud-account list
mctl cloud-account show <id>
ls multicloud.tf
```

- good: the status is `pending` and `multicloud.tf` is in the folder you use.
- bad: STATUS shows `expired` or the console shows `Token expired`: the token is older than 24 hours or a newer token replaced it.
- bad: `multicloud.tf` is missing: the folder is wrong. See S48.

**Cause**
A connect token works once and for 24 hours. A new token replaces the old token. After the token is used or expired, Terraform cannot connect the account. Without a successful apply, the platform has no role to check.

**Fix**
Ask first. This command changes your cloud account.

```bash
mctl cloud-account terraform apply <id>
```

- The command gets a new token by itself and passes it to Terraform. Do not copy the token.
- Run the command in the folder that holds `multicloud.tf` of this account, or add `--dir <folder>`.
- Then run `mctl cloud-account verify <id> --wait`.
- MCP agent without a shell: tell the customer to run `mctl cloud-account terraform apply <id>` in their own terminal. Do not call `get_cloud_account_connect_link` and do not handle the token.

**Escalate**
Escalate when a fresh apply succeeds and the error stays.

```bash
bash <skill-folder>/scripts/support-bundle.sh --cloud-account <id> --org <org-id>
```

Add the apply output without the token.

---

## S43 Wrong cloud account (credentials belong to another account)

**You see**
- mctl: `Verification failed:` with a reason such as `account mismatch: expected X, got Y`, `subscription mismatch`, `tenant mismatch`, `project mismatch` or `pool project mismatch` (text not exact for the last three).
- Code `ROLE_ARN_MISMATCH`: "The role ARN is not a Multicloud provisioner role of the account declared for this row".
- Code `IDENTITY_MISMATCH`. Azure: "The managed identity does not belong to the subscription declared for this row". Google Cloud: "The workload identity provider or service account does not belong to the project declared for this row".
- Fix text: "The credentials belong to another account than the one declared. Apply the module in the declared account, or create a new cloud account for this one."

**Check**

```bash
mctl cloud-account show <id>
aws sts get-caller-identity --query Account --output text     # AWS
az account show --query id --output tsv                       # Azure
gcloud config get project                                     # Google Cloud
```

- good: the account number printed by your cloud CLI equals the `Account` value of `show` (AWS 12-digit id, Azure subscription id, Google Cloud project id).
- bad: the numbers differ. The shell signed in to another account when you ran `terraform apply`.

**Cause**
You declared one cloud account in Multicloud, but Terraform ran with the credentials of another account. The role or identity then exists in the wrong account.

**Fix**
Ask first. This changes your cloud accounts.

1. Sign in to the declared account with your cloud CLI (`aws sso login`, `az login`, or `gcloud auth application-default login`).
2. Run the module again for this cloud account:

```bash
mctl cloud-account terraform apply <id>
mctl cloud-account verify <id> --wait
```

3. When the declared account is the wrong one: create a new cloud account for the right account with `mctl cloud-account create --cloud AWS --account <12-digit-id>`. For Azure add `--account <subscription-id> --location <location>`. For Google Cloud give no `--account`. Then follow the new folder.

**Escalate**
Escalate when the CLI shows the declared account and the same mismatch returns.

```bash
bash <skill-folder>/scripts/support-bundle.sh --cloud-account <id> --org <org-id>
```

Add the full `verify` output. Do not add keys.

---

## S44 Account already connected to another organization (ACCOUNT_HELD)

**You see**
- mctl, MCP or console: `ACCOUNT_HELD` (HTTP 409).
- Text: "This AWS account|GCP project|Azure subscription is already connected to a Multicloud organization" (the cloud noun changes with the cloud).

**Check**

```bash
mctl cloud-account list
```

- good: the list of your organization shows no row with this account number, and nobody else you know uses the account.
- bad: a row of your own organization has the account number. Use that row (S2).

**Cause**
One cloud account can belong to one Multicloud organization only. Another organization holds it. The reason can be a colleague, an old test, or a second organization of your own.

**Fix**
No customer fix. Find out which organization of yours holds the account. Disconnect it there (S55) when you own it, or ask the owner of the other organization. Otherwise contact support@multicloud.io. Support decides; the text of the answer is not fixed.

**Escalate**
Escalate when no organization of yours holds the account.

```bash
bash <skill-folder>/scripts/support-bundle.sh --cloud-account <id> --org <org-id>
```

Add the cloud account number you tried to connect and the cloud code. Do not add keys.

---

## S45 Shared account needs an owner to accept it

**You see**
- mctl: "The account is shared. An organization owner must accept it before it connects." The account stays `pending`.
- mctl verify details: `approval_required` with a reason such as `ACCOUNT_NOT_DEDICATED: created before connect`, `ACCOUNT_NOT_DEDICATED: machines exist`, `PROJECT_NOT_DEDICATED: VMs exist` or `SUBSCRIPTION_NOT_DEDICATED`.
- mctl: the next steps `Connect anyway (organization owners only): mctl cloud-account accept-shared-account <id>`.
- Console: "<account> is also used for other work" with a `Review and approve` button.
- MCP: `verify_cloud_account` returns `VERIFY_FAILED` with `approval_required`. No MCP tool accepts the account.
- Refusals: `Error: the approval needs a person at a terminal: type the id when asked.` and `Nothing approved.`
- API key: HTTP 403, "An organization owner must approve this with a sign-in, not an API key". mctl says "This command needs an SSO sign-in; an API key never reaches it. Run: mctl auth login".

**Check**

```bash
mctl cloud-account show <id>
```

- good: `Dedicated` is yes and `Status` is `verified` or `pending` without an approval note.
- bad: `Dedicated` is no and the reason names machines, VMs or an older account.

**Cause**
Multicloud prefers an account used for nothing else. The account holds other work, so an organization owner must accept the risk.

**Fix**
Two choices. Ask first for both.
1. Recommended: create a new cloud account (a new project or subscription) with `mctl cloud-account create` and connect it.
2. An organization owner accepts the shared account:

```bash
mctl auth login
mctl cloud-account accept-shared-account <id>
```

- The owner must sign in with SSO (not an API key) in a terminal.
- The command asks the owner to type the id of the cloud's own account: the 12-digit AWS id, the Google Cloud project id or the Azure subscription GUID. This is not the Multicloud number `<id>`.
- Run `mctl cloud-account verify <id> --wait` afterwards.
- `Error: cloud account N needs no approval` means the account needs none (text not exact for the rest of the line).

**Escalate**
Escalate when the owner is signed in with SSO, types the right id, and the command still refuses.

```bash
bash <skill-folder>/scripts/support-bundle.sh --cloud-account <id> --org <org-id>
```

Add the exact error line and the output of `mctl auth status`.

---

## S46 No allowed region is enabled in the AWS account

**You see**
- mctl: a reason text "none of the allowed regions is enabled in the AWS account (<regions>); turn one on in the AWS console, then verify again".
- mctl verify lines: `regions ENABLING`, `regions SKIPPED`, `regions FAILED` or `regions WARNING` (text not exact).
- mctl: "Verify again when they are on: mctl cloud-account verify <id>".

**Check**

```bash
mctl cloud-account show <id>
aws account list-regions --region-opt-status-contains ENABLED ENABLING ENABLED_BY_DEFAULT --query 'Regions[].RegionName'   # UNTESTED
```

- good: `Regions` in `show` lists regions, and each one appears in the AWS output.
- bad: the AWS list lacks every region of `Regions`. AWS keeps some regions off by default (opt-in regions, for example `af-south-1`).
- `show` has the lines `Opt-in regions` and `Pending regions` for the state.

**Cause**
The account has no enabled region among the regions that Multicloud may use. New AWS accounts keep opt-in regions off. AWS needs minutes to enable a region.

**Fix**
Ask first. `verify` with the opt-in flag changes your AWS account.

```bash
mctl cloud-account verify <id> --opt-in-regions       # turns on AWS opt-in regions
mctl cloud-account verify <id> --no-opt-in-regions    # says no to turning them on
```

- Or turn on one allowed region in the AWS console, then run `mctl cloud-account verify <id>`.
- Use `--no-opt-in-regions` to stop Multicloud from turning on opt-in regions. The flags work for AWS only. `mctl cloud-account create` refuses them for Azure and Google Cloud with `--opt-in-regions applies to AWS only.`
- An account connected before module 1.2.0 has the choice off. Run `verify --opt-in-regions` once to turn it on.

**Escalate**
Escalate when a region shows as enabled in AWS and the reason stays after 15 minutes.

```bash
bash <skill-folder>/scripts/support-bundle.sh --cloud-account <id> --org <org-id>
```

Add the `show` output and the AWS region list.

---

## S47 set-regions refused, or regions stay pending

**You see**
- mctl: `Cloud account N regions: ...` then `Pending (the role does not allow them yet): ...`.
- mctl: "First set `regions` in multicloud.tf to the list in the snippet below ..." and "Folder or state lost? Run: mctl cloud-account terraform adopt N".
- Code `REGIONS_IN_USE` (HTTP 409): "Pool(s) ... would have no region left without ... Change those pools first, or keep the region(s) on the cloud account. Nothing was changed."
- Code `ACCOUNT_NOT_EDITABLE`: "The regions of a cloud account in status '...' cannot be changed".
- HTTP 422: "Unknown <cloud> region(s): ..." or "regions must not be empty; send null for every region".
- HTTP 422 (AWS): "A request that removes every current region and adds new ones cannot be applied in one step ..." Add the new regions first, then remove the old ones.
- MCP: `set_cloud_account_regions`.
- `multicloud.tf`: the `regions` list does not hold the new region. `regions = []` means every region, not no region.

**Check**

```bash
mctl cloud-account show <id>
mctl pool list
grep -n 'regions' multicloud.tf
```

- good: `Regions` holds the list you asked for and `Pending regions` is empty.
- bad: `Pending regions` lists regions: the role in your AWS account does not allow them yet.
- bad: `Status` is `revoking` or `revoked` (`ACCOUNT_NOT_EDITABLE`). Fix S2 first.

**Cause**
A removal applies at once. An added AWS region is pending until your role allows it, and only your Terraform can change your role. A non-empty `regions` list in `multicloud.tf` makes the role deny every region that is not in the list; `regions = []` allows every region. Google Cloud and Azure apply at once.

**Fix**
Ask first. These commands change your cloud account.

```bash
mctl cloud-account set-regions <id> us-east-1 eu-west-1      # the new full list
mctl cloud-account set-regions <id> --all                    # every region
```

For AWS added regions:
1. Set `regions` in `multicloud.tf` to the list in the snippet that `set-regions` prints. `regions = []` means every region.
2. Run the module, then verify:

```bash
mctl cloud-account terraform apply <id>
mctl cloud-account verify <id>
```

- For `REGIONS_IN_USE`: change or delete the pools that name only the removed regions, then run `set-regions` again.
- The Terraform folder is lost: see S48.

**Escalate**
Escalate when the regions stay pending after a successful apply and a verify.

```bash
bash <skill-folder>/scripts/support-bundle.sh --cloud-account <id> --org <org-id>
```

Add the `set-regions` output and the `regions` line of `multicloud.tf`.

---

## S48 Terraform folder or state lost

**You see**
- mctl: `Warning: the Terraform state of cloud account N is local (in DIR); if the folder is lost, run 'mctl cloud-account terraform adopt N'. ...`
- mctl apply refuses: `cloud account N is connected to AWS account X, but the Terraform state of this folder does not hold it. An apply would create a second AWS account. Nothing was applied. Rebuild the state in an empty folder: mctl cloud-account terraform adopt N`
- mctl: `Error: multicloud.tf exists in this directory. Move it, or run again with --force to overwrite it. A new file holds a new external id, and 'terraform apply' would cut off a connected account.`
- mctl: `Error: <path>/multicloud.tf does not exist. Run: mctl cloud-account create`
- mctl: `Error: multicloud.tf in <dir> is for cloud account X, not N.`
- adopt errors: `Error: <path> exists. Run adopt in an empty folder...`; `adopt rebuilds an AWS state only...`; "was connected with CloudFormation (quick connect), not Terraform. Change it with its CloudFormation stack."; "has no role yet, so there is nothing to import"; "The role ... is not a role of the Multicloud module (MulticloudProvisioner-<8 hex digits>)"; `give --email: the email of AWS account ...`

**Check**

```bash
mctl cloud-account show <id>
ls -a
```

- good: `show` has a `Role:` line named `MulticloudProvisioner-<8 hex digits>`, and the folder you use holds `multicloud.tf` and the state.
- bad: the folder is empty or new, or holds a `multicloud.tf` of another account.
- Never run `mctl cloud-account create --force` on a connected account. It makes a new external id and cuts off the account.

**Cause**
The Terraform state records the role. Without it, a new apply cannot find the role and would create a second one. The connection keeps working, but nobody can change it.

**Fix**
AWS only. Ask first. Use an empty folder.

```bash
mkdir multicloud-<id> && cd multicloud-<id>
mctl cloud-account terraform adopt <id>
mctl cloud-account terraform apply <id> --plan-only
mctl cloud-account terraform apply <id>
```

- `adopt` writes `multicloud.tf`, `multicloud.imports.tf`, and for an account made with `--new-account-email` also `multicloud.auto.tfvars`. It can write `backend.tf` with `--backend s3|gcs|azurerm`.
- The plan must show imports and no creations or destroys. Stop and escalate otherwise.
- For an account made with `create --new-account-email`: add `--email <email>` when the AWS CLI cannot read the email of the account.
- If you changed the regions before the loss, run `mctl cloud-account set-regions <id> ...` first (S47), then `adopt`.
- To prevent a loss: `mctl cloud-account create --backend s3` (or `gcs`, `azurerm`) keeps the state in your own bucket.
- Google Cloud and Azure: `adopt` does not work. Write to support@multicloud.io.
- CloudFormation accounts (quick connect): change them in the CloudFormation stack (S51).

**Escalate**
Escalate for Google Cloud or Azure state loss, or when the plan after `adopt` shows creations.

```bash
bash <skill-folder>/scripts/support-bundle.sh --cloud-account <id> --org <org-id>
```

Add the `adopt` output and the plan summary. Do not add state files.

---

## S49 mctl terraform apply fails or refuses

**You see**
- `Neither 'tofu' nor 'terraform' is on the PATH. Install OpenTofu or Terraform.`
- `Error: Refusing to apply without confirmation. Review the plan, then run again with --yes.`
- `Error: <tool> <what> failed (exit N).` followed by `Account status after the failed apply: ...`
- Cloud errors from Terraform, for example access denied or `already exists`.

**Check**

```bash
tofu version          # or: terraform version
ls multicloud.tf
mctl cloud-account show <id>
```

- good: one tool prints a version (1.10 or newer for the AWS and Azure modules; 1.6 or newer for the Google Cloud module); `multicloud.tf` exists; `show` has a status.
- bad: no tool, a tool older than the module needs (see above), or no `multicloud.tf`.
- bad: your cloud CLI is not signed in (`aws sts get-caller-identity`, `az account show`, `gcloud config get project` fail).

**Cause**
The command needs OpenTofu or Terraform, a signed-in cloud CLI with rights to create roles, and a confirmation. It refuses without a terminal unless you pass `--yes`.

**Fix**
Ask first.

```bash
mctl cloud-account terraform apply <id> --plan-only     # read the plan
mctl cloud-account terraform apply <id>                 # asks before it changes anything
mctl cloud-account terraform apply <id> --yes           # no question (scripts)
```

- Options: `--dir <folder>`, `--tool tofu|terraform`, `--timeout`, `--interval`.
- Install OpenTofu or Terraform when none is on the PATH.
- Read the cloud error text. It names the cause. For Google Cloud see S52, for Azure S53.
- A repeat of the apply is safe.

**Escalate**
Escalate when the apply fails with the same error after you fixed the named cause.

```bash
bash <skill-folder>/scripts/support-bundle.sh --cloud-account <id> --org <org-id>
```

Add the failed apply output and the `show` output. Remove tokens from the output first.

---

## S50 Account degraded or revoked after it worked

**You see**
- mctl: `Status: degraded` and a `Reason:` line in `show`. Console: `Degraded`, "The check failed". Public text: "Degraded: Multicloud cannot use the role fully."
- Status `revoking`, then `revoked`. Public text: "Revoking ... This also happens when the role has not worked for 30 minutes."
- mctl: `Cloud account N is still revoking (step: ...)`.
- mctl: `Leftovers: Multicloud could not remove N item(s) it created. Remove them by hand:`

**Check**

```bash
mctl cloud-account show <id>
aws iam get-role --role-name <role-name> --query 'Role.Arn'    # UNTESTED
aws iam get-role --role-name <role-name> --query 'Role.AssumeRolePolicyDocument'    # UNTESTED
```

- good: the role exists and its trust policy has not changed since the apply.
- bad: the role is missing, the trust policy differs from the module, or a service control policy of your AWS organization blocks the role.

**Cause**
Multicloud checks the account again every 24 hours. A failed check makes the status `degraded`. On AWS, if Multicloud cannot assume the role for 30 minutes, the account goes to `revoking` and then `revoked`. Multicloud removes the items it created. It can leave items; they carry the tag `multicloud:managed=true`.

**Fix**
Ask first.
- Status `degraded`: repair the cause, then apply and verify.

```bash
mctl cloud-account terraform apply <id>
mctl cloud-account verify <id> --wait
```

- Status `revoking`: repair the role at once. After `revoked`, `verify` no longer works. Connect again with `mctl cloud-account create` (S48 when you lost the folder).
- Remove leftovers by hand in your cloud. Find them with the tag `multicloud:managed=true`.
- Pools that use a revoked account cannot get nodes (S54).

**Escalate**
Escalate when the role is as the module made it and the status is still `degraded` or `revoking`.

```bash
bash <skill-folder>/scripts/support-bundle.sh --cloud-account <id> --org <org-id>
```

Add the `show` output, the time the role changed, and any organization policy that blocks roles.

---

## S51 Quick connect problems (AWS CloudFormation)

**You see**
- Console: "This link has expired. Click Open AWS to connect again."
- Console: "The connection did not complete. In the AWS CloudFormation console (N. Virginia), delete the stack <stack-name> if it exists, then click Open AWS to connect again."
- Console: "Waiting for the stack in AWS."
- mctl or API: `QUICK_CONNECT_UNAVAILABLE`: "The quick connect link is not available on this server" with "Use Terraform instead: mctl cloud-account terraform apply <id> ...".
- `QUICK_CONNECT_AWS_ONLY`: "The quick connect link works for AWS accounts only". `ACCOUNT_NOT_PENDING`: "A quick connect link can be issued only for a pending cloud account". `QUICK_CONNECT_NEW_ACCOUNT`: "A quick connect link cannot connect a new AWS account. Use the Terraform module: it creates the AWS account first".

**Check**

```bash
mctl cloud-account show <id>
```

- good: status `pending`, a stack `multicloud-connect-<id>` in AWS CloudFormation (N. Virginia) with `CREATE_COMPLETE`.
- bad: no stack, or a failed or rolled-back stack. Delete the stack.

**Cause**
The link is valid 30 minutes and works once. A new link replaces the old one. Quick connect works for a pending AWS account only, not for a new AWS account.

**Fix**
Ask first. `quick-connect` issues a new link.

```bash
mctl cloud-account quick-connect <id>
mctl cloud-account verify <id> --wait
```

- Do not change the region or the stack name in AWS. Allow pop-ups.
- Delete a failed stack named in the message, then start again.
- Use Terraform instead: `mctl cloud-account terraform apply <id>`.
- Run `quick-connect` in your own terminal and open the link in your browser. Do not paste the link in chat, a ticket or a log.
- MCP agent without a shell: tell the customer to run the command in their own terminal. Do not call `get_cloud_account_connect_link`.

**Escalate**
Escalate when the stack is `CREATE_COMPLETE` and the status stays `pending` for 30 minutes.

```bash
bash <skill-folder>/scripts/support-bundle.sh --cloud-account <id> --org <org-id>
```

Add the stack status and the stack events text. Do not add the link.

---

## S52 Google Cloud: API disabled, organization policy or federation refused

**You see**
- mctl: `Verification failed:` with `api: <service>.googleapis.com` and the fix "Enable the API in the project (<svc>.googleapis.com), then verify again." Next: `gcloud services enable <service>.googleapis.com --project=<project-id>`.
- An organization policy error from Terraform (text not exact).
- mctl: "Google refused the workload identity federation. Apply the module again to restore the provider and the service account binding."
- Code `IDENTITY_MISMATCH` (see S43).

**Check**

```bash
mctl cloud-account show <id>
gcloud config get project
gcloud services list --enabled --project=<project-id>
```

- good: the service from the message appears in the enabled list and the project is the one in `show`.
- bad: the service is missing, or the shell uses another project.

**Cause**
The project lacks an enabled API, an organization policy blocks a resource, or the federation provider was changed or deleted.

**Fix**
Ask first.

```bash
gcloud services enable <service>.googleapis.com --project=<project-id>
mctl cloud-account verify <id> --wait
```

- Federation refused: `mctl cloud-account terraform apply <id>`, then verify.
- Organization policy: ask your cloud administrator to allow the resource for the project.
- The module needs `billing_account` and `parent` in `multicloud.tf`. A project ID is chosen by Multicloud (`--account is not allowed for GCE: Multicloud generates the project id.`).

**Escalate**
Escalate when the API is enabled, the apply succeeded, and verify still names the same error.

```bash
bash <skill-folder>/scripts/support-bundle.sh --cloud-account <id> --org <org-id>
```

Add the `verify` output and the organization policy name.

---

## S53 Azure: provider not registered, AADSTS error, location or capacity

**You see**
- mctl: `provider:Microsoft.Compute` (or `Network`, `Quota`, `ManagedIdentity`). Fix text: "Register the resource provider in the subscription (...), then verify again." Next: `az provider register --namespace <namespace> --subscription=<id>`.
- Terraform: `Error: a resource with the ID "/subscriptions/<id>/providers/Microsoft.Compute" already exists - to be managed via Terraform this resource needs to be imported` (module 1.0.0).
- `AADSTS` codes (for example 70021, 700016, 700211) with a fix text in `verify` (text not exact).
- `ACCOUNT_DETAILS_INVALID`: "The stored Azure identity details are incomplete. Apply the module again to store them."
- `RequestDisallowedByAzure` "not accepting new customers"; pool events with `SkuNotAvailable`.
- `tofu destroy` waits long on `Microsoft.Compute` "Unregistering".

**Check**

```bash
mctl cloud-account show <id>
az account show --query id --output tsv
az provider show --namespace Microsoft.Compute --subscription <subscription-id> --query registrationState --output tsv
az vm list-usage --location <location> --query "[?name.value=='lowPriorityCores']"
```

- good: `Registered`, the subscription equals the one in `show`, and spot vCPUs are above 0.
- bad: `NotRegistered`, another subscription, or 0 spot vCPUs in the location.

**Cause**
A needed resource provider is not registered, the Entra ID identity or its federation is wrong, Azure does not accept new subscriptions in the location, or a new subscription has little spot quota.

**Fix**
Ask first.

```bash
az provider register --namespace Microsoft.Compute --subscription <subscription-id>
mctl cloud-account verify <id> --wait
```

- Module 1.0.0 errors: change the module `version` to `1.0.1` and `required_version` to `">= 1.10.0"` in `multicloud.tf`, run `mctl cloud-account terraform apply <id>`, then add this line to the module block in `multicloud.tf` and apply again: `resource_providers_to_register = ["Microsoft.Compute", "Microsoft.ManagedIdentity", "Microsoft.Network", "Microsoft.Quota"]`. Do not do both steps in one apply.
- `AADSTS` error or `ACCOUNT_DETAILS_INVALID`: `mctl cloud-account terraform apply <id>` stores the identity again, then verify.
- `RequestDisallowedByAzure`: use another `--location` (for example `swedencentral`) on a new connection. You cannot change locations of a connection later.
- `SkuNotAvailable`: this is not an access problem. Add other locations on a new connection.
- Azure needs `--account <subscription-id>` and `--location` on create (`Azure needs --account: the subscription id (a GUID).`).

**Escalate**
Escalate when the provider is `Registered`, the apply succeeded and the same code returns.

```bash
bash <skill-folder>/scripts/support-bundle.sh --cloud-account <id> --org <org-id>
```

Add the `verify` output with the `AADSTS` code.

---

## S54 Pool create: ACCOUNT_NOT_READY or CLOUD_NOT_CONNECTED

**You see**
- mctl or MCP: `ACCOUNT_NOT_READY` (HTTP 409). Text: "cloud account <id> is <status>, not verified; a pool needs a verified account" or "cloud account <id> is not ready".
- Extend create: `CLOUD_NOT_CONNECTED` (HTTP 409). Text: "You have not connected your cloud yet. An Extend pool runs on your own cloud account. To connect AWS or Google Cloud, run 'mctl cloud-account create', then 'mctl cloud-account terraform apply'. An AI agent can do these steps for AWS with the Multicloud skill multicloud-connect-aws. When your cloud is connected, send an email to support@multicloud.io."

**Check**

```bash
mctl cloud-account list
mctl cloud-account show <id>
```

- good: the account in the pool request has STATUS `verified`.
- bad: the status is `pending`, `degraded`, `revoking` or `revoked`: go to S2.
- bad: the list is empty: no cloud is connected.

**Cause**
A pool runs on a verified cloud account only. `CLOUD_NOT_CONNECTED` comes from the Extend create path. It means that no cloud is connected, or that Multicloud has not yet enabled Extend for your organization. Only Multicloud support can enable it: write to support@multicloud.io.

**Fix**
Ask first.
- `ACCOUNT_NOT_READY`: fix the account (S2, S40 to S43), then create the pool again.
- `CLOUD_NOT_CONNECTED`: connect a cloud (`mctl cloud-account create`, then `mctl cloud-account terraform apply <id>`) and email support@multicloud.io. Both steps are needed. See reference/extend.md.

**Escalate**
Escalate when the account is `verified` and the error stays.

```bash
bash <skill-folder>/scripts/support-bundle.sh --cloud-account <id> --org <org-id>
```

Add the exact pool create command and the error text. See also reference/extend.md and reference/pools.md.

---

## S55 Disconnect or destroy is slow, refused or leaves items

**You see**
- mctl: `Error: Refusing to disconnect without confirmation. Run again with --yes.`
- mctl: `Cloud account N is still revoking (step: ...)`; `Cleanup step: ...`; `Timeout: the cleanup is not done yet. It keeps running.`
- mctl: `Disconnected: ...`
- mctl: `Leftovers: Multicloud could not remove N item(s) it created. Remove them by hand:`
- Terraform destroy waits long (Azure module 1.0.0, see S53).
- API key: "This command needs an SSO sign-in; an API key never reaches it. Run: mctl auth login".

**Check**

```bash
mctl cloud-account show <id>
mctl pool list
```

- good: the status moves from `revoking` to `revoked`.
- bad: the status stays `revoking`.

**Cause**
Only an organization owner signed in with SSO can disconnect. Multicloud stops using the account, then deletes the items it made (for example networks). That takes time. Your Terraform objects stay until you destroy them.

**Fix**
Ask first. This stops all use of the account.

```bash
mctl auth login
mctl cloud-account disconnect <id> --wait
```

- You do not need to delete the pools first. Multicloud disables the pools that use the account and the cleanup removes their servers.
- Add `--yes` to skip the question. `--timeout` defaults to 130 minutes.
- When the status shows `revoked`, remove your Terraform objects in the folder: `tofu destroy` (or `terraform destroy`). For an account made with `create --new-account-email`: `mctl cloud-account terraform destroy <id>`.
- Remove leftovers by hand. They carry the tag `multicloud:managed=true`.

**Escalate**
Escalate when the status stays `revoking` for more than the timeout.

```bash
bash <skill-folder>/scripts/support-bundle.sh --cloud-account <id> --org <org-id>
```

Add the `Cleanup step:` text and the leftover list.

---

## S56 cloud-account create refused

**You see**
- Usage errors: `Azure needs --account: the subscription id (a GUID).`; `Azure needs --location: ...`; `--account is not allowed for GCE: Multicloud generates the project id.`; `--opt-in-regions applies to AWS only.`; `--new-account-email and --account cannot be used together: a new account has no ID yet.`; `--location applies to Azure only.`
- HTTP 422: "expected_native_id must be a 12-digit AWS account id" or "expected_native_id must be the Azure subscription id (a GUID)".
- HTTP 422: "Each region must be an AWS region name such as us-east-1" (Azure: "an Azure location name such as westeurope"; Google Cloud: "a GCP region name such as us-central1").
- HTTP 503 `BROKER_CONFIG_INVALID`: "The platform broker role configuration is invalid. Contact Multicloud support."
- HTTP 503 `CONNECT_NOT_CONFIGURED` or `BROKER_ROLE_NAME_TOO_LONG` (text not exact). This is a Multicloud platform error. Contact support@multicloud.io with the exact error text.
- HTTP 402 or 503 with a billing or payment message.

**Check**

```bash
mctl cloud-account create --help
mctl cloud-account list
```

- good: the flags match the cloud (AWS: `--account <12-digit id>`; GCE: no `--account`; AZURE: `--account <subscription-id> --location <location>`).
- bad: a flag from another cloud, or a misspelled region.

**Cause**
The command checks the flags for each cloud. A 503 with a platform code means a Multicloud setting is wrong.

**Fix**
- Usage and 422 errors: change the flags as the message says. Ask first before you run `create`: it writes `multicloud.tf` and makes a cloud account row.
- 402 or a payment message: see reference/quota-billing.md.
- 503 platform codes: no customer fix. Wait and try again, or contact support@multicloud.io.

**Escalate**
Escalate for every 503 code that stays after 10 minutes.

```bash
bash <skill-folder>/scripts/support-bundle.sh --cloud-account <id> --org <org-id>
```

Use `--org <org-id>` only when no cloud account was made yet. Add the exact command and the error text.

---

## Test record

Run on 2026-11-18.

**Tested with `mctl` 0.12.0** (read-only): `cloud-account list` and `cloud-account show`. `mctl` prints states in lower case.

**Not tested (marked `UNTESTED` or below):** every `aws` command; `mctl cloud-account verify`.

**2026-12-13:** the cases S40 to S56 were written for `mctl` 0.34.0. No command was run. A few texts are marked "(text not exact)".
