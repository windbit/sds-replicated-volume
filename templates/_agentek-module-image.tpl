{{- /* Сохраняем ссылки на образы платформы при смене источника модуля. */ -}}
{{- define "agentek_sds_platform_module_registry" -}}
  {{- printf "%s/modules" (trimSuffix "/" .Values.global.modulesImages.registry.base) -}}
{{- end -}}

{{- define "agentek_sds_module_image" -}}
  {{- $context := index . 0 -}}
  {{- $imageName := index . 1 -}}
  {{- $digest := index $context.Values.global.modulesImages.digests.sdsReplicatedVolume $imageName -}}
  {{- if not $digest -}}
    {{- fail (printf "Image sdsReplicatedVolume.%s has no digest" $imageName) -}}
  {{- end -}}
  {{- printf "%s/%s@%s" (include "agentek_sds_platform_module_registry" $context) $context.Chart.Name $digest -}}
{{- end -}}
