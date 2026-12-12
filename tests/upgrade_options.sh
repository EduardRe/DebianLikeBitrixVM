#!/usr/bin/env bash
set -euo pipefail

project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
script="$project/upgrade_debian12_to_debian13.sh"
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT

help=$(bash "$script" --help)
[[ $help == Usage:* ]]
[[ $help == *'--yes'* && $help == *'--local'* ]]
help=$(bash "$script" -h)
[[ $help == *Debian\ 12* ]]
if bash "$script" --unknown > "$fixture/error.log" 2>&1; then
    printf 'FAIL expected unknown option to fail\n' >&2
    exit 1
fi
grep -Fq 'Unknown option: --unknown' "$fixture/error.log"

cp "$script" "$fixture/upgrade_debian12_to_debian13.sh"
if bash "$fixture/upgrade_debian12_to_debian13.sh" --yes --local > "$fixture/local.log" 2>&1; then
    printf 'FAIL expected --local without vm_menu to fail\n' >&2
    exit 1
fi
grep -Fq 'contains vm_menu' "$fixture/local.log"

if (( EUID == 0 )); then
    if bash "$script" --local > "$fixture/yes.log" 2>&1; then
        printf 'FAIL expected missing --yes to fail\n' >&2
        exit 1
    fi
    grep -Fq 'Pass --yes' "$fixture/yes.log"
fi

(
    source "$script"
    STATE_DIR=$fixture/state
    modules=$fixture/mods-enabled
    mkdir "$modules"
    php() { printf '8.3'; }
    curl() { gzip -c "$fixture/packages"; }
    touch "$modules/php8.2.load" "$modules/php8.4.load"
    if (preserve_php_versions "$modules" bookworm) > "$fixture/error.log" 2>&1; then
        exit 1
    fi
    grep -Fq 'single enabled Apache' "$fixture/error.log"
    rm "$modules/php8.4.load"
    printf 'Package: php%s\n' {8.2,8.3}-{cli,mysql,curl,gd,mbstring,xml,zip,ldap,opcache} > "$fixture/packages"
    if (preserve_php_versions "$modules" bookworm) > "$fixture/error.log" 2>&1; then
        exit 1
    fi
    grep -Fq 'php8.2-fpm is unavailable' "$fixture/error.log"
    [[ ! -e $STATE_DIR ]]
    echo 'Package: php8.2-fpm' >> "$fixture/packages"
    preserve_php_versions "$modules" bookworm
    rm "$modules/php8.2.load"
    php() { printf '8.4'; }
    unset web_php cli_php
    preserve_php_versions "$modules" trixie
    [[ $web_php == 8.2 && $cli_php == 8.3 ]]
    printf 'Package: php8.5-%s\n' fpm cli mysql curl gd mbstring xml zip ldap > "$fixture/packages"
    check_php_packages 8.5 8.5
    sed -i 's/php8.5-/php8.4-/' "$fixture/packages"
    if check_php_packages 8.4 8.4 > "$fixture/error.log" 2>&1; then
        exit 1
    fi
    grep -Fq 'php8.4-opcache is unavailable' "$fixture/error.log"
)

printf 'PASS upgrade options, PHP preflight and version preservation across reboot\n'
