# Revisión y mantenimiento — 2026-11-28

Revisión del repositorio y del equipo Conectar Igualdad, realizada con Codex.
Base revisada: `fb553a6`. Los cambios del equipo se aplicaron con autorización
de Maxi; las operaciones privilegiadas se autorizaron gráficamente con Polkit.

## Cambios aplicados

- Se restauró `~/.local/share/applications/pyradio.desktop` desde el repo.
  La única diferencia era `Icon=/home/massisalva/.local/share/pyradio/pyradio.png`
  frente a `Icon=pyradio`. Se confirmó que `/usr/share/icons/pyradio.png`
  pertenece al paquete PyRadio y que ambos PNG son idénticos. El lanzador
  anterior quedó en `backups/manual-20261128-pyradio/pyradio.desktop`, fuera
  de Git. No cambió el comando de lanzamiento.
- Se eliminaron únicamente `libmms 0.6.4-6` y `localsend-debug 1.19.0-1`
  con `pkexec /usr/bin/pacman -R --noconfirm libmms localsend-debug`.
  Ambos estaban marcados como dependencias, sin dependientes obligatorios ni
  opcionales. Se liberaron 41,17 MiB; LocalSend permanece instalado.
  Después, `pacman -Qdtq` no devolvió paquetes huérfanos.

Estos ajustes se hicieron sobre el equipo: los archivos versionados ya tenían
la configuración correcta. Este commit agrega el registro de lo realizado.

## Verificación

- Sintaxis Bash, TOML, ShellCheck y las cinco suites de pruebas de shell: OK.
- Prueba del selector de fondos con Sway aislado: OK fuera del sandbox,
  incluidos nombres con espacios, comillas y caracteres de shell. Dentro
  del sandbox no pudo abrir el socket Wayland.
- PyRadio instalado coincide con el repo tras restaurarlo. Árbol de Git limpio
  antes de agregar este documento. HEAD coincidía con la copia local de
  `origin/main`; no se hizo `git fetch`.
- Todos los servicios de sesión comprobados están activos, sin duplicados de
  swayidle ni disk-notify; no hay unidades fallidas de sistema ni de usuario.
  MPD conecta, el PATH de Waybar incluye `~/.local/bin`, el portapapeles está
  fuera del disco y Samba, UPower y zram pasan sus controles.
- El chequeo `./check.sh --system` fuera del sandbox, después de restaurar
  PyRadio, dio ocho fallos por falta de sudo y un aviso por los huérfanos.
  Tras eliminarlos, se ejecutaron con Polkit las funciones de verificación
  protegidas del mismo `check.sh`, sin correr las pruebas como root:
  **0 fallos y 1 advertencia**. Esto completa los controles pendientes;
  no fue una ejecución integral de `check.sh --system --sudo`.
- SMART de `/dev/sda`: saludable. Polkit y archivos de arranque coinciden con
  el repo; modos de polkit 644. SSH pasa sintaxis y todos los valores efectivos
  esperados. nftables está habilitado y activo, y sus reglas vivas pasan los
  controles de política y accesos de LAN, SSH y LocalSend del verificador.

La advertencia restante corresponde a diez entradas de error del journal:
cuatro mensajes de hardware ya documentados (SGX, TDX, certificado X.509 e
i915), dos abortos de Sway durante las validaciones de esta revisión y cuatro
mensajes de sudo por autenticación no disponible. No se observaron unidades
fallidas ni una caída del compositor de la sesión activa.

## Recursos y batería

| Medición | Resultado |
| --- | --- |
| RAM | 1,7 GiB usados de 7,6 GiB; 5,8 GiB disponibles |
| Swap | 0 usados; zram de aproximadamente 3,8 GiB |
| CPU tras las pruebas | Entre 79 y 91 % libre en una muestra breve; sesión con Codex, no reposo controlado |
| Arranque completo | 20,235 s: firmware 5,044 s, cargador 5,827 s, kernel 1,611 s, initrd 2,479 s y espacio de usuario 5,272 s |
| Objetivo gráfico | Alcanzado a los 4,880 s del espacio de usuario |
| Disco raíz | 31 GiB usados, 414 GiB disponibles; 7 % ocupado |
| Capacidad de batería | 3,7 Ah frente a 4 Ah de diseño: 92,5 % |

Maxi desenchufó el cargador para medir la descarga. Se tomaron siete muestras
cada diez segundos durante un minuto: tensión entre 8,312 y 8,367 V y corriente
entre 0,396 y 0,485 A. El consumo calculado fue de **3,3 a 4,0 W**, con promedio
de aproximadamente **3,6 W**.

La proyección orientativa con esa carga ligera es de **7–8 horas desde llena**.
No es una autonomía medida: el indicador permaneció al 100 % y `charge_now`
no varió en esa muestra. Falta una descarga más larga con uso representativo
para confirmarla. No se cambiaron ajustes de rendimiento o energía.
