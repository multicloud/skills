---
name: skipper-deploy
description: Use when someone wants to deploy, update, check, inspect or remove a Docker Compose app on Multicloud (Skipper) - for example "deploy this compose file", "put this app online and give me the URL", "why does my deploy fail", "show the logs of my app", "set a secret or a registry token for my app", "deploy my source code or Dockerfile", "set up GitHub Actions deploys", "run a cron job on a schedule", or "take my app down". Drives mctl app up, doctor, ps, logs, down and secret (the same as the skipper command) with --json.
---

# Deploy a Compose app with Skipper

Skipper runs a Docker Compose file on a Multicloud pool of the user's organization. One public
service gets an HTTPS URL. You drive it with `mctl` only. The app commands are under `mctl app`; the
`skipper` command that comes with `mctl` is the same (`skipper up` = `mctl app up`).
Every command below takes `--json` and never asks a question when there is no terminal, so you can
run each one yourself.
Skipper never builds: every service needs an image in a registry (see Get an image).

## Rules

- **Always pass `--json`.** stdout is then one JSON document, also on failure. Read the exit code.
- **Never read, print, guess or write a secret value.** Not in a command line, not in a file, not
  in chat. `mctl app secret set` reads the value from stdin; the user types or pipes it (see Secrets).
  One exception: during a move with the skill `skipper-own-cloud`, you may pipe a value from the vault that
  the user named.
- **Summarise, do not dump.** Do not run `docker compose config` yourself and do not print the compose
  file, a `.env` file or an `environment` value: they can hold credentials. Log lines can hold tokens
  too: quote only the few lines that explain a failure. A line that looks like a password, key or
  token: leave it out and tell the user a log line may hold a credential.
- **`secret/not-set` (from `doctor` or `up`): do not run its `next.command`.** Only the user types
  the value (a move with `skipper-own-cloud` has its own vault rule). Give the user that command (see Secrets), with the same `--app`, `-f` and `--org` that
  you use, wait, then run your command again.
- **Fix what the check names, nothing else.** Each finding has `code`, `field`, `expected`, `got`,
  `fix` and `next.command`. Change the compose file the way `fix` says, then check again.
- **Ask before `mctl app down`, before `secret delete`, and before a change the user did not ask for**
  (a different image, a removed service). Say what will change.
- Never edit the user's application code. Edit the compose file only for a finding, for the image name (see Get
  an image), for a scheduled job that the user asked for (see Scheduled jobs), for a location that the user asked for (see Location), or for a size that the user agreed to (see
  Slices). Add a `Dockerfile`, a `.dockerignore` or a workflow file only after the user says yes.

## Before you start

1. `mctl --version` must print 0.33.1 or later. Older or missing: `uv tool install multicloud-cli`
   (or `pipx install multicloud-cli`), or `uv tool upgrade multicloud-cli`.
2. Sign-in: an API key of the organization with the Deploy (`deploy`) access, in `MULTICLOUD_API_KEY`
   or stored with `mctl auth login --api-key`. A browser sign-in (`mctl auth login`) can deploy
   too. If the deploy commands refuse it with `auth/key-missing`, ask the user for a Deploy key.
   The user runs either sign-in, not you. Exit code 3 on any command means the
   sign-in is missing or lacks `deploy`: tell the user, do not retry.
3. The organization: `--org <org-id>` or `MULTICLOUD_ORG`.
4. The pool, for the first deploy of an app only: `mctl pool list`. With no own pool, the app goes to a
   hosted pool: give no `--pool`. Else pick a `kubernetes` pool
   with the Knative add-on; if there are several, ask the user which one.
5. A compose file: `compose.yaml` in the current folder, or `-f FILE` (repeat for overrides).
   No file: `examples/compose.yaml` next to this file shows one. For source code, offer to write this one,
   with the port that the application listens on, and write it only after the user says yes:

   ```yaml
   name: <app>
   services:
     web:
       build: .
       image: ${SKIPPER_IMAGE:-ghcr.io/<owner>/<repo>:dev}
       ports:
         - "<port>"
   ```

`docker` on the path is optional when the images already exist; a local build needs it. With it, `mctl` sends the merged, resolved file
(`docker compose config`). Without it, `mctl` sends the text of one file; then use one file,
no `${VAR}`, no `include`, no `env_file`.

## Exit codes

| Code | Meaning | Do |
|---|---|---|
| 0 | Done | Report the result |
| 1 | A check stopped it, or the release failed | Read `errors[]` (or `check.findings`), fix, run again |
| 2 | Wrong options, or no compose file | Fix the command |
| 3 | Not signed in, or the key lacks `deploy` | Tell the user; stop |
| 4 | No such app, secret or pool | Check the name (`mctl app ps --all-apps --json`) |
| 5 | Not done yet: timeout, or another release is in flight | Wait 30 s, then `mctl app ps --json` |

## Get an image

Skipper does not run `build:`. When a service has source code and no pushed image, you make the image. Ask
the user only for the steps marked **User**. Keep `build:` in the file and name the image with a variable:

```yaml
services:
  web:
    build: .
    image: ${SKIPPER_IMAGE:-ghcr.io/<owner>/<repo>:dev}
```

`ghcr.io/<owner>/<repo>` is the GitHub repository in lower case. Both routes below use this name. For several
built services use one name and one variable for each (`ghcr.io/<owner>/<repo>-<service>`).

Before the first build: with no `Dockerfile`, offer to write one. Check that `.dockerignore` keeps `.env`, keys
and other credentials out of the image.

**Which route.** Build here when you have a shell with Docker. Use GitHub Actions when the user wants a deploy
on each push, or when there is no local Docker. For both, when you can, build and deploy here first: it creates
the app and its pool. With no Docker, no deployed app and no own pool, GitHub Actions cannot do the first
deploy: say so (see "No shell").

### Build here

1. Build and push both platforms, then read the digest:

   ```bash
   docker buildx build --platform linux/amd64,linux/arm64 --metadata-file build.json \
     -t ghcr.io/<owner>/<repo>:<git-sha> --push .
   jq -r '."containerimage.digest"' build.json
   ```

   - **User**, only when the push is denied: `docker login ghcr.io -u <github-user>`, with a classic GitHub
     token that has `write:packages`, typed at the prompt. Never read the Docker config, never ask for the
     token, never pipe one into `docker login`.
   - The builder refuses two platforms: `docker buildx create --name multi --driver docker-container
     --bootstrap`, then add `--builder multi` to the build.
2. Deploy that exact digest, with the checks and the steps of "Deploy". Set the variable on each `doctor` and `up`:

   ```bash
   SKIPPER_IMAGE=ghcr.io/<owner>/<repo>@<digest> mctl app up --json   # <digest> starts with sha256:
   ```

   After a code change, build and push again. A deploy without a new digest runs the old code. When GitHub Actions
also deploys the app, do not deploy a digest from an earlier build: it can put old code back. Take the digest of
the newest successful workflow run, or push and let the workflow deploy.

### Let the pool pull the image

A new GHCR package is private, so the first check stops with `image/pull-denied`. That code also shows when the
push did not happen: confirm the push first. Then the user chooses:

- **Public package.** Say first that anyone can then download the image and what is in it, and that GitHub does
  not let a public package become private again. **User**, after that yes: on GitHub, the package > Package
  settings > Change visibility > Public.
- **Private package.** **User**: store a read-only token (see Secrets). The free shared hosted pool refuses
  private images (`tier/private-image`).

### Deploy from GitHub Actions

The workflow builds and deploys on each push to `main` (for another default branch, change the workflow and give
the trust `--ref refs/heads/<branch>`). GitHub signs in by OIDC, so no Multicloud key goes into
GitHub. It builds one image from the repository root. An app with more built
services needs one build step and one variable for each in the workflow (`image: ${SKIPPER_IMAGE_WEB:-...}`,
`${SKIPPER_IMAGE_API:-...}`): say so before you change it.

1. Get https://multicloud.io/skipper-github-actions.yml into `.github/workflows/skipper.yml`. Set
   `MULTICLOUD_ORG`, `SKIPPER_APP` and `SKIPPER_POOL_ID` (`mctl app ps --app <app> --json` names the pool of a
   deployed app). A `build:` with another context or Dockerfile needs the same change in the workflow.
2. The compose file needs `image: ${SKIPPER_IMAGE:-...}` as above. The workflow has no `.env` file and none of
   your shell variables: a `${VAR}` in the compose file resolves to nothing there. Give the value to the deploy
   job (a repository variable), or for a secret use an app secret (see Secrets).
3. Trust the repository. This lets the repository deploy the app, and it needs an organization owner's direct
   sign-in or an API key with `org:admin`. The `deploy` key that you use is not enough. **User** (an owner), in
   their own terminal, after you name the repository, branch and workflow file:

   ```bash
   mctl app github-trust set <app> --repo <owner>/<repo>
   ```

   It prints the `audience`: the user tells you, and you put it in `SKIPPER_AUDIENCE`. For a private repository
   the user first runs `export GH_TOKEN="$(gh auth token)"` in the same terminal. Without a terminal the owner
   uses the Apps page of the console (public repositories only; a private repository needs the terminal command). Do not ask for an `org:admin` key yourself.
4. When the package was first pushed from a computer, the workflow cannot push to it yet. **User**: on GitHub,
   the package > Package settings > Manage Actions access > Add repository, with the role Write.
5. Commit and push when the user says so. For a new package, do "Let the pool pull the image", then re-run the
   failed job.

### No shell

With only the MCP tools you cannot build or push.

- **The image exists.** Check and deploy with `check_app`, `deploy_app` and `get_app_release`. Put the real image
  name in the file that you send, not `${SKIPPER_IMAGE...}`.
- **Source code only, the organization has its own pool.** Use GitHub Actions for the first deploy too. Take the
  pool ID from `list_org_pools`. The committed compose file keeps `${SKIPPER_IMAGE...}`. The user adds the files
  (or you do, if you can write to the repository), and an owner sets the trust on the Apps page (a private
  repository needs `mctl app github-trust set` in a terminal).
- **Source code only, no own pool.** The workflow needs the pool of a deployed app, so it cannot do the first
  deploy. Say so. The image must first be built and pushed from a computer with Docker.

Never call `set_app_secret` for a secret value or a registry token: a value must not pass through you. The user
sets it with `mctl app secret set` (see Secrets).

## Deploy

1. Check: `mctl app doctor --pool <pool> --json` (the pool the app runs on, also on later deploys, so the
   check uses that pool's rules). Hosted pool: use `mctl app up --dry-run --json` instead, because `doctor`
   without `--pool` does not apply the hosted rules.
   - `check.stops` is 0: go on. Notices do not block; tell the user about them in one line each.
   - Stops: for each finding apply `fix` to the compose file, or run `next.command` when it is a
     `mctl` command. Run the same check again. After 3 rounds with the same finding, stop and show it.
   - Hosted pool: count the slices and tell the user the slices and the monthly price before you deploy (see Slices).
2. Deploy: `mctl app up --pool <pool> --json` (the first deploy; later `mctl app up --json`). A file with
   `${SKIPPER_IMAGE...}` needs the same `SKIPPER_IMAGE=...@<digest>` in front of every `doctor` and `up`,
   else they use the `:dev` default, which nobody pushed.
   It waits until the release is live (default 15 minutes, `--timeout`).
3. Report: the JSON has `app`, `urls` (`{service: url}`), `release.number` and `release.state`.
   Give the user each URL. The first request can take a few seconds while the app starts.
   Pass `--app <app>` (the `app` of this JSON) to every later command, so all of them name the same app.

Useful variants: `--dry-run` (check with the pool rules, apply nothing), `--preview` (deploy without
traffic), `--app NAME` (the app name; default the top-level `name:` of the file, else the folder).

A failed release (`release.state` `failed`): read `release.error_code`, then `mctl app logs --json --tail 200`
and `mctl app ps --json`. A pull error means the image was not pushed, the name is wrong, or the image is private: see Get an image.

## Migrations

To run a migration, put its command in `pre_start` of the service that needs it. It is a standard Compose
key. Add it only when the user asks for it or agrees to it.

```yaml
services:
  web:
    image: ghcr.io/acme/orders:2
    pre_start:
      - command: ["python", "manage.py", "migrate"]
```

- It runs before each live deploy and each `mctl app promote`. It does not run on a preview, a rollback or a restart.
- When it fails, the release fails and the old version stays live.
- The step runs with the image, entrypoint, environment and secrets of its service. In the step, use only `command`,
  `user` and `working_dir`.
- The `command` goes to the `entrypoint` of the service, or to the `ENTRYPOINT` of the image. If that starts the
  server, use an entrypoint script that runs the command it receives.
- All steps of a release have 5 minutes together, and the wait for a server counts. Keep a migration below 1 minute:
  when a server goes away, the step starts again and loses about 2 minutes.
- Tell the user two rules. The migration must be safe to run two times: when a server goes away, it runs again.
  The old version must still work after it: add a column now, remove the old column in a later release.
- A migration needs an external database. `doctor` refuses a database image.

| `error_code` | Do |
|---|---|
| `release/pre-start-failed` | The migration failed. Read `mctl app logs --json --tail 200`, show the user the cause, fix it, deploy again |
| `release/pre-start-timeout` | More than 5 minutes. Make the migration shorter, or split it into more releases |
| `compose/pre-start-unsupported` | Give the step its own `command`. Keep only `command`, `user` and `working_dir` in it |

## Scheduled jobs

To run something on a schedule (cron), put it under the top-level `jobs:` key. Do not build a timer into a web
service: each copy of the service runs its own timer, and a replaced copy loses it.

```yaml
jobs:
  nightly-report:
    image: ghcr.io/acme/orders:2
    command: ["python", "manage.py", "report"]
    mem_limit: 256m
    triggers:
      schedule:
        - cron: "0 7 * * 1-5"
          timezone: Europe/London
```

- A job of an app that you build from source uses the same `image:` variable as its service, or it runs old code.
- With the CLI: `mctl` 0.47.0 or later, and Docker Compose 5.8.0 or later when Docker resolves the file. The MCP
  tool `deploy_app` needs neither.
- A live deploy, `mctl app promote` and `mctl app rollback` set the schedules. A preview runs no jobs. A removed job and a
  stopped app stop their schedules. A free app stops after 24 hours.
- One schedule per job: five fields of digits, `*`, `/`, `-` and `,` (Sunday is `0`, no names, no `@daily`).
  The default time zone is UTC.
- A run does not start while the run before it still runs. A failed run waits for the next time.
- One try of a run has 1 hour. A run that waited for a server, or that starts again after a lost server, can run
  until 2 hours after its time.
- Tell the user: the job must be safe to run two times, because a run starts again when a server goes away.
- Set `mem_limit` on the job. Add `cpus` only when the job needs steady CPU (see Slices). A job runs on top of the
  slices of the app and does not count against the spend cap: tell the user and wait for
  their yes before you add one, unless they asked for the job.
- On hosted Skipper one job runs at a time, and a job that waits fails 2 hours after its time. One job cannot be
  larger than the spend cap (one slice on a free app).
- Refused in a job: `manual: true`, `depends_on`, `ports`, `deploy`, `restart`, `scale`, `container_name`,
  `pre_start`, `concurrency: queue` and `missed_fires: skip`. A temporary app cannot have jobs.
- A job name has at most 52 lowercase letters, digits and `-`, and is not the name of a service.
- A hibernated pool runs no jobs. After a wake, a run can start before the services are ready: a job that calls
  a service should wait for it.
- `mctl app ps --json` shows each job with its schedule, last run and result. `mctl app logs <job>` shows the output.
- On `compose/job-unsupported`, follow the fix line.
- A GitHub Actions workflow copied from the template can drop `secrets: []` of a job, so the job gets every secret
  of the app. Check the step that resolves the Compose file, also in a fresh copy: it must restore `secrets: []`
  for `jobs`, not only for `services`. If it does not, tell the user and use these commands in that step. Keep the
  settings that the user changed in the workflow. An empty list counts as a `secrets:` list: before the restored
  list takes effect, name each stored secret in the service or job that reads it (see Secrets), or that service
  or job loses it.

  ```bash
  docker compose -p "$SKIPPER_APP" -f compose.yaml config --format json > compose.json
  if ! docker compose -p "$SKIPPER_APP" -f compose.yaml config --no-interpolate --format json > written.json; then
    echo "::error::Skipper can not see which services and jobs have 'secrets: []': write include and extends paths and other structural values without variables"
    exit 1
  fi
  jq --slurpfile w written.json 'reduce ("services", "jobs") as $s (.; if has($s) then .[$s] |= with_entries(
    if (.value | has("secrets") | not) and $w[0][$s][.key].secrets == [] then .value.secrets = [] else . end) else . end)' \
    compose.json > merged.json
  mv merged.json compose.json
  ```

  `jobs:` needs Compose 5.8.0 or later on the runner too: check `docker compose version` there.

## Status and logs

- `mctl app ps --json`: `app` (live release number, pool) and `release.services[]` (kind, image, ready,
  traffic, url). `mctl app ps --all-apps --json`: every app of the organization.
- `mctl app logs [SERVICE..] --json --tail 200`: NDJSON, one object per line. A log line is
  `{service, pod, time, line}`; a notice is `{event, ...}`. `--since 10m` limits the time.
  Do not use `-f` (follow) yourself: it runs until the user stops it.

## Slices: size and price (hosted pools only)

One slice is $1 a month: 256 MB of memory and 25 guaranteed cpu-units. CPU above that is free when the
server has room, up to 1,000 cpu-units for each copy.
Count the slices yourself before a deploy.

An app goes to a hosted pool when the organization has no pool of its own: leave out `--pool` then. On the
user's own pool these rules do not apply. Before you add, change or remove `mem_limit` or `cpus`, say what
changes and what it costs, and wait for a yes, unless the `fix` of a finding asks for it.

1. **Size by memory.** Set `mem_limit` to what the service really needs: `256m` = 1 slice, `512m` = 2, `1g` = 4.
   A service that sets no memory gets 256 MB.
2. **Leave out `cpus`.** On hosted Skipper, `cpus` is not a cap. It buys guaranteed CPU: `cpus: 1` = 32 slices =
   $32 a month. Set it only when the app needs steady CPU all the time.
3. **Count.** For each service, take the larger of `mem_limit` / 256 MB and `cpus` × 32. Round up, then multiply
   by the maximum number of copies. Add the services together.
   - `deploy.resources.limits.memory` and `deploy.resources.limits.cpus` count the same as `mem_limit` and
     `cpus`, and they win when both are set. With no memory limit, `mem_reservation` sets the size.
   - The maximum number of copies is `x-skipper.scale.<service>.max`, else `deploy.replicas`, else 1.
   - Do not count a database service that Skipper skips.
4. **Tell the user** the slices and the monthly price before you deploy. The minimum is $5 per organization.
   One app of one slice is free and stops after 24 hours; set no `cpus` for it. For more slices or no
   time limit, the user writes to support@multicloud.io, or deploys to an own pool under a new app name.

Example: a website with `mem_limit: 256m` and no `cpus` is 1 slice.

## Location (hosted pools only)

When the user says where the app must run ("only in the EU", "in the US, not in Virginia"), set
`location` in the compose file:

```yaml
x-skipper:
  location: "europe and not gb"
```

- Join region groups, areas, country codes or `<cloud>:<region>` with `and`, `or` and `not`. No
  parentheses. The names are on https://multicloud.io/docs/region-groups; never guess a name.
  `doctor` stops with `location/unknown-alias` on a wrong one.
- Always quote the value: a bare `no` (Norway) means "false" in YAML.
- Keep a lasting location in the file: a later deploy without a location removes it. For one deploy only,
  `mctl app up --location "europe and not gb" --json` (mctl 0.42.1 or later; `doctor` takes it too) wins over the file.
- `location/not-hosted`: the app runs on the organization's own pool. Remove `location` from the file and the
  command. The user can limit the pool instead: `mctl pool update <pool> --location "europe and not gb" --json`.
  This changes every workload of the pool and replaces its region list. Before you run it, show the current
  regions and the new location, and wait for a yes.
- Do not add a location that the user did not ask for: it can leave fewer servers to choose from.

## Secrets

The app reads a secret as an environment variable of the same name. List names: `mctl app secret list --json`
(names only; a value never comes back).

To set one, give the user the command and let them run it in their own terminal:

```bash
mctl app secret set DB_PASSWORD
```

It asks for the value without showing it. From a password manager the user may pipe it instead,
e.g. `op read op://vault/db/password | mctl app secret set DB_PASSWORD`. Never ask the user to paste a
value into the chat. Only during a move with `skipper-own-cloud`, and only from the vault that the user named,
you may run this pipe yourself. The first secret of an app that was never deployed needs `--pool <pool>`.
A secret applies from the next release: run `mctl app up --json` after it (with `SKIPPER_IMAGE`, when the file
uses it).

A private image: the user runs `mctl app secret set --registry ghcr.io --username <user> --app <app>` (add
`--pool <pool>` for a new app on their own pool) and types the registry token. You never see or pipe this token. Tell the user to use a token that can only read, and only the packages of this app.
On a shared hosted pool, private images need an organization with a payment (else `tier/private-image`) and
an image on `ghcr.io` or `docker.io`. An own pool with platform or size rules takes private images from the
same two registries. On an own pool without these rules, pin the private image by digest (`image@sha256:...`):
the check does not read it (notice `image/private-not-checked`), so a wrong token fails only at the deploy.
On the other pools `mctl app up --dry-run --json` checks the token. `doctor` never uses it.

Remove: `mctl app secret delete NAME --yes --json`, or `mctl app secret delete --registry ghcr.io --yes --json`
for a registry token (mctl 0.46.0 or later), after the user says yes.

**Which service gets which secret.** With no `secrets:` list in the file, every service gets every secret of
the app. For a file with more than one service, propose to name each secret only in the service that needs it.
Say what will change and wait for a yes:

```yaml
services:
  web:
    image: ghcr.io/acme/web:1.4
    secrets: [STRIPE_KEY]
  worker:
    image: ghcr.io/acme/worker:1.4
    secrets: [DATABASE_URL]
secrets:
  STRIPE_KEY:
    environment: STRIPE_KEY
  DATABASE_URL:
    environment: DATABASE_URL
```

- One `secrets:` list, also an empty one, limits the whole file: a service or job then gets only the secrets under its own `secrets:` and
  the ones that are keys of its own `environment:`. Before you add the first list, name every stored secret
  (`mctl app secret list --json`) in the service or job that reads it, or it loses it at the next release.
  If the file does not show which service or job reads a secret, ask the user.
- Each name under a service also needs its entry in the top-level `secrets:`, as in the example. Do not write a
  bare `NAME:` under `environment:` instead: Compose fills it from the local shell or `.env` file, and that value
  leaves the computer.
- A name under `secrets:` is also a file, `/run/secrets/<name>`.
- Notices, not stops: `secret/reaches-every-service` (no list) and `secret/reaches-no-service` (no service
  names that secret).

## Move the app to another pool

An app stays on the pool of its first release (`app/pool-mismatch`). To move it from the hosted pool to a pool in the
user's own cloud account, load the skill `skipper-own-cloud`.

## Remove the app

Only after the user confirms by name: `mctl app down --app <app> --yes --json`.

## When you are stuck

Show the user the last JSON `errors[]` as is (it has no secret values), what you changed in the
compose file, and the command that failed. Do not try other routes or raw API calls.

Then load the skill `multicloud-troubleshoot` (no skill support: `get_skill("multicloud-troubleshoot")`,
then `get_skill("multicloud-troubleshoot", file="reference/skipper.md")`). Find the error code in
its symptom table and follow that case. If the case says to contact support, collect a bundle with
`scripts/support-bundle.sh --app <app> --no-cluster` from that skill. Without the plugin, download
the script from
`https://raw.githubusercontent.com/multicloud/skills/main/plugins/multicloud-troubleshoot/skills/multicloud-troubleshoot/scripts/support-bundle.sh`
and read it before you run it. The bundle never holds app
logs or secret values.
