{{/* Labels for every object. Call with the root context. */}}
{{- define "boutique.labels" -}}
app.kubernetes.io/part-of: online-boutique
app.kubernetes.io/managed-by: {{ .Release.Service }}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version }}
environment: {{ required "environment must be set in values-<env>.yaml" .Values.environment }}
{{- end }}

{{/* Digest-pinned image. Call with (dict "root" $ "name" <service>). */}}
{{- define "boutique.image" -}}
{{- $image := index .root.Values.images .name | default dict -}}
{{- $digest := required (printf "no image digest for %s in images-%s.yaml; run the Jenkins pipeline first" .name .root.Values.environment) $image.digest -}}
{{- printf "%s/online-boutique/%s@%s" (required "infra.registry is required" .root.Values.infra.registry) .name $digest -}}
{{- end }}

{{/* Public hostname of this environment. */}}
{{- define "boutique.hostname" -}}
{{- required "infra.hostnames.<env> is required" (index .Values.infra.hostnames .Values.environment) -}}
{{- end }}

{{- define "boutique.containerSecurity" -}}
allowPrivilegeEscalation: false
readOnlyRootFilesystem: true
capabilities:
  drop: [ALL]
{{- end }}

{{/* Health check. Call with one entry of .Values.services. */}}
{{- define "boutique.probe" -}}
{{- if .healthPath -}}
httpGet:
  path: {{ .healthPath }}
  port: app
{{- else -}}
grpc:
  port: {{ .port }}
{{- end }}
{{- end }}

{{/* Job spec that scales every Deployment in the namespace. Call with (dict "root" $ "replicas" <n>). */}}
{{- define "boutique.scaleJob" -}}
backoffLimit: 3
template:
  metadata:
    labels:
      app.kubernetes.io/name: scheduler
  spec:
    serviceAccountName: scheduler
    restartPolicy: Never
    {{- with .root.Values.priorityClassName }}
    priorityClassName: {{ . }}
    {{- end }}
    securityContext:
      runAsNonRoot: true
      runAsUser: 65532
      runAsGroup: 65532
      seccompProfile:
        type: RuntimeDefault
    containers:
      - name: kubectl
        image: {{ .root.Values.scheduler.image }}
        args: [scale, deployment, --selector=boutique/scalable=true, --replicas={{ .replicas }}]
        resources:
          requests: {cpu: 10m, memory: 32Mi}
          limits: {memory: 64Mi}
        securityContext:
          {{- include "boutique.containerSecurity" .root | nindent 10 }}
{{- end }}
