# Auditoría del sistema — 2026-12-19

Revisión del equipo Conectar Igualdad (`conectar-igualdad`) como parte de la auditoría profunda en tres bloques ([auditoria-proyecto-2026-12-19.md](auditoria-proyecto-2026-12-19.md)). La inspección inicial fue de solo lectura; las limpiezas y la actualización se aplicaron después con autorización de Maxi (y autenticación gráfica vía `pkexec`).

## Resultado

Equipo sano. `./check.sh` en vivo (sin `--sudo`): **0 fallos**; las 6 verificaciones privilegiadas (`polkit/`, `bootloader/`, `sshd -t`/`sshd -T`, `nft list table inet filter`, `journalctl -b -p err` y `smartctl -H /dev/sda`) pasaron al 100 % vía `pkexec`.

| Control | Resultado |
| --- | --- |
| Kernel | `7.3.8-zen1-1-zen` en uso → `linux-zen 7.3.9.zen1-1` instalado (pendiente reiniciar) |
| Unidades fallidas | Ninguna, de sistema ni de usuario |
| Servicios de sistema | `iwd`, `systemd-resolved`, `sshd`, `upower`, `tlp`, `bluetooth`, `systemd-timesyncd`, `fstrim.timer`, `paccache.timer` y `Compartido.automount` habilitados y activos |
| Paquetes | 114 paquetes oficiales actualizados (`pacman -Syu`), 0 `.pacnew`/`.pacsave`, 0 huérfanos |
| SMART de `/dev/sda` | `PASSED` |
| nftables | Reglas vivas confirmadas (`input`/`forward` `drop`, `output` `accept`, SSH y LocalSend 53317 TCP/UDP limitados a `192.168.1.0/24`) |
| SSH | `sshd -t` válido; las 9 directivas efectivas confirmadas (solo clave, solo `massisalva`, sin root) |
| Batería (`BAT1`) | `3,7 Ah` de `4,0 Ah` de diseño (`92,5 %`), estable desde el 2026-11-28 |
| Temperatura | CPU `56 °C` bajo carga de auditoría/ShellCheck, placa `40 °C`, Wi-Fi `48 °C` |
| Arranque completo | `17,995 s` (mejoró respecto a los `20,1 s` del 2026-12-11) |
| Memoria RAM / zram | Bajó de `1,4 GiB` a `1,1 GiB` usados (`6,5 GiB` disponibles de `7,6 GiB`); `/dev/zram0` `3,8 GiB` `zstd` prio 100 (`0 B` usados) |
| Disco raíz (`/dev/sda2`) | `22 GB` usados de `468 GB` (`5 %`) |
| Journal (`-b -p err`) | 4 entradas (las 4 de firmware/BIOS ya documentadas); 0 errores en journal de usuario; uso en disco `225,7 MB` |

## Cambios aplicados en vivo

- **Dotfiles y servicios de sesión:** aplicados con `./restore.sh --no-yazi -y` (respaldo en `backups/restore-20261219-112453-399128091-95559`), recarga de Sway (`swaymsg reload`) y reinicio de `waybar.service` (`KillMode=process`), `mako.service` y `disk-notify.service`.
- **`headroom-default.service` pasado a bajo demanda:** `systemctl --user disable --now headroom-default.service` + `reset-failed`. Antes retenía `506,6 MB` de RAM fijos en reposo. Para levantarlo cuando se use Codex: `systemctl --user start headroom-default.service`.
- **Limpieza en `$HOME` (~650 MB):**
  - Modelos/datasets viejos del 2026-07-04 en `~/.cache/huggingface/hub/` (`wikitext`, `gpt2`, `t5-base`, `bert-base-cased`, `tokenizers-test`, `hf-internal-testing-*`), conservando `ModernBERT-base` y `kompress-v2-base`.
  - `~/.cache/go-build` (`171 MB`), `~/.cache/ncspot` (`248 MB`), `~/.cache/ort.pyke.io` (`87 MB`) y `~/.local/share/uv-venv` (`69 MB`, sin referencias).
  - Duplicado exacto por SHA-256 en `~/Imágenes/wallhaven-pomm99_1.jpg` (`2,9 MB`).
  - `~/.cache` bajó de `1,5 GB` a `942 MB`.
- **Actualización de paquetes (`pkexec pacman -Syu --noconfirm`):** 114 paquetes actualizados (entre ellos `linux-zen 7.3.9.zen1-1`, `firefox 162.0.1-2`, `wlroots0.20 0.20.3-1`, `mesa 26.3.2-1`, `polkit 128-2`, `upower 1.91.6-1`, `shellcheck 0.12.0-5`), initramfs regenerado correctamente.

## Pendiente tras el reinicio

- [x] Verificar `uname -r` → `7.3.9-zen1-1-zen` confirmado (RAM en reposo ~853 MiB / 1,0 GiB; 6,7 GiB disponibles).
- [x] Binario previo de `agy` (`agy.*.old`) ya limpiado al cerrar la sesión anterior.
- [x] Limpieza adicional aplicada: desinstalación completa de Headroom (~1,1 GB) y corrección de `~/.codex/config.toml`, desinstalación de `@google/gemini-cli` y 6 paquetes `pacman` sin uso (`papirus-icon-theme`, `nmap`, `libva-utils`, `bash-completion`, `mtools`, `cava`), instalación oficial de `extra/uv` y limpieza de cachés.
- [x] Pruebas visuales en vivo con capturas en sesión nueva + ajustes de Qt6/Kvantum, Fuzzel, `foot` (`dpi-aware=no`, `size=12`), flotantes, Waybar y Thunar; `docs/media/escritorio.png` actualizado.
- [x] `./check.sh` en vivo (**0 fallos**, solo 6 avisos por falta de `sudo`) y `python3 tests/test-wallpaper-sway.py` (**3/3 OK**). Para certificación privilegiada completa tras el reinicio, correr `./check.sh --system --sudo`.
