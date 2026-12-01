# ADR 0004: Nombres heredados de pj-template y el script ./pa

Estado: aceptada (grill de Luis, 2026-11-30)

## Decisión

La familia arch conserva los nombres de pj-template para que el conocimiento y el molde se copien sin traducción: `family.yml` (listado de hijos), `plantillas/hijo/`, `template-paths.txt`, `make nuevo-hijo P=<paquete>` (crea `robert-flo/<paquete>-arch`; **pendiente de implementar** — el Makefile de la plantilla todavía no lo trae), caller del hijo `.github/workflows/pj-template.yml`, workflow reutilizable `pj-sync.yml`, secreto `PJ_TEMPLATE_TOKEN` (PAT nuevo, con acceso a pj-template-arch y a sus hijos).

El script del hijo se llama **`./pa`** (paquete), no `./pj`. El hábito diario de Luis no pasa por él: en el hijo se usa `make sync` (actualiza template_ref y regenera) y `make listo` (pull + template + generar + check), que el Makefile generado trae de primera. `./pa` queda para los pasos finos y para el primer arranque tras clonar.

## Consecuencias

- Los scripts de sync, deriva y vigilar se copian casi idénticos; un solo hábito sirve en las dos familias.
- Costo: `./pa` dentro de un repo `-arch` no abre un trío, solo empaqueta. README y AGENTS.md del hijo lo aclaran en la primera línea.
