#!/usr/bin/env bash
set -euo pipefail

# Check existing routes without invoking site creation or PHP provisioning.
. /etc/os-release
[[ $EUID -eq 0 && $ID:${VERSION_ID:-}:${VERSION_CODENAME:-} == debian:13:trixie ]]
[[ -x /root/vm_menu/menu.sh ]] || exit 77
source /root/vm_menu/bash_scripts/merge_config.sh

shopt -s nullglob
configs=("$BS_PATH_APACHE_SITE_PHP"/*.conf)
(( ${#configs[@]} )) || exit 77
for config in "${configs[@]}"; do
    domain=${config##*/}
    domain=${domain%.conf}
    version=$(sed -nE 's/^# PHP_VERSION=([0-9]+[.][0-9]+)$/\1/p' "$config")
    [[ $version =~ ^[0-9]+[.][0-9]+$ ]]
    socket="$BS_PATH_PHP_FPM_SOCKETS/php$version-fpm.sock"
    [[ -S $socket ]]
    grep -Fq "SetHandler \"proxy:unix:$socket|fcgi://localhost/\"" "$config"
    grep -Fq "sendmail_path=$BS_SMTP_PATH_WRAPP_SCRIPT_SH $domain\"" "$config"
    cli=$(runuser -u "$BS_USER_SERVER_SITES" -- "$BS_SITE_PHP_COMMAND" "$config" \
        -r 'echo PHP_MAJOR_VERSION, ".", PHP_MINOR_VERSION;')
    [[ $cli == "$version" ]]
    printf 'PASS %s: PHP %s, FPM socket, Apache routing, SMTP and site-php\n' "$domain" "$version"
done
