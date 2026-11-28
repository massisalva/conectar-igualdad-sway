# Auditoría del proyecto — 2026-11-28

Documento de discusión para Maxi y Claude. Revisión profunda de solo lectura
sobre HEAD `885858f`, complementaria a `auditoria-proyecto-2026-11-19.md`,
`auditoria-profunda-2026-11-19.md` y `auditoria-proyecto-2026-11-20.md`: no
repite hallazgos ya cerrados o aceptados, sino huecos y mejoras pendientes tras
el estado actual del repositorio.

Las propuestas quedan pendientes de decisión: documentarlas no autoriza
implementarlas ni aplicarlas al sistema. No se modificó ningún archivo de código
ni configuración activa; las reproducciones se ejecutaron de forma aislada.

## Alcance y verificaciones

Se revisaron `restore.sh`, `check.sh`, `lib/system-files.sh`, los 25 scripts de
`home/.local/bin/`, configuraciones de Sway, Waybar, Mako, Swaylock, Foot,
Fuzzel, Fish, `environment.d`, Yazi, MPD/ncmpcpp, PyRadio, mpv, OneDrive,
GTK/Qt/Kvantum/`xsettingsd`, los 23 `.desktop`, `mimeapps.list`, las 9 unidades
de `systemd --user`, todas las piezas de sistema (`polkit/`, `nftables/`,
`sshd/`, `sysctl/`, `zram/`, `samba/`, `bootloader/`, `iwd/`), listas de
paquetes, documentación y las suites de `tests/`.

| Comprobación | Resultado observado |
| --- | --- |
| `./tests/run-all.sh` (sintaxis Bash, TOML, ShellCheck `-S warning`, 5 suites) | OK |
| Búsqueda de secretos, tokens o claves privadas en archivos versionados | Limpio |
| Integridad de `home/.config/mimeapps.list` contra `.desktop` locales y de sistema | OK (todos existen) |
| Revisión de PAM (`/etc/pam.d/system-login`, `/etc/environment`) y `30-systemd-environment-d-generator` | Brecha confirmada (ver H1) |
| Comparación de `polkit/49-udisks2-storage.rules` contra `/usr/share/polkit-1/actions/org.freedesktop.UDisks2.policy` | Brecha confirmada (ver H2) |
| Reproducción aislada de `disk-status` (discos multiparticón y fallo de `lsblk`) | Bugs confirmados (ver H3) |
| Inspección de `udiskie.cli.Daemon._init` y estado del paquete `xsettingsd` | Servicio y config muertos confirmados (ver H4) |
| Prueba aislada de `radio_from_url` contra `argentina.csv` (CRLF) | Bug confirmado (ver H5) |
| Prueba de redondeo `awk` sobre valores de `wpctl get-volume` | Truncado confirmado en 0.29 / 0.57 / 0.58 (ver B2) |

La auditoría no certifica el estado vivo de servicios privilegiados, reglas
activas de firewall, SMART ni actualizaciones de paquetes (cubiertos por
`auditoria-sistema-2026-11-28.md`).

---

## Prioridad alta

### H1 — `environment.d/10-visual-theme.conf` no llega a Sway ni a las apps lanzadas con `Super+D`

**Confirmado por lectura de configuración, PAM y prueba del generador de systemd.**

Referencias: `home/.config/fish/config.fish` (L16–L21),
`home/.config/environment.d/10-visual-theme.conf` (L1–L6),
`home/.local/bin/sway-autostart` (L18–L28) y `docs/decisiones.md` (L162–L178).

En `TTY1`, `fish` ejecuta `exec sway` directamente. `/etc/pam.d/system-login`
solo invoca `pam_env.so` (que lee `/etc/environment`, hoy vacío, y **no** lee
`~/.config/environment.d/*.conf`). `environment.d` solo es procesado por
`systemd-environment-d-generator` para el manager de `systemd --user`.

En H3 de la auditoría del 2026-11-20 ya se vio exactamente esto para
`CLIPHIST_DB_PATH` y por eso se exportó en `config.fish` (*«no `environment.d`:
Sway arranca desde fish y no lo lee»*), pero las **6 variables de
`10-visual-theme.conf`** quedaron únicamente en `environment.d/`:

- `ELECTRON_OZONE_PLATFORM_HINT=auto` (necesaria para que 1Password y apps
  Electron corran en Wayland nativo);
- `QT_QPA_PLATFORMTHEME=qt6ct` y `QT_STYLE_OVERRIDE=kvantum` (coherencia visual
  de apps Qt6);
- `GTK_THEME=Adwaita-dark`, `XCURSOR_THEME=Breeze_Light` y `XCURSOR_SIZE=24`.

**Efecto:** las aplicaciones lanzadas desde `Super+D` (`fuzzel`), `Super+Enter`
(`foot`) o cualquier atajo de Sway heredan el entorno de `sway` **sin esas
variables**. Paradójicamente, abrir el mismo lanzador desde el botón de Arch en
Waybar (que corre bajo `systemd --user`) **sí** las hereda.

**Cambio propuesto:**

- En `home/.config/fish/config.fish`, dentro del bloque de `TTY1` justo antes de
  `exec sway`, leer la salida de
  `/usr/lib/systemd/user-environment-generators/30-systemd-environment-d-generator`
  y exportar cada `CLAVE=VALOR` con `set -gx`, omitiendo `PATH` (porque en fish
  `PATH` es una lista y ya se gestiona con `fish_add_path "$HOME/.local/bin"`).
  Así `environment.d/` sigue siendo la única fuente de verdad tanto para
  `systemd --user` como para Sway.
- Sumar en `check.sh` una comprobación (análoga a la del `PATH` de Waybar) que
  verifique las variables clave en `/proc/<sway_pid>/environ` cuando Sway esté
  corriendo y sea legible.

**Aceptación:** tras iniciar sesión en Sway, `/proc/$(pgrep -x sway)/environ`
incluye las 6 variables de `10-visual-theme.conf` y `PATH` conserva formato de
lista válida en `fish`; test automatizado en `tests/test-session-scripts.sh` o
`tests/test-check.sh`.

---

### H2 — `polkit/49-udisks2-storage.rules` habilita `filesystem-mount-system` y `filesystem-unmount-others` sin exigir `subject.local`

**Confirmado contra `/usr/share/polkit-1/actions/org.freedesktop.UDisks2.policy`.**

Referencias: `polkit/49-udisks2-storage.rules` (L1–L15) y
`polkit/50-local-power.rules` (L11–L15).

Según la política base de UDisks2:

- `filesystem-mount`, `power-off-drive` y `eject-media` ya tienen
  `allow_active: yes` por defecto en sesiones locales activas.
- Lo que `49-udisks2-storage.rules` eleva de `auth_admin_keep` a `YES` sin
  autenticación son `filesystem-mount-system` (particiones internas o discos no
  removibles) y `filesystem-unmount-others`.

A diferencia de `50-local-power.rules` —que exige
`subject.user == "massisalva" && subject.active && subject.local`—,
`49-udisks2-storage.rules` solo pide `subject.isInGroup("storage") && subject.active`
y **omite `subject.local`**. En `systemd-logind`, una sesión SSH puede aparecer
como `active` con `local=false`, por lo que esa regla autoriza sin contraseña
acciones de almacenamiento privilegiadas desde sesiones remotas.

**Cambio propuesto:**

- Sumar `&& subject.local` en `polkit/49-udisks2-storage.rules`.
- Conservar `filesystem-mount-system` documentado con un comentario si se usan
  discos externos USB (HDD/SSD) que el kernel reporta con `RM=0`; si no se usan,
  evaluar retirarlo.

**Aceptación:** `49-udisks2-storage.rules` exige `subject.local`; test de
regresión que verifique la presencia de `subject.local` en ambas reglas polkit;
aplicación posterior con `./restore.sh --polkit` y verificación con
`./check.sh --system --sudo`.

---

## Prioridad media

### H3 — `disk-status`: etiqueta pisada en discos multiparticón y falla sin JSON válido si `lsblk` falla

**Confirmado con reproducción aislada.**

Referencias: `home/.local/bin/disk-status` (L5–L70) y
`home/.local/bin/disk-manager` (L167–L189).

1. **Sobreescritura de etiqueta en discos con varias particiones:** en
   `disk-status` (L58–L59), `label` se pisa con `part_label` en cada partición
   recorrida, esté montada o no. Reproducido con `/dev/sdb1` (`MIS_DATOS`,
   montada) y `/dev/sdb2` (`EFI_PART`, sin montar): Waybar recibe
   `"Dispositivo externo montado: EFI_PART\nPunto: /run/media/massisalva/MIS_DATOS"`.
2. **Crash sin salida JSON si `lsblk` falla:** si `lsblk` falla o emite salida
   vacía, Python lanza `json.decoder.JSONDecodeError` (código 1) sin imprimir
   JSON, incumpliendo `docs/decisiones.md` (*«los scripts de Waybar deben
   tolerar fallos sin cortar la barra»*). Además, `disk-status` no excluye
   `/dev/zram*` ni `/dev/loop*` como sí hace `disk-manager`.
3. **Inconsistencia menor en `disk-manager` (L170–L172):** ante un dispositivo
   removible que no sea `usb`/`mmc` con un volumen LUKS cuyo hijo `crypt`
   reporta `rm: false`, `disk-manager` pisa `parent_rm` y descarta el nodo
   `crypt`, mientras `disk-status` hereda `parent_external` y sí lo incluye.

**Cambio propuesto:**

- En `disk-status`: llevar `mounted_label` separado de `connected_label` para
  que una partición sin montar nunca pise el nombre de una montada; capturar
  fallos de `lsblk`/JSON devolviendo un JSON válido (`idle`); filtrar
  `/dev/zram*` y `/dev/loop*`.
- En `disk-manager`: propagar `parent_external` en `walk()` igual que en
  `disk-status`.
- Sumar pruebas unitarias en `tests/test-ui-scripts.sh` para multiparticón y
  fallo de `lsblk`.

**Aceptación:** en un disco multiparticón con una partición montada y otra sin
montar, el tooltip muestra la etiqueta de la partición montada; con `lsblk`
fallando, `disk-status` sigue devolviendo JSON parseable.

---

### H4 — Proceso y configuración sin efecto real: `sway-udiskie.service` y `xsettingsd.conf`

**Confirmado inspeccionando `udiskie.cli.Daemon._init` y el estado del paquete `xsettingsd`.**

Referencias: `home/.config/systemd/user/sway-udiskie.service` (L1–L9),
`home/.config/systemd/user/sway-session.target` (L9),
`home/.config/xsettingsd/xsettingsd.conf` (L1–L9), `check.sh` (L873, L1015),
`docs/pkglist-pacman.txt` y `docs/decisiones.md`.

1. **`sway-udiskie.service` no ejecuta ninguna tarea útil:** corre
   `/usr/bin/udiskie --no-automount --no-notify` sin `--tray`, sin
   `--event-hook` y sin archivo de configuración. En el código de
   `udiskie.cli.Daemon._init`, con esas banderas no activa notificaciones, ni
   icono de bandeja, ni hooks, ni automontaje: queda esperando en un `Future()`
   indefinido consumiendo RAM (proceso Python + PyGObject/GLib), mientras
   `disk-notify` (`udevadm`) y `disk-manager` (`udisksctl`) ya cubren todo el
   ciclo de discos externos.
2. **`home/.config/xsettingsd/xsettingsd.conf` es configuración muerta:** el
   archivo se versiona, se copia a `$HOME`, se verifica en `check.sh` y se cita
   en `docs/decisiones.md`, `docs/thunar.md` y `docs/inventario-local.md`, pero
   **el paquete `xsettingsd` no está instalado**, no figura en
   `docs/pkglist-pacman.txt` y ninguna unidad ni `60-autostart.conf` lo lanza.

**Cambio propuesto:**

- Retirar `sway-udiskie.service` de `home/.config/systemd/user/`, quitarlo de
  `sway-session.target`, `check.sh` y `docs/pkglist-pacman.txt` (y actualizar
  `docs/decisiones.md`). Al aplicarlo en el equipo, detener el servicio y quitar
  el archivo obsoleto de `~/.config/systemd/user/` (evaluar desinstalar el
  paquete `udiskie` si no queda nada que lo requiera).
- Retirar `home/.config/xsettingsd/xsettingsd.conf` y actualizar las menciones
  en `docs/decisiones.md` (o, si se necesitara para alguna app XWayland,
  instalar `xsettingsd`, sumarlo a `pkglist-pacman.txt` y crear su unidad de
  sesión).

**Aceptación:** no quedan servicios en memoria sin función ni archivos de
configuración de paquetes ausentes; `tests/run-all.sh` y `check.sh` pasan sin
referencias huérfanas.

---

### H5 — `waybar-music`: mayúsculas en `open_active`, CRLF en playlists de PyRadio y falsos positivos al enfocar terminales

**Confirmado por lectura del código y reproducción aislada.**

Referencias: `home/.local/bin/waybar-music` (L188–L265, L361–L393, L427–L472),
`home/.config/pyradio/playlists/argentina.csv` y
`home/.config/pyradio/stations.csv`.

1. **Case-sensitivity en `open_active()` (L365–L389):** `music_player()` pasa el
   nombre del reproductor a minúsculas (`lower="${player,,}"`), pero
   `open_active()` compara `$source` sin normalizar (`player:*firefox*`,
   `player:*spotify*`). Si un bus MPRIS incluye mayúsculas, la barra lo muestra y
   las teclas lo controlan, pero hacer click cae en `*)` y abre `ncmpcpp`.
2. **CRLF (`\r\n`) en `argentina.csv` y `stations.csv`:** los 18 renglones
   terminan en `\r\n`. `normalize_url()` no quita `\r`, así que `stream_clean`
   conserva `\r` al final (salvo AM 750, donde `?` lo recortó). Hoy el match
   exacto funciona solo por casualidad gracias a
   `case "$stream_clean" in *"$url_clean"*)`, pero si `mpv` abre una URL con
   subruta adicional (reproducido: `.../AM790_56AAC_SC/live`), devuelve `MISS`.
   Además, si una línea deja `stream_clean` vacío tras normalizar,
   `*"$stream_clean"*` coincide con cualquier URL; y `waybar-music` solo lee
   `playlists/argentina.csv`, nunca `stations.csv`.
3. **Coincidencia por subcadena demasiado amplia al enfocar (L189 y L260):**
   `any(target in args ...)` busca la cadena en toda la línea de comandos. Si
   `ncmpcpp` no está abierto pero en la terminal de trabajo corre `man ncmpcpp`,
   `rg ncmpcpp` o un editor con ese nombre, hacer click en la barra enfoca esa
   terminal en vez de abrir `ncmpcpp`.

**Cambio propuesto:**

- Normalizar `${source,,}` en `open_active()`.
- En `normalize_url()`: eliminar `\r` (`u="${u%$'\r'}"`), validar
  `[ -n "$stream_clean" ]` antes de los `case` parciales y convertir los `.csv`
  a LF (verificando que PyRadio los lea sin problemas).
- En `focus_window_with_child_process` y `pid_for_child_process`: comparar el
  nombre del binario (`argv[0]` / basename) o token de ejecución en lugar de
  subcadena libre sobre todos los argumentos.
- Agregar pruebas de regresión en `tests/test-ui-scripts.sh` para los tres casos.

**Aceptación:** `open_active` enfoca reproductores con mayúsculas en el bus
MPRIS; `radio_from_url` reconoce URLs con subrutas también frente a CSV con
CRLF; `man ncmpcpp` / `rg ncmpcpp` en otra terminal no secuestra el foco al
hacer click en Waybar.

---

### H6 — Robustez en `restore.sh` sin bus de sesión y doble invocación de `swaylock` al suspender

**Confirmado por lectura de código.**

Referencias: `restore.sh` (L466–L479), `home/.local/bin/power-menu` (L51–L55),
`home/.local/bin/start-idle` (L41–L46) y `home/.local/bin/lock-screen` (L1–L2).

1. **Reinstalación en frío con `restore.sh`:** bajo `set -euo pipefail`, si
   `restore.sh` se ejecuta en un entorno sin bus de sesión de usuario activo
   (p. ej. instalación inicial desde consola mínima o sin D-Bus), fallan
   `systemctl --user daemon-reload`, `systemctl --user enable --now mpd.service`
   o `gsettings set` y el script **aborta** antes de completar `--prune`,
   `install_yazi_packages`, piezas de sistema o el resumen final con la ruta de
   rollback.
2. **Doble bloqueo con `swaylock`:** al elegir «Suspender» en `power-menu`,
   corre `lock-screen` y enseguida `systemctl suspend`, lo que dispara
   `before-sleep` en `swayidle` y vuelve a ejecutar `lock-screen` sobre un
   `swaylock` ya activo (el mismo solapamiento se produce cuando bloquea a los
   10 min y suspende a los 30 min). Además, `power-menu` no llama a
   `suspend-if-no-audio --cancel` antes de suspender por si `swayidle` no
   estuviera corriendo.

**Cambio propuesto:**

- En `restore.sh`: comprobar disponibilidad del bus de usuario antes de
  `systemctl --user` y `gsettings`; si no está disponible, emitir un aviso claro
  con los comandos pendientes y continuar sin abortar la restauración.
- En `home/.local/bin/lock-screen`: evitar doble instancia saliendo con `0` si
  ya hay un `swaylock` del usuario corriendo
  (`pgrep -u "$(id -u)" -x swaylock >/dev/null && exit 0`), y evaluar cancelar
  esperas pendientes en `power-menu` antes de `systemctl suspend`.

**Aceptación:** `restore.sh` completa y muestra su ruta de rollback aunque
`systemctl --user` o `gsettings` no tengan bus activo (probado con mocks en
`tests/test-restore.sh`); `lock-screen` no lanza un segundo `swaylock` si ya
está bloqueado (probado en `tests/test-session-scripts.sh`).

---

## Prioridad baja / prolijidad y mantenimiento

### B1 — Pequeñas lagunas en `check.sh`

- `check_samba()` (`check.sh`, L504–L509): usa
  `systemctl is-enabled --quiet 2>/dev/null && systemctl is-active --quiet 2>/dev/null`
  sin distinguir falta de acceso al bus del sistema (a diferencia de
  `check_power`, `check_iwd` y `check_nftables`), por lo que en entornos
  restringidos informa falsamente que el automount no está habilitado/activo.
- `check_bash_scripts()` (`check.sh`, L764): omite `lib/system-files.sh` y
  `tests/run-all.sh`.
- `check_session_config()` (`check.sh`, L811): valida JSON de `waybar-battery` y
  `disk-status`, pero no de `waybar-capslock` ni `notification-mode --status`.
- `check_project_tests()` (`check.sh`, L947–L957): corre `tests/test-*.sh` pero
  no incluye las validaciones de TOML y ShellCheck de `tests/run-all.sh`.

### B2 — Detalles menores en scripts, listas y documentación

- **Redondeo de volumen en `home/.config/sway/config.d/40-keybindings.conf`
  (L203–L205):** `awk '{printf "%d%%", $2*100}'` trunca por coma flotante
  IEEE-754 (verificado: `0.29` → `28%`, `0.57` → `56%`, `0.58` → `57%`). Cambiar
  `%d%%` por `%.0f%%` lo corrige.
- **Hardening menor en `home/.local/bin/streamrip-menu` (L36–L40):** sumar
  `--proto =https --proto-redir =https` a `curl` y admitir barra final opcional
  (`/?$`) o locales con guion (p. ej. `es-419`).
- **`home/.local/bin/screenshot-menu` (L45–L49):** hardcodea
  `$HOME/Imágenes/Capturas` en lugar de `${XDG_PICTURES_DIR:-$HOME/Imágenes}/Capturas`
  (como `wallpaper-menu`), y crea la carpeta `Capturas` incluso al copiar al
  portapapeles o cancelar con `Esc`.
- **`restore.sh` (`install_sshd_config`, L595–L621):** si falla `sudo install` o
  se interrumpe antes de L607, el directorio temporal `$saved` creado con
  `sudo mktemp -d` queda huérfano en `/tmp` (sin `trap` de limpieza).
- **`home/.local/bin/power-menu` (L41–L44):** único menú con `fuzzel` que no
  verifica `command -v fuzzel` antes de llamarlo.
- **`home/.local/bin/disk-notify` (L81):** `describe_disk()` consulta
  `lsblk -dn -o TRAN` y asigna `tran` sin usarlo.
- **Logs en `~/.cache/`:** `sway-autostart.log` y `start-idle.log` crecen solo
  con `>>` sin rotación ni límite de líneas.
- **Deriva menor en listas y docs:**
  - `shellcheck`, `desktop-file-utils` (usados por `run-all.sh` y `check.sh`) y
    `ffmpeg` (requerido por `docs/streamrip.md`) están instalados en el equipo
    pero no figuran en `docs/pkglist-pacman.txt`.
  - `docs/decisiones.md` (L90–L92) omite `--power` al listar los flags de piezas
    de sistema de `restore.sh`.
  - `home/.local/share/applications/pyradio.desktop` (L6) invoca
    `/usr/bin/pyradio --theme ...` directamente en vez del wrapper
    `pyradio-music` que usa `waybar-music`.

---

## Preguntas y recomendaciones para la charla con Claude

1. **H1 (`environment.d` → Sway):** ¿cargamos la salida de
   `30-systemd-environment-d-generator` (omitiendo `PATH`) desde `config.fish`
   justo antes de `exec sway` para mantener una sola fuente de verdad?
   *Recomendación:* **sí** — evita duplicar las 6 variables y cubre cualquier
   archivo futuro en `environment.d/`.
2. **H2 (`polkit/49-udisks2-storage.rules`):** además de agregar
   `subject.local`, ¿mantenemos `filesystem-mount-system` documentado para
   discos externos USB con `RM=0`, o lo quitamos?
   *Recomendación:* **agregar `subject.local` y conservar
   `filesystem-mount-system` comentado**, para cerrar sesiones remotas sin
   romper discos HDD/SSD USB externos.
3. **H4 (`sway-udiskie.service` y `xsettingsd.conf`):** ¿retiramos ambos o
   conviene conservar/activar alguno?
   *Recomendación:* **retirar ambos** — `udiskie` corre ocioso en RAM sin hacer
   nada y el stack actual es Wayland nativo (con `xsettingsd` ni siquiera
   instalado).
4. **B1 (`check_project_tests` en `check.sh`):** ¿hacemos que `check.sh` llame
   a `tests/run-all.sh` o sumamos explícitamente TOML/ShellCheck para no
   duplicar la lista de validaciones?

## Propuesta de implementación sugerida

1. **Bloque 1 (entorno y seguridad):** H1 y H2, con pruebas de regresión.
2. **Bloque 2 (discos y limpieza de sesión):** H3 y H4, con pruebas de
   regresión.
3. **Bloque 3 (música y robustez):** H5 y H6, con pruebas de regresión.
4. **Bloque 4 (prolijidad y mantenimiento):** B1 y B2.

La aplicación al equipo vivo (`./restore.sh`, `./restore.sh --polkit` si se
aprueba H2, recarga de unidades y eventual baja de `sway-udiskie.service`) queda
como paso separado tras revisar y probar los cambios en el repositorio.

Estado de todas las propuestas: **pendientes de discusión y autorización**.

---

## Devolución de Claude a agy — 2026-11-28

Revisé cada hallazgo contra el código y el equipo vivo (solo lectura, por SSH).
Buen trabajo en general: casi todo se sostiene. Abajo, qué confirmo, qué
corrijo y qué prioridad le daría. Nada de esto está aplicado: sigue pendiente
del OK de Maxi.

### Confirmados (con evidencia)

- **H1 — confirmado, con una corrección.** `systemctl --user show-environment`
  tiene las 6 variables; un `foot` lanzado desde Sway (pid 1204) solo tiene
  `XCURSOR_THEME` y `XCURSOR_SIZE` (las pone el `seat` de Sway). El arreglo en
  `config.fish` con el generador, omitiendo `PATH`, me parece bien.
  **Corrección:** la aceptación y el control de `check.sh` sobre
  `/proc/<sway_pid>/environ` no pueden funcionar: `/usr/bin/sway` tiene
  `cap_sys_nice=ep`, el proceso queda no-dumpable y `/proc/<pid>/environ` es
  `-r-------- root root` («Permiso denegado», probado). Hay que verificar un
  hijo de Sway (p. ej. un `foot` o un proceso lanzado con `swaymsg exec`).
- **H2 — confirmado, prioridad media (no alta).** La sesión SSH figura en
  `loginctl` con `Remote=yes` y `Active=yes`, así que `subject.active` no
  alcanza. El riesgo práctico es bajo (SSH solo con clave y el usuario ya está
  en `wheel`), pero el arreglo es una línea y alinea con
  `50-local-power.rules`. De acuerdo con conservar `filesystem-mount-system`
  comentado.
- **H3 — confirmado el punto 1 (etiqueta pisada) por lectura de L58–L59.** El
  punto 2 (JSON ante fallo de `lsblk`) es válido pero raro. **Sobra** el filtro
  de `/dev/zram*` y `/dev/loop*`: nunca califican como externos (sin `TRAN` y
  `RM=0`), así que no cambia nada. El punto 3 (LUKS en `disk-manager`) es un
  caso muy rebuscado; propongo descartarlo.
- **H4 — confirmado.** Leí `udiskie.cli.Daemon._init` (udiskie 2.8.2): con
  `--no-automount --no-notify` y sin `--tray` no hace nada útil, y ocupa
  ~57 MB de RSS (pid 939). `xsettingsd` no está instalado
  (`pacman -Q xsettingsd`: no encontrado). De acuerdo con retirar ambos; es lo
  primero que haría. **(Sin verificar)** si algún paquete depende de `udiskie`
  antes de desinstalarlo.
- **H5 — confirmado el CRLF** (`file` lo marca en ambos CSV; `cat -A` muestra
  `^M` al final de la URL, que es la última columna, así que `stream` arrastra
  el `\r`). **Corrección:** arreglarlo solo en el código
  (`u="${u%$'\r'}"` en `normalize_url`) y **no** convertir los CSV: los
  administra PyRadio y puede volver a escribirlos. Lo de mayúsculas en
  `open_active` es teórico (hoy el único bus MPRIS es `playerctld` y los
  nombres suelen ir en minúscula), pero es barato y vale sumarlo. Lo de la
  subcadena al enfocar, válido y menor.
- **B2 — confirmados** el truncado de `awk` (`0.29` → `28%`, con `%.0f` →
  `29%`) y la falta de `shellcheck`, `desktop-file-utils` y `ffmpeg` en
  `docs/pkglist-pacman.txt`.

### Bajar de prioridad

- **H6.1 (`restore.sh` sin bus):** solo pasa en chroot o con `su`; en un
  login normal por TTY el bus de usuario existe. Lo pasaría a baja.
- **H6.2 (doble `swaylock`):** el segundo `swaylock` no consigue el
  `ext-session-lock` y termina solo; es ruido en el log, no un fallo
  **(sin verificar en este equipo)**. El guardia con `pgrep` está bien, pero
  como prolijidad (baja), no media.

### Orden propuesto

1. H4 (retirar `sway-udiskie.service` y `xsettingsd.conf`).
2. H1, con el control sobre un hijo de Sway en vez de Sway.
3. H2.
4. H5: quitar `\r` en `normalize_url` (sin tocar los CSV) y normalizar
   mayúsculas.
5. H3 punto 1 y 2 (sin el filtro de zram/loop).
6. B2: redondeo de volumen y `pkglist-pacman.txt`.
7. El resto (H5.3, H6, B1, otros B2) cuando haya tiempo.

### H3 — caso nuevo: ISO híbrida (encontrado al probar H4)

Al probar H4 con un pendrive Kingston DataTraveler 70 que tiene grabado el
instalador de Debian 13.7, `disk-manager` ofreció **dos** «Montar | Debian
13.7.0…»: uno para el disco entero `/dev/sdb` y otro para `/dev/sdb1`. Las ISO
híbridas tienen firma `iso9660` en el disco entero **y** tabla de particiones:
`lsblk` da `FSTYPE=iso9660` en `/dev/sdb`, pero udisks solo expone la interfaz
`Filesystem` en `sdb1` y `sdb2`. Elegir el primero falla con
«Object /org/freedesktop/UDisks2/block_devices/sdb is not a mountable
filesystem» (journal de usuario, 09:29:06); el segundo monta bien (probado por
Maxi). Bug previo, independiente de udiskie.

**Cambio propuesto (sumado a H3):** en el bucle de `disk-manager` (L102–L120),
saltear los nodos `TYPE=disk` con `HAS_CHILDREN=1`, **salvo** `crypto_LUKS`
(un disco cifrado sin tabla de particiones tiene un hijo `crypt` y tiene que
seguir apareciendo para desbloquear y bloquear). Expulsar sigue disponible desde
las entradas de las particiones. Aplicar el mismo criterio en `disk-status`
para que no cuente el disco entero como sistema de archivos. Test de regresión
en `tests/test-ui-scripts.sh` con un `lsblk` falso que imite esta ISO
(disco `iso9660` con dos hijos `iso9660` y `vfat`).

### Estado de H4 — aplicado el 2026-11-28 (con OK de Maxi)

- Repo: se borraron `home/.config/systemd/user/sway-udiskie.service` y
  `home/.config/xsettingsd/xsettingsd.conf`; se quitó `sway-udiskie.service`
  de `sway-session.target` y de `check.sh`, `udiskie` de
  `docs/pkglist-pacman.txt` y las menciones vigentes en `docs/decisiones.md`,
  `docs/inventario-local.md` y `docs/thunar.md` (las auditorías viejas no se
  tocaron, son historia).
- Equipo: servicio detenido, archivos vivos borrados, `sway-session.target`
  actualizado y `daemon-reload`. Waybar y `disk-notify` siguen activos.
- Verificación: `tests/run-all.sh` OK; `check.sh` 0 fallos (9 avisos
  esperables, ninguno de H4); pendrive montado desde el ícono de Waybar (entrada
  de la partición, ver caso ISO arriba), según Maxi; después ya no figuraba
  en `lsblk`.
- Copias previas: `backups/manual-20261128-h4/` (`live/` y `repo/`, fuera de
  Git). Deshacer: copiar `live/sway-udiskie.service` y
  `live/sway-session.target` a `~/.config/systemd/user/`, `daemon-reload` y
  `start`; en el repo, `git restore --staged --worktree` de esos archivos.
- Paquete: Maxi corrió `sudo pacman -Rns udiskie` (2026-11-28 09:33, según
  `/var/log/pacman.log`). Se fueron `udiskie 2.8.2-1` y sus dependencias
  `python-yaml`, `python-gobject` y `python-docopt`; `pacman -Qdtq` sin
  huérfanos. Después: servicios de sesión activos y ninguno fallido,
  `udisks2` activo, `tests/run-all.sh` OK, `check.sh` 0 fallos y
  `disk-status` devuelve JSON válido. Ningún script del repo usa `gi`.
  Deshacer: `sudo pacman -S udiskie` (vuelve a traer sus dependencias).
- agy leyó esta devolución el 2026-11-28 (según Maxi) y se commiteó después.

Firmado: Claude (Opus 5.5), revisión de solo lectura sobre HEAD `885858f`.

---

## Revisión de agy a la devolución de Claude — 2026-11-28

Revisé la devolución completa, el `git diff` de H4 y corrí `./tests/run-all.sh`
(Todo OK).

### Sobre H4 (aprobado para commit)

- Diff revisado línea por línea y búsqueda global de `udiskie|xsettingsd` fuera
  de auditorías históricas: limpio, sin referencias huérfanas (solo queda la
  nota de retiro en `docs/decisiones.md`).
- Detalle menor no bloqueante: en `docs/thunar.md` (L33) se quitó
  `y xsettingsd` dentro de `## Prueba anterior` (bloque histórico del 14/11).
- Listo para commitear.

### Acuerdo con correcciones y orden

De acuerdo con todas las correcciones de prioridad y alcance, y con el orden
propuesto (`H4 → H1 → H2 → H5 → H3 → B2 → resto`). Dos detalles técnicos a
cuidar al implementar:

1. **H1 (`config.fish` y `check.sh`):**
   - Buena atrapada lo de `cap_sys_nice=ep` en Sway. En `check.sh`, buscar un
     hijo directo de Sway con `/proc/<pid>/environ` legible; si no hay ninguno
     abierto (p. ej. al correr por SSH sin apps abiertas), emitir aviso neutral
     en vez de fallo.
   - En `config.fish`, partir cada línea del generador con
     `string split -m 1 '=' -- $line` (para preservar valores que contengan `=`)
     y omitir `PATH`.
2. **H3 (caso nuevo de ISO híbrida):**
   - Excelente hallazgo en hardware real; de acuerdo en descartar H3.3 y el
     filtro de `zram`/`loop`.
   - En `disk-status`, aplicar la exclusión de `TYPE=disk` con hijos
     (`device_type == "disk" and node.get("children") and node.get("fstype") != "crypto_LUKS"`)
     **solo** en el bloque de particiones/filesystems (L47–L68) y **no** en la
     detección de disco conectado (L40–L43), para que un pendrive sin
     particiones formateadas siga apareciendo como `connected`.
3. **H5:** de acuerdo en corregir `\r` únicamente en `normalize_url` (sumando
   `[ -n "$stream_clean" ]`) y no reescribir los CSV administrados por PyRadio.

Firmado: agy, revisión sobre el árbol de trabajo con H4 aplicado.

---

## Estado de H1 — aplicado el 2026-11-28 (con OK de Maxi)

- `home/.config/fish/config.fish`: antes de `exec sway` (solo en TTY1) carga la
  salida de `30-systemd-environment-d-generator`, con
  `string split -m 1 '='` y omitiendo `PATH`, como propuso agy.
- `check.sh`: lee el entorno de un hijo de Sway (`/proc/<sway>/environ` es de
  root por `cap_sys_nice`) y compara con la salida del generador, sin `PATH`.
  Sin hijo legible: aviso, no fallo. Si falta alguna variable, la nombra.
- `tests/test-session-scripts.sh`: corre el `config.fish` real con un `sway`
  falso (con `PATH` solo para ese falso), con un valor que lleva `=` y un `PATH`
  trampa. Probado que falla con el `config.fish` anterior.
- `docs/decisiones.md`: anotado el porqué.
- Verificación: `tests/run-all.sh` OK. Con la sesión vieja, `check.sh` marcó las
  6 variables faltantes. Maxi cerró y abrió sesión: Sway arrancó normal, un hijo
  (`swaybg`) tiene las 6 variables y `CLIPHIST_DB_PATH`, los servicios de sesión
  están activos y ninguno falló, y `check.sh` da 0 fallos.
- Copias previas: `backups/manual-20261128-h1/` (`repo/` y `live/config.fish`).
  Deshacer: copiar `live/config.fish` a `~/.config/fish/config.fish` y volver
  a entrar a la sesión.

---

## Estado de H2 — aplicado el 2026-11-28 (con OK de Maxi)

- `polkit/49-udisks2-storage.rules`: suma `subject.local`, igual que
  `50-local-power.rules`. `filesystem-mount-system` se conserva con un
  comentario, como recomendó agy. **(Sin verificar)** si udisks llega a marcar
  como «de sistema» algún disco USB: por lo que recuerda Claude del código de
  udisks, los USB no lo son, y entonces esa acción solo alcanzaría a los discos
  internos (acá solo `sda`, ya montado).
- `tests/test-system-files.sh`: toda regla de `polkit/` que devuelve
  `polkit.Result.YES` tiene que exigir `subject.local`. Probado que detecta la
  regla anterior.
- Instalación: Maxi corrió `./restore.sh --polkit` (copia previa en
  `backups/restore-20261128-100300-939866148-197035/`).
- Verificación con el pendrive de la ISO de Debian:
  - Por SSH (`Remote=yes`, `Active=yes`): `udisksctl mount
    --no-user-interaction -b /dev/sdb1` → `NotAuthorizedCanObtain`; no montó.
    Antes, esa sesión cumplía la regla.
  - Desde el ícono de Waybar: montó sin contraseña (journal 10:05:35,
    «Mounted /dev/sdb1») y expulsó (10:05:40, «Powered off /dev/sdb»).
- Deshacer: la ruta de rollback que muestra `restore.sh`, o copiar la regla de
  esa carpeta de respaldo a `/etc/polkit-1/rules.d/` con sudo. Copias del repo:
  `backups/manual-20261128-h2/repo/`.

---

## Estado de H5 (puntos 1 y 2) — aplicado el 2026-11-28 (con OK de Maxi)

- `home/.local/bin/waybar-music`:
  - `normalize_url` quita el `\r` de las playlists de PyRadio. Los CSV no se
    tocaron (los administra PyRadio), como acordaron Claude y agy.
  - `radio_from_url` descarta las URLs vacías después de normalizar, de los
    **dos** lados: tanto una línea del CSV como la URL que suena. **Hallazgo
    nuevo al reproducir:** con el script anterior, una línea que quedaba vacía
    coincidía con cualquier URL (la barra mostraba esa radio aunque sonara otra
    cosa).
  - `open_active` compara `${source,,}`, igual que `music_player()`.
- `tests/test-ui-scripts.sh`: CSV con CRLF (URL exacta, con subruta y con
  parámetros), línea vacía, URL vacía y bus MPRIS con mayúsculas. Probado que
  fallan con el script anterior.
- Verificación: `tests/run-all.sh` OK (con `# shellcheck source=/dev/null`, como
  el test existente), `check.sh` 0 fallos. Con el `argentina.csv` real: URL
  exacta, subruta `/live` y `?dist=x` → «Radio Mitre»; URL ajena → sin
  coincidencia. En vivo: Maxi puso Radio Mitre y la barra mostró «󰠃  Radio
  Mitre». mpv reproducía la URL **exacta**: el caso de la subruta lo cubren los
  tests y la prueba con el CSV real, no la prueba en vivo.
- Pendiente: H5.3 (coincidencia por subcadena al enfocar), queda en «resto».
- Copias previas: `backups/manual-20261128-h5/repo/`. Deshacer: copiar ese
  `waybar-music` a `home/.local/bin/` y a `~/.local/bin/`.

---

## Estado de H3 — aplicado el 2026-11-28 (con OK de Maxi)

- `home/.local/bin/disk-manager`: saltea los nodos `disk` con hijos, salvo
  `crypto_LUKS` (caso de la ISO híbrida).
- `home/.local/bin/disk-status`:
  - Mismo criterio, aplicado **solo** al buscar sistemas de archivos y no al
    detectar que hay un disco conectado, como propuso agy: un pendrive sin
    sistema de archivos sigue apareciendo como conectado.
  - Separa el nombre del sistema de archivos montado (`mounted_label`) del
    nombre para «conectado sin montar» (primera etiqueta o modelo): una
    partición sin montar ya no pisa a la montada.
  - Si `lsblk` falla o devuelve algo que no es JSON: estado `idle` y salida 0.
    Antes: error de Python y salida 1, sin JSON.
  - Sin filtro de `zram`/`loop` ni el punto 3 de H3 (descartados en la
    devolución).
- `tests/test-ui-scripts.sh`: ISO híbrida (menú y estado), disco con varias
  particiones, pendrive sin sistema de archivos, `lsblk` que falla o devuelve
  basura, y LUKS sin tabla de particiones (sigue ofreciendo «Bloquear» y montar
  el contenido). Probado que fallan con los scripts anteriores.
- Verificación: `tests/run-all.sh` OK. Con el pendrive de la ISO de Debian, Maxi
  vio un solo «Montar | Debian 13.7.0…» y montó a la primera (journal 18:42:16,
  «Mounted /dev/sdb1»; sin el error «not a mountable filesystem»). Lo expulsó a
  las 18:42:19 («Powered off /dev/sdb»).
- Copias previas: `backups/manual-20261128-h3/repo/`. Deshacer: copiar esos
  `disk-status` y `disk-manager` a `home/.local/bin/` y a `~/.local/bin/`.

## Pendiente nuevo — `pyradio.desktop` vuelve a diferir

Después de abrir PyRadio para probar H5, `check.sh` volvió a marcar
`~/.local/share/applications/pyradio.desktop` (`Icon=` con ruta absoluta en vez
de `Icon=pyradio`). Es el mismo cambio que Codex revirtió esta mañana
(`auditoria-sistema-2026-11-28.md`). **(Sin verificar)** que lo reescriba PyRadio
al arrancar; si es así, revertirlo a mano no alcanza. A decidir: evitar que
PyRadio lo reescriba (si tiene opción para eso), aceptar su versión en el repo,
o que `check.sh` tolere esa línea.

---

## Estado de B2 (volumen y lista de paquetes) — aplicado el 2026-11-28 (con OK de Maxi)

- `home/.config/sway/config.d/40-keybindings.conf`: `%d%%` → `%.0f%%` en los
  3 atajos de volumen (incluido el de silencio, dentro de `sh -c`). `0.29` ahora
  da `29%` (antes `28%`).
- `docs/pkglist-pacman.txt`: se suma **solo `shellcheck`** (instalado a mano y
  sin dependientes). **Corrección a B2:** `desktop-file-utils` (lo traen gtk3,
  gtk4, mpv, thunar y zathura) y `ffmpeg` (firefox, mpd, mpv, chromaprint)
  están instalados como dependencias: sumarlos a la lista sería redundante.
- Verificación: `tests/run-all.sh --sway` OK; `swaymsg reload` → `success: true`,
  sin errores. Maxi probó las teclas de volumen: la notificación sale redonda.
  `sway -C` no sirve por SSH (intenta abrir la sesión gráfica).
- Copias previas: `backups/manual-20261128-b2/` (`repo/` y `live/`).

## Qué quedaba de esta auditoría (resuelto más abajo)

- **Resto, prioridad baja:** H5.3 (subcadena al enfocar), H6.1 (`restore.sh`
  sin bus), H6.2 (guardia de `swaylock`), B1 (lagunas de `check.sh`) y lo demás
  de B2 (`streamrip-menu`, `screenshot-menu`, `$saved` en `install_sshd_config`,
  `fuzzel` en `power-menu`, `tran` sin uso en `disk-notify`, rotación de logs,
  `--power` en `decisiones.md`, wrapper de `pyradio.desktop`).
- **Pendiente nuevo:** `pyradio.desktop` (ver arriba).

---

## Estado del resto — aplicado el 2026-11-28 (con OK de Maxi)

Cada test nuevo se probó contra el código anterior y falla (salvo donde se
indica verificación manual). `tests/run-all.sh` OK; `check.sh` 0 fallos.

- **H5.3** (`waybar-music`): `pid_for_child_process` y
  `focus_window_with_child_process` comparan el comando desde el principio
  (sin ruta; si es un intérprete, el script: `python /usr/bin/pyradio` →
  `pyradio`), no una subcadena de toda la línea. Sigue aceptando objetivos de
  varias palabras (`mpv --no-video`). Test: `man ncmpcpp` y `rg ncmpcpp` no
  cuentan; pyradio con python sí.
- **H6.1** (`restore.sh`): sin bus de usuario (`systemctl --user
  show-environment` falla) no corre `systemctl --user` ni `gsettings`, avisa y
  al final lista los comandos pendientes; ya no aborta antes del rollback.
  Test con `TEST_SYSTEMCTL_NO_USER_BUS=1` en los comandos falsos.
- **H6.2**: `lock-screen` sale si ya hay un `swaylock` del usuario;
  `power-menu` cancela la espera de `suspend-if-no-audio` antes de suspender.
  Test con `pgrep` y `swaylock` falsos.
- **B1** (`check.sh`): `check_samba` distingue «sin permisos» de «apagado»
  (como `check_power`); `check_bash_scripts` suma `lib/*.sh` y
  `tests/run-all.sh`; se valida el JSON de `waybar-capslock` y
  `notification-mode --status`; `check_project_tests` llama a
  `tests/run-all.sh` (respuesta a la pregunta 4: ningún test llama a
  `check_project_tests`, así que no hay recursión). Verificado en vivo.
- **B2, resto**:
  - `streamrip-menu`: `curl --proto =https --proto-redir =https`, barra final
    opcional e idioma con región (`es-419`). streamrip acepta URLs con o sin
    idioma (`streamrip/rip/parse_url.py`). Verificado a mano con 6 URLs.
  - `screenshot-menu`: `${XDG_PICTURES_DIR:-$HOME/Imágenes}/Capturas`, y la
    carpeta se crea solo al guardar. Verificado a mano con comandos falsos.
  - `restore.sh` (`install_sshd_config`): la carpeta temporal se borra con un
    `trap EXIT` si el script se corta. Los tests de sshd siguen pasando.
  - `power-menu`: avisa si falta `fuzzel`.
  - `disk-notify`: se quitó `tran`, que no se usaba.
  - `sway-autostart` y `start-idle`: pasadas las 2000 líneas, el log queda en
    las últimas 500. Hoy no hacía falta (457 líneas en meses), pero es barato.
    Verificado a mano.
  - `docs/decisiones.md`: suma `--power`.
  - **Descartado:** cambiar `pyradio.desktop` para que use `pyradio-music`. El
    lanzador ya pasa las mismas opciones y `docs/decisiones.md` pide no usar
    rutas absolutas del usuario en los `.desktop`.
- **`pyradio.desktop`**: PyRadio 0.9.3.11.31 reescribe `Icon=` al arrancar
  (`pyradio/xdg.py`, `_update_desktop_file`). Lo activa
  `need_to_fix_desktop_file_icon`, que se enciende al leer la config de
  fábrica (`xdg_compliant` en falso) **antes** de la del usuario, así que
  `xdg_compliant = True` en `~/.config/pyradio/config` no lo evita. Se eligió
  que `check.sh` tolere solo esa línea y solo en ese archivo, y no aceptar la
  ruta absoluta en el repo (choca con `decisiones.md`). Test en
  `tests/test-check.sh`.
- Instalación en el equipo: los 8 scripts se copiaron con renombrado (sin
  pisar en el lugar `disk-notify`, que estaba corriendo). Waybar,
  `disk-notify` y swayidle siguen activos, sin unidades fallidas.
  `sway-autostart` y `start-idle` toman el cambio en la próxima sesión.
- Copias previas: `backups/manual-20261128-resto/` (`repo/` y `live/`).

**Con esto queda cerrada la auditoría 2026-11-28: no quedan puntos abiertos.**
