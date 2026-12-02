> Для оператора: подготовка промежуточного bundle при проверке отката SDS.

**Промежуточный bundle возвращает исходные образы контроллеров и cleaner и сохраняет ручную стратегию satellite.** После выпуска hotfix он удерживает ConfigMap до замены всех pod, использующих исправленный скрипт. Это позволяет проверять ноды по одной до рассмотрения возврата официального source.

Образы и credentials компонентов платформы определяются тем же helper, что и в hotfix. Перед применением сравни рендер промежуточного и исходного модулей с актуальными values: шаблон pod DaemonSet должен совпадать, а ConfigMap сохраниться. Сравнение рендера не подтверждает порядок reconciliation, совместимость версий ModuleRelease и безопасное поведение перехода на официальный source.

Для сборки промежуточного bundle используй `BUNDLE_VARIANT=rollback`; сборщик без этого параметра выпускает hotfix. Для наложения изменения нужен `patch`.

Проверки:

```bash
python3 -m unittest discover -s images/linstor-server/tests -v
git diff --check
```

```bash
BASE_MODULE_IMAGE=agentek-sds-base:v0915 \
OUTPUT_MODULE_IMAGE=agentek-sds-module:rollback \
BUNDLE_VARIANT=rollback bash agentek/build-bundle.sh
```

## Возврат на исходный ModuleRelease

**Переключение ModuleSource само по себе не возвращает более старый release.** Deckhouse `v1.77.8` сравнивает версии всех релизов модуля между источниками и пропускает версию ниже установленной. Принудительное применение старого pending-релиза обходит пропуск без ссылки на установленный release: предыдущий release может остаться в состоянии `Deployed`. Удаление активного release удаляет модуль с файловой системы и запускает перезапуск Deckhouse. Повторная установка существующего release загружает его из источника, указанного в метках этого release.

Эти ограничения следуют из [расчёта задачи release](https://github.com/deckhouse/deckhouse/blob/4d3254f9a196a37b99d15c8b7e87591684368df8/deckhouse-controller/pkg/releaseupdater/task_calculator.go#L424) и [контроллера release](https://github.com/deckhouse/deckhouse/blob/4d3254f9a196a37b99d15c8b7e87591684368df8/deckhouse-controller/pkg/controller/module-controllers/release/controller.go#L886). Перед установкой форка с повышенной версией проверь и задокументируй поддерживаемый способ возврата на официальный release. Промежуточный bundle восстанавливает образы и настройки компонентов, но продолжает использовать release форка.
