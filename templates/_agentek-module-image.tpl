{{- /* Форк поставляет бандл из своего ModuleSource, а образы апстрима остаются в реестре платформы: */ -}}
{{- /* перекрывает одноимённый хелпер deckhouse_lib_helm (шаблоны родительского чарта Helm парсит последними). */ -}}
{{- define "helm_lib_internal_module_registry_base" }}
  {{- $context := index . 0 }}
  {{- $moduleName := index . 1 }}
  {{- $registryPath := index . 2 }}
  {{- $registryBase := $context.Values.global.modulesImages.registry.base }}
  {{- if eq $moduleName "sdsReplicatedVolume" }}
    {{- $registryBase = join "/" (list (include "agentek_sds_platform_module_registry" $context) (trimAll "/" $registryPath)) }}
  {{- else if dig $moduleName "registry" "base" "" $context.Values }}
    {{- $registryBase = join "/" (list (trimAll "/" (index $context.Values $moduleName "registry" "base")) (trimAll "/" $registryPath)) }}
  {{- end }}
  {{- $registryBase }}
{{- end }}

{{- define "agentek_sds_platform_module_registry" -}}
  {{- printf "%s/modules" (trimSuffix "/" .Values.global.modulesImages.registry.base) -}}
{{- end -}}

{{- /* Usage: {{ include "agentek_sds_pinned_image" (list . "linstor-server") }} — образ, пересобранный форком. */ -}}
{{- define "agentek_sds_pinned_image" -}}
  {{- $context := index . 0 -}}
  {{- $name := index . 1 -}}
  {{- $context.Files.Get (printf "files/agentek-%s-image.txt" $name) | trim | required (printf "files/agentek-%s-image.txt is required" $name) -}}
{{- end -}}
