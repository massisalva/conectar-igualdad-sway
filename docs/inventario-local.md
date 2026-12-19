# Inventario Sway / Waybar - Conectar Igualdad SF20GM7

## Equipo

- Hostname: conectar-igualdad
- Usuario: massisalva
- Sistema: Arch Linux
- Entorno: Sway + Waybar + foot + fuzzel + mako
- Estilo visual: Catppuccin

## Sway

Archivo principal:

- ~/.config/sway/config

Configuración modular:

- ~/.config/sway/config.d/00-palette.conf
- ~/.config/sway/config.d/10-vars.conf
- ~/.config/sway/config.d/20-appearance.conf
- ~/.config/sway/config.d/30-input.conf
- ~/.config/sway/config.d/40-keybindings.conf
- ~/.config/sway/config.d/50-rules.conf
- ~/.config/sway/config.d/60-autostart.conf

El archivo principal solo incluye:

- include ~/.config/sway/config.d/*.conf
- include /etc/sway/config.d/*

## Escritorios

Categorías:

- 1:term: terminales generales (`foot`, `foot-term`).
- 2:web: navegador (`firefox`).
- 3:music: reproductores y descargas (`foot-music-ncmpcpp`, `foot-music-ncspot`, `foot-music-pyradio`, `foot-streamrip`).
- 4:files: archivos (`foot-files` con Yazi y `thunar`).
- 5:system: monitoreo y sistema (`foot-system` con btop).
- 6-10: reserva para chat, media, trabajo, laboratorio o uso temporal.

## Waybar

Archivos:

- ~/.config/waybar/config.jsonc
- ~/.config/waybar/style.css

Módulos activos:

- lanzador (`custom/launcher`: logo Arch; click abre/cierra Fuzzel, click derecho abre atajos)
- workspaces
- música
- reloj
- mayúsculas activadas
- no molestar (DND)
- discos
- Bluetooth
- red
- audio
- brillo
- batería
- power

El reloj nativo usa formato localizado en español, alterna la fecha completa
con click y muestra el calendario del mes al pasar el cursor.

## Música

### Streamrip (2026-11-15)

- Instalado con `uv tool install --python 3.12 streamrip`: versión 2.1.0 en un entorno aislado. FFmpeg ya estaba disponible.
- Configuración local: `~/.config/streamrip/config.toml`, permisos `600`. La cookie ARL de Deezer no se versiona; el directorio está excluido en `.gitignore`.
- Deezer usa `quality = 1` (MP3 a 320 kbps) y `use_deezloader = false`, con la cuenta propia. El FLAC descargado antes de este ajuste se conserva.
- Descargas en `~/Música/streamrip`, con `source_subdirectories = true`, `add_singles_to_folder = true` y `folder_format = "{albumartist} - {title} ({year})"`. MPD indexa `~/Música` y ncmpcpp usa esa misma ruta.
- `~/.local/bin/streamrip-menu` ofrece descarga por enlace (`deezer.com`, `deezer.page.link` y resolución con `curl` de enlaces cortos `link.deezer.com/s/...`), búsqueda de canciones, álbumes, artistas y playlists, opción para forzar re-descarga ignorando el historial (`--no-db`), acceso a ncmpcpp y actualización manual de MPD.
- Al terminar una operación de descarga, incluso con errores parciales, intenta actualizar MPD con `mpc update --wait` y notifica el resultado por Mako.
- `rip` figura en `docs/local-bin-keep.txt` para que `restore.sh --prune` y `check.sh` lo preserven como ejecutable externo legítimo; `check.sh` valida que `~/.config/streamrip/config.toml` conserve permisos `600`.
- El acceso `streamrip.desktop` abre el menú en Foot con `app_id=foot-streamrip`. Sway lo asigna a `3:music` y enfoca la ventana al abrirla.
- Icono SVG propio en `~/.local/share/icons/hicolor/scalable/apps/streamrip.svg`, con ondas de audio, flecha de descarga y paleta Catppuccin.
- Para reconstruir la configuración y vincular la cuenta, ver [streamrip.md](streamrip.md). La restauración de dotfiles no instala herramientas de uv ni restaura credenciales.

### Reproductores

Script:

- ~/.local/bin/pyradio-music
- ~/.local/bin/waybar-music

Fuentes detectadas:

- PyRadio / mpv
- MPD / ncmpcpp
- ncspot / Spotify vía playerctl
- Firefox vía playerctl/MPRIS

Interacciones de Waybar:

- Click izquierdo: abre el reproductor activo.
- Click derecho: reproduce o pausa el reproductor activo.
- Scroll arriba/abajo: siguiente/anterior en el reproductor activo.

Estado:

- El watcher de Waybar muestra vacío al arrancar y demora la primera consulta de
  reproductores para no cargar el inicio de la sesión.
- MPD/ncmpcpp, ncspot, PyRadio y Firefox intentan enfocar la instancia activa antes de abrir otra.
- ncmpcpp, ncspot y PyRadio abren foot con app_id propio si no hay una sesión activa.
- Firefox abre/reutiliza el navegador si no hay una ventana enfocable.
- PyRadio se lanza con `pyradio-music`, que fuerza Catppuccin Mocha y `mpv`.
- PyRadio usa un perfil de mpv con volumen normalizado.
- PyRadio usa modo XDG explícito: config en `~/.config/pyradio`, datos en `~/.local/share/pyradio` y estado en `~/.local/state/pyradio`.
- PyRadio mantiene creado `~/pyradio-recordings` para evitar fallos al preparar logs/grabaciones.
- Las ventanas de música se asignan al workspace `3:music`.
- ncmpcpp, ncspot, PyRadio y el gestor de discos abren foot con `app_id` de música/archivos para caer directo en `3:music` o `4:files`.
- La entrada local de PyRadio usa el mismo tema y reproductor que `pyradio-music`.

## Autostart

Script:

- ~/.local/bin/sway-autostart

Estado importante:

- Las apps gráficas se lanzan vía `swaymsg exec` salvo Waybar y Mako, que
  arrancan como units de `systemd --user`.
- El script de autostart importa el entorno Wayland antes de pedir los units.
- Waybar queda en `waybar.service` dentro del slice de usuario.
- Waybar se pide junto con Mako, sin delay artificial en el autostart.
- Waybar usa una unit de usuario versionada en `~/.config/systemd/user/waybar.service`
  sin `Requisite=graphical-session.target`, porque Sway no siempre deja activo
  `graphical-session.target` antes del autostart.
- El log de autostart incluye timestamps por etapa para auditar regresiones.

Procesos lanzados:

- mako.service
- waybar.service
- sway-polkit-agent.service (polkit-gnome-authentication-agent-1)
- disk-notify.service
- swayidle.service
- sway-cliphist.service
- wlsunset.service

## Inicio de sesión

- `greetd.service` con `tuigreet` en la consola 1; configuración en `/etc/greetd/config.toml`.
- Recorrido: `tuigreet` → `fish` → `config.fish` carga el entorno → Sway.
- `tuigreet` recuerda el último usuario en `/var/cache/tuigreet`.
- Respaldo: `getty@tty1` habilitado, otra consola (`Ctrl+Alt+F2`) o SSH.

## Power menu

Script:

- ~/.local/bin/power-menu

Acciones:

- Bloquear
- Suspender
- Reiniciar
- Apagar
- Salir de Sway
- Cancelar

Suspender, reiniciar, apagar y salir de Sway piden confirmación en fuzzel.

Estado post-auditoría:

- power-menu notifica fallos de bloqueo, suspensión, reinicio, apagado o salida de Sway.
- start-idle valida entorno Wayland/Sway antes de lanzar swayidle.
- start-idle limita el reinicio de swayidle al perfil gestionado por este script.
- A los 11 minutos de inactividad apaga la pantalla, pero conserva el audio.
- A los 30 minutos solo suspende si no hay una salida de audio reproduciéndose;
  así, la radio, la música o un video no se interrumpen.

## Polkit energía

Regla:

- /etc/polkit-1/rules.d/50-local-power.rules

Permite a massisalva, desde sesión local activa, ejecutar sin contraseña:

- org.freedesktop.login1.power-off
- org.freedesktop.login1.power-off-multiple-sessions
- org.freedesktop.login1.reboot
- org.freedesktop.login1.reboot-multiple-sessions
- org.freedesktop.login1.suspend
- org.freedesktop.login1.suspend-multiple-sessions

No se tocó sudoers.

## Polkit discos

Regla:

- /etc/polkit-1/rules.d/49-udisks2-storage.rules

Permite montar, desmontar, expulsar y apagar discos sin contraseña a usuarios activos del grupo `storage` en sesión local (`subject.local`).

## Discos

Scripts:

- ~/.local/bin/disk-manager
- ~/.local/bin/disk-status
- ~/.local/bin/disk-notify

Estado:

- Waybar cambia color según estado de disco.
- disk-manager usa lsblk -J + Python.
- disk-manager valida dependencias críticas antes de mostrar el menú.
- Soporta etiquetas con espacios.
- disk-manager no usa sudo; monta, desmonta y expulsa con udisksctl.
- disk-manager lista USB, MMC y dispositivos removibles; excluye /, /boot, /boot/*, [SWAP], zram y loop.
- disk-status usa el mismo criterio de USB/MMC/removible que disk-manager.
- disk-notify tolera fallos de notify-send sin cortar el monitor.

## Teclado

Ayuda y controles:

- `Mod+H` abre una guía interactiva de atajos por categorías en menús de fuzzel.
- `Mod+V` abre el selector e historial del portapapeles con fuzzel (`cliphist`).
- `Mod+Ctrl+W` abre el selector de fondos de pantalla con fuzzel. Aplica el fondo
  al momento y conserva la selección tras reiniciar Sway en
  `~/.config/sway/config.d/25-fondo.conf`, un archivo local que no se versiona
  (el repo conserva el fondo predeterminado en `20-appearance.conf`).
- Las teclas multimedia controlan reproducción, pistas y micrófono mediante
  `waybar-music` y `wpctl`.
- `Mod+N` cierra la última notificación, `Mod+Shift+N` la recupera y
  `Mod+Ctrl+N` alterna el modo No molestar.

Script:

- ~/.local/bin/waybar-capslock

Estado:

- Waybar muestra un indicador solo cuando Caps Lock está activo.
- El script lee `/sys/class/leds/input*::capslock/brightness`, sin depender de X11.
- El módulo usa `interval: "once"` y se actualiza al instante por señal (`RTMIN+8`) al soltar Caps Lock.

## Touchpad

- Toque para hacer click y desplazamiento natural.
- Desplazamiento con dos dedos.
- Click secundario apoyando dos dedos y presionando el touchpad.
- Perfil de aceleración adaptativo y bloqueo mientras se escribe.

## btop, Starship, Fastfetch y tema visual

- `btop` usa un tema Catppuccin Mocha local (`~/.config/btop/themes/catppuccin_mocha.theme`), coherente con Sway, Waybar y Foot, y cuenta con launcher local (`~/.local/share/applications/btop.desktop`) que lo abre en `5:system`.
- `starship` (`~/.config/starship.toml`) y `fastfetch` (`~/.config/fastfetch/config.jsonc`) se versionan con formato compacto y paleta Catppuccin Mocha.
- Los fondos de pantalla se versionan en `home/Imágenes/` (`wallpaper.png`, 1366×768, el original; desde el 2026-10-25 `wallpaper-1qowj1.png`, `wallpaper-k8jjxd.jpg` y `wallpaper-zpvj1g.png`; y desde el 2026-11-14 las variantes `wallpaper-arch-mocha*.png`). El predeterminado es `wallpaper-1qowj1.png` (`20-appearance.conf`); el que se elige con `wallpaper-menu` queda en `~/.config/sway/config.d/25-fondo.conf`, local, y su imagen puede no estar en el repo.
- GTK 3/4, `qt6ct` y `Kvantum` (`~/.config/Kvantum/kvantum.kvconfig` con `catppuccin-mocha-blue`) comparten cursor `Breeze_Light`, iconos `Qogir-Dark` (`qogir-icon-theme`) y tipografía `Lexend 10` (`foot` usa `JetBrainsMono Nerd Font` a `size=12` con `dpi-aware=no`). Thunar suma reglas Catppuccin Mocha en `~/.config/gtk-3.0/gtk.css` limitadas a `.thunar`, y el resto de utilidades (`slurp`, `mpv`, `zathura`, `imv`, `bat`, `ncspot`, `fzf`) comparten la misma paleta Mocha.

## Batería

Scripts:

- ~/.local/bin/waybar-battery
- ~/.local/bin/battery-menu

Estado:

- Waybar usa `custom/battery` en lugar del módulo nativo `battery`.
- `waybar-battery` lee `/sys/class/power_supply` directamente para evitar esperas de UPower/DBus al inicio.
- Click izquierdo: abre el detalle de batería en foot (`battery-menu` valida `foot` antes de ejecutar).
- Batería detectada: `BAT1` (equipo `SF20GM7`, salud ~92,5 %).
- UPower habilitado y activo para actuar con batería crítica (2 %).

## Audio

Scripts:

- ~/.local/bin/audio-menu
- ~/.local/bin/audio-output-menu

Estado:

- PipeWire / PipeWire-Pulse / WirePlumber funcionando.
- Click izquierdo: pulsemixer flotante.
- Click derecho: selector de salida con fuzzel.
- audio-menu y audio-output-menu validan dependencias antes de ejecutar.
- WirePlumber conserva preferencia persistente por salidas Bluetooth conocidas cuando están disponibles.

## Bluetooth

Script:

- ~/.local/bin/bluetooth-menu

Usa bluetui dentro de foot flotante.

Estado:

- bluetooth-menu valida foot y bluetui antes de ejecutar.
- bluetooth.service activo.
- Controlador hci0 encendido y sin rfkill.
- El módulo nativo de Bluetooth de Waybar muestra el nombre del dispositivo
  conectado y agrega su porcentaje cuando BlueZ publica `org.bluez.Battery1`.
- Si el dispositivo no informa batería, Waybar conserva el formato con solo el
  nombre. La JBL Charge 5 fue comprobada en ese caso aun con los servicios
  resueltos, por lo que no ofrece un porcentaje utilizable mediante BlueZ.

## Red

Scripts:

- ~/.local/bin/network-menu

Usa Impala dentro de foot flotante. Impala administra iwd directamente.

Estado:

- network-menu valida foot e Impala antes de ejecutar.
- iwd administra la interfaz Wi-Fi y obtiene red mediante DHCP.
- systemd-resolved recibe de iwd la configuración DNS.
- NetworkManager y tlp-rdw no están instalados; TLP permanece activo.

## Capturas

Script:

- ~/.local/bin/screenshot-menu

Atajos:

- Print: región
- Shift+Print: ventana enfocada
- Ctrl+Print: pantalla completa
- Mod+Shift+s: menú interactivo (incluye copiar sin guardar)

Las tres primeras guardan y copian al portapapeles.

Usa:

- grim
- slurp
- wl-copy
- fuzzel
- notify-send

Estado:

- screenshot-menu valida dependencias según el modo usado.
- screenshot-menu valida WAYLAND_DISPLAY y SWAYSOCK antes de capturar.
- screenshot-menu acepta una ruta de salida como segundo argumento para generar capturas versionables.
- Las notificaciones no cortan el script si DBus o notify-send fallan.

## Portapapeles

Script y servicio:

- ~/.local/bin/clipboard-menu
- ~/.config/systemd/user/sway-cliphist.service

Atajo:

- `Mod+V`: menú interactivo de historial con fuzzel y decodificación automática.

Estado:

- Daemon de captura `wl-paste --watch cliphist -max-items 100 store` integrado a `sway-session.target`, con `CLIPHIST_DB_PATH=%t/cliphist/db` (en RAM, nunca en disco) y `ExecStartPre=/usr/bin/cliphist wipe` al iniciar sesión.
- Conserva el contenido del portapapeles aun tras cerrar la aplicación de origen.
- Permite buscar en el historial (`--only-match`) o vaciarlo con confirmación.

## Luz nocturna

Script y servicio:

- ~/.local/bin/nightlight-mode
- ~/.config/systemd/user/wlsunset.service

Atajo:

- `Mod+Ctrl+S`: alternar activación del filtro de luz nocturna con notificación.

Estado:

- Administrado por `wlsunset`, ligero (C puro para Wayland/wlroots).
- Supervisado bajo `sway-session.target`.
- Coordenadas geográficas configuradas para Argentina (-34.6, -58.4) con cálculo solar automático y transición a 4500K.

## Brillo

Estado:

- Waybar solo informa brillo.
- El brillo real se controla con teclas físicas.
- Dispositivo: intel_backlight.

## Mako

Archivo:

- ~/.config/mako/config

Estado:

- Tema Catppuccin.
- Notificaciones de volumen y brillo usan x-canonical-private-synchronous para evitar apilado.

## Fuzzel

Archivo:

- ~/.config/fuzzel/fuzzel.ini

Estado:

- Tema Catppuccin.
- Centrado.
- Fuente Lexend.
- Bordes redondeados.
- Iconos habilitados con tema `Qogir-Dark`.
- Las entradas locales de MPD (`ncmpcpp` y `Actualizar música`) usan el icono `mpd`.
- Hay overrides locales `NoDisplay=true` para utilidades, duplicados y helpers que no conviene mostrar en el lanzador.
- Los overrides locales de `.desktop` se versionan porque definen el resultado visible de fuzzel.
- Desde el 2026-11-15 se ocultan con `NoDisplay=true` los accesos `libreoffice-startcenter.desktop`, `xfce4-about.desktop` y `music-update.desktop`. Los programas siguen instalados; Writer, Calc, Impress y Draw conservan sus accesos. `music-update` sigue disponible por terminal.

## Bootloader

Bootloader:

- systemd-boot

Archivos:

- /boot/loader/loader.conf
- /boot/loader/entries/arch.conf

Cambio aplicado:

- console-mode auto -> console-mode max

Resultado:

- Menú de arranque se ve correctamente, con mejor resolución visual.

## Kernel cmdline

Entrada principal:

- /boot/loader/entries/arch.conf

Opciones relevantes:

- quiet
- loglevel=3

Estado post-reinicio:

- Cmdline efectiva: `root=UUID=f0a05552-b72c-4acb-b5f5-385c81612743 rw quiet loglevel=3`.
- GPU: Intel GeminiLake UHD Graphics 600 `[8086:3185]`, driver en uso: `i915`.
- Kernel: `7.0.11-zen1-1-zen`.
- i915 inicializa correctamente, carga `i915/glk_dmc_ver1_04.bin`, registra framebuffer `i915drmfb` y queda activo.
- Persisten estos mensajes de firmware/BIOS: `Unknown revision 0x06`, `Unknown revid 0x06`, `conflict detected with stolen region: [mem 0x7c000000-0x7fffffff]`, `couldn't get memory information`, `RC6 and powersaving disabled by BIOS`.
- `modinfo i915` no lista `stolen_reserved_size` como parámetro disponible en este kernel; no se deja `i915.stolen_reserved_size=0` en la cmdline.
- Se considera warning conocido de firmware/BIOS en este equipo mientras no haya síntomas: la computadora funciona correctamente y no vale la pena insistir con más parámetros de kernel.

Verificación gráfica post-reinicio:

- Sway, Waybar, Mako, swayidle, PipeWire, WirePlumber y PipeWire-Pulse quedan corriendo en la sesión local.
- DRM expone `card1` y `renderD128` sobre `0000:00:02.0`.
- Panel interno `eDP-1`: `connected`, `enabled`, modo `1366x768`.
- HDMI `HDMI-A-1`: `disconnected`, `disabled`.
- No aparecen mensajes de `flip`, `atomic`, `hang`, `reset`, `stuck`, `timeout`, `vblank` ni errores wlroots/Sway asociados a i915 en el journal del boot.

## Pendientes menores para pulido final

- Probar preferencia Bluetooth de audio conectando JBL/LG.
- Revisar warning menor: Bluetooth default system config hci0.

## Verificación y restauración

Scripts:

- ./restore.sh
- ./check.sh

Estado:

- restore.sh soporta `--dry-run` para revisar acciones sin copiar ni instalar.
- En dry-run, los permisos de ~/.local/bin se simulan desde los scripts versionados en el repo.
- check.sh verifica paquetes, comandos, archivos de usuario, scripts, XDG, Yazi, polkit, bootloader y estado Git.
- check.sh usa sudo no interactivo solo con `--system` (cuando ya hay ticket activo); con `--sudo` pide contraseña en terminal interactiva para comparar archivos protegidos y estado efectivo.

## Ajuste final disk-notify

Se detectó que ~/.local/bin/disk-notify había quedado vacío.

Se recreó el script para:

- escuchar eventos de udev sobre dispositivos block;
- notificar solo discos externos/removibles;
- evitar notificaciones duplicadas durante la misma sesión;
- no duplicar avisos al montar desde disk-manager;
- usar x-canonical-private-synchronous:disk-notify para no apilar notificaciones.

Estado final: probado y funcionando correctamente.
