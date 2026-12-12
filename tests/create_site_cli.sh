#!/usr/bin/env bash
set -euo pipefail

if (( EUID != 0 )); then
    printf 'Run this test as root, like the site creation command.\n' >&2
    exit 1
fi

project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
create_site="$project/vm_menu/bash_scripts/actions/create_site.sh"
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT

export BS_MENU_ENV_FILE="$fixture/.env.menu" CLI_TEST_ARGS="$fixture/args.json"
export PATH="$fixture/bin:$PATH"
mkdir -p "$fixture/bin" "$fixture/web/source site/bitrix" "$fixture/web/existing.example.com"
touch "$fixture/web/source site/bitrix/.settings.php"
(
    umask 077
    printf 'BS_PATH_SITES="%s/web"\nBS_DELETE_SITE_LOCK="%s/create.lock"\n' "$fixture" "$fixture" > "$BS_MENU_ENV_FILE"
)

cat > "$fixture/bin/mysql" <<'SH'
#!/bin/bash
if [[ ${CLI_TEST_DB_STATUS:-0} != 0 ]]; then
    exit "$CLI_TEST_DB_STATUS"
fi
printf '%s\n' "${CLI_TEST_DB_EXISTS:-0}"
SH
cat > "$fixture/bin/ansible-playbook" <<'SH'
#!/bin/bash
[[ $1 == */create_site.yaml ]] || exit 1
printf '%s\n' "${!#}" > "$CLI_TEST_ARGS"
exit "${CLI_TEST_PLAYBOOK_STATUS:-0}"
SH
chmod +x "$fixture/bin/"*

password='example with spaces; "$value"'
full=(--domain example.com --mode full --db_name db_example --db_user usr_example --db_password "$password")
bash "$create_site" "${full[@]}" </dev/null
cp "$CLI_TEST_ARGS" "$fixture/minimal-full.json"
bash "$create_site" "${full[@]}" --php_version 8.2 \
    --is_ssl Y --is_ssl_www Y --ssl_email admin@other.example.com --is_redirect_to_https N </dev/null
cp "$CLI_TEST_ARGS" "$fixture/maximum-full.json"
bash "$create_site" --domain linked.example.com --mode link \
    --path_site_from_links "$fixture/web/source site" </dev/null
cp "$CLI_TEST_ARGS" "$fixture/minimal-link.json"
bash "$create_site" --domain linked.example.com --mode link \
    --path_site_from_links "$fixture/web/source site" --php_version 8.2 \
    --is_ssl Y --is_ssl_www Y --ssl_email admin@other.example.com --is_redirect_to_https N </dev/null
python3 - "$fixture" "$password" <<'PY'
import json
import sys
from pathlib import Path

fixture = Path(sys.argv[1])
minimal = json.loads((fixture / "minimal-full.json").read_text())
maximum = json.loads((fixture / "maximum-full.json").read_text())
linked = json.loads((fixture / "minimal-link.json").read_text())
linked_maximum = json.loads((fixture / "args.json").read_text())
assert minimal["domain"] == "example.com" and minimal["mode"] == "full"
assert minimal["db_name"] == "db_example" and minimal["db_user"] == "usr_example"
assert minimal["db_password"] == maximum["db_password"] == sys.argv[2]
assert linked["mode"] == linked_maximum["mode"] == "link"
assert linked["path_site_from_links"] == linked_maximum["path_site_from_links"] == str(fixture / "web/source site")
for settings, domain in ((minimal, "example.com"), (linked, "linked.example.com")):
    assert settings["site_php_version"] == "8.4"
    assert settings["ssl_lets_encrypt"] == settings["ssl_lets_encrypt_www"] == "N"
    assert settings["redirect_to_https"] == "Y"
    assert settings["ssl_lets_encrypt_email"] == f"admin@{domain}"
for settings in (maximum, linked_maximum):
    assert settings["site_php_version"] == "8.2"
    assert settings["ssl_lets_encrypt"] == settings["ssl_lets_encrypt_www"] == "Y"
    assert settings["redirect_to_https"] == "N"
    assert settings["ssl_lets_encrypt_email"] == "admin@other.example.com"
PY
printf 'PASS minimum and maximum options for full and linked sites\n'

expect_error() {
    local message=$1
    shift
    rm -f -- "$CLI_TEST_ARGS"
    if bash "$create_site" "$@" </dev/null > "$fixture/error.log" 2>&1; then
        printf 'FAIL expected site creation to fail: %s\n' "$message" >&2
        exit 1
    fi
    grep -Fq -- "$message" "$fixture/error.log"
    [[ ! -e $CLI_TEST_ARGS ]]
}

expect_error 'unknown option' --unknown
expect_error 'requires a value' --domain
expect_error 'required in full mode' --domain example.com --mode full
expect_error 'must point to a site' --domain example.com --mode link
expect_error 'already exists' "${full[@]}" --domain existing.example.com
CLI_TEST_DB_EXISTS=1 expect_error 'already exists' "${full[@]}"
CLI_TEST_DB_STATUS=1 expect_error 'Could not check the database name and user' "${full[@]}"
printf 'PASS invalid options and conflicts are rejected before Ansible\n'

status=0
CLI_TEST_PLAYBOOK_STATUS=42 bash "$create_site" "${full[@]}" </dev/null || status=$?
[[ $status == 42 ]]
printf 'PASS a failed playbook returns a nonzero status without prompting\n'
