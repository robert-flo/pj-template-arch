#!/usr/bin/env bash
# Comportamiento de la publicación delegada a omarchy-personal-repo (ADR 0007):
#   - publicar.sh se niega a correr con un archivo que no es *.pkg.tar.zst o sin paquete.yml.
#   - publicar.sh nunca toca SSH_DEPLOY_KEY, GPG_*, gh-pages, gh secret set ni gh auth token.
#   - Sin PUBLISH_TOKEN: avisa que el cron horario (:15) recogerá el PKGBUILD y termina en 0.
#   - Con PUBLISH_TOKEN: dispara `gh workflow run sync-arch-pkgbuilds.yml -R robert-flo/omarchy-personal-repo --ref main`.
#   - check_upstream.sh con una fuente sin tags termina con aviso, changed=false y exit 0.
#   - update_package.sh aplicado a un PKGBUILD de prueba lo actualiza (dry-run local).
#   - Estático: el paso de publicación de update-upstream.yml sigue gated al cron/publish
#     (aserción probada con su mutación), hace install-test y solo referencia PJ_TEMPLATE_TOKEN.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CASE_DIR=""
WF="$REPO_ROOT/plantillas/hijo/workflows/update-upstream.yml"
PUB="$REPO_ROOT/plantillas/hijo/scripts/publicar.sh"
CHK="$REPO_ROOT/plantillas/hijo/scripts/check_upstream.sh"
UPD="$REPO_ROOT/plantillas/hijo/scripts/update_package.sh"

die() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

new_case() {
  CASE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/pj-template-arch-test.XXXXXX")"
  mkdir "$CASE_DIR/scripts"
}

expect_fail() {
  local esperado="$1"
  shift
  if out="$("$@" 2>&1)"; then
    die "esperaba que fallara nombrando $esperado, pero salió 0: $out"
  fi
  grep -q "$esperado" <<<"$out" || die "el fallo no nombró $esperado: $out"
}

paquete_de_prueba() { # $1 = directorio; $2 = "con" agrega paquete.yml (el script lo lee del cwd)
  mkdir -p "$1"
  touch "$1/demo-1.0.0-1-any.pkg.tar.zst"
  if [ "${2:-}" = "con" ]; then
    printf 'pkgname: "demo"\nfuente: "robert-flo/demo"\ncanal: "stable"\ntemplate_ref: "%s"\n' \
      "1111111111111111111111111111111111111111" >"$1/paquete.yml"
  fi
}

# 1. publicar.sh: guardias de entrada y delegación sin secretos SSH/GPG.
new_case
paquete_de_prueba "$CASE_DIR/sin"
paquete_de_prueba "$CASE_DIR/con" con
expect_fail "no es un paquete" bash -c "cd '$CASE_DIR/sin' && bash '$PUB' README.md"
expect_fail "no encuentro" bash -c "cd '$CASE_DIR/sin' && bash '$PUB' demo-1.0.0-1-any.pkg.tar.zst"
echo 'ok   publicar.sh se niega con archivo inválido o sin paquete.yml'

# Nunca toca secretos SSH/GPG ni push directo a gh-pages ni crea secretos.
if grep -nE 'gh secret set|gh auth token|SSH_DEPLOY_KEY|GPG_PRIVATE_KEY|GPG_PASSPHRASE|publish-artifact|push.*gh-pages' "$PUB"; then
  die "publicar.sh no debe usar SSH/GPG ni publicar directo a gh-pages"
fi
echo 'ok   publicar.sh no usa SSH/GPG ni hace push directo a gh-pages'

# Sin PUBLISH_TOKEN: aviso claro sobre cron horario y exit 0.
sum="$CASE_DIR/sum-sin-token"
if ! out="$(cd "$CASE_DIR/con" && env -u PUBLISH_TOKEN GITHUB_STEP_SUMMARY="$sum" bash "$PUB" demo-1.0.0-1-any.pkg.tar.zst 2>&1)"; then
  die "publicar.sh sin PUBLISH_TOKEN debía salir 0 con aviso: $out"
fi
grep -q 'AVISO' <<<"$out" || die "sin PUBLISH_TOKEN no emitió AVISO: $out"
grep -q 'omarchy-personal-repo' <<<"$out" || die "sin PUBLISH_TOKEN no nombró omarchy-personal-repo: $out"
grep -q 'cron horario' "$sum" || die "sin PUBLISH_TOKEN no anotó el resumen"
echo 'ok   publicar.sh sin PUBLISH_TOKEN avisa sobre el cron horario y sale 0'

# Con PUBLISH_TOKEN: dispara sync-arch-pkgbuilds.yml en omarchy-personal-repo.
mkdir -p "$CASE_DIR/bin"
cat >"$CASE_DIR/bin/gh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${GH_LOG:?}"
exit "${GH_EXIT:-0}"
STUB
chmod +x "$CASE_DIR/bin/gh"
gh_log="$CASE_DIR/gh.log"
sum2="$CASE_DIR/sum-con-token"
(
  cd "$CASE_DIR/con"
  PATH="$CASE_DIR/bin:$PATH" GH_LOG="$gh_log" PUBLISH_TOKEN="fake-pat" GITHUB_STEP_SUMMARY="$sum2" \
    bash "$PUB" demo-1.0.0-1-any.pkg.tar.zst >/dev/null
) || die "publicar.sh con PUBLISH_TOKEN debía salir 0"
grep -qFx 'workflow run sync-arch-pkgbuilds.yml -R robert-flo/omarchy-personal-repo --ref main' "$gh_log" \
  || die "publicar.sh no disparó sync-arch-pkgbuilds.yml como se esperaba: $(cat "$gh_log" 2>/dev/null || echo vacío)"
grep -q 'sync-arch-pkgbuilds.yml' "$sum2" || die "con PUBLISH_TOKEN no anotó el resumen"
echo 'ok   publicar.sh con PUBLISH_TOKEN dispara sync-arch-pkgbuilds.yml en omarchy-personal-repo'

# Si gh workflow run falla (p. ej. PAT sin actions:write), avisa y sale 0 (cron horario cubre).
if ! out="$(cd "$CASE_DIR/con" && PATH="$CASE_DIR/bin:$PATH" GH_LOG="$gh_log" GH_EXIT=1 PUBLISH_TOKEN="fake-pat" \
  bash "$PUB" demo-1.0.0-1-any.pkg.tar.zst 2>&1)"; then
  die "publicar.sh debía degradar al cron horario cuando gh workflow run falla: $out"
fi
grep -q 'AVISO' <<<"$out" || die "fallo de dispatch no emitió AVISO: $out"
echo 'ok   publicar.sh degrada a aviso y exit 0 si el dispatch inmediato falla'

# 2. check_upstream.sh: fuente sin tags (el repo no responde) termina verde con aviso.
new_case
cp "$CHK" "$CASE_DIR/scripts/"
mkdir "$CASE_DIR/bin"
printf '#!/usr/bin/env bash\nexit 1\n' >"$CASE_DIR/bin/gh"
printf '#!/usr/bin/env bash\nexit 0\n' >"$CASE_DIR/bin/jq"
printf '#!/usr/bin/env bash\nexit 0\n' >"$CASE_DIR/bin/curl"
chmod +x "$CASE_DIR/bin/"*
printf 'pkgname=demo\npkgver=1.0.0\npkgrel=1\n' >"$CASE_DIR/PKGBUILD"
out="$CASE_DIR/salida"
sum="$CASE_DIR/resumen"
if PATH="$CASE_DIR/bin:$PATH" UPSTREAM_REPO="robert-flo/sin-repo" PKGBUILD_PATH="$CASE_DIR/PKGBUILD" \
  GITHUB_OUTPUT="$out" GITHUB_STEP_SUMMARY="$sum" \
  bash "$CASE_DIR/scripts/check_upstream.sh" 2>"$CASE_DIR/stderr"; then
  :
else
  die "check_upstream.sh debía terminar 0 con una fuente sin tags"
fi
grep -q '^changed=false$' "$out" || die "sin tags: falta changed=false en la salida"
grep -q '^sin_tags=true$' "$out" || die "sin tags: falta sin_tags=true en la salida"
grep -q 'AVISO' "$sum" || die "sin tags: el aviso no llegó al resumen"
grep -q 'AVISO' "$CASE_DIR/stderr" || die "sin tags: el aviso no salió por stderr"
echo 'ok   fuente sin tags (repo ausente): aviso, changed=false y exit 0'

printf '#!/usr/bin/env bash\nprintf "demo-viejo\\nvX\\n"\n' >"$CASE_DIR/bin/gh"
out="$CASE_DIR/salida2"; sum="$CASE_DIR/resumen2"
PATH="$CASE_DIR/bin:$PATH" UPSTREAM_REPO="robert-flo/sin-tags" PKGBUILD_PATH="$CASE_DIR/PKGBUILD" \
  GITHUB_OUTPUT="$out" GITHUB_STEP_SUMMARY="$sum" \
  bash "$CASE_DIR/scripts/check_upstream.sh" 2>/dev/null \
  || die "check_upstream.sh debía terminar 0 con tags sin vN.N"
grep -q '^sin_tags=true$' "$out" || die "tags sin vN.N: falta sin_tags=true"
grep -q 'AVISO' "$sum" || die "tags sin vN.N: el aviso no llegó al resumen"
echo 'ok   fuente con tags sin vN.N: aviso, changed=false y exit 0'

# 3. update_package.sh: dry-run sobre un PKGBUILD de prueba.
new_case
cp "$UPD" "$CASE_DIR/scripts/"
cat >"$CASE_DIR/PKGBUILD" <<'PKG'
pkgname=demo
pkgver=1.0.0
pkgrel=3
sha256sums=(
  'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'
  'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb'
)
PKG
out="$CASE_DIR/salida"
(
  cd "$CASE_DIR"
  UPSTREAM_VERSION=1.1.0 \
  ARCHIVE_SHA256=cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc \
  GITHUB_OUTPUT="$out" \
  bash scripts/update_package.sh >/dev/null
) || die "update_package.sh falló en el dry-run"
grep -q '^pkgver=1.1.0$' "$CASE_DIR/PKGBUILD" || die "el dry-run no actualizó pkgver"
grep -q '^pkgrel=1$' "$CASE_DIR/PKGBUILD" || die "el dry-run no reseteó pkgrel a 1"
grep -q 'cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc' "$CASE_DIR/PKGBUILD" \
  || die "el dry-run no actualizó el primer checksum"
grep -q 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb' "$CASE_DIR/PKGBUILD" \
  || die "el dry-run no debía tocar el segundo checksum"
grep -q '^pkgver=1.1.0$' "$out" && grep -q '^pkgrel=1$' "$out" || die "faltan salidas de update_package.sh"
echo 'ok   update_package.sh dry-run: pkgver, pkgrel y checksum actualizados con salidas'

# 4. Estático: la publicación exige cron o inputs.publish, y la aserción muerde (mutación).
gate_ok() {
  grep -qF "(github.event_name == 'schedule' || inputs.publish) && (steps.check.outputs.changed == 'true' || inputs.force)" "$1"
}
gate_ok "$WF" || die "update-upstream.yml: el paso de publicación no está gated al cron/publish"
sed "s/(github.event_name == 'schedule' || inputs.publish) && //" "$WF" >"$CASE_DIR/mutado.yml"
if gate_ok "$CASE_DIR/mutado.yml"; then
  die "la aserción del gate no muerde: pasó con el workflow mutado"
fi
for input in publish force channel; do
  grep -qE "^      $input:" "$WF" || die "update-upstream.yml no declara el input $input"
done
grep -q 'default: false' < <(grep -A3 '^      publish:' "$WF") || die "publish debe ser false por defecto"
grep -q 'default: false' < <(grep -A3 '^      force:' "$WF") || die "force debe ser false por defecto"
grep -q 'CANAL:-' "$PUB" || die "publicar.sh no respeta el override CANAL"
echo 'ok   la publicación corre en cron o con publish, con force y canal opcionales'

# 5. Estático: el workflow referencia scripts/publicar.sh, hace install-test y solo PJ_TEMPLATE_TOKEN.
for s in 'scripts/publicar.sh' 'pacman -U' 'secrets.PJ_TEMPLATE_TOKEN'; do
  grep -qF "$s" "$WF" || die "update-upstream.yml no referencia $s"
done
usados="$(grep -o 'secrets\.[A-Za-z_]*' "$WF" | sort -u)"
[ "$usados" = "secrets.PJ_TEMPLATE_TOKEN" ] \
  || die "update-upstream.yml debe referenciar solo secrets.PJ_TEMPLATE_TOKEN (ADR 0007): $usados"
echo 'ok   update-upstream.yml: install-test y únicamente secrets.PJ_TEMPLATE_TOKEN (cero SSH/GPG)'

# 6. publicar.sh es ejecutable en la plantilla y delega a omarchy-personal-repo.
[ -x "$PUB" ] || die "publicar.sh no es ejecutable en la plantilla"
for s in 'omarchy-personal-repo' 'sync-arch-pkgbuilds.yml' 'gh workflow run'; do
  grep -qF -e "$s" "$PUB" || die "publicar.sh no referencia $s"
done
echo 'ok   publicar.sh delega la publicación a omarchy-personal-repo vía sync-arch-pkgbuilds.yml'

rm -rf "$CASE_DIR"
echo 'test-publicar: todo bien'
