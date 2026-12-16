# GLOSARIO

Términos de pj-template-arch y de su familia de hijos `-arch`. Se acumula entre tareas.

- **modo dependencia** — El hijo versiona su paquete (paquete.yml, PKGBUILD, .SRCINFO, tests/, README.md, AGENTS.md) y, desde la decisión de T6 (ADR-0006, PR #24), también los generados: Makefile, scripts/, update-upstream.yml, ci.yml y el caller de sync. `./pa` los regenera desde pj-template-arch al SHA de `template_ref` y el check exige que estén sin deriva.
- **template_ref** — SHA completo de pj-template-arch declarado en paquete.yml; lo sube el PR de sync.
- **paquete.yml** — El único archivo de datos que llenás a mano en el hijo: pkgname, repo fuente, canal, extras, template_ref. Mismo patrón que proyecto.yml en pj-template; lo valida `schema/paquete.schema.json`.
- **generar** — Lo que hace `./pa` en el hijo: escribe Makefile, scripts/ y workflows, parametrizados con paquete.yml.
- **make sync** — Actualiza `template_ref` al último main de pj-template-arch y regenera; el uso diario de Luis en los hijos.
- **make listo** — `git pull --rebase --autostash` + traer el template + generar + check; el otro hábito diario de Luis.
- **family.yml** — Listado de hijos de la plantilla; lo leen notify-children y vigilar-hijos.
- **notify-children.yml** — Workflow solo de la plantilla: push a main con cambios de paths del template dispara `repository_dispatch` en cada hijo de family.yml.
- **pj-sync.yml** — Workflow reutilizable: sube template_ref, regenera y abre PR con check en el hijo.
- **caller** — El workflow del hijo (lo manda `plantillas/hijo/`): corre pj-sync en línea, a diario y a mano.
- **cron diario** — `update-upstream.yml` de cada hijo: `25 6 * * *` en contenedor `archlinux:base-devel`; detecta el tag estable nuevo de la fuente y, si cambió, sube PKGBUILD/.SRCINFO, compila y publica. Todo en el mismo run.
- **tag estable** — El tag `vN.N` más alto de la fuente (`sort -V`); única fuente de versionado. El esquema por último commit y el truco SKIP/-bin de sessionizer mueren.
- **check_upstream.sh** — Resuelve el tag estable, baja el tarball y compara pkgver y sha256 contra el PKGBUILD; escribe `changed`, `upstream_tag`, `archive_sha256`, etc. en outputs.
- **update_package.sh** — Sube pkgver, pkgrel y el checksum del PKGBUILD a partir de lo que emite check_upstream.sh.
- **canal stable** — Rama `gh-pages` de `robert-flo/omarchy-personal-repo`, repo `[omarchy-personal]`. Desde ADR 0007, `omarchy-personal-repo` es el único publicador y firmante; los hijos delegan vía `sync-arch-pkgbuilds.yml`.
- **publicación gated** — El mismo run del cron que detecta el cambio compila y publica; no hay paso opcional ni dispatch desde los repos fuente.
- **hijo dormido** — Hijo cuya fuente todavía no existe o no tiene tags (rf-arch): el cron avisa con un mensaje claro y termina 0, sin fallar el run.
- **rama legacy** — Rama de solo lectura con el contenido actual de cada `-arch` antes de estandarizarlo.
- **runbook de secretos** — Histórico (reemplazado por ADR 0007): antes exigía 3 secretos SSH/GPG por hijo; ahora solo `omarchy-personal-repo` firma y publica, y cada hijo solo usa `PJ_TEMPLATE_TOKEN`.
- **deriva** — Porcentaje de archivos del hijo idénticos a lo que generaría la plantilla actual; `make deriva` y vigilar-hijos lo miden.
- **hijo de prueba** — Hijo efímero que arma check.yml para verificar la generación de punta a punta.
- **nuevo-hijo** — Comando previsto en ADR-0004 para dar de alta un hijo nuevo (`make nuevo-hijo P=<paquete>`); todavía sin implementar en la plantilla.
