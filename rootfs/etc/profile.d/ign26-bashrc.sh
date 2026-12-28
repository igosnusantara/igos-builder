# /etc/profile.d/ign26-bashrc.sh

# a. Inisialisasi Bash global
if [ -f /etc/bashrc ]; then
    . /etc/bashrc
fi

# b. PATH pengguna
for user_bin in "$HOME/.local/bin" "$HOME/bin"; do
    case ":$PATH:" in
        *":$user_bin:"*) ;;
        *) PATH="$user_bin:$PATH" ;;
    esac
done
unset user_bin
export PATH

# c. Riwayat Bash per pengguna
HISTCONTROL=ignoredups:erasedups
HISTSIZE=5000
HISTFILESIZE=10000
shopt -s histappend

# d. Ekstensi Bash khusus pengguna
if [ -d "$HOME/.bashrc.d" ]; then
    for rc in "$HOME"/.bashrc.d/*; do
        if [ -f "$rc" ]; then
            . "$rc"
        fi
    done
fi
unset rc

# e. Prompt berwarna: merah untuk root, hijau untuk pengguna biasa
if [ "$EUID" -eq 0 ]; then
    PS1='\[\e[1;31m\]\u\[\e[1;33m\]@\h \[\e[1;34m\]\W\[\e[0m\] \$ '
else
    PS1='\[\e[1;32m\]\u\[\e[1;33m\]@\h \[\e[1;34m\]\w\[\e[0m\] \$ '
fi

# f. Navigasi direktori
alias ..='cd ..'
alias ...='cd ../..'
alias .3='cd ../../../'
alias cls='clear'

# g. Daftar berkas
LS_COLORS="${LS_COLORS:+${LS_COLORS}:}*.sh=01;32:*.rpm=01;35:*.txt=01;36"
export LS_COLORS

alias ls='ls --color=auto'
alias ll='LC_COLLATE=C ls -lahF --group-directories-first --color=auto --time-style=long-iso'
alias lls='LC_COLLATE=C ls -1 --color=auto'
alias llsize='ll -S'
alias llt='ll -t'

# h. Warna keluaran pencarian
alias grep='grep --color=auto'

# i. Konfirmasi sebelum operasi berkas yang berisiko
alias rm='rm -i'
alias cp='cp -i'
alias mv='mv -i'

# j. Informasi sistem dan sumber daya
alias df='df -h'
alias free='free -m'
alias myip='curl -s https://ifconfig.me && echo'
alias h='history | tail -20'

# k. Pengelola paket untuk rootfs minimal dan Bayu Desktop
# Utamakan DNF lengkap; gunakan microdnf jika DNF tidak tersedia.
_ign26_pkg() {
    local manager
    if [ -x /usr/bin/dnf ]; then
        manager=/usr/bin/dnf
    elif [ -x /usr/bin/microdnf ]; then
        manager=/usr/bin/microdnf
    else
        echo "Pengelola paket dnf/microdnf tidak ditemukan." >&2
        return 127
    fi

    if [ "$EUID" -eq 0 ]; then
        "$manager" "$@"
    else
        sudo "$manager" "$@"
    fi
}

unalias update install search 2>/dev/null || true
update() { _ign26_pkg upgrade "$@"; }
install() { _ign26_pkg install "$@"; }
search() { _ign26_pkg search "$@"; }

# l. Fastfetch
alias fastfetch='fastfetch --logo /usr/share/ign-config/ign-fastfetch.txt'

# m. Ekstraksi arsip
ex() {
    if [ "$#" -ne 1 ] || [ ! -f "$1" ]; then
        echo "Pemakaian: ex berkas-arsip" >&2
        return 2
    fi

    local archive="$1"
    case "$archive" in
        *.tar.bz2|*.tbz2) tar xjf "$archive" ;;
        *.tar.gz|*.tgz)   tar xzf "$archive" ;;
        *.tar.xz|*.txz)   tar xJf "$archive" ;;
        *.tar)            tar xf "$archive" ;;
        *.bz2)            bunzip2 "$archive" ;;
        *.gz)             gunzip "$archive" ;;
        *.xz)             unxz "$archive" ;;
        *.rar)            unrar x "$archive" ;;
        *.zip)            unzip "$archive" ;;
        *.Z)              uncompress "$archive" ;;
        *.7z)             7z x "$archive" ;;
        *)
            echo "Format arsip tidak didukung: $archive" >&2
            return 2
            ;;
    esac
}
