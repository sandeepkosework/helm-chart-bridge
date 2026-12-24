{{/* Env shared by livekit-api and livekit-agent. Call with (dict "root" $ "c" <component> "container" "<name>") */}}
{{- define "lk.app.env" -}}
- {name: LIVEKIT_URL, value: {{ include "lk.livekitInternalUrl" .root | quote }}}
- {name: CONTAINER_NAME, value: {{ .container | quote }}}
- {name: LOG_FORMAT, value: {{ .root.Values.app.logFormat | quote }}}
- {name: TURN_HOST, value: "coturn"}
- {name: TURN_PORT, value: {{ .root.Values.coturn.listeningPort | quote }}}
- {name: LIVEKIT_RTC_PORTS, value: {{ printf "%v,%v-%v" .root.Values.livekitServer.rtc.tcpPort .root.Values.livekitServer.rtc.portRangeStart .root.Values.livekitServer.rtc.portRangeEnd | quote }}}
- {name: MONGO_DB_NAME, value: {{ .root.Values.app.mongoDbName | quote }}}
- {name: TWILIO_TRUNK_NAME, value: {{ .root.Values.app.twilio.trunkName | quote }}}
- {name: TWILIO_PHONE_NUMBERS, value: {{ .c.twilioPhoneNumbers | quote }}}
{{- if .root.Values.app.injectLivekitKeys }}
- name: LIVEKIT_API_KEY
  valueFrom: {secretKeyRef: {name: {{ include "lk.credSecret" .root }}, key: LIVEKIT_API_KEY}}
- name: LIVEKIT_API_SECRET
  valueFrom: {secretKeyRef: {name: {{ include "lk.credSecret" .root }}, key: LIVEKIT_API_SECRET}}
{{- end }}
{{- with .c.extraEnv }}
{{ toYaml . }}
{{- end }}
{{- end }}

{{- define "lk.app.volumeMounts" -}}
{{- if .Values.persistence.transcripts.enabled }}
- {name: transcripts, mountPath: /app/transcripts}
{{- end }}
{{- if .Values.persistence.recordings.enabled }}
- {name: recordings, mountPath: /app/recordings}
{{- end }}
{{- if or (eq .Values.app.vault.mode "hostPath") (eq .Values.app.vault.mode "secret") }}
- {name: vault-secrets, mountPath: /vault/secrets, readOnly: true}
{{- end }}
{{- end }}

{{- define "lk.app.volumes" -}}
{{- if .Values.persistence.transcripts.enabled }}
- name: transcripts
  persistentVolumeClaim:
    claimName: {{ .Values.persistence.transcripts.existingClaim | default "transcripts" }}
{{- end }}
{{- if .Values.persistence.recordings.enabled }}
- name: recordings
  persistentVolumeClaim:
    claimName: {{ .Values.persistence.recordings.existingClaim | default "recordings" }}
{{- end }}
{{- if eq .Values.app.vault.mode "hostPath" }}
- name: vault-secrets
  hostPath:
    path: {{ .Values.app.vault.hostPath }}
    type: Directory
{{- else if eq .Values.app.vault.mode "secret" }}
- name: vault-secrets
  secret:
    secretName: {{ .Values.app.vault.secretName }}
{{- end }}
{{- end }}

{{- define "lk.app.podAnnotations" -}}
checksum/app-env: {{ include (print .Template.BasePath "/secret-app-env.yaml") . | sha256sum }}
checksum/config: {{ include (print .Template.BasePath "/configmap-configs.yaml") . | sha256sum }}
{{- if and (eq .Values.app.vault.mode "injector") .Values.app.vault.injectorAnnotations }}
{{ toYaml .Values.app.vault.injectorAnnotations }}
{{- end }}
{{- end }}
