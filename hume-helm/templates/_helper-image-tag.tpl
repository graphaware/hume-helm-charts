{{/*
Hume version deployed by this release.

Order: global.humeVersion, then the legacy top-level appVersion, then the chart appVersion.
A component's own <component>.image.tag still wins over this (see the *ImageTag helpers).

global.humeVersion must stay on the chart's MAJOR.MINOR line (chart 3.3.x deploys Hume 3.3.x):
templates, configuration keys and migrations are written for that line only. Set
global.allowVersionMismatch to deploy another version anyway.
*/}}
{{- define "hume.appVersion" -}}
{{- $global := .Values.global | default dict -}}
{{- $version := coalesce $global.humeVersion .Values.appVersion .Chart.AppVersion | toString -}}
{{- if and (ne $version .Chart.AppVersion) (not $global.allowVersionMismatch) -}}
{{- $line := regexFind "^[0-9]+\\.[0-9]+\\." .Chart.AppVersion -}}
{{- if not (hasPrefix $line $version) -}}
{{- fail (printf "Hume version %q is not supported by this chart: chart %s deploys Hume %sx only. Install the chart from the same MAJOR.MINOR line as the Hume version, or set global.allowVersionMismatch: true to deploy it anyway (unsupported)." $version .Chart.Version $line) -}}
{{- end -}}
{{- end -}}
{{- $version -}}
{{- end -}}

{{/*
Value for the app.kubernetes.io/version label: the Hume version, made label-safe.
*/}}
{{- define "hume.versionLabel" -}}
{{- include "hume.appVersion" . | replace "+" "_" | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "apiImageTag" -}}
{{- .Values.api.image.tag | default (include "hume.appVersion" .) -}}
{{- end -}}

{{- define "webImageTag" -}}
{{- .Values.web.image.tag | default (include "hume.appVersion" .) -}}
{{- end -}}

{{- define "orchestraImageTag" -}}
{{- .Values.orchestra.image.tag | default (include "hume.appVersion" .) -}}
{{- end -}}

{{- define "eventStoreImageTag" -}}
{{- .Values.eventstore.image.tag | default (include "hume.appVersion" .) -}}
{{- end -}}

{{- define "mediaImageTag" -}}
{{- .Values.media.image.tag | default (include "hume.appVersion" .) -}}
{{- end -}}

{{- define "maestroImageTag" -}}
{{- .Values.maestro.image.tag | default (include "hume.appVersion" .) -}}
{{- end -}}
