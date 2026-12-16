# Spec: pj-template-arch

Estado: aprobado por Luis (2026-11-30), flujo /to-spec
Fecha: 2026-11-30
Vocabulario: GLOSSARY.md y ADRs 0001-0005 del repo (ya escritos en PR #1).

## Problema

Los 9 repos `-arch` improvisaron su empaquetado: cada uno tiene una forma distinta (flat, command center con make/, minimal, sin Makefile), versionan distinto (tags vs último commit con el truco SKIP/-bin), y la publicación solo está bien cableada en algunos. Empaquetar algo nuevo o cambiar el pipeline significa re-descubrir cómo funciona cada repo, y un arreglo no baja a los demás. pj-template ya resolvió esto mismo para los tríos; la familia -arch no tiene su equivalente.

## Solución

pj-template-arch: plantilla independiente para la familia `-arch` que copia la cadena de distribución de pj-template y la adapta a empaquetado Arch. Cada hijo queda en modo dependencia: versiona solo su paquete y su configuración, y la plantilla le genera Makefile, scripts y workflows parametrizados con paquete.yml. Todos publican al canal stable dentro del mismo run del cron diario, gated a que haya tag nuevo. El contenido actual de cada hijo pasa a una rama legacy y después se estandariza.

## Costura de prueba

Una sola costura: el repo hijo generado. check.yml arma un hijo de prueba en modo dependencia, lo genera completo y verifica (esquema de paquete.yml, PKGBUILD y .SRCINFO consistentes, bash -n y shellcheck, rechazo de datos del molde). La segunda salida observable es la del cron: con changed=false no toca nada; con changed=true produce el .pkg y lo publica al canal stable; con fuente sin tags avisa y termina 0. Todo lo demás (generar.py, scripts, workflows) queda detrás de esa costura. ¿Te cuadra esta costura?

## Historias de usuario

1. Como mantenedor, quiero cambiar el pipeline una sola vez en pj-template-arch, para que baje a los 9 hijos por PR de sync con check sin tocar nada a mano.
2. Como mantenedor, quiero que cada hijo versione solo su paquete y su configuración, para que el diff de un PR del hijo sea solo lo que yo escribí.
3. Como mantenedor, quiero actualizar la plantilla en un hijo subiendo una línea (template_ref), para que mantener la flota no cueste nada.
4. Como mantenedor, quiero make sync y make listo en cada hijo, para que mi hábito diario no cambie.
5. Como mantenedor, quiero un solo estándar de versionado (tags estables vN.N), para que el PKGBUILD de sessionizer deje de usar el truco SKIP/-bin.
6. Como mantenedor, quiero la publicación al canal stable dentro del mismo run del cron gated a changed=true, para que no existan pasos opcionales que se olvidan.
7. Como mantenedor, quiero que el único driver sea el cron diario, para que nada dependa de dispatches desde los repos fuente.
8. Como mantenedor, quiero dar de alta rf-arch aunque su fuente no exista, para que despierte solo cuando rf tenga su primer tag.
9. Como mantenedor, quiero el contenido actual de cada -arch en una rama legacy de solo lectura, para que migrar no borre nada.
10. Como mantenedor, quiero vigilar-hijos y deriva con el chequeo de los 3 secretos, para que un hijo sin secretos o desviado aparezca en un solo issue.
11. Como mantenedor, quiero un Makefile flat (all = clean + update-upstream + build + install), para que probar un paquete a mano sea un comando.
12. Como agente WK, quiero que generar falle con datos del molde o falta de template_ref, para que nunca genere a medias.
13. Como agente WK, quiero un esquema que valide paquete.yml, para que los errores sean claros en check y en CI.
14. Como agente RV, quiero que check.yml arme un hijo de prueba de punta a punta, para que el PR de la plantilla demuestre que la generación funciona.
15. Como consumidor de [omarchy-personal], quiero paquetes firmados y actuales en el canal stable, para que pacman siempre instale la última estable de cada herramienta.

## Decisiones de implementación

- Plantilla independiente; pj-template no se toca (ADR 0001).
- Modo dependencia: el hijo versiona paquete.yml (con template_ref), PKGBUILD, .SRCINFO, tests/, README.md y AGENTS.md; la plantilla genera con ./pa el Makefile flat (con make sync y make listo), scripts/ (check_upstream.sh, update_package.sh, update-local.sh), update-upstream.yml, ci.yml y el caller de sync (ADR 0001).
- paquete.yml: pkgname, fuente (owner/repo), canal (default stable), extras opcional; lo valida schema/paquete.schema.json (ADR 0003).
- Cadena: push a main (paths del template) > notify-children > repository_dispatch a cada hijo de family.yml > el caller corre pj-sync > sube template_ref, regenera y abre PR con check (ADR 0001).
- Publicación: delegada a `robert-flo/omarchy-personal-repo` (ADR 0007). Dentro del run del cron (`25 6 * * *`, contenedor `archlinux:base-devel`), gated a `changed=true` (o `workflow_dispatch` con `publish=true`), `publicar.sh` dispara `sync-arch-pkgbuilds.yml` con `PJ_TEMPLATE_TOKEN` (con fallback al cron horario `:15` de `omarchy-personal-repo`). Cero secretos SSH/GPG en los hijos.
- Versionado: tags estables vN.N (sort -V) como webapps (ADR 0001).
- Hijo dormido: fuente sin tags ni releases, aviso claro y exit 0 (ADR 0001).
- Repo público; el secreto PJ_TEMPLATE_TOKEN (PAT nuevo de la familia) sigue siendo necesario para dispatch y PR entre repos (ADR 0002).
- Nombres heredados de pj-template (family.yml, plantillas/hijo, template-paths.txt, make nuevo-hijo, caller pj-template.yml) y script del hijo ./pa (ADR 0004).
- vigilar-hijos + deriva + chequeo de `PJ_TEMPLATE_TOKEN` por hijo activo (ADR 0005 / ADR 0007), con el issue único «hijos sin registrar o sin secret».
- Migración posterior: rama legacy por hijo y estandarización a modo dependencia (ADR 0001).

## Decisiones de prueba

- Un test bueno prueba comportamiento externo, nunca detalles internos de los scripts.
- Qué se prueba: la generación de punta a punta (hijo de prueba en check.yml), la validación de paquete.yml, la consistencia PKGBUILD/.SRCINFO, la calidad de shell (bash -n, shellcheck) y el rechazo de datos del molde.
- Prior art: scripts/check.sh y humo.py de pj-template (hijo de prueba + rechazos negativos); el smoke de instalación de package.yml de ravn-trio-arch (payload, pacman -Qkk) como contrato del run de empaquetado.
- Las salidas observables del cron son parte de la prueba: changed=false no toca nada, changed=true produce y publica, fuente sin tags avisa y termina 0.

## Fuera de alcance

- pj-template-cli (otro proyecto, para después; rf sería su primer hijo).
- Tocar pj-template o su cadena de distribución.
- Migrar los hijos durante la construcción (es tarea posterior, hijo por hijo con tu ok).
- El toolkit de omarchy-pkgs: se consume tal cual, no se modifica.
- La CLI rf en sí: su repo fuente todavía no existe.

## Notas

- El glosario y los ADRs 0001-0005 ya están escritos y viven en PR #1 del repo; este spec los usa como vocabulario y decisiones.
- Tras tu ok: publico este spec en el tracker y corro /to-tickets; el desglose vuelve como borrador para tu aprobación antes de publicar ningún issue.
