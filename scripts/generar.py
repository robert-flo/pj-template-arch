#!/usr/bin/env python3
"""Genera los archivos del hijo -arch desde plantillas/hijo/ y paquete.yml.

Solo corre en modo dependencia: PJ_RAIZ=<raíz del hijo> (la plantilla no tiene paquete.yml).
Idempotente: con la misma entrada produce los mismos bytes, y borra lo que generó antes y ya no
corresponde usando .pa/generados.txt. Falla si falta template_ref, si el pkgname es el del molde
o si hay claves de más (schema/paquete.schema.json); también falla con un marcador sin reemplazar.
"""
import json, os, pathlib, re, sys
import yaml

TPL = pathlib.Path(__file__).resolve().parent.parent
RAIZ = pathlib.Path(os.environ.get("PJ_RAIZ") or TPL).resolve()
MANIFIESTO = RAIZ / ".pa/generados.txt"
# Nombres reservados: el molde (paquete.yml de ejemplo de nuevo-hijo) y la propia plantilla.
MOLDES = ("molde", "pj-template-arch")

# Origen en plantillas/hijo → destino en el hijo. Espeja template-paths.txt.
GENERADOS = [
    ("Makefile", "Makefile"),
    ("pa", "pa"),
    ("gitignore", ".gitignore"),
    ("scripts", "scripts"),
    ("workflows/update-upstream.yml", ".github/workflows/update-upstream.yml"),
    ("workflows/ci.yml", ".github/workflows/ci.yml"),
    ("pj-template.yml", ".github/workflows/pj-template.yml"),
]
# Cualquier {{…}} que no sea ${{ … }} de GitHub Actions cuenta como marcador sin reemplazar.
MARCADOR_SUELTO = re.compile(r"(?<!\$)\{\{[^{}]+\}\}")


def die(msg):
    sys.exit(f"generar: {msg}")


def cargar_paquete():
    f = RAIZ / "paquete.yml"
    if not f.exists():
        die(f"falta paquete.yml en {RAIZ}: este script corre en la raíz de un hijo -arch")
    try:
        p = yaml.safe_load(f.read_text())
    except yaml.YAMLError as e:
        die(f"paquete.yml no es YAML válido: {e}")
    if not isinstance(p, dict):
        die("paquete.yml está vacío o no es un mapa")
    try:
        import jsonschema
    except ImportError:
        die("falta el módulo jsonschema (corré con el python de .pa/venv: ./pa trae el template primero)")
    esquema = json.loads((TPL / "schema/paquete.schema.json").read_text())
    err = []
    for e in sorted(jsonschema.Draft202012Validator(esquema).iter_errors(p), key=lambda e: list(e.absolute_path)):
        donde = "/".join(str(x) for x in e.absolute_path) or "(raíz)"
        err.append(f"{donde}: {e.message}")
    if p.get("pkgname") in MOLDES:
        err.append(f"pkgname: sigue siendo el del molde ({p['pkgname']}); poné el nombre del paquete")
    if err:
        die("paquete.yml no es válido:\n  - " + "\n  - ".join(err))
    p["canal"] = p.get("canal") or "stable"
    return p


def render(origen, vals):
    t = origen.read_text()
    for k, v in vals.items():
        t = t.replace("{{" + k + "}}", v)
    # Cualquier {{…}} suelto falla; los ${{ }} de GitHub Actions no cuentan (lookbehind (?<!\$)).
    sobran = sorted(set(MARCADOR_SUELTO.findall(t)))
    if sobran:
        die(f"{origen.relative_to(TPL)}: marcadores sin reemplazar {sobran}")
    return (t if t.endswith("\n") else t + "\n").encode()


def main():
    if RAIZ == TPL:
        die("exportá PJ_RAIZ=<raíz del hijo>: la plantilla no tiene paquete.yml")
    p = cargar_paquete()
    vals = {"pkgname": p["pkgname"], "fuente": p["fuente"], "canal": p["canal"]}
    salida = {}
    for origen, destino in GENERADOS:
        src = TPL / "plantillas/hijo" / origen
        files = [src] if src.is_file() else sorted(x for x in src.rglob("*") if x.is_file())
        for x in files:
            rel = destino if x == src else f"{destino}/{x.relative_to(src)}"
            modo = 0o755 if os.access(x, os.X_OK) else 0o644
            salida[rel] = (render(x, vals), modo)

    viejos = MANIFIESTO.read_text().split() if MANIFIESTO.exists() else []
    for v in viejos:
        if v not in salida and (RAIZ / v).exists():
            (RAIZ / v).unlink()
            print(f"borrado {v}")
    for ruta, (txt, modo) in salida.items():
        f = RAIZ / ruta
        f.parent.mkdir(parents=True, exist_ok=True)
        if not f.exists() or f.read_bytes() != txt:
            f.write_bytes(txt)
            print(f"escrito {ruta}")
        if (f.stat().st_mode & 0o777) != modo:
            f.chmod(modo)
    MANIFIESTO.parent.mkdir(parents=True, exist_ok=True)
    nuevo = "".join(f"{r}\n" for r in sorted(salida))
    if not MANIFIESTO.exists() or MANIFIESTO.read_text() != nuevo:
        MANIFIESTO.write_text(nuevo)


if __name__ == "__main__":
    main()
