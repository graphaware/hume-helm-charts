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
# Values files should not hardcode a Hume version, or they break at the next release line. Use:
#   @HUME_LINE@        the chart's MAJOR.MINOR, from hume-helm/Chart.yaml appVersion (e.g. 3.3)
#   @HUME_OTHER_LINE@  the next MINOR line, which the chart must refuse (e.g. 3.4)
# They are replaced in the values and in the expectations before rendering.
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

chart_field() { sed -n "s/^$2:[[:space:]]*//p" "$ROOT/$1/Chart.yaml" | tr -d "\"'"; }
HUME_APP=$(chart_field hume-helm appVersion)
HUME_MAJOR=${HUME_APP%%.*}
HUME_MINOR=${HUME_APP#*.}; HUME_MINOR=${HUME_MINOR%%.*}
HUME_LINE="$HUME_MAJOR.$HUME_MINOR"
HUME_OTHER_LINE="$HUME_MAJOR.$((HUME_MINOR + 1))"

echo "==> chart versions (Hume $HUME_APP, line $HUME_LINE)"
# both charts ship the same Hume version, and the umbrella depends on this checkout's alerting chart
[ "$(chart_field hume-alerting appVersion)" = "$HUME_APP" ] ||
  { echo "    hume-alerting appVersion $(chart_field hume-alerting appVersion) differs from hume $HUME_APP" >&2; exit 1; }
alerting_dep=$(awk '/name: hume-alerting/ { f=1 } f && /version:/ { print $2; exit }' "$ROOT/hume-helm/Chart.yaml")
[ "$alerting_dep" = "$(chart_field hume-alerting version)" ] ||
  { echo "    hume depends on hume-alerting $alerting_dep, but the chart here is $(chart_field hume-alerting version)" >&2; exit 1; }
# the chart's MAJOR.MINOR is the Hume line it deploys
case "$(chart_field hume-helm version)" in
  "$HUME_LINE".*) ;;
  *) echo "    chart version $(chart_field hume-helm version) is not on the Hume $HUME_LINE line" >&2; exit 1 ;;
esac

# fill_versions FILE: print the path of FILE with the version placeholders replaced
fill_versions() {
  local dest="$WORK/values-$(basename "$1")"
  sed -e "s/@HUME_LINE@/$HUME_LINE/g" -e "s/@HUME_OTHER_LINE@/$HUME_OTHER_LINE/g" "$1" >"$dest"
  echo "$dest"
}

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
echo "==> hume-alerting (global.humeVersion)"
out=$(helm template t "$WORK/hume-alerting" --set global.humeVersion="$HUME_LINE.99")
for img in hume-alerting-controller hume-alerting-operator; do
  grep -qF "$img:$HUME_LINE.99\"" <<<"$out" || { echo "    $img does not follow global.humeVersion" >&2; exit 1; }
done
if helm template t "$WORK/hume-alerting" --set global.humeVersion="$HUME_OTHER_LINE.0" >/dev/null 2>&1; then
  echo "    hume-alerting accepted Hume $HUME_OTHER_LINE.0, from another line" >&2; exit 1
fi

failed=0
# check LABEL [VALUES_FILE]
check() {
  local label=$1 file=${2:-}
  local out="$WORK/rendered.yaml" args=() expect
  [ -n "$file" ] && file=$(fill_versions "$file") && args=(-f "$file")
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
