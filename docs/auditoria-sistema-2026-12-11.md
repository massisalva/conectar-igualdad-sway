# Auditoría del sistema — 2026-12-11

Revisión del equipo Conectar Igualdad hecha con Claude desde la ThinkPad, por
SSH. La revisión fue de solo lectura; los cambios se aplicaron después, con
autorización de Maxi. Los controles que piden sudo los corrió Maxi.

## Resultado

Equipo sano. `./check.sh --system --sudo`, después de reiniciar y antes de la
limpieza: **0 fallos y 2 advertencias** (los 4 errores de hardware ya
documentados del journal y el binario viejo de `agy`, que se borró después).

| Control | Resultado |
| --- | --- |
| Kernel | `7.3.8-zen1-1-zen`, el instalado |
| Unidades fallidas | Ninguna, de sistema ni de usuario |
| Paquetes | Repositorios al día y sin huérfanos (AUR sin revisar) |
| SMART de `/dev/sda` | Saludable |
| nftables | Reglas vivas aplicadas; entrada con política `drop` |
| SSH | Solo clave, solo `massisalva`, sin root |
| Batería | 3,7 Ah de 4 Ah de diseño (92,5 %), igual que el 2026-11-28 |
| Temperatura de CPU | 41 °C con carga ligera |
| Arranque completo | 20,1 s, igual que el 2026-11-28 |
| Disco raíz | 7 % ocupado antes de la limpieza |

Los volcados de Sway del 2026-12-04 no son de la sesión: el revisado
corresponde a la prueba del selector de fondos con Sway aislado.

## Hallazgos y cambios

- **Carpeta de la mini sin montar.** `pacman -Syu` pasó `linux-zen` de 7.3.7 a
  7.3.8 y quitó los módulos del kernel en uso; `cifs` no se podía cargar
  (`cifs filesystem not supported by the system`). Se resolvió al reiniciar.
  Después de actualizar el kernel, reiniciar antes de buscar otra causa.
- **`check.sh` fallaba por ShellCheck 0.12.0.** El aviso nuevo SC2337 marcó 23
  tuberías hacia `grep -q` con `pipefail`. Corregido en `c699df6`; las cinco
  suites, la sintaxis, TOML y ShellCheck pasan.
- **Fondo nuevo versionado:** `wallpaper-arch-mocha-sharp-pr.png` (`5a409cd`).
  El predeterminado no cambió.
- **Limpieza, unos 3,9 GB:** `agy.1796568628655197916.old` (sin procesos que lo
  usaran), la caché de `yay` y la de `npm` (`npm cache clean --force`). Con la
  caché de `yay` se fue `vcs.json`, donde sigue las versiones de los paquetes
  `-git`; `yay -Y --gendb` no lo volvió a crear. Solo lo usa `yay --devel`, que
  está apagado (`devel: false`), y el único paquete `-git` es
  `lexend-fonts-git`: las actualizaciones normales no cambian.
- **Permisos de `~/Música`:** 648 archivos estaban en 777. Se aplicó
  `chmod -R go-w ~/Música`; MPD sigue leyendo la biblioteca. Los permisos
  anteriores quedaron en `backups/manual-20261211-musica/permisos-antes.tsv`,
  fuera de Git.
- **Restos de Rust y Flutter, unos 3,7 GB:** borrados `~/.rustup`, `~/.cargo`,
  `~/.pub-cache`, `~/.dart-tool` y `~/.flutter`. Sin comandos, enlaces,
  proyectos ni configuración que los usaran. `~/.pub-cache` y `~/.dart-tool`
  tienen fechas de las compilaciones de `localsend` desde AUR (2026-11-28 y
  2026-12-04), que instala `rust` y `fvm` y después los quita: pueden volver a
  aparecer si se lo compila de nuevo.
- **LocalSend pasa a `localsend-bin` 1.19.0-3** (lo instaló Maxi). Compilar
  `localsend` tardaba casi media hora por actualización y dejaba esos restos;
  el nuevo baja el paquete ya compilado de las publicaciones del proyecto en
  GitHub. `docs/pkglist-aur.txt` actualizado. Verificado: `pacman -Qkk` sin
  archivos alterados y sin huérfanos. Falta probar una transferencia.
  Deshacer: `yay -S localsend` y volver atrás la línea de la lista.

## Sin tocar

- Headroom ocupa unos 500 MB de RAM aunque no se use Codex.
