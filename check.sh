#!/usr/bin/env bash

set -uo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/system-files.sh
source "$ROOT_DIR/lib/system-files.sh" || exit 1
FAILS=0
WARNS=0
STRICT_SYSTEM=0
ALLOW_SUDO_PROMPT=0
SUDO_READY=0
LOCAL_BIN_KEEP_FILE="$ROOT_DIR/docs/local-bin-keep.txt"
LOCAL_BIN_RETIRED_FILE="$ROOT_DIR/docs/local-bin-retired.txt"

usage() {
  cat <<'EOF'
Uso: ./check.sh [opciones]

Por defecto verifica el estado de usuario, paquetes, Yazi, XDG y repo.
Los archivos de sistema en polkit/, bootloader/, sshd/, nftables/, iwd/, sysctl/, zram/ y samba/,
y UPower, se reportan como advertencia. greetd/ es opcional: solo se mira si está instalado.

Opciones:
  --system    Trata polkit/, bootloader/, sshd/, nftables/, iwd/, sysctl/, zram/, samba/ y UPower como checks obligatorios.
  --sudo      Permite pedir contraseña para verificar archivos de sistema
              si hay una terminal interactiva disponible.
  -h, --help  Muestra esta ayuda.
EOF
}

ok() {
  printf '[OK] %s\n' "$*"
}

warn() {
  WARNS=$((WARNS + 1))
  printf '[WARN] %s\n' "$*"
}

fail() {
  FAILS=$((FAILS + 1))
  printf '[FAIL] %s\n' "$*"
}

# Informa con la severidad del chequeo: warn en modo normal, fail con --system.
report() {
  local severity="$1"
  shift
  if [ "$severity" = fail ]; then fail "$@"; else warn "$@"; fi
}

has_cmd() {
  command -v "$1" >/dev/null 2>&1
}

sudo_check() {
  [ "$SUDO_READY" -eq 1 ] || return 1

  if [ "$ALLOW_SUDO_PROMPT" -eq 1 ]; then
    sudo "$@" 2>/dev/null
  else
    sudo -n "$@" 2>/dev/null
  fi
}

prepare_sudo() {
  if [ "$ALLOW_SUDO_PROMPT" -eq 1 ]; then
    if [ ! -t 0 ]; then
      fail "no puedo pedir contraseña de sudo sin una terminal interactiva"
      return
    fi

    if sudo -v; then
      SUDO_READY=1
    else
      fail "no se pudo obtener credencial sudo; revisá contraseña, layout o bloqueo de faillock"
    fi
    return
  fi

  if [ "$STRICT_SYSTEM" -eq 1 ] && sudo -n true 2>/dev/null; then
    SUDO_READY=1
  fi
}

sudo_check_label() {
  if [ "$ALLOW_SUDO_PROMPT" -eq 1 ]; then
    printf 'con sudo'
  else
    printf 'sin sudo'
  fi
}

check_cmd() {
  if has_cmd "$1"; then
    ok "comando disponible: $1"
  else
    fail "falta comando: $1"
  fi
}

check_file() {
  if [ -f "$1" ]; then
    ok "archivo existe: $1"
  else
    fail "falta archivo: $1"
  fi
}

check_executable() {
  if [ -x "$1" ]; then
    ok "ejecutable: $1"
  else
    fail "no ejecutable o ausente: $1"
  fi
}

check_same_file() {
  local repo_file="$1"
  local active_file="$2"
  local severity="${3:-fail}"

  if [ ! -f "$repo_file" ]; then
    report "$severity" "falta en repo: $repo_file"
  elif [ ! -f "$active_file" ]; then
    report "$severity" "falta activo: $active_file"
  elif cmp -s "$repo_file" "$active_file"; then
    ok "coincide: $active_file"
  elif [ "${active_file##*/}" = pyradio.desktop ] &&
       cmp -s <(grep -v '^Icon=' "$repo_file") <(grep -v '^Icon=' "$active_file"); then
    # PyRadio 0.9.3 reescribe Icon= al arrancar (xdg.py, _update_desktop_file),
    # aunque la config diga xdg_compliant = True (auditoría 2026-11-28).
    ok "coincide: $active_file (salvo Icon=, que PyRadio reescribe al arrancar)"
  else
    report "$severity" "difiere de repo: $active_file"
  fi
}

check_same_system_file() {
  local repo_file="$1"
  local active_file="$2"
  local severity="${3:-warn}"

  if [ ! -f "$repo_file" ]; then
    report "$severity" "falta en repo: $repo_file"
    return
  fi

  if [ -r "$active_file" ]; then
    check_same_file "$repo_file" "$active_file" "$severity"
    return
  fi

  if [ -r "$(dirname -- "$active_file")" ] && [ ! -e "$active_file" ] && [ ! -L "$active_file" ]; then
    report "$severity" "falta activo: $active_file"
    return
  fi

  if ! sudo_check true; then
    report "$severity" "no puedo verificar $(sudo_check_label): $active_file"
    return
  fi

  if ! sudo_check test -f "$active_file"; then
    report "$severity" "falta activo: $active_file"
    return
  fi

  if sudo_check cmp -s "$repo_file" "$active_file"; then
    ok "coincide: $active_file"
  else
    report "$severity" "difiere de repo: $active_file"
  fi
}

check_packages() {
  local label="$1"
  local file="$2"
  local missing=0
  local pkg

  check_file "$file"
  [ -f "$file" ] || return

  while IFS= read -r pkg || [ -n "$pkg" ]; do
    [[ "$pkg" =~ ^[[:space:]]*(#|$) ]] && continue

    if pacman -Q "$pkg" >/dev/null 2>&1; then
      :
    else
      printf '[FAIL] falta paquete %s: %s\n' "$label" "$pkg"
      missing=$((missing + 1))
    fi
  done < "$file"

  if [ "$missing" -eq 0 ]; then
    ok "paquetes $label instalados"
  else
    FAILS=$((FAILS + missing))
  fi
}

check_repo_state() {
  if ! git -C "$ROOT_DIR" rev-parse --git-dir >/dev/null 2>&1; then
    warn "no es un repo git: $ROOT_DIR"
    return
  fi

  if [ -z "$(git -C "$ROOT_DIR" status --porcelain)" ]; then
    ok "repo sin cambios locales"
  else
    warn "repo con cambios locales"
    git -C "$ROOT_DIR" status --short
  fi

  local upstream
  upstream="$(git -C "$ROOT_DIR" rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null || true)"
  if [ -z "$upstream" ]; then
    warn "rama sin upstream configurado"
    return
  fi

  local local_rev upstream_rev
  local_rev="$(git -C "$ROOT_DIR" rev-parse HEAD)"
  upstream_rev="$(git -C "$ROOT_DIR" rev-parse "$upstream" 2>/dev/null || true)"
  if [ "$local_rev" = "$upstream_rev" ]; then
    ok "HEAD coincide con $upstream (copia local de la referencia; git fetch para traer la del servidor)"
  else
    warn "HEAD difiere de $upstream (copia local de la referencia, sin consultar el servidor)"
  fi
}

check_user_files() {
  local rel
  while IFS= read -r rel; do
    check_same_file "$ROOT_DIR/$rel" "$HOME/${rel#home/}"
  done < <(find "$ROOT_DIR/home/.config" -type f -printf 'home/.config/%P\n' | sort)

  while IFS= read -r rel; do
    check_same_file "$ROOT_DIR/$rel" "$HOME/${rel#home/}"
    check_executable "$HOME/${rel#home/}"
  done < <(find "$ROOT_DIR/home/.local/bin" -type f -printf 'home/.local/bin/%P\n' | sort)

  while IFS= read -r rel; do
    check_same_file "$ROOT_DIR/$rel" "$HOME/${rel#home/}"
    if has_cmd desktop-file-validate; then
      if desktop-file-validate "$ROOT_DIR/$rel"; then
        ok "desktop válido: $ROOT_DIR/$rel"
      else
        fail "desktop inválido: $ROOT_DIR/$rel"
      fi
    fi
  done < <(find "$ROOT_DIR/home/.local/share/applications" -type f -name '*.desktop' -printf 'home/.local/share/applications/%P\n' | sort)

  if [ -d "$ROOT_DIR/home/.local/share/icons" ]; then
    while IFS= read -r rel; do
      check_same_file "$ROOT_DIR/$rel" "$HOME/${rel#home/}"
    done < <(find "$ROOT_DIR/home/.local/share/icons" -type f -printf 'home/.local/share/icons/%P\n' | sort)
  fi

  if [ -d "$ROOT_DIR/home/Imágenes" ]; then
    while IFS= read -r rel; do
      check_same_file "$ROOT_DIR/$rel" "$HOME/${rel#home/}"
    done < <(find "$ROOT_DIR/home/Imágenes" -type f -printf 'home/Imágenes/%P\n' | sort)
  fi

  if [ -f "$ROOT_DIR/home/.ssh/authorized_keys.example" ]; then
    check_same_file "$ROOT_DIR/home/.ssh/authorized_keys.example" "$HOME/.ssh/authorized_keys.example"
  fi

  local perms
  if [ -d "$HOME/.ssh" ]; then
    perms="$(stat -c '%a' "$HOME/.ssh" 2>/dev/null || true)"
    if [ "$perms" = "700" ]; then
      ok "permisos de $HOME/.ssh: 700"
    else
      fail "permisos de $HOME/.ssh: ${perms:-desconocidos} (esperado 700)"
    fi
  fi
  if [ -f "$HOME/.ssh/authorized_keys" ]; then
    perms="$(stat -c '%a' "$HOME/.ssh/authorized_keys" 2>/dev/null || true)"
    if [ "$perms" = "600" ]; then
      ok "permisos de $HOME/.ssh/authorized_keys: 600"
    else
      fail "permisos de $HOME/.ssh/authorized_keys: ${perms:-desconocidos} (esperado 600)"
    fi
  fi
}

# Comparación común desde el mismo inventario que usa restore.sh.
check_system_group() {
  local selected="$1" severity=warn group kind source target mode actual
  [ "$STRICT_SYSTEM" -eq 1 ] && severity=fail
  while IFS='|' read -r group kind source target mode; do
    if [ "$kind" = link ]; then
      actual="$(readlink -f -- "$target" 2>/dev/null || true)"
      if [ "$actual" = "$source" ]; then
        ok "$target usa $source"
      else
        report "$severity" "$target no usa $source"
      fi
      continue
    fi
    check_same_system_file "$ROOT_DIR/$source" "$target" "$severity"
    [ "$mode" != - ] || continue  # permisos fijados por el montaje (vfat)
    actual="$(stat -Lc '%a' -- "$target" 2>/dev/null || sudo_check stat -Lc '%a' -- "$target" || true)"
    # Sin acceso o sin archivo, check_same_system_file ya avisó: no repetir.
    [ -n "$actual" ] || continue
    if [ "$actual" = "$mode" ]; then
      ok "permisos de $target: $mode"
    else
      report "$severity" "permisos de $target: $actual (esperado $mode)"
    fi
  done < <(system_files "$selected")
}

check_polkit() {
  check_system_group polkit
}

check_bootloader() {
  check_system_group bootloader
}

check_sshd() {
  local severity="warn"
  [ "$STRICT_SYSTEM" -eq 1 ] && severity="fail"

  check_system_group sshd

  if ! sudo_check true; then
    report "$severity" "no puedo verificar la configuración efectiva de SSH $(sudo_check_label)"
    return
  fi

  if sudo_check sshd -t; then
    ok "sintaxis efectiva de SSH válida"
  else
    report "$severity" "la configuración efectiva de SSH tiene errores de sintaxis"
  fi

  local effective setting expected actual
  effective="$(sudo_check sshd -T \
    -C user=massisalva,host=localhost,addr=127.0.0.1 2>/dev/null || true)"
  if [ -z "$effective" ]; then
    report "$severity" "sshd -T no devolvió la configuración efectiva"
    return
  fi

  while read -r setting expected; do
    actual="$(printf '%s\n' "$effective" | awk -v key="$setting" 'tolower($1) == key {$1=""; sub(/^ /, ""); print; exit}')"
    if [ "$actual" = "$expected" ]; then
      ok "SSH efectivo: $setting $expected"
    else
      report "$severity" "SSH efectivo: $setting esperado '$expected', actual '${actual:-desconocido}'"
    fi
  done <<'EOF'
allowusers massisalva
permitrootlogin no
pubkeyauthentication yes
passwordauthentication no
kbdinteractiveauthentication no
permitemptypasswords no
maxauthtries 3
logingracetime 30
x11forwarding no
EOF
}

check_nftables() {
  local severity="warn"
  [ "$STRICT_SYSTEM" -eq 1 ] && severity="fail"
  local output enabled_output active_state result unit_file_state start_ts

  check_system_group nftables

  if has_cmd nft; then
    ok "comando disponible: nft"
  else
    fail "falta comando: nft"
  fi

  output="$(LC_MESSAGES=C systemctl show nftables.service -p ActiveState -p SubState -p Result -p UnitFileState -p ExecMainStartTimestampMonotonic 2>/dev/null || true)"
  if [ -z "$output" ]; then
    enabled_output="$(LC_MESSAGES=C systemctl is-enabled nftables.service 2>&1 || true)"
    if [ "$enabled_output" = "enabled" ]; then
      report "$severity" "nftables no pudo verificarse por permisos del entorno"
      return
    fi

    if grep -Eq 'Operation not permitted|Failed to connect to system scope bus' <<<"$enabled_output"; then
      report "$severity" "no puedo verificar nftables por permisos del entorno"
      return
    fi

    report "$severity" "nftables no está aplicado o habilitado"
    return
  fi

  active_state="$(printf '%s\n' "$output" | awk -F= '/^ActiveState=/{print $2}')"
  result="$(printf '%s\n' "$output" | awk -F= '/^Result=/{print $2}')"
  unit_file_state="$(printf '%s\n' "$output" | awk -F= '/^UnitFileState=/{print $2}')"
  start_ts="$(printf '%s\n' "$output" | awk -F= '/^ExecMainStartTimestampMonotonic=/{print $2}')"

  if [ "$unit_file_state" = "enabled" ] && [ "$result" = "success" ] &&
     { [ "$active_state" = "active" ] || { [ "$active_state" = "inactive" ] && [ -n "$start_ts" ] && [ "$start_ts" != "0" ]; }; }; then
    ok "nftables aplicado y habilitado"
  else
    report "$severity" "nftables no está aplicado o habilitado"
  fi


  if ! sudo_check true; then
    report "$severity" "no puedo verificar el ruleset vivo de nftables $(sudo_check_label)"
    return
  fi

  local ruleset
  ruleset="$(sudo_check nft list table inet filter || true)"
  if [ -z "$ruleset" ]; then
    report "$severity" "no existe el ruleset vivo esperado de nftables"
    return
  fi

  local pattern label
  while IFS='|' read -r pattern label; do
    if grep -Eq "$pattern" <<<"$ruleset"; then
      ok "nftables vivo: $label"
    else
      report "$severity" "nftables vivo no confirma: $label"
    fi
  done <<'EOF'
hook input .*policy drop|entrada con política drop
hook forward .*policy drop|forwarding con política drop
hook output .*policy accept|salida con política accept
192\.168\.1\.0/24|LAN confiable 192.168.1.0/24
ip saddr @trusted_lan_ipv4 tcp dport 22 accept|SSH permitido solo desde LAN confiable
ip saddr @trusted_lan_ipv4 tcp dport 53317 accept|LocalSend TCP permitido solo desde LAN confiable
ip saddr @trusted_lan_ipv4 udp dport 53317 accept|LocalSend UDP permitido solo desde LAN confiable
EOF
}

check_iwd() {
  local severity="warn"
  [ "$STRICT_SYSTEM" -eq 1 ] && severity="fail"
  local service enabled active

  check_system_group iwd
  check_system_group regdom
  check_system_group resolved

  for service in iwd.service systemd-resolved.service; do
    enabled="$(LC_MESSAGES=C systemctl is-enabled "$service" 2>&1 || true)"
    active="$(LC_MESSAGES=C systemctl is-active "$service" 2>&1 || true)"
    if grep -Eq 'Operation not permitted|Failed to connect to system scope bus' <<<"$enabled"$'\n'"$active"; then
      report "$severity" "no puedo verificar $service por permisos del entorno"
    elif [ "$enabled" = "enabled" ] && [ "$active" = "active" ]; then
      ok "$service habilitado y activo"
    else
      report "$severity" "$service no está habilitado/activo (${enabled:-?}/${active:-?})"
    fi
  done

  if pacman -Q networkmanager >/dev/null 2>&1; then
    report "$severity" "NetworkManager sigue instalado junto a iwd"
  else
    ok "NetworkManager no está instalado"
  fi

  if pacman -Q tlp-rdw >/dev/null 2>&1; then
    report "$severity" "tlp-rdw sigue instalado y requiere NetworkManager"
  else
    ok "tlp-rdw no está instalado"
  fi
}

check_sysctl() {
  local severity="warn"
  [ "$STRICT_SYSTEM" -eq 1 ] && severity="fail"
  local actual

  check_system_group sysctl
  actual="$(sysctl -n kernel.kptr_restrict 2>/dev/null || true)"
  if [ "$actual" = "1" ]; then
    ok "kernel.kptr_restrict = 1"
  else
    report "$severity" "kernel.kptr_restrict esperado 1, actual ${actual:-desconocido}"
  fi

  actual="$(sysctl -n vm.swappiness 2>/dev/null || true)"
  if [ "$actual" = "100" ]; then
    ok "vm.swappiness = 100"
  else
    report "$severity" "vm.swappiness esperado 100, actual ${actual:-desconocido}"
  fi
}

# Sin UPower corriendo, la batería crítica no dispara ninguna acción.
check_power() {
  local severity="warn" enabled active
  [ "$STRICT_SYSTEM" -eq 1 ] && severity="fail"
  enabled="$(LC_MESSAGES=C systemctl is-enabled upower.service 2>&1 || true)"
  # Sin acceso al bus del sistema no se sabe: no es lo mismo que «apagado».
  # is-enabled puede leer enlaces en disco y pasar; is-active sí consulta el bus.
  if grep -Eq 'Operation not permitted|Failed to connect to system scope bus' <<<"$enabled"; then
    report "$severity" "no puedo verificar upower.service por permisos del entorno"
    return
  fi
  active="$(LC_MESSAGES=C systemctl is-active upower.service 2>&1 || true)"
  if grep -Eq 'Operation not permitted|Failed to connect to system scope bus' <<<"$active"; then
    report "$severity" "no puedo verificar upower.service por permisos del entorno"
    return
  fi
  if [ "$enabled" = enabled ] && [ "$active" = active ]; then
    ok "UPower habilitado y activo (actúa con batería crítica)"
  else
    report "$severity" "UPower ${enabled:-ausente}/${active:-desconocido}: con batería crítica la Conectar se apaga de golpe (./restore.sh --power)"
  fi
}

# Pantalla de inicio de sesión, opcional: sin instalar o sin activar está bien.
check_greetd() {
  local severity="warn" enabled getty
  [ "$STRICT_SYSTEM" -eq 1 ] && severity="fail"
  if ! pacman -Q greetd >/dev/null 2>&1; then
    ok "greetd no está instalado: se entra por la consola (es opcional)"
    return
  fi
  enabled="$(LC_MESSAGES=C systemctl is-enabled greetd.service 2>&1 || true)"
  if grep -Eq 'Operation not permitted|Failed to connect to system scope bus' <<<"$enabled"; then
    report "$severity" "no puedo verificar greetd.service por permisos del entorno"
    return
  fi
  if [ "$enabled" != enabled ]; then
    ok "greetd instalado sin activar: se entra por la consola"
    return
  fi
  check_system_group greetd
  if pacman -Q greetd-tuigreet >/dev/null 2>&1; then
    ok "greetd habilitado con tuigreet"
  else
    report "$severity" "greetd habilitado pero falta greetd-tuigreet: no habría pantalla para entrar"
  fi
  # Es la vuelta atrás: al deshabilitar greetd tiene que quedar un login.
  getty="$(LC_MESSAGES=C systemctl is-enabled getty@tty1.service 2>&1 || true)"
  if [ "$getty" = enabled ]; then
    ok "getty@tty1 habilitado como respaldo de greetd"
  else
    report "$severity" "getty@tty1 $getty: sin greetd no quedaría login en la consola 1"
  fi
}

check_samba() {
  local severity="warn"
  [ "$STRICT_SYSTEM" -eq 1 ] && severity="fail"
  local cred=/etc/samba/credenciales-mini perms

  check_system_group samba

  perms="$(stat -c '%U %a' "$cred" 2>/dev/null || true)"
  if [ "$perms" = "root 600" ]; then
    ok "credenciales de Samba presentes (root 600)"
  elif [ -z "$perms" ]; then
    report "$severity" "faltan credenciales de Samba: $cred"
  else
    report "$severity" "credenciales de Samba con permisos $perms (esperado root 600)"
  fi

  # Sin acceso al bus del sistema no se sabe: no es lo mismo que «apagado»
  # (como check_power; auditoría 2026-11-28, B1).
  local enabled active
  enabled="$(LC_MESSAGES=C systemctl is-enabled home-massisalva-Compartido.automount 2>&1 || true)"
  active="$(LC_MESSAGES=C systemctl is-active home-massisalva-Compartido.automount 2>&1 || true)"
  if grep -Eq 'Operation not permitted|Failed to connect to system scope bus' <<<"$enabled"$'\n'"$active"; then
    report "$severity" "no puedo verificar el automount de ~/Compartido por permisos del entorno"
  elif [ "$enabled" = enabled ] && [ "$active" = active ]; then
    ok "automount de ~/Compartido habilitado y activo"
  else
    report "$severity" "automount de ~/Compartido no está habilitado/activo (${enabled:-?}/${active:-?})"
  fi
}

check_zram() {
  local severity="warn"
  [ "$STRICT_SYSTEM" -eq 1 ] && severity="fail"
  local swap_info priority="" comp_algorithm zram_bytes ram_bytes ratio device_present=0

  check_system_group zram
  if [ -e /dev/zram0 ]; then
    device_present=1
    ok "/dev/zram0 presente"
  fi

  if ! has_cmd swapon; then
    report "$severity" "falta comando: swapon"
  else
    swap_info="$(swapon --noheadings --raw --show=NAME,PRIO 2>/dev/null || true)"
    priority="$(printf '%s\n' "$swap_info" | awk '$1 == "/dev/zram0" {print $2; exit}')"
    if [ "$priority" = "100" ]; then
      ok "/dev/zram0 activa como swap con prioridad 100"
    elif [ -n "$priority" ]; then
      report "$severity" "/dev/zram0 activa con prioridad inesperada: $priority"
    else
      report "$severity" "/dev/zram0 no está activa como swap"
    fi
  fi

  if [ "$device_present" -eq 0 ] && [ -z "$priority" ]; then
    report "$severity" "/dev/zram0 no encontrado"
    return
  elif [ "$device_present" -eq 0 ]; then
    ok "/dev/zram0 detectado mediante la swap activa"
  fi

  if [ -r /sys/block/zram0/comp_algorithm ]; then
    comp_algorithm="$(tr '\n' ' ' < /sys/block/zram0/comp_algorithm)"
    if grep -Eq '(^|[[:space:]])\[zstd\]([[:space:]]|$)' <<<"$comp_algorithm"; then
      ok "/dev/zram0 usa compresión zstd"
    else
      report "$severity" "/dev/zram0 no tiene zstd seleccionado: ${comp_algorithm:-desconocido}"
    fi
  else
    report "$severity" "no puedo leer el algoritmo de compresión de /dev/zram0"
  fi

  if [ -r /sys/block/zram0/disksize ] && [ -r /proc/meminfo ]; then
    zram_bytes="$(cat /sys/block/zram0/disksize 2>/dev/null || true)"
    ram_bytes="$(awk '/^MemTotal:/{print $2 * 1024; exit}' /proc/meminfo)"
    ratio="$(awk -v zram="$zram_bytes" -v ram="$ram_bytes" 'BEGIN { if (ram > 0) print zram / ram }')"
    if awk -v ratio="$ratio" 'BEGIN { exit !(ratio >= 0.49 && ratio <= 0.51) }'; then
      ok "/dev/zram0 tiene un tamaño equivalente al 50 % de la RAM"
    else
      report "$severity" "/dev/zram0 tiene tamaño inesperado: ${ratio:-desconocido} de la RAM"
    fi
  else
    report "$severity" "no puedo calcular el tamaño de /dev/zram0 respecto de la RAM"
  fi
}

check_xdg_dirs() {
  if ! has_cmd xdg-user-dir; then
    fail "falta comando: xdg-user-dir"
    return
  fi

  local expected actual
  while IFS='=' read -r key expected; do
    actual="$(xdg-user-dir "$key" 2>/dev/null || true)"
    if [ "$actual" = "$expected" ]; then
      ok "XDG $key -> $actual"
    else
      fail "XDG $key esperado $expected, actual ${actual:-vacío}"
    fi
  done <<EOF
DESKTOP=$HOME/Escritorio
DOWNLOAD=$HOME/Descargas
TEMPLATES=$HOME/Plantillas
PUBLICSHARE=$HOME/Público
DOCUMENTS=$HOME/Documentos
MUSIC=$HOME/Música
PICTURES=$HOME/Imágenes
VIDEOS=$HOME/Vídeos
EOF
}

check_trash() {
  local base="$HOME/.local/share/Trash"
  local files_write=1
  local info_write=1
  local output="" errors=""
  local tmp

  if [ -d "$base/files" ] && [ -d "$base/info" ]; then
    ok "papelera XDG disponible: $base"
  else
    fail "falta papelera XDG en $base/{files,info}"
  fi

  tmp="$base/files/.check-write-$$"
  if output="$( { : > "$tmp"; } 2>&1)"; then
    rm -f "$tmp"
    files_write=0
  else
    errors+="$output"$'\n'
  fi

  tmp="$base/info/.check-write-$$"
  if output="$( { : > "$tmp"; } 2>&1)"; then
    rm -f "$tmp"
    info_write=0
  else
    errors+="$output"$'\n'
  fi

  if [ "$files_write" -eq 0 ] && [ "$info_write" -eq 0 ]; then
    ok "papelera XDG escribible"
  elif [ -O "$base/files" ] && [ -O "$base/info" ] && [ -w "$base/files" ] && [ -w "$base/info" ]; then
    warn "no puedo verificar escritura de papelera por permisos del entorno"
  elif grep -Eq 'Read-only file system|Operation not permitted|Sistema de ficheros de sólo lectura|Operación no permitida' <<<"$errors"; then
    warn "no puedo verificar escritura de papelera por permisos del entorno"
  else
    fail "papelera XDG no escribible"
  fi

  check_cmd trash-put
  check_cmd trash-list
  check_cmd trash-restore
  check_cmd trash-empty
}

check_yazi() {
  check_cmd yazi
  check_cmd ya
  has_cmd yazi || return

  local theme="$HOME/.config/yazi/theme.toml"
  if [ -f "$theme" ] && grep -Eq '^[[:space:]]*dark[[:space:]]*=[[:space:]]*"catppuccin-mocha"[[:space:]]*$' "$theme"; then
    ok "Yazi usa Catppuccin Mocha"
  else
    fail "Yazi no configura Catppuccin Mocha"
  fi

  local dep
  for dep in "pdftoppm" "magick" "fzf" "chafa" "zoxide"; do
    if has_cmd "$dep"; then
      ok "Yazi tiene dependencia disponible: $dep"
    else
      warn "Yazi no tiene dependencia disponible: $dep"
    fi
  done

  if has_cmd ya; then
    local packages
    packages="$(ya pkg list 2>/dev/null || true)"
    local item
    for item in full-border smart-enter smart-filter git mount chmod catppuccin-mocha; do
      if grep -q "$item" <<<"$packages"; then
        ok "Yazi paquete instalado: $item"
      else
        fail "falta paquete Yazi: $item"
      fi
    done
  fi

  local keymap="$HOME/.config/yazi/keymap.toml"
  if [ -f "$keymap" ] && grep -q 'run = "remove"' "$keymap"; then
    ok "Yazi mueve a papelera con tecla d"
  else
    fail "Yazi no tiene mapeada la papelera en keymap.toml"
  fi

  if [ -f "$keymap" ] && grep -q 'run = "remove --permanently"' "$keymap"; then
    ok "Yazi conserva borrado permanente en tecla D"
  else
    warn "Yazi no tiene mapeado borrado permanente explícito"
  fi

  if [ -f "$keymap" ] && grep -q 'run = "cd ~/.local/share/Trash/files"' "$keymap"; then
    ok "Yazi tiene atajo directo a papelera"
  else
    fail "Yazi no tiene atajo directo a papelera"
  fi
}

check_mpd_ncmpcpp() {
  local output

  check_cmd mpd
  check_cmd mpc
  check_cmd ncmpcpp

  if output="$(LC_MESSAGES=C systemctl --user is-active mpd.service 2>&1)"; then
    ok "MPD activo"
  elif grep -Eq 'Operation not permitted|Failed to connect to user scope bus' <<<"$output"; then
    warn "no puedo verificar MPD activo por permisos del entorno"
  else
    fail "MPD no está activo"
  fi

  if output="$(LC_MESSAGES=C systemctl --user is-enabled mpd.service 2>&1)"; then
    ok "MPD habilitado"
  elif grep -Eq 'Operation not permitted|Failed to connect to user scope bus' <<<"$output"; then
    warn "no puedo verificar si MPD está habilitado por permisos del entorno"
  else
    warn "MPD no está habilitado al inicio de sesión"
  fi

  if output="$(LC_MESSAGES=C mpc status 2>&1)"; then
    ok "mpc conecta con MPD"
  elif grep -q 'Operation not permitted' <<<"$output"; then
    warn "no puedo verificar conexión mpc por permisos del entorno"
  else
    fail "mpc no puede conectar con MPD"
  fi

  if [ -d "$HOME/Música" ]; then
    ok "biblioteca musical existe: $HOME/Música"
  else
    fail "falta biblioteca musical: $HOME/Música"
  fi

  if [ -p /tmp/mpd.fifo ]; then
    ok "FIFO de visualizador MPD disponible"
  else
    warn "FIFO de visualizador MPD no disponible"
  fi
}

check_streamrip() {
  local cfg="$HOME/.config/streamrip/config.toml"
  local perms

  if has_cmd rip || [ -x "$HOME/.local/bin/rip" ]; then
    ok "comando disponible: rip"
  else
    warn "streamrip (rip) no está instalado (ver docs/streamrip.md)"
  fi

  if [ -d "$HOME/Música/streamrip" ]; then
    ok "carpeta de descargas Streamrip existe: $HOME/Música/streamrip"
  else
    warn "falta carpeta de descargas Streamrip: $HOME/Música/streamrip"
  fi

  if [ -f "$cfg" ]; then
    perms="$(stat -c '%a' "$cfg" 2>/dev/null || true)"
    if [ "$perms" = "600" ]; then
      ok "configuración de Streamrip protegida (600)"
    else
      fail "configuración de Streamrip con permisos ${perms:-desconocidos} (esperado 600): $cfg"
    fi
  else
    warn "configuración local de Streamrip no inicializada: $cfg"
  fi
}

check_bash_scripts() {
  local script
  for script in "$ROOT_DIR"/home/.local/bin/* "$ROOT_DIR"/restore.sh "$ROOT_DIR"/check.sh \
      "$ROOT_DIR"/lib/*.sh "$ROOT_DIR"/tests/test-*.sh "$ROOT_DIR"/tests/run-all.sh; do
    [ -f "$script" ] || continue
    if bash -n "$script"; then
      ok "bash -n: $script"
    else
      fail "error de sintaxis bash: $script"
    fi
  done
}

check_session_config() {
  local output tmp_cache
  tmp_cache="$(mktemp -d)"

  if output="$(HOME="$ROOT_DIR/home" XDG_CACHE_HOME="$tmp_cache" MESA_GLSL_CACHE_DISABLE=true sway -C -c "$ROOT_DIR/home/.config/sway/config" 2>&1)"; then
    rm -rf "$tmp_cache"
    ok "configuración de Sway válida"
  elif grep -Eq 'Operation not permitted|Operación no permitida|Unable to create backend|Could not connect to remote display' <<<"$output"; then
    # Sin acceso a la pantalla (por ejemplo, por SSH): segundo intento con un backend virtual
    # (headless + pixman), que no necesita seat ni GPU. Si también falla por el entorno, solo avisa.
    local tmp_run
    tmp_run="$(mktemp -d)"
    if output="$(HOME="$ROOT_DIR/home" XDG_CACHE_HOME="$tmp_cache" XDG_RUNTIME_DIR="$tmp_run" \
        WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 MESA_GLSL_CACHE_DISABLE=true \
        sway -C -c "$ROOT_DIR/home/.config/sway/config" 2>&1)"; then
      ok "configuración de Sway válida (backend virtual)"
    elif grep -Eq 'Error on line|Unknown command|Invalid|Expected' <<<"$output"; then
      fail "configuración de Sway inválida"
      printf '%s\n' "$output"
    else
      warn "no puedo validar Sway por permisos del entorno"
    fi
    rm -rf "$tmp_cache" "$tmp_run"
  else
    rm -rf "$tmp_cache"
    fail "configuración de Sway inválida"
    printf '%s\n' "$output"
  fi

  if python -c 'import json, sys; json.load(open(sys.argv[1], encoding="utf-8"))' \
      "$ROOT_DIR/home/.config/waybar/config.jsonc"; then
    ok "configuración JSON de Waybar válida"
  else
    fail "configuración JSON de Waybar inválida"
  fi

  local script
  for script in waybar-battery disk-status waybar-capslock waybar-music "notification-mode --status"; do
    # shellcheck disable=SC2086  # "notification-mode --status" va separado a propósito
    if "$ROOT_DIR/home/.local/bin/"$script | python -c 'import json, sys; json.load(sys.stdin)'; then
      ok "salida JSON válida: $script"
    else
      fail "salida JSON inválida: $script"
    fi
  done
}

# La luz nocturna se apaga a propósito con Super+Ctrl+S
# (nightlight-mode): inactiva es una elección, no una falla. is-active responde
# "inactive" también si la unidad no existe; LoadState los distingue.
check_nightlight() {
  local load state

  if ! load="$(LC_MESSAGES=C systemctl --user show -p LoadState --value wlsunset.service 2>&1)"; then
    if grep -Eq 'Operation not permitted|Failed to connect to user scope bus' <<<"$load"; then
      warn "no puedo verificar wlsunset.service por permisos del entorno"
    else
      fail "no pude consultar wlsunset.service"
    fi
    return
  fi
  if [ "$load" != loaded ]; then
    fail "wlsunset.service no está instalado (LoadState=$load)"
    return
  fi
  state="$(LC_MESSAGES=C systemctl --user is-active wlsunset.service 2>/dev/null || true)"
  case "$state" in
    active) ok "luz nocturna encendida (wlsunset.service activo)" ;;
    inactive) ok "luz nocturna apagada a mano (wlsunset.service detenido)" ;;
    failed) fail "wlsunset.service falló: journalctl --user -u wlsunset.service" ;;
    *) warn "wlsunset.service en estado ${state:-desconocido}" ;;
  esac
}

check_session_processes() {
  local process expected count output

  for process in swayidle disk-notify; do
    expected=1
    if [ "$process" = "swayidle" ]; then
      count="$(pgrep -u "$(id -u)" -xc swayidle 2>/dev/null || true)"
    else
      count="$(pgrep -u "$(id -u)" -fc "$HOME/.local/bin/disk-notify" 2>/dev/null || true)"
    fi

    if [ "$count" = "$expected" ]; then
      ok "una instancia activa: $process"
    elif [ "$count" -gt "$expected" ] 2>/dev/null; then
      fail "hay $count instancias activas de $process"
    else
      warn "$process no está activo"
    fi
  done

  for process in \
    sway-session.target \
    graphical-session.target \
    waybar.service \
    mako.service \
    sway-polkit-agent.service \
    disk-notify.service \
    swayidle.service \
    sway-cliphist.service; do
    if output="$(LC_MESSAGES=C systemctl --user is-active "$process" 2>&1)"; then
      ok "$process activo"
    elif grep -Eq 'Operation not permitted|Failed to connect to user scope bus' <<<"$output"; then
      warn "no puedo verificar $process por permisos del entorno"
    else
      fail "$process no está activo"
    fi
  done

  # H3 (2026-11-20): el historial del portapapeles vive en RAM. Una base en
  # ~/.cache es de antes del cambio y deja lo copiado en el disco sin cifrar.
  if [ -e "$HOME/.cache/cliphist/db" ]; then
    warn "queda historial del portapapeles en el disco: borrá ~/.cache/cliphist"
  else
    ok "historial del portapapeles fuera del disco"
  fi

  check_nightlight

  # Lo que se abre desde Waybar hereda su PATH (servicio de systemd): sin ~/.local/bin, los
  # lanzadores de comandos propios fallan (pasó con Streamrip, 2026-11-16; ver environment.d/20-path.conf).
  local wpid wpath
  wpid="$(pgrep -u "$(id -u)" -x waybar 2>/dev/null | head -n1 || true)"
  wpath=""
  [ -n "$wpid" ] && wpath="$(tr '\0' '\n' < "/proc/$wpid/environ" 2>/dev/null | sed -n 's/^PATH=//p' || true)"
  if [ -z "$wpath" ]; then
    warn "no puedo verificar el PATH de waybar"
  else
    case ":$wpath:" in
      *":$HOME/.local/bin:"*) ok "waybar tiene ~/.local/bin en el PATH (lanzadores propios)" ;;
      *) fail "waybar no tiene ~/.local/bin en el PATH: lo que se abre desde la barra no encuentra los comandos propios (environment.d/20-path.conf)" ;;
    esac
  fi

  # H1 (2026-11-28): Sway arranca desde fish y no lee environment.d; config.fish le
  # carga esas variables. /proc/<sway>/environ no se puede leer (Sway tiene
  # cap_sys_nice), así que se mira un hijo suyo (sway-autostart, swaybg, foot…).
  local gen spid child cenv="" line missing=""
  gen=/usr/lib/systemd/user-environment-generators/30-systemd-environment-d-generator
  spid="$(pgrep -u "$(id -u)" -x sway 2>/dev/null | head -n1 || true)"
  if [ -n "$spid" ] && [ -x "$gen" ]; then
    for child in $(pgrep -P "$spid" 2>/dev/null || true); do
      cenv="$(tr '\0' '\n' < "/proc/$child/environ" 2>/dev/null || true)"
      [ -n "$cenv" ] && break
    done
  fi
  if [ -z "$cenv" ]; then
    warn "no puedo verificar el entorno de Sway (sin sesión o sin procesos hijos legibles)"
  else
    while IFS= read -r line; do
      case "$line" in PATH=*|"") continue ;; esac
      grep -Fxq -- "$line" <<<"$cenv" || missing="$missing ${line%%=*}"
    done < <("$gen" 2>/dev/null || true)
    if [ -z "$missing" ]; then
      ok "Sway tiene las variables de environment.d (tema, Qt, Electron)"
    else
      fail "a Sway le faltan variables de environment.d:$missing (si recién cambió config.fish, cerrá sesión y volvé a entrar)"
    fi
  fi
}

check_package_hygiene() {
  local orphans
  orphans="$(pacman -Qdtq 2>/dev/null || true)"
  if [ -z "$orphans" ]; then
    ok "sin paquetes huérfanos"
  else
    warn "paquetes huérfanos detectados: $(printf '%s' "$orphans" | tr '\n' ' ')"
  fi
}

check_managed_bin_extras() {
  local file name
  local extras=0

  for file in "$HOME"/.local/bin/*; do
    [ -f "$file" ] || [ -L "$file" ] || continue
    name="$(basename "$file")"
    if [ -L "$file" ] && [ ! -e "$file" ]; then
      warn "enlace simbólico roto en ~/.local/bin: $file"
      extras=$((extras + 1))
      continue
    fi
    if [ ! -f "$ROOT_DIR/home/.local/bin/$name" ]; then
      if [ -f "$LOCAL_BIN_KEEP_FILE" ] && grep -Fqx -- "$name" "$LOCAL_BIN_KEEP_FILE"; then
        ok "herramienta externa preservada: $file"
      elif [ -f "$LOCAL_BIN_RETIRED_FILE" ] && grep -Fqx -- "$name" "$LOCAL_BIN_RETIRED_FILE"; then
        warn "script retirado del proyecto: $file (se quita con ./restore.sh --prune)"
        extras=$((extras + 1))
      else
        warn "script local no administrado por el repo: $file"
        extras=$((extras + 1))
      fi
    fi
  done

  if [ "$extras" -eq 0 ]; then
    ok "sin scripts residuales en ~/.local/bin"
  fi
}

check_project_tests() {
  # run-all.sh suma a las pruebas la sintaxis Bash, el TOML y ShellCheck: así
  # check.sh no repite la lista (auditoría 2026-11-28, B1).
  local out
  if out="$("$ROOT_DIR/tests/run-all.sh" 2>&1)"; then
    ok "pruebas del proyecto (tests/run-all.sh)"
  else
    fail "fallaron pruebas del proyecto (tests/run-all.sh):"
    printf '%s\n' "$out" | grep -E '^\[FAIL\]' | sed 's/^/       /' || true
  fi
}

check_system_services() {
  local unit enabled active
  for unit in tlp.service bluetooth.service systemd-timesyncd.service fstrim.timer paccache.timer; do
    enabled="$(LC_MESSAGES=C systemctl is-enabled "$unit" 2>&1 || true)"
    active="$(LC_MESSAGES=C systemctl is-active "$unit" 2>&1 || true)"
    if grep -Eq 'Operation not permitted|Failed to connect to system scope bus' <<<"$enabled"$'\n'"$active"; then
      warn "no puedo verificar $unit por permisos del entorno"
    elif [ "$enabled" = enabled ] && [ "$active" = active ]; then
      ok "$unit habilitado y activo"
    else
      warn "$unit no está habilitado/activo (${enabled:-?}/${active:-?})"
    fi
  done
}

check_system_health() {
  [ "$STRICT_SYSTEM" -eq 1 ] || return 0

  local failed failed_units user_failed user_failed_units journal_errors journal_output root_source root_disk smart_output listeners
  if failed_units="$(LC_MESSAGES=C systemctl --failed --no-legend --plain 2>/dev/null)"; then
    failed="$(printf '%s\n' "$failed_units" | sed '/^[[:space:]]*$/d' | wc -l)"
    if [ "$failed" -eq 0 ]; then
      ok "sin unidades de sistema fallidas"
    else
      fail "$failed unidades de sistema fallidas"
      printf '%s\n' "$failed_units"
    fi
  else
    fail "no pude consultar las unidades de sistema fallidas"
  fi

  if user_failed_units="$(LC_MESSAGES=C systemctl --user --failed --no-legend --plain 2>&1)"; then
    user_failed="$(printf '%s\n' "$user_failed_units" | sed '/^[[:space:]]*$/d' | wc -l)"
    if [ "$user_failed" -eq 0 ]; then
      ok "sin unidades de usuario fallidas"
    else
      fail "$user_failed unidades de usuario fallidas"
      printf '%s\n' "$user_failed_units"
    fi
  elif grep -Eq 'Operation not permitted|Failed to connect to user scope bus' <<<"$user_failed_units"; then
    warn "no puedo verificar unidades de usuario fallidas por permisos del entorno"
  else
    fail "no pude consultar las unidades de usuario fallidas"
  fi

  # JSON emite un registro por línea; la salida humana puede incluir stacks
  # multilínea y exagerar el número real de eventos.
  # Sin privilegios, journalctl puede devolver éxito con una vista parcial.
  if ! sudo_check true; then
    fail "no puedo verificar el journal completo $(sudo_check_label)"
  elif journal_output="$(sudo_check journalctl -b -p err --no-pager -q -o json)"; then
    journal_errors="$(printf '%s\n' "$journal_output" | sed '/^[[:space:]]*$/d' | wc -l)"
    if [ "$journal_errors" -eq 0 ]; then
      ok "journal del arranque sin errores"
    else
      warn "$journal_errors entradas de error en el journal del arranque"
    fi
  else
    fail "no pude consultar el journal del arranque"
  fi

  if listeners="$(ss -lntH 2>/dev/null | awk '{print $4}' | sort -u | tr '\n' ' ')" && [ -n "$listeners" ]; then
    ok "puertos TCP en escucha inventariados: $listeners"
  else
    warn "no pude inventariar puertos TCP en escucha"
  fi

  if ! sudo_check true; then
    fail "no puedo verificar SMART $(sudo_check_label)"
    return
  fi

  root_source="$(findmnt -no SOURCE / 2>/dev/null || true)"
  root_disk="$(lsblk -ndo PKNAME "$root_source" 2>/dev/null | head -n1)"
  [ -n "$root_disk" ] || root_disk="$(basename "$root_source")"
  smart_output="$(sudo_check smartctl -H "/dev/$root_disk" || true)"
  if grep -Eq 'PASSED|OK' <<<"$smart_output"; then
    ok "SMART saludable: /dev/$root_disk"
  else
    fail "SMART no confirmó estado saludable: /dev/$root_disk"
  fi
}

check_core_commands() {
  local cmd
  for cmd in sway waybar foot fuzzel mako yazi ya thunar wl-copy rg fd mpv playerctl udisksctl brightnessctl pactl wpctl notify-send python lsblk impala iwctl btop ncspot pyradio curl grim slurp cliphist wlsunset swaylock swayidle pulsemixer bluetui; do
    check_cmd "$cmd"
  done
}

# Las pruebas pueden cargar las funciones sin ejecutar los checks del equipo.
if [[ "${BASH_SOURCE[0]}" != "$0" ]]; then
  return 0
fi

while [ "$#" -gt 0 ]; do
  case "$1" in
    --system) STRICT_SYSTEM=1 ;;
    --sudo) ALLOW_SUDO_PROMPT=1 ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'Opción desconocida: %s\n\n' "$1"; usage; exit 2 ;;
  esac
  shift
done

prepare_sudo

check_packages pacman "$ROOT_DIR/docs/pkglist-pacman.txt"
check_packages AUR "$ROOT_DIR/docs/pkglist-aur.txt"
check_core_commands
check_user_files
check_bash_scripts
check_session_config
check_session_processes
check_package_hygiene
check_managed_bin_extras
check_project_tests
check_system_health
check_xdg_dirs
check_trash
check_yazi
check_mpd_ncmpcpp
check_streamrip
check_polkit
check_bootloader
check_sshd
check_nftables
check_iwd
check_sysctl
check_zram
check_samba
check_power
check_greetd
check_system_services
check_repo_state

printf '\nResumen: %d fallos, %d advertencias\n' "$FAILS" "$WARNS"

if [ "$FAILS" -gt 0 ]; then
  exit 1
fi

exit 0
