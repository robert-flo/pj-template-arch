#!/usr/bin/env bash
# La cadena de sync de punta a punta, sin tocar GitHub:
#   - family.yml parsea, sin duplicados y todo hijo con activo booleano.
#   - notify-children.sh: --dry-run lista y sale 0; en modo real con un gh de mentira graba el
#     formato exacto del dispatch (event pj-template-sync, payload template_ref y rama), filtra
#     los dormidos y sobrevive a un despacho que falla; el resumen llega a GITHUB_STEP_SUMMARY.
#   - ci-sync.sh en modo dependencia, corrido real sobre un hijo: sube template_ref al SHA del
#     checkout de la plantilla, repone ./pa/Makefile/caller y pasa ./pa check.
#   - ci-pr.sh, corrido real sobre un repo git con origin local y gh de mentira: rama, commit y
#     push de sync, PR abierto y los viejos cerrados; sin cambios sale en limpio.
# set -u (no -e): cada paso cuenta sus fallas.
set -uo pipefail
export PA_TEST=1   # ci-sync corre ./pa check, que llama a check.sh: rompe la recursión.
T="$(cd "$(dirname "$0")/.." && pwd)"
fallas=0; ok(){ echo "ok   $*"; }; mal(){ echo "FALLA $*"; fallas=$((fallas+1)); }
PY="${PY:-$(bash "$T/scripts/py.sh")}"; export PY
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
tpl_sha="$(git -C "$T" rev-parse HEAD)"

# ---- family.yml ----
"$PY" - "$T" <<'PYEOF' && ok "family.yml: parsea, sin duplicados, todo hijo con activo booleano" || mal "family.yml inválido"
import sys, yaml
data = yaml.safe_load(open(f"{sys.argv[1]}/family.yml"))
hijos = data.get("hijos") or []
assert hijos, "family.yml sin hijos"
repos = [h.get("repo") if isinstance(h, dict) else h for h in hijos]
assert all(repos), "un hijo sin repo"
assert len(repos) == len(set(repos)), "hijos duplicados"
for h in hijos:
    assert isinstance(h, dict) and isinstance(h.get("activo"), bool), f"{h} sin activo booleano"
    assert str(h["repo"]).startswith("robert-flo/"), f"{h['repo']} sin dueño"
PYEOF

# ---- gh de mentira: graba los args y responde según las variables ----
mkdir -p "$tmp/bin"
cat > "$tmp/bin/gh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${GH_STUB_LOG:?}"
case "$*" in
  *dispatches*) exit "${GH_STUB_DISPATCH_RC:-0}" ;;
esac
case "$1 $2" in
  "pr create") echo "https://github.com/ejemplo/repo/pull/99" ;;
  "pr list") [ -n "${GH_STUB_PR_LIST:-}" ] && echo "$GH_STUB_PR_LIST" || true ;;
  *) : ;;
esac
STUB
chmod +x "$tmp/bin/gh"
cat > "$tmp/fam.yml" <<'YML'
hijos:
  - repo: robert-flo/activo-arch
    activo: true
  - repo: robert-flo/dormido-arch
    activo: false
YML

# ---- notify-children.sh --dry-run con family.yml real: lista y sale 0 ----
if out="$(bash "$T/scripts/notify-children.sh" --dry-run "$tpl_sha" main)"; then
  n="$(printf '%s' "$out" | grep -c 'dormido (activo: false)')"
  [ "$n" -eq 4 ] && grep -q "Resumen: 12 hijos, 8 activos, 4 dormidos" <<< "$out" \
    && grep -qF "ravn-webapps-arch: despacharía pj-template-sync" <<< "$out" \
    && grep -qF "ravn-trio-arch: despacharía pj-template-sync" <<< "$out" \
    && grep -qF "ravn-git-bare-clone-arch: despacharía pj-template-sync" <<< "$out" \
    && grep -qF "ravn-sessionizer-arch: despacharía pj-template-sync" <<< "$out" \
    && grep -qF "ravn-home-niri-arch: despacharía pj-template-sync" <<< "$out" \
    && grep -qF "ravn-home-common-arch: despacharía pj-template-sync" <<< "$out" \
    && grep -qF "pj-domina-rf-git-setup-arch: despacharía pj-template-sync" <<< "$out" \
    && grep -qF "pj-domina-rf-shared_dir-arch: despacharía pj-template-sync" <<< "$out" \
    && grep -qF "rf-arch: dormido (activo: false)" <<< "$out" \
    && grep -qF "kaku-board-arch: dormido (activo: false)" <<< "$out" \
    && grep -qF "openboard-arch: dormido (activo: false)" <<< "$out" \
    && grep -qF "kaku-herdr-arch: dormido (activo: false)" <<< "$out" \
    && ok "dry-run lista family.yml: 8 activos y 4 dormidos (rf-arch, kaku-board-arch, openboard-arch y kaku-herdr-arch)" \
    || mal "dry-run de family.yml real: $n dormidos listados"
else
  mal "dry-run de notify-children falló"
fi

# ---- modo real con gh de mentira: formato del dispatch y filtro de dormidos ----
export GH_STUB_LOG="$tmp/gh.log" PATH="$tmp/bin:$PATH"
# dry-run con hijos activos de mentira: los activos se listan como despacho y los dormidos no.
if out="$(FAMILY_YML="$tmp/fam.yml" bash "$T/scripts/notify-children.sh" --dry-run "$tpl_sha" main)"; then
  grep -qF "activo-arch: despacharía pj-template-sync (template_ref=$tpl_sha, rama=main)" <<< "$out" \
    && grep -qF "dormido-arch: dormido" <<< "$out" \
    && ok "dry-run separa activos (despacharía) de dormidos" || mal "dry-run no separa activos de dormidos"
else
  mal "dry-run con fam.yml de mentira falló"
fi
if out="$(FAMILY_YML="$tmp/fam.yml" bash "$T/scripts/notify-children.sh" 1111111111111111111111111111111111111111 rama_test)"; then
  ok "notify-children en modo real sale 0 con gh de mentira"
else
  mal "notify-children real falló (rc != 0)"
fi
grep -q "repos/robert-flo/activo-arch/dispatches" "$tmp/gh.log" && ok "despacha al activo" || mal "no despachó al activo"
grep -q "event_type=pj-template-sync" "$tmp/gh.log" && ok "evento pj-template-sync" || mal "evento equivocado: $(grep dispatches "$tmp/gh.log")"
grep -q "client_payload\[template_ref\]=1111111111111111111111111111111111111111" "$tmp/gh.log" && ok "payload lleva template_ref" || mal "payload sin template_ref"
grep -q "client_payload\[rama\]=rama_test" "$tmp/gh.log" && ok "payload lleva rama" || mal "payload sin rama"
! grep -q "dormido-arch/dispatches" "$tmp/gh.log" && ok "no despacha al dormido" || mal "despachó al dormido"
grep -q "dormido (activo: false)" <<< "$out" && ok "el dormido va al resumen" || mal "el dormido no está en el resumen"

# ---- despacho que falla: avisa y el run sigue ----
if out="$(GH_STUB_DISPATCH_RC=1 FAMILY_YML="$tmp/fam.yml" bash "$T/scripts/notify-children.sh" "$tpl_sha" main)"; then
  grep -q "::warning::no pude despachar" <<< "$out" && ok "falla de despacho avisa y no tumba el run" || mal "falla de despacho sin aviso"
else
  mal "notify-children se cayó con un despacho que falla"
fi

# ---- GITHUB_STEP_SUMMARY recibe el resumen ----
GITHUB_STEP_SUMMARY="$tmp/summary.md" FAMILY_YML="$tmp/fam.yml" bash "$T/scripts/notify-children.sh" --dry-run "$tpl_sha" main >/dev/null \
  && grep -q "Resumen:" "$tmp/summary.md" && ok "el resumen llega a GITHUB_STEP_SUMMARY" || mal "GITHUB_STEP_SUMMARY sin resumen"

# ---- ci-sync.sh en modo dependencia, corrido real ----
export TPL_ROOT="$T"
source "$T/tests/lib.sh"
h="$tmp/hijo-sync"
if armar_hijo "$h"; then
  if (cd "$h" && GITHUB_ENV="$tmp/env" bash "$T/scripts/ci-sync.sh" "$T" > "$tmp/ci-sync.log" 2>&1); then
    actual="$(sed -nE 's/^template_ref:[[:space:]]*["'"'"']?([0-9a-f]{40}).*$/\1/p' "$h/paquete.yml")"
    [ "$actual" = "$tpl_sha" ] && ok "ci-sync sube template_ref al SHA del checkout de la plantilla" \
      || mal "ci-sync dejó template_ref en ${actual:-<vacío>}, esperaba $tpl_sha"
    cmp -s "$h/pa" "$T/plantillas/hijo/pa" && cmp -s "$h/Makefile" "$T/plantillas/hijo/Makefile" \
      && ok "ci-sync repone pa y Makefile desde la plantilla" || mal "ci-sync no repuso pa/Makefile"
    grep -qF "TITULO=pj-template-arch: template_ref → ${tpl_sha:0:12}" "$tmp/env" \
      && grep -qF "MENSAJE=chore(pj-template-arch): template_ref 111111111111 → ${tpl_sha:0:12}" "$tmp/env" \
      && ok "ci-sync escribe TITULO y MENSAJE para el PR" || mal "TITULO/MENSAJE incompletos: $(cat "$tmp/env" 2>/dev/null)"
  else
    tail -25 "$tmp/ci-sync.log"; mal "ci-sync falló en modo dependencia"
  fi
else
  mal "el hijo de prueba de ci-sync no se armó"
fi
# Un hijo sin ./pa ni paquete.yml falla con mensaje claro (ni dependencia ni molde).
if (cd "$tmp" && GITHUB_ENV="$tmp/env2" bash "$T/scripts/ci-sync.sh" "$T" > "$tmp/ci-sync-bad.log" 2>&1); then
  mal "ci-sync aceptó un repo sin ./pa ni template_ref"
else
  grep -q "ni modo dependencia" "$tmp/ci-sync-bad.log" && ok "ci-sync rechaza un repo que no es hijo ni molde" || mal "ci-sync falló sin el mensaje claro"
fi

# ---- ci-pr.sh, corrido real sobre un repo git con origin local y gh de mentira ----
git init -q --bare "$tmp/origin.git"
h2="$tmp/hijo-pr"; git init -q -b main "$h2"
( cd "$h2" && git config user.name "Roberto Flores" && git config user.email "25asab015@ujmd.edu.sv" \
  && echo uno > archivo.txt && git add -A && git commit -qm init && git remote add origin "$tmp/origin.git" )
if (cd "$h2" && bash "$T/scripts/ci-pr.sh" > "$tmp/ci-pr-vacio.log" 2>&1); then
  grep -q "Sin cambios." "$tmp/ci-pr-vacio.log" && ok "ci-pr sale en limpio sin cambios" || mal "ci-pr sin cambios no dijo Sin cambios"
else
  mal "ci-pr falló sin cambios"
fi

# Guard GITHUB_ENV (issue #19): sin variable o vacía → sale !=0 con mensaje claro.
git init -q --bare "$tmp/origin-guard.git"
hg="$tmp/hijo-guard"; git init -q -b main "$hg"
( cd "$hg" && git config user.name "Roberto Flores" && git config user.email "25asab015@ujmd.edu.sv" \
  && echo uno > a.txt && git add -A && git commit -qm init && git remote add origin "$tmp/origin-guard.git" \
  && echo dos >> a.txt )
if out="$(cd "$hg" && env -u GITHUB_ENV MENSAJE="chore(pj-template-arch): sync" \
      TITULO="pj-template-arch: sync" bash "$T/scripts/ci-pr.sh" 2>&1)"; then
  mal "ci-pr aceptó correr sin GITHUB_ENV"
else
  grep -q 'GITHUB_ENV' <<< "$out" \
    && ok "ci-pr sin GITHUB_ENV sale !=0 mencionando GITHUB_ENV" \
    || mal "ci-pr sin GITHUB_ENV falló sin mencionar GITHUB_ENV: $out"
fi
if out="$(cd "$hg" && GITHUB_ENV='' MENSAJE="chore(pj-template-arch): sync" \
      TITULO="pj-template-arch: sync" bash "$T/scripts/ci-pr.sh" 2>&1)"; then
  mal "ci-pr aceptó GITHUB_ENV vacío"
else
  grep -q 'GITHUB_ENV' <<< "$out" \
    && ok "ci-pr con GITHUB_ENV vacío sale !=0 mencionando GITHUB_ENV" \
    || mal "ci-pr GITHUB_ENV vacío falló sin mencionar GITHUB_ENV: $out"
fi

( cd "$h2" && echo dos >> archivo.txt )
if (cd "$h2" && GITHUB_ENV="$tmp/ci-pr.env" GH_STUB_PR_LIST=7 GITHUB_RUN_ID=4242 \
      MENSAJE="chore(pj-template-arch): sync de prueba" \
      TITULO="pj-template-arch: sync de prueba" bash "$T/scripts/ci-pr.sh" > "$tmp/ci-pr.log" 2>&1); then
  grep -q "PR: https://github.com/ejemplo/repo/pull/99" "$tmp/ci-pr.log" && ok "ci-pr abre el PR de sync" || mal "ci-pr no abrió PR: $(cat "$tmp/ci-pr.log")"
  git -C "$h2" rev-parse --verify -q pj-template-arch/sync-4242 >/dev/null && ok "ci-pr crea la rama sync con GITHUB_RUN_ID" || mal "no quedó la rama pj-template-arch/sync-4242"
  [ "$(git -C "$h2" log -1 --format=%s pj-template-arch/sync-4242)" = "chore(pj-template-arch): sync de prueba" ] \
    && ok "el commit de sync lleva MENSAJE como asunto" || mal "asunto del commit de sync equivocado"
  git -C "$tmp/origin.git" rev-parse --verify -q "refs/heads/pj-template-arch/sync-4242" >/dev/null \
    && ok "ci-pr empuja la rama a origin" || mal "la rama no llegó a origin"
  grep -q "^pr close 7" "$tmp/gh.log" && ok "ci-pr cierra los PR de sync viejos" || mal "no cerró el PR viejo: $(grep pr close "$tmp/gh.log" || echo nada)"
else
  tail -20 "$tmp/ci-pr.log"; mal "ci-pr falló con cambios"
fi

# ---- los workflows y el caller quedan bien atados ----
grep -qF 'uses: robert-flo/pj-template-arch/.github/workflows/pj-sync.yml@main' "$T/plantillas/hijo/pj-template.yml" \
  && ok "el caller llama al pj-sync real de la plantilla" || mal "el caller no llama a pj-sync.yml@main"
grep -qF 'types: [pj-template-sync]' "$T/plantillas/hijo/pj-template.yml" \
  && ok "el caller escucha el evento pj-template-sync" || mal "el caller escucha otro evento"
grep -qF "github.event.client_payload.template_ref || 'main'" "$T/plantillas/hijo/pj-template.yml" \
  && ok "el caller pasa el SHA del payload a pj-sync" || mal "el caller no pasa el SHA del payload"
grep -qF 'bash "$tpl/scripts/ci-sync.sh"' "$T/.github/workflows/pj-sync.yml" \
  && grep -qF 'ci-pr.sh' "$T/.github/workflows/pj-sync.yml" \
  && ok "pj-sync corre ci-sync y ci-pr" || mal "pj-sync no corre los scripts de sync"
grep -qF 'PJ_TEMPLATE_TOKEN' "$T/.github/workflows/pj-sync.yml" \
  && grep -qF 'PJ_TEMPLATE_TOKEN' "$T/.github/workflows/notify-children.yml" \
  && ok "los workflows referencian PJ_TEMPLATE_TOKEN" || mal "falta la referencia a PJ_TEMPLATE_TOKEN"
grep -qF '"family.yml"' "$T/.github/workflows/notify-children.yml" \
  && ok "notify-children vigila family.yml" || mal "el filtro de paths no incluye family.yml"

[ "$fallas" -eq 0 ] && echo "test-sync: todo bien" || { echo "test-sync: $fallas fallas"; exit 1; }
