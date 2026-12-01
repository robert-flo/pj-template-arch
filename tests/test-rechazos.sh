#!/usr/bin/env bash
# Los rechazos negativos de scripts/generar.py: cada caso DEBE fallar, como el check.sh de
# pj-template. Sin template_ref, template_ref mal formado, pkgname del molde (los dos nombres
# reservados), clave de más, fuente mal formada, pkgname no Arch, canal vacío, YAML roto,
# paquete.yml ausente y marcador desconocido {{FOO}} en una plantilla (issue #17).
set -euo pipefail
T="$(cd "$(dirname "$0")/.." && pwd)"
TPL_ROOT="$T"
PY="${PY:-$(bash "$T/scripts/py.sh")}"
export TPL_ROOT PY
source "$T/tests/lib.sh"
fallas=0; ok(){ echo "ok   $*"; }; mal(){ echo "FALLA $*"; fallas=$((fallas+1)); }
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
h="$tmp/hijo"
armar_hijo "$h" || { echo "FALLA el hijo base no arma"; exit 1; }
base="$tmp/paquete.base.yml"; cp "$h/paquete.yml" "$base"
rechaza(){ # $1 descripción, $2 comando que rompe paquete.yml del hijo de prueba
  cp "$base" "$h/paquete.yml"
  eval "$2"
  if PJ_RAIZ="$h" "$PY" "$T/scripts/generar.py" >/dev/null 2>&1; then mal "generar aceptó: $1"; else ok "generar rechaza: $1"; fi
}
rechaza "falta template_ref" "sed -i '/^template_ref/d' '$h/paquete.yml'"
rechaza "template_ref que no es 40 hex" "sed -i 's/template_ref:.*/template_ref: \"abc123\"/' '$h/paquete.yml'"
rechaza "pkgname del molde (molde)" "sed -i 's/pkgname:.*/pkgname: \"molde\"/' '$h/paquete.yml'"
rechaza "pkgname del molde (pj-template-arch)" "sed -i 's/pkgname:.*/pkgname: \"pj-template-arch\"/' '$h/paquete.yml'"
rechaza "clave de más (notas)" "printf '\\nnotas: lo que sea\\n' >> '$h/paquete.yml'"
rechaza "clave de más mal escrita (extra)" "printf '\\nextra: [x]\\n' >> '$h/paquete.yml'"
rechaza "fuente sin owner/repo" "sed -i 's|fuente:.*|fuente: \"solo-repo\"|' '$h/paquete.yml'"
rechaza "pkgname con mayúsculas" "sed -i 's/pkgname:.*/pkgname: \"Demo\"/' '$h/paquete.yml'"
rechaza "canal vacío" "sed -i 's/canal:.*/canal: \"\"/' '$h/paquete.yml'"
rechaza "YAML roto" "printf 'pkgname: [sin cerrar\\n' > '$h/paquete.yml'"
rechaza "paquete.yml ausente" "rm -f '$h/paquete.yml'"

# Marcador desconocido en una plantilla (issue #17): generar debe fallar con mensaje claro.
# Los ${{ }} de GitHub Actions no cuentan; solo {{…}} sueltos. Se muta y se restaura con trap.
cp "$base" "$h/paquete.yml"
marca="$T/plantillas/hijo/Makefile"
bak="$tmp/Makefile.bak"
cp "$marca" "$bak"
trap 'cp "$bak" "$marca"; rm -rf "$tmp"' EXIT
printf '\n{{FOO}}\n' >> "$marca"
if out="$(PJ_RAIZ="$h" "$PY" "$T/scripts/generar.py" 2>&1)"; then
  mal "generar aceptó plantilla con {{FOO}}"
else
  echo "$out" | grep -q 'marcadores sin reemplazar' \
    && ok "generar rechaza marcador desconocido {{FOO}}" \
    || mal "generar falló pero sin mensaje de marcadores: $out"
fi
cp "$bak" "$marca"
trap 'rm -rf "$tmp"' EXIT

[ "$fallas" -eq 0 ] && echo "test-rechazos: todo bien" || { echo "test-rechazos: $fallas fallas"; exit 1; }
