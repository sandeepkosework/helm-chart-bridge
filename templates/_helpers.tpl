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
{{- /* Kubernetes would inject <SERVICE>_PORT=tcp://... for every Service in the namespace (PROMETHEUS_PORT,
       REDIS_PORT, ...). Those collide with the apps' own env vars, so switch the injection off. */ -}}
enableServiceLinks: false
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

{{/* Name of the Secret that holds LIVEKIT_API_KEY, LIVEKIT_API_SECRET, TURN_USERNAME, TURN_PASSWORD */}}
{{- define "lk.credSecret" -}}
{{ .Values.credentials.existingSecret | default "livekit-credentials" }}
{{- end }}

{{/* env entries read from the credentials Secret. Call with (dict "root" $ "keys" (list "A" "B")) */}}
{{- define "lk.credEnv" -}}
{{- $s := include "lk.credSecret" .root -}}
{{- range .keys }}
- name: {{ . }}
  valueFrom:
    secretKeyRef: {name: {{ $s }}, key: {{ . }}}
{{- end }}
{{- end }}

{{/* The IP of the node the pod runs on (used instead of hard-coded node IPs) */}}
{{- define "lk.hostIPEnv" -}}
- name: HOST_IP
  valueFrom:
    fieldRef: {fieldPath: status.hostIP}
{{- end }}

{{/*
Init container that builds a config file from a token template (ConfigMap livekit-config-templates)
and the credentials Secret, so no secret value is ever stored in the chart or in a ConfigMap.
Call with (dict "root" $ "src" "livekit.yaml" "dest" "livekit.yaml").
Mounts: /tpl (templates, read-only) and /out (in-memory emptyDir shared with the main container).
*/}}
{{- define "lk.renderInit" -}}
- name: render-config
  image: {{ include "lk.image" .root.Values.renderImage }}
  imagePullPolicy: {{ .root.Values.renderImage.pullPolicy }}
  env:
    {{- include "lk.credEnv" (dict "root" .root "keys" (list "LIVEKIT_API_KEY" "LIVEKIT_API_SECRET" "TURN_USERNAME" "TURN_PASSWORD")) | nindent 4 }}
  command: ["sh", "-ec"]
  args:
    - |
      for v in LIVEKIT_API_KEY LIVEKIT_API_SECRET TURN_USERNAME TURN_PASSWORD; do
        eval "val=\${$v:-}"
        [ -n "$val" ] || { echo "credentials Secret is missing $v" >&2; exit 1; }
      done
      awk '
      BEGIN { n = split("LIVEKIT_API_KEY LIVEKIT_API_SECRET TURN_USERNAME TURN_PASSWORD", T, " ") }
      {
        line = $0
        for (i = 1; i <= n; i++) {
          tok = "@@" T[i] "@@"
          while ((p = index(line, tok)) > 0)
            line = substr(line, 1, p - 1) ENVIRON[T[i]] substr(line, p + length(tok))
        }
        print line
      }' /tpl/{{ .src }} > /out/{{ .dest }}
  volumeMounts:
    - {name: config-tpl, mountPath: /tpl, readOnly: true}
    - {name: config, mountPath: /out}
{{- end }}

{{/* ServiceAccount and SecretStore used for the Vault login */}}
{{- define "lk.serviceAccount" -}}livekit-stack{{- end }}
{{- define "lk.secretStore" -}}livekit-vault{{- end }}
