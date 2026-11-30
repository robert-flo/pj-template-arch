# ADR 0003: La configuración del hijo vive en paquete.yml

Estado: aceptada (grill de Luis, 2026-11-30): mismo patrón que pj-template, un solo archivo de datos validado por esquema

## Contexto

El hijo necesita declarar qué paquete es y de dónde viene. Variables sueltas en el Makefile obligan a editar lo generado, y la siguiente regeneración pisa esos cambios. pj-template lo resuelve con un archivo de datos único que llenás a mano y valida un esquema (`proyecto.yml`).

## Decisión

Un solo `paquete.yml` por hijo, validado por `schema/paquete.schema.json`:

- `pkgname` — nombre del paquete Arch (en los hijos actuales, el nombre del repo fuente; p. ej. `ravn-webapps`).
- `fuente` — `owner/repo` del repo que publica los tags (p. ej. `robert-flo/ravn-webapps`; para rf-arch, `robert-flo/rf` aunque todavía no exista).
- `canal` — canal de publicación; default `stable`.
- `template_ref` — SHA completo de pj-template-arch; lo sube el PR de sync.
- `extras` — opcional: archivos propios versionados que `./pa` no genera ni toca.

`generar` falla si quedan datos del molde o falta `template_ref`. El Makefile y los scripts no llevan valores del hijo: la regeneración siempre reproduce lo generado byte a byte.

## Consecuencias

- Actualizar el paquete o su fuente es editar paquete.yml, no tocar archivos generados.
- El esquema da errores claros en `check` y en CI, igual que proyecto.schema.json.
