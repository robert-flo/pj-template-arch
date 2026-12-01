#!/usr/bin/env bash
# Avisa a los hijos activos de family.yml que la plantilla cambió: repository_dispatch
# (event pj-template-sync, payload template_ref y rama) a cada hijo activo; el caller
# pj-template.yml del hijo corre pj-sync y abre el PR de sync allá.
# La lógica vive acá, fuera del YAML, para poder probarla:
#   --dry-run lista qué despacharía y sale 0, sin tocar nada.
#   Un hijo dormido (activo: false) va al resumen y no se despacha; un despacho que falla
#   (repo inexistente, sin permiso) avisa y sigue: el run no se tumba por un hijo.
# Uso: notify-children.sh [--dry-run] [sha] [rama]
#   sha: default GITHUB_SHA o HEAD del repo; rama: default main.
set -euo pipefail
raiz="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
dry=0; pos=()
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) dry=1 ;;
    *) pos+=("$1") ;;
  esac
  shift
done
sha="${pos[0]:-${GITHUB_SHA:-}}"
rama="${pos[1]:-main}"
if [ -z "$sha" ]; then sha="$(git -C "$raiz" rev-parse HEAD 2>/dev/null || echo main)"; fi
fam="${FAMILY_YML:-$raiz/family.yml}"
[ -f "$fam" ] || { echo "::error::no encuentro $fam" >&2; exit 1; }
PY="${PY:-$(bash "$raiz/scripts/py.sh")}"
lineas="$(FAMILY_YML="$fam" "$PY" -c '
import os, sys, yaml
try:
    data = yaml.safe_load(open(os.environ["FAMILY_YML"]))
except Exception as e:
    sys.exit(f"family.yml no parsea: {e}")
for h in (data.get("hijos") or []):
    if isinstance(h, str):
        print("%s\ttrue" % h)
        continue
    repo = h.get("repo") or ""
    if not repo:
        sys.exit("family.yml: un hijo no tiene repo")
    print("%s\t%s" % (repo, "true" if h.get("activo", True) else "false"))
')"
aviso() { echo "$*"; if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then echo "$*" >> "$GITHUB_STEP_SUMMARY"; fi; }
total=0; activos=0; dormidos=0; fallos=0
while IFS=$'\t' read -r repo flag; do
  [ -n "$repo" ] || continue
  total=$((total + 1))
  if [ "$flag" != "true" ]; then
    dormidos=$((dormidos + 1))
    aviso "- $repo: dormido (activo: false), no se despacha"
    continue
  fi
  activos=$((activos + 1))
  if [ "$dry" = 1 ]; then
    aviso "- $repo: despacharía pj-template-sync (template_ref=$sha, rama=$rama)"
    continue
  fi
  if gh api "repos/$repo/dispatches" \
       -f event_type=pj-template-sync \
       -f "client_payload[template_ref]=$sha" \
       -f "client_payload[rama]=$rama" >/dev/null 2>&1; then
    aviso "- $repo: despachado"
  else
    fallos=$((fallos + 1))
    echo "::warning::no pude despachar a $repo (¿existe el repo? ¿el token tiene Contents: read/write?)"
    aviso "- $repo: NO despachado (falló el api; revisá el log de arriba)"
  fi
done <<EOF2
$lineas
EOF2
aviso "Resumen: $total hijos, $activos activos, $dormidos dormidos, $fallos con falla."
exit 0
