{{/* Chart label */}}
{{- define "lk.chart" -}}
{{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/* Labels. Call with (dict "root" $ "name" "<component>") */}}
{{- define "lk.labels" -}}
helm.sh/chart: {{ include "lk.chart" .root }}
{{ include "lk.selectorLabels" . }}
app.kubernetes.io/part-of: livekit-stack
app.kubernetes.io/version: {{ .root.Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .root.Release.Service }}
{{- end }}

{{- define "lk.selectorLabels" -}}
app.kubernetes.io/name: {{ .name }}
app.kubernetes.io/instance: {{ .root.Release.Name }}
{{- end }}

{{/* image: repository:tag */}}
{{- define "lk.image" -}}
{{ printf "%s:%s" .repository (toString .tag) }}
{{- end }}

{{/* Common pod spec fields. Call with (dict "root" $ "c" <component values>) */}}
{{- define "lk.podCommon" -}}
{{- with .root.Values.global.imagePullSecrets }}
imagePullSecrets:
  {{- toYaml . | nindent 2 }}
{{- end }}
{{- with (.c.nodeSelector | default .root.Values.global.nodeSelector) }}
nodeSelector:
  {{- toYaml . | nindent 2 }}
{{- end }}
{{- with (.c.tolerations | default .root.Values.global.tolerations) }}
tolerations:
  {{- toYaml . | nindent 2 }}
{{- end }}
{{- with .c.affinity }}
affinity:
  {{- toYaml . | nindent 2 }}
{{- end }}
{{- end }}

{{/* hostNetwork pods need ClusterFirstWithHostNet to resolve in-cluster names (redis, livekit-server) */}}
{{- define "lk.hostNetwork" -}}
{{- if .hostNetwork }}
hostNetwork: true
dnsPolicy: ClusterFirstWithHostNet
{{- end }}
{{- end }}

{{- define "lk.redisAddress" -}}
{{- if .Values.redis.enabled -}}
redis:{{ .Values.redis.port }}
{{- else -}}
{{ required "redis.externalAddress is required when redis.enabled=false" .Values.redis.externalAddress }}
{{- end -}}
{{- end }}

{{- define "lk.livekitInternalUrl" -}}
ws://livekit-server:{{ .Values.livekitServer.port }}
{{- end }}

{{- define "lk.appEnvSecret" -}}
{{ .Values.app.existingEnvSecret | default "app-env" }}
{{- end }}

{{- define "lk.storageClass" -}}
{{- $sc := .sc | default .root.Values.global.storageClass -}}
{{- if $sc }}
storageClassName: {{ $sc | quote }}
{{- end }}
{{- end }}

{{- define "lk.tlsSecret" -}}
{{ .Values.coturn.tlsSecretName | default .Values.ingress.tls.secretName }}
{{- end }}
