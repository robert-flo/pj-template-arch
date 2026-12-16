#!/usr/bin/env bash
# Vigila la familia -arch de robert-flo (issue #13, ADR 0007): compara los repos -arch
# existentes con family.yml, revisa PJ_TEMPLATE_TOKEN (los hijos ya no requieren SSH/GPG;
# omarchy-personal-repo es el único publicador) en los hijos activos y corre scripts/deriva.sh.
# Estados: sin registrar (repo -arch que no está en family.yml), pendiente de migrar (en
# family.yml con activo false o con el repo ausente; informativo, no falla el run), sin
# secretos (activo al que le falta PJ_TEMPLATE_TOKEN), ok. Escribe el resumen en
# $GITHUB_STEP_SUMMARY y abre, actualiza o cierra el issue único «hijos sin registrar o sin
# secret» (título exacto) con $ISSUES_TOKEN si está, si no con el mismo token de la API.
# No crea secretos ni toca settings del repo: los valores los carga Roberto a mano
# (runbook pj-template/docs/runbook-secrets-empaquetado-arch.md).
# Uso: bash scripts/vigilar-hijos.sh   (en el repo, GITHUB_REPOSITORY lo pone el workflow)
set -euo pipefail
T="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FAMILY_YML="${FAMILY_YML:-$T/family.yml}"
TITULO="hijos sin registrar o sin secret"
SECRETS_REQUERIDOS=(PJ_TEMPLATE_TOKEN)

api() { gh api "$@"; }   # el test la ejercita con un gh de mentira

API_TOKEN="${PJ_TEMPLATE_TOKEN:-${GH_TOKEN:-}}"
if [ -z "$API_TOKEN" ]; then
  echo "error: falta PJ_TEMPLATE_TOKEN: sin él no puedo listar los repos ni leer los secretos (cargalo siguiendo AGENTS.md)" >&2
  exit 1
fi
export GH_TOKEN="$API_TOKEN"
PY="${PY:-$(bash "$T/scripts/py.sh")}"
[ -f "$FAMILY_YML" ] || { echo "error: no encuentro $FAMILY_YML" >&2; exit 1; }

familia="$("$PY" - "$FAMILY_YML" <<'PYEOF'
import sys, yaml
data = yaml.safe_load(open(sys.argv[1]))
hijos = data.get("hijos") or []
assert hijos, "family.yml sin hijos"
pares = []
for h in hijos:
    assert isinstance(h, dict), f"{h} no es un mapa"
    r = h.get("repo")
    assert r, f"{h} sin repo"
    assert isinstance(h.get("activo"), bool), f"{r} sin activo booleano"
    assert str(r).startswith("robert-flo/"), f"{r} sin dueño"
    pares.append((r, h["activo"]))
assert len(pares) == len(set(p[0] for p in pares)), "hijos duplicados"
for r, a in pares:
    print("%s\t%s" % (r, "true" if a else "false"))
PYEOF
)"

w="$(mktemp -d)"; trap 'rm -rf "$w"' EXIT
oks=""; problemas=""; pendientes=""

while IFS=$'\t' read -r repo activo; do
  [ -n "$repo" ] || continue
  if [ "$activo" != "true" ]; then
    pendientes+="- \`$repo\` pendiente de migrar (activo: false)"$'\n'
    continue
  fi
  if ! api "repos/$repo" --jq .full_name >/dev/null 2>&1; then
    pendientes+="- \`$repo\` pendiente de migrar (el repo no existe todavía)"$'\n'
    continue
  fi
  if ! nombres="$(api "repos/$repo/actions/secrets" --jq '.secrets[].name' 2>/dev/null)"; then
    problemas+="- [ ] \`$repo\`: no pude leer los secretos (¿el token tiene permiso sobre el repo?)"$'\n'
    continue
  fi
  faltan=()
  for s in "${SECRETS_REQUERIDOS[@]}"; do
    grep -qx "$s" <<<"$nombres" || faltan+=("$s")
  done
  if [ "${#faltan[@]}" -gt 0 ]; then
    problemas+="- [ ] \`$repo\` sin secretos: faltan ${faltan[*]}"$'\n'
  else
    oks+="- \`$repo\` ok (PJ_TEMPLATE_TOKEN)"$'\n'
  fi
done <<<"$familia"

solo_repos="$(printf '%s\n' "$familia" | cut -f1)"
mapfile -t arch_repos < <(api "/user/repos?per_page=100&affiliation=owner" --paginate --jq '.[].name' 2>/dev/null \
  | grep -- '-arch$' | grep -vx pj-template-arch || true)
for r in "${arch_repos[@]}"; do
  grep -qx "robert-flo/$r" <<<"$solo_repos" \
    || problemas+="- [ ] \`robert-flo/$r\` es un repo -arch que no está en family.yml"$'\n'
done

deriva_md="$w/deriva.md"
DERIVA_MD="$deriva_md" bash "$T/scripts/deriva.sh" >/dev/null
deriva_n="$(grep -oE 'Hijos con deriva: [0-9]+' "$deriva_md" | grep -oE '[0-9]+' || echo 0)"

resumen="$w/resumen.md"
{
  echo "## Familia -arch de robert-flo"
  echo
  echo "### Ok"
  echo "${oks:-ninguno}"
  echo "### Problemas"
  echo "${problemas:-ninguno}"
  echo "### Pendientes de migrar (informativo)"
  echo "${pendientes:-ninguno}"
  echo
  cat "$deriva_md"
} > "$resumen"
cat "$resumen"
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then cat "$resumen" >> "$GITHUB_STEP_SUMMARY"; fi

if [ -z "${GITHUB_REPOSITORY:-}" ]; then
  echo "(sin GITHUB_REPOSITORY: no toco el issue único)"
  exit 0
fi

export GH_TOKEN="${ISSUES_TOKEN:-$API_TOKEN}"
n="$(gh issue list -R "$GITHUB_REPOSITORY" --state open --limit 200 --json number,title 2>/dev/null \
  | VIGILAR_TITULO="$TITULO" "$PY" -c 'import sys, json, os
try:
    data = json.load(sys.stdin)
except Exception:
    data = []
print("".join(str(i["number"]) for i in data if i.get("title") == os.environ["VIGILAR_TITULO"]))' || true)"

abrir=0
if [ -n "$problemas" ] || [ -n "$pendientes" ] || [ "${deriva_n:-0}" -gt 0 ]; then abrir=1; fi
cuerpo="$w/issue.md"
{
  printf 'Detectado por vigilar-hijos (%s).\n\n' "$(date -u +%F)"
  echo "### Problemas"
  echo "${problemas:-ninguno}"
  echo
  echo "### Pendientes de migrar (informativo)"
  echo "${pendientes:-ninguno}"
  echo
  cat "$deriva_md"
} > "$cuerpo"

if [ "$abrir" = 1 ]; then
  if [ -n "$n" ]; then
    gh issue edit "$n" -R "$GITHUB_REPOSITORY" --body-file "$cuerpo" >/dev/null
    echo "issue #$n actualizado: $TITULO"
  else
    gh issue create -R "$GITHUB_REPOSITORY" --title "$TITULO" --body-file "$cuerpo" >/dev/null
    echo "issue creado: $TITULO"
  fi
elif [ -n "$n" ]; then
  gh issue close "$n" -R "$GITHUB_REPOSITORY" --comment "Todos los hijos registrados, con secretos y sin deriva." >/dev/null
  echo "issue #$n cerrado: todo en orden"
fi
