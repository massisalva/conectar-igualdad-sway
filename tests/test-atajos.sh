#!/usr/bin/env bash
# La guía (shortcut-help) y los atajos de Sway tienen que decir lo mismo: falla si
# hay teclas repetidas, un atajo sin documentar o uno documentado que no existe.
set -euo pipefail
ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
python3 - "${1:-$ROOT_DIR/home/.config/sway/config.d}" "${2:-$ROOT_DIR/home/.local/bin/shortcut-help}" <<'PY'
import glob, re, sys

conf_dir, help_file = sys.argv[1:]
NAMES = {"enter": "return", "espacio": "space", "supr": "delete", "-": "minus",
         "super": "$mod", "←": "left", "→": "right", "↑": "up", "↓": "down"}
ARROWS = ["left", "right", "up", "down"]


def combo(parts):
    parts = [NAMES.get(p.strip().lower(), p.strip().lower()) for p in parts]
    return "+".join(sorted(parts[:-1]) + [parts[-1]])


errors, binds = [], set()
for path in sorted(glob.glob(conf_dir + "/*.conf")):
    mode = False
    for line in open(path, encoding="utf-8"):
        if re.match(r"\s*mode\s+\S+\s*\{", line):
            mode = True
        elif mode and line.strip() == "}":
            mode = False
        m = re.match(r"\s*bindsym\s+((?:--\S+\s+)*)(\S+)\s+\S", line)
        # Los modos propios y las teclas multimedia no se comparan.
        if not m or mode or m[2].startswith("XF86") or m[2] == "Caps_Lock":
            continue
        key = combo(m[2].split("+"))
        if key in binds:
            errors.append(f"tecla repetida: {key}")
        binds.add(key)

documented = set()
for text in re.findall(r"'((?:Super|Ctrl|Alt|Shift|Print)\b[^']*)'", open(help_file, encoding="utf-8").read()):
    keys = re.split(r"\s{2,}", text)[0].split(" + ")
    last = keys[-1]
    if last == "flechas":
        ends = ARROWS
    elif re.fullmatch(r"\d–\d", last):
        ends = [str(n) for n in range(int(last[0]), int(last[2]) + 1)]
    elif " " in last:
        ends = last.split()
    else:
        ends = [last]
    for end in ends:
        key = combo(keys[:-1] + [end])
        if key in documented:
            errors.append(f"repetida en la guía: {key}")
        documented.add(key)

errors += [f"falta en la guía: {k}" for k in sorted(binds - documented)]
errors += [f"la guía muestra un atajo que no existe: {k}" for k in sorted(documented - binds)]
if not binds:
    errors.append("no encontré atajos")
for e in errors:
    print("[FAIL]", e, file=sys.stderr)
if errors:
    sys.exit(1)
print(f"[OK] {len(binds)} atajos, sin repetidos y todos en la guía")
PY
