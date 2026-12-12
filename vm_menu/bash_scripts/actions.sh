#!/bin/bash
dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"


run_create_site() (
  local pb options
  flock --exclusive 9 || return 1
  if site_name_taken "$domain"; then
    printf '   The site %s already exists.\n' "$domain" >&2
    return 1
  fi
  if [[ $mode == full ]]; then
    if [[ -z $db_name || -z $db_user ]]; then
      printf '   A database name and user are required for a full site.\n' >&2
      return 1
    fi
    if site_database_in_use "$db_name" "$db_user"; then
      printf '   The database %s or user %s already exists.\n' "$db_name" "$db_user" >&2
      return 1
    elif [[ $? != 1 ]]; then
      printf '   Could not check the database name and user.\n' >&2
      return 1
    fi
  fi
  pb=$(realpath "$dir/${BS_PATH_ANSIBLE_PLAYBOOKS}/${BS_ANSIBLE_PB_CREATE_SITE}") || return 1

  options=$(project_ansible_vars '{}' \
    "domain=$domain" \
    "site_php_version=$site_php_version" \
    "mode=$mode" \
    "db_name=$db_name" \
    "db_user=$db_user" \
    "db_password=$db_password" \
    "path_site_from_links=$path_site_from_links" \
    "ssl_lets_encrypt=$ssl_lets_encrypt" \
    "ssl_lets_encrypt_www=$ssl_lets_encrypt_www" \
    "ssl_lets_encrypt_email=$ssl_lets_encrypt_email" \
    "redirect_to_https=$redirect_to_https" \
    "site_links_resources=$(IFS=,; printf '%s' "${BS_SITE_LINKS_RESOURCES[*]}")") || return 1

  run_project_playbook "$pb" -e "$options"
) 9>"$BS_DELETE_SITE_LOCK"

action_create_site(){
  if ! run_create_site; then
    printf '   Could not create site %s. See the failed step above.\n' "$domain" >&2
    press_any_key_to_return_menu
    return 1
  fi
  press_any_key_to_return_menu
}

action_get_lets_encrypt_certificate(){
  local pb options
  pb=$(realpath "$dir/${BS_PATH_ANSIBLE_PLAYBOOKS}/${BS_ANSIBLE_PB_GET_LETS_ENCRYPT_CERTIFICATE}") || return 1
  options=$(project_ansible_vars '{}' "domain=$domain" "path_site=$path_site" \
    "email=$email" "is_www=$is_www" "redirect_to_https=$redirect_to_https") || return 1
  run_project_playbook "$pb" -e "$options"
}

action_enable_or_disable_redirect_http_to_https(){
  local pb options
  pb=$(realpath "$dir/${BS_PATH_ANSIBLE_PLAYBOOKS}/${BS_ANSIBLE_PB_ENABLE_OR_DISABLE_REDIRECT_HTTP_TO_HTTPS}") || return 1
  options=$(project_ansible_vars '{}' "path_site=$BS_PATH_SITES/$site" "domain=$site" \
    "https_redirect_action=$action") || return 1
  run_project_playbook "$pb" -e "$options"
}

action_emulate_bitrix_vm(){
  local requested=${1:-toggle} current backup action updated=false restart_attempted=false
  if ! (
    flock --exclusive 9 || exit 1
    # Apache's envvars may refer to unset variables, such as APACHE_CONFDIR.
    set +u
    load_bitrix_vm_version || exit 1
    current=disable
    if [[ -n ${!BS_VAR_NAME_BVM:-} ]]; then current=enable; fi
    if [[ $requested == "$current" ]]; then
      printf '   Bitrix VM emulation is already %sd.\n' "$current"
      exit 0
    fi
    backup=$(mktemp -d) || exit 1
    trap 'rm -f -- "$backup/envvars" "$backup/emulation.conf" "$backup/pass-env.conf"; rmdir -- "$backup"' EXIT
    cp -a -- "$BS_VAR_PATH_FILE_BVM" "$backup/envvars" || exit 1
    if [[ -e $BS_BITRIX_VM_APACHE_CONFIG || -L $BS_BITRIX_VM_APACHE_CONFIG ]]; then
      cp -a -- "$BS_BITRIX_VM_APACHE_CONFIG" "$backup/emulation.conf" || exit 1
    fi

    if [[ -n ${!BS_VAR_NAME_BVM:-} ]]; then
      action=Disabled
      if sed -i -E "/^[[:space:]]*export[[:space:]]+${BS_VAR_NAME_BVM}=/d" -- "$BS_VAR_PATH_FILE_BVM" &&
        rm -f -- "$BS_BITRIX_VM_APACHE_CONFIG"; then
        updated=true
      fi
    else
      action=Enabled
      if printf 'export %s="%s"\n' "$BS_VAR_NAME_BVM" "$BS_VAR_VALUE_BVM" >> "$BS_VAR_PATH_FILE_BVM" &&
        printf 'PassEnv %s\n' "$BS_VAR_NAME_BVM" > "$backup/pass-env.conf" &&
        install -m "$BS_SYSTEM_FILE_MODE" -o "$BS_SYSTEM_FILE_USER" -g "$BS_SYSTEM_FILE_GROUP" \
          -- "$backup/pass-env.conf" "$BS_BITRIX_VM_APACHE_CONFIG"; then
        updated=true
      fi
    fi

    if "$updated"; then
      apache_test=$("${BS_APACHE_CONFIG_TEST_COMMAND[@]}" 2>&1) && apache_ok=true || apache_ok=false
      if [[ $apache_ok == true ]]; then
        restart_attempted=true
        if systemctl restart "$BS_SERVICE_APACHE_NAME"; then
          printf '   %s emulate Bitrix VM\n' "$action"
          exit 0
        fi
      else
        printf '%s\n' "$apache_test" >&2
      fi
    fi

    cp -a -- "$backup/envvars" "$BS_VAR_PATH_FILE_BVM" || exit 1
    if [[ -e $backup/emulation.conf || -L $backup/emulation.conf ]]; then
      cp -a -- "$backup/emulation.conf" "$BS_BITRIX_VM_APACHE_CONFIG" || exit 1
    else
      rm -f -- "$BS_BITRIX_VM_APACHE_CONFIG" || exit 1
    fi
    if "$restart_attempted"; then
      systemctl restart "$BS_SERVICE_APACHE_NAME"
    fi
    exit 1
  ) 9>"$BS_BITRIX_VM_TOGGLE_LOCK"; then
    printf '   Could not change Bitrix VM emulation.\n' >&2
    return 1
  fi
}

function action_update_menu() (
    local branch script
    if ! branch=$(menu_update_branch "$BS_VERSION_MENU"); then
        printf 'Menu updates are unavailable for this OS release and installed menu version.\n' >&2
        return 1
    fi
    script=$(mktemp) || return 1
    trap 'rm -f -- "$script"' EXIT
    if curl --fail --silent --show-error --location --connect-timeout 5 --max-time 30 \
      --output "$script" "${BS_REPOSITORY_RAW_URL%/}/$branch/update_menu.sh" &&
      [[ -s "$script" ]] && bash "$script" "$branch"; then
        return 0
    fi
    printf 'Could not complete the menu update.\n' >&2
    return 1
)

function action_update_server() {
    local -a options=()
    if [[ ${1:-} == --noninteractive ]]; then
        local -x DEBIAN_FRONTEND=noninteractive
        options=(-o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold)
    fi
    apt update -y && apt upgrade -y "${options[@]}"
}

action_reboot_server() {
    reboot
}

action_power_off_server() {
    poweroff
}

function action_change_php_version() {
    local domain site_php_version=$2 pb options status
    domain=$(apache_site_name "$1") || return 1
    pb=$(realpath "$dir/${BS_PATH_ANSIBLE_PLAYBOOKS}/${BS_ANSIBLE_PB_CHANGE_SITE_PHP}") || return 1
    options=$(project_ansible_vars '{}' "domain=$domain" "site_php_version=$site_php_version") || return 1
    if run_project_playbook "$pb" -e "$options"; then
        printf '   PHP %s is active for %s.\n' "$site_php_version" "$domain"
    else
        status=$?
        printf '   Could not change PHP for %s.\n' "$domain" >&2
        return "$status"
    fi
}

function action_settings_smtp_sites() {
    local pb options
    pb=$(realpath "$dir/${BS_PATH_ANSIBLE_PLAYBOOKS}/${BS_ANSIBLE_PB_SETTINGS_SMTP_SITES}") || return 1
    options=$(project_ansible_vars '{}' \
      "is_actions_account=Y" \
      "account_name=$site" \
      "email_from=$email_from" \
      "smtp_host=$host" \
      "smtp_port=$port" \
      "is_auth=$is_auth" \
      "login=$login" \
      "password=$password" \
      "authentication_method=$authentication_method" \
      "enable_TLS=$enable_TLS") || return 1

    if ! run_project_playbook "$pb" -e "$options"; then
      printf '   Could not save SMTP account %s. See the failed step above.\n' "$site" >&2
      return 1
    fi
}

function action_install_or_delete_netdata() {
    local pb login password hash_pass auth_source
    local -a options=(-e "netdata_action=$action")
    if [[ $action == INSTALL ]]; then
      if ! login=$(pwgen 20 1) || ! password=$(generate_password 30) ||
         ! hash_pass=$(printf '%s\n' "$password" | htpasswd -ni "$login"); then
        printf '   Could not generate Netdata login credentials.\n' >&2
        return 1
      fi
    fi

    pb=$(realpath "$dir/${BS_PATH_ANSIBLE_PLAYBOOKS}/${BS_ANSIBLE_PB_INSTALL_OR_DELETE_NETDATA}") || return 1
    if ! (
      flock --exclusive 9 || exit 1
      if [[ $action == INSTALL ]]; then
        auth_source=$(mktemp) || exit 1
        trap 'rm -f -- "$auth_source"' EXIT
        printf '%s\n' "$hash_pass" > "$auth_source" || exit 1
        options+=(-e "netdata_auth_source=$auth_source")
      fi
      run_project_playbook "$pb" "${options[@]}"
    ) 9>"$BS_NETDATA_MENU_LOCK"; then
      printf '   Could not complete Netdata %s. See the failed step above.\n' "${action,,}" >&2
      return 1
    fi

    if [ $action = "INSTALL" ]; then
      echo -e "
      Netdata is installed and configured.
      please follow the link \e[33mhttp://IP or domain/netdata/\e[0m or \e[33mhttps://IP or domain/netdata/\e[0m
      \e[33mLogin: ${login}\e[0m
      \e[33mPassword: ${password}\e[0m"
    fi

}

function action_install_or_delete_sphinx() {
    local pb
    pb=$(realpath "$dir/${BS_PATH_ANSIBLE_PLAYBOOKS}/${BS_ANSIBLE_PB_INSTALL_OR_DELETE_SPHINX}") || return 1
    run_project_playbook "$pb" -e "sphinx_action=$action"
}

function require_transformer_enterprise() {
    local edition LC_ALL=C.UTF-8
    # getCodes() may also contain Enterprise in other editions.
    edition=$(runuser --user "$BS_USER_SERVER_SITES" -- "$BS_TRANSFORMER_PHP_COMMAND" -- \
        "$full_path_site" "$BS_BX_CORE_PROLOG_PATH_AFTER_DOCUMENT_ROOT" <<'PHP'
<?php
define('NO_KEEP_STATISTIC', 'Y');
define('NO_AGENT_STATISTIC', 'Y');
define('NO_AGENT_CHECK', true);
define('NOT_CHECK_PERMISSIONS', true);
define('DisableEventsCheck', true);
$_SERVER['DOCUMENT_ROOT'] = rtrim($argv[1], '/');
require $_SERVER['DOCUMENT_ROOT'] . $argv[2];
echo trim(\Bitrix\Main\Application::getInstance()->getLicense()->getName());
PHP
    ) || edition=''
    if [[ -z $edition || $edition == *$'\n'* ]]; then
      printf '   Could not determine the Bitrix24 edition. Installation cancelled.\n' >&2
      return 1
    fi
    if [[ ! ${edition,,} =~ (^|[[:space:]:])(enterprise|энтерпрайз)($|[[:space:]-]) ]]; then
      printf '   File Conversion Server requires Bitrix24 Enterprise. Current edition: %s\n' "$edition" >&2
      return 1
    fi
}

function action_install_or_delete_file_conversion_server() {
    local pb options core_path

    if [[ $action == INSTALL ]]; then
      core_path="${full_path_site%/}${BS_BX_CORE_PROLOG_PATH_AFTER_DOCUMENT_ROOT}"
      if [[ ! -f $core_path ]]; then
        printf '   Bitrix core not found. Expected file: %s\n' "$core_path" >&2
        return 1
      fi
      require_transformer_enterprise || return 1
      if dpkg-query -W -f='${Status}' -- "$BS_TRANSFORMER_RABBITMQ_PACKAGE" 2>/dev/null | grep -qx 'install ok installed'; then
        printf '   RabbitMQ is already installed separately. Use a server without an existing RabbitMQ installation.\n' >&2
        return 1
      fi
    fi

    pb=$(realpath "$dir/${BS_PATH_ANSIBLE_PLAYBOOKS}/${BS_ANSIBLE_PB_INSTALL_OR_DELETE_FILE_CONVERSION_SERVER}") || return 1
    options=$(project_ansible_vars '{}' "file_conversion_server_action=$action" \
      "domain=$domain" "full_path_site=$full_path_site") || return 1
    if ! (
      flock --exclusive 9 || exit 1
      if [[ $action == INSTALL ]] && ! ansible-doc -t module community.rabbitmq.rabbitmq_user >/dev/null 2>&1; then
        ansible-galaxy collection install community.rabbitmq || exit 1
      fi
      run_project_playbook "$pb" -e "$options"
    ) 9>"$BS_TRANSFORMER_MENU_LOCK"; then
      printf '   Could not complete file conversion server %s. See the failed step above.\n' "${action,,}" >&2
      return 1
    fi
}

load_site_deletion_details() {
    local bx_path_site database_details
    local -a database_fields
    if ! site_directory_exists "$site"; then
        printf '   Site directory %s does not exist.\n' "$site" >&2
        return 1
    fi
    full_path_site="$BS_PATH_SITES/$site"
    bx_path_site="$full_path_site/bitrix"
    db_name= db_user= type=full
    if [[ -L $full_path_site || -L $bx_path_site ]]; then
        type=link
        return 0
    fi
    if ! database_details=$(runuser -u "$BS_USER_SERVER_SITES" -- php -- "$bx_path_site" \
      < "$dir/../helpers/php/get_database_data.php"); then
        printf '   Could not read the database settings for %s.\n' "$site" >&2
        return 1
    fi
    mapfile -t database_fields <<< "$database_details"
    if (( ${#database_fields[@]} != 2 )) || [[ -z ${database_fields[0]} || -z ${database_fields[1]} ]]; then
        printf '   Could not identify the database and database user for %s.\n' "$site" >&2
        return 1
    fi
    db_name=${database_fields[0]}
    db_user=${database_fields[1]}
}

function action_delete_site() (
    local pb site_name deletion_options
    flock --exclusive 9 || return 1
    load_site_deletion_details || return 1
    if (( $# )) && [[ $1 != "$type" || $2 != "$db_name" || $3 != "$db_user" ]]; then
        printf '   The site changed after confirmation. Check its details and try again.\n' >&2
        return 1
    fi
    pb=$(realpath "$dir/${BS_PATH_ANSIBLE_PLAYBOOKS}/${BS_ANSIBLE_PB_DELETE_SITE}") || return 1
    site_name=$(apache_site_name "$site") || return 1
    deletion_options=$(project_ansible_vars '{}' "site=$site_name" "full_path_site=$full_path_site" \
      "db_name=$db_name" "db_user=$db_user" "type=$type") || return 1
    if ! run_project_playbook "$pb" -e "$deletion_options"; then
        printf '   Could not complete deletion of %s. See the failed step above.\n' "$site" >&2
        return 1
    fi
) 9>"$BS_DELETE_SITE_LOCK"
