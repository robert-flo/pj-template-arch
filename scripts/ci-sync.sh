#!/usr/bin/env bash
# Paso de sync de pj-sync.yml. Se corre desde la raíz del repo que llama (el hijo).
# Uso: ci-sync.sh <checkout-de-pj-template-arch>
# Modos:
#   dependencia (hay ./pa y template_ref en paquete.yml): sube template_ref al SHA del checkout de
#     la plantilla — el SHA del payload del dispatch, no un ls-remote nuevo: así el PR refleja el
#     aviso exacto y no una punta que main movió entre el aviso y el run. Actualiza ./pa, Makefile
#     y el caller, y regenera con ./pa check (PJ_TEMPLATE_DIR apunta al checkout: cero red).
#   molde (pj-template-arch mismo): corre el check de la plantilla.
# Escribe MENSAJE y TITULO en $GITHUB_ENV para el commit y el PR de ci-pr.sh.
set -euo pipefail
tpl="$(cd "$1" && pwd)"
env_out="${GITHUB_ENV:-/dev/null}"
sha="$(git -C "$tpl" rev-parse HEAD)"
if [ -x pa ] && grep -qE '^template_ref:' paquete.yml; then
  viejo="$(sed -nE 's/^template_ref:[[:space:]]*["'"'"']?([0-9a-f]{40}).*/\1/p' paquete.yml)"
  if [ "$viejo" != "$sha" ]; then
    sed -i -E "s/^(template_ref:[[:space:]]*[\"']?)[0-9a-f]{40}/\1$sha/" paquete.yml
  fi
  cp "$tpl/plantillas/hijo/pa" pa; chmod +x pa
  cp "$tpl/plantillas/hijo/Makefile" Makefile
  mkdir -p .github/workflows
  cp "$tpl/plantillas/hijo/pj-template.yml" .github/workflows/pj-template.yml
  PJ_TEMPLATE_DIR="$tpl" ./pa check
  echo "TITULO=pj-template-arch: template_ref → ${sha:0:12}" >> "$env_out"
  echo "MENSAJE=chore(pj-template-arch): template_ref ${viejo:0:12} → ${sha:0:12}" >> "$env_out"
elif [ "$tpl" = "$(pwd -P)" ]; then
  bash scripts/check.sh
  echo "TITULO=pj-template-arch: check de la plantilla" >> "$env_out"
  echo "MENSAJE=chore(pj-template-arch): check de la plantilla" >> "$env_out"
else
  echo "::error::ni modo dependencia (falta ./pa o template_ref en paquete.yml) ni molde: ¿corriste ci-sync.sh en la raíz del hijo?" >&2
  exit 1
fi
