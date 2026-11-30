# ADR 0005: vigilar-hijos y deriva entran en pj-template-arch

Estado: aceptada (grill de Luis, 2026-11-30): igual que pj-template

## Contexto

La divergencia entre los `-arch` es justo el problema que esta plantilla mata, y los 3 secretos del runbook son el punto de falla típico de la publicación. pj-template ya tiene el mecanismo: vigilar-hijos (diario y a mano) más `make deriva`.

## Decisión

pj-template-arch incluye `vigilar-hijos.yml` y `scripts/deriva.sh` adaptados:

- hijos registrados en family.yml frente a los que existen;
- los 3 secretos presentes por hijo (`SSH_DEPLOY_KEY`, `GPG_PRIVATE_KEY`, `GPG_PASSPHRASE`; el deploy key es nuevo por repo, las GPG se copian desde ravn-trio-arch con el script maestro del workstation);
- porcentaje de deriva por hijo.

Si falta algo o hay deriva, abre o actualiza el issue único «hijos sin registrar o sin secret»; cuando todo está bien, lo cierra.

## Consecuencias

- Un solo issue acumula lo que falta, hijo por hijo.
- La migración (T-6) queda vigilada por el mismo mecanismo mientras avanza.
