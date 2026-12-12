#!/usr/bin/env bash
set -euo pipefail
umask 077

project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
config="$project/vm_menu/bash_scripts/config.sh"
merge_config="$project/vm_menu/bash_scripts/merge_config.sh"
example="$project/.env.menu.example"
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT
export BS_MENU_ENV_FILE="$fixture/.env.menu"

sed -nE 's/^(BS_[A-Z0-9_]+)=.*/\1/p' "$config" > "$fixture/default-names"
sed -nE 's/^# (BS_[A-Z0-9_]+)=.*/\1/p' "$example" > "$fixture/example-names"
sed '/^BS_VERSION_MENU$/d' "$fixture/default-names" | cmp - "$fixture/example-names"

settings() (
    source "$1"
    while IFS= read -r name; do declare -p "$name"; done < "$fixture/default-names"
)

settings "$config" > "$fixture/defaults"
settings "$merge_config" > "$fixture/no-overrides"
cmp "$fixture/defaults" "$fixture/no-overrides"
cp "$example" "$BS_MENU_ENV_FILE"
settings "$merge_config" > "$fixture/commented-example"
cmp "$fixture/defaults" "$fixture/commented-example"
sed -nE 's/^# (BS_[A-Z0-9_]+=.*)/\1/p' "$example" > "$BS_MENU_ENV_FILE"
settings "$merge_config" > "$fixture/enabled-example"
cmp "$fixture/defaults" "$fixture/enabled-example"
printf 'PASS shipped defaults and the complete example produce the same configuration\n'

export MENU_TEST_ROOT="$fixture/сайты и данные"
installed_version=$(source "$config"; printf '%s\n' "$BS_VERSION_MENU")
cat > "$BS_MENU_ENV_FILE" <<'ENV'
BS_VERSION_MENU=999.999.999
BS_PATH_SITES="$SITE_ROOT/web"
BS_DEFAULT_SITE_NAME='custom-site'
BS_SMTP_PATH_LOGS="${BS_PATH_DEFAULT_SITE}/mail/$BS_DEFAULT_SITE_NAME/$BS_VERSION_MENU"
BS_NGINX_INCLUDE_DIR="first dir"
BS_NGINX_INCLUDE_DIR="last dir" # the last assignment wins
BASE="$MENU_TEST_ROOT"
SITE_ROOT="${BASE}/sites"
BS_SERVICE_NGINX_NAME=custom-nginx.service
BS_PHP_EXTENSIONS=(
  "${BS_PHP_EXTENSIONS[@]}"
  "extension with spaces" # preserve each array element
)
BS_NETDATA_DATA_DIRECTORIES=("$BS_PATH_SITES/netdata" 'literal $BASE')
BS_EXCLUDED_DIRS_SITES=()
BS_REPOSITORY_URL=
BS_REDIS_PORT=0
BS_PUSH_PATH_PACKAGE="${BS_PUSH_PATH_PACKAGE}/custom"
BS_SMTP_SYSTEM_CONFIG="/tmp/escaped\$name with # and \\"
BS_SHOW_IP_CURRENT_SERVER_IN_MENU=false
BS_CHECK_UPDATE_MENU_MINUTES=0
ENV
settings "$config" > "$fixture/defaults-with-overrides-present"
cmp "$fixture/defaults" "$fixture/defaults-with-overrides-present"
(
    source "$merge_config"
    [[ $BS_VERSION_MENU == "$installed_version" ]]
    [[ $BS_PATH_SITES == "$MENU_TEST_ROOT/sites/web" ]]
    [[ $BS_PATH_DEFAULT_SITE == "$BS_PATH_SITES/custom-site" ]]
    [[ $BS_SMTP_FILE_SITES_CONFIG == "$BS_PATH_SITES/.msmtprc" ]]
    [[ $BS_SMTP_PATH_LOGS == "$BS_PATH_DEFAULT_SITE/mail/custom-site/$installed_version" ]]
    [[ $BS_TRANSFORMER_WEB_CACHE_DIRECTORY == "$BS_PATH_SITES/.cache" ]]
    [[ $BS_NGINX_INCLUDE_DIR == 'last dir' ]]
    [[ ${BS_NGINX_CONFIG_TEST_COMMAND[0]} == custom-nginx && ${BS_NGINX_CONFIG_TEST_COMMAND[1]} == -t ]]
    [[ ${BS_PHP_EXTENSIONS[0]} == fpm && ${BS_PHP_EXTENSIONS[-1]} == 'extension with spaces' ]]
    [[ ${BS_NETDATA_DATA_DIRECTORIES[0]} == "$BS_PATH_SITES/netdata" ]]
    [[ ${BS_NETDATA_DATA_DIRECTORIES[1]} == 'literal $BASE' ]]
    [[ ${#BS_EXCLUDED_DIRS_SITES[@]} -eq 0 && -z $BS_REPOSITORY_URL && $BS_REDIS_PORT == 0 ]]
    [[ $BS_PUSH_PATH_PACKAGE == "/opt/$BS_PUSH_SERVICE_NAME/custom" ]]
    [[ $BS_SMTP_SYSTEM_CONFIG == '/tmp/escaped$name with # and \' ]]
    [[ $BS_DB_COLLATION == utf8mb4_0900_ai_ci ]]
    [[ -z ${BASE+x} && -z ${SITE_ROOT+x} ]]
)
printf 'PASS local overrides, dependent defaults, forward references, quoting, arrays and empty values\n'

mkdir -p -- "$MENU_TEST_ROOT/sites/web/env-menu-test-site"
printf '1\n\n0\n' | TERM=xterm timeout 10 bash "$project/vm_menu/menu.sh" > "$fixture/menu.log" 2>&1
grep -Fq "version $installed_version" "$fixture/menu.log"
grep -Fq "$MENU_TEST_ROOT/sites/web/env-menu-test-site" "$fixture/menu.log"
(
    source "$merge_config"
    source "$project/vm_menu/bash_scripts/ansible.sh"
    ansible-playbook() {
        while [[ $1 != --extra-vars ]]; do shift; done
        python3 - "$2" "$MENU_TEST_ROOT/sites/web" <<'PY'
import json
import sys

settings = json.loads(sys.argv[1])
root = sys.argv[2]
assert settings["path_sites"] == root
assert settings["default_full_path_site"] == root + "/custom-site"
assert settings["smtp_file_sites_config"] == root + "/.msmtprc"
assert settings["nginx_config_test_command"] == ["custom-nginx", "-t"]
assert settings["site_php_extensions"][-1] == "extension with spaces"
PY
    }
    run_project_playbook "$fixture/fixture.yaml"
)
printf 'PASS the menu uses the installed version and Ansible receives the merged settings\n'

printf '\357\273\277BS_REDIS_PORT=6380\r\n' > "$BS_MENU_ENV_FILE"
(
    source "$merge_config"
    [[ $BS_REDIS_PORT == 6380 ]]
)
printf 'PASS Windows UTF-8 and CRLF configuration\n'

expect_error() {
    local message=$1
    if timeout 5 bash -c 'source "$1"' bash "$merge_config" > "$fixture/error.log" 2>&1; then
        printf 'Expected configuration error: %s\n' "$message" >&2
        exit 1
    fi
    grep -Fq "$message" "$fixture/error.log"
}

printf '%s\n' 'BS_PATH_SITES="$LATER"' 'LATER="$BS_PATH_SITES"' > "$BS_MENU_ENV_FILE"
expect_error 'circular interpolation'
printf '%s\n' 'BS_PATH_SITES="$MISSING_MENU_TEST_PATH"' > "$BS_MENU_ENV_FILE"
expect_error 'unknown interpolation variable'
printf '%s\n' 'BS_UNKNOWN_MENU_TEST_PATH=/test' > "$BS_MENU_ENV_FILE"
expect_error 'unknown menu setting'
printf '%s\n' 'BS_PHP_EXTENSIONS=fpm' > "$BS_MENU_ENV_FILE"
expect_error 'must be an array'
printf '%s\n' 'BS_PATH_SITES="unterminated' > "$BS_MENU_ENV_FILE"
expect_error 'invalid value'
if TERM=xterm timeout 5 bash "$project/vm_menu/menu.sh" </dev/null > "$fixture/rejected-menu.log" 2>&1; then
    printf 'The menu launched with an invalid configuration\n' >&2
    exit 1
else
    [[ $? -eq 1 ]]
fi
grep -Fq 'invalid value' "$fixture/rejected-menu.log"
printf 'touch "%s/executed"\n' "$fixture" > "$BS_MENU_ENV_FILE"
expect_error 'expected NAME=value'
[[ ! -e $fixture/executed ]]
export MENU_TEST_MARKER="$fixture/executed"
cat > "$BS_MENU_ENV_FILE" <<'ENV'
BS_PATH_SITES="$(touch $MENU_TEST_MARKER)"
BS_EXCLUDED_DIRS_SITES=("[4]=first" '$(touch "$MENU_TEST_MARKER")' "")
ENV
(
    source "$merge_config"
    [[ $BS_PATH_SITES == '$(touch '"$MENU_TEST_MARKER"')' ]]
    [[ ${#BS_EXCLUDED_DIRS_SITES[@]} -eq 3 ]]
    [[ ${BS_EXCLUDED_DIRS_SITES[0]} == '[4]=first' ]]
    [[ ${BS_EXCLUDED_DIRS_SITES[1]} == '$(touch "$MENU_TEST_MARKER")' ]]
    [[ -z ${BS_EXCLUDED_DIRS_SITES[2]} ]]
)
[[ ! -e $MENU_TEST_MARKER ]]
printf 'BS_PATH_SITES=before\0BS_PATH_SITES=after\n' > "$BS_MENU_ENV_FILE"
expect_error 'NUL characters are not supported'
chmod o+w "$BS_MENU_ENV_FILE"
expect_error 'without group or other write access'
mkfifo "$fixture/config-pipe"
BS_MENU_ENV_FILE="$fixture/config-pipe" expect_error 'expected a regular file'
printf 'PASS invalid configuration is rejected and shell text is never executed\n'
