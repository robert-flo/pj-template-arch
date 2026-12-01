# Atajos de la plantilla pj-template-arch. El Makefile de los hijos es otro:
# plantillas/hijo/Makefile (lo manda la plantilla; no lo edites en el hijo).
.DEFAULT_GOAL := help

.PHONY: help check deriva vigilar

help:
	@awk 'BEGIN {FS = ":.*## "} /^[a-z0-9-]+:.*## / {printf "  %-10s %s\n", $$1, $$2}' $(firstword $(MAKEFILE_LIST))

check: ## Corre el check completo de la plantilla (el mismo gate del CI)
	@bash scripts/check.sh

deriva: ## % de archivos identicos por hijo frente a lo que la plantilla generaria hoy
	@bash scripts/deriva.sh

vigilar: ## Clasifica la familia (sin registrar, sin secretos, deriva) y actualiza el issue unico
	@bash scripts/vigilar-hijos.sh
