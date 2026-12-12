#!/bin/bash
dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

source "$dir/utils.sh"
source "$dir/actions.sh"

menu_action() {
  local status=0
  "$@" || status=$?
  press_any_key_to_return_menu
  return "$status"
}

confirm_menu_action() {
  local answer
  while read -r -p "$1" answer; do
    case $answer in
      [Yy]*) return 0 ;;
      [Nn]*) return 1 ;;
      0) menu_cancel; return 1 ;;
      *) echo "   Please enter Y or N." ;;
    esac
  done
  menu_cancel
}

function do_load_menu() {
  action_check_new_version_menu &
  load_bitrix_vm_version
  if [ $BS_SHOW_IP_CURRENT_SERVER_IN_MENU = true ]; then
    get_ip_current_server
  fi
}

main_menu(){
    comand=;
    until [[ "$comand" == "0" ]]; do
    clear;

    do_load_menu;

    local mesg_menu_emulate_bitrix_vm="Enable Bitrix VM emulating"
    if [[ ! -z "${!BS_VAR_NAME_BVM}" ]]; then
      mesg_menu_emulate_bitrix_vm="Disable Bitrix VM emulating (version: ${!BS_VAR_NAME_BVM})"
    fi

    local msg_new_version_menu="";
    local update_menu_action="";
    local nv
    if nv=$(available_menu_update); then
      msg_new_version_menu="\e[33m          New version of Debian Like BitrixVM
          (your version ${BS_VERSION_MENU} -> new version ${nv}) please follow the link
          \e]8;;${BS_REPOSITORY_URL}\a${BS_REPOSITORY_URL}\e]8;;\a or enter \"update_menu\" to update your menu\n\e[0m"
      update_menu_action="Enter \"update_menu\" to update your menu";
    fi

    echo -e "          Welcome to the menu \"Debian Like BitrixVM\" version ${BS_VERSION_MENU}         \n\n";
    if [ $BS_SHOW_IP_CURRENT_SERVER_IN_MENU = true ]; then
      echo -e "          ${CURRENT_SERVER_IP}\n";
    fi
    echo -e "${msg_new_version_menu}";
    echo "          1) List of sites dirs";
    echo "          2) Add site";
    echo "          3) Configure Let\`s Encrypt certificate";
    echo "          4) Enable or Disable redirect HTTP to HTTPS";
    echo "          5) ${mesg_menu_emulate_bitrix_vm}";
    echo "          6) Change PHP version for a site";
    echo "          7) Settings SMTP sites";
    echo "          8) Installing Extensions";
    echo "          9) Update server";
    echo "          R) Restart the server";
    echo "          P) Turn off the server";
    echo "          DELETE_SITE) Delete a site";
    if [ -n "${update_menu_action}" ]; then
      echo -e "\e[33m             ${update_menu_action}\e[0m";
    fi
    echo "          0) Exit";
    echo "             Enter 0 at any prompt to cancel";
    echo -e "\n\n";
    echo -n "Enter command: "
    read comand

    case $comand in

     "1") show_sites_dirs ;;
     "2") add_site ;;
     "3") get_lets_encrypt_certificate ;;
     "4") enable_or_disable_redirect_http_to_https ;;
     "5") clear; menu_action action_emulate_bitrix_vm ;;
     "6") change_php_version ;;
     "7") settings_smtp_sites ;;
     "8") menu_install_extensions ;;
     "9") update_server ;;
     "R") reboot_server ;;
     "P") power_off_server ;;
     "DELETE_SITE") delete_site ;;
     "update_menu") update_menu;;

    0|z)  exit
    ;;
     *)
     echo "Error unknown command"
     ;;

    esac
    done
}

menu_install_extensions(){
    comand=;
    until [[ "$comand" == "0" ]]; do
    clear;

    echo -e "\n          Menu -> Installing Extensions:\n";
    echo "          1) Install/Delete Sphinx";
    echo "          2) Install/Delete File Conversion Server (transformer)";
    echo "          3) Install/Delete Netdata";
    echo "          0) Return to main menu";
    echo -e "\n\n";
    echo -n "Enter command: "
    read comand

    case $comand in

     "1") install_sphinx ;;
     "2") install_file_conversion_server ;;
     "3") install_netdata ;;

    0|z)  main_menu
    ;;
     *)
     echo "Error unknown command"
     ;;

    esac
    done
}

# Function to sanitize and limit the length of names
sanitize_name() {
    local input=$1 max_length=$2
    local sanitized; sanitized=$(echo "$input" | sed 's/-//g' | sed 's/\./_/g' | "${dir_helpers}/perl/translate.pl")
    sanitized=$(cut -c-"$max_length" <<< "$sanitized")
    sanitized=${sanitized%_}
    printf "%s" "$sanitized"
}

# Function to generate a random hash
generate_random_hash() {
    local hash_length=8
    local hash; hash=$(openssl rand -hex "$hash_length")
    printf "%s" "$hash"
}

add_site(){
    local site_php_version
    clear;
    list_sites;

    domain=''
    mode=''
    db_name=''
    db_user=''
    db_password=$(generate_password $BS_CHAR_DB_PASSWORD)
    path_site_from_links=$BS_PATH_DEFAULT_SITE

    ssl_lets_encrypt="N";
    ssl_lets_encrypt_www=$BS_LETS_ENCRYPT_WWW
    ssl_lets_encrypt_email='';
    redirect_to_https=$BS_REDIRECT_TO_HTTPS

    echo -e "\n   Menu -> Add a site:\n";
    while [[ -z "$domain" ]]; do
       read_by_def "   Enter site domain (example: example.com): " domain $domain || return
       if [ -z "$domain" ]; then
        echo "   Incorrect site domain! Please enter site domain";
        elif ! valid_site_domain "$domain"; then
        domain=''
        echo "   Please enter a valid domain name."
        elif site_name_taken "$domain"; then
        domain='';
        echo "   Domain already exists! Please enter another site domain";
       fi
    done

    ssl_lets_encrypt_email=$(echo "admin@$domain" | "${dir_helpers}/perl/translate.pl")

    while true; do
        read -r -p "   Enter site mode link or full: " mode || return
        case $mode in
            0) menu_cancel; return ;;
            link ) break;;
            full ) break;;
            * ) echo "   Incorrect site mode";;
        esac
    done

    read_site_php_version site_php_version "$BS_DEFAULT_PHP_VERSION" || return
    case $mode in
      link )
        read_by_def "   Enter path to links site (default: $path_site_from_links): " path_site_from_links $path_site_from_links || return
      ;;
      full )
          while true; do
            db_name=$(sanitize_name "db_$domain" "$BS_MAX_CHAR_DB_NAME")
            db_user=$(sanitize_name "usr_$domain" "$BS_MAX_CHAR_DB_USER")

            if site_database_in_use "$db_name" "$db_user"; then
                printf "Warning: Database '%s' or User '%s' already exists. Generating unique names...\n" "$db_name" "$db_user" >&2
                local unique_hash; unique_hash=$(generate_random_hash)
                db_name=$(sanitize_name "db_$domain_$unique_hash" "$BS_MAX_CHAR_DB_NAME")
                db_user=$(sanitize_name "usr_$domain_$unique_hash" "$BS_MAX_CHAR_DB_USER")
            fi

            # Ensure generated names are unique
            while site_database_in_use "$db_name" "$db_user"; do
                printf "Error: Generated names '%s' or '%s' already exist. Regenerating...\n" "$db_name" "$db_user" >&2
                unique_hash=$(generate_random_hash)
                db_name=$(sanitize_name "db_$domain_$unique_hash" "$BS_MAX_CHAR_DB_NAME")
                db_user=$(sanitize_name "usr_$domain_$unique_hash" "$BS_MAX_CHAR_DB_USER")
            done

            while true; do
                read_by_def "   Enter database name: (default: $db_name): " db_name $db_name || return
                db_name=$(sanitize_name "$db_name" "$BS_MAX_CHAR_DB_NAME")

                if site_database_in_use "$db_name" ''; then
                    printf "Error: Database '%s' already exists.\n" "$db_name" >&2
                    unique_hash=$(generate_random_hash)
                    db_name=$(sanitize_name "db_$domain_$unique_hash" "$BS_MAX_CHAR_DB_NAME")
                    continue
                fi

                break
            done

            while true; do
                read_by_def "   Enter database user: (default: $db_user): " db_user $db_user || return
                db_user=$(sanitize_name "$db_user" "$BS_MAX_CHAR_DB_USER")

                if site_database_in_use '' "$db_user"; then
                    printf "Error: User '%s' already exists.\n" "$db_user" >&2
                    unique_hash=$(generate_random_hash)
                    db_user=$(sanitize_name "usr_$domain_$unique_hash" "$BS_MAX_CHAR_DB_USER")
                    continue
                fi

                break
            done

            IFS= read_by_def "   Enter database password: (default: $db_password): " db_password "$db_password" || return
            break
        done
      ;;
    esac

    read_by_def "   Enter Y or N for setting SSL Let\`s Encrypt site (default: $ssl_lets_encrypt): " ssl_lets_encrypt $ssl_lets_encrypt || return
    ssl_lets_encrypt="${ssl_lets_encrypt^^}"

    if [ $ssl_lets_encrypt == "Y" ]; then
        read_by_def "   Enter Y or N to get a certificate for WWW (default: $ssl_lets_encrypt_www): " ssl_lets_encrypt_www $ssl_lets_encrypt_www || return
        read_by_def "   Enter email for SSL Let\`s Encrypt (default: $ssl_lets_encrypt_email): " ssl_lets_encrypt_email $ssl_lets_encrypt_email || return
        read_by_def "   Enter Y or N for redirect HTTP to HTTPS (default: $redirect_to_https): " redirect_to_https $redirect_to_https || return
        redirect_to_https="${redirect_to_https^^}"
        ssl_lets_encrypt_www="${ssl_lets_encrypt_www^^}"
    fi


    echo -e "\n   Entered data:\n"
    echo "   Domain: $domain";
    echo "   Mode: $mode";
    echo "   PHP version: $site_php_version"

    case $mode in
      link )
        echo "   Path to links site: $path_site_from_links";
      ;;
      full )
        echo "   Database name: $db_name";
        echo "   Database user: $db_user";
        echo "   Database password: $db_password";
      ;;
    esac

    echo "   SSL Let\`s Encrypt: $ssl_lets_encrypt";

    if [ $ssl_lets_encrypt == "Y" ]; then
        echo "   Get a certificate for WWW: $ssl_lets_encrypt_www"
        echo "   SSL Let\`s Encrypt email: $ssl_lets_encrypt_email"
        echo "   Redirect HTTP to HTTPS: $redirect_to_https"
    fi

    echo -e "\n\n"

    if confirm_menu_action "   Do you really want to create a website? (Y/N): "; then
        action_create_site
    fi
}

show_sites_dirs(){
  clear;
  list_sites;

  press_any_key_to_return_menu;
}

get_lets_encrypt_certificate(){
  clear;
  list_sites;

    domain=''
    email='';

    path_site=$BS_PATH_DEFAULT_SITE
    redirect_to_https=$BS_REDIRECT_TO_HTTPS
    is_www=$BS_LETS_ENCRYPT_WWW

    echo -e "\n   Menu -> Configure Let\`s Encrypt certificate:\n";
    while [[ -z "$domain" ]]; do
       read_by_def "   Enter site domain (example: example.com): " domain $domain || return
       if [ -z "$domain" ]; then
        echo "   Incorrect site domain! Please enter another site domain";
       fi
    done

    email=$(echo "admin@$domain" | "${dir_helpers}/perl/translate.pl")

    read_by_def "   Enter full path to site (default: $path_site): " path_site "$path_site" || return
    read_by_def "   Enter Y or N to get a certificate for WWW (default: $is_www): " is_www $is_www || return
    read_by_def "   Enter email (default: $email): " email $email || return
    read_by_def "   Enter Y or N for redirecting HTTP to HTTPS (default: $redirect_to_https): " redirect_to_https $redirect_to_https || return
    redirect_to_https="${redirect_to_https^^}"
    is_www="${is_www^^}"

    echo -e "\n   Entered data:\n"
    echo "   Domain: $domain";
    echo "   Full path to site: $path_site";
    echo "   Get a certificate for WWW: $is_www"
    echo "   Email: $email"
    echo "   Redirecting HTTP to HTTPS: $redirect_to_https"

    echo -e "\n\n"

    if confirm_menu_action "   Do you really want to create a SSL Let\`s Encrypt certificate? (Y/N): "; then
        menu_action action_get_lets_encrypt_certificate
    fi
}

enable_or_disable_redirect_http_to_https(){
  clear;
  list_sites;

  site=$BS_DEFAULT_SITE_NAME;

  echo -e "\n   Enable or Disable redirecting HTTP to HTTPS:\n";

  read_by_def "   Enter site dir (default: $site): " site "$site" || return
  until site_directory_exists "$site"; do
    echo "   Site dir does not exist. Choose a directory from the list."
    read_by_def "   Enter site dir: " site "" || return
  done

  current_state='disabled';
  action='enable';
  if [[ -f "$BS_PATH_SITES/$site/.htsecure" ]]; then
    current_state='enabled'
    action='disable'
  fi

   echo "   Your site $site redirecting HTTP to HTTPS status: $current_state";

  if confirm_menu_action "   Do you really want to $action redirect HTTP to HTTPS? (Y/N): "; then
    menu_action action_enable_or_disable_redirect_http_to_https
  fi
}

function update_menu(){
    clear;

    if [ -z "${BS_BRANCH_UPDATE_MENU}" ]; then
      echo -e "Menu updates are unavailable for this OS release and installed menu version.\n";
      press_any_key_to_return_menu;
      return 0;
    fi

    if confirm_menu_action "   Do you really want to update menu? (Y/N): "; then
        if action_update_menu; then exit 0; fi
        press_any_key_to_return_menu
    fi
}

function update_server(){
    clear;

    if confirm_menu_action "   Do you really want to update server? (Y/N): "; then
        menu_action action_update_server
    fi
}

function change_php_version() {
     local site current_version new_version_php
    clear
    list_sites
    read_by_def "   Enter site (default: $BS_DEFAULT_SITE_NAME): " site "$BS_DEFAULT_SITE_NAME" || return
     if ! site_directory_exists "$site" ||
        ! current_version=$(get_site_php_version "$site") || [[ -z "$current_version" ]]; then
        echo "   The selected site does not have a PHP configuration."
        press_any_key_to_return_menu
        return 1
    fi
    read_site_php_version new_version_php "$current_version" || return
    printf '\n   Site: %s. PHP: %s -> %s\n' "$site" "$current_version" "$new_version_php"

     if confirm_menu_action "   Do you really want to change PHP version for this site? (Y/N): "; then
         menu_action action_change_php_version "$site" "$new_version_php"
     fi
}

function settings_smtp_sites() {
    clear;
    list_sites;

    smtp_defaults

    echo -e "\n   Menu -> Settings SMTP sites:\n";

    read_by_def "   Enter site dir (default: $site): " site "$site" || return
    until site_directory_exists "$site"; do
      echo "   Site dir does not exist. Choose a directory from the list."
      read_by_def "   Enter site dir: " site "" || return
    done

    site=$(apache_site_name "$site")

    action=create
    if res=$(smtp_account_settings "$site") && [[ -n ${res//[[:space:]]} ]]; then
      action=update
      echo -e "\e[33m\n   The ${site} account has been found. Here are his settings:\n\e[0m"
      printf '%s\n\n' "$res"
    else
      echo -e "\e[1;34m\n   The ${site} account was not found. Creating a new account:\n\e[0m"
    fi

    read_by_def "   Enter From email address (example: test@example.com): " email_from $email_from || return
    read_by_def "   Enter server address or DNS (127.0.0.1): " host $host || return
    read_by_def "   Enter server port (default: ${port}): " port $port || return

    read_by_def "   Enter Y or N for to use SMTP authentication on ${host}:${port} (default: $is_auth): " is_auth $is_auth || return
    is_auth="${is_auth^^}"

    if [[ $is_auth == "Y" ]]; then
      login="${email_from}"
      read_by_def "   Enter login (default: $login): " login $login || return
      IFS= read_by_def "   Enter password: " password "$password" || return
      echo -e "\e[1;34m\n   Available methods are plain,scram-sha-1,cram-md5,gssapi,external,digest-md5,login,ntlm\n\e[0m"
      read_by_def "   Enter SMTP authentication method (default: $authentication_method): " authentication_method $authentication_method || return
    fi

    read_by_def "   Enter Y or N to enable TLS for ${host}:${port} (default: $enable_TLS): " enable_TLS $enable_TLS || return
    enable_TLS="${enable_TLS^^}"

    echo -e "\n   Entered data:\n"
    echo "   Site dir (account): $site";
    echo "   From email address: $email_from";
    echo "   Server address or DNS: $host"
    echo "   Server port: $port"
    echo "   Use SMTP authentication: $is_auth"

    if [[ $is_auth == "Y" ]]; then
      echo "   Login: $login"
      echo "   Password: $password"
      echo "   SMTP authentication method: $authentication_method"
    fi

    echo "   Enable TLS: $enable_TLS"

    echo -e "\n\n"

    if confirm_menu_action "   Do you really want to ${action} a SMTP account? (Y/N): "; then
        menu_action action_settings_smtp_sites
    fi
}

function reboot_server() {
  clear
  if confirm_menu_action $'   Do you really want to\e[33m RESTART \e[0mserver? (Y/N): '; then
    action_reboot_server
  fi
}

function power_off_server() {
  clear
  if confirm_menu_action $'   Do you really want to\e[33m SHUT DOWN \e[0mserver? (Y/N): '; then
    action_power_off_server
  fi
}

function install_netdata() {
  local action_color
  clear

  is_install_netdata=$(which netdata);
  action="INSTALL"
  if [[ -n "$is_install_netdata" || -f $BS_NETDATA_REMOVAL_MARKER ]]; then
      action="DELETE"
  fi

  action_color=$'\e[33m '"$action"$' \e[0m'
  if confirm_menu_action "   Do you really want to${action_color}Netdata? (Y/N): "; then
    menu_action action_install_or_delete_netdata
  fi
}

function install_sphinx() {
  local action_color
  clear

  action="INSTALL"
  if dpkg-query -W -f='${Status}' -- "$BS_SPHINX_PACKAGE_NAME" 2>/dev/null | grep -q "ok installed"; then
      action="DELETE"
  fi

  action_color=$'\e[33m '"$action"$' \e[0m'
  if confirm_menu_action "   Do you really want to${action_color}Sphinx? (Y/N): "; then
    menu_action action_install_or_delete_sphinx
  fi
}

function install_file_conversion_server() {
  local action_color
  clear
  domain='';
  full_path_site=$BS_PATH_DEFAULT_SITE
  action="INSTALL";
  if [[ -f $BS_TRANSFORMER_STATE_FILE || -f $BS_TRANSFORMER_SERVICE_FILE ]]; then
      action="DELETE"
  fi

  if [ $action == "INSTALL" ]; then
    list_sites;
    echo -e "\n";

    while [[ -z "$domain" ]]; do
       read_by_def "   Enter site domain (example: example.com): " domain $domain || return
       if [ -z "$domain" ]; then
        echo "   Incorrect site domain! Please enter another site domain";
       fi
    done

    read_by_def "   Enter full path to site (default: $full_path_site): " full_path_site "$full_path_site" || return

    echo -e "\n   Entered data:\n"
    echo "   Domain: $domain";
    echo "   Full path site: $full_path_site";
    echo -e "\n";
  fi

  action_color=$'\e[33m '"$action"$' \e[0m'
  if confirm_menu_action "   Do you really want to${action_color}File Conversion Server (transformer)? (Y/N): "; then
    menu_action action_install_or_delete_file_conversion_server
  fi
}

function delete_site() {
    clear;
    list_sites;
    echo -e "\n   Menu ->\e[33m Delete site:\e[0m\n";

    site=''
    read_by_def "   Enter site dir: " site "" || return
    until site_directory_exists "$site"; do
        echo "   Site dir does not exist. Choose a directory from the list."
        read_by_def "   Enter site dir: " site "" || return
    done

    if ! load_site_deletion_details; then
        press_any_key_to_return_menu
        return 1
    fi

    echo -e "\n  \e[33m You entered ${type^^} site:\e[0m";

    if [[ "$type" == "full" ]]; then

        echo -e "\n  \e[33m The site directory (${full_path_site}) will be permanently deleted!!!\e[0m";
        echo -e "\n  \e[33m The database (${db_name}) and the user database (${db_user}) will be permanently deleted!!!\e[0m";
        echo -e "\n  \e[33m Nginx and Apache configs will be renamed!!!\e[0m";
    else

        echo -e "\n  \e[33m The site directory (${full_path_site}) will be permanently deleted!!!\e[0m";
        echo -e "\n  \e[33m Nginx and Apache configs will be renamed!!!\e[0m";
    fi

    echo -e "\n";

    action_color="\e[33m PERMANENTLY DELETE THE SITE ${site}\e[0m"
    while true; do
      local code_rand=$((100000 + RANDOM % 899999))
      read -r -p "  If you really want to$(echo -e "${action_color}"), enter the code: ${code_rand} or enter 0 to exit " answer
      case $answer in
        $code_rand ) break;;
        0 ) menu_cancel; return ;;
      esac
    done

    echo -e "\n";

    if confirm_menu_action "   Do you really want to delete site? (Y/N): "; then
        menu_action action_delete_site "$type" "$db_name" "$db_user"
    fi
}
