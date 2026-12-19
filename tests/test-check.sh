#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"

fail_test() {
  printf '[FAIL] %s\n' "$*" >&2
  exit 1
}

health_case() (
  local scenario="$1"
  # Cargar funciones no debe ejecutar ninguna comprobación del equipo real.
  source "$ROOT_DIR/check.sh"
  STRICT_SYSTEM=1
  systemctl() {
    if [ "${1:-}" = --user ]; then
      case "$scenario" in
        failed-queries) printf 'error\n'; return 1 ;;
        unhealthy) printf 'user-broken.service loaded failed failed UserTest\n' ;;
        *) return 0 ;;
      esac
      return
    fi
    case "$scenario" in
      failed-queries) return 1 ;;
      unhealthy) printf 'broken.service loaded failed failed Test\n' ;;
      *) return 0 ;;
    esac
  }
  sudo_check() {
    [ "$scenario" != no-privileges ] || return 1
    case "$1" in
      true) return 0 ;;
      journalctl)
        case "$scenario" in
          failed-queries) return 1 ;;
          unhealthy) printf '%s\n' '{"MESSAGE":"Error con stack\\nsegunda línea"}' '{"MESSAGE":"Otro error"}' ;;
          *) return 0 ;;
        esac
        ;;
      smartctl) printf 'SMART overall-health self-assessment test result: PASSED\n' ;;
      *) return 1 ;;
    esac
  }
  ss() { printf 'LISTEN 0 128 127.0.0.1:22 0.0.0.0:*\n'; }
  findmnt() { printf '/dev/test1\n'; }
  lsblk() { printf 'test\n'; }
  check_system_health
  printf 'TOTAL_FAILS=%s TOTAL_WARNS=%s\n' "$FAILS" "$WARNS"
)

out="$(health_case failed-queries)"
grep -Fq '[FAIL] no pude consultar las unidades' <<< "$out" || fail_test "check no detectó el fallo de systemctl"
grep -Fq '[FAIL] no pude consultar el journal' <<< "$out" || fail_test "check no detectó el fallo de journalctl"
if grep -Eq '\[OK\] (sin unidades|journal)' <<< "$out"; then
  fail_test "check dio un resultado saludable con consultas fallidas"
fi
grep -Fq 'TOTAL_FAILS=3 TOTAL_WARNS=0' <<< "$out" || fail_test "check no contó las consultas fallidas"
printf '[OK] consultas fallidas no se confunden con resultados vacíos\n'

out="$(health_case healthy)"
grep -Fq '[OK] sin unidades de sistema fallidas' <<< "$out" || fail_test "check rechazó una lista vacía válida de unidades"
grep -Fq '[OK] sin unidades de usuario fallidas' <<< "$out" || fail_test "check rechazó una lista vacía válida de unidades de usuario"
grep -Fq '[OK] journal del arranque sin errores' <<< "$out" || fail_test "check rechazó un journal vacío válido"
grep -Fq 'TOTAL_FAILS=0 TOTAL_WARNS=0' <<< "$out" || fail_test "check reportó errores en el caso saludable"
printf '[OK] consultas correctas y vacías conservan el resultado saludable\n'

out="$(health_case unhealthy)"
grep -Fq '[FAIL] 1 unidades de sistema fallidas' <<< "$out" || fail_test "check no contó la unidad fallida"
grep -Fq '[FAIL] 1 unidades de usuario fallidas' <<< "$out" || fail_test "check no contó la unidad de usuario fallida"
grep -Fq '[WARN] 2 entradas de error en el journal' <<< "$out" || fail_test "check no contó eventos JSON individuales"
grep -Fq 'TOTAL_FAILS=2 TOTAL_WARNS=1' <<< "$out" || fail_test "check no contabilizó los problemas reales"
printf '[OK] unidades fallidas y errores JSON se contabilizan correctamente\n'

out="$(health_case no-privileges)"
grep -Fq '[FAIL] no puedo verificar el journal completo sin sudo' <<< "$out" || fail_test "check aceptó una vista parcial del journal"
! grep -Fq '[OK] journal' <<< "$out" || fail_test "check certificó el journal sin acceso completo"
printf '[OK] journal sin privilegios no se certifica como completo\n'

# Sin swapon, set -u debe permitir que el diagnóstico continúe.
(
  source "$ROOT_DIR/check.sh"
  has_cmd() { [ "$1" != swapon ] && command -v "$1" >/dev/null 2>&1; }
  check_zram >/dev/null
  printf '[OK] diagnóstico de zram tolera que falte swapon\n'
)

# Luz nocturna: encendida, apagada a mano, fallida y sin instalar se distinguen.
nightlight_case() (
  local case_load="$1" case_state="$2"
  source "$ROOT_DIR/check.sh"
  systemctl() {
    case "$*" in
      *LoadState*) printf '%s\n' "$case_load" ;;
      *is-active*) printf '%s\n' "$case_state"; [ "$case_state" = active ] ;;
    esac
  }
  check_nightlight
  printf 'TOTAL_FAILS=%s TOTAL_WARNS=%s\n' "$FAILS" "$WARNS"
)
out="$(nightlight_case loaded active)"
grep -Fq '[OK] luz nocturna encendida' <<< "$out" || fail_test "check no reconoció la luz nocturna encendida"
out="$(nightlight_case loaded inactive)"
grep -Fq '[OK] luz nocturna apagada a mano' <<< "$out" || fail_test "check marcó como problema la luz nocturna apagada a propósito"
grep -Fq 'TOTAL_FAILS=0 TOTAL_WARNS=0' <<< "$out" || fail_test "check contó la luz nocturna apagada como problema"
out="$(nightlight_case loaded failed)"
grep -Fq '[FAIL] wlsunset.service falló' <<< "$out" || fail_test "check no detectó wlsunset fallido"
out="$(nightlight_case not-found inactive)"
grep -Fq '[FAIL] wlsunset.service no está instalado' <<< "$out" || fail_test "check confundió una unidad ausente con la luz apagada"
printf '[OK] luz nocturna: encendida, apagada a mano, fallida y ausente se distinguen\n'

# H7b: sin acceso a systemd, --system no certifica nftables.
nft_case() (
  local strict="$1"
  source "$ROOT_DIR/check.sh"
  STRICT_SYSTEM="$strict"
  check_same_system_file() { :; }
  has_cmd() { return 0; }
  systemctl() {
    case "$1" in
      show) return 0 ;;
      is-enabled) printf 'Failed to connect to system scope bus\n'; return 1 ;;
    esac
  }
  check_nftables
)
out="$(nft_case 1)"
grep -Fq '[FAIL] no puedo verificar nftables por permisos del entorno' <<< "$out" || \
  fail_test "--system certificó nftables sin poder verificarlo"
out="$(nft_case 0)"
grep -Fq '[WARN] no puedo verificar nftables por permisos del entorno' <<< "$out" || \
  fail_test "en modo normal, nftables sin verificar no quedó como aviso"
printf '[OK] --system no certifica lo que no pudo verificar\n'

# H7a: la comparación con upstream dice que es contra la copia local.
(
  source "$ROOT_DIR/check.sh"
  repo_tmp="$(mktemp -d)"
  trap 'rm -rf "$repo_tmp"' EXIT
  git init -q --bare "$repo_tmp/remoto.git"
  git clone -q "$repo_tmp/remoto.git" "$repo_tmp/clon" 2>/dev/null
  git -C "$repo_tmp/clon" -c user.name=t -c user.email=t@t commit -q --allow-empty -m inicial
  git -C "$repo_tmp/clon" push -q origin HEAD 2>/dev/null
  git -C "$repo_tmp/clon" branch -q --set-upstream-to=origin/HEAD 2>/dev/null ||
    git -C "$repo_tmp/clon" branch -q --set-upstream-to="origin/$(git -C "$repo_tmp/clon" branch --show-current)"
  ROOT_DIR="$repo_tmp/clon"
  out="$(check_repo_state)"
  grep -Fq 'copia local de la referencia' <<< "$out" || fail_test "check afirmó sincronización sin aclarar que no consultó el servidor"
  ! grep -Fq 'sincronizado' <<< "$out" || fail_test "check sigue diciendo sincronizado"
)
printf '[OK] el estado del repo aclara que compara con la copia local\n'

# A1: UPower tiene que estar habilitado y activo.
power_case() (
  local case_enabled="$1" case_active="$2" strict="$3"
  source "$ROOT_DIR/check.sh"
  STRICT_SYSTEM="$strict"
  systemctl() {
    case "$1" in
      is-enabled) printf '%s\n' "$case_enabled"; [ "$case_enabled" = enabled ] ;;
      is-active) printf '%s\n' "$case_active"; [ "$case_active" = active ] ;;
    esac
  }
  check_power
)
grep -Fq '[OK] UPower habilitado y activo' <<< "$(power_case enabled active 0)" || fail_test "check no reconoció UPower activo"
grep -Fq '[WARN] UPower disabled/inactive' <<< "$(power_case disabled inactive 0)" || fail_test "check no avisó UPower deshabilitado"
grep -Fq '[FAIL] UPower disabled/inactive' <<< "$(power_case disabled inactive 1)" || fail_test "--system aceptó UPower deshabilitado"
grep -Fq '[WARN] no puedo verificar upower.service por permisos del entorno' <<< "$(power_case enabled 'Failed to connect to system scope bus' 0)" || fail_test "check confundió falta de bus en is-active con UPower caído"
grep -Fq '[FAIL] no puedo verificar upower.service por permisos del entorno' <<< "$(power_case enabled 'Failed to connect to system scope bus' 1)" || fail_test "--system aceptó upower sin acceso al bus"
grep -Fq '[FAIL] no puedo verificar upower.service por permisos del entorno' <<< "$(power_case 'Operation not permitted' inactive 1)" || fail_test "--system aceptó upower sin permisos en is-enabled"
printf '[OK] check controla que UPower actúe con batería crítica\n'

# greetd es opcional; si está activo, tiene que haber con qué entrar.
greetd_case() (  # paquetes estado-greetd estado-getty
  local pkgs="$1" case_greetd="$2" case_getty="$3"
  source "$ROOT_DIR/check.sh"
  STRICT_SYSTEM=1
  check_system_group() { :; }
  pacman() { [[ " $pkgs " == *" $2 "* ]]; }
  systemctl() { case "$2" in greetd.service) printf '%s\n' "$case_greetd" ;; *) printf '%s\n' "$case_getty" ;; esac; }
  check_greetd
)
! grep -Fq '[FAIL]' <<< "$(greetd_case '' not-found enabled)" || fail_test "check exigió greetd, que es opcional"
! grep -Fq '[FAIL]' <<< "$(greetd_case 'greetd greetd-tuigreet' disabled enabled)" || fail_test "check exigió activar greetd"
! grep -Fq '[FAIL]' <<< "$(greetd_case 'greetd greetd-tuigreet' enabled enabled)" || fail_test "check rechazó greetd activo"
grep -Fq '[FAIL] greetd habilitado pero falta greetd-tuigreet' <<< "$(greetd_case greetd enabled enabled)" || fail_test "check no avisó que falta tuigreet"
grep -Fq '[FAIL] getty@tty1 disabled' <<< "$(greetd_case 'greetd greetd-tuigreet' enabled disabled)" || fail_test "check no avisó que falta el login de respaldo"
printf '[OK] check trata a greetd como opcional y cuida el login de respaldo\n'

# PyRadio reescribe Icon= en su .desktop: check.sh lo tolera solo ahí y solo
# en esa línea (auditoría 2026-11-28).
(
  source "$ROOT_DIR/check.sh"
  d="$(mktemp -d)"
  trap 'rm -rf "$d"' EXIT
  mkdir -p "$d/repo" "$d/vivo"
  printf '[Desktop Entry]\nName=PyRadio\nIcon=pyradio\n' > "$d/repo/pyradio.desktop"
  printf '[Desktop Entry]\nName=PyRadio\nIcon=/home/x/.local/share/pyradio/pyradio.png\n' > "$d/vivo/pyradio.desktop"
  grep -q '^\[OK\]' <<< "$(check_same_file "$d/repo/pyradio.desktop" "$d/vivo/pyradio.desktop")" ||
    fail_test "check marcó pyradio.desktop por la línea Icon= que reescribe PyRadio"
  printf '[Desktop Entry]\nName=Otra\nIcon=pyradio\n' > "$d/vivo/pyradio.desktop"
  grep -q 'difiere de repo' <<< "$(check_same_file "$d/repo/pyradio.desktop" "$d/vivo/pyradio.desktop")" ||
    fail_test "check toleró en pyradio.desktop un cambio que no es Icon="
  cp "$d/repo/pyradio.desktop" "$d/repo/otro.desktop"
  printf '[Desktop Entry]\nName=PyRadio\nIcon=otra\n' > "$d/vivo/otro.desktop"
  grep -q 'difiere de repo' <<< "$(check_same_file "$d/repo/otro.desktop" "$d/vivo/otro.desktop")" ||
    fail_test "check toleró Icon= en un .desktop que no es el de PyRadio"
)
printf '[OK] check tolera solo el Icon= que PyRadio reescribe en su .desktop\n'

# Auditoría 2026-12-19 (2.5): check_iwd controla is-active sin abortar bajo set -e,
# check_nftables exige que el oneshot haya corrido y que @trusted_lan_ipv4 esté en la regla,
# y check_same_system_file distingue archivo ausente en carpeta legible.
(
  source "$ROOT_DIR/check.sh"
  STRICT_SYSTEM=1
  check_system_group() { :; }
  pacman() { return 1; }
  systemctl() {
    case "$1" in
      is-enabled) printf 'enabled\n'; return 0 ;;
      is-active) printf 'inactive\n'; return 3 ;;
    esac
  }
  out="$(check_iwd)"
  grep -Fq '[FAIL] iwd.service no está habilitado/activo' <<< "$out" ||
    fail_test "check_iwd no detectó servicio inactivo"
)
printf '[OK] check_iwd verifica estado activo sin abortar bajo set -e\n'

(
  source "$ROOT_DIR/check.sh"
  STRICT_SYSTEM=1
  check_system_group() { :; }
  has_cmd() { return 0; }
  sudo_check() { return 1; }
  systemctl() {
    printf 'ActiveState=inactive\nSubState=dead\nResult=success\nUnitFileState=enabled\nExecMainStartTimestampMonotonic=0\n'
  }
  out="$(check_nftables)"
  grep -Fq '[FAIL] nftables no está aplicado o habilitado' <<< "$out" ||
    fail_test "check_nftables certificó una unidad oneshot nunca iniciada"
)
(
  source "$ROOT_DIR/check.sh"
  STRICT_SYSTEM=1
  check_system_group() { :; }
  has_cmd() { return 0; }
  systemctl() {
    printf 'ActiveState=inactive\nSubState=dead\nResult=success\nUnitFileState=enabled\nExecMainStartTimestampMonotonic=12345\n'
  }
  sudo_check() {
    case "$1" in
      true) return 0 ;;
      nft) printf 'table inet filter {\n  set trusted_lan_ipv4 { elements = { 192.168.1.0/24 } }\n  chain input { type filter hook input priority 0; policy drop;\n    tcp dport 22 accept\n  }\n  chain forward { type filter hook forward priority 0; policy drop; }\n  chain output { type filter hook output priority 0; policy accept; }\n}\n' ;;
    esac
  }
  out="$(check_nftables)"
  grep -Fq '[FAIL] nftables vivo no confirma: SSH permitido solo desde LAN confiable' <<< "$out" ||
    fail_test "check_nftables aceptó puerto 22 abierto sin @trusted_lan_ipv4"
)
printf '[OK] check_nftables exige ejecución real y origen @trusted_lan_ipv4\n'

(
  source "$ROOT_DIR/check.sh"
  d="$(mktemp -d)"
  trap 'rm -rf "$d"' EXIT
  printf 'x\n' > "$d/repo"
  out="$(check_same_system_file "$d/repo" "$d/ausente" fail)"
  grep -Fq "[FAIL] falta activo: $d/ausente" <<< "$out" ||
    fail_test "check_same_system_file no distinguió archivo faltante en carpeta legible: $out"
)
printf '[OK] check_same_system_file distingue archivo ausente de falta de permisos\n'

(
  source "$ROOT_DIR/check.sh"
  d="$(mktemp -d)"
  trap 'rm -rf "$d"' EXIT
  mkdir -p "$d/.local/bin"
  ln -s "$d/inexistente" "$d/.local/bin/roto"
  HOME="$d"
  out="$(check_managed_bin_extras)"
  grep -Fq "[WARN] enlace simbólico roto en ~/.local/bin: $d/.local/bin/roto" <<< "$out" ||
    fail_test "check_managed_bin_extras no detectó enlace simbólico roto: $out"
)
printf '[OK] check_managed_bin_extras detecta enlaces simbólicos rotos\n'

printf 'Pruebas de check: OK\n'
