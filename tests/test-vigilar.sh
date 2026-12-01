#!/usr/bin/env bash
# Vigilar-hijos sin red (issue #13): clasificación con gh de mentira (repos -arch, secretos e
# issues), family.yml real, guardia de token, apertura/edición/cierre del issue único con título
# exacto, y aserción estática del workflow y del Makefile (con mutación del cron).
set -uo pipefail
T="$(cd "$(dirname "$0")/.." && pwd)"
fallas=0; ok(){ echo "ok   $*"; }; mal(){ echo "FALLA $*"; fallas=$((fallas+1)); }
PY="${PY:-$(bash "$T/scripts/py.sh")}"; export PY
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin"

# ---- family.yml real: parsea, sin duplicados, todo hijo con activo booleano ----
"$PY" - "$T" <<'PYEOF' && ok "family.yml: parsea, sin duplicados, todo hijo con activo booleano" || mal "family.yml inválido"
import sys, yaml
data = yaml.safe_load(open(sys.argv[1] + "/family.yml"))
hijos = data.get("hijos") or []
assert hijos, "family.yml sin hijos"
repos = []
for h in hijos:
    assert isinstance(h, dict) and h.get("repo") and isinstance(h.get("activo"), bool), f"{h} sin repo o activo"
    assert h["repo"].startswith("robert-flo/"), f"{h['repo']} sin dueño"
    repos.append(h["repo"])
assert len(repos) == len(set(repos)), "hijos duplicados"
PYEOF

# ---- gh de mentira: repos -arch, secretos por repo, issues ----
cat > "$tmp/bin/gh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${GH_STUB_LOG:?}"
sub="$1"; shift
case "$sub" in
  api)
    p="$1"
    case "$p" in
      /user/repos*) echo "$GH_STUB_ARCH_REPOS" | tr ' ' '\n' | grep . ;;
      repos/*/actions/secrets*)
        r="$(printf '%s' "$p" | sed -E 's#^repos/([^/]+/[^/]+)/actions/secrets.*#\1#')"
        v="GH_STUB_SECRETS_$(printf '%s' "$r" | tr 'a-z/-' 'A-Z_')"
        env | grep "^$v=" | cut -d= -f2- | tr ' ' '\n' | grep . ;;
      repos/*)
        r="$(printf '%s' "$p" | sed -E 's#^repos/([^/]+/[^/]+).*#\1#')"
        case " ${GH_STUB_MISSING_REPOS:-} " in *" $r "*) exit 1 ;; esac ;;
      *) exit 0 ;;
    esac ;;
  repo)
    if [ -n "${GH_STUB_CLONE_SRC:-}" ]; then cp -a "$GH_STUB_CLONE_SRC" "$3"; else exit 1; fi ;;
  issue)
    op="$1"; shift
    case "$op" in
      list) if [ -n "${GH_STUB_ISSUE_NUMBER:-}" ]; then printf '[{"number": %s, "title": "%s"}]' "$GH_STUB_ISSUE_NUMBER" "${GH_STUB_ISSUE_TITLE:-}" ; else echo '[]'; fi ;;
      create|edit)
        while [ $# -gt 0 ]; do
          [ "$1" = "--body-file" ] && [ -n "${GH_STUB_BODY_OUT:-}" ] && cp "$2" "$GH_STUB_BODY_OUT"
          shift
        done
        echo "https://github.com/ejemplo/repo/issues/99" ;;
      *) : ;;
    esac ;;
  *) : ;;
esac
STUB
chmod +x "$tmp/bin/gh"
export TPL_ROOT="$T"
source "$T/tests/lib.sh"

cat > "$tmp/fam.yml" <<'YML'
hijos:
  - repo: robert-flo/ok-arch
    activo: true
  - repo: robert-flo/sin-gpg-arch
    activo: true
  - repo: robert-flo/sin-repo-arch
    activo: true
  - repo: robert-flo/dormido-arch
    activo: false
YML

correr(){ # $1 = archivo de log del gh de mentira; el resto pasa por el entorno
  GH_STUB_LOG="$1" PATH="$tmp/bin:$PATH" bash "$T/scripts/vigilar-hijos.sh"
}

# 1. sin token: mensaje claro y rc 1
if err="$( ( env -u GH_TOKEN -u PJ_TEMPLATE_TOKEN bash "$T/scripts/vigilar-hijos.sh" ) 2>&1 )"; then
  mal "sin token el script debía fallar"
else
  grep -q 'falta PJ_TEMPLATE_TOKEN' <<<"$err" && ok "sin token: mensaje claro y rc 1" || mal "sin token el mensaje no nombra el secreto: $err"
fi

# 2. clasificación completa, offline (los clones fallan: la deriva cuenta "?" y no estorba)
export GH_TOKEN="t"
export GH_STUB_ARCH_REPOS="ok-arch sin-gpg-arch sin-repo-arch dormido-arch pj-template-arch extra-arch"
export GH_STUB_SECRETS_ROBERT_FLO_OK_ARCH="SSH_DEPLOY_KEY GPG_PRIVATE_KEY GPG_PASSPHRASE"
export GH_STUB_SECRETS_ROBERT_FLO_SIN_GPG_ARCH="SSH_DEPLOY_KEY"
export GH_STUB_MISSING_REPOS="robert-flo/sin-repo-arch"
export FAMILY_YML="$tmp/fam.yml"
out="$(correr "$tmp/log-clasif.log")"; rc=$?
[ "$rc" = 0 ] && ok "vigilar termina 0 con la familia de mentira" || mal "vigilar terminó $rc"
for esperado in \
  'ok-arch` ok (los 3 secretos)' \
  'sin-gpg-arch` sin secretos: faltan GPG_PRIVATE_KEY GPG_PASSPHRASE' \
  'sin-repo-arch` pendiente de migrar (el repo no existe todavía)' \
  'dormido-arch` pendiente de migrar (activo: false)' \
  'extra-arch` es un repo -arch que no está en family.yml' ; do
  grep -qF "$esperado" <<<"$out" && ok "clasifica: $esperado" || mal "no apareció: $esperado"
done
grep -qF '\`pj-template-arch\`' <<<"$out" && mal "la plantilla propia quedó clasificada" || ok "la plantilla propia no se marca sin registrar"
GITHUB_STEP_SUMMARY="$tmp/summary.md" correr "$tmp/log2.log" >/dev/null 2>&1
grep -q '## Familia -arch' "$tmp/summary.md" && grep -q 'Pendientes de migrar' "$tmp/summary.md" \
  && ok "el resumen llega a GITHUB_STEP_SUMMARY" || mal "GITHUB_STEP_SUMMARY sin resumen"

# 3. el issue único se abre con el título exacto y el cuerpo lleva los estados
export GITHUB_REPOSITORY="robert-flo/pj-template-arch"
export GH_STUB_BODY_OUT="$tmp/body.md"
correr "$tmp/log-crear.log" >/dev/null 2>&1
grep -qF 'issue create -R robert-flo/pj-template-arch --title hijos sin registrar o sin secret' "$tmp/log-crear.log" \
  && ok "abre el issue único con el título exacto" || mal "no abrió el issue: $(grep 'issue create' "$tmp/log-crear.log" || echo nada)"
grep -q 'extra-arch' "$tmp/body.md" && grep -q 'Pendientes de migrar' "$tmp/body.md" \
  && ok "el cuerpo del issue lleva problemas y pendientes" || mal "el cuerpo del issue está incompleto"
grep -q 'Hijos con deriva' "$tmp/body.md" && ok "el cuerpo del issue lleva el informe de deriva" || mal "el cuerpo no lleva deriva"

# 4. issue existente con el título exacto: edita; con otro título: abre uno nuevo
export GH_STUB_ISSUE_NUMBER=7
export GH_STUB_ISSUE_TITLE="hijos sin registrar o sin secret"
correr "$tmp/log-editar.log" >/dev/null 2>&1
grep -q 'issue edit 7' "$tmp/log-editar.log" && ok "edita el issue existente" || mal "no editó: $(grep 'issue' "$tmp/log-editar.log" || echo nada)"
export GH_STUB_ISSUE_TITLE="otro tema"
correr "$tmp/log-titulo-mal.log" >/dev/null 2>&1
grep -q 'issue create' "$tmp/log-titulo-mal.log" && ! grep -q 'issue edit' "$tmp/log-titulo-mal.log" \
  && ok "un issue con otro título no cuenta: abre el suyo" || mal "el título no se matcheó exacto"

# 5. todo en orden: cierra el issue (fixture limpio al 100 %)
limpio="$tmp/limpio-arch"
armar_hijo "$limpio" >/dev/null || { echo "FALLA el fixture limpio no se armó"; exit 1; }
export GH_STUB_CLONE_SRC="$limpio"
export GH_STUB_ARCH_REPOS="ok-arch pj-template-arch"
export GH_STUB_SECRETS_ROBERT_FLO_OK_ARCH="SSH_DEPLOY_KEY GPG_PRIVATE_KEY GPG_PASSPHRASE"
unset GH_STUB_MISSING_REPOS GH_STUB_BODY_OUT
printf 'hijos:\n  - repo: robert-flo/ok-arch\n    activo: true\n' > "$tmp/fam-ok.yml"
export FAMILY_YML="$tmp/fam-ok.yml"
export GH_STUB_ISSUE_NUMBER=5
export GH_STUB_ISSUE_TITLE="hijos sin registrar o sin secret"
correr "$tmp/log-cerrar.log" >/dev/null 2>&1
grep -q 'issue close 5' "$tmp/log-cerrar.log" && ! grep -qE 'issue (create|edit)' "$tmp/log-cerrar.log" \
  && ok "todo en orden: cierra el issue y no abre nada" || mal "no cerró: $(grep 'issue' "$tmp/log-cerrar.log" || echo nada)"

# 6. estático: workflow, Makefile y el título en el script; la mutación del cron muerde
unset GH_TOKEN GITHUB_REPOSITORY GH_STUB_ISSUE_NUMBER GH_STUB_ISSUE_TITLE GH_STUB_ARCH_REPOS GH_STUB_SECRETS_ROBERT_FLO_OK_ARCH FAMILY_YML
"$PY" - "$T" <<'PYEOF' && ok "el workflow dispara diario, a mano y con family.yml; usa los dos tokens" || mal "workflow incorrecto"
import sys, yaml
wf = yaml.safe_load(open(sys.argv[1] + "/.github/workflows/vigilar-hijos.yml"))
on = wf.get(True) or {}
assert "schedule" in on and on["schedule"] and on["schedule"][0]["cron"], "falta el cron diario"
assert "workflow_dispatch" in on, "falta workflow_dispatch"
assert on["push"]["branches"] == ["main"] and "family.yml" in on["push"]["paths"], "el push no filtra family.yml"
assert wf["permissions"] == {"contents": "read", "issues": "write"}, "permisos incorrectos"
j = wf["jobs"]["vigilar"]
paso = [s for s in j["steps"] if s.get("run")][0]
assert paso["run"] == "bash scripts/vigilar-hijos.sh", "el YAML no debe duplicar lógica"
assert paso["env"]["GH_TOKEN"] == "${{ secrets.PJ_TEMPLATE_TOKEN }}", "la API debe ir con PJ_TEMPLATE_TOKEN"
assert paso["env"]["ISSUES_TOKEN"] == "${{ github.token }}", "los issues deben ir con github.token"
PYEOF
mut="$tmp/mutado.yml"
"$PY" - "$T" "$mut" <<'PYEOF'
import sys, yaml
wf = yaml.safe_load(open(sys.argv[1] + "/.github/workflows/vigilar-hijos.yml"))
del (wf.get(True) or {})["schedule"]
open(sys.argv[2], "w").write(yaml.safe_dump(wf))
PYEOF
if "$PY" - "$mut" <<'PYEOF2' 2>/dev/null
import sys, yaml
wf = yaml.safe_load(open(sys.argv[1]))
on = wf.get(True) or {}
sys.exit(0 if on.get("schedule") else 1)
PYEOF2
then
  mal "la mutación del cron no muerde"
else
  ok "la aserción del cron muerde (mutación sin schedule)"
fi
grep -qF 'TITULO="hijos sin registrar o sin secret"' "$T/scripts/vigilar-hijos.sh" \
  && ok "el script lleva el título exacto del issue" || mal "el título del issue no está en el script"
grep -q '^deriva:' "$T/Makefile" && grep -q '^vigilar:' "$T/Makefile" \
  && ok "el Makefile tiene los targets deriva y vigilar" || mal "faltan targets en el Makefile"

[ "$fallas" -eq 0 ] && echo "test-vigilar: todo bien" || { echo "test-vigilar: $fallas fallas"; exit 1; }
