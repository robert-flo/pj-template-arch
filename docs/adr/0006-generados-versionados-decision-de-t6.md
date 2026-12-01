# ADR 0006: los generados se versionan en el hijo (decisión de T6)

Estado: aceptada (T6, PR #24 de pj-template-arch, 2026-12-01)

## Contexto

El grill del 2026-11-30 y el ADR 0001 definían modo dependencia con el hijo versionando solo ~6 archivos: los generados (Makefile, scripts/, workflows) vivirían en la plantilla y bajarían con `./pa`. El piloto de T6 con ravn-webapps-arch terminó en otra parte: el check del hijo corre en el repo del hijo (CI de PR y de push), así que los generados tienen que estar versionados ahí, y un sync cuyo diff no los incluya no es revisable.

## Decisión

Desde el PR #24 los generados se versionan en cada hijo: Makefile, scripts/ (`check_upstream.sh`, `update_package.sh`, `update-local.sh`), `update-upstream.yml`, `ci.yml` y el caller de sync quedan commiteados. `./pa` los regenera desde pj-template-arch al SHA de `template_ref`, y el check del hijo (más `make deriva` y vigilar-hijos) exige que estén idénticos a lo que la plantilla genera: deriva distinta de cero falla.

Esto supersede parcialmente el ADR 0001 y el spec («el hijo versiona solo sus archivos» ya no es cierto); ambos quedan como registro fechado de lo decidido ese día, sin reescribirse.

Además: `make nuevo-hijo P=<paquete>`, que nombra el ADR 0004, no existe todavía en la plantilla. Queda marcado como pendiente de implementación en README y glosario; no se documenta como comando disponible.

## Consecuencias

- El PR de sync de un hijo incluye el diff de los generados y se revisa completo.
- El hijo compila y pasa check sin depender de tener la plantilla clonada a mano.
- La deriva entre lo versionado y lo que generaría la plantilla es visible y vigilada.
- `nuevo-hijo` sigue en deuda; cuando exista, este ADR y el README se actualizan.
