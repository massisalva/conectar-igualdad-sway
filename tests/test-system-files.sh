#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_ROOT="$(mktemp -d)"
trap 'rm -rf "$TEST_ROOT"' EXIT
fail() { printf '[FAIL] %s\n' "$*" >&2; exit 1; }
# shellcheck source=lib/system-files.sh
source "$ROOT_DIR/lib/system-files.sh"
system_files > "$TEST_ROOT/inventory"
python3 - "$ROOT_DIR" "$TEST_ROOT/inventory" <<'PY'
from pathlib import Path, PurePosixPath
import re, sys
root = Path(sys.argv[1])
rows = [line.split('|') for line in Path(sys.argv[2]).read_text().splitlines()]
assert rows, 'inventario vacío'
targets = set()
sources = set()
for row in rows:
    assert len(row) == 5, row
    group, kind, source, target, mode = row
    assert re.fullmatch(r'[a-z]+', group), row
    assert target.startswith(('/etc/', '/boot/')), row
    assert str(PurePosixPath(target)) == target and '..' not in PurePosixPath(target).parts, row
    assert not any(c in target for c in '*?[]\t\n'), row
    assert target not in targets, f'destino duplicado: {target}'
    targets.add(target)
    if kind == 'file':
        assert not source.startswith('/') and '..' not in PurePosixPath(source).parts, row
        assert (root / source).is_file(), f'origen ausente: {source}'
        assert re.fullmatch(r'[0-7]{3,4}|-', mode), row
        if target.startswith('/boot/'):
            assert mode == '-', f'/boot es vfat: sus permisos los fija el montaje: {row}'
        sources.add(source)
    else:
        assert kind == 'link' and source.startswith('/') and mode == '-', row
# Un archivo de sistema nuevo no debe quedar fuera del inventario por olvido.
expected = set()
for folder, patterns in {
    'polkit': ['*.rules'], 'sshd': ['*.conf'], 'sysctl': ['*.conf'],
    'samba': ['*.mount', '*.automount'], 'bootloader': ['*.conf'],
    'iwd': ['*.conf'], 'nftables': ['*.conf'], 'zram': ['*.conf'],
    'greetd': ['*.toml'],
}.items():
    for pattern in patterns:
        expected.update(str(p.relative_to(root)) for p in (root / folder).glob(pattern))
assert sources == expected, f'archivos fuera del inventario: {sources ^ expected}'
print('[OK] inventario válido, sin patrones ni duplicados, y completo')
PY

# Una sola entrada nueva debe alimentar instalación, rollback y verificación.
mini="$TEST_ROOT/repo"
mkdir -p "$mini"
cp "$ROOT_DIR/restore.sh" "$ROOT_DIR/check.sh" "$mini/"
cp -a "$ROOT_DIR/lib" "$ROOT_DIR/polkit" "$ROOT_DIR/iwd" "$mini/"
printf 'regla de prueba\n' > "$mini/polkit/48-inventory-test.rules"
python3 - "$mini/lib/system-files.sh" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1])
s = p.read_text()
s = s.replace('\nINVENTORY\n', '\npolkit|file|polkit/48-inventory-test.rules|/etc/polkit-1/rules.d/48-inventory-test.rules|640\nINVENTORY\n', 1)
p.write_text(s)
PY
HOME="$TEST_ROOT/home" bash "$mini/restore.sh" --no-user --no-yazi --polkit --dry-run -y > "$TEST_ROOT/install"
grep -Fq "sudo install -Dm640 $mini/polkit/48-inventory-test.rules /etc/polkit-1/rules.d/48-inventory-test.rules" "$TEST_ROOT/install" ||
  fail "la instalación no tomó origen, destino y modo del inventario"
mkdir -p "$TEST_ROOT/backup"
printf 'missing\t/etc/polkit-1/rules.d/48-inventory-test.rules\n' > "$TEST_ROOT/backup/manifest.tsv"
HOME="$TEST_ROOT/home" bash "$mini/restore.sh" --rollback "$TEST_ROOT/backup" --dry-run -y > "$TEST_ROOT/rollback"
grep -Fq 'sudo rm -f /etc/polkit-1/rules.d/48-inventory-test.rules' "$TEST_ROOT/rollback" ||
  fail "rollback no reconoció la entrada nueva"
(
  # shellcheck source=check.sh
  source "$mini/check.sh"
  check_same_system_file() { printf 'compare:%s|%s\n' "$1" "$2"; }
  stat() {
    case "${!#}" in
      */48-inventory-test.rules) printf '%s\n' "${TEST_INVENTORY_MODE:-640}" ;;
      *) printf '644\n' ;;
    esac
  }
  STRICT_SYSTEM=1
  check_polkit
  [ "$FAILS" -eq 0 ] || fail "check no usó los permisos del inventario"
  TEST_INVENTORY_MODE=666
  check_polkit
  [ "$FAILS" -eq 1 ] || fail "check no detectó permisos distintos a los del inventario"
) > "$TEST_ROOT/check"
grep -Fq "compare:$mini/polkit/48-inventory-test.rules|/etc/polkit-1/rules.d/48-inventory-test.rules" "$TEST_ROOT/check" ||
  fail "check no comparó la entrada nueva"
grep -Fq 'permisos de /etc/polkit-1/rules.d/48-inventory-test.rules: 640' "$TEST_ROOT/check" ||
  fail "check no verificó el modo de la entrada nueva"
printf '[OK] una entrada alimenta instalación, rollback y check sin listas paralelas\n'

# El enlace DNS también se instala desde el inventario sin copiar su destino.
HOME="$TEST_ROOT/home" bash "$mini/restore.sh" --no-user --no-yazi --iwd --dry-run -y > "$TEST_ROOT/dns"
grep -Fq 'sudo ln -sfn /run/systemd/resolve/stub-resolv.conf /etc/resolv.conf' "$TEST_ROOT/dns" ||
  fail "el enlace DNS no se instaló desde el inventario"
printf '[OK] instalación del enlace DNS desde el inventario\n' 

# Todos los instaladores deben emitir exactamente las operaciones inventariadas.
TEST_BOOT_UUID="$(sed -n 's/.*root=UUID=\([^[:space:]]*\).*/\1/p' "$ROOT_DIR/$(system_source_for /boot/loader/entries/arch.conf)")"
export TEST_BOOT_UUID
findmnt() { printf '%s\n' "$TEST_BOOT_UUID"; }
pacman() { return 0; }
export -f findmnt pacman
HOME="$TEST_ROOT/home" bash "$ROOT_DIR/restore.sh" --no-user --no-yazi \
  --polkit --bootloader --sshd --nftables --iwd --sysctl --zram --samba --greetd \
  --dry-run -y > "$TEST_ROOT/all-installs"
python3 - "$ROOT_DIR" "$TEST_ROOT/inventory" "$TEST_ROOT/all-installs" <<'PYTEST'
from pathlib import Path
import shlex, sys
root = Path(sys.argv[1])
expected = set()
for line in Path(sys.argv[2]).read_text().splitlines():
    group, kind, source, target, mode = line.split('|')
    if kind == 'file':
        expected.add(('install', '-Dm' + (mode if mode != '-' else '644'), str(root / source), target))
    else:
        expected.add(('ln', '-sfn', source, target))
actual = []
for line in Path(sys.argv[3]).read_text().splitlines():
    if line.startswith(('+ sudo install ', '+ sudo ln ')):
        actual.append(tuple(shlex.split(line)[2:]))
assert len(actual) == len(expected) and set(actual) == expected, (expected ^ set(actual), actual)
print('[OK] todos los instaladores respetan origen, destino, tipo y modo del inventario')
PYTEST

# Permisos: los fijados por el montaje no se miran, y lo ilegible avisa una sola vez.
(
  # shellcheck source=check.sh
  source "$ROOT_DIR/check.sh"
  check_same_system_file() { warn "no puedo verificar sin sudo: $2"; }
  stat() { return 1; }
  sudo_check() { return 1; }
  check_bootloader
  check_polkit
  printf 'WARNS=%s\n' "$WARNS"
) > "$TEST_ROOT/perms"
! grep -Fq 'permisos de /boot' "$TEST_ROOT/perms" || fail "check verificó permisos que fija el montaje de /boot"
! grep -Fq 'permisos de /etc/polkit' "$TEST_ROOT/perms" || fail "check avisó dos veces por un archivo ilegible"
grep -Fq "WARNS=$(system_files bootloader | wc -l | awk -v p="$(system_files polkit | wc -l)" '{print $1+p}')" "$TEST_ROOT/perms" ||
  fail "check no dio exactamente un aviso por archivo ilegible"
printf '[OK] permisos: sin chequear los de vfat y un solo aviso por archivo ilegible\n'

# H2 (2026-11-28): las reglas que autorizan sin contraseña exigen sesión local;
# sin subject.local, una sesión SSH (activa para logind) también pasaría.
for rule in "$ROOT_DIR"/polkit/*.rules; do
  grep -q 'polkit.Result.YES' "$rule" || continue
  grep -q 'subject\.local' "$rule" || fail "polkit: $(basename "$rule") autoriza sin exigir sesión local (H2)"
done
printf '[OK] polkit: las reglas sin contraseña exigen sesión local\n'

# greetd: sin entrada automática (el disco no está cifrado) y pasando por fish, que
# carga el entorno antes de lanzar Sway.
python3 - "$ROOT_DIR/greetd/config.toml" <<'PY'
import os, re, subprocess, sys, tempfile, tomllib
conf = tomllib.load(open(sys.argv[1], 'rb'))
assert 'initial_session' not in conf, 'greetd entraría sin pedir contraseña'
assert conf['terminal']['vt'] == 1, 'config.fish solo lanza Sway en la consola 1'
command = conf['default_session']['command']
assert conf['default_session']['user'] == 'greeter', conf
# greetd corre «exec <comando>»: se hace igual, con un tuigreet de mentira, para ver
# que después de cargar los 16 colores de verdad se llegue a abrir la pantalla.
with tempfile.TemporaryDirectory() as tmp:
    fake = os.path.join(tmp, 'tuigreet')
    with open(fake, 'w') as f:
        f.write('#!/bin/sh\nprintf "tuigreet\\n"; printf "%s\\n" "$@"\n')
    os.chmod(fake, 0o755)
    out = subprocess.run(['sh', '-c', 'exec ' + command], capture_output=True, text=True, check=True,
                         env={**os.environ, 'PATH': tmp + ':' + os.environ['PATH']}).stdout
colors, _, rest = out.partition('\x1b[2J')
args = rest.splitlines()
assert args and args[0] == 'tuigreet', 'greetd no llegaría a abrir tuigreet'
assert re.findall(r'\x1b\]P([0-9A-F])[0-9a-f]{6}', colors) == list('0123456789ABCDEF'), colors
assert args[args.index('--cmd') + 1] == 'fish -l', args
assert args[args.index('--sessions') + 1] == '/var/empty', args
print('[OK] greetd carga los colores, abre tuigreet, pide contraseña y entra por fish')
PY

printf 'Pruebas del inventario: OK\n'
