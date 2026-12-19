# Pantalla de inicio de sesión: greetd + tuigreet

Es opcional y más que nada estética: reemplaza el `login:` de la consola 1. Después de
la contraseña sigue el camino de siempre: `fish` carga el entorno y lanza Sway.

## Instalar (no la activa)

```sh
./restore.sh --greetd
```

Instala `greetd` y `greetd-tuigreet` y copia `/etc/greetd/config.toml`. El equipo sigue
arrancando como antes. `--all` no la incluye.

## Ensayar sin cerrar la sesión

Abre la misma pantalla en la consola 7. Ahí la contraseña lleva a una terminal, porque
Sway solo se lanza en la consola 1.

```sh
sed 's/^vt = 1$/vt = 7/' greetd/config.toml > /tmp/greetd-ensayo.toml
sudo systemd-run --collect --unit=greetd-ensayo greetd --config /tmp/greetd-ensayo.toml
```

Se vuelve a Sway con `Ctrl+Alt+F1`. Para terminar:

```sh
sudo systemctl stop greetd-ensayo
rm /tmp/greetd-ensayo.toml
```

## Activar

```sh
sudo systemctl enable greetd
```

Rige desde el próximo reinicio. No usar `--now` dentro de Sway: cierra la sesión.
`getty@tty1` se deja habilitado: greetd lo reemplaza mientras está activo.

## Volver atrás

Desde Sway, desde otra consola (`Ctrl+Alt+F2`) o por SSH:

```sh
sudo systemctl disable greetd
```

Al reiniciar vuelve el `login:` de siempre. Para quitarla del todo, después:
`sudo pacman -Rns greetd-tuigreet greetd`.
