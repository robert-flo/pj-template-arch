# shellcheck shell=bash
# Biblioteca compartida de las pruebas: arma el hijo de prueba de la plantilla (paquete.yml de
# ejemplo, PKGBUILD mínimo y una prueba de paquete) y corre generar.py sobre él.
# La usan scripts/check.sh, tests/test-generar.sh y tests/test-rechazos.sh; TPL_ROOT y PY tienen
# que estar definidos antes del source.
# makepkg se niega a correr como root (el contenedor del CI corre como root): la aserción
# PKGBUILD/.SRCINFO corre como el usuario builder, igual que update-upstream.yml. Sin makepkg no
# corre nada: el caller decide (el skip con aviso vive en scripts/check.sh, entorno local).
makepkg_srcinfo() { # $1 = directorio con PKGBUILD; imprime el .SRCINFO
  local d="$1"
  if [ "$(id -u)" = 0 ]; then
    id builder >/dev/null 2>&1 || useradd --create-home builder
    chown builder:builder "$d"
    # El mktemp del caller suele ser 700 de root: builder necesita atravesar hasta $d.
    p="$(dirname "$d")"
    while [ "$p" != "/" ]; do chmod o+x "$p" 2>/dev/null || true; p="$(dirname "$p")"; done
    su builder --shell /bin/bash --command "cd '$d' && makepkg --printsrcinfo"
  else
    (cd "$d" && makepkg --printsrcinfo)
  fi
}

armar_hijo() { # $1 = raíz del hijo de prueba
  local h="$1"
  rm -rf "$h"; mkdir -p "$h/tests"
  cat > "$h/paquete.yml" <<'YML'
pkgname: "demo"
fuente: "robert-flo/demo"
canal: "stable"
template_ref: "1111111111111111111111111111111111111111"
YML
  cat > "$h/PKGBUILD" <<'PKG'
# Paquete mínimo del hijo de prueba de pj-template-arch (makepkg --printsrcinfo no necesita red).
pkgname=demo
pkgver=1.0.0
pkgrel=1
pkgdesc='Paquete de ejemplo del hijo de prueba de pj-template-arch'
arch=('any')
url='https://github.com/robert-flo/demo'
license=('MIT')
source=()

package() {
  true
}
PKG
  cat > "$h/tests/test-demo.sh" <<'TST'
#!/usr/bin/env bash
# Prueba mínima del paquete de ejemplo; la corre ci.yml del hijo.
set -euo pipefail
cd "$(dirname "$0")/.."
[ -f paquete.yml ] || { echo 'FALLA falta paquete.yml'; exit 1; }
[ -f PKGBUILD ] || { echo 'FALLA falta PKGBUILD'; exit 1; }
echo 'ok   paquete.yml y PKGBUILD presentes'
TST
  chmod +x "$h/tests/test-demo.sh"
  PJ_RAIZ="$h" "$PY" "$TPL_ROOT/scripts/generar.py" >/dev/null || return 1
  if command -v makepkg >/dev/null 2>&1; then makepkg_srcinfo "$h" > "$h/.SRCINFO"; fi
}
