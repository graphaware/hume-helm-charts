#!/usr/bin/env bash
# Lint and render the charts against every values file in deployment-scenarios/ and _tests/.
#
# Runs on a temporary copy, so the working tree is never touched. The umbrella chart is
# tested with the hume-alerting chart from this checkout rather than the published one.
#
# A values file can carry assertions, one per line:
#   # expect: ServiceMonitor/hume-maestro-service-monitor   a resource of that kind and name is rendered
#   # expect-text: implementation: 'MAESTRO'                 the rendered output contains this text
#   # expect-no-text: /chat                                 the rendered output does not contain this text
#   # expect-fail: requires Hume Media                       rendering fails, with this text in the error
#
# Usage: _tests/lint.sh   (needs helm 3)
#
# Subcharts (Bitnami PostgreSQL, Keycloak, Kafka) come from docker.graphaware.com:
# - with HARBOR_USERNAME and HARBOR_PASSWORD set, the script logs in (into a throwaway registry
#   config) and runs the full check, subcharts included;
# - otherwise it tries without credentials, and if the registry refuses, it drops the
#   dependencies and checks the Hume templates only, with a warning;
# - LINT_NO_DEPS=1 forces that Hume-templates-only mode.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

cp -R "$ROOT/hume-alerting" "$ROOT/hume-helm" "$WORK/"
rm -rf "$WORK/hume-alerting/charts" "$WORK/hume-helm/charts"

# point the hume-alerting dependency at the local chart
sed -i.bak 's|^\([[:space:]]*repository:[[:space:]]*\)oci://docker.graphaware.com/public$|\1file://../hume-alerting|' "$WORK/hume-helm/Chart.yaml"
grep -q 'file://../hume-alerting' "$WORK/hume-helm/Chart.yaml" || { echo "could not repoint the hume-alerting dependency" >&2; exit 1; }

# remove the top-level dependencies: block (and the lock) from a chart copy
drop_dependencies() {
  awk '/^dependencies:/ { skip=1; next } skip && /^[^ \t#]/ { skip=0 } !skip' "$1/Chart.yaml" >"$1/Chart.yaml.tmp"
  mv "$1/Chart.yaml.tmp" "$1/Chart.yaml"
  rm -f "$1/Chart.lock"
}

fetch_dependencies() {
  helm dependency update "$WORK/hume-alerting" >"$WORK/deps.log" 2>&1 &&
    helm dependency update "$WORK/hume-helm" >>"$WORK/deps.log" 2>&1
}

echo "==> dependencies"
subcharts=1
if [ "${LINT_NO_DEPS:-}" = "1" ]; then
  subcharts=0
else
  if [ -n "${HARBOR_USERNAME:-}" ] && [ -n "${HARBOR_PASSWORD:-}" ]; then
    export HELM_REGISTRY_CONFIG="$WORK/registry.json"
    printf '%s' "$HARBOR_PASSWORD" | helm registry login docker.graphaware.com -u "$HARBOR_USERNAME" --password-stdin >/dev/null
    fetch_dependencies || { cat "$WORK/deps.log"; echo "could not fetch the subcharts with the given credentials" >&2; exit 1; }
  elif ! fetch_dependencies; then
    sed -n '/Error/p' "$WORK/deps.log"
    subcharts=0
  fi
fi
if [ "$subcharts" -eq 0 ]; then
  echo "WARNING: subcharts not checked (no registry access): checking the Hume templates only."
  echo "         Set HARBOR_USERNAME and HARBOR_PASSWORD for the full check."
  rm -rf "$WORK/hume-alerting/charts" "$WORK/hume-helm/charts"
  drop_dependencies "$WORK/hume-alerting"
  drop_dependencies "$WORK/hume-helm"
fi

echo "==> hume-alerting (defaults)"
helm lint "$WORK/hume-alerting" >/dev/null
helm template t "$WORK/hume-alerting" >/dev/null

failed=0
# check LABEL [VALUES_FILE]
check() {
  local label=$1 file=${2:-}
  local out="$WORK/rendered.yaml" args=() expect
  [ -n "$file" ] && args=(-f "$file")
  echo "==> hume-helm ($label)"

  # a file with "# expect-fail:" lines must fail to render, with each message in the error
  if [ -n "$file" ] && grep -q '^# expect-fail:' "$file"; then
    if helm template t "$WORK/hume-helm" ${args[@]+"${args[@]}"} >/dev/null 2>"$WORK/template.log"; then
      echo "    rendered, but was expected to fail"; failed=1; return
    fi
    while IFS= read -r expect; do
      grep -qF -- "$expect" "$WORK/template.log" || { echo "    error does not mention: $expect"; cat "$WORK/template.log"; failed=1; }
    done < <(sed -n 's/^# expect-fail: *//p' "$file")
    return
  fi

  if ! helm lint "$WORK/hume-helm" ${args[@]+"${args[@]}"} >"$WORK/lint.log" 2>&1; then
    cat "$WORK/lint.log"; failed=1; return
  fi
  if ! helm template t "$WORK/hume-helm" ${args[@]+"${args[@]}"} >"$out" 2>"$WORK/template.log"; then
    cat "$WORK/template.log"; failed=1; return
  fi
  [ -n "$file" ] || return 0

  while IFS= read -r expect; do
    if ! awk -v want="$expect" '
          /^---/ { kind=""; inmeta=0; next }
          /^kind:/ { kind=$2 }
          /^metadata:/ { inmeta=1; next }
          inmeta && /^  name:/ { if (kind "/" $2 == want) found=1; inmeta=0 }
          /^[^ ]/ && !/^metadata:/ { inmeta=0 }
          END { exit !found }' "$out"; then
      echo "    missing expected resource: $expect"; failed=1
    fi
  done < <(sed -n 's/^# expect: *//p' "$file")

  while IFS= read -r expect; do
    grep -qF -- "$expect" "$out" || { echo "    missing expected text: $expect"; failed=1; }
  done < <(sed -n 's/^# expect-text: *//p' "$file")

  while IFS= read -r expect; do
    ! grep -qF -- "$expect" "$out" || { echo "    unexpected text present: $expect"; failed=1; }
  done < <(sed -n 's/^# expect-no-text: *//p' "$file")
}

check "defaults"
while IFS= read -r f; do
  check "${f#"$ROOT"/}" "$f"
done < <({ find "$ROOT/deployment-scenarios" -type f \( -name '*.yml' -o -name '*.yaml' \)
           find "$ROOT/_tests" -maxdepth 1 -type f \( -name '*.yml' -o -name '*.yaml' \) ! -name '*-out.yml'; } | sort)

if [ "$failed" -ne 0 ]; then
  echo "FAILED" >&2; exit 1
fi
echo "OK"
