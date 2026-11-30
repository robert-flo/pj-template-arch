# Spec de construcción: pj-template-arch

Estado: publicado para revisión de Luis; construir solo con su ok
Fecha: 2026-11-30
Arquitectura: ADRs 0001 a 0005 de este repo. Fuera de alcance: pj-template-cli, tocar pj-template, migrar hijos (T-6 se ejecuta después, hijo por hijo).

## Qué versiona el hijo y qué genera la plantilla

| El hijo versiona | La plantilla genera con ./pa |
| --- | --- |
| paquete.yml (con template_ref) | Makefile flat (`all` = clean + update-upstream + build + install; trae `make sync` y `make listo`) |
| PKGBUILD | scripts/check_upstream.sh, update_package.sh, update-local.sh |
| .SRCINFO | .github/workflows/update-upstream.yml (cron + publicación gated) |
| tests/ | .github/workflows/ci.yml |
| README.md, AGENTS.md | .github/workflows/pj-template.yml (caller de sync) |

## Cadena, publicación y casos borde

- Sync: push a main de la plantilla (paths del template) → notify-children → repository_dispatch a cada hijo de family.yml → el caller corre pj-sync → sube template_ref, regenera y abre PR con check.
- Publicación: dentro del run del cron (`25 6 * * *`, contenedor `archlinux:base-devel`), gated a `changed=true`: check → update PKGBUILD/.SRCINFO → build como builder → install-test → artifact → commit/push → publicar al canal `stable` de omarchy-personal-repo con el toolkit de omarchy-pkgs y los 3 secretos del runbook. `workflow_dispatch` a mano compila e instala pero no publica.
- Fuente sin tags (rf-arch): aviso claro en el resumen del run y exit 0; el hijo queda dormido.
- Versionado: tags estables `vN.N` de la fuente; nada de builds por último commit.

## Tickets

**T-1 · Esqueleto del repo y molde de hijo.** Repo pj-template-arch con README, AGENTS, GLOSARIO, docs/adr (0001 a 0005), este spec, `schema/paquete.schema.json`, `template-paths.txt` y `plantillas/hijo/{pa,Makefile,gitignore,pj-template.yml}`.
Hecho cuando: el esqueleto está versionado y template-paths.txt lista todo lo que la plantilla manda a los hijos.

**T-2 · Generación parametrizada.** `./pa` trae el template al SHA de `template_ref` y corre `scripts/generar.py`: valida paquete.yml contra el esquema y escribe Makefile, scripts/ y workflows del hijo con `pkgname` y `fuente` sustituidos; falla con datos del molde o falta de template_ref.
Hecho cuando: un hijo de prueba generado queda completo y `./pa check` pasa.

**T-3 · Cadena de sync completa.** `pj-sync.yml` reutilizable con `scripts/ci-sync.sh` y `ci-pr.sh` (sube template_ref, regenera, abre PR con check), `notify-children.yml` con el filtro de paths, `family.yml` con los 9 hijos y el secreto `PJ_TEMPLATE_TOKEN` en plantilla e hijos.
Hecho cuando: un cambio del template abre el PR de sync en los 9 con check verde.

**T-4 · update-upstream.yml con publicación gated.** Cron `25 6 * * *` más workflow_dispatch; el run completo descrito arriba, con publicación al canal `stable` y manejo de fuente sin tags.
Hecho cuando: en un hijo con tag nuevo el mismo run compila y publica, y en rf-arch el run avisa y termina 0.

**T-5 · check.yml con hijo de prueba y humo.** En cada PR: valida paquete.yml, arma un hijo de prueba en modo dependencia, genera y verifica; `bash -n` y shellcheck de scripts y tests; PKGBUILD y .SRCINFO consistentes; rechazo de datos del molde.
Hecho cuando: check verde en la plantilla y en el hijo de prueba.

**T-6 · Migración por hijo (posterior).** Para cada uno de los 9: rama `legacy` de solo lectura con el contenido actual, estandarización a modo dependencia, PKGBUILD de ravn-sessionizer-arch retrabajado a tags, y los 3 secretos por hijo vía runbook. rf-arch queda listo y dormido.
Hecho cuando: los 9 hijos están en modo dependencia, con secretos y sin deriva; vigilar-hijos cierra su issue.

## Orden y dependencias

T-1 → T-2 → (T-3 en paralelo con T-4) → T-5 → T-6 hijo por hijo, con el ok de Luis en cada uno.
