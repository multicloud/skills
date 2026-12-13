#!/usr/bin/env bash
# Collect a Multicloud support bundle: IDs, states and log tails only.
#
#   support-bundle.sh [--pool <pool>] [--app <app>] [--cloud-account <id>] [--org <org-id>]
#                     [--ns <offloaded-namespace>] [--no-cluster] [--out <file>]
#
# Give at least one of --pool, --app or --cloud-account. Every run also collects the mctl version,
# the sign-in method, the organization overview, the payment gate and the cloud-account list.
#   --pool            the pool, its diagnosis, Knative state and peerings; with a kubectl context
#                     also the Extend connector, virtual nodes and bridge of the current cluster
#   --app             a Skipper app: live release, services, the last 10 releases, secret NAMES
#                     (never a value) and the GitHub trust. It never collects app logs: they can
#                     hold tokens.
#   --cloud-account   one cloud account (status, regions, last check)
#   --no-cluster      skip every kubectl and helm command (for example a Skipper-only user)
#
# Read-only. It runs only the commands listed below (an allow-list), on the current kubectl
# context and as the signed-in mctl user. It never reads the content of a Secret (it checks only
# that the bridge key Secret exists), never prints a bundle-created object as YAML, never runs
# `mctl extend peering show` (the first read of a READY peering returns the bundle once), never
# runs `helm get values --all`, and never prints an environment variable value except
# MULTICLOUD_ORG and MULTICLOUD_API_URL (for MULTICLOUD_API_KEY it prints only "set" or "not set").
# Check the file before you send it. Every line in it came from your own cluster or account.
set -uo pipefail

POOL="" APP="" ACCOUNT="" ORG="" NS="my-apps" OUT="" CLUSTER=1
while [ $# -gt 0 ]; do
  case "$1" in
    --pool|--app|--cloud-account|--org|--ns|--out)
      [ $# -ge 2 ] && [ -n "$2" ] || { echo "$1 needs a value." >&2; exit 2; } ;;
  esac
  case "$1" in
    --pool)          POOL="$2"; shift 2 ;;
    --app)           APP="$2"; shift 2 ;;
    --cloud-account) ACCOUNT="$2"; shift 2 ;;
    --org)           ORG="$2"; shift 2 ;;
    --ns)            NS="$2"; shift 2 ;;
    --no-cluster)    CLUSTER=0; shift ;;
    --out)           OUT="$2"; shift 2 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done
if [ -z "$POOL$APP$ACCOUNT" ]; then
  echo "usage: $0 [--pool <pool>] [--app <app>] [--cloud-account <id>] [--org <org-id>] [--ns <namespace>] [--no-cluster] [--out <file>]" >&2
  echo "Give at least one of --pool, --app or --cloud-account." >&2
  exit 2
fi
case "$ACCOUNT" in
  *[!0-9]*) echo "--cloud-account takes the numeric ID (mctl cloud-account list)." >&2; exit 2 ;;
esac
OUT="${OUT:-$HOME/multicloud-onboarding/support-bundle-$(date -u +%Y%m%dT%H%M%SZ).txt}"
umask 077
mkdir -p "$(dirname "$OUT")"

if [ -z "$ORG" ] && [ -z "${MULTICLOUD_ORG:-}" ]; then
  orgs="$(mctl auth status 2>/dev/null | sed -n 's/^Organizations: //p')"
  [ -n "$orgs" ] || echo "mctl lists no organization (not signed in, or the API key is refused). The bundle records the errors; pass --org <org-id> if you know it." >&2
  case "$orgs" in
    *,*) echo "You belong to several organizations ($orgs). Run again with --org <org-id>." >&2; exit 2 ;;
  esac
fi
MCTL=(mctl)
[ -n "$ORG" ] && MCTL+=(--org "$ORG")

scrub() {  # a second guard: mask anything shaped like a key or token
  sed -E -e 's/mca_[A-Za-z0-9_-]+/mca_[REDACTED]/g' \
         -e 's/([Bb]earer )[A-Za-z0-9._~+\/=-]+/\1[REDACTED]/g' \
         -e 's/eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+/[REDACTED-JWT]/g' \
         -e 's/((api[_-]?key|token|password|secret)["]?[=:][ ]*["]?)[^ ",}]+/\1[REDACTED]/Ig'
}

run() {  # run <title> <command...>: print the command, then its output (stdout and stderr)
  printf '\n### %s\n$ %s\n' "$1" "${*:2}"
  "${@:2}" 2>&1 | tail -n 60 | scrub
}

{
  printf '# Multicloud support bundle\n# created %s UTC\n' "$(date -u +%FT%TZ)"
  printf '# organization %s, pool %s, app %s, cloud account %s, offloaded namespace %s\n' \
    "${ORG:-${MULTICLOUD_ORG:-(only one)}}" "${POOL:--}" "${APP:--}" "${ACCOUNT:--}" "$NS"
  run "mctl version"              mctl --version
  run "sign-in"                   sh -c "mctl auth status | grep -E '^(API URL|Method|Organizations):'"
  printf '\n### environment\nMULTICLOUD_API_KEY %s\nMULTICLOUD_ORG %s\nMULTICLOUD_API_URL %s\n' \
    "$([ -n "${MULTICLOUD_API_KEY:-}" ] && echo set || echo 'not set')" \
    "${MULTICLOUD_ORG:-(not set)}" "${MULTICLOUD_API_URL:-(not set)}" | scrub
  run "overview"                  "${MCTL[@]}" overview
  run "payment gate"              "${MCTL[@]}" billing
  run "cloud accounts"            "${MCTL[@]}" cloud-account list
  run "support access"            "${MCTL[@]}" ssh support list

  if [ -n "$ACCOUNT" ]; then
    run "cloud account"           "${MCTL[@]}" cloud-account show "$ACCOUNT"
  fi

  if [ -n "$APP" ]; then
    run "app"                     "${MCTL[@]}" app ps --app "$APP"
    run "app releases"            "${MCTL[@]}" app releases --app "$APP"
    run "app secret names"        "${MCTL[@]}" app secret list --app "$APP"
    run "app GitHub trust"        "${MCTL[@]}" app github-trust show "$APP"
  fi

  if [ -n "$POOL" ]; then
    run "pool"                    "${MCTL[@]}" pool show "$POOL"
    run "pool diagnose"           "${MCTL[@]}" pool diagnose "$POOL"
    run "pool Knative"            "${MCTL[@]}" pool knative "$POOL"
    run "peerings"                "${MCTL[@]}" extend peering list "$POOL"
  fi

  if [ -n "$POOL" ] && [ "$CLUSTER" = 1 ] && kubectl config current-context >/dev/null 2>&1; then
    run "kubectl context"           kubectl config current-context
    run "server version"            kubectl version
    run "connector release"         helm list -n liqo
    run "connector IDs"             sh -c "helm get values liqo-consumer -n liqo -o json | jq -r '\"clusterID=\" + (.liqo.discovery.config.clusterID // \"-\"), \"remoteClusterID=\" + (.reflectionKick.remoteClusterID // \"-\")'"
    run "liqo pods"                 kubectl -n liqo get pods -o wide
    run "liqo jobs"                 kubectl -n liqo get jobs
    run "virtual nodes"             kubectl get nodes -l liqo.io/type=virtual-node -L multicloud.io/pool
    run "virtual node conditions and taints" sh -c 'for n in $(kubectl get nodes -l liqo.io/type=virtual-node -o jsonpath="{.items[*].metadata.name}"); do echo "node $n"; kubectl get node "$n" -o jsonpath="{range .status.conditions[*]}{.type}={.status} {.reason}{\"\n\"}{end}{range .spec.taints[*]}taint {.key}={.value}:{.effect}{\"\n\"}{end}"; done'
    run "namespace offloading"      kubectl get namespaceoffloadings.offloading.liqo.io -A -o custom-columns=NS:.metadata.namespace,PHASE:.status.offloadingPhase
    run "liqo controller log"       sh -c 'kubectl -n liqo logs deploy/liqo-controller-manager --tail=300 | grep -E "^E|level=error|Required value|NamespaceMaps" | tail -n 20'
    run "workload pods"             kubectl -n "$NS" get pods -o wide
    run "workload events"           kubectl -n "$NS" get events --sort-by=.lastTimestamp -o custom-columns=TIME:.lastTimestamp,REASON:.reason,OBJECT:.involvedObject.name,MESSAGE:.message
    run "bridge pods"               kubectl -n multicloud-extend-proxy get pods -o wide
    run "bridge config"             kubectl -n multicloud-extend-proxy get configmap extend-proxy-config -o jsonpath='{.data.config\.yaml}'
    run "bridge key Secret present" kubectl -n multicloud-extend-proxy get secret extend-proxy-api-key -o name
    run "bridge log"                kubectl -n multicloud-extend-proxy logs deploy/extend-proxy --tail=40
    run "bridge events"             kubectl -n multicloud-extend-proxy get events --sort-by=.lastTimestamp -o custom-columns=TIME:.lastTimestamp,REASON:.reason,OBJECT:.involvedObject.name,MESSAGE:.message
  fi
  if [ -n "$POOL" ] && [ "$CLUSTER" = 1 ] && ! kubectl config current-context >/dev/null 2>&1; then
    printf '\n### cluster checks\nskipped: no kubectl context\n'
  elif [ -n "$POOL" ] && [ "$CLUSTER" = 0 ]; then
    printf '\n### cluster checks\nskipped: --no-cluster\n'
  fi
} > "$OUT"

chmod 600 "$OUT"
echo "saved $OUT ($(wc -l < "$OUT") lines). Read it before you send it."
