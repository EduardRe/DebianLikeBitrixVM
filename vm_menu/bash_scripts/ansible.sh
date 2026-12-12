#!/usr/bin/env bash

project_ansible_vars() {
    python3 -c '
import json
import sys

variables = json.loads(sys.argv[1])
for argument in sys.argv[2:]:
    key, value = argument.split("=", 1)
    if key.endswith("[]"):
        variables.setdefault(key[:-2], []).append(value)
    else:
        variables[key] = value
print(json.dumps(variables))
' "$@"
}

run_project_playbook() {
    local playbook=$1
    shift

    local -a ansible_options
    read -r -a ansible_options <<< "$BS_ANSIBLE_RUN_PLAYBOOKS_PARAMS"

    local settings
    settings=$(project_ansible_vars '{"bitrix_downloads":[],"site_php_extensions":[],"install_packages":[],"transformer_packages":[]}' \
        "ansible_python_interpreter=/usr/bin/python3" \
        "default_site_domain=$BS_DEFAULT_SITE_DOMAIN" \
        "default_full_path_site=$BS_PATH_DEFAULT_SITE" \
        "path_sites=$BS_PATH_SITES" \
        "user_server_sites=$BS_USER_SERVER_SITES" \
        "group_user_server_sites=$BS_GROUP_USER_SERVER_SITES" \
        "permissions_sites_dirs=$BS_PERMISSIONS_SITES_DIRS" \
        "permissions_sites_files=$BS_PERMISSIONS_SITES_FILES" \
        "${BS_DOWNLOAD_BITRIX_INSTALL_FILES_NEW_SITE[@]/#/bitrix_downloads[]=}" \
        "timeout_download_bitrix_install_files_new_site=$BS_TIMEOUT_DOWNLOAD_BITRIX_INSTALL_FILES_NEW_SITE" \
        "bx_core_prolog_path_after_document_root=$BS_BX_CORE_PROLOG_PATH_AFTER_DOCUMENT_ROOT" \
        "bx_cron_agents_path_file_after_document_root=$BS_BX_CRON_AGENTS_PATH_FILE_AFTER_DOCUMENT_ROOT" \
        "bx_cron_logs_path_dir=$BS_BX_CRON_LOGS_PATH_DIR" \
        "bx_cron_logs_path_file=$BS_BX_CRON_LOGS_PATH_FILE" \
        "site_php_version=$BS_DEFAULT_PHP_VERSION" \
        "debian_php_version=$BS_DEBIAN_PHP_VERSION" \
        "${BS_PHP_EXTENSIONS[@]/#/site_php_extensions[]=}" \
        "php_short_open_tag=$BS_PHP_SHORT_OPEN_TAG" \
        "php_memory_limit=$BS_PHP_MEMORY_LIMIT" \
        "php_upload_max_filesize=$BS_PHP_UPLOAD_MAX_FILESIZE" \
        "php_post_max_size=$BS_PHP_POST_MAX_SIZE" \
        "php_max_execution_time=$BS_PHP_MAX_EXECUTION_TIME" \
        "php_max_input_vars=$BS_PHP_MAX_INPUT_VARS" \
        "php_opcache_revalidate_freq=$BS_PHP_OPCACHE_REVALIDATE_FREQ" \
        "path_php_fpm_sockets=$BS_PATH_PHP_FPM_SOCKETS" \
        "site_php_command=$BS_SITE_PHP_COMMAND" \
        "php_sury_url=$BS_PHP_SURY_URL" \
        "php_sury_keyring_url=$BS_PHP_SURY_KEYRING_URL" \
        "php_sury_keyring=$BS_PHP_SURY_KEYRING" \
        "php_sury_shared_priority=$BS_PHP_SURY_SHARED_PRIORITY" \
        "php_sury_package_priority=$BS_PHP_SURY_PACKAGE_PRIORITY" \
        "system_file_user=$BS_SYSTEM_FILE_USER" \
        "system_file_group=$BS_SYSTEM_FILE_GROUP" \
        "system_directory_mode=$BS_SYSTEM_DIRECTORY_MODE" \
        "system_file_mode=$BS_SYSTEM_FILE_MODE" \
        "system_executable_mode=$BS_SYSTEM_EXECUTABLE_MODE" \
        "private_directory_mode=$BS_PRIVATE_DIRECTORY_MODE" \
        "private_file_mode=$BS_PRIVATE_FILE_MODE" \
        "install_state_directory=$BS_INSTALL_STATE_DIRECTORY" \
        "install_db_password_file=$BS_INSTALL_DB_PASSWORD_FILE" \
        "install_site_user_password_file=$BS_INSTALL_SITE_USER_PASSWORD_FILE" \
        "site_user_home=$BS_SITE_USER_HOME" \
        "site_user_shell=$BS_SITE_USER_SHELL" \
        "site_crypto_key_length=$BS_SITE_CRYPTO_KEY_LENGTH" \
        "${BS_INSTALL_PACKAGES[@]/#/install_packages[]=}" \
        "local_service_host=$BS_LOCAL_SERVICE_HOST" \
        "default_db_name=$BS_DEFAULT_DB_NAME" \
        "default_db_user=$BS_DEFAULT_DB_USER" \
        "db_password_length=$BS_CHAR_DB_PASSWORD" \
        "db_character_set_server=$BS_DB_CHARACTER_SET_SERVER" \
        "db_collation_server=$BS_DB_COLLATION" \
        "db_innodb_strict_mode=$BS_DB_INNODB_STRICT_MODE" \
        "db_socket=$BS_DB_SOCKET" \
        "service_mariadb_name=$BS_SERVICE_MARIADB_NAME" \
        "service_cron_name=$BS_SERVICE_CRON_NAME" \
        "service_redis_name=$BS_SERVICE_REDIS_NAME" \
        "redis_config=$BS_REDIS_CONFIG" \
        "redis_port=$BS_REDIS_PORT" \
        "service_nginx_name=$BS_SERVICE_NGINX_NAME" \
        "${BS_NGINX_CONFIG_TEST_COMMAND[@]/#/nginx_config_test_command[]=}" \
        "path_nginx=$BS_PATH_NGINX" \
        "path_nginx_sites_conf=$BS_PATH_NGINX_SITES_CONF" \
        "path_nginx_sites_enabled=$BS_PATH_NGINX_SITES_ENABLED" \
        "nginx_include_dir=$BS_NGINX_INCLUDE_DIR" \
        "nginx_client_max_body_size=$BS_NGINX_CLIENT_MAX_BODY_SIZE" \
        "nginx_proxy_timeout=$BS_NGINX_PROXY_TIMEOUT" \
        "nginx_static_cache_ttl=$BS_NGINX_STATIC_CACHE_TTL" \
        "nginx_tls_certificate=$BS_NGINX_TLS_CERTIFICATE" \
        "nginx_tls_key=$BS_NGINX_TLS_KEY" \
        "nginx_tls_certificate_days=$BS_NGINX_TLS_CERTIFICATE_DAYS" \
        "nginx_tls_rsa_bits=$BS_NGINX_TLS_RSA_BITS" \
        "service_apache_name=$BS_SERVICE_APACHE_NAME" \
        "${BS_APACHE_CONFIG_TEST_COMMAND[@]/#/apache_config_test_command[]=}" \
        "path_apache=$BS_PATH_APACHE" \
        "path_apache_sites_conf=$BS_PATH_APACHE_SITES_CONF" \
        "path_apache_sites_enabled=$BS_PATH_APACHE_SITES_ENABLED" \
        "path_apache_site_php=$BS_PATH_APACHE_SITE_PHP" \
        "apache_backend_port=$BS_APACHE_BACKEND_PORT" \
        "bitrix_vm_env_file=$BS_VAR_PATH_FILE_BVM" \
        "bitrix_vm_variable=$BS_VAR_NAME_BVM" \
        "bitrix_vm_apache_config=$BS_BITRIX_VM_APACHE_CONFIG" \
        "service_netdata_name=$BS_SERVICE_NETDATA_NAME" \
        "netdata_package_name=$BS_NETDATA_PACKAGE_NAME" \
        "netdata_installer_url=$BS_NETDATA_INSTALLER_URL" \
        "netdata_config_file=$BS_NETDATA_CONFIG_FILE" \
        "netdata_bind_ip=$BS_NETDATA_BIND_IP" \
        "netdata_port=$BS_NETDATA_PORT" \
        "netdata_nginx_auth_file=$BS_NETDATA_NGINX_AUTH_FILE" \
        "${BS_NETDATA_DATA_DIRECTORIES[@]/#/netdata_data_directories[]=}" \
        "netdata_install_state_dir=$BS_NETDATA_INSTALL_STATE_DIR" \
        "netdata_removal_marker=$BS_NETDATA_REMOVAL_MARKER" \
        "sphinx_package_name=$BS_SPHINX_PACKAGE_NAME" \
        "service_sphinx_name=$BS_SERVICE_SPHINX_NAME" \
        "sphinx_config_file=$BS_SPHINX_CONFIG_FILE" \
        "sphinx_runtime_directory=$BS_SPHINX_RUNTIME_DIRECTORY" \
        "sphinx_log_directory=$BS_SPHINX_LOG_DIRECTORY" \
        "sphinx_data_directory=$BS_SPHINX_DATA_DIRECTORY" \
        "service_sphinx_start_name=$BS_SERVICE_SPHINX_START_NAME" \
        "sphinx_start_unit=$BS_SPHINX_START_UNIT" \
        "sphinx_start_script=$BS_SPHINX_START_SCRIPT" \
        "service_transformer_name=$BS_SERVICE_TRANSFORMER_NAME" \
        "service_transformer_rabbitmq_name=$BS_SERVICE_TRANSFORMER_RABBITMQ_NAME" \
        "${BS_TRANSFORMER_PACKAGES[@]/#/transformer_packages[]=}" \
        "transformer_rabbitmq_package=$BS_TRANSFORMER_RABBITMQ_PACKAGE" \
        "transformer_state_directory=$BS_TRANSFORMER_STATE_DIRECTORY" \
        "transformer_state_file=$BS_TRANSFORMER_STATE_FILE" \
        "transformer_site_marker=$BS_TRANSFORMER_SITE_MARKER" \
        "transformer_service_file=$BS_TRANSFORMER_SERVICE_FILE" \
        "transformer_runtime_directory=$BS_TRANSFORMER_RUNTIME_DIRECTORY" \
        "transformer_log_directory=$BS_TRANSFORMER_LOG_DIRECTORY" \
        "transformer_cache_directory=$BS_TRANSFORMER_CACHE_DIRECTORY" \
        "transformer_web_cache_directory=$BS_TRANSFORMER_WEB_CACHE_DIRECTORY" \
        "transformer_legacy_launcher=$BS_TRANSFORMER_LEGACY_LAUNCHER" \
        "transformer_legacy_tmpfiles=$BS_TRANSFORMER_LEGACY_TMPFILES" \
        "transformer_cleanup_script=$BS_TRANSFORMER_CLEANUP_SCRIPT" \
        "transformer_cron_file=$BS_TRANSFORMER_CRON_FILE" \
        "transformer_php_command=$BS_TRANSFORMER_PHP_COMMAND" \
        "transformer_worker_path_after_document_root=$BS_TRANSFORMER_WORKER_PATH_AFTER_DOCUMENT_ROOT" \
        "transformer_worker_children=$BS_TRANSFORMER_WORKER_CHILDREN" \
        "transformer_libreoffice_command=$BS_TRANSFORMER_LIBREOFFICE_COMMAND" \
        "transformer_rabbitmq_system_user=$BS_TRANSFORMER_RABBITMQ_SYSTEM_USER" \
        "transformer_rabbitmq_config_file=$BS_TRANSFORMER_RABBITMQ_CONFIG_FILE" \
        "transformer_rabbitmq_env_file=$BS_TRANSFORMER_RABBITMQ_ENV_FILE" \
        "transformer_rabbitmq_plugins_file=$BS_TRANSFORMER_RABBITMQ_PLUGINS_FILE" \
        "transformer_rabbitmq_data_directory=$BS_TRANSFORMER_RABBITMQ_DATA_DIRECTORY" \
        "transformer_rabbitmq_port=$BS_TRANSFORMER_RABBITMQ_PORT" \
        "smtp_file_sites_config=$BS_SMTP_FILE_SITES_CONFIG" \
        "smtp_system_config=$BS_SMTP_SYSTEM_CONFIG" \
        "smtp_file_user_config=$BS_SMTP_FILE_USER_CONFIG" \
        "smtp_file_group_user_config=$BS_SMTP_FILE_GROUP_USER_CONFIG" \
        "smtp_file_permissions_config=$BS_SMTP_FILE_PERMISSIONS_CONFIG" \
        "smtp_file_user_log=$BS_SMTP_FILE_USER_LOG" \
        "smtp_file_group_user_log=$BS_SMTP_FILE_GROUP_USER_LOG" \
        "smtp_path_logs=$BS_SMTP_PATH_LOGS" \
        "smtp_timeout=$BS_SMTP_TIMEOUT" \
        "smtp_path_wrapp_script_sh=$BS_SMTP_PATH_WRAPP_SCRIPT_SH" \
        "smtp_wrapper_mode=$BS_SMTP_WRAPPER_MODE" \
        "push_server_config=$BS_PUSH_SERVER_CONFIG" \
        "push_version=$BS_PUSH_VERSION" \
        "push_package_url=$BS_PUSH_PACKAGE_URL" \
        "push_package_sha256=$BS_PUSH_PACKAGE_SHA256" \
        "push_service_name=$BS_PUSH_SERVICE_NAME" \
        "push_run_user=$BS_PUSH_RUN_USER" \
        "push_run_group=$BS_PUSH_RUN_GROUP" \
        "push_path_package=$BS_PUSH_PATH_PACKAGE" \
        "push_path_config=$BS_PUSH_PATH_CONFIG" \
        "push_state_directory=$BS_PUSH_STATE_DIRECTORY" \
        "push_logs_directory=$BS_PUSH_LOGS_DIRECTORY" \
        "push_config_mode=$BS_PUSH_CONFIG_MODE" \
        "push_signing_key_length=$BS_PUSH_SIGNING_KEY_LENGTH" \
        "push_signature_algorithm=$BS_PUSH_SIGNATURE_ALGORITHM" \
        "push_publish_port=$BS_PUSH_PUBLISH_PORT" \
        "push_subscribe_port=$BS_PUSH_SUBSCRIBE_PORT" \
        "push_local_frontend_port=$BS_PUSH_LOCAL_FRONTEND_PORT" \
        "push_mobile_http_port=$BS_PUSH_MOBILE_HTTP_PORT" \
        "push_mobile_https_port=$BS_PUSH_MOBILE_HTTPS_PORT" \
        "push_proxy_timeout=$BS_PUSH_PROXY_TIMEOUT" \
        "push_publish_route=$BS_PUSH_PUBLISH_ROUTE" \
        "push_rest_route=$BS_PUSH_REST_ROUTE" \
        "push_poll_route=$BS_PUSH_POLL_ROUTE" \
        "push_websocket_route=$BS_PUSH_WEBSOCKET_ROUTE"
    ) || return

    ansible-playbook "$playbook" "${ansible_options[@]}" --extra-vars "$settings" "$@"
}
