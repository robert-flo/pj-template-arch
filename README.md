# pj-template-arch

La plantilla de empaquetado Arch de la familia `*-arch`: modo dependencia como pj-template, con el estándar de ravn-webapps-arch y publicación al canal `stable` de `omarchy-personal-repo` dentro del mismo run del cron diario. Mata la divergencia actual de los 9 hijos `-arch`.

## Estado: construido y en operación

- Cadena aterrizada: modo dependencia con generados versionados y check que lo exige (T6, PR #24), tanda 2 migrada (PR #26) y tanda 1 cerrada (PRs #15 y #10 de sus hijos) al 2026-12-01.
- Los 9 hijos tienen los 3 secretos del runbook y `PJ_TEMPLATE_TOKEN`; el primer test real de publicación es el cron del 2026-12-02 06:25 SV.
- `make nuevo-hijo` (ADR-0004) sigue sin implementar: queda marcado como pendiente, no como comando disponible.
- Manual de agentes: [AGENTS.md](AGENTS.md)
- Paths que genera la plantilla: [template-paths.txt](template-paths.txt)
- Spec de construcción y tickets T-1 a T-6: [docs/spec-pj-template-arch.md](docs/spec-pj-template-arch.md)
- Decisiones: [docs/adr/](docs/adr/)
- Glosario: [GLOSSARY.md](GLOSSARY.md)
