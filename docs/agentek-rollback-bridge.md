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
