#!/usr/bin/env bash
# El hijo real versiona también los generados (piloto T6, issue #14): el cron, el CI y el
# dispatch del hijo viven en esos archivos y GitHub solo corre lo versionado. El check en modo
# hijo debe aceptar los generados versionados, exigir que lo estén en un repo git real y seguir
# rechazando cualquier archivo versionado fuera de los 6 + extras + tests/ + generados.
set -uo pipefail
T="$(cd "$(dirname "$0")/.." && pwd)"
export TPL_ROOT="$T"
PY="$(bash "$T/scripts/py.sh")"
source "$T/tests/lib.sh"
fallas=0; ok(){ echo "ok   $*"; }; mal(){ echo "FALLA $*"; fallas=$((fallas+1)); }
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
# Git global de mentira para todo el test (el contenedor corre como root y el hijo queda en un
# tmp del uid equivocado: sin esto git se lo niega antes de que check.sh lo marque).
export GIT_CONFIG_GLOBAL="$tmp/gitconfig"
git config --global --add safe.directory '*'
git config --global user.name "Roberto Flores"
git config --global user.email "25asab015@ujmd.edu.sv"
h="$tmp/hijo"

dep(){ (cd "$h" && PA_TEST=1 PJ_RAIZ="$h" PY="$PY" bash "$T/scripts/check.sh" 2>&1); }

armar_hijo "$h" >/dev/null || mal "no pude armar el hijo de prueba"

# Repo git real con todo versionado (los 6 + generados): el check pasa.
git -C "$h" init -q -b main
git -C "$h" add -A && git -C "$h" commit -qm hijo
out="$(dep)" && ok "el hijo git con los generados versionados pasa el check" \
  || mal "el hijo git con los generados versionados falló: $out"

# Un generado sin versionar en un repo git real: el check lo exige.
git -C "$h" rm -q Makefile && git -C "$h" commit -qm "sin Makefile"
out="$(dep)" && mal "el check aceptó un generado sin versionar" \
  || echo "$out" | grep -q "Makefile es generado por la plantilla y debe estar versionado" \
    && ok "el check exige versionar los generados" || mal "el check no dijo qué generado falta: $out"

# check_upstream.sh exige jq (require_command) y el ci del hijo corre tests/*.sh, que lo
# invocan: el paso de instalación del ci.yml generado lo trae (hallazgo de la migración
# del issue #15; el update-upstream.yml del hijo ya lo instalaba).
grep -q 'pacman -Syu --noconfirm --needed git shellcheck jq' "$T/plantillas/hijo/workflows/ci.yml" \
  && ok "el ci.yml del hijo instala jq para los tests que corren check_upstream.sh" \
  || mal "el ci.yml del hijo no instala jq"

# Las fuentes privadas de un hijo (ravn-home-common) dan 404 anónimo en el archive del tag
# y el github.token no cruza repos: el check usa el PAT del runbook con fallback y el curl
# del check_upstream lleva el token cuando existe (hallazgo de la migración, issue #15).
grep -q 'GH_TOKEN: ${{ secrets.PJ_TEMPLATE_TOKEN || github.token }}' "$T/plantillas/hijo/workflows/update-upstream.yml" \
  && ok "el check del hijo usa el PAT del runbook con fallback al github.token" \
  || mal "el check del hijo no tiene el fallback de GH_TOKEN"
grep -q 'Authorization: Bearer ${GH_TOKEN}' "$T/plantillas/hijo/scripts/check_upstream.sh" \
  && ok "el curl del check lleva el token cuando existe" \
  || mal "el curl del check no usa el token"

# Un archivo suelto versionado: el check lo rechaza como siempre.
git -C "$h" checkout -q HEAD -- . 2>/dev/null; echo notas > "$h/notas.md"
git -C "$h" add notas.md && git -C "$h" commit -qm suelto
out="$(dep)" && mal "el check aceptó un archivo suelto versionado" \
  || echo "$out" | grep -q "archivos versionados que debería generar la plantilla" \
    && ok "el check rechaza archivos sueltos versionados" || mal "el check no marcó el suelto: $out"

[ "$fallas" -eq 0 ] && echo "test-hijo-git: todo bien" || { echo "test-hijo-git: $fallas fallas"; exit 1; }
