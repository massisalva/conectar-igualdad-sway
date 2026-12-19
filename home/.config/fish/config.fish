if status is-interactive
    # Commands to run in interactive sessions can go here
end

# Antigravity CLI y ejecutables de usuario
if test -d "$HOME/.local/bin"
    fish_add_path "$HOME/.local/bin"
end

# Historial del portapapeles en RAM, como sway-cliphist.service: lo heredan Sway
# y lo que se corre a mano (auditoría 2026-11-20, H3).
if set -q XDG_RUNTIME_DIR
    set -gx CLIPHIST_DB_PATH "$XDG_RUNTIME_DIR/cliphist/db"
end

# Arranca Sway si estamos en TTY1
if status is-interactive
    if test -z "$WAYLAND_DISPLAY" -a "$XDG_VTNR" = "1"
        # environment.d/ solo lo lee systemd --user: Sway arranca desde acá y no lo
        # ve. Se cargan sus variables (menos PATH, que fish maneja como lista) para
        # que lo que se abre con atajos tenga el mismo entorno que lo que se abre
        # desde Waybar (auditoría 2026-11-28, H1).
        set -l gen /usr/lib/systemd/user-environment-generators/30-systemd-environment-d-generator
        if test -x $gen
            for line in ($gen)
                set -l kv (string split -m 1 '=' -- $line)
                test (count $kv) -eq 2; or continue
                test "$kv[1]" = PATH; and continue
                set -gx -- $kv[1] $kv[2]
            end
        end
        exec sway
    end
end

# fzf con paleta Catppuccin Mocha
set -gx FZF_DEFAULT_OPTS "\
--color=bg+:#313244,bg:#1e1e2e,spinner:#f5e0dc,hl:#f38ba8 \
--color=fg:#cdd6f4,header:#f38ba8,info:#cba6f7,pointer:#f5e0dc \
--color=marker:#b4befe,fg+:#cdd6f4,prompt:#cba6f7,hl+:#f38ba8 \
--color=selected-bg:#45475a \
--color=border:#6c7086,label:#cdd6f4"

# Starship prompt
if status is-interactive
    if type -q starship
        starship init fish | source
    end
end
