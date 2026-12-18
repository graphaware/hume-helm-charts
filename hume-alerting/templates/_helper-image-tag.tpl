{{/*
Hume version deployed by this release.

Order: global.humeVersion (shared with the hume chart when installed as its subchart), then the
chart appVersion. controller.image.tag and operator.image.tag still win over this.

global.humeVersion must stay on the chart's MAJOR.MINOR line (chart 3.3.x deploys Hume 3.3.x).
Set global.allowVersionMismatch to deploy another version anyway.
*/}}
{{- define "hume-alerting.appVersion" -}}
{{- $global := .Values.global | default dict -}}
{{- $version := coalesce $global.humeVersion .Chart.AppVersion | toString -}}
{{- if and (ne $version .Chart.AppVersion) (not $global.allowVersionMismatch) -}}
{{- $line := regexFind "^[0-9]+\\.[0-9]+\\." .Chart.AppVersion -}}
{{- if not (hasPrefix $line $version) -}}
{{- fail (printf "Hume version %q is not supported by this chart: chart hume-alerting %s deploys Hume %sx only. Install the chart from the same MAJOR.MINOR line as the Hume version, or set global.allowVersionMismatch: true to deploy it anyway (unsupported)." $version .Chart.Version $line) -}}
{{- end -}}
{{- end -}}
{{- $version -}}
{{- end -}}

{{/*
Value for the app.kubernetes.io/version label: the Hume version, made label-safe.
*/}}
{{- define "hume-alerting.versionLabel" -}}
{{- include "hume-alerting.appVersion" . | replace "+" "_" | trunc 63 | trimSuffix "-" -}}
{{- end -}}
