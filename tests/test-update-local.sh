#!/usr/bin/env bash
# Comportamiento del flujo local de update-upstream (plantillas/hijo/scripts/update-local.sh),
# al estilo de ravn-webapps-arch: con upstream sin cambios NO corre update_package.sh; con
# cambio sí, y le pasa UPSTREAM_VERSION y ARCHIVE_SHA256 tomados de la salida de check_upstream.sh.
set -euo pipefail

die() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CASE_DIR=""

new_case() {
  CASE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/pj-template-arch-test.XXXXXX")"
  mkdir "$CASE_DIR/scripts"
  cp "$REPO_ROOT/plantillas/hijo/scripts/update-local.sh" "$CASE_DIR/scripts/"
}

stub_check() {
  cat > "$CASE_DIR/scripts/check_upstream.sh"
  chmod +x "$CASE_DIR/scripts/check_upstream.sh"
}

stub_update_package() {
  cat > "$CASE_DIR/scripts/update_package.sh"
  chmod +x "$CASE_DIR/scripts/update_package.sh"
}

# Caso 1: changed=false no debe invocar update_package.sh.
new_case
stub_check <<'STUB'
#!/usr/bin/env bash
echo 'changed=false'
echo 'upstream_tag=v1.1.8'
echo 'upstream_version=1.1.8'
STUB
stub_update_package <<'STUB'
#!/usr/bin/env bash
die 'update_package.sh should not run when nothing changed'
STUB
(cd "$CASE_DIR" && scripts/update-local.sh > /dev/null) || die 'unchanged upstream failed update-local.sh'

# Caso 2: changed=true corre update_package.sh con las variables del check.
new_case
stub_check <<'STUB'
#!/usr/bin/env bash
echo 'changed=true'
echo 'upstream_tag=v1.2.0'
echo 'upstream_version=1.2.0'
echo 'archive_sha256=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'
STUB
stub_update_package <<'STUB'
#!/usr/bin/env bash
[[ $UPSTREAM_VERSION == 1.2.0 ]] || { echo "FAIL: bad UPSTREAM_VERSION: $UPSTREAM_VERSION" >&2; exit 1; }
[[ $ARCHIVE_SHA256 == aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ]] || { echo 'FAIL: bad ARCHIVE_SHA256' >&2; exit 1; }
STUB
(cd "$CASE_DIR" && scripts/update-local.sh > /dev/null) || die 'changed upstream failed update-local.sh'

# Caso 3: check_upstream.sh que muere deja morir al flujo (set -e, sin tragarse el error).
new_case
stub_check <<'STUB'
#!/usr/bin/env bash
echo 'ERROR: no stable vN.N tag found in upstream: <empty>' >&2
exit 1
STUB
stub_update_package <<'STUB'
#!/usr/bin/env bash
die 'update_package.sh should not run when check fails'
STUB
(cd "$CASE_DIR" && scripts/update-local.sh > /dev/null 2>&1) && die 'a failed check_upstream did not fail update-local.sh'

echo 'test-update-local: todo bien'
