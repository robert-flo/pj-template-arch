#!/usr/bin/env bash
# Verifica la plantilla de punta a punta. En pj-template-arch (bash scripts/check.sh): valida el
# YAML y los esquemas, arma un hijo de prueba en modo dependencia (paquete.yml de ejemplo y
# PKGBUILD mínimo), genera con scripts/generar.py y verifica bash -n, shellcheck -S warning y la
# consistencia PKGBUILD/.SRCINFO (makepkg --printsrcinfo; sin makepkg avisa y salta, sin fallar).
# Los rechazos negativos (falta template_ref, pkgname del molde, claves de más) viven en
# tests/test-rechazos.sh y deben fallar. En un hijo -arch: ./pa check (PJ_RAIZ = el hijo).
set -euo pipefail
T="$(cd "$(dirname "$0")/.." && pwd)"; R="$(cd "${PJ_RAIZ:-$T}" && pwd)"; export PJ_RAIZ="$R"
DEP=0; [ "$R" != "$T" ] && DEP=1
cd "$R"
PY="${PY:-$(bash "$T/scripts/py.sh")}"; export PY
fallas=0; ok(){ echo "ok   $*"; }; mal(){ echo "FALLA $*"; fallas=$((fallas+1)); }
gen(){ PJ_RAIZ="$R" "$PY" "$T/scripts/generar.py"; }
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT

# ---- Verificaciones de la plantilla (en los dos modos: el hijo también trae estos archivos) ----
"$PY" -m py_compile "$T/scripts/generar.py" && ok "generar.py compila" || mal "generar.py no compila"
for f in "$T"/scripts/*.sh "$T"/tests/*.sh "$T/plantillas/hijo/pa" "$T"/plantillas/hijo/scripts/*.sh; do
  bash -n "$f" || mal "sintaxis bash de $f"
done; ok "sintaxis bash de la plantilla"
shellcheck_out="$(shellcheck -S warning "$T"/scripts/*.sh "$T"/tests/*.sh "$T/plantillas/hijo/pa" "$T"/plantillas/hijo/scripts/*.sh 2>&1)" \
  && ok "shellcheck de la plantilla (warning)" || { echo "$shellcheck_out"; mal "shellcheck de la plantilla"; }
"$PY" - "$T" <<'PYEOF' || mal "YAML o JSON inválido en la plantilla"
import json, pathlib, sys, yaml
t = pathlib.Path(sys.argv[1])
for f in t.glob("plantillas/hijo/workflows/*.yml"):
    yaml.safe_load(f.read_text())
for f in t.glob("plantillas/hijo/*.yml"):
    yaml.safe_load(f.read_text())
json.loads((t / "schema/paquete.schema.json").read_text())
for f in t.glob(".github/workflows/*.yml"):
    yaml.safe_load(f.read_text())
PYEOF

# El contenedor del CI monta el workspace con el uid del runner host y corre como root: git
# se lo niega ("dubious ownership") y los tests pierden el SHA del checkout. El hijo también:
# ./pa check y pj-sync corren git dentro de su repo. Solo bajo root.
if [ "$(id -u)" = 0 ] && command -v git >/dev/null 2>&1; then
  git config --global --add safe.directory "$T"
  git config --global --add safe.directory "$R"
fi

source "$T/tests/lib.sh"

if [ "$DEP" = 1 ]; then
  # ---- Modo hijo: ./pa check corre acá ----
  gen >/dev/null || { mal "generar.py falló"; echo "check: $fallas fallas"; exit 1; }
  snap(){ find . -path ./.git -prune -o -path ./.pa -prune -o -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum; }
  a="$(snap)"; gen >/dev/null; b="$(snap)"
  [ "$a" = "$b" ] && ok "generar es idempotente en el hijo" || { mal "generar cambió archivos en la segunda corrida"; diff <(echo "$a") <(echo "$b") || true; }
  # Hijo dormido (rf-arch mientras su fuente no tiene tags): sin tests/ no hay nada que
  # verificar de tests y sin PKGBUILD no hay comparación con makepkg; aviso y sigo con lo
  # que sí existe (hallazgo de la migración, issue #15).
  if compgen -G 'tests/*.sh' >/dev/null; then
    for f in scripts/*.sh tests/*.sh; do bash -n "$f" || mal "sintaxis de $f"; done; ok "sintaxis bash del hijo"
    sc="$(shellcheck -S warning scripts/*.sh tests/*.sh 2>&1)" && ok "shellcheck del hijo (warning)" || { echo "$sc"; mal "shellcheck del hijo"; }
  else
    echo "aviso el hijo no tiene tests/ todavía (dormido): salto la sintaxis y el shellcheck de tests"
    for f in scripts/*.sh; do bash -n "$f" || mal "sintaxis de $f"; done; ok "sintaxis bash del hijo"
    sc="$(shellcheck -S warning scripts/*.sh 2>&1)" && ok "shellcheck del hijo (warning)" || { echo "$sc"; mal "shellcheck del hijo"; }
  fi
  if ! command -v makepkg >/dev/null 2>&1; then
    echo "aviso makepkg no está en el PATH: salto la comparación PKGBUILD/.SRCINFO"
  elif [[ ! -f PKGBUILD ]]; then
    echo "aviso el hijo no tiene PKGBUILD todavía (fuente sin tags): salto la comparación PKGBUILD/.SRCINFO"
  else
    makepkg_srcinfo "$R" > "$tmp/generated.SRCINFO" && diff -u .SRCINFO "$tmp/generated.SRCINFO" \
      && ok ".SRCINFO coincide con makepkg --printsrcinfo" || mal ".SRCINFO difiere de makepkg --printsrcinfo"
  fi
  # El hijo versiona lo suyo (los 6, más extras de paquete.yml y tests/) y también los generados:
  # el cron, el CI y el dispatch del hijo viven en esos archivos y GitHub solo corre lo
  # versionado (piloto T6, issue #14). La deriva de un generado editado a mano la corrige el PR
  # de sync, que regenera y muestra el diff; acá no se adivina.
  extras="$("$PY" -c 'import yaml;print("\n".join((yaml.safe_load(open("paquete.yml")) or {}).get("extras") or []))' 2>/dev/null || true)"
  permitidos=$'paquete.yml\nPKGBUILD\n.SRCINFO\nREADME.md\nAGENTS.md'
  [ -n "$extras" ] && permitidos+=$'\n'"$extras"
  generados="$(grep -vE '^[[:space:]]*(#|$)' "$T/template-paths.txt")"
  excl=()
  while IFS= read -r g; do [ -n "$g" ] && excl+=(":(exclude)$g"); done <<< "$generados"
  # El hijo de prueba no es repo git: sin matches, grep devolvería 1 y pipefail mataría el check.
  extra="$({ git ls-files -- . "${excl[@]}" 2>/dev/null || true; } | { grep -v '^tests/' || true; } | LC_ALL=C sort | LC_ALL=C comm -23 - <(printf '%s' "$permitidos" | LC_ALL=C sort))"
  [ -z "$extra" ] && ok "el hijo versiona solo sus archivos y los generados de la plantilla" || mal "archivos versionados que debería generar la plantilla: $(echo $extra)"
  if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    while IFS= read -r g; do
      [ -n "$g" ] || continue
      git ls-files --error-unmatch "$g" >/dev/null 2>&1 \
        || mal "$g es generado por la plantilla y debe estar versionado en el hijo"
    done <<< "$generados"
  fi
else
  # ---- Modo plantilla: hijo de prueba de punta a punta ----
  export TPL_ROOT="$T"
  h="$tmp/hijo"
  armar_hijo "$h" && ok "hijo de prueba genera" || mal "el hijo de prueba no genera"
  if [ -x "$h/pa" ] && [ -x "$h/scripts/check_upstream.sh" ]; then ok "los ejecutables del hijo quedan ejecutables"; else mal "permisos de ejecución perdidos en la generación"; fi
  for f in "$h"/scripts/*.sh "$h"/tests/*.sh; do bash -n "$f" || mal "sintaxis de $f"; done; ok "sintaxis bash del hijo de prueba"
  sc="$(shellcheck -S warning "$h"/scripts/*.sh "$h"/tests/*.sh 2>&1)" && ok "shellcheck del hijo de prueba (warning)" || { echo "$sc"; mal "shellcheck del hijo de prueba"; }
  if command -v makepkg >/dev/null 2>&1; then
    makepkg_srcinfo "$h" > "$tmp/generated.SRCINFO" && diff -u "$h/.SRCINFO" "$tmp/generated.SRCINFO" >/dev/null \
      && ok ".SRCINFO del hijo de prueba coincide con makepkg --printsrcinfo" || mal ".SRCINFO del hijo de prueba difiere"
  else
    echo "aviso makepkg no está en el PATH: salto la comparación PKGBUILD/.SRCINFO"
  fi
  if grep -rqn '{{pkgname}}\|{{fuente}}\|{{canal}}' "$h"; then mal "quedan marcadores sin reemplazar en el hijo de prueba"; else ok "sin marcadores sin reemplazar"; fi
fi

# ---- Las pruebas de comportamiento (positivas y rechazos negativos) ----
bash "$T/tests/test-generar.sh" || fallas=$((fallas+1))
bash "$T/tests/test-rechazos.sh" || fallas=$((fallas+1))
bash "$T/tests/test-update-local.sh" || fallas=$((fallas+1))
bash "$T/tests/test-publicar.sh" || fallas=$((fallas+1))
bash "$T/tests/test-makedepends.sh" || fallas=$((fallas+1))
bash "$T/tests/test-deriva.sh" || fallas=$((fallas+1))
bash "$T/tests/test-vigilar.sh" || fallas=$((fallas+1))
bash "$T/tests/test-check-ci.sh" || fallas=$((fallas+1))
# test-pa y test-sync corren ./pa check, que volvería a llamar a check.sh: PA_TEST=1 rompe la recursión.
# test-hijo-git llama a check.sh directo por la misma razón.
[ "${PA_TEST:-0}" = 1 ] || bash "$T/tests/test-pa.sh" || fallas=$((fallas+1))
[ "${PA_TEST:-0}" = 1 ] || bash "$T/tests/test-sync.sh" || fallas=$((fallas+1))
[ "${PA_TEST:-0}" = 1 ] || bash "$T/tests/test-hijo-git.sh" || fallas=$((fallas+1))

[ "$fallas" -eq 0 ] && echo "check: todo bien" || { echo "check: $fallas fallas"; exit 1; }
