#!/usr/bin/env bash
# Comportamiento de la instalación de makedepends en update-upstream.yml (issue #39):
#   - El workflow generado para un hijo real incluye el paso entre Regenerate .SRCINFO y Build
#     package, con el mismo gate (changed || force), conservando --nodeps en makepkg y pacman -U.
#   - El bloque bash real extraído del workflow pasa bash -n y shellcheck -S warning.
#   - Con makedepends (simples, con restricciones >=, <=, =, >, < y variante de arquitectura
#     makedepends_x86_64), invoca pacman -S --noconfirm --needed con los nombres base sin
#     duplicados e ignora otras arquitecturas, depends, optdepends y checkdepends.
#   - Con solo makedepends_<arch> instala la arquitectura activa.
#   - Sin makedepends termina limpio (exit 0) como no-op sin invocar pacman.
#   - Sin .SRCINFO falla limpio sin invocar pacman.
set -uo pipefail

T="$(cd "$(dirname "$0")/.." && pwd)"
TPL_ROOT="$T"
PY="${PY:-$(bash "$T/scripts/py.sh")}"
export TPL_ROOT PY
source "$T/tests/lib.sh"

fallas=0
ok()  { echo "ok   $*"; }
mal() { echo "FALLA $*"; fallas=$((fallas + 1)); }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# 1. Generar un hijo real y validar estructura/orden del workflow generado.
h="$tmp/hijo"
armar_hijo "$h" || { echo "FALLA el hijo de prueba no genera"; exit 1; }
WF="$h/.github/workflows/update-upstream.yml"

step_script="$tmp/install-makedepends.sh"
if "$PY" - "$WF" "$step_script" <<'PYEOF'
import pathlib, sys, yaml

wf = yaml.safe_load(pathlib.Path(sys.argv[1]).read_text())
steps = wf["jobs"]["update"]["steps"]
names = [s.get("name", "") for s in steps]

try:
    idx_srcinfo = names.index("Regenerate .SRCINFO")
    idx_build = names.index("Build package")
    idx_install_test = names.index("Install-test the built package")
except ValueError as e:
    sys.exit(f"falta paso esperado en update-upstream.yml: {e}")

idx_mk = None
for i, s in enumerate(steps):
    if idx_srcinfo < i < idx_build and "makedepends" in (s.get("run") or ""):
        idx_mk = i
        break
if idx_mk is None:
    sys.exit("no hay paso de makedepends entre 'Regenerate .SRCINFO' y 'Build package'")

mk_step = steps[idx_mk]
expected_if = "steps.check.outputs.changed == 'true' || inputs.force"
if mk_step.get("if") != expected_if:
    sys.exit(f"if inesperado en el paso de makedepends: {mk_step.get('if')!r}")

build_run = steps[idx_build].get("run") or ""
if "makepkg --force --nodeps --noconfirm" not in build_run:
    sys.exit("Build package perdió 'makepkg --force --nodeps --noconfirm'")

test_run = steps[idx_install_test].get("run") or ""
if "pacman -U --noconfirm --nodeps --nodeps" not in test_run:
    sys.exit("Install-test perdió 'pacman -U --noconfirm --nodeps --nodeps'")

pathlib.Path(sys.argv[2]).write_text("#!/usr/bin/env bash\n" + mk_step["run"])
PYEOF
then
  ok "update-upstream.yml ubica el paso de makedepends entre .SRCINFO y Build, conservando --nodeps"
else
  mal "estructura u orden de makedepends en update-upstream.yml incorrecto"
  echo "test-makedepends: $fallas fallas"
  exit 1
fi

chmod +x "$step_script"
bash -n "$step_script" && ok "paso de makedepends pasa bash -n" || mal "sintaxis bash en paso de makedepends"
if sc="$(shellcheck -S warning "$step_script" 2>&1)"; then
  ok "paso de makedepends pasa shellcheck -S warning"
else
  echo "$sc"
  mal "shellcheck falló en el paso de makedepends"
fi

# Stubs de pacman y uname (arch determinista x86_64) para ejecutar el bloque real del workflow.
mkdir -p "$tmp/bin"
cat > "$tmp/bin/pacman" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${PACMAN_LOG:?}"
STUB
cat > "$tmp/bin/uname" <<'STUB'
#!/usr/bin/env bash
if [ "${1:-}" = "-m" ]; then
  echo "${TEST_ARCH:-x86_64}"
else
  /usr/bin/uname "$@"
fi
STUB
chmod +x "$tmp/bin/pacman" "$tmp/bin/uname"

run_step() { # $1 = directorio de trabajo, $2 = archivo de log de pacman
  local dir="$1" log="$2"
  rm -f "$log"
  (
    cd "$dir" || exit
    PATH="$tmp/bin:$PATH" TEST_ARCH="${TEST_ARCH:-x86_64}" PACMAN_LOG="$log" \
      bash "$step_script"
  )
}

# 2. Caso con makedepends simples, restricciones de versión, makedepends_x86_64, otra arch y duplicados.
case_a="$tmp/case-a"
mkdir -p "$case_a"
cat > "$case_a/PKGBUILD" <<'PKG'
pkgname=kaku-board-test
pkgver=0.1.0
pkgrel=1
pkgdesc='Paquete compilado de prueba'
arch=('x86_64')
url='https://github.com/kaku-app/kaku-board'
license=('MIT')
depends=('gtk4' 'omarchy-personal-tool')
optdepends=('extra-opt: opcional')
checkdepends=('bats')
makedepends=('rust' 'gtk4>=4.12' 'clang=18.1.8-1' 'cmake<=3.30' 'meson>1.0' 'gcc<15' 'rust')
makedepends_x86_64=('pkgconf>=2.0' 'ninja' 'rust')
makedepends_aarch64=('aarch64-only-dep')
source=()

package() {
  true
}
PKG
if command -v makepkg >/dev/null 2>&1; then
  makepkg_srcinfo "$case_a" > "$case_a/.SRCINFO"
else
  cat > "$case_a/.SRCINFO" <<'SRC'
pkgbase = kaku-board-test
	pkgdesc = Paquete compilado de prueba
	pkgver = 0.1.0
	pkgrel = 1
	url = https://github.com/kaku-app/kaku-board
	arch = x86_64
	license = MIT
	checkdepends = bats
	makedepends = rust
	makedepends = gtk4>=4.12
	makedepends = clang=18.1.8-1
	makedepends = cmake<=3.30
	makedepends = meson>1.0
	makedepends = gcc<15
	makedepends = rust
	depends = gtk4
	depends = omarchy-personal-tool
	optdepends = extra-opt: opcional
	makedepends_x86_64 = pkgconf>=2.0
	makedepends_x86_64 = ninja
	makedepends_x86_64 = rust
	makedepends_aarch64 = aarch64-only-dep

pkgname = kaku-board-test
SRC
fi

log_a="$tmp/pacman-a.log"
if run_step "$case_a" "$log_a" >/dev/null; then
  esperado='-S --noconfirm --needed rust gtk4 clang cmake meson gcc pkgconf ninja'
  real="$(cat "$log_a" 2>/dev/null || true)"
  if [ "$real" = "$esperado" ]; then
    ok "instala makedepends y makedepends_x86_64 con strip de versión y sin duplicados ni otras arch"
  else
    mal "invocación de pacman inesperada: obtuve [$real], esperaba [$esperado]"
  fi
else
  mal "el paso falló en caso A (con makedepends)"
fi

# 3. Caso solo con makedepends_<arch> (sin makedepends genéricos).
case_arch="$tmp/case-arch"
mkdir -p "$case_arch"
cat > "$case_arch/.SRCINFO" <<'SRC'
pkgbase = only-arch
	pkgver = 1.0.0
	pkgrel = 1
	arch = x86_64
	makedepends_x86_64 = libadwaita>=1.5
	makedepends_aarch64 = other-arch-pkg

pkgname = only-arch
SRC
log_arch="$tmp/pacman-arch.log"
if run_step "$case_arch" "$log_arch" >/dev/null; then
  real="$(cat "$log_arch" 2>/dev/null || true)"
  if [ "$real" = "-S --noconfirm --needed libadwaita" ]; then
    ok "instala cuando solo hay makedepends_<arch> para la arquitectura activa"
  else
    mal "caso solo arch: obtuve [$real], esperaba [-S --noconfirm --needed libadwaita]"
  fi
else
  mal "el paso falló en caso solo makedepends_<arch>"
fi

# 4. Caso sin makedepends (hijo de scripts puro): no-op limpio sin invocar pacman.
case_none="$tmp/case-none"
mkdir -p "$case_none"
cat > "$case_none/.SRCINFO" <<'SRC'
pkgbase = pure-script
	pkgdesc = Herramienta bash sin compilación
	pkgver = 1.0.0
	pkgrel = 1
	arch = any
	depends = bash
	depends = jq
	optdepends = fzf: selector

pkgname = pure-script
SRC
log_none="$tmp/pacman-none.log"
if run_step "$case_none" "$log_none" >/dev/null; then
  if [ ! -e "$log_none" ]; then
    ok "sin makedepends: termina 0 como no-op sin invocar pacman"
  else
    mal "sin makedepends no debía invocar pacman, pero corrió: $(cat "$log_none")"
  fi
else
  mal "sin makedepends el paso debía terminar 0"
fi

# 5. Caso sin .SRCINFO: falla limpio sin invocar pacman.
case_missing="$tmp/case-missing"
mkdir -p "$case_missing"
log_missing="$tmp/pacman-missing.log"
if run_step "$case_missing" "$log_missing" >/dev/null 2>&1; then
  mal "sin .SRCINFO el paso debía fallar"
elif [ -e "$log_missing" ]; then
  mal "sin .SRCINFO no debía invocar pacman"
else
  ok "sin .SRCINFO: falla limpio sin invocar pacman"
fi

[ "$fallas" -eq 0 ] && echo "test-makedepends: todo bien" || { echo "test-makedepends: $fallas fallas"; exit 1; }
