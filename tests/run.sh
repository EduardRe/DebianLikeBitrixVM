#!/usr/bin/env bash
set -euo pipefail

if (( EUID != 0 )); then
    printf 'Run the tests as root.\n' >&2
    exit 1
fi

project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
os=
if [[ -r /etc/os-release ]]; then
    . /etc/os-release
    case "${ID:-}:${VERSION_ID:-}:${VERSION_CODENAME:-}" in
        debian:13:trixie) os=debian13 ;;
        ubuntu:26.04:resolute) os=ubuntu26 ;;
    esac
fi

environment_installed=false
if [[ -x /root/menu.sh && -d /root/vm_menu && $(readlink /root/menu.sh) == /root/vm_menu/menu.sh ]]; then
    environment_installed=true
fi

ran=0
skipped=0
failed=0

run_test() {
    local script=$1
    printf '\n=== %s ===\n' "$script"
    if bash "$project/tests/$script"; then
        ran=$((ran + 1))
    elif [[ $? == 77 ]]; then
        skip_test "$script" 'prerequisites are not available'
    else
        printf 'FAIL %s\n' "$script" >&2
        failed=$((failed + 1))
    fi
}

skip_test() {
    printf 'WARNING: skip %s: %s\n' "$1" "$2" >&2
    skipped=$((skipped + 1))
}

skip_uninstalled() {
    skip_test "$1" 'the environment is not installed on this VM'
}

run_if_installed() {
    if [[ $environment_installed == true ]]; then
        run_test "$1"
    else
        skip_uninstalled "$1"
    fi
}

run_test install_options.sh
run_test upgrade_options.sh
run_test menu_config.sh
run_test menu_update.sh
run_test wiki_publish.sh
run_test create_site_cli.sh
run_test menu_actions_cli.sh
run_if_installed full_environment.sh

case $os in
    debian13)
        if [[ $environment_installed == true ]]; then
            skip_test debian13_php_fpm.sh 'the environment is already installed'
        else
            run_test debian13_php_fpm.sh
        fi
        run_if_installed debian13_site_php.sh
        run_if_installed debian13_nginx_compatibility.sh
        ;;
    ubuntu26)
        shopt -s nullglob
        ubuntu_tests=("$project"/tests/ubuntu26_*.sh)
        shopt -u nullglob
        for script in "${ubuntu_tests[@]}"; do
            run_if_installed "${script##*/}"
        done
        ;;
esac

printf '\nRan %s, skipped %s, failed %s\n' "$ran" "$skipped" "$failed"
if (( failed )); then
    exit 1
fi
