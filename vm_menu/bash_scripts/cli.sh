#!/bin/bash
set -euo pipefail

cli_fail() {
    printf '%s: %s\n' "$command" "$1" >&2
    exit 1
}

cli_commands=(
    list_sites
    create_site
    get_lets_encrypt_certificate
    enable_or_disable_redirect_http_to_https
    emulate_bitrix_vm
    change_php_version
    settings_smtp_sites
    install_or_delete_sphinx
    install_or_delete_netdata
    install_or_delete_file_conversion_server
    delete_site
    update_server
    update_menu
    reboot_server
    power_off_server
)

cli_usage() {
    printf 'Usage: %s COMMAND [options]\n' "${0##*/}"
    printf '       %s COMMAND --help\n' "${0##*/}"
    printf '       %s --version\n\n' "${0##*/}"
    printf 'Commands:\n'
    local name
    for name in "${cli_commands[@]}"; do
        printf '  %s\n' "$name"
    done
}

cli_version() {
    local scripts
    scripts=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
    source "$scripts/config.sh"
    printf '%s\n' "$BS_VERSION_MENU"
}

command=${1:-}
if [[ -z $command || $command == --help || $command == -h ]]; then
    cli_usage
    exit 0
fi
if [[ $command == --version || $command == -v ]]; then
    cli_version
    exit 0
fi
shift
case $command in
    create_site)
        flags='domain mode db_name db_user db_password path_site_from_links php_version is_ssl is_ssl_www ssl_email is_redirect_to_https'
        usage='--domain DOMAIN --mode full --db_name NAME --db_user USER --db_password PASSWORD
       --domain DOMAIN --mode link --path_site_from_links PATH
Optional: --php_version VERSION --is_ssl Y|N --is_ssl_www Y|N --ssl_email EMAIL --is_redirect_to_https Y|N'
        ;;
    list_sites|update_server|update_menu)
        flags= usage=
        ;;
    get_lets_encrypt_certificate)
        flags='domain path_site is_www email is_redirect_to_https'
        usage='--domain DOMAIN [--path_site PATH] [--is_www Y|N] [--email EMAIL] [--is_redirect_to_https Y|N]'
        ;;
    enable_or_disable_redirect_http_to_https)
        flags='site action'
        usage='--action enable|disable [--site DIRECTORY]'
        ;;
    emulate_bitrix_vm)
        flags=action
        usage='--action enable|disable'
        ;;
    change_php_version)
        flags='site php_version'
        usage='--php_version VERSION [--site DIRECTORY]'
        ;;
    settings_smtp_sites)
        flags='site email_from host port is_auth login password authentication_method enable_tls'
        usage='--email_from EMAIL --host HOST [--site DIRECTORY] [--port PORT]
       [--is_auth Y|N] [--login LOGIN] [--password PASSWORD] [--authentication_method METHOD] [--enable_tls Y|N]
       --password is required when SMTP authentication is enabled'
        ;;
    install_or_delete_sphinx|install_or_delete_netdata)
        flags='action yes'
        usage='--action install | --action delete --yes'
        ;;
    install_or_delete_file_conversion_server)
        flags='action domain full_path_site yes'
        usage='--action install --domain DOMAIN [--full_path_site PATH] | --action delete --yes'
        ;;
    delete_site)
        flags='site yes'
        usage='--site DIRECTORY --yes'
        ;;
    reboot_server|power_off_server)
        flags=yes
        usage=--yes
        ;;
    *)
        printf '%s: unknown action\n' "$command" >&2
        cli_usage >&2
        exit 1
        ;;
esac

if [[ ${1:-} == --help || ${1:-} == -h ]]; then
    printf 'Usage: %s.sh %s\n' "$command" "$usage"
    exit 0
fi
if [[ ${1:-} == --version || ${1:-} == -v ]]; then
    cli_version
    exit 0
fi

(( EUID == 0 )) || cli_fail 'run this command as root'
declare -A allowed=() options=()
for option in $flags; do allowed[$option]=1; done
while (( $# )); do
    option=${1#--}
    [[ $1 == --* && $option =~ ^[a-z_]+$ && ${allowed[$option]+set} ]] ||
        cli_fail "unknown option: $1"
    if [[ $option == yes ]]; then
        options[yes]=yes
        shift
    else
        (( $# >= 2 )) || cli_fail "$1 requires a value"
        options[$option]=$2
        shift 2
    fi
done

scripts=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
source "$scripts/merge_config.sh"
source "$scripts/ansible.sh"
source "$scripts/utils.sh"
source "$scripts/actions.sh"
exec </dev/null

require_yes() {
    [[ ${options[yes]:-} == yes ]] || cli_fail 'pass --yes to confirm'
}

validate_flag() {
    [[ $2 =~ ^[YN]$ ]] || cli_fail "$1 must be Y or N"
}

valid_email() {
    [[ $1 =~ ^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+$ ]]
}

cli_create_site() {
    domain=${options[domain]:-}
    mode=${options[mode]:-}
    db_name=${options[db_name]:-}
    db_user=${options[db_user]:-}
    db_password=${options[db_password]:-}
    path_site_from_links=${options[path_site_from_links]:-}
    site_php_version=${options[php_version]:-$BS_DEFAULT_PHP_VERSION}
    ssl_lets_encrypt=${options[is_ssl]:-N}
    ssl_lets_encrypt_www=${options[is_ssl_www]:-$BS_LETS_ENCRYPT_WWW}
    ssl_lets_encrypt_email=${options[ssl_email]:-admin@$domain}
    redirect_to_https=${options[is_redirect_to_https]:-$BS_REDIRECT_TO_HTTPS}

    valid_site_domain "$domain" || cli_fail 'enter a valid domain with --domain'
    valid_site_php_version "$site_php_version" || cli_fail 'enter a PHP version such as 8.4 with --php_version'
    validate_flag --is_ssl "$ssl_lets_encrypt"
    validate_flag --is_ssl_www "$ssl_lets_encrypt_www"
    validate_flag --is_redirect_to_https "$redirect_to_https"
    if [[ $ssl_lets_encrypt == Y ]] && ! valid_email "$ssl_lets_encrypt_email"; then
        cli_fail 'enter a valid email address with --ssl_email'
    fi

    case $mode in
        full)
            [[ -n $db_name && -n $db_user && -n $db_password ]] ||
                cli_fail '--db_name, --db_user and --db_password are required in full mode'
            (( ${#db_name} <= BS_MAX_CHAR_DB_NAME && ${#db_user} <= BS_MAX_CHAR_DB_USER )) ||
                cli_fail 'the database name or user is too long'
            ;;
        link)
            [[ $path_site_from_links == /* && -f $path_site_from_links/bitrix/.settings.php ]] ||
                cli_fail '--path_site_from_links must point to a site with a Bitrix .settings.php'
            ;;
        *) cli_fail '--mode must be full or link' ;;
    esac

    run_create_site
}

cli_settings_smtp_sites() {
    smtp_defaults
    site=${options[site]:-$site}
    site_directory_exists "$site" && valid_site_domain "$site" || cli_fail 'choose an existing site with --site'
    site=$(apache_site_name "$site")
    email_from=${options[email_from]:-}
    host=${options[host]:-}
    port=${options[port]:-$port}
    is_auth=${options[is_auth]:-$is_auth}
    login=${options[login]:-$email_from}
    password=${options[password]:-}
    authentication_method=${options[authentication_method]:-$authentication_method}
    enable_TLS=${options[enable_tls]:-$enable_TLS}

    valid_email "$email_from" || cli_fail 'enter a valid --email_from'
    [[ $host =~ ^[A-Za-z0-9._:-]+$ ]] || cli_fail 'enter a valid --host'
    [[ $port =~ ^[0-9]{1,5}$ ]] && (( 10#$port >= 1 && 10#$port <= 65535 )) ||
        cli_fail '--port must be between 1 and 65535'
    validate_flag --is_auth "$is_auth"
    validate_flag --enable_tls "$enable_TLS"
    if [[ $is_auth == Y ]]; then
        [[ -n $password ]] || cli_fail '--password is required when --is_auth is Y'
        [[ $login$password != *[$'\r\n']* ]] || cli_fail 'login and password must each be on a single line'
        case $authentication_method in
            auto|plain|scram-sha-1|cram-md5|gssapi|external|digest-md5|login|ntlm) ;;
            *) cli_fail 'invalid --authentication_method' ;;
        esac
    fi
    action_settings_smtp_sites
}

site=${options[site]:-$BS_DEFAULT_SITE_NAME}
action=${options[action]:-}
case $command in
    create_site) cli_create_site ;;
    list_sites) list_sites ;;
    get_lets_encrypt_certificate)
        domain=${options[domain]:-}
        path_site=${options[path_site]:-$BS_PATH_DEFAULT_SITE}
        is_www=${options[is_www]:-$BS_LETS_ENCRYPT_WWW}
        email=${options[email]:-admin@$domain}
        redirect_to_https=${options[is_redirect_to_https]:-$BS_REDIRECT_TO_HTTPS}
        valid_site_domain "$domain" || cli_fail 'enter a valid --domain'
        [[ $path_site == /* && -d $path_site ]] || cli_fail '--path_site must be an existing absolute directory'
        valid_email "$email" || cli_fail 'enter a valid --email'
        validate_flag --is_www "$is_www"
        validate_flag --is_redirect_to_https "$redirect_to_https"
        action_get_lets_encrypt_certificate
        ;;
    enable_or_disable_redirect_http_to_https)
        [[ $action == enable || $action == disable ]] || cli_fail '--action must be enable or disable'
        site_directory_exists "$site" || cli_fail 'choose an existing site with --site'
        action_enable_or_disable_redirect_http_to_https
        ;;
    emulate_bitrix_vm)
        [[ $action == enable || $action == disable ]] || cli_fail '--action must be enable or disable'
        action_emulate_bitrix_vm "$action"
        ;;
    change_php_version)
        site_php_version=${options[php_version]:-}
        valid_site_php_version "$site_php_version" || cli_fail 'enter a valid --php_version, for example 8.4'
        site_directory_exists "$site" && [[ -n $(get_site_php_version "$site") ]] ||
            cli_fail 'the selected site does not have a PHP configuration'
        action_change_php_version "$site" "$site_php_version"
        ;;
    settings_smtp_sites) cli_settings_smtp_sites ;;
    install_or_delete_sphinx|install_or_delete_netdata|install_or_delete_file_conversion_server)
        case $action in
            install) action=INSTALL ;;
            delete) require_yes; action=DELETE ;;
            *) cli_fail '--action must be install or delete' ;;
        esac
        if [[ $command == install_or_delete_file_conversion_server ]]; then
            domain=${options[domain]:-}
            full_path_site=${options[full_path_site]:-$BS_PATH_DEFAULT_SITE}
            if [[ $action == INSTALL ]]; then
                valid_site_domain "$domain" || cli_fail 'enter a valid --domain'
                [[ $full_path_site == /* && -d $full_path_site ]] ||
                    cli_fail '--full_path_site must be an existing absolute directory'
            fi
        fi
        "action_$command"
        ;;
    delete_site)
        require_yes
        site=${options[site]:-}
        [[ -n $site ]] || cli_fail '--site is required'
        action_delete_site
        ;;
    update_server) action_update_server --noninteractive ;;
    update_menu) source "$scripts/updates.sh"; action_update_menu ;;
    reboot_server|power_off_server) require_yes; "action_$command" ;;
esac
