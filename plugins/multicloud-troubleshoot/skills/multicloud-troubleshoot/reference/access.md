# access: symptom, checks, fix

This file covers mctl install and versions, sign-in, the credential order, several organizations, roles and API key scopes, exit codes, rate limits and Windows with WSL (Windows Subsystem for Linux).
Placeholders: `<org-id>` organization ID (the short name, for example `acme`), `<pool>` pool name, `<app>` Skipper app name, `<id>` cloud-account ID, `<skill-folder>` the folder of `SKILL.md`.
Several organizations: add --org <org-id> to every mctl line (SKILL.md Rule 4).
Message texts are taken from mctl 0.34.0. A line marked UNTESTED was not run by the skill authors.

The checks never print a secret. To test if a variable is set, use `[ -n "$MULTICLOUD_API_KEY" ] && echo set || echo "not set"`. Never run `env` or `echo` on a key.

| Case | You see (first sign) | Door |
|---|---|---|
| S1 Sign-in and organization | `Your session ended`, `You belong to several organizations`, `You are not a member of`, an empty list | mctl |
| S20 mctl too old (HTTP 426) | `mctl <have> is too old: this API needs mctl <min> or later` | mctl, skipper |
| S21 mctl missing or wrong install | `command not found`, or two installs of mctl | mctl, Windows with WSL |
| S22 Browser sign-in does not finish | `No sign-in within 5 minutes. Nothing stored.` | mctl |
| S23 API does not accept the sign-in, or non-default address | `the API did not accept this sign-in (HTTP 401)`, `is not a multicloud.io address` | mctl |
| S24 Wrong credential in use | `Method: API key from MULTICLOUD_API_KEY (wins over a stored sign-in)` | mctl |
| S25 Sign-in holds no organization | `Your sign-in holds no organization` | mctl, console, HTTP |
| S26 API key refused (401) | `The API refused the key (HTTP 401).`, `Invalid API key` | mctl, HTTP |
| S27 API key lacks a scope (403) | `This API key lacks the '<scope>' scope` | mctl, HTTP, MCP tools |
| S28 Member lacks a grant (403) | `Your access in organization <slug> does not include '<scope>'` | mctl, console, HTTP |
| S29 `deploy` scope cannot be granted | `SCOPE_NOT_GRANTABLE` | HTTP, mctl |
| S30 Credentials file cannot be used | `can be read by other users`, `Could not read` | mctl |
| S31 Rate limit (HTTP 429) | `Too many requests` | mctl, HTTP, MCP tools |
| S32 Script gets an unexpected exit code | exit code 1, 3, 4, 5 or 6 | mctl, skipper |

Other cases that touch sign-in are in other files:
- MCP sign-in, OAuth, `create_organization`, `get_skill`: see reference/mcp-console.md.
- Console pages and Claude plugin install or update: see reference/mcp-console.md.
- Payment gate (`infra` and `extend` keys need it): see reference/quota-billing.md.
- Skipper app errors after sign-in works: see reference/skipper.md.

---

## S1 Sign-in and organization

**You see** (door mctl)
- `Error: Your session ended. Run: mctl auth login (or mctl auth logout to use a stored API key)` (exit 3). The older text `Your session ended. Run: mctl auth login` is the same case.
- `Error: You are not signed in. Run: mctl auth login` (exit 3).
- `You belong to several organizations (a, b). Name one with --org or MULTICLOUD_ORG.` (exit 3).
- No error text. `pool list` or `cloud-account list` prints only the header, or a pool you know gives "not found" (exit 4).
- `Error: You are not a member of '<org>'. Your organizations: …` (exit 3). At `mctl auth login --org <org>` the text is `Error: you are not a member of '<org>' (your organizations: <list>). Nothing stored.` (exit 1).
- `Error: name the organization with --org or MULTICLOUD_ORG.` (exit 1, a stored API key without an organization).

**Check**

```bash
mctl auth status                      # good: "Method: SSO", "Organizations: a, b", "The sign-in works." and a "Grants in <org-id>:" line
                                      # bad: "Method: none. Run: mctl auth login" (exit 3)
                                      # with several organizations and none chosen: "You are signed in, but no organization is chosen."
mctl pool list --org <org-id>         # good: the table ID NAME TYPE STATUS NODES COST/H
[ -n "${MULTICLOUD_ORG:-}" ] && echo set || echo "not set"   # "set" means mctl may use another organization than you expect
```

**Cause**
- The sign-in token ended or was revoked, or no sign-in is stored.
- The token holds several organizations and mctl cannot tell which one you mean. The order is: `--org` after the command, `--org` before the command, `MULTICLOUD_ORG`, the organization saved by `mctl auth login --org`.
- A saved organization that is in your token is used without a message, also when you want another one. A saved organization that is not in your token is ignored. An explicit `--org` or `MULTICLOUD_ORG` that is not in your token is an error. This is why an empty list or "not found" (exit 4) often means "wrong organization".
- "Not a member": a typo, the display name instead of the short name, or an invitation that came after the token was issued.

**Fix**
- Session ended or not signed in. Ask first. Run `mctl auth login`. On a machine without a browser, see S22.
- Several organizations. Add `--org <org-id>` to every command. Or, in this shell only (Ask first): `export MULTICLOUD_ORG=<org-id>`. Or save one (Ask first): `mctl auth login --org <org-id>`.
- Empty list or "not found". Run `mctl auth status`, read `Organizations:`, and run the command again with `--org <org-id>` for the organization that owns the pool.
- Not a member. Use one name from the printed list. If an owner added you a moment ago, run `mctl auth login` again (Ask first).

**Escalate** Never for the organization choice: an organization owner adds users in the console. Escalate when the owner confirms that you are a member and `Organizations:` still lacks the organization after a new `mctl auth login`. The support bundle needs a working sign-in, so send these instead: `mctl --version`, the output of `mctl auth status`, the organization ID and the exact error text, to support@multicloud.io.

---

## S20 mctl too old (HTTP 426), and the new-version notice

**You see** (door mctl or skipper; exit 1, not 3)
- `Error: mctl <have> is too old: this API needs mctl <min> or later. Upgrade: uv tool upgrade multicloud-cli (or pipx upgrade multicloud-cli)`.
- If the API sends no text: `This mctl is too old for the API. Upgrade: uv tool upgrade multicloud-cli (or pipx upgrade multicloud-cli)`.
- Not an error: `mctl <latest> is available (you have <current>). Upgrade: …` on stderr. It appears on each command in a terminal while a newer version exists. mctl asks PyPI for the latest version at most once in 24 hours. It does not change the exit code. `MCTL_NO_UPDATE_CHECK=1` turns it off.

**Check**

```bash
mctl version      # good: "mctl, version 0.34.0" or later
                  # bad: a version below 0.28.0 (the API refuses it)
which -a mctl     # good: one path
                  # bad: two paths; the old one is first (UNTESTED on Windows with WSL: run it inside WSL)
uv tool list      # UNTESTED. Shows if uv installed multicloud-cli. On pipx: pipx list
```

**Cause** The API refuses an mctl below 0.28.0 with HTTP 426. mctl shows the API text and exits with code 1. A second install earlier in PATH can keep an old version after an upgrade.

**Fix** Ask first.

```bash
uv tool upgrade multicloud-cli      # or: pipx upgrade multicloud-cli
mctl version                        # good: the new number
```

If the old number stays, another install is first in PATH. Name the path from `which -a mctl` and ask before you remove it. The notice needs no fix.

**Escalate** When `mctl version` still shows the old number after the upgrade reports the latest version, or the 426 stays on a current version. A support bundle cannot run with an old mctl. Send `mctl version`, `which -a mctl` and the full error text to support@multicloud.io.

---

## S21 mctl missing or wrong install (install, PATH, Windows with WSL)

**You see** (door mctl)
- The shell says `command not found` (or `not recognized` in PowerShell). The text depends on the shell (text not exact).
- `mctl version` shows an old number although you upgraded (see S20).
- On Windows: the commands run in PowerShell, not in the WSL window. Or `mctl auth login` opens no browser (see S22).

**Check** (UNTESTED: the skill authors did not run these lines)

```bash
command -v mctl            # good: a path, for example ~/.local/bin/mctl
                           # bad: no output
python3 --version          # good: Python 3.10 or later (uv installs its own Python if you use uv)
uname -r                   # in WSL the text contains "microsoft"
```

```powershell
wsl.exe -l -v              # Windows host. Good: your distro is listed with VERSION 2
```

**Cause** mctl is not installed. Or the folder with the program (`~/.local/bin`) is not in PATH. Or the terminal window was opened before the install. On Windows, the commands run in the host shell and not in the WSL window. Files kept under `/mnt/c` ignore `chmod 600` (see S30).

**Fix** Ask first. For the full workstation setup (uv, WSL2, other tools), use the skill `multicloud-workstation`. The short path inside the Linux shell (WSL window on Windows):

```bash
uv tool install multicloud-cli      # or: pipx install multicloud-cli
uv tool update-shell                # adds the program folder to PATH
mctl version                        # run in a NEW terminal window
```

On Windows, run every mctl command inside the WSL window. Keep files in the WSL home folder, not under `/mnt/c`.

**Escalate** When the install command fails. Send the operating system, the shell, `python3 --version` and the full error text of the install command to support@multicloud.io. No bundle is possible without a working mctl.

---

## S22 Browser sign-in does not finish (no browser, timeout, device code, WSL)

**You see** (door mctl; the exit code is 1)
- `Could not open a browser. Open the address above, or run: mctl auth login --no-browser`.
- `No sign-in within 5 minutes. Nothing stored.`
- `Open <address> on any device and enter the code: <code>` (this is the normal device-code prompt).
- `The code expired before you signed in. Nothing stored.`
- `Sign-in was denied. Nothing stored.`
- `Sign-in failed: <error> (<description>).`
- `Could not reach the sign-in server: <ErrorType>`.
- `The sign-in answer came from another server (iss). Nothing stored.` (see S23).

**Check**

```bash
mctl auth status      # bad: "Method: none. Run: mctl auth login" (exit 3). Nothing is stored yet
uname -r              # a text with "microsoft" means WSL: the browser cannot open from WSL
```

Open the printed sign-in address in a browser on the same machine. If the page does not load, the network or a proxy blocks `auth.multicloud.io`.

**Cause** The browser sign-in waits 300 seconds for the browser to call back. A remote shell, a container or WSL has no browser, or the browser cannot reach the local port. The device flow needs the code in the browser before the code expires. A person can press deny. A proxy or DNS (Domain Name System) rule can block the sign-in server.

**Fix** Ask first. The person signs in. The agent must not type a password.

```bash
mctl auth login --no-browser     # prints an address and a code. Open the address on any device and enter the code
mctl auth status                 # good: "Method: SSO" and "The sign-in works."
```

On Windows with WSL, always use `--no-browser`. If the code expired or was denied, run the command again and enter the code at once. If the sign-in server is not reachable, ask the network owner to allow HTTPS to `auth.multicloud.io` and `api.multicloud.io`.

**Escalate** When the browser accepts the code and mctl still prints `Sign-in failed` or `The sign-in server refused the request`. Send `mctl version`, the exact message with its `(<error>: <description>)` part and the time. No bundle is possible without a sign-in.

---

## S23 API does not accept the sign-in, or non-default address

**You see** (door mctl)
- `Error: the API did not accept this sign-in (HTTP 401). Nothing stored. Ask Multicloud support whether the API accepts the 'multicloud-cli' client.` (exit 3).
- `Warning: <address> is not a multicloud.io address. Your credentials go to that API host.` (or `sign-in host`).
- `The API URL must start with https:// (got '<address>').` (or `The issuer URL must start …`).
- `Could not reach the API: <error>`.

**Check**

```bash
mctl auth status                                          # read the "API URL:" line. good: https://api.multicloud.io
[ -n "${MULTICLOUD_API_URL:-}" ] && echo set || echo "not set"       # good: not set
[ -n "${MULTICLOUD_ISSUER_URL:-}" ] && echo set || echo "not set"    # good: not set
```

**Cause** The sign-in worked in the browser, but the API probe returned 401. The usual reason is a non-default `MULTICLOUD_API_URL` or `MULTICLOUD_ISSUER_URL` (or `--api-url`, `--issuer-url`, or a value saved earlier) that points to another server. A proxy can also block the default host. mctl accepts only `https://` addresses (plain `http://` only to this machine).

**Fix** Ask first.

```bash
unset MULTICLOUD_API_URL MULTICLOUD_ISSUER_URL                      # this shell only
mctl auth login                                                     # no --api-url and no --issuer-url: uses the defaults
```

Add `--no-browser` on a machine without a browser (S22). Use only `https://` addresses. If mctl still uses the old address, ask support@multicloud.io for the default sign-in address.

**Escalate** When the defaults are in use and the 401 repeats, or the API is not reachable from a network that reaches other sites. Send `mctl version`, the `API URL:` line of `mctl auth status` and the exact line. No bundle is possible without a sign-in.

---

## S24 Wrong credential in use (API key variable, stored key, SSO sign-in)

**You see** (door mctl)
- `Method: API key from MULTICLOUD_API_KEY (wins over a stored sign-in)`.
- `Warning: an SSO sign-in is stored. mctl uses it before this key, except for the catalog. To use this key for every command, run: mctl auth logout …`.
- `Stored API key for <org-id>: … (used only for the catalog while an SSO sign-in exists)`.
- A call gives 401 or 403 (exit 3) right after a good `mctl auth login`.

**Check**

```bash
mctl auth status      # read the "Method:" line: "SSO", "API key from MULTICLOUD_API_KEY ..." or "API key from <source>"
[ -n "$MULTICLOUD_API_KEY" ] && echo set || echo "not set"   # never print the value
```

**Cause** mctl uses the credentials in this order: the variable `MULTICLOUD_API_KEY`, then the SSO sign-in, then a stored API key. The catalog commands take a stored key of the named organization first. An old key exported in a shell profile or CI job gives 401 or 403 even after a good sign-in. A freshly stored key does nothing while an SSO sign-in exists.

**Fix** Ask first.
- To use the SSO sign-in: `unset MULTICLOUD_API_KEY` in this shell. Remove the export from the shell profile or the CI secret. The customer edits those files.
- To use a stored key for every command: run `mctl auth logout` (this also ends the sign-in in the browser), then `mctl auth login --api-key --org <org-id>`. The person types the key at the hidden prompt. Never paste a key in chat.

**Escalate** Never for the order itself. When the `Method:` line shows the credential you expect and the call still fails, use S26 (401) or S27 and S28 (403).

---

## S25 Sign-in holds no organization

**You see**
- Door mctl: `Your sign-in holds no organization. Ask an owner of your organization to add you, then run: mctl auth login`.
- Door mctl at login: `Warning: your sign-in holds no organization. Ask an owner to add you.`
- Door HTTP (and Skipper): 403 `This sign-in belongs to no organization` with the detail `Join or create an organization in Multicloud first.`
- Door console: no organization is listed after sign-in (text not exact).

**Check**

```bash
mctl auth status      # bad: "Organizations: none"
```

Check the inbox of the sign-in email for the verification mail.

**Cause** The account belongs to no organization. Or the email address is not verified: an unverified session can sign in, but sees no organizations. Or an invitation came after the token was issued.

**Fix** Ask first. Verify the email address. Then create an organization in the console (multicloud.io), or ask an owner to invite you. When the invitation is accepted, run `mctl auth login` again.

**Escalate** When the email is verified, the invitation is accepted, and `Organizations:` stays empty after a new sign-in. Send `mctl auth status`, `mctl --version` and the sign-in email address to support@multicloud.io.

---

## S26 API key refused (401)

**You see**
- Door mctl: `The API refused the key (HTTP 401). Nothing stored.` (at `mctl auth login --api-key`, exit 3). `mctl auth status` prints `The API refused the key (HTTP <code>).`
- Door HTTP: 401 `API key missing` (detail: `Provide your API key in the X-API-Key header`).
- Door HTTP: 401 `Invalid API key` (detail: `The provided API key is not valid or is disabled`). mctl shows the message only.

**Check**

```bash
mctl auth status --org <org-id>      # good: "The key works." and a "Grants in <org-id>:" line ending "(key)"
                                     # bad: "The API refused the key (HTTP 401)." (exit 3)
[ -n "$MULTICLOUD_API_KEY" ] && echo set || echo "not set"
```

In the console, open the API keys page. The state of the key must be `enabled`, not `revoked`. Compare only the non-secret prefix (`mca_` and 8 characters).

**Cause** The key is revoked, disabled, rotated (a rotated key has a new secret), mistyped, or belongs to another organization. A revoke takes effect within one minute. The header is `X-API-Key`.

**Fix** Ask first. An organization owner issues a new key or rotates the old one in the console. Then store it: `mctl auth login --api-key --org <org-id>`. The person types the key at the hidden prompt. Never paste a key in chat. If a key was pasted in chat, an owner must revoke it and issue a new one.

**Escalate** When the key shows `enabled` and the API still refuses it a few minutes after the owner checked. Send the key prefix (never the full key), the organization ID, `mctl --version` and the time to support@multicloud.io.

---

## S27 API key lacks a scope (403)

**You see**
- Door HTTP: 403 `This API key lacks the '<scope>' scope` (detail: `Create a key with the '<scope>' scope.`).
- Door mctl, with an API key: the message ends with `(HTTP 403. The API key may lack the '<scope>' scope.` and, for some scopes, ` The console key form calls it '<name>'.)`. The names are `Pools: Read` (`org:read`), `Pools: Manage` (`org:write`), `Pools: Full` (`org:admin`) and `Infrastructure` (`infra`). Exit 3.
- Door MCP tools: `This tool needs an API key with the '<scope>' scope. The key of this connection does not have it. An organization owner creates a key with that scope on the API Keys page.`
- A key with the old prefix `mcc_` or `mck_` gets the same 403 for a scope outside its old cap (text not exact: no separate message exists).

**Check**

```bash
mctl auth status --org <org-id>      # read "Grants in <org-id>: ... (key)". good: the scope is listed
```

In the console, open the API keys page and read the scopes of the key.

**Cause** The key scopes do not include what the call needs. The scopes are `catalog`, `org:read`, `org:write`, `org:admin`, `extend`, `extend:proxy`, `infra`, `deploy` and `audit:read`. `org:write` includes `org:read`. `org:admin` includes `org:write`. `infra` includes `org:read`. `extend` includes `extend:proxy`. The prefix of a new key (`mca_`) does not decide the scopes. Only an owner issues keys, and a key cannot hold more than its creator. An API key cannot issue, edit or rotate keys. `infra` and `extend` need the payment gate (see reference/quota-billing.md). An organization holds at most 25 enabled keys.

**Fix** Ask first. An owner edits the scopes of the key in the console, or issues a new `mca_` key with the scope. Then store it with `mctl auth login --api-key --org <org-id>`. After one minute of tests, the owner revokes an old `mcc_` or `mck_` key. For `deploy`, see S29.

**Escalate** When the key shows the scope and the call still gives 403. Send the exact message, the key prefix (never the full key), the command and the organization ID.

---

## S28 Member lacks a grant (403, Members page)

**You see**
- Door mctl with an SSO sign-in, or door HTTP: 403 `Your access in organization <slug> does not include '<scope>'`. The HTTP detail is `An organization owner can add it on the Members page: https://multicloud.io/account/members`. mctl shows the message only.
- Door HTTP: 403 `You have no role in this organization` (detail: `This sign-in has no role in '<slug>'.`).
- Door console: `Someone changed this member's access. Reload.` and `Only an owner can create API keys` (text not exact: the texts come from the customer guide).

**Check**

```bash
mctl auth status --org <org-id>      # read "Grants in <org-id>: ... (member)". bad: only org:read, or the grant is missing
```

Door MCP tools: call `get_account_overview` with `slug=<org-id>` and read the field `your_access`. Door console: the Members page shows the card **Your access** (member) or the **Access** column (owner).

**Cause** A member holds read access only (`org:read`). An owner adds the grants. A change reaches a sign-in at the next token refresh, up to 15 minutes. Whatever the grants, only an owner can create `kubernetes` or Extend pools, read a kubeconfig, change roles and grants, invite and remove members, and create API keys. A `deploy` grant has no effect while the deploy feature is off (see S29).

**Fix** Ask first. An owner opens the Members page, selects **Edit access** for the member, ticks the grant and selects **Save**. Reload the page after the `Reload` message. Then run `mctl auth login` (or sign out and in on the console) to get the grant at once.

**Escalate** When the owner saved the grant, you signed in again, and `Grants in` still lacks it after 15 minutes. Send `mctl auth status --org <org-id>`, `mctl --version` and the organization ID. No bundle is possible for this case. If a pool is also affected after the grant works: `bash <skill-folder>/scripts/support-bundle.sh --pool <pool> --org <org-id>`.

---

## S29 `deploy` scope cannot be granted

**You see** (door HTTP: the key routes of the API. mctl shows the same text.)
- 403 `SCOPE_NOT_GRANTABLE` with the text `The 'deploy' scope cannot be granted here; contact support`. mctl shows `SCOPE_NOT_GRANTABLE: The 'deploy' scope cannot be granted here; contact support`.
- When you edit an old key to change its scope: 409 `SCOPE_NEEDS_ROTATION`.

**Check**

```bash
mctl auth status --org <org-id>      # read "Grants in <org-id>:". The scope "deploy" is not listed
```

**Cause** The `deploy` scope (the Skipper deploy API) is not self-service. Multicloud grants it. The customer guide says the same.

**Fix** No customer fix. For `SCOPE_NEEDS_ROTATION`, an owner rotates the key first (Ask first), then asks for the scope.

**Escalate** Always, when the organization needs `deploy`: write to support@multicloud.io with the organization ID and the name of the key (not the key). For Skipper errors after `deploy` works, see reference/skipper.md. If an app is involved, you may add the bundle: `bash <skill-folder>/scripts/support-bundle.sh --app <app> --no-cluster --org <org-id>`.

---

## S30 Credentials file cannot be used (mode, unreadable, refresh lock)

**You see** (door mctl; exit 1)
- `<path> can be read by other users (mode <mode>). Run: chmod 600 <path>`.
- `Could not read <path>.`
- `Another mctl is refreshing the sign-in. Try again in a minute.` (native Windows only, not WSL).
- `… The refreshed sign-in could not be saved. Run: mctl auth login`.

**Check**

```bash
ls -l ~/.config/multicloud/credentials     # good: -rw-------  (the file exists only when no OS keyring works)
```

The folder is `$XDG_CONFIG_HOME/multicloud` if that variable is set.

**Cause** No OS keyring is usable, so mctl keeps the sign-in in the file `~/.config/multicloud/credentials` and requires mode 0600. The file can have a loose mode, bad content, or a read-only location. On native Windows, two mctl processes can refresh at the same time. Under `/mnt/c` in WSL, `chmod` has no effect: keep the file in the WSL home folder.

**Fix** Ask first.
- Mode: run the `chmod 600 <path>` command from the message.
- Refresh lock: wait one minute and run the command again.
- `Could not read`: the file is not valid. Move it aside (`mv <path> <path>.old`), run `chmod 600 <path>.old`, then run `mctl auth login`. Delete `<path>.old` after the new sign-in works. Never open or print the file. The stored sign-in and stored keys in that file are lost, and the person must store the keys again.

**Escalate** When the mode is 600 and the read error stays. Send the full message, the operating system and whether you use WSL.

---

## S31 Rate limit (HTTP 429)

**You see**
- Door HTTP: 429 `Too many requests` (detail: `Rate limit exceeded. Try again in <N> minutes.`). mctl shows `Too many requests` and exits with code 1; mctl does not show the detail.
- Door MCP tools: `The API is rate limiting requests. Retry later.`
- On organization creation: `Too many organizations created today`.

**Check** No command is needed. Count the calls that run at the same time (scripts, loops, many agents with one key). Do not retry in a tight loop.

**Cause** One client sent too many calls in a short time, or the daily limit for new organizations is reached. The exact numbers are not published.

**Fix** Wait the number of minutes in the HTTP message, then retry with fewer parallel calls and a pause between calls. For the daily organization limit, do not retry today.

**Escalate** When the 429 comes after a long quiet period. Send the time, the command, `mctl --version` and the organization ID.

---

## S32 Script gets an unexpected exit code

**You see** (door mctl or skipper) A script stops on an exit code that you did not expect.

| Code | Meaning | Where to go |
|---|---|---|
| 0 | success | none |
| 1 | error, refusal or a declined prompt. This includes HTTP 426 (mctl too old), the failures of `mctl auth login`, HTTP 429 and other API errors. | S20, S22, S31 |
| 2 | usage error (wrong option or argument) | `mctl <command> --help` |
| 3 | not signed in, or the API answered 401 or 403 | S1, S26, S27, S28 |
| 4 | not found (HTTP 404 or an unknown pool name). Often the wrong organization. | S1 |
| 5 | not done yet (pending), or a `--wait` ran out of time. This is not always a failure. | wait, then check again |
| 6 | the pool is deleting or deleted | see reference/pools.md |
| 130 | Ctrl-C | none |
| 141 | the output pipe closed early (for example when `mctl` output goes to `head`) | none |

**Check**

```bash
mctl pool list --org <org-id>; echo "exit $?"      # read-only. good: exit 0
```

**Cause** Each code has one meaning. The same HTTP 401 or 403 gives 3, 404 gives 4, and every other HTTP error gives 1.

**Fix** Change the script to branch on the code in the table. Do not treat 5 as a failure. Do not treat 4 as proof that the resource does not exist before you check the organization (S1).

**Escalate** Never for the code itself. Use the case in the last column.

---

## Test record

Run on 2026-11-18 by the skill authors.

**Tested with `mctl` 0.12.0** (read-only, on a test organization): `auth status`, `pool list`
(with and without `--org`, with a wrong `--org`, and with an `--org` that owns no pool: an empty table, exit 0), `pool show` and `--json`, `pool cluster`,
`peering list` (`SUSPENDED`, `REVOKED`), `cloud-account list`, `cloud-account show`, `quota plan`,
`ssh support list`, `overview`; the error `Your session ended`. `mctl` prints pool states in lower
case (`hibernated`).

**Not tested (marked `UNTESTED` or below):** the text `You belong to several organizations…`
and the longer
text `Your session ended. Run: mctl auth login (or mctl auth logout to use a stored API key)`.

**S20 to S32** (2026-12): the texts are for mctl 0.34.0. No sign-in, upgrade, key or Windows command was run. The two console texts in S28 come from the
customer guide only (text not exact). The rate-limit numbers were not read.
