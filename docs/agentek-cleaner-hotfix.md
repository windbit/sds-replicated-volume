> Для оператора: сопровождение hotfix cleaner в форке `sds-replicated-volume`.

## Предел изменений

Форк основан на `v0.9.15`; cleaner загружает исправленный скрипт из ConfigMap. Контроллеры LINSTOR и SDS используют образы форка; остальные контейнеры используют образы платформы. Два экземпляра скрипта проверяются тестом на побайтовое совпадение.

DaemonSet использует `OnDelete`: изменение шаблона не перезапускает satellite автоматически. Обновляй pod по одному и после каждого проверяй готовность satellite, кворум, состояние реплик и доступность потребителей. После завершения перехода стратегия остаётся ручной до отдельного решения об её изменении.

Адреса образов и конфигурация доступа к реестру для компонентов платформы берутся из глобальных настроек Deckhouse. При переходе на другую версию модуля сравни отрендеренные манифесты с установленными и проверь соответствие схемы глобальных values.

## Проверка

```bash
python3 -m unittest discover -s images/linstor-server/tests -v
git diff --check
```

Проверки рендера используют `helm` и Python-пакет `PyYAML`. Перед переключением источника проверь отдельный кластер: исходные digest контроллеров и satellite, поддержку ModuleSource выбранным реестром, доступность образов на чистой ноде и поведение cleaner при недоступном LINSTOR.

## Сборка bundle

Сборщик добавляет шаблоны и скрипт к исходному bundle `v0.9.15`; содержимое `images_digests.json`, бинарные hooks и остальные файлы остаются из базового образа. Перед сборкой загрузи базовый bundle в Docker и закоммить изменения: скрипт проверяет его image ID и чистоту файлов сборки.

```bash
docker tag sha256:e7e53c537ae45cca8ea11fd28c02cfe11b7151bdf8de684e14d82b7dbf74cb7d agentek-sds-base:v0915
BASE_MODULE_IMAGE=agentek-sds-base:v0915 \
CONTROLLER_IMAGE=agentek-sds-oldcontroller:030db6a \
LINSTOR_IMAGE=agentek-sds-linstor-server:8c3a181 \
OUTPUT_MODULE_IMAGE=agentek-sds-module:local \
bash agentek/build-bundle.sh
```

## Сборка тестового release

**Релизы `v0.9.17` и `v0.9.18` предназначены для исправления и возврата исходных образов.** Перед публикацией проверь версии upstream: релиз возврата сохраняет источник форка, а штатный переход на официальный источник требует официального релиза выше `v0.9.18`. Сборщик проверяет базовый release и соответствующий bundle.

```bash
docker tag sha256:d7d3e4727897b1bd99edc7638808671cf5231929d4993bf986f5600b5b3e7278 agentek-sds-release-base:v0915
BASE_RELEASE_IMAGE=agentek-sds-release-base:v0915 \
BUNDLE_MODULE_IMAGE=agentek-sds-bundle:props-ecb75ee \
OUTPUT_RELEASE_IMAGE=agentek-sds-release:v0.9.17 \
bash agentek/build-release.sh
```

Релиз возврата собирай с `RELEASE_VARIANT=rollback`, bundle `agentek-sds-bundle:props-rollback-ecb75ee` и версией `v0.9.18`. Перед применением проверь переключение и возврат на отдельном кластере и сравни отрендеренные образы с установленными.
