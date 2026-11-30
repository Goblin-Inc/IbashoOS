# =============================================================================
# IbashoOS (Komorebi) — Fish Shell (Wabi-Sabi / Everforest Soft)
# =============================================================================

set -g fish_color_normal e6e2d3
set -g fish_color_command a7c080
set -g fish_color_keyword dbbc7f
set -g fish_color_quote 83c092
set -g fish_color_redirection d699b6
set -g fish_color_end 8f998e
set -g fish_color_error e67e80
set -g fish_color_param e6e2d3
set -g fish_color_comment 6b756d
set -g fish_color_autosuggestion 6b756d
set -g fish_color_operator dbbc7f
set -g fish_color_escape 7fbbb3
set -g fish_color_cwd dbbc7f
set -g fish_color_valid_path --underline

function fish_greeting
    if status is-interactive
        set_color dbbc7f
        printf "  居場所 "
        set_color e6e2d3
        printf "IbashoOS (Komorebi)"
        set_color 6b756d
        printf "  ·  %s\n" (uname -r)
        set_color normal
    end
end

function fish_prompt
    set -l last_status $status
    set_color dbbc7f
    printf "%s" (prompt_pwd)
    set_color 8f998e
    printf "%s" (fish_git_prompt " (%s)")
    if test $last_status -eq 0
        set_color a7c080
    else
        set_color e67e80
    end
    printf " ❯ "
    set_color normal
end

alias ll='ls -lah --color=auto'
alias ctl='ibasho-ctl'
alias doctor='ibasho-ctl doctor'
alias hw='ibasho-hw --scan'
alias wall='ibasho-wallpaper'
alias snap='ibasho-ctl snap'
alias update='ibasho-ctl update'

fish_add_path -m ~/.local/bin
