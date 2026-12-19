# Decisiones de configuración

Este repositorio guarda la parte reproducible del entorno personal de la
Conectar Igualdad SF20GM7. No intenta ser una copia completa de `$HOME`.

## Qué se versiona

- Configuración de Sway, Waybar, fuzzel, mako, MPD/ncmpcpp, mpv, PyRadio,
  OneDrive, Yazi, Starship, Fastfetch y carpetas XDG, junto con los fondos de
  pantalla de `~/Imágenes/` que están en `home/Imágenes/` (el predeterminado es
  `wallpaper-1qowj1.png`; el elegido en cada equipo queda en `25-fondo.conf`,
  que no se versiona).
- Scripts locales en `~/.local/bin` que forman parte de la sesión.
- Launchers locales en `~/.local/share/applications` cuando corrigen
  comportamiento, asignan workspaces o limpian fuzzel.
- Reglas de polkit, systemd-boot, sshd, nftables, iwd, sysctl, zram, samba y greetd que requieren instalación explícita.
- Listas de paquetes necesarias o recomendadas para reconstruir el entorno.

## Qué no se versiona

- Tokens, bases SQLite, cookies, perfiles de navegador y estado de aplicaciones.
- Claves privadas o material sensible.
- Claves públicas personales en `authorized_keys`.
- Caches, logs y datos que cambian por uso normal.

## Sway y workspaces

Las terminales se diferencian por `app_id` de foot. Sway usa regex para
comparar `app_id`, por eso las reglas deben estar ancladas con `^...$`.

- `foot-term` y `foot` van a `1:term`.
- `firefox` va a `2:web`.
- `foot-music-*` y `foot-streamrip` van a `3:music`.
- `foot-files` y `thunar` van a `4:files`.
- `foot-system` va a `5:system`.

Los launchers de ncmpcpp, ncspot, PyRadio, Streamrip, Yazi y el gestor de discos abren
foot con el `app_id` correspondiente para que fuzzel no dependa del escritorio
actual. Evitar rutas absolutas al usuario en archivos `.desktop`; usar binarios
de `/usr/bin` cuando sea posible.

`sway-session.target` representa la sesión gráfica y activa Waybar, Mako,
swayidle, el agente polkit, disk-notify, sway-cliphist y wlsunset como units de
`systemd --user`.
udiskie se retiró el 2026-11-28 (auditoría H4): con `--no-automount --no-notify`
y sin bandeja no hacía nada; los discos los gestionan `disk-manager`
(`udisksctl`) y `disk-notify`.
Cada proceso obtiene reinicio y logs independientes. `sway-autostart` importa el
entorno gráfico, inicia el target y lo detiene al recibir el evento de cierre de
Sway.

## Inactividad, pantalla y audio

`start-idle` mantiene separados el ahorro de pantalla y la suspensión del
equipo: bloquea la sesión a los 10 minutos, apaga las salidas mediante DPMS a
los 11 minutos y evalúa la suspensión a los 30 minutos de inactividad.

La suspensión automática se delega a `suspend-if-no-audio`. El script consulta
con `pactl` las entradas de audio de PipeWire-Pulse y solo ejecuta
`systemctl suspend` cuando ninguna está reproduciéndose (`Corked: no`). De este
modo la pantalla puede permanecer apagada sin cortar una radio, música o video.
Una reproducción pausada no impide la suspensión.

## Waybar

Waybar prioriza estado útil sin ruido visual:

- lanzador con el icono de Arch (abre/cierra Fuzzel con click y atajos con click derecho);
- música activa;
- reloj;
- Caps Lock solo cuando está activo;
- modo No molestar (DND) cuando está activo;
- discos externos;
- Bluetooth, red, audio, brillo, batería y energía.

Los scripts de Waybar deben ser livianos y tolerar fallos de DBus o servicios
externos sin cortar la barra.

## Fuzzel

fuzzel se usa como lanzador principal. Los `.desktop` locales cumplen dos
funciones:

- ocultar utilidades que no conviene mostrar en el lanzador;
- reemplazar entradas de terminal para asignar `app_id` y workspaces.

## Restauración

`restore.sh` copia `home/` sobre `$HOME`, ajusta permisos de scripts y prepara
directorios esperados. Conserva los permisos de los directorios existentes;
el backup incluye los archivos cuyos permisos endurece y el modo previo de
`~/.ssh`, que el rollback puede recuperar. Si MPD está instalado, habilita e
inicia `mpd.service` como servicio de usuario para completar una instalación nueva.
Las piezas de sistema se instalan solo con flags
explícitos: `--polkit`, `--bootloader`, `--sshd`, `--nftables`, `--iwd`,
`--sysctl`, `--zram`, `--samba`, `--power` y `--greetd` (opcional, fuera de `--all`).

`check.sh` valida que lo versionado y lo instalado coincidan. Para archivos de
sistema protegidos, usar `./check.sh --system --sudo`.

Los archivos de sistema se declaran una sola vez en `lib/system-files.sh`, con
grupo, tipo, origen, destino exacto y permisos. La instalación, la autorización
del rollback y las comparaciones de `check.sh` consultan ese inventario. El
verificador también comprueba los modos de los archivos. El enlace DNS se
registra como enlace; las credenciales locales de Samba quedan fuera del
inventario restaurable.

`/boot` es vfat (`fmask=0177`): todos sus archivos quedan en 600 y `chmod` no
cambia nada. Sus entradas llevan modo `-` en el inventario: se instalan con 644
y no se verifican sus permisos. Si un archivo no se puede leer sin sudo,
`check.sh` avisa una sola vez (por el contenido), no también por los permisos.

Las acciones específicas de cada servicio (validar SSH, comprobar el UUID,
recargar servicios) permanecen en sus funciones para conservar su orden. Las
pruebas del inventario detectan configuraciones sin registrar y ejercitan una
entrada adicional en instalación, rollback y verificación. Se mantienen las
pruebas independientes que rechazan archivos ajenos en las carpetas de sistema.

## Firewall

El firewall local se versiona como `/etc/nftables.conf` y se instala de forma
explícita. La política base bloquea entrada y forwarding, permite salida,
loopback, conexiones establecidas, ICMP/ICMPv6 básico y DHCP cliente.

SSH queda permitido solo desde `192.168.1.0/24`, porque la auditoría de red
mostró `sshd` escuchando en todas las interfaces y sin firewall activo.

LocalSend queda permitido en TCP/UDP 53317 solo desde `192.168.1.0/24`. La
salida continúa abierta y ningún puerto de LocalSend se expone fuera de la LAN
confiable.

## Wi-Fi

Impala reemplaza a nmtui como interfaz de gestión y se abre desde el módulo de
red de Waybar. Como Impala se comunica directamente con iwd, iwd administra la
interfaz Wi-Fi sin una segunda pila de gestión de red.

iwd usa su configuración de red integrada para DHCP y entrega el DNS a
systemd-resolved. Los perfiles de `/var/lib/iwd` contienen secretos y no se
versionan. NetworkManager y `tlp-rdw` se retiran: el complemento RDW no tenía
reglas configuradas y depende de NetworkManager. TLP permanece instalado para
la gestión general de energía.

El dominio regulatorio se fija en `AR` para evitar el estado global genérico
`00` y el fallo del helper `set-wireless-regdom` cuando la variable queda vacía.

## Endurecimiento local

`kernel.kptr_restrict=1` oculta direcciones del kernel a usuarios sin
privilegios. El ajuste se versiona en `sysctl/99-local-hardening.conf` y se
instala explícitamente mediante `./restore.sh --sysctl`.

## Tema visual, cursores y aplicaciones Qt

El entorno unifica el cursor `Breeze_Light` de tamaño 24 en Sway (`10-vars.conf`),
GTK 3/4 (`settings.ini`) y el entorno de usuario
(`environment.d/10-visual-theme.conf`). Allí también se define
`ELECTRON_OZONE_PLATFORM_HINT=auto` para que aplicaciones Electron como
1Password ejecuten directamente sobre Wayland nativo sin requerir Xwayland.
`environment.d/` lo lee solo `systemd --user`; como Sway arranca desde fish,
`config.fish` carga esas mismas variables (menos `PATH`) antes de `exec sway`,
así `environment.d/` sigue siendo la única fuente (auditoría 2026-11-28, H1).

Para asegurar coherencia visual en aplicaciones Qt, la variable
`QT_QPA_PLATFORMTHEME` se define como `qt6ct` (sin exportar `QT_STYLE_OVERRIDE`,
para evitar el aviso de conflicto en `qt6ct`, ya que `qt6ct.conf` fija
`style=kvantum`). Las configuraciones de `qt6ct.conf` y `Kvantum/` (`theme=catppuccin-mocha-blue`,
derivado de `KvGnomeDark` con tokens Catppuccin Mocha) se versionan en `home/.config/`
para garantizar fuente de interfaz `Lexend 10`, fuente monoespaciada `JetBrainsMono Nerd Font`,
iconos `Qogir-Dark` (`qogir-icon-theme`) y tema
oscuro Mocha tras la restauración. En `foot`, `dpi-aware=no` con `size=12` alinea la
escala con los 96 DPI lógicos del resto del escritorio. `fuzzel` usa lo mismo
(`dpi-aware=no`, `Lexend` a `size=12`), con fondo opaco para que el fondo de pantalla
no se trasluzca detrás del texto. En GTK, `restore.sh` aplica las 6 preferencias de
`gsettings` (`color-scheme`, `gtk-theme`, `icon-theme`, `font-name`, `cursor-theme` y
`cursor-size`) sin exportar `GTK_THEME=Adwaita-dark` a GTK4/libadwaita. Para Thunar se
aplica una hoja de estilos Catppuccin Mocha acotada a `.thunar` en
`home/.config/gtk-3.0/gtk.css` sobre `Adwaita-dark`. El ecosistema Mocha se completa con
perfiles versionados para `slurp`, `mpv`, `zathura`, `imv`, `bat`, `ncspot` y `fzf` (en `fish`).

## Zram y gestión de memoria

En este equipo con 8 GiB de RAM se utiliza zram-generator para crear `/dev/zram0`
equivalente al 50 % de la memoria física (`ram / 2`) con compresión `zstd`.

La agresividad de intercambio se fija en `vm.swappiness=100` mediante
`sysctl/99-zram.conf` para favorecer la compresión en RAM frente a la expulsión
de caches o el I/O sobre disco. La configuración del generador se versiona en
`zram/zram-generator.conf` y se instala mediante `./restore.sh --zram`.

## Atajos: el mismo mapa que la ThinkPad

Desde el 2026-12-19 los atajos siguen los de niri en la ThinkPad: `Super` va o abre,
`Super+Shift` lleva la ventana y `Super+Ctrl` con flechas cambia el tamaño, con un solo
atajo por acción. Porqué: 22 de las 53 teclas en común hacían algo distinto en cada
equipo. Se fueron `Super+H/J/K/L` para moverse, el modo `resize`, `Super+Ctrl+1…0` y
enviar una ventana a otro escritorio sin seguirla.

Siguen distintos a propósito `Super+S` (apilar) y `Super+Tab` (escritorio anterior):
Sway no tiene centro de control ni vista general. `Super+F` y `Super+Shift+F` hacen lo
mismo porque Sway no maximiza. `tests/test-atajos.sh` compara los atajos con la guía.

Deshacer: `git revert` del commit que agregó esta sección, `./restore.sh --no-yazi -y` y
`swaymsg reload`. La copia de lo instalado antes está en
`backups/restore-20261219-135648-099335856-34213`.

## Pantalla de inicio de sesión

Desde el 2026-12-19 se entra por `greetd` con `tuigreet`, en lugar del `login:` de la
consola 1. Es estético: no suma seguridad ni velocidad. Se eligió por liviano (unos
4 MB) y porque está en los repositorios de Arch.

- Abre `fish` y no `sway`, para conservar el entorno que carga `config.fish`.
- Sin entrada automática: el disco no está cifrado y entraría cualquiera.
- Sin Plymouth: no hay clave de disco que pedir.
- Colores Catppuccin Mocha: la consola solo tiene 16, y se redefinen antes de abrir
  `tuigreet`. Se descartó `regreet`, que es gráfico: pesa más y necesita un compositor.
- `getty@tty1` queda habilitado como respaldo; `check.sh` lo controla.

Se ensayó en la consola 7 antes de activarlo, y después Maxi probó entrar y salir de
Sway. Reiniciar desde el menú `F12` no figura en el registro de ese día: **(sin
verificar)**.

Deshacer: `sudo systemctl disable greetd` y reiniciar. Detalle en `greetd/README.md`.

## Portapapeles y luz nocturna

En Wayland puro sin Xwayland, el portapapeles se pierde al cerrar la ventana
emisora. Para resolverlo de forma liviana sin consumir recursos de CPU/RAM, se
adoptó `cliphist` supervisado por `sway-session.target`. El menú interactivo
`clipboard-menu` se integra con Fuzzel y el atajo `Super+V`, como en la ThinkPad
(`split v` pasó a `Super+Shift+V`).

La luz nocturna se implementa mediante `wlsunset`, desarrollado en C nativo para
wlroots y Wayland. Se ejecuta como servicio de usuario con las coordenadas de
Argentina (-34.6, -58.4) y transición suave a 4500 K. El helper `nightlight-mode`
provee alternancia manual mediante `Super+Ctrl+S`, emitiendo notificaciones
sincrónicas y formato visual alineado con Mako y Catppuccin.

## Carpeta compartida de la Mac mini (Samba)

Desde el 2026-11-08 la Mac mini de casa comparte una carpeta por Samba (SMB3) para
pasar archivos entre equipos. En esta máquina se monta con `cifs-utils` y un
automount de systemd en `~/Compartido`, en lugar de una línea en `/etc/fstab`:
la carpeta se monta recién al entrar y se desmonta tras 10 minutos sin uso, así
que si la mini está apagada o la Conectar está fuera de casa el arranque no se
traba (`nofail`, `soft`, `TimeoutSec=20`).

Se usa la IP `192.168.1.10` y no `mini.local`, porque `mini.local` también
devuelve una dirección IPv6 de enlace local donde Samba no atiende.

La contraseña de Samba vive solo en `/etc/samba/credenciales-mini` (root, 600) y
no se versiona. Las unidades están en `samba/` y se instalan con
`./restore.sh --samba`; `./check.sh` verifica que coincidan y que el automount
esté activo. La carpeta compartida **no tiene backup** (decisión del dueño): es
para pasar archivos.

## Fondo de pantalla elegido: archivo local

`wallpaper-menu` (Mod+Ctrl+W) guarda el fondo elegido en
`~/.config/sway/config.d/25-fondo.conf`, que no se versiona. El repo conserva el
fondo predeterminado en `20-appearance.conf`; Sway lee `25-fondo.conf` después y
ese gana. La selección apunta al enlace local `~/.local/share/sway/wallpaper`;
el nombre original de la imagen no se interpreta como un comando ni se expande
por Sway. Si falla la aplicación, se recupera el enlace anterior.
Antes (desde el 2026-10-25) el selector reescribía `20-appearance.conf`:
`check.sh` daba fallo cada vez que se cambiaba el fondo y `restore.sh` volvía al
fondo del repo. Borrar `25-fondo.conf` vuelve al predeterminado.

