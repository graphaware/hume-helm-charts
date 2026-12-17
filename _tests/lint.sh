#!/usr/bin/env bash
# Lint and render the charts against every values file in deployment-scenarios/ and _tests/.
#
# Runs on a temporary copy, so the working tree is never touched. The umbrella chart is
# tested with the hume-alerting chart from this checkout rather than the published one.
#
# A values file can assert that rendering produces a resource, one per line:
#   # expect: ServiceMonitor/hume-maestro-service-monitor
#
# Usage: _tests/lint.sh      (needs helm 3; no registry login, the public registry allows anonymous pulls)
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

cp -R "$ROOT/hume-alerting" "$ROOT/hume-helm" "$WORK/"
rm -rf "$WORK/hume-alerting/charts" "$WORK/hume-helm/charts"

# point the hume-alerting dependency at the local chart
sed -i.bak 's|^\([[:space:]]*repository:[[:space:]]*\)oci://docker.graphaware.com/public$|\1file://../hume-alerting|' "$WORK/hume-helm/Chart.yaml"
grep -q 'file://../hume-alerting' "$WORK/hume-helm/Chart.yaml" || { echo "could not repoint the hume-alerting dependency" >&2; exit 1; }

echo "==> dependencies"
helm dependency update "$WORK/hume-alerting" >/dev/null
helm dependency update "$WORK/hume-helm" >/dev/null

echo "==> hume-alerting (defaults)"
helm lint "$WORK/hume-alerting" >/dev/null
helm template t "$WORK/hume-alerting" >/dev/null

failed=0
check() {
  local label=$1; shift
  local out="$WORK/rendered.yaml"
  echo "==> hume-helm ($label)"
  if ! helm lint "$WORK/hume-helm" "$@" >"$WORK/lint.log" 2>&1; then
    cat "$WORK/lint.log"; failed=1; return
  fi
  if ! helm template t "$WORK/hume-helm" "$@" >"$out" 2>"$WORK/template.log"; then
    cat "$WORK/template.log"; failed=1; return
  fi
  # each "-f file" may carry "# expect: Kind/name" lines
  local file expect
  while [ $# -gt 0 ]; do
    if [ "$1" = "-f" ]; then
      file=$2; shift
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
    fi
    shift
  done
}

check "defaults"
while IFS= read -r f; do
  check "${f#"$ROOT"/}" -f "$f"
done < <({ find "$ROOT/deployment-scenarios" -type f \( -name '*.yml' -o -name '*.yaml' \)
           find "$ROOT/_tests" -maxdepth 1 -type f \( -name '*.yml' -o -name '*.yaml' \) ! -name '*-out.yml'; } | sort)

if [ "$failed" -ne 0 ]; then
  echo "FAILED" >&2; exit 1
fi
echo "OK"
