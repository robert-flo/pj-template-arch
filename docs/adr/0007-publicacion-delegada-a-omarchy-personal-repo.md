# ADR 0007: Publicación delegada a omarchy-personal-repo (único publicador)

Estado: aceptada (2026-12-16) — reemplaza la publicación directa a `gh-pages` de ADR 0001 y los 3 secretos SSH/GPG por hijo de ADR 0005.

## Contexto

En ADR 0001 cada hijo `-arch` publicaba directamente en la rama `gh-pages` de `robert-flo/omarchy-personal-repo` usando `scripts/publicar.sh` (`omarchy-pkgs/bin/publish-artifact`) con 3 secretos por repositorio (`SSH_DEPLOY_KEY`, `GPG_PRIVATE_KEY`, `GPG_PASSPHRASE`).

Posteriormente, `omarchy-personal-repo` adoptó su propio `ADR-0001` (opción D) y `sync-arch-pkgbuilds.yml`: cada corrida de `release.yml` (disparada a diario por `auto-pin.yml` y cada hora por `sync-arch-pkgbuilds.yml`) reconstruye `gh-pages/stable/x86_64` desde cero (`rm -rf`) usando **exclusivamente** `pkgbuilds/*/` en `omarchy-personal-repo`. Como consecuencia, cualquier paquete publicado directo a `gh-pages` por un hijo `-arch` sin estar registrado en `omarchy-personal-repo` desaparecía horas después (ocurrió el 11–12 de diciembre de 2026 con `kaku-board` y `openboard`).

## Decisión

1. **`robert-flo/omarchy-personal-repo` es el único publicador y firmante de `gh-pages`.** Solo ese repositorio guarda `GPG_PRIVATE_KEY` y escribe en `gh-pages`.
2. **Responsabilidad de cada hijo `-arch`:** detectar nuevos tags estables, actualizar `PKGBUILD` y `.SRCINFO`, compilar con `makepkg`, validar con `pacman -U`, subir el artifact y commitear/empujar `PKGBUILD` + `.SRCINFO` a su rama principal.
3. **`scripts/publicar.sh` delega la publicación:** dispara `gh workflow run sync-arch-pkgbuilds.yml -R robert-flo/omarchy-personal-repo --ref main` usando `PJ_TEMPLATE_TOKEN` si está presente; si no hay token o el PAT no tiene permiso `actions:write` sobre `omarchy-personal-repo`, avisa y sale con 0 dejando que el cron horario (`15 * * * *`) de `omarchy-personal-repo` sincronice el `PKGBUILD`.
4. **Cero secretos SSH/GPG en los hijos:** se eliminan `SSH_DEPLOY_KEY`, `GPG_PRIVATE_KEY` y `GPG_PASSPHRASE` de `update-upstream.yml`, `publicar.sh` y `vigilar-hijos.sh`. El único secreto vigilado por hijo activo es `PJ_TEMPLATE_TOKEN`.

## Consecuencias

- Ningún paquete publicado vuelve a ser borrado por `omarchy-personal-repo/bin/release`.
- Dar de alta un hijo nuevo ya no exige crear deploy keys ni copiar claves GPG: basta registrar el repo en `omarchy-personal-repo` (`pkgbuilds/<pkg>/PKGBUILD` + `.github/workflows/sync-arch-pkgbuilds.yml`) y cargar `PJ_TEMPLATE_TOKEN` en el hijo.
- El contenedor CI de cada hijo ya no instala `rclone`, `gnupg` ni `openssh`.
