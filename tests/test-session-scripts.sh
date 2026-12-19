#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_ROOT="$(mktemp -d)"

# Esperas de suspend-if-no-audio lanzadas por este test (no las de la sesión
# real, que corren desde ~/.local/bin). Los zombies no cuentan: donde PID 1 no
# los cosecha (contenedores), un proceso muerto sigue figurando en /proc.
SUSPEND_REAL="$(realpath -- "$ROOT_DIR/home/.local/bin/suspend-if-no-audio")"
alive() {
  [ -r "/proc/$1/status" ] && ! grep -q '^State:[[:space:]]*Z' "/proc/$1/status" 2>/dev/null
}
test_waiters() {
  local dir pid cmd
  for dir in /proc/[0-9]*; do
    pid="${dir#/proc/}"
    cmd="$(tr '\0' ' ' 2>/dev/null < "$dir/cmdline")" || continue
    case "$cmd" in *"$SUSPEND_REAL --wait"*) ;; *) continue ;; esac
    alive "$pid" && printf '%s\n' "$pid"
  done
  return 0
}
# Red de seguridad (H1, 2026-11-20): una espera que sobreviva al test, al
# borrarse los comandos falsos, usaría pactl y systemctl reales y podría
# suspender el equipo con el usuario presente.
kill_test_waiters() {
  local pid
  for pid in $(test_waiters); do kill "$pid" 2>/dev/null || true; done
}
trap 'kill_test_waiters; rm -rf "$TEST_ROOT"' EXIT
mkdir -p "$TEST_ROOT/bin"
export PATH="$TEST_ROOT/bin:$PATH"
export HOME="$TEST_ROOT/home" XDG_CACHE_HOME="$TEST_ROOT/cache"
export TEST_LOG="$TEST_ROOT/log"
export XDG_STATE_HOME="$TEST_ROOT/state"
export WAYLAND_DISPLAY=wayland-test SWAYSOCK="$TEST_ROOT/sway.sock"
export DBUS_SESSION_BUS_ADDRESS=unix:path=/test
export XDG_RUNTIME_DIR="$TEST_ROOT/run"
# Que no se cuele el historial real (fish lo exporta desde H3, 2026-11-20).
unset CLIPHIST_DB_PATH
mkdir -p "$XDG_RUNTIME_DIR"

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

cat > "$TEST_ROOT/bin/pactl" <<'EOF'
#!/usr/bin/env bash
[ -z "${AUDIO_CASE_FILE:-}" ] || AUDIO_CASE="$(cat "$AUDIO_CASE_FILE")"
case "$AUDIO_CASE" in
  active) printf '    Corked: no\n' ;;
  inactive) printf '    Corked: yes\n' ;;
  failed) exit 1 ;;
esac
EOF
cat > "$TEST_ROOT/bin/systemctl" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$TEST_LOG"
case "$*" in
  *is-active*) exit "${SYSTEMCTL_ACTIVE:-0}" ;;
esac
exit "${SYSTEMCTL_STATUS:-0}"
EOF
cat > "$TEST_ROOT/bin/dbus-update-activation-environment" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
cat > "$TEST_ROOT/bin/swaymsg" <<'EOF'
#!/usr/bin/env bash
exit "${SWAY_STATUS:-0}"
EOF
cat > "$TEST_ROOT/bin/logger" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
cat > "$TEST_ROOT/bin/notify-send" <<'EOF'
#!/usr/bin/env bash
printf 'notify: %s\n' "$*" >> "$TEST_LOG"
EOF
cat > "$TEST_ROOT/bin/cliphist" <<'EOF'
#!/usr/bin/env bash
printf 'cliphist-db: %s\n' "${CLIPHIST_DB_PATH:-}" >> "$TEST_LOG"
case "$1" in
  list)
    [ "${CLIP_CASE:-}" != empty ] || { echo 'opening db: please store something first' >&2; exit 1; }
    printf '1\ttexto\n' ;;
  decode) exit 1 ;;
esac
EOF
cat > "$TEST_ROOT/bin/fuzzel" <<'EOF'
#!/usr/bin/env bash
cat
EOF
cat > "$TEST_ROOT/bin/wl-copy" <<'EOF'
#!/usr/bin/env bash
cat >/dev/null
EOF
cat > "$TEST_ROOT/bin/pgrep" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
cat > "$TEST_ROOT/bin/systemd-run" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
chmod +x "$TEST_ROOT/bin/"*

for audio_case in active inactive failed; do
  : > "$TEST_LOG"
  status=0
  AUDIO_CASE="$audio_case" SUSPEND_AUDIO_INTERVAL=3600 bash "$ROOT_DIR/home/.local/bin/suspend-if-no-audio" || status=$?
  bash "$ROOT_DIR/home/.local/bin/suspend-if-no-audio" --cancel
  case "$audio_case" in
    active) [ ! -s "$TEST_LOG" ] || fail "suspendió con audio activo" ;;
    inactive) grep -qx 'suspend' "$TEST_LOG" || fail "no suspendió sin audio" ;;
    failed)
      [ "$status" -ne 0 ] || fail "no informó el fallo de pactl"
      [ ! -s "$TEST_LOG" ] || fail "suspendió sin poder consultar el audio"
      ;;
  esac
done
printf 'OK suspensión distingue audio activo, inactivo y consulta fallida\n'

# A2: con audio, la espera queda aparte (swayidle -w no se bloquea) y suspende
# cuando termina el audio; el resume de swayidle la cancela.
wait_for() {  # condición, hasta 5 s
  for _ in $(seq 50); do eval "$1" && return 0; sleep 0.1; done
  return 1
}
SUSPEND="$ROOT_DIR/home/.local/bin/suspend-if-no-audio"
export AUDIO_CASE_FILE="$TEST_ROOT/audio" SUSPEND_AUDIO_INTERVAL=0.2
printf 'active\n' > "$AUDIO_CASE_FILE"
: > "$TEST_LOG"
started=$SECONDS
timeout 5 bash "$SUSPEND" || fail "la espera de audio bloqueó a swayidle o falló"
[ $((SECONDS - started)) -lt 3 ] || fail "suspend-if-no-audio no volvió enseguida con audio activo"
wait_for '[ -s "$XDG_RUNTIME_DIR/suspend-if-no-audio.pid" ]' || fail "no quedó una espera en segundo plano"
! grep -qx suspend "$TEST_LOG" || fail "suspendió con audio activo"
printf 'inactive\n' > "$AUDIO_CASE_FILE"
wait_for 'grep -qx suspend "$TEST_LOG"' || fail "no suspendió cuando terminó el audio"
wait_for '[ ! -e "$XDG_RUNTIME_DIR/suspend-if-no-audio.pid" ]' || fail "la espera no se limpió al suspender"
printf 'OK suspensión espera a que termine el audio sin bloquear a swayidle\n'

printf 'active\n' > "$AUDIO_CASE_FILE"
: > "$TEST_LOG"
bash "$SUSPEND"
wait_for '[ -s "$XDG_RUNTIME_DIR/suspend-if-no-audio.pid" ]' || fail "no quedó una espera en segundo plano"
waiter="$(cat "$XDG_RUNTIME_DIR/suspend-if-no-audio.pid")"
bash "$SUSPEND" --cancel
wait_for "! alive $waiter" || fail "--cancel no terminó la espera"
printf 'inactive\n' > "$AUDIO_CASE_FILE"
sleep 0.6
! grep -qx suspend "$TEST_LOG" || fail "suspendió después de que el usuario volvió"
grep -Fq 'suspend-if-no-audio --cancel' "$ROOT_DIR/home/.local/bin/start-idle" || fail "start-idle no cancela la espera al volver"
unset AUDIO_CASE_FILE SUSPEND_AUDIO_INTERVAL
printf 'OK volver a usar el equipo cancela la suspensión pendiente\n'

# H1 (2026-11-20): --cancel llega antes de que la espera alcance a anotar su
# PID. En la Conectar pasaba 1 de cada 200 veces; acá un setsid falso demora el
# arranque de la espera para que pase siempre. La espera no debe suspender.
export AUDIO_CASE_FILE="$TEST_ROOT/audio" SUSPEND_AUDIO_INTERVAL=0.2
printf 'active\n' > "$AUDIO_CASE_FILE"
: > "$TEST_LOG"
(
  real_setsid="$(command -v setsid)"
  mkdir -p "$TEST_ROOT/slow-bin"
  printf '%s\n' '#!/usr/bin/env bash' '[ "$1" != -f ] || shift' \
    "( sleep 0.2; exec $real_setsid -f \"\$@\" ) </dev/null >/dev/null 2>&1 &" > "$TEST_ROOT/slow-bin/setsid"
  chmod +x "$TEST_ROOT/slow-bin/setsid"
  export PATH="$TEST_ROOT/slow-bin:$PATH"
  for _ in $(seq 5); do
    bash "$SUSPEND"
    bash "$SUSPEND" --cancel
  done
)
printf 'inactive\n' > "$AUDIO_CASE_FILE"
sleep 0.8
! grep -qx suspend "$TEST_LOG" || fail "suspendió aunque --cancel llegó antes de que la espera arrancara"
wait_for '[ -z "$(test_waiters)" ]' || fail "--cancel temprano dejó esperas vivas"
printf 'OK cancelar antes de que la espera arranque no deja esperas vivas\n'

# --cancel también mata el sleep en curso (no queda huérfano hasta 60 s).
export SUSPEND_AUDIO_INTERVAL=3600
printf 'active\n' > "$AUDIO_CASE_FILE"
bash "$SUSPEND"
wait_for '[ -s "$XDG_RUNTIME_DIR/suspend-if-no-audio.pid" ]' || fail "no quedó una espera en segundo plano"
waiter="$(cat "$XDG_RUNTIME_DIR/suspend-if-no-audio.pid")"
child_of() {  # PID del hijo de $1, si tiene
  local stat pid ppid
  for stat in /proc/[0-9]*/stat; do
    read -r pid _ _ ppid _ 2>/dev/null < "$stat" || continue
    [ "$ppid" = "$1" ] && alive "$pid" && { printf '%s\n' "$pid"; return 0; }
  done
  return 1
}
sleeper=""
wait_for 'sleeper="$(child_of "$waiter")"' || fail "la espera no lanzó su sleep"
bash "$SUSPEND" --cancel
wait_for "! alive $sleeper" || fail "--cancel dejó huérfano el sleep de la espera"
printf 'OK cancelar no deja el sleep huérfano\n'

# Una espera cuyo turno ya no es el vigente no suspende.
export SUSPEND_AUDIO_INTERVAL=0.2
printf 'active\n' > "$AUDIO_CASE_FILE"
: > "$TEST_LOG"
bash "$SUSPEND"
wait_for '[ -s "$XDG_RUNTIME_DIR/suspend-if-no-audio.pid" ]' || fail "no quedó una espera en segundo plano"
printf 'otro\n' > "$XDG_RUNTIME_DIR/suspend-if-no-audio.token"
printf 'inactive\n' > "$AUDIO_CASE_FILE"
wait_for '[ -z "$(test_waiters)" ]' || fail "una espera sin turno vigente siguió viva"
! grep -qx suspend "$TEST_LOG" || fail "una espera sin turno vigente suspendió"
rm -f "$XDG_RUNTIME_DIR/suspend-if-no-audio.token"
# Una espera atrasada cuyo turno ya venció no debe pisar ni borrar el PID de otra nueva.
printf 'turno-nuevo\n' > "$XDG_RUNTIME_DIR/suspend-if-no-audio.token"
printf '999999\n' > "$XDG_RUNTIME_DIR/suspend-if-no-audio.pid"
bash "$SUSPEND" --wait turno-viejo
[ "$(cat "$XDG_RUNTIME_DIR/suspend-if-no-audio.pid" 2>/dev/null)" = 999999 ] ||
  fail "una espera atrasada pisó o borró el PID de la espera vigente"
rm -f "$XDG_RUNTIME_DIR/suspend-if-no-audio.token" "$XDG_RUNTIME_DIR/suspend-if-no-audio.pid"
grep -Eq 'before-sleep .*suspend-if-no-audio --cancel' "$ROOT_DIR/home/.local/bin/start-idle" ||
  fail "start-idle no cancela la espera antes de suspender"
unset AUDIO_CASE_FILE SUSPEND_AUDIO_INTERVAL
printf 'OK la espera solo suspende con su turno vigente\n'

# A1: avisos de batería baja, una vez por nivel y de nuevo tras cargar.
battery_at() {  # capacidad estado
  mkdir -p "$TEST_ROOT/power/BAT0"
  printf '%s\n' "$1" > "$TEST_ROOT/power/BAT0/capacity"
  printf '%s\n' "$2" > "$TEST_ROOT/power/BAT0/status"
  BATTERY_SYSFS_DIR="$TEST_ROOT/power" bash "$ROOT_DIR/home/.local/bin/waybar-battery" >/dev/null
}
: > "$TEST_LOG"
battery_at 50 Discharging
! grep -q '^notify:' "$TEST_LOG" || fail "avisó con batería suficiente"
battery_at 9 Discharging
battery_at 8 Discharging
[ "$(grep -c 'Batería baja' "$TEST_LOG")" = 1 ] || fail "el aviso del 10 % no salió una sola vez"
battery_at 4 Discharging
battery_at 3 Discharging
[ "$(grep -c 'Batería crítica' "$TEST_LOG")" = 1 ] || fail "el aviso del 5 % no salió una sola vez"
grep -q -- '-u critical' < <(grep 'Batería crítica' "$TEST_LOG") || fail "el aviso del 5 % no es crítico"
battery_at 9 Discharging
[ "$(grep -c 'Batería baja' "$TEST_LOG")" = 1 ] || fail "volvió a avisar el 10 % después del 5 %"
battery_at 20 Charging
battery_at 9 Discharging
[ "$(grep -c 'Batería baja' "$TEST_LOG")" = 2 ] || fail "no volvió a avisar después de cargar"
printf 'OK batería: un aviso al 10 %%, uno crítico al 5 %% y de nuevo tras cargar\n'

for sway_status in 0 1; do
  : > "$TEST_LOG"
  status=0
  SWAY_STATUS="$sway_status" bash "$ROOT_DIR/home/.local/bin/sway-autostart" || status=$?
  [ "$status" -eq "$sway_status" ] || fail "se perdió el resultado de la suscripción IPC"
  grep -qx -- '--user --no-block stop sway-session.target' "$TEST_LOG" ||
    fail "quedaron servicios activos después del cierre del socket"
  grep -qx -- '--user unset-environment WAYLAND_DISPLAY SWAYSOCK' "$TEST_LOG" ||
    fail "sway-autostart no limpió WAYLAND_DISPLAY/SWAYSOCK al cerrar"
done
printf 'OK sesión limpia sus servicios tanto al cerrar como al fallar el IPC\n'

: > "$TEST_LOG"
if bash "$ROOT_DIR/home/.local/bin/clipboard-menu" >/dev/null 2>&1; then
  fail "portapapeles informó éxito al fallar decode"
fi
! grep -q 'Copiado al portapapeles' "$TEST_LOG" || fail "portapapeles notificó éxito después de un error"
! grep -q '^wl-copy' "$TEST_LOG" || fail "portapapeles pisó wl-copy cuando falló decode"
printf 'OK portapapeles propaga errores al decodificar sin vaciar wl-copy\n'

: > "$TEST_LOG"
if SYSTEMCTL_ACTIVE=3 SYSTEMCTL_STATUS=1 bash "$ROOT_DIR/home/.local/bin/nightlight-mode" --toggle >/dev/null 2>&1; then
  fail "luz nocturna informó éxito al fallar systemctl start"
fi
grep -q -- '--user start wlsunset.service' "$TEST_LOG" || fail "luz nocturna no intentó iniciar wlsunset"
! grep -q 'Filtro activado' "$TEST_LOG" || fail "luz nocturna notificó éxito después de un error"
grep -q 'No pude activar el filtro' "$TEST_LOG" || fail "luz nocturna no avisó el fallo al iniciar"
printf 'OK luz nocturna propaga y avisa errores al iniciar\n'

: > "$TEST_LOG"
CLIP_CASE=empty bash "$ROOT_DIR/home/.local/bin/clipboard-menu" >/dev/null 2>&1 ||
  fail "portapapeles falló con el historial recién creado"
grep -q 'vacío' "$TEST_LOG" || fail "portapapeles no avisó que el historial está vacío"
grep -qx "cliphist-db: $XDG_RUNTIME_DIR/cliphist/db" "$TEST_LOG" ||
  fail "portapapeles: el menú no usa el historial en RAM"
printf 'OK portapapeles avisa con el historial recién creado\n'

# M1: si el monitor de udev se corta, disk-notify termina con error para que
# systemd lo relance (Restart=on-failure).
printf '%s\n' '#!/usr/bin/env bash' "printf 'ACTION=add\\nDEVNAME=/dev/no-existe\\n\\n'" > "$TEST_ROOT/bin/udevadm"
chmod +x "$TEST_ROOT/bin/udevadm"
status=0
timeout 10 bash "$ROOT_DIR/home/.local/bin/disk-notify" 2>/dev/null || status=$?
[ "$status" -ne 124 ] || fail "disk-notify no terminó cuando se cortó el monitor"
[ "$status" -ne 0 ] || fail "disk-notify terminó sin error: systemd no lo relanzaría"
grep -qx 'Restart=on-failure' "$ROOT_DIR/home/.config/systemd/user/disk-notify.service" ||
  fail "disk-notify.service no se relanza ante fallas"
printf 'OK disk-notify termina con error si se corta el monitor, y systemd lo relanza\n'

# M3: el historial del portapapeles no se acumula en el disco entre sesiones.
unit="$ROOT_DIR/home/.config/systemd/user/sway-cliphist.service"
grep -qx 'ExecStartPre=/usr/bin/cliphist wipe' "$unit" || fail "el portapapeles no se vacía al iniciar la sesión"
grep -Eq '^ExecStart=.*cliphist -max-items [0-9]+ store$' "$unit" || fail "el historial del portapapeles no tiene límite"
grep -qx 'Environment=CLIPHIST_DB_PATH=%t/cliphist/db' "$unit" ||
  fail "portapapeles: el historial no vive en RAM (H3)"
grep -Fq 'set -gx CLIPHIST_DB_PATH "$XDG_RUNTIME_DIR/cliphist/db"' "$ROOT_DIR/home/.config/fish/config.fish" ||
  fail "portapapeles: fish no apunta al historial en RAM"
printf 'OK portapapeles: en RAM, se vacía al iniciar sesión y tiene límite\n'

# B4: al arrancar, disk-notify olvida las marcas de discos que ya no están.
mkdir -p "$XDG_RUNTIME_DIR/disk-notify"
touch "$XDG_RUNTIME_DIR/disk-notify/no-existe-sdq.added"
timeout 10 bash "$ROOT_DIR/home/.local/bin/disk-notify" 2>/dev/null || true
[ ! -e "$XDG_RUNTIME_DIR/disk-notify/no-existe-sdq.added" ] || fail "disk-notify conservó la marca de un disco que ya no está"
printf 'OK disk-notify olvida avisos de discos desconectados mientras estaba caído\n'

# H1 (2026-11-28): fish le pasa a Sway las variables de environment.d, menos PATH.
gen=/usr/lib/systemd/user-environment-generators/30-systemd-environment-d-generator
if [ -x /usr/bin/fish ] && [ -x "$gen" ]; then
  fish_root="$TEST_ROOT/fish-h1"
  mkdir -p "$fish_root/bin" "$fish_root/home" "$fish_root/config/environment.d"
  printf 'H1_SIMPLE=uno\nH1_IGUAL=a=b=c\nPATH=/no-existe:$PATH\n' > "$fish_root/config/environment.d/10-test.conf"
  printf '#!/bin/sh\n/usr/bin/env > "%s/sway.env"\n' "$fish_root" > "$fish_root/bin/sway"
  chmod +x "$fish_root/bin/sway"
  # PATH solo con el sway falso: si algo sale mal, no puede arrancar el Sway real.
  env -i HOME="$fish_root/home" XDG_CONFIG_HOME="$fish_root/config" XDG_VTNR=1 \
    PATH="$fish_root/bin" TERM=dumb \
    /usr/bin/fish --no-config -i -c "source '$ROOT_DIR/home/.config/fish/config.fish'" \
    </dev/null >/dev/null 2>&1 || true
  [ -f "$fish_root/sway.env" ] || fail "fish: no llegó a lanzar sway desde TTY1"
  grep -qx 'H1_SIMPLE=uno' "$fish_root/sway.env" || fail "fish: Sway no recibe las variables de environment.d (H1)"
  grep -qx 'H1_IGUAL=a=b=c' "$fish_root/sway.env" || fail "fish: se cortó un valor con '=' (H1)"
  if grep -q '^PATH=.*no-existe' "$fish_root/sway.env"; then
    fail "fish: el PATH de environment.d pisó el de fish (H1)"
  fi
  printf 'OK fish le pasa a Sway las variables de environment.d, sin tocar PATH\n'
else
  printf 'SKIP fish o el generador de systemd no están instalados (H1)\n'
fi

# H6 (2026-11-28): lock-screen no lanza un segundo swaylock.
h6bin="$TEST_ROOT/h6bin"
mkdir -p "$h6bin"
printf '#!/bin/sh\necho swaylock >> "$TEST_LOG"\n' > "$h6bin/swaylock"
printf '#!/bin/sh\nexit "${H6_PGREP:-1}"\n' > "$h6bin/pgrep"
chmod +x "$h6bin/swaylock" "$h6bin/pgrep"
: > "$TEST_LOG"
H6_PGREP=0 PATH="$h6bin:$PATH" bash "$ROOT_DIR/home/.local/bin/lock-screen"
! grep -q swaylock "$TEST_LOG" || fail "lock-screen lanzó un segundo swaylock (H6)"
H6_PGREP=1 PATH="$h6bin:$PATH" bash "$ROOT_DIR/home/.local/bin/lock-screen"
grep -q swaylock "$TEST_LOG" || fail "lock-screen no bloqueó con la pantalla libre"
printf 'OK lock-screen no lanza un segundo swaylock\n'
