# quota-billing: symptom, checks, fix

This file covers cloud quota (plan, allow, request, `--confirm-denied`), owner consent, the payment gate (402, `PAYMENT_SUSPENDED`, wake refused), the egress budget and API key limits.
This file owns the payment gate. Other files link here.
Placeholders: `<pool>` pool name or ID, `<org-id>` organization slug, `<app>` Skipper app name, `<id>` cloud account ID, `<region>` cloud region, `<code>` AWS quota code, `<request-id>` AWS request ID.
Several organizations: add --org <org-id> to every mctl line (SKILL.md Rule 4).
Message texts are for mctl 0.34.0. A line marked UNTESTED was not run by the skill authors.

| Case | You see (first sign) | Door |
|---|---|---|
| S3 Quota too low | `limit 0`, `quota LOW <quota>: <cur> -> <req> (not requested)`, nodes do not start | mctl, MCP, console |
| S60 Payment gate open (402) | `Your organization has not passed the payment gate. Send an email to support@multicloud.io.` | mctl, MCP, console, skipper |
| S61 Organization suspended, wake refused | `The pool is hibernated because the payment of your organization is suspended.` | mctl, MCP, console |
| S62 Billing data not available | `Billing data is not available yet.` (503) | mctl, MCP, console, skipper |
| S63 Quota request not filed (no consent) | `quota NOTE   NOTHING FILED: quota requests are not allowed.` | mctl, MCP, console |
| S64 AWS denied the quota, 30-day wait | `DENIED <date>, request <id> (<reason>): wait until <date>` | mctl, MCP |
| S65 Request refused: open request or request budget | `a request for this quota is already open in <region>` | mctl, MCP |
| S66 Quota input refused (422) | `regions must list at least one region` | mctl, MCP |
| S67 Quota dialogue refused for the account | `The quota dialogue works for AWS accounts only` | mctl, MCP |
| S68 Quota read or request fails: service-linked role | `DependencyAccessDeniedException: most likely the account has no Service Quotas service-linked role` | mctl, MCP |
| S69 Quota call times out or fails (504, 502, 500) | `The cloud did not answer in time. Try again.` | mctl, MCP |
| S70 Pool stops adding nodes: cost cap | pool status `at_cost_cap`, `Cost per hour: $X of $Y allowed.` | mctl, MCP, console |
| S71 Egress threshold cannot be set | `Not found` (404), `403`, `is not a size` | mctl, MCP, console |
| S72 Egress usage empty, partial or delayed | status `Not metered yet`, `Partial`, `Delayed`; `bad_cycle` | mctl, MCP, console |
| S73 API key limit reached (429) | `An organization may hold at most 25 enabled API keys.` | console, mctl, MCP |
| S74 Azure nodes stop at a regional quota | Azure nodes do not start above a regional quota (for example public IP addresses; the number differs per subscription) | Azure portal, mctl |

For sign-in, organization and key errors (for example 426), see reference/access.md.
For the cloud account status and the verify steps, see reference/cloud-accounts.md.
For pool status and Knative, see reference/pools.md.
For Skipper apps, see reference/skipper.md.

---

## S3 Quota too low

**You see**
- mctl: `mctl cloud-account quota plan <id> --region <region>` shows `limit 0` for a quota, an `OPEN request`, or `DENIED <date> ... wait until <date>`.
- mctl: `mctl cloud-account verify <id>` shows `quota LOW <quota>: <cur> -> <req> (not requested)`.
- Console: the cloud account page shows `Quota too low`. When AWS refused a request, the page shows `Some quota requests were refused`.
- Pool nodes in AWS do not start, or the pool runs with less capacity than you asked for.

**Check** (files nothing)

```bash
mctl cloud-account quota plan <id> --region <region>
# good: GPU pool, ondemand-g (L-DB2E81BA): limit 4 or more (one L4 or A10G worker needs 4 vCPU)
# good: spot GPU, spot-g (L-3819A6DF): limit 4 or more
# good: CPU pool, ondemand-standard (L-1216C47A) and spot-standard (L-34B43A08) above the vCPU of max-servers workers
# bad:  limit 0 (new accounts often start at 0)
# bad:  an "OPEN   request <request-id>" line (AWS has not decided yet)
# bad:  "DENIED <date>, request <request-id> (<reason>): wait until <date>" (see S64)
# bad:  "quota requests: NOT allowed (quota allow)" (see S63)
mctl cloud-account show <id>
# good: the `Quota requests` line reads `allowed by <owner> on <date>`. Read refused requests in `quota plan` (DENIED lines)
```

From your own AWS account (UNTESTED):

```bash
aws service-quotas get-service-quota --service-code ec2 --quota-code L-DB2E81BA \
  --region <region> --query 'Quota.Value'                    # UNTESTED
aws service-quotas list-requested-service-quota-change-history --service-code ec2 \
  --region <region> --query 'RequestedQuotas[].[QuotaCode,DesiredValue,Status]' --output text   # UNTESTED
# good: the value is at or above what the pool needs
# bad:  a request with status DENIED, or CASE_OPENED for many days
```

**Cause**
The AWS account has too few vCPU in a quota that the pool uses. `verify` and `quota plan` only read quotas and file nothing.
The quota dialogue works for AWS only. GCE and Azure show quota items in the verify output, but Multicloud files no request there.

**Fix**
Use skill `multicloud-quota`. It plans the requests and files only the requests that you approve.
An approval can take hours or days (`status=waiting`).
Steps (each step that changes state: Ask first):
1. An organization owner signs in: `mctl auth login`.
2. The owner allows requests: `mctl cloud-account quota allow <id>` (see S63).
3. File one request: `mctl cloud-account quota request <id> --region <region> --code <code> --desired <n>`.
4. Read the plan again until the line shows `OPEN`, then a new `limit`.
MCP door: `get_quota_plan_data` reads, `request_quota` files (it needs an `infra` key scope). `request_quota` is not idempotent. After a 5xx answer, call `get_quota_plan_data` first.
Console door: select **Get enough capacity** on the cloud account page, or ask AWS in the Service Quotas console.
You may also request the quota in the AWS Service Quotas console yourself (Ask first, it changes your AWS account).

**Escalate**
No. Quota is between you and AWS. After a denial, ask AWS Support (see S64).
Escalate only when `quota plan` shows a wrong value, or a request that shows `OPEN` for more than 7 days (the 7-day limit is a suggestion). Run:

```bash
bash <skill-folder>/scripts/support-bundle.sh --cloud-account <id> --org <org-id>
```

Include the region, the quota code and the `<request-id>`.

---

## S60 Payment gate open (402)

This section owns the payment gate. Other files link here.

**You see**
- API, mctl, MCP (status 402): `Your organization has not passed the payment gate. Send an email to support@multicloud.io.`
- Skipper: error code `deploy/payment-gate`. It says "an organization that passed the payment gate" was expected, and got "an organization that has not passed the payment gate". The fix text says to send an email to support@multicloud.io.
- Console, Account > Billing: `Payment gate open`. Its next step says `Online payment is not available yet. Email support to get access.`
- A waiver that ended reads `open` too. The console shows `Payment gate waived, ending soon` with `The waiver ends in N days.` or `The waiver ends today.` before it ends.

**Check** (read-only)

```bash
mctl billing
# good: "Payment gate: passed" or "Payment gate: waived" (and a "Waiver expires" date in the future)
# bad:  "Payment gate: open" (the gate blocks the actions below)
mctl billing --json
# the status field and the passed, waived and waiver-expires dates; an expired waiver reads "open"
mctl overview
# bad: the payment_gate step shows open
```

MCP door: `get_billing` shows the same status.
The gate blocks these actions:
- create a pool, wake a pool
- raise a cost cap or max servers or min servers, add a runner class
- create an Extend key or an `infra` API key
- connect a cloud account
- create an Extend pool, wake or join an Extend pool, create a peering
- Skipper: create a release, set a secret, set a registry

The gate never blocks hibernate, delete, reads, `skipper doctor` (it checks a compose file and applies nothing), or the egress budget.

**Cause**
The organization has not passed the payment gate, or its waiver ended. The status order is: suspended, then passed, then waived (not expired), then open.
No online payment exists yet.

**Fix**
Send an email to support@multicloud.io with your organization slug `<org-id>` and the text of the error. Support passes or waives the gate.
No self-serve fix. No command changes the gate status.
After support confirms, run `mctl billing` again. Then repeat the blocked action (Ask first, for each action that changes state).

**Escalate**
Escalate when `mctl billing` shows `passed` or `waived` and the action still returns 402. Run:

```bash
bash <skill-folder>/scripts/support-bundle.sh --pool <pool> --org <org-id>
# Skipper only, no kubectl access:
bash <skill-folder>/scripts/support-bundle.sh --app <app> --no-cluster --org <org-id>
```

Without a pool, use `--cloud-account <id>` if you have one. If you have none, email support@multicloud.io with the exact error text and the output of `mctl billing --json`.

Include the exact error text and the output of `mctl billing --json`.

---

## S61 Organization suspended, wake refused

**You see**
- Wake (status 402): `The pool is hibernated because the payment of your organization is suspended. The pool cannot wake until the suspension ends. Send an email to support@multicloud.io.`
- Pool create or capacity raise (status 402): `Your organization is suspended. Send an email to support@multicloud.io.`
- `mctl pool show <pool>`: `Hibernated reason: PAYMENT_SUSPENDED`.
- `mctl pool wake <pool> --wait` exits with an error (exit 1).
- Console, Account > Billing: `Organization suspended`. Its next step says `Email support to restore access.`
- `mctl overview` shows an alert `payment_gate_suspended`.

**Check** (read-only)

```bash
mctl billing
# bad: "Payment gate: suspended", with a "Suspended" line and its date
mctl pool show <pool>
# bad: "Hibernated reason: PAYMENT_SUSPENDED" (Multicloud hibernated the pool for the suspension)
mctl pool list
# the pools of the organization and their status
```

**Cause**
Support suspended the organization. Multicloud hibernated its pools. A suspended organization cannot create, wake or raise a pool.
Hibernate, delete and reads still work. A hibernated pool costs no node charges.

**Fix**
Send an email to support@multicloud.io with your organization slug `<org-id>`. Do not delete the pool.
No customer fix for the suspension. After support lifts it, wake the pool (Ask first):

```bash
mctl pool wake <pool> --wait --timeout 20m
# exit 0 = ready, 5 = timeout (see reference/pools.md), 6 = the pool was deleted, 1 = other error
```

**Escalate**
Escalate when the pool stays hibernated after support lifted the suspension. Run:

```bash
bash <skill-folder>/scripts/support-bundle.sh --pool <pool> --org <org-id>
```

Include the `Hibernated reason` line and the output of `mctl billing --json`.
For a pool that is slow to wake without a payment reason, see reference/extend.md S4 and reference/pools.md S83.

---

## S62 Billing data not available

**You see**
- API, mctl, MCP, Skipper (status 503): `Billing data is not available yet.`
- Skipper: error code `deploy/payment-gate` with "billing data that is not available yet". Its fix text says to retry shortly. If the error stays, send an email to support@multicloud.io.
- Console, Account > Billing: `The request failed. Try again later.` and `Payment gate status not known`.

**Check** (read-only)

```bash
mctl billing
# good: it prints "Payment gate: <status>"
# bad:  the same 503 text
```

**Cause**
Multicloud cannot read the billing data of the organization now. The gate fails closed: it blocks gated actions until the data returns.

**Fix**
Wait 2 minutes. Run `mctl billing` again. Then repeat the blocked action (Ask first, if it changes state).
No other customer fix.

**Escalate**
Escalate when the error stays for more than 15 minutes. Run:

```bash
bash <skill-folder>/scripts/support-bundle.sh --pool <pool> --org <org-id>
```

Without a pool, use `--cloud-account <id>` if you have one. If you have none, email support@multicloud.io with the exact error text and the output of `mctl billing --json`.

Include the time of the first error. For a Skipper-only user, use `--app <app> --no-cluster` in place of `--pool <pool>`.

---

## S63 Quota request not filed (no consent)

**You see**
- mctl: `quota NOTE   NOTHING FILED: quota requests are not allowed. Run: mctl cloud-account quota allow <id>` (exit 1).
- mctl: `quota requests: NOT allowed (quota allow)` in the `quota plan` output.
- mctl, when only an API key is stored: `This command needs an SSO sign-in; an API key never reaches it. Run: mctl auth login`
- API (status 403): `An organization owner must approve this with a sign-in, not an API key`.
- API (status 401): `Authentication required (Bearer token of an organization owner)`.
- API (status 403, user is not an owner): `Organization owner role required`.
- MCP: `consent: false` in the `get_quota_plan_data` or `request_quota` answer.

**Check** (read-only)

```bash
mctl auth status
# good: the method is SSO, and you are an owner of the organization
# bad:  the method is an API key only
mctl cloud-account show <id>
# good: quota requests are allowed
# bad:  quota requests are not allowed
```

**Cause**
Multicloud files a quota request only after an organization owner allowed it with an SSO sign-in. An API key cannot allow it. Without consent, `verify` and `quota plan` read quotas and file nothing.

**Fix**
An organization owner does these steps (Ask first, each step changes state):

```bash
mctl auth login                        # SSO sign-in; an API key never reaches the allow command
mctl cloud-account quota allow <id>
# good: "Multicloud may now request higher quotas in cloud account <id> ..."
```

You do not need `mctl auth logout`. The SSO sign-in wins even when `MULTICLOUD_API_KEY` is set.
To stop requests later: `mctl cloud-account quota revoke <id>`. Requests that are already filed stay open in the cloud.
At account creation you may use `mctl cloud-account create --allow-quota-requests` (AWS and Azure only; Multicloud files no GCP quota request).
Console door: select **Get enough capacity** on the cloud account page (owner only).
A member who is not an owner must ask an owner. For roles and sign-in, see reference/access.md.

**Escalate**
No, when the user is not an owner. Escalate when an owner is signed in with SSO and the answer is still 403. Run:

```bash
bash <skill-folder>/scripts/support-bundle.sh --cloud-account <id> --org <org-id>
```

Include the output of `mctl auth status` (it hides secrets).

---

## S64 AWS denied the quota, 30-day wait

**You see**
- mctl `quota plan`: `DENIED <date>, request <request-id> (<reason>): wait until <date>; confirm with --confirm-denied <request-id>`. After the wait: `wait is over`.
- mctl `quota request`: `quota NOTE   denied <date> (request <request-id>); to file anyway add: --confirm-denied <request-id>`.
- mctl: `quota NOTE   --confirm-denied <request-id> lifted nothing: <reason>`.
- API, unmatched ID: `confirm_denied is not the latest denied request of this quota (<request-id>)` or `this quota has no denied request in the last 30 days, or it was not evaluated (enough quota, request already open)`.
- MCP: the answer shows the item as `deferred` with the ID of the denial.

**Check** (read-only)

```bash
mctl cloud-account quota plan <id> --region <region> --code <code>
# good: no DENIED line, or "wait is over"
# bad:  a DENIED line with a date less than 30 days old
```

**Cause**
AWS denied a request for this quota in the last 30 days. Multicloud does not file again in that time. AWS often denies large requests on new accounts.
`--confirm-denied <request-id>` lifts the wait for that one denial only.

**Fix**
Ask AWS Support why AWS denied the request. Ask for a smaller value first.
If you still want to file again after you read the date, run (Ask first; an organization owner must have allowed requests, see S63):

```bash
mctl cloud-account quota request <id> --region <region> --code <code> --desired <n> --confirm-denied <request-id>
```

Use only the `<request-id>` that `quota plan` prints. Never invent an ID.

**Escalate**
No. Quota is between you and AWS. Escalate when `--confirm-denied` with the right ID lifts nothing. Run:

```bash
bash <skill-folder>/scripts/support-bundle.sh --cloud-account <id> --org <org-id>
```

Include the region, the code and the denial ID.

---

## S65 Request refused: open request or request budget

**You see**
- mctl `quota request` or `verify` (the lines carry `quota LATER <quota>: <reason>`):
  - `a request for this quota is already open in <region>; case <id>; request <request-id>; <status>; opened <date>. Only 1 request per quota may be open at a time — filing again is refused, not queued. Poll this one instead.`
  - `account cap reached: 20 increase requests may be open at once across all regions — ...`
  - `opt-in region cap reached: only 2 requests may be open at once in <region> — ...`
- mctl `quota plan` shows only a line `request budget: ...` and `OPEN   request <request-id>: <desired> (<status>)`.

**Check** (read-only)

```bash
mctl cloud-account quota plan <id>
# good: "request budget" shows free room for the quota that you need
# bad:  OPEN requests fill the budget (by default 1 per quota, 2 per opt-in region, 20 per account; the `request budget` line shows the values in use)
```

**Cause**
AWS allows few open requests at one time. Multicloud counts them before it files. It refuses a new request, and it does not queue it.

**Fix**
Wait for AWS to decide the open requests. Read the plan again later: `mctl cloud-account quota plan <id> --region <region>`.
To free room, ask AWS Support to close an open case that you no longer need (Ask first, it changes your AWS account).
No customer fix that skips the limits.

**Escalate**
No, in the first 7 days (the 7-day limit is a suggestion, UNVERIFIED). Escalate when a request stays `OPEN` longer and AWS shows no case update. Ask AWS Support first. Run:

```bash
bash <skill-folder>/scripts/support-bundle.sh --cloud-account <id> --org <org-id>
```

Include the `request budget` line and the request IDs.

---

## S66 Quota input refused (422)

**You see**
- API (status 422), `regions`: `regions must list at least one region`; `regions may list 10 regions at most`; `regions must be AWS region names such as us-east-1`.
- API (status 422), `codes`: `codes must be among L-34B43A08, ...`. For a request the text starts with `code must be among ...`.
- API (status 422 or a refused item), desired value: `the requested value must be a number`; `the requested value must be a positive finite number`; `the requested value <n> must be above the current limit <m>`. A value above 10000000 is also refused: `--desired` must be above 0 and at most 10000000.
- mctl, desired value: `Invalid value for '--desired'` (it must be above 0 and at most 10000000).
- MCP: ``regions` must list 1 to 10 AWS regions, for example ["us-east-1"]`; ``desired` must be a number above 0 and at most 10000000`; ``region` and `code` are required`.
- mctl: `The regions of cloud account <id> are not known. Run 'mctl cloud-account verify <id>' first, or name the regions with --region.`

**Check** (read-only)

```bash
mctl cloud-account show <id>
# good: a list of regions
mctl cloud-account quota plan <id> --region us-east-1
# good: a limit for each of the four quotas
# the four codes: L-34B43A08 (spot-standard), L-3819A6DF (spot-g), L-1216C47A (ondemand-standard), L-DB2E81BA (ondemand-g)
```

**Cause**
The request has a wrong region, a wrong code or a wrong value. `--desired` must be above 0, at most 10000000, and above the current limit. One call reads at most 10 regions.

**Fix**
Use AWS region names such as `us-east-1`. Use only the codes that `quota plan` prints. Do not type a code from memory.
Send a value that is above the current limit and no more than your first workload needs.
When the regions are not known, run `mctl cloud-account verify <id>` first (for verify problems, see reference/cloud-accounts.md).

**Escalate**
No. These are input errors.

---

## S67 Quota dialogue refused for the account

**You see**
- API (status 422), `QUOTA_AWS_ONLY`: `The quota dialogue works for AWS accounts only`.
- mctl: `quota plan reads AWS accounts only.`
- mctl: `Cloud account <id> is <status>; quota plan needs a connected account.`
- API (status 409), `ACCOUNT_NOT_VERIFIABLE`: `A cloud account in status '<status>' has no quota to read or request`, or `... cannot change its quota consent` (text not exact for the second form).
- mctl on create: `--allow-quota-requests applies to AWS and Azure only: Multicloud files no GCP quota request.`

**Check** (read-only)

```bash
mctl cloud-account list
# good: the account is AWS, and its status is verified or degraded
# bad:  another cloud, or a status such as failed, revoking or revoked
mctl cloud-account show <id>
```

**Cause**
The quota dialogue reads and files requests for connected AWS accounts only. A revoked or revoking account has no quota to read.

**Fix**
For GCE and Azure, request quota in the cloud console of that provider (see S74 for Azure).
For an account that is not connected, see reference/cloud-accounts.md.
No customer fix in Multicloud for a non-AWS account.

**Escalate**
No, for a non-AWS account. Escalate when an AWS account with status `verified` returns 409. Run:

```bash
bash <skill-folder>/scripts/support-bundle.sh --cloud-account <id> --org <org-id>
```

---

## S68 Quota read or request fails: service-linked role

**You see**
- mctl or API: `DependencyAccessDeniedException: most likely the account has no Service Quotas service-linked role (AWSServiceRoleForServiceQuotas). Module 1.0.3 or later creates it: apply it, wait a few minutes, then verify again. With manage_service_linked_roles = false, create the role yourself.`
- mctl `verify`: `quota NO <quota>: <error>`, then `quota WAIT   AWS may still apply an IAM change. Wait a few minutes, then run: mctl cloud-account verify <id>`.
- mctl `quota plan`: `unreadable: <error>` or `history unreadable: ...` (text not exact).

**Check** (read-only)

```bash
mctl cloud-account verify <id>
# good: "quota OK" lines
# bad:  "quota NO ..." with DependencyAccessDeniedException
mctl cloud-account show <id>
# the module version of the account, if it is shown
```

From your own AWS account (UNTESTED):

```bash
aws iam get-role --role-name AWSServiceRoleForServiceQuotas --query 'Role.RoleName'   # UNTESTED
# good: the role name
# bad:  NoSuchEntity
```

**Cause**
The first quota request of an AWS account needs the Service Quotas service-linked role. An older Multicloud Terraform module does not create it. AWS can also take a few minutes to apply an IAM change.

**Fix**
Apply the module version 1.0.3 or later (Ask first, it changes your AWS account):

```bash
mctl cloud-account terraform apply <id>
mctl cloud-account verify <id> --wait
```

With `manage_service_linked_roles = false`, create the role in your own account. For the Terraform steps, see reference/cloud-accounts.md.

**Escalate**
Escalate when the error stays 15 minutes after the apply and the role exists. Run:

```bash
bash <skill-folder>/scripts/support-bundle.sh --cloud-account <id> --org <org-id>
```

Include the module version and the exact error line.

---

## S69 Quota call times out or fails (504, 502, 500)

**You see**
- API (status 504), `QUOTA_DEADLINE`: `The cloud did not answer in time. Try again.`
- API (status 502), `QUOTA_UNAVAILABLE`: `The quota could not be read (<label>)` or `The cloud did not accept the quota request (<label>)`.
- API (status 500), `QUOTA_FAILED`: `The quota read failed` or `The quota request failed`.
- MCP, after a 5xx on `request_quota`: `The request may have been filed. Call get_quota_plan_data for this region and code (open_request) before you try again.`

**Check** (read-only)

```bash
mctl cloud-account quota plan <id> --region <region> --code <code>
# good: the plan answers, and it shows an OPEN request if the earlier call filed one
# bad:  the same error again
```

**Cause**
The cloud answered late or refused, or the call failed. A request can reach AWS even when Multicloud shows an error.

**Fix**
Run `quota plan` for the region and the code before you try again. If an `OPEN` request exists, do not file again (see S65).
If no request exists, wait 1 minute and repeat the call (Ask first, it changes state). One call reads at most 10 regions. Use fewer regions for a slow account.

**Escalate**
Escalate when the error repeats for more than 15 minutes. Run:

```bash
bash <skill-folder>/scripts/support-bundle.sh --cloud-account <id> --org <org-id>
```

Include the time, the region and the exact error text.

---

## S70 Pool stops adding nodes: cost cap

**You see**
- mctl `pool cluster <pool>`: `Nodes: N. Cost per hour: $X of $Y allowed.` with X at or near Y.
- Pool status `at_cost_cap` (a status that counts as running).
- Pods stay `Pending`. See reference/pools.md for the pod checks.

**Check** (read-only)

```bash
mctl pool cluster <pool>
# good: "Cost per hour" is clearly below "allowed"
# bad:  "Cost per hour" equals or is close to "allowed"
mctl pool show <pool>
mctl overview
# bad: an alert "pool_at_cost_cap"
```

**Cause**
The pool reached its cost ceiling per hour. Multicloud adds no more nodes until the cost falls or you raise the ceiling.

**Fix**
Raise the ceiling (Ask first, it changes cost and state):

```bash
mctl pool update <pool> --max-cost-per-hour <usd>
```

MCP door: `update_pool` with `max_cost_per_hour`. A raise is gated: when the payment gate is not passed, the update fails with 402 (see S60).
You may also reduce the load, or remove classes that you do not need (Ask first, it changes the pool).

**Escalate**
No, when `Cost per hour` is at the cap. Escalate when the cost is below the cap and the pool adds no node. Run:

```bash
bash <skill-folder>/scripts/support-bundle.sh --pool <pool> --org <org-id>
```

---

## S71 Egress threshold cannot be set

The egress threshold is a mail alert only. It stops nothing and bills nothing. The organization owners get at most one mail per cycle. Sizes are in decimal bytes (1 GB = 10^9 bytes).

**You see**
- API (status 404): `{"error":{"message":"Not found"}}`. The feature is not open for the organization.
- API, MCP (status 403): the text names the scope `org:admin`. An `org:write` key, or an MCP SSO sign-in, gets 403.
- mctl: `a number of bytes below 1000000 is refused: use a unit, e.g. 150GB`
- mctl: `'<value>' is not a size: use bytes or a number with GB or TB, e.g. 150GB`
- mctl or MCP: `'<value>' must be a whole number of bytes from 1 to 10^15 (1000 TB)`; MCP: `budget_bytes must be a whole number of bytes from 1 to 10^15, or null to clear`.

**Check** (read-only)

```bash
mctl billing
# good: an "Egress threshold: <n> GB" line, or "Egress (BYOC, YYYY-MM): ..." (the feature is open)
mctl auth status
# good: an owner SSO sign-in, or a key with the org:admin scope
```

**Cause**
The write needs an organization owner sign-in or an `org:admin` key. The feature is open for some organizations only. The size must be 1 byte to 10^15 bytes.

**Fix**
Use a unit (Ask first, it changes your settings):

```bash
mctl billing egress budget set 150GB
# good: "Egress threshold set: ... The organization owners get at most one mail per cycle ..."
mctl billing egress budget clear
# good: "Egress threshold cleared."
```

MCP door: `set_egress_budget` with `budget_bytes` (a whole number, or null to clear). It needs an `org:admin` key.
For a 403, sign in as an owner (`mctl auth login`) or use an `org:admin` key. For key scopes, see reference/access.md.
For a 404, the feature is not open yet. Send an email to support@multicloud.io with your organization slug.

**Escalate**
Escalate for a 404 that persists after support opened the feature. Run:

```bash
bash <skill-folder>/scripts/support-bundle.sh --pool <pool> --org <org-id>
```

Without a pool, use `--cloud-account <id>` if you have one. If you have none, email support@multicloud.io with the exact error text and the output of `mctl billing --json`.

---

## S72 Egress usage empty, partial or delayed

**You see**
- mctl `billing egress show`: a table `POOL TYPE STATUS TX MESH TX METERED THROUGH`, with the status `Not metered yet`, `Partial` or `Delayed`.
- mctl `billing egress workloads`: `No workload data yet`.
- API (status 400): `{"error":"bad_cycle","details":"cycle must be YYYY-MM"}`.
- Console, Usage & cost page, tab Egress (shown only when egress is on).

**Check** (read-only)

```bash
mctl billing egress show --cycle 2026-12
# good: status Metered, and a METERED THROUGH time that is recent
# bad:  Not metered yet (the pool has no data yet), Partial (some nodes are not metered), Delayed (the data is old, current cycle only)
mctl billing egress workloads --cycle 2026-12 --pool-id <pool-number>
# good: a table WORKLOAD NAMESPACE SENT
```

MCP door: `get_egress_usage` and `get_egress_workloads`. Replace the cycle with the month that you need, in the form `YYYY-MM`.

**Cause**
A new pool, or a new node, shows no data at first (how long this takes is UNVERIFIED). A `Delayed` status means the last data is old.

**Fix**
Wait for a new pool. Use the `YYYY-MM` form for `--cycle`.
No customer fix for `Partial` or `Delayed`. Read the table again later.

**Escalate**
Escalate when `Delayed` or `Partial` stays for more than 24 hours. Run:

```bash
bash <skill-folder>/scripts/support-bundle.sh --pool <pool> --org <org-id>
```

Include the `egress show` table.

---

## S73 API key limit reached (429)

**You see**
- API (status 429), `KEY_LIMIT`: `An organization may hold at most 25 enabled API keys. Revoke one before issuing another.`
- API (status 429), `EXTEND_KEY_LIMIT`: `An organization may hold at most 10 enabled Extend keys. Revoke one before issuing another.`
- Console, Account > API keys: `Your organization has the maximum of 25 API keys. Revoke a key to create a new one.` or `Your organization has the maximum of 10 Extend keys. Revoke a key to create a new one.`
- A key with an `extend` or `infra` scope can also return 402 (see S60).

**Check** (read-only)

```bash
mctl auth status
# good: you are signed in as an owner
```

Count the enabled keys in the console, Account > API keys. No mctl command lists the keys.

**Cause**
An organization holds at most 25 enabled API keys and at most 10 enabled Extend keys.

**Fix**
Revoke keys that you do not use, in the console, Account > API keys (Ask first, a revoked key stops working at once). Then issue the new key.
For key creation and scopes, see reference/access.md.

**Escalate**
No. Escalate only when you have fewer enabled keys than the limit and the error stays. Run:

```bash
bash <skill-folder>/scripts/support-bundle.sh --pool <pool> --org <org-id>
```

Without a pool, use `--cloud-account <id>` if you have one. If you have none, email support@multicloud.io with the exact error text and the output of `mctl billing --json`.

---

## S74 Azure nodes stop at a regional quota

**You see**
- Azure nodes do not start above a regional quota (for example public IP addresses; the number differs per subscription). The cloud answer names a quota, for example public IP addresses (text not exact).
- Pods stay `Pending`. See reference/pools.md.

**Check** (read-only; UNTESTED)

```bash
az vm list-usage --location <region> -o table      # UNTESTED, vCPU quotas
az network list-usages --location <region> -o table # UNTESTED, public IP addresses and other network quotas
# good: each Current value is below its Limit
# bad:  a row where Current value equals Limit (the exact quota name is UNVERIFIED)
mctl cloud-account verify <id>
# the quota items of an Azure account show in the verify output
```

**Cause**
The Azure subscription has a low quota in the region. Multicloud files no quota request for Azure.

**Fix**
Request an increase in the Azure portal (Help + support, then a new quota request). Ask first: this changes your subscription.
You may also use a second region. For the Azure account itself, see reference/cloud-accounts.md.

**Escalate**
No. Quota is between you and Azure. Escalate only when the quota is high enough and nodes still fail to start. Run:

```bash
bash <skill-folder>/scripts/support-bundle.sh --cloud-account <id> --org <org-id>
```

Include the region and the output of the `az` command.

---

## Test record

Run on 2026-11-18 by the skill authors.

**Tested with `mctl` 0.12.0** (read-only, on a test organization): `cloud-account list`, `cloud-account show`, `quota plan`, `overview`. The output format may differ in 0.34.0 (UNVERIFIED).

**Not tested (marked `UNTESTED` or below):** every `aws` and `az` command; `mctl cloud-account verify`; `mctl pool update`; `mctl pool wake` (it changes state); `mctl cloud-account quota allow`, `revoke` and `request` (they change state); the payment gate and egress texts (taken from the mctl 0.34.0 messages, not triggered on a live organization); any check that needs a live pool.
