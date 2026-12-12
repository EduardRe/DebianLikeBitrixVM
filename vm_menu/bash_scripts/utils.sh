#!/bin/bash

generate_password() {
    local length=$1
    local specials='!@#$%^&*()-_=+[]|;:,.<>?/~'
    local all_chars="abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789${specials}"

    local password=""
    for i in $(seq 1 $length); do
        local char=${all_chars:RANDOM % ${#all_chars}:1}
        password+=$char
    done

    printf '%s\n' "$password"
}

list_sites(){
  local path site is_default is_https
  if [[ ! -d $BS_PATH_SITES ]]; then
    printf '   Sites directory %s does not exist.\n' "$BS_PATH_SITES" >&2
    return 1
  fi
  printf '   List of sites dirs: \n\n'
  # Функция для вывода горизонтальной линии
  print_line() {
    printf "   +"
    for i in {1..20}; do printf "-"; done
    printf "+"
    for i in {1..30}; do printf "-"; done
    printf "+"
    for i in {1..40}; do printf "-"; done
    printf "+"
    for i in {1..45}; do printf "-"; done
    printf "+"
    for i in {1..10}; do printf "-"; done
    printf "+\n"
  }

  print_line
  printf "   | %-40s | %-15s | %-18s | %-50s | %-8s |\n" "Directory site" "Default site" "Redirect to HTTPS" "Document root" "PHP"
  print_line
  for path in "$BS_PATH_SITES"/*; do
    site=${path##*/}
    site_directory_exists "$site" || continue
    is_default=N is_https=N
    if [[ $site == "$BS_DEFAULT_SITE_NAME" ]]; then is_default=Y; fi
    if [[ -f $path/.htsecure ]]; then is_https=Y; fi
    printf "   | %-40s | %-15s | %-18s | %-50s | %-8s |\n" \
      "$site" "$is_default" "$is_https" "$path" "$(get_site_php_version "$site" || printf '—')"
    print_line
  done
  printf '\n   Default PHP version for new sites: %s\n' "$BS_DEFAULT_PHP_VERSION"
}

press_any_key_to_return_menu(){
    echo -e "\n";
    while true; do
        read -r -p "   To return to the menu, please press Enter " answer
        case $answer in
            * ) break;;
        esac
    done
}

menu_cancel() {
    echo -e "\n   Cancelled.\n"
    return 1
}

read_by_def(){
    local message=${1}   # сообщение
    local var_name=${2}  # имя устанавливаемой переменной
    local def_val=${3}   # значение по умолчанию
    local user_input     # то, что ввел пользователь

    read -r -p "$message" user_input || menu_cancel || return 1
    [[ $user_input != 0 ]] || menu_cancel || return 1

    if [[ -z "$user_input" ]]; then
        printf -v "$var_name" "%s" "$def_val"
    else
        printf -v "$var_name" "%s" "$user_input"
    fi
}

function load_bitrix_vm_version() {
  unset $BS_VAR_NAME_BVM
  if test -f "$BS_VAR_PATH_FILE_BVM"; then
      source "${BS_VAR_PATH_FILE_BVM}"
  fi
}

function get_interfaces() {
  ip -o -4 addr list | grep -v ' lo ' | awk '{print $2, $4}'
}

function  get_ip_current_server() {
  while true; do
    interfaces=$(get_interfaces)
    if [ -n "$interfaces" ]; then
        break
    fi
    # ip monitor address | grep -m 1 'inet ' > /dev/null
  done

  CURRENT_SERVER_IP="Interface\tIP\n"

  while read -r line; do
      iface=$(echo $line | awk '{print $1}')
      ip=$(echo $line | awk '{print $2}' | cut -d'/' -f1)
      CURRENT_SERVER_IP+="          $iface\t$ip\n"
  done <<< "$interfaces"
}

apache_site_name() {
    if [[ "$1" == "$BS_DEFAULT_SITE_NAME" ]]; then
        printf '%s\n' "$BS_DEFAULT_SITE_DOMAIN"
    else
        printf '%s\n' "$1"
    fi
}

get_site_php_version() {
    local site_config="$BS_PATH_APACHE_SITE_PHP/$(apache_site_name "$1").conf"
    [[ -r "$site_config" ]] || return 1
    sed -nE 's/^# PHP_VERSION=([0-9]+[.][0-9]+)$/\1/p' "$site_config"
}

valid_site_domain() {
    [[ $1 =~ ^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$ && ${#1} -le 249 ]]
}

site_name_taken() {
    [[ $1 == default || $1 == "$BS_DEFAULT_SITE_NAME" ||
       -e "$BS_PATH_SITES/$1" || -L "$BS_PATH_SITES/$1" ]]
}

site_directory_exists() {
    local site=$1 excluded
    [[ -n $site && $site != */* && $site != .* &&
       ( -d "$BS_PATH_SITES/$site" || -L "$BS_PATH_SITES/$site" ) ]] || return 1
    for excluded in "${BS_EXCLUDED_DIRS_SITES[@]}"; do
        [[ $site != "$excluded" ]] || return 1
    done
    return 0
}

smtp_defaults() {
    site=$BS_DEFAULT_SITE_NAME
    email_from= host= login= password=
    port=$BS_SMTP_DEFAULT_PORT
    is_auth=$BS_SMTP_DEFAULT_AUTH
    enable_TLS=$BS_SMTP_DEFAULT_TLS
    authentication_method=$BS_SMTP_DEFAULT_AUTH_METHOD
}

smtp_account_settings() {
    local account=$1 file=$BS_SMTP_FILE_SITES_CONFIG
    local marker="# smtp auto managed account $account"
    local in_account=false line stripped name
    [[ -r $file ]] || return 1
    while IFS= read -r line || [[ -n $line ]]; do
        read -r stripped <<< "$line"
        if [[ $stripped == "$marker" ]]; then
            in_account=true
            continue
        fi
        if [[ $in_account == true ]]; then
            if [[ $stripped == '# smtp auto managed account '* || $stripped == defaults ]]; then
                in_account=false
                continue
            fi
            if [[ $stripped == account* ]]; then
                name=${stripped#account}
                read -r name _ <<< "$name"
                name=${name%%:*}
                name=${name#\"}
                name=${name%\"}
                if [[ $name != "$account" ]]; then
                    in_account=false
                    continue
                fi
            fi
        fi
        if [[ $in_account == true && -n $stripped && $stripped != '#'* ]]; then
            printf '     %s\n' "$stripped"
        fi
    done < "$file"
}

# Return 0 for a conflict, 1 for an available name, and 2 if the check failed.
site_database_in_use() {
    local database=$1 account=$2 result
    if [[ ! $database =~ ^[A-Za-z0-9_]*$ || ! $account =~ ^[A-Za-z0-9_]*$ ]]; then
        printf '   Database names and users can contain only letters, digits and underscores.\n' >&2
        return 2
    fi
    result=$("$BS_MYSQL_CMD" -Nse "
        SELECT EXISTS(SELECT 1 FROM information_schema.SCHEMATA WHERE SCHEMA_NAME = '$database')
            OR EXISTS(SELECT 1 FROM mysql.user WHERE User = '$account' AND '$account' <> '')
    ") || return 2
    case $result in
        1) return 0 ;;
        0) return 1 ;;
        *) return 2 ;;
    esac
}

site_php_version_pattern='5[.]6|([7-9]|[1-9][0-9]+)[.][0-9]+'

valid_site_php_version() {
    [[ $1 =~ ^($site_php_version_pattern)$ ]]
}

read_site_php_version() {
    local destination=$1 current=$2 chosen available
    available=$(apt-cache pkgnames php | sed -nE "s/^php($site_php_version_pattern)-fpm$/\1/p" | sort -uVr | paste -sd ' ' -)
    if [[ -n "$available" ]]; then
        printf '   PHP versions in the package index: %s\n' "$available"
    fi
    while true; do
        read -r -p "   Enter PHP version (default: $current, or 0 to cancel): " chosen || menu_cancel || return 1
        chosen=${chosen:-$current}
        chosen=${chosen,,}
        chosen=${chosen#php}
        [[ "$chosen" != 0 ]] || menu_cancel || return 1
        if valid_site_php_version "$chosen"; then
            printf -v "$destination" '%s' "$chosen"
            return
        fi
        printf '%s\n' "   Enter a PHP version such as 5.6, 7.4 or 8.4."
    done
}
