#!/usr/bin/env bash
set -euo pipefail

STATE_DIR=/var/lib/debian-like-bitrixvm
STATE_FILE=$STATE_DIR/upgrade-debian12-to-debian13.state
MENU=/root/vm_menu
LINK=/root/menu.sh
LOCK=/run/lock/debian-like-bitrixvm-upgrade-12-to-13.lock

fail() {
    printf '%s\n' "$*" >&2
    exit 1
}

usage() {
    cat <<'HELP'
Usage: upgrade_debian12_to_debian13.sh --yes [--local]

Upgrade Debian 12 (menu 12.x) to Debian 13 (menu 13.x) and switch the
web stack to PHP-FPM, preserving the PHP major.minor versions for Apache
and CLI. Package availability is checked before upgrading Debian.

  --yes    Confirm that a backup already exists. Required.
  --local  Use the vm_menu directory next to this script. Do not download
           13.x from GitHub.
  --help   Show this help.

Run as root. Without --local the 13.x menu is taken from GitHub. After
the Debian 12 to 13 package upgrade and after the 13.x stack the script
asks Y/N and reboots the server.
HELP
}

confirm_reboot() {
    local answer
    printf '\n%s\n' "$1"
    if [[ ! -r /dev/tty ]]; then
        printf 'No terminal for confirmation. Reboot later with: systemctl reboot\n'
        return 0
    fi
    while true; do
        read -r -p '   Reboot now? (Y/N): ' answer </dev/tty || return 1
        case $answer in
            [Yy]*)
                echo 'Rebooting...'
                exec systemctl reboot
                ;;
            [Nn]*)
                echo "$2"
                return 0
                ;;
            *) echo '   Please enter Y or N.' ;;
        esac
    done
}

read_state() {
    [[ -r $STATE_FILE ]] && cat -- "$STATE_FILE" || true
}

write_state() {
    install -d -m 0700 -- "$STATE_DIR"
    printf '%s\n' "$1" > "$STATE_FILE"
}

read_menu_version() {
    sed -nE 's/^BS_VERSION_MENU="([^"]*)"[[:space:]]*$/\1/p' "$1"
}

os_ids() {
    local ID= VERSION_ID= VERSION_CODENAME=
    # shellcheck disable=SC1091
    . /etc/os-release
    printf '%s:%s:%s' "${ID:-}" "${VERSION_ID:-}" "${VERSION_CODENAME:-}"
}

require_root() {
    (( EUID == 0 )) || fail 'Run this script as root.'
}

disable_third_party_php() {
    local file
    for file in /etc/apt/sources.list.d/sury-php.list /etc/apt/sources.list.d/php-sury.list \
        /etc/apt/sources.list.d/sury-php.sources /etc/apt/sources.list.d/php-sury.sources; do
        if [[ -e $file ]]; then
            mv -f -- "$file" "$file.disabled-during-debian13-upgrade"
        fi
    done
}

rewrite_debian_sources() {
    local file
    shopt -s nullglob
    for file in /etc/apt/sources.list /etc/apt/sources.list.d/*.list /etc/apt/sources.list.d/*.sources; do
        [[ -f $file ]] || continue
        grep -q bookworm -- "$file" || continue
        cp -a -- "$file" "$file.bookworm-backup"
        sed -i 's/bookworm/trixie/g' -- "$file"
    done
    shopt -u nullglob
}

apt_noninteractive() {
    DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a UCF_FORCE_CONFFOLD=1 \
        apt-get -o APT::Get::Assume-Yes=true \
            -o Dpkg::Options::=--force-confdef \
            -o Dpkg::Options::=--force-confold \
            -o APT::Update::Error-Mode=any \
            -o Acquire::Retries=3 \
            "$@"
}

check_php_packages() (
    local web=$1 cli=$2 arch repo version extension index
    local extensions=(cli mysql curl gd mbstring xml zip ldap opcache)
    arch=$(dpkg --print-architecture)
    index=$(mktemp)
    trap 'rm -f -- "$index"' EXIT
    for version in "$web" "$cli"; do
        repo=https://packages.sury.org/php
        if [[ $version == 8.4 ]]; then
            repo=https://deb.debian.org/debian
        fi
        echo "Checking PHP $version for Debian 13 ($arch) at $repo"
        # Only inspect availability. APT verifies signed repositories at install time.
        curl -fsSL --retry 2 --max-time 120 "$repo/dists/trixie/main/binary-$arch/Packages.gz" |
            gzip -dc | awk '/^Package: / {print $2}' > "$index" ||
            fail "Cannot check PHP $version packages at $repo. Debian upgrade cancelled."
        for extension in fpm "${extensions[@]}"; do
            [[ $extension != fpm || $version == "$web" ]] || continue
            if [[ $extension == opcache ]] && (( ${version%.*} > 8 || (${version%.*} == 8 && ${version#*.} >= 5) )); then
                continue
            fi
            grep -Fxq "php$version-$extension" "$index" ||
                fail "php$version-$extension is unavailable for Debian 13. Upgrade cancelled."
        done
        [[ $web != "$cli" ]] || break
    done
)

preserve_php_versions() {
    local modules=$1 versions=$STATE_DIR/upgrade-debian12-to-debian13.php
    local -a enabled=("$modules"/php[0-9]*.load)
    if [[ -f $versions ]]; then
        read -r web_php cli_php < "$versions"
    else
        [[ $2 == bookworm ]] || fail 'Missing saved Debian 12 PHP versions. Cannot safely resume.'
        [[ ${#enabled[@]} == 1 && -f ${enabled[0]} && ${enabled[0]} =~ /php([0-9]+[.][0-9]+)[.]load$ ]] ||
            fail 'Cannot identify a single enabled Apache mod_php version. Upgrade cancelled.'
        web_php=${BASH_REMATCH[1]}
        cli_php=$(php -n -r 'echo PHP_MAJOR_VERSION, ".", PHP_MINOR_VERSION;') ||
            fail 'Cannot determine PHP CLI version. Upgrade cancelled.'
    fi
    [[ $web_php =~ ^[0-9]+[.][0-9]+$ && $cli_php =~ ^[0-9]+[.][0-9]+$ ]] ||
        fail 'Invalid PHP versions. Upgrade cancelled.'
    echo "Preserving PHP: sites $web_php (PHP-FPM), CLI $cli_php"
    if [[ $2 == bookworm ]]; then
        check_php_packages "$web_php" "$cli_php" || return 1
        install -d -m 0700 -- "$STATE_DIR"
        printf '%s %s\n' "$web_php" "$cli_php" > "$versions.tmp"
        mv -f -- "$versions.tmp" "$versions"
    fi
}

phase_os() {
    echo '=== Debian 12 to Debian 13 package upgrade ==='
    apt_noninteractive update
    apt_noninteractive upgrade
    disable_third_party_php
    rewrite_debian_sources
    apt_noninteractive update
    apt_noninteractive dist-upgrade
    write_state os-upgraded
}

site_dirs() {
    local dir name
    [[ -d ${BS_PATH_SITES:-/var/www/html} ]] || return 0
    for dir in "$BS_PATH_SITES"/*; do
        [[ -d $dir && ! -L $dir ]] || continue
        name=${dir##*/}
        [[ $name == "$BS_DEFAULT_SITE_NAME" ]] && continue
        [[ $name == .* ]] && continue
        local excluded=
        local item
        for item in "${BS_EXCLUDED_DIRS_SITES[@]}"; do
            [[ $name == "$item" ]] && { excluded=1; break; }
        done
        [[ -n $excluded ]] && continue
        [[ $name =~ ^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$ ]] || continue
        printf '%s\n' "$name"
    done
}

clone_13x_source() {
    local dest=$1
    apt_noninteractive install -y --no-install-recommends ca-certificates git
    git clone --branch 13.x --depth 1 --filter=blob:none --sparse \
        https://github.com/EduardRe/DebianLikeBitrixVM.git "$dest"
    git -C "$dest" sparse-checkout set vm_menu
    [[ -f $dest/vm_menu/bash_scripts/merge_config.sh ]] ||
        fail 'Could not download vm_menu from the 13.x branch.'
}

install_13x_menu() {
    local source_dir=$1
    local work backup version
    work=$(mktemp -d -- /root/.debian-like-bitrixvm-upgrade.XXXXXXXX)
    install -d -m 0700 -- /root/backup_vm_menu
    backup=$(mktemp -d -- "/root/backup_vm_menu/upgrade-debian12-to-debian13-$(date '+%Y%m%d-%H%M%S').XXXXXXXX")
    cp -a -- "$source_dir/vm_menu" "$work/vm_menu"
    find "$work/vm_menu" -type f \( -name '*.sh' -o -name '*.pl' \) -exec chmod +x -- {} +
    version=$(read_menu_version "$work/vm_menu/bash_scripts/config.sh")
    if [[ ! $version =~ ^13\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
        sed -i 's/^BS_VERSION_MENU="[^"]*"/BS_VERSION_MENU="13.0.0"/' \
            "$work/vm_menu/bash_scripts/config.sh"
    fi
    [[ -d $MENU ]] && mv -T -- "$MENU" "$backup/vm_menu"
    if [[ -d /etc/nginx ]]; then
        cp -a -- /etc/nginx "$backup/nginx"
    fi
    if [[ -d /etc/apache2 ]]; then
        cp -a -- /etc/apache2 "$backup/apache2"
    fi
    mv -T -- "$work/vm_menu" "$MENU"
    rmdir -- "$work" 2>/dev/null || rm -rf -- "$work"
    if [[ ! -L $LINK ]]; then
        ln -sT "$MENU/menu.sh" "$LINK"
    fi
    printf 'Previous menu and web configs: %s\n' "$backup"
}

phase_stack() {
    local local_source=$1
    local source_dir clone= scripts extra domain
    echo '=== 13.x web stack and menu ==='
    source_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
    if [[ ! -f $source_dir/vm_menu/bash_scripts/merge_config.sh ]]; then
        [[ $local_source == true ]] &&
            fail 'Run --local from a 13.x copy of the project that contains vm_menu.'
        clone=$(mktemp -d -- /root/.debian-like-bitrixvm-upgrade-src.XXXXXXXX)
        trap 'rm -rf -- "$clone"' RETURN
        clone_13x_source "$clone"
        source_dir=$clone
    fi
    install_13x_menu "$source_dir"
    scripts=$MENU/bash_scripts
    # shellcheck disable=SC1091
    source "$scripts/merge_config.sh" || fail 'Could not load 13.x menu configuration.'
    # shellcheck disable=SC1091
    source "$scripts/ansible.sh"
    extra=()
    while IFS= read -r domain; do
        extra+=("$domain")
    done < <(site_dirs)
    apt_noninteractive install -y --no-install-recommends ansible ca-certificates git
    local extra_json
    extra_json=$(
        if ((${#extra[@]})); then
            printf '%s\0' "${extra[@]}"
        fi | python3 -c 'import json, sys; print(json.dumps({"extra_site_domains": [name for name in sys.stdin.read().split("\0") if name]}))'
    )
    run_project_playbook "$scripts/$BS_PATH_ANSIBLE_PLAYBOOKS/$BS_ANSIBLE_PB_MIGRATE_FROM_12X" \
        -e "$extra_json" -e "site_php_version=$web_php migration_cli_php_version=$cli_php"
    write_state finished
    echo
    echo 'Migration finished. Sites and databases were not deleted.'
    confirm_reboot \
        'A reboot is required to load the Debian 13 kernel. After reboot open /root/menu.sh and check the web projects and Bitrix24 portal.' \
        'Reboot later with: systemctl reboot'
}

main() {
    local yes=false local_source=false
    while (($#)); do
        case $1 in
            --yes) yes=true; shift ;;
            --local) local_source=true; shift ;;
            --help|-h) usage; return 0 ;;
            *) fail "Unknown option: $1" ;;
        esac
    done

    if [[ $local_source == true && ! -f $(dirname -- "${BASH_SOURCE[0]}")/vm_menu/bash_scripts/merge_config.sh ]]; then
        fail 'Run --local from a 13.x copy of the project that contains vm_menu.'
    fi
    require_root
    [[ $yes == true ]] || fail 'Pass --yes only after you have a working backup.'

    umask 022
    exec 9>"$LOCK"
    flock -n 9 || fail 'The upgrade script is already running.'

    local ids state web_php cli_php
    ids=$(os_ids)
    state=$(read_state)

    case $ids in
        debian:12:bookworm)
            [[ -d $MENU && -r $MENU/bash_scripts/config.sh ]] || fail "Cannot find the installed menu at $MENU."
            [[ -d ${BS_PATH_SITES:-/var/www/html}/${BS_DEFAULT_SITE_NAME:-bx-site} ]] ||
                fail 'The default site directory is missing. This script upgrades an installed environment.'
            preserve_php_versions /etc/apache2/mods-enabled bookworm
            phase_os
            ids=$(os_ids)
            if [[ $ids == debian:13:trixie ]]; then
                echo
                echo 'OS already reports Debian 13. Continuing with the 13.x stack.'
                phase_stack "$local_source"
            else
                confirm_reboot \
                    'Debian packages are upgrading to 13. A reboot is required, then run this script again with --yes.' \
                    'Reboot later, then run this script again with --yes.'
            fi
            ;;
        debian:13:trixie)
            if [[ $state == finished ]]; then
                echo 'This server is already marked as migrated to Debian 13.'
                return 0
            fi
            preserve_php_versions /etc/apache2/mods-enabled trixie
            phase_stack "$local_source"
            ;;
        *)
            fail "This script upgrades Debian 12 (bookworm) to Debian 13 (trixie). Current system: $ids"
            ;;
    esac
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
