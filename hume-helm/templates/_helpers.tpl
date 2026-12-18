{{/*
Expand the name of the chart.
*/}}
{{- define "hume-helm.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "hume-helm.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Create chart name and version as used by the chart label.
*/}}
{{- define "hume-helm.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "hume.selectorLabels" -}}
app.kubernetes.io/name: {{ include "hume-helm.fullname" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "hume.labels" -}}
app.kubernetes.io/name: {{ include "hume-helm.fullname" . }}
app.kubernetes.io/version: {{ include "hume.versionLabel" . | quote }}
helm.sh/chart: {{ include "hume-helm.fullname" . }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/part-of: {{ .Chart.Name }}
{{- end -}}

{{/*
Create the name of the service account to use
*/}}
{{- define "hume-helm.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "hume-helm.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}
{{/*
Probe initial delay. Takes a probe values map, e.g. .Values.api.probes.startupProbe.
Reads initialDelaySeconds, but if the legacy misspelled key inititalDelaySeconds is set
it wins: the chart defaults use the correct spelling, so the legacy key can only come
from a user override.
*/}}
{{- define "hume.probeInitialDelay" -}}
{{- if hasKey . "inititalDelaySeconds" -}}
{{ .inititalDelaySeconds }}
{{- else -}}
{{ .initialDelaySeconds | default 0 }}
{{- end -}}
{{- end -}}

{{/*
Name of the ConfigMap that registers Maestro as a Hume API agent.
Empty primaryConfigMapRef (the default) means the chart's own, release-prefixed ConfigMap.
The pre-3.3 default "api-maestro-primary-configmap" is treated the same way, so values
files that copied the old default keep working.
*/}}
{{- define "hume.maestroChartPrimaryConfigMapName" -}}
{{ include "hume-helm.fullname" . }}-api-maestro-primary-configmap
{{- end -}}

{{- define "hume.maestroPrimaryConfigMapName" -}}
{{- $ref := .Values.maestro.primaryConfigMapRef | default "" | trim -}}
{{- if or (not $ref) (eq $ref "api-maestro-primary-configmap") -}}
{{ include "hume.maestroChartPrimaryConfigMapName" . }}
{{- else -}}
{{ $ref }}
{{- end -}}
{{- end -}}

{{/*
Maestro LLM provider settings, resolved from the camelCase keys with fallback to the
pre-3.3 hyphenated ones (ollama.base-url, azure-openai.*, log-llm-requests). The chart
defaults only carry the camelCase keys, so a legacy key can only come from a user override,
and it wins when set. Returns YAML: use with fromYaml.
*/}}
{{- define "hume.maestroLlm" -}}
{{- $m := .Values.maestro -}}
{{- $ollama := $m.ollama | default dict -}}
{{- $az := $m.azureOpenai | default dict -}}
{{- $azLegacy := index $m "azure-openai" | default dict -}}
{{- $azKey := $az.apiKey | default dict -}}
{{- $azKeyLegacy := $azLegacy.apiKey | default dict -}}
{{- $log := $m.logLlmRequests | default false -}}
{{- if hasKey $m "log-llm-requests" }}{{ $log = index $m "log-llm-requests" }}{{ end -}}
ollamaBaseUrl: {{ index $ollama "base-url" | default $ollama.baseUrl | default "" | quote }}
azureDeploymentName: {{ ($azLegacy.deployment | default dict).name | default ($az.deployment | default dict).name | default "" | quote }}
azureEndpoint: {{ $azLegacy.endpoint | default $az.endpoint | default "" | quote }}
azureApiKeySecretName: {{ $azKeyLegacy.secretKeyName | default $azKey.secretKeyName | default "" | quote }}
azureApiKeySecretKey: {{ $azKeyLegacy.secretKeyRef | default $azKey.secretKeyRef | default "" | quote }}
logLlmRequests: {{ $log | toString | quote }}
{{- end -}}

{{/*
Deprecated Maestro value keys found in the user's values, one per line.
*/}}
{{- define "hume.maestroDeprecatedKeys" -}}
{{- $m := .Values.maestro -}}
{{- if hasKey ($m.ollama | default dict) "base-url" }}maestro.ollama.base-url -> maestro.ollama.baseUrl
{{ end -}}
{{- if hasKey $m "azure-openai" }}maestro.azure-openai -> maestro.azureOpenai
{{ end -}}
{{- if hasKey $m "log-llm-requests" }}maestro.log-llm-requests -> maestro.logLlmRequests
{{ end -}}
{{- end -}}
