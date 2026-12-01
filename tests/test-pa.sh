#!/usr/bin/env bash
# ./pa de punta a punta en un hijo de prueba, con plantilla local (PJ_TEMPLATE_DIR) y sin red.
# Aserción del hallazgo de run real: generar.py invocado directo corre con el python de su
# shebang, así que ./pa tiene que llamarlo con el python resuelto; PA_VENV_SOLO=1 fuerza el
# camino del venv aunque el python del sistema tenga los módulos.
set -euo pipefail
# PY viene exportado desde check.sh: para ejercitar el camino real de ./pa (venv del hijo) hay
# que soltarlo, igual que un usuario corriendo ./pa sin PY definido.
unset PY
export PA_TEST=1
T="$(cd "$(dirname "$0")/.." && pwd)"
fallas=0; ok(){ echo "ok   $*"; }; mal(){ echo "FALLA $*"; fallas=$((fallas+1)); }
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
h="$tmp/hijo"; mkdir -p "$h/tests"
cp "$T/plantillas/hijo/pa" "$h/pa"; chmod +x "$h/pa"
cat > "$h/paquete.yml" <<'YML'
pkgname: "demo"
fuente: "robert-flo/demo"
canal: "stable"
template_ref: "1111111111111111111111111111111111111111"
YML
cat > "$h/PKGBUILD" <<'PKG'
pkgname=demo
pkgver=1.0.0
pkgrel=1
pkgdesc='Paquete de ejemplo del hijo de prueba'
arch=('any')
url='https://github.com/robert-flo/demo'
license=('MIT')
source=()

package() {
  true
}
PKG
printf '#!/usr/bin/env bash\nset -euo pipefail\ncd "$(dirname "$0")/.."\n[ -f PKGBUILD ] || exit 1\necho ok\n' > "$h/tests/test-demo.sh"
chmod +x "$h/tests/test-demo.sh"

# El hijo real versiona .SRCINFO: el arnés lo genera como lo haría su maintainer. Hallazgo de run
# real (46561901370): sin él, la aserción PKGBUILD/.SRCINFO del check en modo hijo no tiene contra
# qué comparar y cae en el primer entorno con makepkg (el local sin makepkg se la salta).
source "$T/tests/lib.sh"
if command -v makepkg >/dev/null 2>&1; then
  makepkg_srcinfo "$h" > "$h/.SRCINFO" \
    && ok "el arnés lleva .SRCINFO como un hijo real" || mal "no pude generar el .SRCINFO del arnés"
else
  ok "sin makepkg el arnés nace sin .SRCINFO (el check del hijo salta esa aserción)"
fi

if (cd "$h" && PJ_TEMPLATE_DIR="$T" PA_VENV_SOLO=1 ./pa > "$tmp/pa.log" 2>&1); then
  ok "./pa genera de punta a punta con el venv"
else
  tail -60 "$tmp/pa.log"; mal "./pa falló (PA_VENV_SOLO=1)"
fi
[ -x "$h/.pa/venv/bin/python" ] && ok "el venv queda en .pa/venv del hijo" || mal "no quedó venv en .pa/venv"
grep -q 'UPSTREAM_REPO: "robert-flo/demo"' "$h/.github/workflows/update-upstream.yml" \
  && ok "el hijo generado lleva la fuente" || mal "el hijo generado no lleva la fuente"

esperado="$(git -C "$T" rev-parse HEAD)"
if (cd "$h" && PJ_TEMPLATE_DIR="$T" ./pa sync > "$tmp/sync.log" 2>&1); then
  actual="$(sed -nE 's/^template_ref:[[:space:]]*["'"'"']?([0-9a-f]{40}).*$/\1/p' "$h/paquete.yml")"
  [ "$actual" = "$esperado" ] && ok "pa sync sube template_ref al HEAD de la plantilla" \
    || mal "pa sync dejó template_ref en ${actual:-<vacío>}, esperaba $esperado"
else
  tail -60 "$tmp/sync.log"; mal "./pa sync falló"
fi
if (cd "$h" && PJ_TEMPLATE_DIR="$T" ./pa check > "$tmp/check.log" 2>&1); then
  ok "./pa check pasa de punta a punta"
else
  tail -60 "$tmp/check.log"; mal "./pa check falló en el hijo"
fi
[ "$fallas" -eq 0 ] && echo "test-pa: todo bien" || { echo "test-pa: $fallas fallas"; exit 1; }
