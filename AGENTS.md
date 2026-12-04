# AGENTS.md — pj-template-arch

Plantilla independiente de la familia `-arch` de Roberto: empaqueta herramientas propias para el
canal `stable` de [omarchy-personal]. Copia la cadena de distribución de pj-template y la adapta a
Arch (decisión en [docs/adr/0001](docs/adr/0001-arquitectura-pj-template-arch.md)). Si sos un
agente trabajando en este repo, leé esto, el spec (`docs/spec-pj-template-arch.md`) y los ADRs
antes de tocar nada. Los términos están en `GLOSSARY.md`.

## Qué es

- Una plantilla para la familia `*-arch` en **modo dependencia**, igual que pj-template para los
  tríos: el hijo escribe a mano solo 6 archivos (`paquete.yml`, `PKGBUILD`, `.SRCINFO`, `tests/`,
  `README.md`, `AGENTS.md`) y todo lo demás lo genera `./pa` desde esta plantilla al SHA de
  `template_ref`: `Makefile`, `scripts/` (`check_upstream.sh`, `update_package.sh`,
  `update-local.sh`, `publicar.sh`), `.gitignore`, `.github/workflows/update-upstream.yml`,
  `ci.yml` y el caller `pj-template.yml`. La lista exacta vive en `template-paths.txt`. Los
  generados también quedan versionados en el repo del hijo: el cron, el CI y el dispatch viven
  ahí y GitHub solo corre lo versionado (T6, issue #14). No se editan a mano; el PR de sync los
  repone y su diff es la revisión de deriva.
- `paquete.yml` (validado por [schema/paquete.schema.json](schema/paquete.schema.json)) lleva los
  datos del hijo: `pkgname`, `fuente` (`owner/repo`), `canal` (default `stable`), `template_ref`
  (SHA de 40 hex) y `extras` opcional. Sin claves de más. `molde` y `pj-template-arch` son nombres
  reservados: generar falla si el hijo los carga.
- El Makefile y los scripts no llevan valores del hijo (leen `paquete.yml` o son genéricos), así
  que la regeneración reproduce lo generado byte a byte. Los únicos valores sustituidos van en
  `update-upstream.yml` (la fuente y el pkgname).
- `update-upstream.yml` generado es el estilo de ravn-webapps-arch completado con la publicación
  (T3, issue #11): el cron diario `25 6 * * *` es el único driver y hace check + update + build +
  install-test + artifact + commit; solo si encontró un cambio, publica en el canal de paquete.yml
  (sección de abajo).
- El caller `pj-template.yml` referencia el workflow reutilizable `pj-sync.yml` (T2, issue #10):
  en repository_dispatch (pj-template-sync) sube template_ref al SHA del payload con
  `scripts/ci-sync.sh` y abre el PR con `scripts/ci-pr.sh`. Para que el sync funcione, Roberto
  carga el secreto `PJ_TEMPLATE_TOKEN` a mano en la plantilla y en cada hijo; `family.yml` lista
  los hijos y su flag `activo` (todos dormidos hasta migrarlos, T6/T7).
- `vigilar-hijos.yml` y `scripts/deriva.sh` llegan con sus tickets (ADR 0005); acá no están
  todavía. `notify-children.yml` y `family.yml` sí: avisar a los hijos activos cuando cambia la
  plantilla es cosa de `scripts/notify-children.sh` (`--dry-run` lo prueba sin despachar).

## Cómo correr

- En un hijo: `./pa` genera; `./pa check` genera y verifica; `./pa sync` sube `template_ref` al
  último main de pj-template-arch, regenera y corre check (sin commit: revisá y commiteá);
  `./pa listo` = pull + generar + check. Atajos: `make sync`, `make listo`, `make check` y
  `make all` (clean + update-upstream + build + install, el target de todos los días).
- En esta plantilla: `bash scripts/check.sh` — arma un hijo de prueba de punta a punta (paquete.yml
  de ejemplo, PKGBUILD mínimo), genera y verifica bash -n, shellcheck -S warning, la consistencia
  PKGBUILD/.SRCINFO con `makepkg --printsrcinfo` (sin makepkg avisa y salta) y los rechazos
  negativos. Es lo mismo que corre [check.yml](.github/workflows/check.yml).
- Python: `scripts/py.sh` resuelve un python con PyYAML y jsonschema (arma el venv en `.pa/venv`
  si hace falta; nunca instala nada en el sistema).

## Ciclo update → build → publicar del hijo

El cron diario `25 6 * * *` de `update-upstream.yml` es el driver automático: `check_upstream.sh`
(resuelve el último tag estable vN.N de la `fuente` de paquete.yml) → `update_package.sh`
(pkgver/pkgrel/sha256) → build como builder → install-test (`pacman -U` + `pacman -Q`) →
artifact → commit/push. Solo si el cron encontró un cambio, `publicar.sh` agrega el paquete al
canal de paquete.yml en omarchy-personal-repo (gh-pages) con el toolkit de omarchy-pkgs
(`bin/publish-artifact`) y deja el canal firmado con GPG: firmas armor de `omarchy.db` y
`omarchy.files` y sus aliases `omarchy-personal.*` (pacman consume `[omarchy-personal]`, no
`[omarchy]`). Re-publicar una versión que el canal ya sirve es un skip verde. El
`workflow_dispatch` no publica por defecto: con `publish=true` publica, con `force=true` recompila y sube `pkgrel` aunque upstream no cambie, y `channel` elige un canal alternativo (p. ej. `testing`). Una fuente sin tags
ni releases (el caso de rf-arch mientras su repo no exista) termina el run con aviso en el
resumen y exit 0.

### Iteración manual sin esperar al cron

`workflow_dispatch` acepta `publish`, `force` y `channel` (opcionales; `publish` y `force` son
`false` por defecto, así que un dispatch normal nunca toca el canal):

```bash
# Compilar y probar sin publicar (deja el paquete como artifact del run)
gh workflow run update-upstream.yml -R robert-flo/<paquete>-arch

# Publicar al canal de paquete.yml aunque upstream no haya cambiado
gh workflow run update-upstream.yml -R robert-flo/<paquete>-arch \
  -f publish=true -f force=true

# Publicar a un canal de pruebas para iterar sin tocar stable
gh workflow run update-upstream.yml -R robert-flo/<paquete>-arch \
  -f publish=true -f channel=testing -f force=true
```

`force=true` ejecuta igual `update_package.sh`, que sube `pkgrel` cuando la versión de upstream no
cambió; sin eso `publish-artifact` considera la versión ya publicada y no hace nada. `channel` se
pasa como `CANAL` a `publicar.sh` y sobreescribe el de `paquete.yml`. La firma del canal se escribe
siempre en `$f.sig` (pacman no lee `$f.asc`).

El hijo exige 3 secretos de publicación, que Roberto carga a mano siguiendo el runbook
`pj-template/docs/runbook-secrets-empaquetado-arch.md` (ningún paso los prueba): `SSH_DEPLOY_KEY`
(deploy key con write sobre omarchy-personal-repo), `GPG_PRIVATE_KEY` y `GPG_PASSPHRASE` (llave
de firma del canal). Dos reglas del runbook que no se negocian: los secretos `*-arch` nunca
corren contra un repo `HR-*` y el PAT no se exporta (el push al canal va con la deploy key y
todo lo demás usa `github.token`).

## Vigilancia de la familia

`vigilar-hijos.yml` corre a diario (cron `41 13 * * *`, 07:41 en El Salvador), a mano y cuando
cambia `family.yml` en main. `scripts/vigilar-hijos.sh` (la lógica vive fuera del YAML) compara
los repos `-arch` de robert-flo con `family.yml`, revisa los 3 secretos del runbook en los hijos
activos y corre `scripts/deriva.sh`. Los estados:
- **sin registrar**: un repo `-arch` que no está en `family.yml` (problema). El arreglo es sumarlo
  a `family.yml` por PR o dejar de llamarlo hijo.
- **pendiente de migrar**: en `family.yml` con `activo: false` o con el repo ausente
  (informativo; no falla el run).
- **sin secretos**: hijo activo sin `SSH_DEPLOY_KEY`, `GPG_PRIVATE_KEY` o `GPG_PASSPHRASE`
  (problema; los valores los carga Roberto a mano siguiendo el runbook; el workflow no crea
  secretos ni toca settings del repo).
- **ok**: activo con los 3 secretos.

`make deriva` muestra el % de archivos idénticos por hijo frente a lo que la plantilla generaría
hoy (para un hijo sin migrar sintetiza `paquete.yml` desde su `PKGBUILD` y el `UPSTREAM_REPO` de
su `update-upstream.yml`). El run abre, actualiza o cierra el issue único «hijos sin registrar o
sin secret» (título exacto) con `github.token`; la lectura de repos y secretos va con
`PJ_TEMPLATE_TOKEN`, que Roberto carga a mano en la plantilla. Sin ese secreto el run falla con
un mensaje que lo nombra.

## Cómo cambiar el template

- `scripts/`, `plantillas/`, `schema/`, `template-paths.txt` o workflows: PR a este repo. Al
  mergear a `main`, `notify-children.yml` (T2) avisa a los hijos de `family.yml` y cada uno
  recibe su PR de sync con check.
- Antes de cada PR: `bash scripts/check.sh` limpio.

## Git

Identidad `Roberto Flores <25asab015@ujmd.edu.sv>`, `git pull --rebase --autostash` antes de
empujar, nunca `--force`, todo por PR con squash y `--match-head-commit`.
