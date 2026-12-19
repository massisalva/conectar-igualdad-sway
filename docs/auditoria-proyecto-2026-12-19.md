# Auditoría profunda y cierre — 2026-12-19

Revisión integral en tres bloques (sistema y errores, sistema en vivo, cuestión estética) sobre HEAD `2088000` y aplicación posterior de todas las correcciones aprobadas por Maxi.

---

## Bloque 1 — Sistema y errores (corregidos y con tests)

### Prioridad alta
- **`home/.local/bin/audio-output-menu`:** se quitó `export LC_ALL=C` global (rompía `fuzzel` con `invalid prompt` por el glifo UTF-8 `󰓃` y `|| exit 0` lo ocultaba). Ahora se pasa `LC_ALL=C` solo a `pactl` y se notifican fallos de consulta o cambio de salida. Test de regresión en `tests/test-ui-scripts.sh`.
- **`home/.config/mimeapps.list` + `home/.local/share/applications/org.neovim.nvim.desktop`:** actualizado `nvim.desktop` → `org.neovim.nvim.desktop` (renombrado por Neovim el 9/12) y creado launcher local con `foot --app-id foot-term -e /usr/bin/nvim %F` (`Terminal=false`) y `MimeType=` completo. Test en `tests/test-ui-scripts.sh` verifica que todos los `.desktop` de `mimeapps.list` existan.
- **`restore.sh` (carpetas XDG):** `restore_user_files()` crea las 9 carpetas XDG antes de ejecutar `xdg-user-dirs-update` para que en un `$HOME` limpio no reasigne todo a `"$HOME/"`. Test con `xdg-user-dirs-update` real en `tests/test-restore.sh`.

### Prioridad media y baja
- **`restore.sh`:**
  - `validate_rollback()` y `rollback_backup()` bloquean el encadenamiento de symlinks dentro de un mismo manifiesto (preflight + revalidación de `validate_user_parent` en bucle).
  - `install_sshd_config()` recarga `sshd.service` solo si está activo (evita abortar `--sshd`/`--all` en instalaciones limpias).
  - `--rollback` rechaza argumento vacío (`""`) y combinaciones con otras piezas (`DO_ROLLBACK=1`).
  - `gsettings` ahora reproduce las 6 claves (`color-scheme`, `gtk-theme`, `icon-theme`, `font-name`, `cursor-theme`, `cursor-size`).
  - `--dry-run` muestra `chmod 700 ~/.ssh` en `$HOME` nuevo e `--iwd` avisa si hay que reiniciar `iwd.service`.
- **`check.sh`:**
  - `LC_MESSAGES=C` en consultas `systemctl`/`mpc` y soporte ES/EN + acumulación de errores en `check_trash`.
  - `check_iwd()` suma `|| true` y verifica `is-active`.
  - `check_nftables()` verifica `ExecMainStartTimestampMonotonic` (descarta `oneshot` nunca iniciado) y exige `ip saddr @trusted_lan_ipv4` junto a los puertos 22/53317.
  - `check_user_files()` controla `authorized_keys.example` y permisos de `~/.ssh` (`700`) y `authorized_keys` (`600`).
  - `check_system_health()` suma `systemctl --user --failed`.
  - Nuevo `check_system_services()` verifica como aviso `tlp.service`, `bluetooth.service`, `systemd-timesyncd.service`, `fstrim.timer` y `paccache.timer`.
  - `check_same_system_file()` distingue archivo ausente en carpeta legible; `check_packages()` tolera archivo sin salto final; `check_session_config()` valida JSON de `waybar-music`.
- **Sesión, Waybar y `.desktop`:**
  - `waybar.service` suma `KillMode=process` (reiniciar Waybar ya no cierra apps lanzadas desde la barra).
  - `mpv.desktop` y `yazi.desktop` recuperan `MimeType=` del sistema (verificado con `gio mime` para `video/x-m4v`, `audio/x-flac`, `inode/directory`) y `GenericName` en español.
  - `clipboard-menu`: `--only-match`, decodificación a temporal antes de `wl-copy` (no vacía el portapapeles al fallar) y confirmación antes de `cliphist wipe`.
  - `screenshot-menu`: captura a temporal antes de `wl-copy` en modos de portapapeles.
  - `40-keybindings.conf`: `pkill -RTMIN+8 -x waybar`.
  - `50-rules.conf`: ancladas con `^...$` las 5 reglas flotantes y retirada la regla huérfana `^foot-music$`.
  - `waybar/config.jsonc`: `"escape": true` en `custom/disk` y `"return-type": "json"` en `custom/music`.
  - `btop.conf`: `save_config_on_exit = false`.
  - Robustez adicional en `waybar-music` (`try/except ValueError`, sin globbing en `current_radio`), `disk-manager` (`try/except`, `exec foot` al abrir Yazi, aviso para discos sin FS), `disk-notify` (guarda `handle_remove`, trim de espacios), `streamrip-menu` (`#fragment` y regiones BCP-47 en mayúsculas), `sway-autostart` (`unset-environment WAYLAND_DISPLAY SWAYSOCK`), `shortcut-help` (cierra si `fuzzel` recibe señal `>= 128`), `fish/config.fish` (`set -gx --`), `battery-menu` (validación numérica de `$full`), `nightlight-mode` y `notification-mode` (manejo de errores).

---

## Bloque 2 — Sistema en vivo (estado y limpieza)

- **Aplicación:** `./restore.sh --no-yazi -y` (respaldo previo en `backups/restore-20261219-112453-399128091-95559`), recarga de Sway (`swaymsg reload`) y reinicio de `waybar.service`, `mako.service` y `disk-notify.service`.
- **`headroom-default.service`:** pasado a bajo demanda (`systemctl --user disable --now headroom-default.service` + `reset-failed`). Memoria usada bajó de `1,4 GiB` a `1,1 GiB` (~300–500 MB recuperados; disponible `6,5 GiB` de `7,6 GiB`). Para reactivarlo al usar Codex: `systemctl --user start headroom-default.service`.
- **Limpieza en disco (~650 MB en `$HOME`):** borrados modelos/datasets viejos del 4/7 en `~/.cache/huggingface/hub/` (conservados `ModernBERT-base` y `kompress-v2-base`), `~/.cache/go-build`, `~/.cache/ncspot`, `~/.cache/ort.pyke.io`, `~/.local/share/uv-venv` y el wallpaper duplicado `~/Imágenes/wallhaven-pomm99_1.jpg`. `~/.cache` bajó de `1,5 GB` a `942 MB`.
- **Actualización del sistema (`pacman -Syu` vía `pkexec`):** 114 paquetes actualizados (incluyendo `linux-zen 7.3.9.zen1-1`, `firefox 162.0.1-2`, `wlroots0.20 0.20.3-1`, `mesa 26.3.2-1`, `polkit 128-2`, `upower 1.91.6-1`, `shellcheck 0.12.0-5`), initramfs regenerado con éxito, 0 `.pacnew`/`.pacsave`, 0 paquetes huérfanos. Conviene reiniciar para arrancar con `7.3.9-zen1-1-zen`.
- **Verificación privilegiada (vía `pkexec`):**
  - `polkit/` (`49-udisks2-storage.rules`, `50-local-power.rules`, modo `644`) y `bootloader/` (`loader.conf`, `arch.conf`): coinciden con el repo.
  - `sshd -t` válido y las 9 directivas efectivas de `sshd -T` confirmadas.
  - `nft list table inet filter`: `input`/`forward` `drop`, `output` `accept`, SSH y LocalSend limitados a `ip saddr @trusted_lan_ipv4` (`192.168.1.0/24`).
  - `journalctl -b -p err`: solo las 4 entradas de firmware/BIOS ya documentadas.
  - `smartctl -H /dev/sda`: `PASSED`.
- **Sin borrar durante esta sesión:** `~/.local/bin/agy.1797688111720302424.old` (305 MB), aún en ejecución tras la auto-actualización de `agy` del 19/12; borrar tras cerrar/reiniciar `agy`.

---

## Bloque 3 — Cuestión estética (Full Mocha)

- **Paleta:** verificado **0 códigos hex fuera de Catppuccin Mocha** en todo `home/`.
- **Waybar:** corregido hover ilegible en `#custom-dnd` (`#11111b` sobre `#fab387`), feedback de hover en `#custom-battery.critical`, texto corto `󰂛  DND`, `max-length` en `bluetooth` (18) y `network` (16), `waybar-music` acortado a 26 chars en JSON con clases (`playing`/`radio`/`paused`/`empty`) e iconos diferenciados (`󰐹` radio, `󰈹` Firefox, `󰓇` Spotify/ncspot, `󰎈` MPD), eliminado espacio fantasma en `clock`, márgenes unificados en `6px`, capitalización coherente y estados atenuados subidos a `Overlay2 #9399b2`.
- **10 glifos Nerd Font corregidos** (verificados contra `JetBrainsMonoNerdFont-Regular.ttf`): `󰂛`/`󰂚` en `notification-mode`, `󰅖` Cancelar/Salir, `󰇪` Expulsar, `󱁌` Desmontar, `󰐹` Radio, `󰈹` Firefox, `󰐥` Power en Waybar, `󰁹` batería BT, `󰀦` confirmación en `power-menu`/`clipboard-menu`.
- **Swaylock, Fuzzel, Mako y menús:** `caps-lock-key-hl-color=a6e3a1ff` en Swaylock; `selection=313244ff` y `radius=12` en Fuzzel; `height=130`, `progress-color=over #313244` y `-h int:value:` en volumen/brillo para Mako; `shortcut-help` con `JetBrainsMono Nerd Font:size=9.5` y columnas alineadas; notificaciones homogéneas (`-a`, sincrónico e icono) en todos los scripts.
- **Full Mocha:** nuevo tema Kvantum `home/.config/Kvantum/catppuccin-mocha-blue/` (reemplaza `KvGnomeDark`), retirada de `GTK_THEME=Adwaita-dark` y `gtk-theme-name` inexistente en GTK4, `Lexend 11` unificado en `qt6ct`, `slurp` Mocha, OSD Mocha + Lexend en `mpv`, `ncmpcpp` corregido (`$/b`, `$3`, `"por"`/`"en"`, `empty_tag_marker = Desconocido`), y nuevas configs Catppuccin Mocha para `zathura`, `imv`, `bat`, `ncspot` y `fzf` (en `fish`).
- **Listas y docs:** `nano` sumado a `docs/pkglist-pacman.txt`; actualizados `docs/inventario-local.md`, `docs/decisiones.md` y `README.md`.

---

## Verificación final y cierre

- **Commits aplicados en `main`:**
  - `ac7c717` — `fix(restore,check): preservar XDG, endurecer rollback y ampliar checks (auditoría 2026-12-19)`
  - `d145888` — `style(theme): pulido visual Full Mocha en Waybar, overlays, Kvantum y utilidades`
  - `c8906e9` — `fix(scripts,session): arreglar audio-output-menu, MIME, glifos y robustez de sesión`
  - `6d3eb84` — `docs: actualizar inventario, decisiones, paquetes y auditoría 2026-12-19`
- **Detalle del estado en vivo y actualización:** ver [auditoria-sistema-2026-12-19.md](auditoria-sistema-2026-12-19.md).
- `./tests/run-all.sh`: OK (sintaxis Bash, TOML, ShellCheck `-S warning`, 5 suites).
- `python tests/test-wallpaper-sway.py`: OK (3/3 casos con Sway real aislado).
- `./check.sh` en vivo (sin `--sudo`): **0 fallos**; controles privilegiados (`polkit/`, `bootloader/`, `sshd`, `nftables`, `journal`, `SMART`) certificados vía `pkexec`.
- Deshacer archivos de usuario: `./restore.sh --rollback backups/restore-20261219-112453-399128091-95559`.

**Queda cerrada la auditoría 2026-12-19: resta reiniciar para levantar `linux-zen 7.3.9-zen1-1-zen`, borrar `~/.local/bin/agy.1797688111720302424.old` y validar visualmente la sesión nueva.**
