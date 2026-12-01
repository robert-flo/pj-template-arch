#!/usr/bin/env bash
# Comportamiento de la generación (scripts/generar.py) sobre el hijo de prueba:
# escribe exactamente las rutas de template-paths.txt con pkgname/fuente sustituidos, no deja
# marcadores, es idempotente, llena .pa/generados.txt y no toca lo del hijo.
set -euo pipefail
T="$(cd "$(dirname "$0")/.." && pwd)"
TPL_ROOT="$T"
PY="${PY:-$(bash "$T/scripts/py.sh")}"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
h="$tmp/hijo"
fallas=0; ok(){ echo "ok   $*"; }; mal(){ echo "FALLA $*"; fallas=$((fallas+1)); }
export TPL_ROOT PY
source "$T/tests/lib.sh"
armar_hijo "$h" || { echo "FALLA el hijo de prueba no genera"; exit 1; }

# 1. El hijo de prueba queda con TODO lo que template-paths.txt manda (los directorios expandidos
#    a sus archivos) y nada de más: todo hallazgo de un run real va a esta lista antes del PR.
esperadas=$'.github/workflows/ci.yml\n.github/workflows/pj-template.yml\n.github/workflows/update-upstream.yml\n.gitignore\nMakefile\npa\nscripts/check_upstream.sh\nscripts/publicar.sh\nscripts/update-local.sh\nscripts/update_package.sh'
dadas="$(cat "$h/.pa/generados.txt" | LC_ALL=C sort)"
[ "$esperadas" = "$dadas" ] && ok "generados.txt lista exactamente lo que template-paths.txt manda" || mal "generados.txt difiere de template-paths.txt expandido: $(diff <(echo "$esperadas") <(echo "$dadas"))"
while IFS= read -r e; do
  [ -z "$e" ] && continue
  if [ -d "$h/$e" ]; then
    [ -n "$(ls "$h/$e")" ] || mal "template-paths.txt manda el directorio $e y el hijo lo tiene vacío"
  else
    [ -e "$h/$e" ] || mal "falta $e en el hijo de prueba"
  fi
done <<EOF2
$(grep -v '^#' "$T/template-paths.txt" | grep -v '^$')
EOF2
[ -x "$h/pa" ] && ok "pa queda ejecutable" || mal "pa no es ejecutable"
[ -x "$h/scripts/update-local.sh" ] && ok "los scripts quedan ejecutables" || mal "los scripts no son ejecutables"

# 2. La sustitución: la fuente y el pkgname llegan a update-upstream.yml y nada más lleva valores.
grep -q 'UPSTREAM_REPO: "robert-flo/demo"' "$h/.github/workflows/update-upstream.yml" && ok "fuente sustituida en update-upstream.yml" || mal "fuente sin sustituir en update-upstream.yml"
grep -q 'name: "demo-' "$h/.github/workflows/update-upstream.yml" && ok "pkgname sustituido en el artifact" || mal "pkgname sin sustituir en el artifact"
grep -rqn '{{pkgname}}\|{{fuente}}\|{{canal}}' "$h" 2>/dev/null && mal "quedan marcadores sin reemplazar" || ok "sin marcadores sin reemplazar"
if cmp -s "$T/plantillas/hijo/Makefile" "$h/Makefile" && cmp -s "$T/plantillas/hijo/scripts/check_upstream.sh" "$h/scripts/check_upstream.sh"; then
  ok "Makefile y scripts quedan byte a byte (sin valores del hijo, ADR 0003)"
else
  mal "Makefile o scripts difieren de plantillas/hijo"
fi
grep -q '/\.pa/' "$h/.gitignore" && ok ".gitignore generado ignora /.pa/" || mal ".gitignore no ignora /.pa/"

# 3. Idempotencia: la segunda corrida no cambia nada.
snap(){ find "$h" -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum | sed "s|$h||"; }
a="$(snap)"; PJ_RAIZ="$h" "$PY" "$T/scripts/generar.py" > "$tmp/segunda.txt"; b="$(snap)"
[ "$a" = "$b" ] && ok "generar es idempotente" || { mal "generar cambió archivos en la segunda corrida"; diff <(echo "$a") <(echo "$b") | head -5; }
[ -s "$tmp/segunda.txt" ] && mal "la segunda corrida reescribió: $(cat "$tmp/segunda.txt")" || ok "la segunda corrida no reescribe nada"

# 4. Los datos del hijo (paquete.yml, PKGBUILD, tests/) siguen ahí intactos.
cmp -s "$tmp/hijo/PKGBUILD" "$h/PKGBUILD" && ok "PKGBUILD del hijo intacto" || mal "generar tocó PKGBUILD"
[ -x "$h/tests/test-demo.sh" ] && ok "tests/ del hijo intacto" || mal "generar tocó tests/"

[ "$fallas" -eq 0 ] && echo "test-generar: todo bien" || { echo "test-generar: $fallas fallas"; exit 1; }
