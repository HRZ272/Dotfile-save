source /usr/share/cachyos-fish-config/cachyos-config.fish

# overwrite greeting
# potentially disabling fastfetch
#function fish_greeting
#    # smth smth
#end

abbr -a fs 'flatpak run com.github.tchx84.Flatseal'
abbr -a wps 'flatpak run com.wps.Office'
bind ctrl-left backward-word
bind ctrl-right forward-word
# HRZ DYNAMIC THEME
set -g HRZ_MODE_FILE "$HOME/.local/state/hrz-theme/mode"

function hrz_apply_fish_colors
    set -l mode crystal
    if test -f "$HRZ_MODE_FILE"
        set mode (string trim < "$HRZ_MODE_FILE")
    end

    if test "$mode" = hole
        set -g fish_color_normal FFD2A0
        set -g fish_color_command FF963C
        set -g fish_color_keyword FFAF55
        set -g fish_color_quote FFCA8A
        set -g fish_color_redirection FF963C
        set -g fish_color_end D97927
        set -g fish_color_error FF6B50
        set -g fish_color_param FFE0BD
        set -g fish_color_comment 95613D
        set -g fish_color_operator FFAF55
        set -g fish_color_escape FFCA8A
        set -g fish_color_autosuggestion 805C43
        set -g fish_color_selection --background=59351F
        set -g fish_color_search_match --background=75451F
    else
        set -g fish_color_normal C7B1FF
        set -g fish_color_command A879E8
        set -g fish_color_keyword B58AFF
        set -g fish_color_quote 8DCAFF
        set -g fish_color_redirection 9D83E8
        set -g fish_color_end 8060C9
        set -g fish_color_error FF6B9D
        set -g fish_color_param D5C4FF
        set -g fish_color_comment 65527D
        set -g fish_color_operator B58AFF
        set -g fish_color_escape 8DCAFF
        set -g fish_color_autosuggestion 594875
        set -g fish_color_selection --background=38205A
        set -g fish_color_search_match --background=52317D
    end
end

function fish_prompt
    set -q hrz_c1; or set -l hrz_c1 A879E8
    set -q hrz_c2; or set -l hrz_c2 8DCAFF
    set -q hrz_c3; or set -l hrz_c3 C7B1FF
    set_color $hrz_c1
    echo -n '╭─ '

    set_color $hrz_c2
    echo -n (prompt_pwd)

    set_color $hrz_c3
    echo -n ' λ '

    set_color normal
end

# Fastfetch автоматически выбирает логотип по режиму
function fish_greeting
    set -l mode crystal
    if test -f "$HRZ_MODE_FILE"
        set mode (string trim < "$HRZ_MODE_FILE")
    end

    if test "$mode" = hole
        fastfetch --config "$HOME/.config/fastfetch/config-hole.jsonc"
    else
        fastfetch --config "$HOME/.config/fastfetch/config.jsonc"
    end
end

hrz_apply_fish_colors

# HRZ-THEME: на каждом приглашении подхватывает цвета из ~/.config/fish/hrz-colors.fish (его пишет theme-switch)
function __hrz_theme --on-event fish_prompt
    set -l f ~/.config/fish/hrz-colors.fish
    test -f $f; or return
    set -l m (path mtime $f)
    if test "$m" != "$__hrz_mtime"
        set -g __hrz_mtime $m
        source $f
    end
end
