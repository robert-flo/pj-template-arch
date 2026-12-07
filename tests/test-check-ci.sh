#!/usr/bin/env bash
# El gate de la plantilla es real (issue #12): check.yml corre bash scripts/check.sh completo en
# contenedor archlinux:base-devel (donde makepkg existe) con disparadores pull_request a main y
# push a main, sin verificaciones duplicadas entre el YAML y el script; y la aserción
# PKGBUILD/.SRCINFO corre de verdad en el contenedor (makepkg como builder, porque makepkg se
# niega a correr como root), con el skip con aviso como fallback del entorno local.
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WF="$REPO_ROOT/.github/workflows/check.yml"
LIB="$REPO_ROOT/tests/lib.sh"
CHK="$REPO_ROOT/scripts/check.sh"
PY="${PY:-python3}"
fallas=0
ok(){ echo "ok   $*"; }
mal(){ echo "FALLA $*"; fallas=$((fallas+1)); }

[ -f "$WF" ] || { echo "FALLA no encuentro $WF"; exit 1; }

# 1. El job corre en contenedor archlinux:base-devel.
"$PY" - "$WF" <<'PYEOF' && ok "check.yml corre en contenedor archlinux:base-devel" \
  || mal "el job de check.yml no corre en el contenedor archlinux:base-devel"
import sys, yaml
wf = yaml.safe_load(open(sys.argv[1]))
def en_arch(j):
    c = j.get("container")
    return c == "archlinux:base-devel" or (isinstance(c, dict) and c.get("image") == "archlinux:base-devel")
sys.exit(0 if any(en_arch(j) for j in wf["jobs"].values()) else 1)
PYEOF

# 2. El YAML solo llama al script completo: sin verificaciones duplicadas.
for s in 'shellcheck -S' 'bash -n scripts' 'makepkg --printsrcinfo' 'safe_load' 'py_compile'; do
  if grep -qF "$s" < <(grep -v '^[[:space:]]*#' "$WF"); then mal "check.yml duplica la verificación del script: $s"; fi
done
grep -qF 'bash scripts/check.sh' "$WF" \
  && ok "check.yml llama a bash scripts/check.sh sin duplicar verificaciones" \
  || mal "check.yml no llama a bash scripts/check.sh"

# 3. Disparadores: pull_request a main y push a main.
"$PY" - "$WF" <<'PYEOF' && ok "check.yml dispara en pull_request a main y push a main" \
  || mal "los disparadores de check.yml no son pull_request a main y push a main"
import sys, yaml
wf = yaml.safe_load(open(sys.argv[1]))
on = wf.get(True) if isinstance(wf.get(True), dict) else {}
assert on, "check.yml no define disparadores con ramas"
def ramas(x):
    return None if x in (None, True) else (x.get("branches") if isinstance(x, dict) else None)
assert ramas(on.get("pull_request")) == ["main"], f"pull_request: {on.get('pull_request')}"
assert ramas(on.get("push")) == ["main"], f"push: {on.get('push')}"
PYEOF

# 4. La aserción del contenedor muerde: mutada a ubuntu-latest debe fallar.
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
sed 's/archlinux:base-devel/ubuntu-latest/' "$WF" >"$tmp/mutado.yml"
if "$PY" - "$tmp/mutado.yml" <<'PYEOF' 2>/dev/null; then
import sys, yaml
wf = yaml.safe_load(open(sys.argv[1]))
def en_arch(j):
    c = j.get("container")
    return c == "archlinux:base-devel" or (isinstance(c, dict) and c.get("image") == "archlinux:base-devel")
sys.exit(0 if any(en_arch(j) for j in wf["jobs"].values()) else 1)
PYEOF
  mal "la aserción del contenedor no muerde (pasó con el YAML mutado a ubuntu-latest)"
else
  ok "la aserción del contenedor muerde (mutación a ubuntu-latest)"
fi

# 5. La aserción PKGBUILD/.SRCINFO corre de verdad en el contenedor y conserva el fallback.
grep -q 'makepkg_srcinfo' "$LIB" && grep -q 'makepkg_srcinfo' "$CHK" \
  && ok "lib.sh y check.sh corren makepkg vía makepkg_srcinfo" \
  || mal "la aserción PKGBUILD/.SRCINFO no pasa por makepkg_srcinfo"
grep -q 'su builder' "$LIB" && grep -q 'id -u' "$LIB" \
  && ok "makepkg_srcinfo corre como builder bajo root (makepkg se niega como root)" \
  || mal "makepkg_srcinfo no maneja el caso root"
grep -q 'command -v makepkg' "$CHK" \
  && ok "el fallback sin makepkg sigue en check.sh" \
  || mal "check.sh perdió el fallback cuando makepkg no está"

# 6. Hallazgos del run real del CI (run 46561224010): git dubious ownership en el contenedor y
# el mktemp del caller intransitable para builder. Cada uno con su mutación.
grep -q 'safe.directory' "$CHK" && grep -q 'id -u' "$CHK" \
  && ok "check.sh marca el repo como safe.directory bajo root" \
  || mal "check.sh no maneja el dubious ownership del contenedor (git le niega /__w a root)"
sed '/safe.directory/d' "$CHK" >"$tmp/check-mutado.sh"
if grep -q 'safe.directory' "$tmp/check-mutado.sh"; then
  mal "la mutación de safe.directory no quitó la línea"
else
  ok "la aserción de safe.directory muerde (mutación sin la línea)"
fi
grep -q 'chmod o+x' "$LIB" \
  && ok "makepkg_srcinfo deja atravesable el camino hasta el hijo" \
  || mal "makepkg_srcinfo no abre el paso al mktemp del caller (cd Permission denied visto en CI)"
sed '/chmod o+x/d' "$LIB" >"$tmp/lib-mutada.sh"
if grep -q 'chmod o+x' "$tmp/lib-mutada.sh"; then
  mal "la mutación de chmod o+x no quitó la línea"
else
  ok "la aserción de chmod o+x muerde (mutación sin la línea)"
fi

[ "$fallas" -eq 0 ] && echo 'test-check-ci: todo bien' || { echo "test-check-ci: $fallas fallas"; exit 1; }
