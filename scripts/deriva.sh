#!/usr/bin/env bash
# Deriva de los hijos -arch frente a lo que la plantilla generaría hoy (issue #13).
# Para cada hijo (args, o family.yml): lo clona, arma "lo que la plantilla daría hoy" con
# generar.py y lo compara con lo que el hijo tiene versionado, sobre la lista expandida de
# template-paths.txt (.pa/generados.txt). Hijo registrado: genera con su paquete.yml tal cual.
# Hijo sin migrar: sintetiza paquete.yml (pkgname del PKGBUILD, fuente del UPSTREAM_REPO de su
# update-upstream.yml, template_ref = HEAD de la plantilla). Un hijo que no clona ni regenera
# cuenta como deriva. Salida: tabla markdown (y en $DERIVA_MD si está); termina 0 aunque haya
# deriva; escribe DERIVA=<hijos con deriva> en $GITHUB_ENV si está. Uso: scripts/deriva.sh [hijo…]
set -euo pipefail
T="$(cd "$(dirname "$0")/.." && pwd)"
PY="${PY:-$(bash "$T/scripts/py.sh")}"; export PY
FAMILY_YML="${FAMILY_YML:-$T/family.yml}"
tpl_sha="$(git -C "$T" rev-parse HEAD)"

if [ $# -gt 0 ]; then
  HIJOS=("$@")
else
  hijos_out="$("$PY" -c '
import sys, yaml
data = yaml.safe_load(open(sys.argv[1]))
hijos = data.get("hijos") or []
assert hijos, "family.yml sin hijos"
repos = []
for h in hijos:
    assert isinstance(h, dict) and h.get("repo"), f"{h} sin repo"
    repos.append(h["repo"])
assert len(repos) == len(set(repos)), "hijos duplicados"
for r in repos:
    print(r)
' "$FAMILY_YML")"
  mapfile -t HIJOS <<<"$hijos_out"
fi

w="$(mktemp -d)"; trap 'rm -rf "$w"' EXIT
informe="$w/informe.md"; detalle="$w/detalle.md"; : > "$detalle"
{ echo "## Deriva frente a pj-template-arch@${tpl_sha:0:12}"; echo
  echo "| Hijo | Idénticos | Distintos | Faltan |"; echo "| --- | --- | --- | --- |"; } > "$informe"
con_deriva=0

for h in "${HIJOS[@]}"; do
  d="$w/${h//\//_}"; mkdir -p "$d"
  if ! gh repo clone "$h" "$d/hijo" -- -q 2>"$d/err"; then
    printf '| `%s` | ? | | | |\n' "$h" >> "$informe"
    { echo "### $h"; echo '```'; tail -n 3 "$d/err"; echo '```'; } >> "$detalle"
    con_deriva=$((con_deriva + 1)); continue
  fi
  cp -a "$d/hijo" "$d/nuevo"
  if [ -f "$d/hijo/paquete.yml" ] && grep -q '^template_ref:' "$d/hijo/paquete.yml"; then
    : # registrado: genera con su paquete.yml tal cual
  else
    # sed sale 2 cuando el archivo no existe: sin || true mataria el script en seco con set -e
    pkgname="$(sed -n 's/^pkgname *= *//p' "$d/hijo/PKGBUILD" 2>/dev/null | head -n 1 | tr -d "\"'" || true)"
    fuente="$(sed -nE 's/^ +UPSTREAM_REPO: "?([^"]*)"?$/\1/p' "$d/hijo/.github/workflows/update-upstream.yml" 2>/dev/null | head -n 1 || true)"
    if [ -z "$pkgname" ] || [ -z "$fuente" ]; then
      printf '| `%s` | ? | | | |\n' "$h" >> "$informe"
      { echo "### $h"; echo '```'; echo "sin paquete.yml y no pude sintetizarlo (pkgname=${pkgname:-<vacio>}, fuente=${fuente:-<vacia>})"; echo '```'; } >> "$detalle"
      con_deriva=$((con_deriva + 1)); continue
    fi
    printf 'pkgname: "%s"\nfuente: "%s"\ncanal: "stable"\ntemplate_ref: "%s"\n' "$pkgname" "$fuente" "$tpl_sha" > "$d/nuevo/paquete.yml"
  fi
  if ! PJ_TEMPLATE_DIR="$T" PJ_RAIZ="$d/nuevo" "$PY" "$T/scripts/generar.py" >/dev/null 2>"$d/err"; then
    printf '| `%s` | ? | | | |\n' "$h" >> "$informe"
    { echo "### $h"; echo '```'; tail -n 3 "$d/err"; echo '```'; } >> "$detalle"
    con_deriva=$((con_deriva + 1)); continue
  fi
  total=0; igual=0; dif=(); faltan=()
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    total=$((total + 1))
    if [ -f "$d/hijo/$f" ]; then
      if cmp -s "$d/hijo/$f" "$d/nuevo/$f"; then igual=$((igual + 1)); else dif+=("$f"); fi
    else
      faltan+=("$f")
    fi
  done < "$d/nuevo/.pa/generados.txt"
  if [ "$total" -eq 0 ]; then pct=100; else pct=$(( 100 * igual / total )); fi
  printf '| `%s` | %d/%d (%d %%) | %d | %d |\n' "$h" "$igual" "$total" "$pct" "${#dif[@]}" "${#faltan[@]}" >> "$informe"
  if [ "$pct" -lt 100 ]; then
    con_deriva=$((con_deriva + 1))
    { echo "### $h ($pct % idéntico)"; echo '```'
      for f in "${dif[@]}"; do printf '~ %s\n' "$f"; done
      for f in "${faltan[@]}"; do printf 'falta %s\n' "$f"; done
      echo '```'; } >> "$detalle"
  fi
done

{ echo; echo "Hijos con deriva: $con_deriva de ${#HIJOS[@]}."; echo; cat "$detalle"
  echo; echo "Leyenda: ~ distinto · falta solo en el hijo de hoy (la plantilla lo generaría)."; } >> "$informe"
cat "$informe"
[ -n "${DERIVA_MD:-}" ] && cp "$informe" "$DERIVA_MD"
[ -n "${GITHUB_ENV:-}" ] && echo "DERIVA=$con_deriva" >> "$GITHUB_ENV"
exit 0
