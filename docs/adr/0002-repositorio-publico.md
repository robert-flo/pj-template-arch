# ADR 0002: pj-template-arch es un repo público

Estado: aceptada (grill de Luis, 2026-11-30)

## Contexto

pj-template es privado y por eso necesita `PJ_TEMPLATE_TOKEN` hasta para bajarlo con su script en CI. La familia `*-arch` y el canal `[omarchy-personal]` (gh-pages de omarchy-personal-repo, el que consume pacman) son públicos: los PKGBUILD citan tarballs públicos de tags de fuentes públicas.

## Decisión

pj-template-arch es público, igual que sus hijos.

## Consecuencias

- `./pa` baja el template sin token en clones locales y en hijos.
- El secreto `PJ_TEMPLATE_TOKEN` sigue siendo necesario en la plantilla y en cada hijo: `repository_dispatch` entre repos y abrir el PR de sync que dispara CI no se pueden hacer con `GITHUB_TOKEN`.
