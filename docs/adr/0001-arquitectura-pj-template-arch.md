# ADR 0001: Arquitectura de pj-template-arch

Estado: aceptada (grill y revisión de Luis, 2026-11-30)

## Contexto

Nueve repos `*-arch` empaquetan herramientas propias para el canal `[omarchy-personal]` y cada uno improvisó su forma: ravn-webapps-arch es flat con Makefile y cron diario; pj-domina-rf-git-setup-arch es un command center con `make/`; ravn-sessionizer-arch versiona por último commit con el truco SKIP/-bin; otros son minimal o no tienen Makefile. Empaquetar algo nuevo cuesta re-descubrir cómo funciona cada repo, y un cambio del pipeline no baja a los demás. pj-template ya resolvió este mismo problema para los tríos con modo dependencia: una plantilla, hijos que versionan pocos archivos, actualizaciones de una línea.

## Decisión

pj-template-arch es una **plantilla independiente** para la familia `*-arch`: no es hija de pj-template y pj-template no se toca. Copia su cadena de distribución y la adapta a empaquetado Arch.

**Modo dependencia.** El hijo versiona solo su configuración y su paquete: `paquete.yml`, `PKGBUILD`, `.SRCINFO`, `tests/`, `README.md`, `AGENTS.md`. La plantilla genera con `./pa`: `Makefile` flat (modelo ravn-webapps-arch: `all` = clean + update-upstream + build + install), `scripts/` (`check_upstream.sh`, `update_package.sh`, `update-local.sh`), `.github/workflows/update-upstream.yml`, `.github/workflows/ci.yml` y el caller de sync. `paquete.yml` lleva `template_ref` (SHA de pj-template-arch) y los datos que parametrizan la generación: nombre del paquete y repo fuente. Actualizar la plantilla en un hijo es subir una línea; el uso diario en el hijo es `make sync` y `make listo`.

**Cadena de distribución** (idéntica a la de pj-template, nombres incluidos): push a main de pj-template-arch con cambios de paths del template → `notify-children.yml` dispara `repository_dispatch` en cada hijo de `family.yml` → el caller del hijo corre `pj-sync.yml` (reutilizable) → sube `template_ref` al SHA nuevo, regenera y abre un PR con check.

**Publicación.** Todos los hijos publican al canal `stable` de `robert-flo/omarchy-personal-repo` (rama gh-pages, firma GPG). La publicación vive dentro del mismo run del cron diario (`update-upstream.yml`), gated a que `changed=true`: el run que detecta el tag nuevo compila y publica. No hay paso opcional ni `repository_dispatch` desde los repos fuente.

**Versionado único.** Tags estables `vN.N` de la fuente, como ravn-webapps. El enfoque de ravn-sessionizer-arch (pkgver por último commit, truco SKIP/-bin) muere y su PKGBUILD se retrabaja a tags.

**Hijo dormido.** rf-arch entra como hijo igual que los demás aunque su repo fuente (`robert-flo/rf`) todavía no existe: el cron detecta una fuente sin tags ni releases, avisa con un mensaje claro en el resumen del run y termina 0, sin fallar. El hijo queda listo y despierta solo cuando la fuente tenga su primer tag.

**Legacy.** El contenido actual de cada `-arch` va a una rama `legacy` de solo lectura; después cada hijo se estandariza a la plantilla. Es tarea posterior (ticket T-6), no de la construcción.

## Consecuencias

- Un cambio del pipeline se hace una vez en pj-template-arch y baja a los 9 hijos por PR de sync con check.
- Cada hijo queda en ~6 archivos versionados; el diff de un PR del hijo es solo lo que escribió Roberto.
- La divergencia actual (formas, versionado, publicación) se elimina por migración, no por excepciones en la plantilla.
- La decisión de T6 (generados versionados en el hijo; el check exige cero deriva) está en [ADR-0006](0006-generados-versionados-decision-de-t6.md) y supersede parcialmente la línea de «~6 archivos versionados» de arriba.
