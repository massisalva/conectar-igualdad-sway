# Auditoría visual en vivo - 2026-12-19

Hecha por Claude con capturas de la sesión real (barra, menús, avisos, flotantes,
Yazi, btop, ncmpcpp, Thunar, qt6ct y mosaico) y del bloqueo en un Sway virtual.
Aprobada por Maxi. La base estaba coherente; se afinó lo siguiente.

## Cambios

- **fuzzel:** letra de unos 19 px a 16 px (`dpi-aware=no`, `size=12`), igual que
  `foot`; fondo opaco; prompt entre comillas para no perder el espacio final.
- **Menús:** separadores casi hasta el borde. Su largo depende de `--width` y de la
  fuente: si se cambia uno, hay que volver a ajustarlo.
- **`audio-output-menu`:** usa `fuzzel --index`; el número de la salida aparece solo
  si hay nombres repetidos.
- **Avisos:** doble espacio entre el icono y el título.
- **Starship:** el icono era el de GitLab (U+F0BA0); ahora es el de Arch (U+F08C7).
- **ncmpcpp:** columnas sin color propio; la canción elegida es una sola barra azul.
- **foot:** `bright7=cdd6f4` (el Mocha oficial es `a6adc8`). El contraste de la fila
  elegida en impala y bluetui pasa de 3,0 a 4,6.
- **fastfetch:** CPU sin frecuencia, para que entre en media pantalla.
- **Sway:** al abrir `foot` o `foot-term` desde otro escritorio, la pantalla lo sigue.

## Notas

- El aviso de `qt6ct` desaparece al volver a iniciar sesión: Sway había arrancado con
  `QT_STYLE_OVERRIDE` y la sigue heredando. Comprobado abriéndolo sin esa variable.
- Sin verificar: el texto negro en la vista previa de `qt6ct` (puede ser solo de ella).
- Sin revisar: portapapeles, Firefox, y la barra con música o batería baja.
- Deshacer lo instalado: `./restore.sh --rollback backups/restore-20261219-131515-036418389-181470`.
