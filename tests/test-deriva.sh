#!/usr/bin/env bash
# Deriva frente a lo que la plantilla generaría hoy (issue #13):
#   - hijo registrado generado por esta misma plantilla → 100 % y DERIVA=0.
#   - hijo con un archivo tocado a mano → deriva con el archivo nombrado en el detalle.
#   - hijo sin migrar → paquete.yml sintetizado desde su PKGBUILD y el UPSTREAM_REPO de su
#     update-upstream.yml; faltan y distintos quedan en el detalle.
#   - hijo que no clona → línea "?" y cuenta como deriva. Todo con gh de mentira, sin red.
set -uo pipefail
T="$(cd "$(dirname "$0")/.." && pwd)"
fallas=0; ok(){ echo "ok   $*"; }; mal(){ echo "FALLA $*"; fallas=$((fallas+1)); }
PY="${PY:-$(bash "$T/scripts/py.sh")}"; export PY
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/bin"
cat > "$tmp/bin/gh" <<'STUB'
#!/usr/bin/env bash
if [ "$1 $2" = "repo clone" ] && [ -n "${GH_STUB_CLONE_SRC:-}" ]; then cp -a "$GH_STUB_CLONE_SRC" "$4"; exit 0; fi
exit 1
STUB
chmod +x "$tmp/bin/gh"
export PATH="$tmp/bin:$PATH"
export TPL_ROOT="$T"
source "$T/tests/lib.sh"

# fixture 1: hijo registrado, recién generado por esta misma plantilla
limpio="$tmp/limpio-arch"
armar_hijo "$limpio" || { echo "FALLA el fixture limpio no se armó"; exit 1; }
total="$(wc -l < "$limpio/.pa/generados.txt")"
export GH_STUB_CLONE_SRC="$limpio"

out="$(GITHUB_ENV="$tmp/env" bash "$T/scripts/deriva.sh" robert-flo/limpio-arch)"; rc=$?
[ "$rc" = 0 ] && ok "deriva.sh termina 0 con el hijo limpio" || mal "deriva.sh terminó $rc"
grep -qF "| \`robert-flo/limpio-arch\` | $total/$total (100 %) | 0 | 0 |" <<<"$out" \
  && ok "hijo registrado al día: $total/$total (100 %)" \
  || mal "el hijo limpio no dio 100 %: $(grep 'limpio-arch' <<<"$out" || echo nada)"
grep -q '^DERIVA=0$' "$tmp/env" 2>/dev/null && ok "DERIVA=0 en GITHUB_ENV" \
  || mal "GITHUB_ENV sin DERIVA=0: $(cat "$tmp/env" 2>/dev/null || echo nada)"
grep -q 'Hijos con deriva: 0 de 1' <<<"$out" && ok "el resumen cuenta 0 con deriva" || mal "resumen mal contado: $(grep 'Hijos con deriva' <<<"$out" || echo nada)"

# fixture 2: un archivo tocado a mano
drift="$tmp/drift-arch"; cp -a "$limpio" "$drift"
printf '\n# tocado a mano\n' >> "$drift/Makefile"
export GH_STUB_CLONE_SRC="$drift"
export DERIVA_MD="$tmp/d.md"
out="$(GITHUB_ENV="$tmp/env2" bash "$T/scripts/deriva.sh" robert-flo/drift-arch)"; rc=$?
unset DERIVA_MD
[ "$rc" = 0 ] && ok "deriva.sh termina 0 aunque haya deriva" || mal "deriva.sh terminó $rc con deriva"
grep -Eq "robert-flo/drift-arch\` \| [0-9]+/$total \([0-9]+ %\) \| [1-9][0-9]* \|" <<<"$out" \
  && ok "el hijo tocado a mano da deriva con total $total" \
  || mal "la línea de deriva no tiene la forma esperada: $(grep 'drift-arch' <<<"$out" || echo nada)"
grep -q '### robert-flo/drift-arch' "$tmp/d.md" && grep -q '~ Makefile' "$tmp/d.md" \
  && ok "el detalle nombra el archivo tocado" || mal "el detalle no nombra Makefile: $(cat "$tmp/d.md" 2>/dev/null || echo nada)"
grep -q '^DERIVA=1$' "$tmp/env2" 2>/dev/null && ok "DERIVA=1 con deriva real" || mal "GITHUB_ENV sin DERIVA=1"

# fixture 3: hijo sin migrar (estilo viejo, sin paquete.yml)
sm="$tmp/sinmigrar-arch"
mkdir -p "$sm/scripts" "$sm/.github/workflows"
printf 'viejo:\n\techo viejo\n' > "$sm/Makefile"
cp "$T/plantillas/hijo/gitignore" "$sm/.gitignore"
cp "$T/plantillas/hijo/scripts/check_upstream.sh" "$T/plantillas/hijo/scripts/update-local.sh" \
   "$T/plantillas/hijo/scripts/update_package.sh" "$sm/scripts/"
cp "$T/plantillas/hijo/workflows/ci.yml" "$sm/.github/workflows/ci.yml"
{ echo 'name: update'; echo 'on:'; echo '  schedule:'; echo '    - cron: "25 6 * * *"'; echo 'env:'; \
  echo '  UPSTREAM_REPO: "robert-flo/demo"'; } > "$sm/.github/workflows/update-upstream.yml"
printf 'pkgname=demo\npkgver=1.0.0\npkgrel=1\n' > "$sm/PKGBUILD"
export GH_STUB_CLONE_SRC="$sm"
out="$(bash "$T/scripts/deriva.sh" robert-flo/sinmigrar-arch)"; rc=$?
[ "$rc" = 0 ] && ok "deriva.sh termina 0 con un hijo sin migrar" || mal "deriva.sh terminó $rc sin migrar"
grep -Eq "robert-flo/sinmigrar-arch\` \| [0-9]+/$total \([0-9]+ %\) \|[[:space:]]*[0-9]+ \|[[:space:]]*[1-9]" <<<"$out" \
  && ok "hijo sin migrar: paquete.yml sintetizado y deriva medida" \
  || mal "la línea del hijo sin migrar no tiene la forma esperada: $(grep 'sinmigrar-arch' <<<"$out" || echo nada)"
export DERIVA_MD="$tmp/d2.md"
out="$(bash "$T/scripts/deriva.sh" robert-flo/sinmigrar-arch)"
unset DERIVA_MD
for esperado in '~ Makefile' 'falta pa$' 'falta scripts/publicar.sh$' 'falta .github/workflows/pj-template.yml$'; do
  grep -qE "$esperado" "$tmp/d2.md" && ok "el detalle del hijo sin migrar nombra: $esperado" \
    || mal "el detalle no nombra $esperado: $(cat "$tmp/d2.md" 2>/dev/null || echo nada)"
done

# fixture 3b: sin PKGBUILD y sin update-upstream.yml: no puede sintetizar y no mata el script en seco
nada="$tmp/vacio-arch"; mkdir -p "$nada"
printf 'viejo:\n\techo viejo\n' > "$nada/Makefile"
export GH_STUB_CLONE_SRC="$nada"
out="$(bash "$T/scripts/deriva.sh" robert-flo/vacio-arch)"; rc=$?
[ "$rc" = 0 ] && ok "deriva.sh termina 0 aunque no pueda sintetizar paquete.yml" \
  || mal "deriva.sh terminó $rc con un hijo sin datos para sintetizar"
grep -qF "| \`robert-flo/vacio-arch\` | ? | | | |" <<<"$out" \
  && ok "hijo sin datos de sintesis: línea ?" || mal "falta la línea ? del hijo sin datos"
export DERIVA_MD="$tmp/d3.md"
out="$(bash "$T/scripts/deriva.sh" robert-flo/vacio-arch)"
unset DERIVA_MD
grep -q 'sin paquete.yml y no pude sintetizarlo' "$tmp/d3.md" \
  && ok "el detalle explica por qué no sintetizó" || mal "el detalle no explica el hijo sin datos"

# fixture 4: el repo no se pudo clonar
unset GH_STUB_CLONE_SRC
out="$(bash "$T/scripts/deriva.sh" robert-flo/nadie-arch)"; rc=$?
[ "$rc" = 0 ] && ok "deriva.sh termina 0 aunque un hijo no clone" || mal "deriva.sh terminó $rc sin clonar"
grep -qF "| \`robert-flo/nadie-arch\` | ? | | | |" <<<"$out" && ok "hijo sin clonar: línea ?" \
  || mal "falta la línea ? del hijo sin clonar"
grep -q 'Hijos con deriva: 1 de 1' <<<"$out" && ok "el hijo sin clonar cuenta como deriva" || mal "el hijo sin clonar no contó"

[ "$fallas" -eq 0 ] && echo "test-deriva: todo bien" || { echo "test-deriva: $fallas fallas"; exit 1; }
