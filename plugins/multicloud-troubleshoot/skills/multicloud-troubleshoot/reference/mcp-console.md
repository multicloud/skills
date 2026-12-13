# mcp-console: symptom, checks, fix

This file covers three doors: the Multicloud MCP server (`https://mcp.multicloud.io/mcp`), the web console (`https://www.multicloud.io/console` and `https://www.multicloud.io/account`) and the Claude plugins (`multicloud/skills`).
Placeholders: `<org-id>` is an organization slug, `<pool>` is a pool name, `<skill-folder>` is the folder of this skill, `<name>` is a plugin name without the `multicloud-` prefix, `<id>` is a number from a list.
Several organizations: add --org <org-id> to every mctl line (SKILL.md Rule 4).
Texts are for mctl 0.34.0. A line marked UNTESTED was not run by the skill authors.
Sign-in, organization and API key problems of mctl are in reference/access.md. This file keeps the parts that are specific to MCP, the console and plugins.

| Case | You see (first sign) | Door |
|---|---|---|
| S160 MCP add refused, OAuth fails | `This service doesn't accept sign-ins from Claude Code` or `Invalid or expired OAuth token` | MCP |
| S161 No credential or bad key | `No authentication provided.` or `Invalid API key` (401) | MCP |
| S162 Two credentials, or key check down | `Send one credential: the Authorization header or the X-API-Key header, not both.` or `authentication_unavailable` | MCP |
| S163 Catalog role missing | `Catalog access requires the catalog role` (403 `insufficient_scope`) | MCP |
| S164 Write tool has no sign-in | `This request has no sign-in and no key.` | MCP |
| S165 Choose an organization | `Choose an organization` or `You are not a member of that organization` | MCP, mctl |
| S166 No organization, create fails | `This sign-in belongs to no organization` or `Set up your organization` | MCP, console |
| S167 API key lacks a scope | `This tool needs an API key with the '<scope>' scope.` | MCP |
| S168 Owner only, or human only | `Organization owner role required` or `This route needs a direct sign-in` | MCP, console |
| S169 Tool failed, rate limit | `API request failed: ...` or `Too many requests` | MCP |
| S170 Catalog search refused or empty | `Invalid filter parameters` or `No servers found matching your criteria.` | MCP |
| S171 confirm_token refused | `The confirm_token is not valid for this call.` | MCP |
| S172 Skill or doc not found | `Unknown skill '<name>'` or `Unknown doc '<doc>'` | MCP |
| S173 A tool is missing | The tool is not in the tool list (text not exact) | MCP |
| S174 Plugin install fails | `Permission denied (publickey)` | Plugins |
| S175 Plugin update shows nothing new | `already at the latest version` | Plugins |
| S176 Console asks to sign in | `Session Expired`, `Sign in to watch your pools` | Console |
| S177 Console shows no pool or no data | `This pool does not exist or you cannot see it` | Console |
| S178 Console action refused | `The request is not valid.` or `A cloud account you add is not verified yet.` | Console |
| S179 Support access | `Only an organization owner can allow support access.` | Console, mctl |

## S160 MCP add refused, OAuth fails

**You see**
- MCP, Claude Code: `This service doesn't accept sign-ins from Claude Code` (text not exact: the client prints it, not Multicloud).
- MCP, after sign-in: HTTP 401 `invalid_token` with `Invalid or expired OAuth token`.

**Check**
```bash
claude mcp list     # good: a line for multicloud with https://mcp.multicloud.io/mcp and a connected state
                    # bad: the line shows a failed or sign-in state (the wording depends on the client version)
```
Inside Claude Code, run `/mcp` and read the state of `multicloud`.
Check that the connector URL ends in `/mcp`.
Check that no static `Authorization` header is set in the client configuration. A static header stops the OAuth flow.

**Cause**
The identity server refuses clients that register themselves. Multicloud uses one fixed public client id, `multicloud-mcp-client`.
A client that registered itself, or an old token from another issuer, gets the generic text `Invalid or expired OAuth token`. The server gives one text for an expired token, a wrong audience and a wrong issuer.

**Fix**
Ask first. This removes and adds the connector.
```bash
claude mcp remove multicloud --scope user
claude mcp add --transport http --scope user --client-id multicloud-mcp-client --callback-port 33418 multicloud https://mcp.multicloud.io/mcp
```
If port 33418 is busy, pick another `--callback-port`.
Then run `/mcp` in Claude Code and choose `multicloud` to sign in.
For `mcp-remote`, add `--static-oauth-client-info '{"client_id":"multicloud-mcp-client"}'`.
For Claude Desktop or claude.ai, remove the custom connector and add it again with the URL `https://mcp.multicloud.io/mcp`.

**Escalate**
Escalate when the sign-in fails after the re-add. Send the client name and version, the exact text, the time (UTC) and the output of `claude mcp list`. Check that the output holds no key before you send it.
Do not send a token. A bundle does not apply here because no pool is involved.

## S161 No credential or bad key

**You see**
- MCP: HTTP 401 `unauthorized`: `No authentication provided. Send an OAuth token or an organization API key in the Authorization header (Authorization: Bearer <token-or-key>).`
- MCP: HTTP 401 `invalid_token`: `Authorization header must use Bearer scheme`.
- MCP: HTTP 401 `invalid_token`: `Invalid API key`.
- MCP: HTTP 401 `invalid_token`: `The Bearer value is not an OAuth token or an organization API key`.
- MCP, header `X-API-Key` only (deprecated): HTTP 401 `invalid_api_key`: `Invalid API key`.

**Check**
```bash
[ -n "$MULTICLOUD_API_KEY" ] && echo set   # good: "set" when you use a key from the shell; this does not prove that the MCP client holds the key
mctl auth status                           # good: "The sign-in works." or "The key works."; bad: "Method: none." or "The sign-in does not work: ..."
```
Check in the MCP client configuration that the header is `Authorization: Bearer <key>`. Do not print the key.
Check that the key starts with `mca_` (keys that start with `mcc_`, `mck_` or `mci_` from older releases also work). A bare UUID key gives the text `The Bearer value is not an OAuth token or an organization API key`.
Check on `https://www.multicloud.io/account` (API keys) that the key exists and is not revoked.

**Cause**
The client sends no header, a header with another scheme, or a key that the server refuses (revoked, deleted or wrong).

**Fix**
Ask first. Create a new key on the API keys page, with the scopes the tools need (S167). An organization owner does this.
Put the new key in the client configuration as `Authorization: Bearer <key>`. Never paste the key in a chat or in a tool argument.
For a sign-in without a key, remove the header and re-add the connector (S160).

**Escalate**
Escalate when a new key is refused. Send the first 4 characters of the key (never the key), the exact text, the time (UTC) and the organization slug.
```bash
bash <skill-folder>/scripts/support-bundle.sh --pool <pool> --org <org-id> --no-cluster
```
Use this bundle command only when a pool is involved.

## S162 Two credentials, or key check down

**You see**
- MCP: HTTP 400 `invalid_request`: `Send one credential: the Authorization header or the X-API-Key header, not both.`
- MCP: HTTP 503 `authentication_unavailable`: `The API key could not be validated right now. Retry shortly.` (header `Retry-After: 5`).

**Check**
```bash
# Read the headers in the MCP client configuration (do not print the key value).
# good: one of the headers Authorization or X-API-Key
# bad: both headers
```

**Cause**
For 400: the client sends two credentials. For 503: the server cannot check the key at this time. The state is temporary.

**Fix**
For 400, ask first. Remove the `X-API-Key` header (deprecated) and keep `Authorization: Bearer <key>`.
For 503, wait 5 seconds and run the call again. No customer fix is needed.

**Escalate**
Escalate when the 503 text stays for more than 5 minutes. Send the time (UTC) of the first and last failure and the exact text.
Send no key. A bundle does not apply here.

## S163 Catalog role missing

**You see**
MCP: HTTP 403 `insufficient_scope`: `Catalog access requires the catalog role`.

**Check**
```bash
# In Claude Code, run /mcp and read the state of multicloud.
# good: connected with a sign-in (OAuth)
# bad: the same 403 after a new sign-in
```
An API key never gives this text. A key without a scope gives the text in S167.

**Cause**
The signed-in user does not hold the role that catalog access needs. Every user should hold this role by default, so this text points to a problem on the Multicloud side. A new sign-in does not help.

**Fix**
No customer fix. The Multicloud support adds the role (see Escalate).

**Escalate**
Escalate for this text. Send the email address of the signed-in user, the time (UTC) and the exact text.
Do not send a token. A bundle does not apply here.

## S164 Write tool has no sign-in

**You see**
- MCP: `This tool needs a sign-in or an organization API key on the MCP connection. Sign in with SSO, or set the header 'Authorization: Bearer <key>' in the MCP client configuration. The X-API-Key header also works, but it is deprecated. Never put the key in a tool argument. This request has no sign-in and no key.`
- MCP: `The identity server refused to use your sign-in for this tool (<code>). Sign in again, then retry.`
- MCP: `The identity server could not be reached to use your sign-in. Retry shortly.`
- MCP: `SSO write tools are not configured on this MCP server. Use an organization API key in the header 'Authorization: Bearer <key>' instead.`

**Check**
```bash
claude mcp list          # good: multicloud is connected; bad: a failed or sign-in state
# In Claude Code, run /mcp and read the state of multicloud.
# Then run the tool get_account_overview with the slug <org-id>:
# good: the overview returns
# bad: the same text as before
```

**Cause**
The connection holds no sign-in and no key, or the sign-in is old, or the identity server did not answer.

**Fix**
Ask first. Sign in again: run `/mcp`, choose `multicloud`, choose to authenticate. If this fails, follow S160.
For the 503 text, wait and run the call again.
For `SSO write tools are not configured`, use an organization API key in the `Authorization` header (see S167 for scopes). Never put the key in a tool argument.

**Escalate**
Escalate when a fresh sign-in still gives the same text. Send the tool name, the exact text, the time (UTC) and the organization slug.
Send no token and no key. A bundle does not apply here.

## S165 Choose an organization

**You see**
- MCP and API: HTTP 403 `Choose an organization`, details `This sign-in belongs to several organizations: <a>, <b>. Send the header X-Organization: <slug>.` The MCP wraps it as `API request failed: {...}`.
- API: HTTP 403 `You are not a member of that organization`, details `X-Organization names '<slug>', which this sign-in does not belong to.`
- MCP: `This sign-in acts for the organization '<selected>' (header X-Organization). The slug argument names another organization. A sign-in cannot act for another organization on this connection.`
- MCP: `` `slug` must be an organization slug (letters, digits, '-', '_' or '.') `` (HTTP 400).
- mctl: `You belong to several organizations (<a>, <b>). Name one with --org or MULTICLOUD_ORG.`
- mctl: `You are not a member of '<slug>'. Your organizations: <a>, <b>.`

**Check**
```bash
mctl auth status      # good: the line "Organizations:" lists your slugs; bad: the slug you use is not in the list
# Read the slug in the tool call. good: one of your organization slugs; bad: a display name, a space or another slug.
# Read the header X-Organization in the MCP client configuration. good: empty, or the same slug as the tool argument.
```

**Cause**
A sign-in that belongs to several organizations must name one. The slug in the tool argument and the header `X-Organization` must name the same organization. A sign-in cannot act for an organization it does not belong to.

**Fix**
Ask first. For an MCP tool, set the tool input `slug` to `<org-id>`.
For one fixed organization on a connection, set the client header `X-Organization: <org-id>` and use the same slug in the tool calls.
For mctl, add `--org <org-id>` or run `export MULTICLOUD_ORG=<org-id>` in the shell. See reference/access.md S1.
Ask an owner of the other organization to add you if you are not a member.

**Escalate**
Escalate when you are a member (the Console shows it) and the text says you are not. Send the slug, the exact text and the time (UTC).
```bash
bash <skill-folder>/scripts/support-bundle.sh --pool <pool> --org <org-id> --no-cluster
```
Use the bundle command only when a pool is involved.

## S166 No organization, create fails

**You see**
- Console: page `Set up your organization` with the cards `Join your organization` and `Create an organization`.
- MCP and API: HTTP 403 `This sign-in belongs to no organization`.
- mctl: `Your sign-in holds no organization. Ask an owner of your organization to add you, then run: mctl auth login`
- MCP, tool `create_organization`: `Verify your email (check your inbox), then reconnect the Multicloud connector so it picks up the verified sign-in.`
- MCP, tool `create_organization`: `The limit of new organizations per user per day is reached. Do not retry today. Use an existing organization, or try again tomorrow.`
- MCP, tool `create_organization`: `This tool needs a sign-in. An API key belongs to an existing organization, so it cannot create one. Connect with a Multicloud sign-in (OAuth), then call this tool again.`
- MCP, tool `create_organization`: `The organization could not be created because of a name clash. Retry once, with the same display name or another one.`
- MCP, tool `create_organization`: `The sign-in carries no email address, or no email verification status. Reconnect the Multicloud connector to get a new sign-in.`
- Console, join request: `That organization has no owner to ask. Create your own organization instead.` and `You have sent several join requests today. Try again tomorrow.`

**Check**
```bash
mctl auth status      # good: "Organizations:" lists a slug; bad: "Organizations: none"
# Open https://www.multicloud.io/console and sign in.
# good: the console home; bad: the page "Set up your organization"
# Check your inbox for the email verification message.
```

**Cause**
The new user has no organization yet. A user must join one (an owner approves the request) or create one. `create_organization` works only with a sign-in (not an API key), needs a verified email and allows 2 new organizations per user per day.

**Fix**
Ask first. On the page `Set up your organization`, choose `Join your organization` and wait for an owner to approve, or choose `Create an organization`.
With an AI agent, ask it to create the organization with `create_organization`. The connector needs no reconnect afterwards. Reconnect only when another tool does not see the new organization.
After a join, run `mctl auth login` again so the new sign-in holds the organization.
See also reference/access.md S1.

**Escalate**
Escalate when the owner has no access to approve, or the email stays unverified. Send the email address of the user, the exact text and the time (UTC).
A bundle does not apply here.

## S167 API key lacks a scope

**You see**
- MCP: `This tool needs an API key with the '<scope>' scope. The key of this connection does not have it. An organization owner creates a key with that scope on the API Keys page.`
- MCP: `The API key of this connection could not be checked. Retry, or reconnect.`

**Check**
Read the scope in the text. Compare it with the scopes of the tool:
- `catalog`: catalog tools.
- `org:read`: `get_account_overview`, `get_billing`, `list_org_pools`, `get_pool_cluster`, `list_pool_classes`.
- `org:write`: `update_pool`.
- `extend`: `list_pools`, `get_pool`, `hibernate_pool`, `wake_pool`, `delete_pool`, the peering tools, the Extend ingress and hostname tools, `create_extend_pool` (without `cloud_accounts`).
- `org:admin`: `rotate_pool_credentials`, `get_pool_credential_rotation`, `set_egress_budget`.
- `infra`: the cloud account connect tools, `request_quota`, `create_extend_pool` with `cloud_accounts`, `update_pool` with `cloud_accounts`.
```bash
mctl auth status --org <org-id>   # good: "Grants in <org-id>: ..." lists the scope; bad: "Grants: unknown (...)" or the scope is not in the list
# Or run the tool get_account_overview with the slug <org-id> and read your_access.
```

**Cause**
One MCP connection carries one key. The key has a fixed list of scopes. The server caches a checked key for about 30 seconds.

**Fix**
Ask first. An organization owner creates a key with the missing scope on `https://www.multicloud.io/account` (API keys).
Put the new key in the client configuration as `Authorization: Bearer <key>`. Never paste the key in a chat or in a tool argument.
For the text `could not be checked`, wait one minute and run the call again.

**Escalate**
Escalate when the key has the scope and the server still refuses it. Send the first 4 characters of the key (never the key), the tool name, the scope in the text and the time (UTC).
A bundle does not apply here.

## S168 Owner only, or human only

**You see**
- API: HTTP 403 `Organization owner role required`, details `You are not an owner of '<slug>'.`
- MCP, tool `create_pool`: `Creating a <type> pool through POST /orgs/{slug}/pools needs an organization owner signed in with SSO (OAuth). An API key cannot do it. Sign in with SSO and call create_pool again.`
- Console: `Only an owner can do this.`, `Only an owner can manage ingress.`, `Only an owner can manage peerings.`, `Only an owner can run this report.`
- API: HTTP 403 `This route needs a direct sign-in`.
- API: HTTP 401 `Token not accepted`.

**Check**
```bash
mctl auth status --org <org-id>    # good: "Grants in <org-id>:" lists the grants and the source (owner, member or key)
# Open https://www.multicloud.io/account (Members) and read your role in the organization.
```

**Cause**
Some actions need an organization owner who signed in with SSO. A key cannot do them. Some routes need a direct human sign-in, not an AI assistant. An MCP token does not work on the API directly.

**Fix**
Ask first. Ask an owner of the organization to do the action, or to change your role on the Members page.
For `create_pool`, sign in with SSO as an owner and call the tool again. For an Extend pool, the tool `create_extend_pool` works with a key that has the `extend` scope.
For a route that needs a direct sign-in, use the console or `mctl auth login`.

**Escalate**
Escalate when you are an owner and the text says you are not. Send the slug, the exact text, the time (UTC) and the output of `mctl auth status --org <org-id>`.
A bundle does not apply here.

## S169 Tool failed, rate limit

**You see**
- MCP: `API request failed: <message>` with a status. Variants: `unexpected redirect (not followed)`, `response was not a JSON object` (502), `<ExceptionType>`.
- MCP: `API request failed: <CODE1>, <CODE2>` for Skipper app tools.
- MCP, API: HTTP 429 `{"error":{"message":"Too many requests","details":"Rate limit exceeded. Try again in N minutes.","status":429}}`.
- Console: `Too many requests. Try again later.`

**Check**
Read the message after `API request failed:`. It names the real cause.
```bash
mctl auth status      # good: "The sign-in works." or "The key works."; bad: an error text (then follow S160 to S165)
# For 429, count the calls of the last minute. A loop in an agent is the usual cause.
```

**Cause**
The text `API request failed:` is a prefix. The text after it names the real cause. The 429 text always says "minutes", whatever the wait is. The response has no `Retry-After` header. A 5xx on a quota request can still file the request: call `get_quota_plan_data` to check before you retry.

**Fix**
For 429, stop the loop, wait 1 to 5 minutes and run the call again. No state changes.
For another message, use the case for that text: S161 to S168 for sign-in and organization, reference/quota-billing.md for a payment gate or a quota text.
For 5xx on a quota request, check with `get_quota_plan_data` before you ask again.

**Escalate**
Escalate for 5xx that stays for more than 10 minutes. Send the tool name, the exact text, the time (UTC) and the organization slug.
```bash
bash <skill-folder>/scripts/support-bundle.sh --pool <pool> --org <org-id> --no-cluster
```
Use the bundle command only when a pool is involved.

## S170 Catalog search refused or empty

**You see**
- MCP: `API request failed: Invalid filter parameters` (the reason is not shown in the MCP text).
- MCP: `No servers found matching your criteria.` or `No servers found with processor frequency ≥ <X> GHz.`
- MCP, tool `compare_servers`: `Please provide a list of server IDs to compare.`, `Server IDs must be integers.`, `Compare at most 20 servers at a time.`, `No server data returned for the provided IDs.`

**Check**
```bash
# Run the tool get_valid_field_values first. It lists the valid values (cached about 60 seconds).
# Check each filter against these limits:
#   text filters             only letters, digits, hyphens, underscores (instance type also allows dots)
#   regex                    at most 100 characters, at most 5 nested groups
#   refused regex forms      (.*)*  (.+)+  (a|b)*  (a|b)+  \1  (?=  (?!  (?<  (?i)  and counted quantifiers like {n,m}
#   max_risk                 0 to 5 (servers with unknown risk are excluded)
#   min_availability_score   1 to 10
#   min_accelerator_fraction 0 to 1
#   max_vcpus                at least min_vcpus
#   sort_order               asc or desc
# good: every filter is inside the limits
# bad: a filter is outside a limit
```

**Cause**
The server refuses a filter outside the limits. The 400 reason (for example `invalid regex pattern`) does not reach the MCP text. An empty result means no server matches all filters. `min_total_accelerator_memory_gb` counts all accelerators of the instance.

**Fix**
Simplify the regex (for example `eu-.*`). Remove the refused forms. Relax one filter at a time.
For `compare_servers`, pass at most 20 integer server IDs from a search result.
No state changes.

**Escalate**
Escalate when a valid filter gives `Invalid filter parameters`. Send the full tool call arguments (no secrets) and the time (UTC).
A bundle does not apply here.

## S171 confirm_token refused

**You see**
- MCP: `The confirm_token is not valid for this call. Nothing was changed. Call the tool again without confirm_token to get a new token.`
- MCP: `The confirm_token expired. Nothing was changed. Call the tool again without confirm_token to get a new token.`
- MCP: `This server cannot confirm a destructive action now. Nothing was changed.`

**Check**
```bash
# Tools with a confirm_token: delete_pool, delete_peering, delete_app and the tools that remove a hostname.
# Time between the first call and the second call: good: under 300 seconds; bad: more.
# Arguments of the second call: good: the same as the first call; bad: any change.
```

**Cause**
The token is bound to the tool, the arguments and the caller. It expires after 300 seconds. A changed argument gives a new need for a token. Nothing is deleted when the token is refused.
Some clients show a form instead of a token.

**Fix**
Ask first. Call the tool again without `confirm_token`. Read the new answer with the user. Then call the tool with the new token and the same arguments.
For the text `cannot confirm a destructive action now`, wait and try again later.

**Escalate**
Escalate when a fresh token is refused again. Send the tool name, the exact text and the time (UTC). Send no token.
A bundle does not apply here.

## S172 Skill or doc not found

**You see**
- MCP: `Unknown skill '<name>'. Valid skills: ...`
- MCP: `Unknown file '<file>'. Valid files: ...`
- MCP: `Unknown doc '<doc>'. Valid docs: ...`
- MCP: `Unknown section '<section>'. Valid sections: ...`
- MCP: `query must not be empty`
- MCP: `Multicloud docs are not reachable right now: <reason>`

**Check**
```bash
# Read the list of valid names in the text. Use one name from the list.
# Run get_skill with name=multicloud-troubleshoot and file=reference/mcp-console.md.
# good: the file text returns; bad: "Unknown file"
# For a doc: run search_docs with a query first, then get_doc with a name from the result.
```

**Cause**
The name or file is not in the list. The server skills come from the public repository `multicloud/skills` at a fixed release, so the server may hold an older text than the repository. For `not reachable`, the docs source does not answer at this time.

**Fix**
Use a name from the `Valid ...` list in the text. For `query must not be empty`, give a query.
For `not reachable`, wait and try again.
For the newest skill text, update the plugin (S175) or read `https://github.com/multicloud/skills`.
A step in a guide may run only the tools in `runnable_tools`, after the user confirms the exact arguments.

**Escalate**
Escalate when `not reachable` stays for more than 15 minutes. Send the exact text and the time (UTC).
A bundle does not apply here.

## S173 A tool is missing

**You see**
A tool from this guide is not in the tool list of the MCP client. The error text comes from the client, not from Multicloud (text not exact).

**Check**
```bash
claude mcp list         # good: multicloud is connected
# In Claude Code, run /mcp and open the tool list of multicloud.
# good: the tool name is there; bad: the tool is missing
# Check the spelling. Tool names use underscores, for example get_account_overview.
```
A customer cannot read the version of the MCP server.

**Cause**
The client keeps an old tool list, or a tool needs the connection of a sign-in or a key with a scope, or the tool does not exist in the server you reach (a customer cannot confirm this).

**Fix**
Ask first. Reconnect the connector: run `/mcp`, choose `multicloud`, choose to reconnect. Then restart the client.
If the tool is still missing, use the documentation tools (`search_docs`, `get_doc`) or `get_skill`, or use mctl for the same action.

**Escalate**
Escalate when the tool is missing after a restart. Send the tool name, the client name and version, and the list of tool names that the client shows.
A bundle does not apply here.

## S174 Plugin install fails

**You see**
- Plugins: `Permission denied (publickey)`.
- Plugins: `Could not read from remote repository`.
- Plugins: `Host key verification failed`.
- Plugins: the install command finds no plugin (the plugin name has the wrong suffix such as `@skills`).

**Check**
```bash
claude plugin list      # good: the plugin is listed with a version; bad: it is not listed
```
Check the install line. Good: `multicloud-<name>@multicloud`. Bad: `multicloud-<name>@skills`. The marketplace name is `multicloud`, not the repository name.
Check whether your company policy refuses new marketplaces (`strictKnownMarketplaces`). Then only an administrator can change it.

**Cause**
Claude Code reads the public repository `multicloud/skills` over SSH, and SSH has no key or no known host. The repository is public, so HTTPS needs no sign-in.

**Fix**
Ask first. Run the install over HTTPS:
```bash
CLAUDE_CODE_PLUGIN_PREFER_HTTPS=1 claude plugin marketplace add multicloud/skills && claude plugin install multicloud-<name>@multicloud
```
Plugin names: onboarding, workstation, aws-account-setup, connect-aws, connect-google-cloud, connect-azure, quota, extend, troubleshoot, ci-pool, guide, progress, advisor. The plugin skipper-deploy has no `multicloud-` prefix: its full name is `skipper-deploy@multicloud`.
To remove all state, run `claude plugin marketplace remove multicloud` (it also uninstalls the plugin), then add it again.
A plugin is optional. The MCP connection at `https://mcp.multicloud.io/mcp` gives the same skills without a plugin.

**Escalate**
Escalate when HTTPS also fails. Send the exact text, the output of `claude plugin list` and the Claude Code version.
A bundle does not apply here.

## S175 Plugin update shows nothing new

**You see**
Plugins: `already at the latest version`, and the skill text is old.

**Check**
```bash
claude plugin list      # good: shows the installed version of multicloud-<name>; bad: the version is older than the newest release in the public repository multicloud/skills
```

**Cause**
`claude plugin update` compares versions, not content. The local copy of the marketplace stays old until you refresh it.

**Fix**
Ask first. Refresh the marketplace, update the plugin, then restart Claude Code:
```bash
claude plugin marketplace update multicloud
claude plugin update multicloud-<name>@multicloud
```
Restart Claude Code after the update. A running session does not load the new text.
To read the newest text without the plugin, call `get_skill` over MCP (S172).

**Escalate**
Escalate when the version in the repository is newer and the update does not change it. Send the output of `claude plugin list` and the Claude Code version.
A bundle does not apply here.

## S176 Console asks to sign in

**You see**
- Console: `Sign in to see your account.` with a `Sign in` button.
- Console, page `Session Expired`: `Your session has expired and could not be refreshed.` and `Please sign in again to continue.`
- Console: `Sign in to watch your pools` and `Your session ended. Sign in again to see live nodes and spend.`
- Console, page `Authentication Server Unavailable`: `We are unable to connect to the authentication server at this time.`
- Console, page `Authentication Code Expired`: `Your authentication code has expired. This usually happens if you take too long to complete the sign-in process.`
- Console, other pages: `OAuth Sign-In Error`, `OAuth Callback Error`, `Callback Error`, `Account Creation Error`, `Email Account Creation Error`, `Email Sign-In Error`.
- Console, page `Account Not Linked`: `This account is not linked to your profile.`
- Console, page `Invalid Credentials`: `The credentials you provided are incorrect.`
- Console, page `Session Required`: `You must be signed in to access this page.`
- Console, API call: `Sign in again.` (401).

**Check**
```bash
# Open https://www.multicloud.io/console in a new private window.
# good: the sign-in page; bad: the same error page
# For "Account Not Linked": use the same sign-in method as the first time.
```

**Cause**
The session ended, the sign-in code expired (the sign-in took too long), or the sign-in server did not answer. `Account Not Linked` means the account was first created with another sign-in method.

**Fix**
Ask first. Choose `Sign in` and finish the sign-in without a pause. Use the original sign-in method for `Account Not Linked`.
For `Authentication Server Unavailable`, wait a few minutes and try again.
For an MCP or mctl sign-in, see S160 and reference/access.md S1.

**Escalate**
Escalate when the same error page shows after two clean sign-ins. Send the page title, the message, the sign-in method, the time (UTC) and the email address. Send no password.
A bundle does not apply here.

## S177 Console shows no pool or no data

**You see**
- Console, Monitor: `This pool does not exist or you cannot see it` and `Check the link. The pool may have been deleted, or it belongs to another organization.`
- Console, Monitor: `This pool is gone`, `Monitor could not load`, `Monitor is not available yet`.
- Console, home: `Your pools could not be loaded`, `Live updates stopped`.
- Console, pool page: `Node data is not available`.
- Console, usage: `Your role cannot read usage` and `Ask an owner of your organization for access.`
- Console, activity: `Event not found`.
- Console, API call: `Not found.` (404) or `Only an owner can do this.` (403).

**Check**
```bash
# In the console, read the organization name at the top of the left menu.
# good: the organization that owns the pool; bad: another organization (use the switcher)
mctl pool list --org <org-id>         # good: the pool is listed; bad: only the header line, or the pool is not there
mctl pool show <pool> --org <org-id>  # read the pool state; a hibernated pool has no live nodes
```

**Cause**
The pool belongs to another organization, the pool was deleted, your role cannot read the page, or the read failed at this time. `Node data is not available` means the node list failed to load while the pool page loaded.

**Fix**
Change the organization in the switcher, then open the pool again. Ask an owner to change your role if the page needs a higher role.
Reload the page or choose `Try again` for a failed read. No state changes.
For a payment gate message (`Open Billing`), see reference/quota-billing.md.
For a pool that is hibernated or slow to wake, see reference/pools.md.

**Escalate**
Escalate when the pool is in `mctl pool list` and the console cannot show it. Send the page address (no secrets), the exact text and the time (UTC).
```bash
bash <skill-folder>/scripts/support-bundle.sh --pool <pool> --org <org-id> --no-cluster
```

## S178 Console action refused

**You see**
- Console: `The request is not valid.` (409, 415 or 422).
- Console: `A cloud account you remove still has nodes of this pool. Hibernate the pool, or wait until its nodes on that account are gone.`
- Console: `A cloud account you add is not verified yet. Verify it under Account > Cloud accounts, then try again.`
- Console: `The token is not valid. Get a new token.` (410).
- Console: `The service is not available. Try again later.` (503).
- Console: `The request failed. Try again later.`
- Console, payment gate: `Your organization has not passed the payment gate. Send an email to support@multicloud.io.` with an `Open Billing` button.

**Check**
```bash
mctl cloud-account show <id> --org <org-id>   # good: "Status: verified (Ready)"; bad: another status, and a "Reason" line
mctl pool show <pool> --org <org-id>          # read the pool state before you remove an account from it
```
Read the message. It names the object (cloud account or pool).

**Cause**
The action conflicts with the state of the pool or the cloud account. A cloud account must be verified before a pool can use it. A cloud account with nodes cannot leave a pool.

**Fix**
Ask first. Verify the cloud account (see reference/cloud-accounts.md), or hibernate the pool, or wait until the nodes are gone. Then do the action again.
For `The token is not valid`, ask the owner for a new link or token.
For 503, wait and try again.
For the payment gate, see reference/quota-billing.md.

**Escalate**
Escalate when the state is right and the message stays. Send the text, the page, the time (UTC) and the pool or cloud account id.
```bash
bash <skill-folder>/scripts/support-bundle.sh --pool <pool> --org <org-id> --no-cluster
# or, for a cloud account:
bash <skill-folder>/scripts/support-bundle.sh --cloud-account <id> --org <org-id> --no-cluster
```

## S179 Support access

**You see**
- Console, pool Settings tab: `Only an organization owner can allow support access.`
- Console, buttons `Allow support access` and `Extend support access`; row `Support may log in until <time>`.
- Console, dialog `Revoke support access?`: `Support cannot start a new login to this pool. A login that is already open can last up to 30 minutes.`
- mctl: `--for must be between 5m and 168h, not <N> seconds.`
- mctl, after allow: `Created consent <id>: support may log in to pool <pool> until <time>` or `Extended consent ...`.
- mctl, after revoke: `Revoked consent <id>.`

**Check**
```bash
mctl ssh support list --org <org-id>                   # good: a row for the pool with STATE active; bad: no row, or STATE ended
mctl ssh support list --include-expired --org <org-id> # also shows the consents that ended in the last 7 days
```
The table has the columns ID, ORG, POOL, CREATED_BY, EXPIRES_AT, STATE and CERTS.

**Cause**
Multicloud support can log in to the nodes of a pool only while an organization owner allows it. Each login uses a certificate that lasts 30 minutes. A member who is not an owner cannot allow or revoke it.

**Fix**
Ask first. This changes who can log in. An organization owner allows access in the console (pool Settings tab, `Allow support access`) or with mctl (UNTESTED):
```bash
mctl ssh support allow --pool <pool> --for 4h --org <org-id>   # UNTESTED; 4h is the default; the range is 5m to 168h
```
To stop access, run the revoke command with the consent id from the list (UNTESTED), or choose `Revoke` in the console:
```bash
mctl ssh support revoke <id> --org <org-id>   # UNTESTED
```
A certificate that was issued before the revoke can last up to 30 minutes.

**Escalate**
Escalate with the support address `support@multicloud.io` after the owner allows access. Send the pool name, the organization slug and the end time of the consent.
```bash
bash <skill-folder>/scripts/support-bundle.sh --pool <pool> --org <org-id> --no-cluster
```

## Test record

Run by the skill authors on mctl 0.12.0 (read-only, on a test organization): `mctl auth status`, `mctl pool list`, `mctl pool show`, `mctl ssh support list`, and the error `Your session ended`. The lines `Grants in <org-id>: ...` and `The sign-in works.` are for mctl 0.34.0 and were not run with 0.12.0.

Not run: `mctl ssh support allow` and `revoke` (they change state). The texts of both commands are for mctl 0.34.0. The text `You belong to several organizations (<a>, <b>). Name one with --org or MULTICLOUD_ORG.` and the text `You are not a member of '<slug>'. Your organizations: <a>, <b>.` are for mctl 0.34.0 and were not run.

Not run live: every MCP text, every console text and every plugin command in this file. Treat the exact wording of every message as not exact. The plugin commands match the public repository `multicloud/skills`.
