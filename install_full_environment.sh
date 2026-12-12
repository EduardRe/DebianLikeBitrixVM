#!/usr/bin/env bash
set -euo pipefail

main() {
    local local_source=false source_dir
    while (($#)); do
        case $1 in
            --local) local_source=true; shift ;;
            --help|-h)
                cat <<'HELP'
Usage: install_full_environment.sh [--local]
  --local  Install from the vm_menu directory next to this script. Do not download from GitHub.
HELP
                return 0
                ;;
            *)
                printf 'Unknown option: %s\n' "$1" >&2
                return 1
                ;;
        esac
    done

    source_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
    if [[ $local_source == true && ! -f $source_dir/vm_menu/bash_scripts/merge_config.sh ]]; then
        echo "Run --local from a copy of the project that contains vm_menu." >&2
        return 1
    fi

    if (( EUID != 0 )); then
        echo "Run the installer as root." >&2
        return 1
    fi

    . /etc/os-release
    local branch
    case "${ID:-}:${VERSION_ID:-}:${VERSION_CODENAME:-}" in
        debian:13:trixie|ubuntu:26.04:resolute) branch=13.x ;;
        *)
            echo "This installer requires Debian 13 (trixie) or Ubuntu 26.04 (resolute)." >&2
            return 1
            ;;
    esac

    umask 022
    exec 9>/run/lock/debian-like-bitrixvm-install.lock
    flock -n 9 || { echo "The installer is already running." >&2; return 1; }

    local menu=/root/vm_menu
    local link=/root/menu.sh
    if [[ -e $menu || -L $menu ]]; then
        echo "The environment is already installed. Open $link." >&2
        return 1
    fi
    if [[ -e $link || -L $link ]] && [[ $(readlink "$link") != "$menu/menu.sh" ]]; then
        echo "$link already exists. Move it before installing the environment." >&2
        return 1
    fi
    export DEBIAN_FRONTEND=noninteractive
    apt-get -o APT::Update::Error-Mode=any -o Acquire::Retries=3 update
    apt-get -o Acquire::Retries=3 install -y --no-install-recommends ansible ca-certificates git

    INSTALL_WORK=$(mktemp -d /root/.debian-like-bitrixvm-install.XXXXXXXX)
    trap 'rm -rf -- "$INSTALL_WORK"' EXIT
    if [[ ! -f $source_dir/vm_menu/bash_scripts/merge_config.sh ]]; then
        source_dir="$INSTALL_WORK/source"
        git clone --branch "$branch" --depth 1 --filter=blob:none --sparse \
            https://github.com/EduardRe/DebianLikeBitrixVM.git "$source_dir"
        git -C "$source_dir" sparse-checkout set vm_menu
    fi

    cp -a -- "$source_dir/vm_menu" "$INSTALL_WORK/vm_menu"
    local scripts="$INSTALL_WORK/vm_menu/bash_scripts"
    source "$scripts/merge_config.sh" || return 1
    source "$scripts/updates.sh" || return 1
    if [[ $(menu_update_branch "$BS_VERSION_MENU") != "$branch" ]]; then
        printf 'Menu version %s does not belong to the %s branch for this system.\n' "$BS_VERSION_MENU" "$branch" >&2
        return 1
    fi
    source "$scripts/ansible.sh"
    if [[ -e $BS_PATH_DEFAULT_SITE && ! -f $BS_INSTALL_DB_PASSWORD_FILE ]]; then
        printf 'The site directory %s already exists. Use a clean installation.\n' "$BS_PATH_DEFAULT_SITE" >&2
        return 1
    fi
    find "$INSTALL_WORK/vm_menu" -type f \( -name '*.sh' -o -name '*.pl' \) -exec chmod "$BS_SYSTEM_EXECUTABLE_MODE" {} +
    run_project_playbook "$scripts/$BS_PATH_ANSIBLE_PLAYBOOKS/$BS_ANSIBLE_PB_INSTALL_NEW_FULL_ENVIRONMENT"

    if [[ ! -L $link ]]; then
        ln -sT "$menu/menu.sh" "$link"
    fi
    if ! grep -qsF "$menu/menu.sh" /root/.profile; then
        cat >> /root/.profile <<'PROFILE'

case $- in
    *i*)
        if [ -t 0 ] && [ -x /root/vm_menu/menu.sh ] &&
            { [ -n "${SSH_CONNECTION:-}" ] || [ -n "${SUDO_USER:-}" ]; }; then
            /root/vm_menu/menu.sh
        fi
        ;;
esac
PROFILE
    fi
    mv -T -- "$INSTALL_WORK/vm_menu" "$menu"

    echo "DebianLikeBitrixVM is ready. Open $link to start."
    echo
    echo "Password for the user ${BS_USER_SERVER_SITES}:"
    cat -- "$BS_INSTALL_SITE_USER_PASSWORD_FILE"
    echo
}

main "$@"
