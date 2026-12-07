#!/usr/bin/env bash
# Comportamiento de la publicación al canal (issue #11):
#   - publicar.sh se niega a correr sin la fuente, el paquete o los secretos (nombra al que falta)
#     y nunca toca secretos ni exporta un PAT.
#   - check_upstream.sh con una fuente sin tags (repo que no responde, o tags sin vN.N) termina
#     con aviso en el resumen, changed=false y exit 0.
#   - update_package.sh aplicado a un PKGBUILD de prueba lo actualiza (dry-run local).
#   - Estático: el camino de publicación de update-upstream.yml nunca corre en workflow_dispatch
#     (aserción probada con su mutación) y solo referencia los 3 secretos del runbook.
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

# $1 = texto que el fallo debe nombrar; el resto es el comando. Sale 0 solo si el comando
# falla y su salida menciona ese texto.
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

# 1. publicar.sh: guardias de entrada, cada caso con su propio cwd (el script lee paquete.yml
# del cwd: el test no depende de dónde se corra, con hijo o sin él).
new_case
paquete_de_prueba "$CASE_DIR/sin"
paquete_de_prueba "$CASE_DIR/con" con
expect_fail "no es un paquete" bash -c "cd '$CASE_DIR/sin' && bash '$PUB' README.md"
expect_fail "no encuentro" bash -c "cd '$CASE_DIR/sin' && bash '$PUB' demo-1.0.0-1-any.pkg.tar.zst"
expect_fail "SSH_DEPLOY_KEY" bash -c \
  "cd '$CASE_DIR/con' && env -u SSH_DEPLOY_KEY -u GPG_PRIVATE_KEY -u GPG_PASSPHRASE bash '$PUB' demo-1.0.0-1-any.pkg.tar.zst"
echo 'ok   publicar.sh se niega sin paquete, sin paquete.yml y sin SSH_DEPLOY_KEY'

# El script nunca prueba secretos con gh, ni crea secretos, ni exporta un PAT.
if grep -nE 'gh secret set|gh auth token|GH_TOKEN|GITHUB_TOKEN' "$PUB"; then
  die "publicar.sh toca secretos o exporta un token que no debe"
fi
echo 'ok   publicar.sh no crea secretos ni exporta un PAT'

# 2. check_upstream.sh: fuente sin tags (el repo no responde) termina verde con aviso.
new_case
cp "$CHK" "$CASE_DIR/scripts/"
mkdir "$CASE_DIR/bin"
printf '#!/usr/bin/env bash\nexit 1\n' >"$CASE_DIR/bin/gh"    # 404: el repo fuente no existe
printf '#!/usr/bin/env bash\nexit 0\n' >"$CASE_DIR/bin/jq"     # nunca llamado en este camino
printf '#!/usr/bin/env bash\nexit 0\n' >"$CASE_DIR/bin/curl"   # ídem
chmod +x "$CASE_DIR/bin/"*
printf 'pkgname=demo\npkgver=1.0.0\npkgrel=1\n' >"$CASE_DIR/PKGBUILD"
out="$CASE_DIR/salida"
sum="$CASE_DIR/resumen"
if PATH="$CASE_DIR/bin:$PATH" UPSTREAM_REPO="robert-flo/sin-repo" PKGBUILD_PATH="$CASE_DIR/PKGBUILD" \
  GITHUB_OUTPUT="$out" GITHUB_STEP_SUMMARY="$sum" \
  bash "$CASE_DIR/scripts/check_upstream.sh" 2>"$CASE_DIR/stderr"; then
  : # exit 0 esperado
else
  die "check_upstream.sh debía terminar 0 con una fuente sin tags"
fi
grep -q '^changed=false$' "$out" || die "sin tags: falta changed=false en la salida"
grep -q '^sin_tags=true$' "$out" || die "sin tags: falta sin_tags=true en la salida"
grep -q 'AVISO' "$sum" || die "sin tags: el aviso no llegó al resumen"
grep -q 'AVISO' "$CASE_DIR/stderr" || die "sin tags: el aviso no salió por stderr"
echo 'ok   fuente sin tags (repo ausente): aviso, changed=false y exit 0'

# Variante: el repo responde, pero ningún tag es estable vN.N.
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
gate_ok() { # $1 = workflow; 0 si el paso de publicación exige cron/publish y un build real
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

# 5. Estático: el workflow referencia scripts/publicar.sh, hace install-test y solo los 3 secretos.
for s in 'scripts/publicar.sh' 'pacman -U' 'secrets.SSH_DEPLOY_KEY' 'secrets.GPG_PRIVATE_KEY' 'secrets.GPG_PASSPHRASE'; do
  grep -qF "$s" "$WF" || die "update-upstream.yml no referencia $s"
done
usados="$(grep -o 'secrets\.[A-Za-z_]*' "$WF" | sort -u)"
# Los 3 del runbook más PJ_TEMPLATE_TOKEN: la fuente privada de un hijo (ravn-home-common)
# da 404 anónimo en el archive del tag y el github.token no cruza repos, así que el check
# necesita el PAT con fallback (hallazgo de la migración, issue #15).
[ "$usados" = "$(printf 'secrets.GPG_PASSPHRASE\nsecrets.GPG_PRIVATE_KEY\nsecrets.PJ_TEMPLATE_TOKEN\nsecrets.SSH_DEPLOY_KEY')" ] \
  || die "update-upstream.yml referencia secretos que no son los 3 del runbook más PJ_TEMPLATE_TOKEN: $usados"
echo 'ok   update-upstream.yml: install-test y exactamente los 3 secretos del runbook más PJ_TEMPLATE_TOKEN'

# 6. publicar.sh es ejecutable en la plantilla y trae el toolkit y el canal por su nombre.
[ -x "$PUB" ] || die "publicar.sh no es ejecutable en la plantilla"
for s in 'bin/publish-artifact' 'omarchy-personal-repo' 'omarchy-pkgs' 'omarchy-personal.db' \
  '--detach-sign --armor' '--output' '.sig' 'gh-pages'; do
  grep -qF -e "$s" "$PUB" || die "publicar.sh no referencia $s"
done
echo 'ok   publicar.sh usa el toolkit de omarchy-pkgs y deja el canal firmado con aliases'

# 7. Firma GPG: con una clave señuelo ya en el keyring, debe firmar con la huella de la
#    clave recién importada (GPG_PRIVATE_KEY), no con la primera secreta del keyring
#    (issue #21). El harness simula clones/publish-artifact y siembra la señuelo al crear
#    GNUPGHOME; las firmas se capturan en el push falso.
new_case
REAL_GIT="$(type -P git)"
REAL_MKDIR="$(type -P mkdir)"
mkdir -p "$CASE_DIR/bin" "$CASE_DIR/work" "$CASE_DIR/captured"

gen_test_key() {
  local home="$1" name="$2" email="$3"
  "$REAL_MKDIR" -m 700 "$home"
  cat >"$home/batch" <<EOF
%no-protection
Key-Type: eddsa
Key-Curve: Ed25519
Key-Usage: sign
Name-Real: $name
Name-Email: $email
Expire-Date: 0
%commit
EOF
  GNUPGHOME="$home" gpg --batch --pinentry-mode loopback --generate-key "$home/batch" >/dev/null 2>&1
  GNUPGHOME="$home" gpg --list-secret-keys --with-colons | awk -F: '$1=="fpr"{print $10; exit}'
}

FPR_DECOY="$(gen_test_key "$CASE_DIR/key-decoy" "Decoy Key" "decoy@example.com")"
FPR_CANAL="$(gen_test_key "$CASE_DIR/key-canal" "Canal Key" "canal@example.com")"
[[ -n $FPR_DECOY && -n $FPR_CANAL && $FPR_DECOY != "$FPR_CANAL" ]] \
  || die "no se pudieron generar las dos claves de prueba"
GNUPGHOME="$CASE_DIR/key-decoy" gpg --batch --export-secret-keys --armor "$FPR_DECOY" >"$CASE_DIR/decoy.asc"
GNUPGHOME="$CASE_DIR/key-canal" gpg --batch --export-secret-keys --armor "$FPR_CANAL" >"$CASE_DIR/canal.asc"
GNUPGHOME="$CASE_DIR/key-decoy" gpg --batch --export --armor "$FPR_DECOY" >"$CASE_DIR/decoy.pub"
GNUPGHOME="$CASE_DIR/key-canal" gpg --batch --export --armor "$FPR_CANAL" >"$CASE_DIR/canal.pub"

cat >"$CASE_DIR/bin/mkdir" <<EOF
#!/usr/bin/env bash
set -euo pipefail
"$REAL_MKDIR" "\$@"
for d in "\$@"; do
  case "\$d" in
    */gnupg)
      if [[ -n "\${PUBLICAR_TEST_DECOY_KEY:-}" ]]; then
        GNUPGHOME="\$d" gpg --batch --quiet --import "\$PUBLICAR_TEST_DECOY_KEY" >/dev/null 2>&1 || true
      fi
      ;;
  esac
done
EOF
chmod +x "$CASE_DIR/bin/mkdir"

cat >"$CASE_DIR/bin/git" <<EOF
#!/usr/bin/env bash
set -euo pipefail
args=("\$@")
if [[ "\${1:-}" == "clone" ]]; then
  dest="\${args[-1]}"
  url="\${args[-2]}"
  "$REAL_MKDIR" -p "\$dest"
  if [[ "\$url" == *omarchy-pkgs* ]]; then
    "$REAL_MKDIR" -p "\$dest/bin"
    cat >"\$dest/bin/publish-artifact" <<'PUBLISH'
#!/usr/bin/env bash
set -euo pipefail
dest="\$REMOTE/stable/x86_64"
/usr/bin/mkdir -p "\$dest"
echo db >"\$dest/omarchy.db"
echo files >"\$dest/omarchy.files"
PUBLISH
    chmod +x "\$dest/bin/publish-artifact"
  else
    "$REAL_GIT" init -q "\$dest"
    "$REAL_GIT" -C "\$dest" checkout -q -b gh-pages
    "$REAL_GIT" -C "\$dest" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
  fi
  exit 0
fi
if [[ "\$*" == *push* ]]; then
  repo=""
  i=0
  while [[ \$i -lt \${#args[@]} ]]; do
    if [[ "\${args[\$i]}" == "-C" ]]; then
      repo="\${args[\$i+1]}"
    fi
    i=\$((i + 1))
  done
  if [[ -n \$repo ]]; then
    "$REAL_MKDIR" -p "$CASE_DIR/captured"
    cp -a "\$repo/stable/x86_64/." "$CASE_DIR/captured/"
  fi
  exit 0
fi
exec "$REAL_GIT" "\$@"
EOF
chmod +x "$CASE_DIR/bin/git"

paquete_de_prueba "$CASE_DIR/work" con
(
  cd "$CASE_DIR/work"
  PATH="$CASE_DIR/bin:$PATH" \
    SSH_DEPLOY_KEY="fake-key" \
    GPG_PRIVATE_KEY="$(cat "$CASE_DIR/canal.asc")" \
    GPG_PASSPHRASE="" \
    PUBLICAR_TEST_DECOY_KEY="$CASE_DIR/decoy.asc" \
    bash "$PUB" demo-1.0.0-1-any.pkg.tar.zst >/dev/null
) || true

[[ -f $CASE_DIR/captured/omarchy.db.sig ]] || die "no se capturaron las firmas del canal"

"$REAL_MKDIR" -m 700 "$CASE_DIR/verify"
GNUPGHOME="$CASE_DIR/verify" gpg --batch --quiet --import \
  "$CASE_DIR/decoy.pub" "$CASE_DIR/canal.pub" >/dev/null 2>&1
for f in omarchy.db omarchy.files omarchy-personal.db omarchy-personal.files; do
  st="$(GNUPGHOME="$CASE_DIR/verify" gpg --batch --status-fd 1 \
    --verify "$CASE_DIR/captured/$f.sig" "$CASE_DIR/captured/$f" 2>/dev/null || true)"
  sig="$(printf '%s\n' "$st" | awk '/^\[GNUPG:\] VALIDSIG /{print $3; exit}')"
  [[ $sig == "$FPR_CANAL" ]] || die \
    "firma de $f con $sig; esperaba la huella importada $FPR_CANAL (señuelo $FPR_DECOY)"
done
echo 'ok   publicar.sh firma con la huella de GPG_PRIVATE_KEY aunque haya otra clave secreta'

rm -rf "$CASE_DIR"
echo 'test-publicar: todo bien'
