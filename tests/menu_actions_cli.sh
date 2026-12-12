#!/usr/bin/env bash
set -euo pipefail

if (( EUID != 0 )); then
    printf 'Run this test as root, like the menu commands.\n' >&2
    exit 1
fi

project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT
umask 077

cp -a "$project/vm_menu" "$fixture/vm_menu"
chmod +x "$fixture/vm_menu/helpers/perl/translate.pl"
scripts="$fixture/vm_menu/bash_scripts"
sed -i 's/^BS_VERSION_MENU=.*/BS_VERSION_MENU="13.0.0"/' "$scripts/config.sh"
export BS_MENU_ENV_FILE="$fixture/.env.menu" CLI_TEST_TRACE="$fixture/trace"
export CLI_TEST_PLAYBOOKS="$fixture/playbooks"
export PATH="$fixture/bin:$PATH"
mkdir -p "$fixture/bin" "$fixture/php" "$fixture/web/bx-site" "$fixture/web/full.example.com/bitrix" \
    "$fixture/web/empty.example.com" "$fixture/web/site with spaces" "$fixture/web/tmp"
ln -s "$fixture/web/full.example.com/bitrix" "$fixture/web/bx-site/bitrix"
touch "$fixture/web/full.example.com/bitrix/.settings.php" "$fixture/trace" "$fixture/playbooks"
cat > "$fixture/envvars" <<'ENV'
# Like the distro's Apache envvars, this file permits an unset APACHE_CONFDIR.
export EXISTING="${APACHE_CONFDIR##/etc/apache2-}"
ENV
cp "$fixture/envvars" "$fixture/original-envvars"
printf '# PHP_VERSION=8.4\n' > "$fixture/php/default.conf"
printf '# PHP_VERSION=8.4\n' > "$fixture/php/full.example.com.conf"
mkdir -p "$fixture/web/bx-site/bitrix/modules/main/include"
touch "$fixture/web/bx-site/bitrix/modules/main/include/prolog_before.php"
cat > "$BS_MENU_ENV_FILE" <<ENV
BS_PATH_SITES="$fixture/web"
BS_PATH_APACHE_SITE_PHP="$fixture/php"
BS_SHOW_IP_CURRENT_SERVER_IN_MENU=false
BS_CHECK_UPDATE_MENU_MINUTES=0
BS_VAR_PATH_FILE_BVM="$fixture/envvars"
BS_BITRIX_VM_APACHE_CONFIG="$fixture/emulation.conf"
BS_APACHE_CONFIG_TEST_COMMAND=(true)
BS_BITRIX_VM_TOGGLE_LOCK="$fixture/emulation.lock"
BS_DELETE_SITE_LOCK="$fixture/delete.lock"
BS_NETDATA_MENU_LOCK="$fixture/netdata.lock"
BS_TRANSFORMER_MENU_LOCK="$fixture/transformer.lock"
ENV

cat > "$fixture/bin/ansible-playbook" <<'PY'
#!/usr/bin/env python3
import json
import os
import sys
from pathlib import Path

settings = {}
for index, arg in enumerate(sys.argv[:-1]):
    if arg in ("-e", "--extra-vars"):
        value = sys.argv[index + 1]
        if value.startswith("{"):
            settings.update(json.loads(value))
        else:
            key, value = value.split("=", 1)
            settings[key] = value
if settings.get("netdata_action") == "INSTALL":
    assert Path(settings["netdata_auth_source"]).read_text() == "testlogin:testhash\n"
with open(os.environ["CLI_TEST_PLAYBOOKS"], "a") as out:
    print(json.dumps([Path(sys.argv[1]).name, settings]), file=out)
sys.exit(int(os.environ.get("CLI_TEST_PLAYBOOK_STATUS", "0")))
PY
cat > "$fixture/bin/record" <<'SH'
#!/bin/bash
printf '%s|%s\n' "${0##*/}" "$*" >> "$CLI_TEST_TRACE"
if [[ ${0##*/} == apt && ${1:-} == update ]]; then
    [[ ${DEBIAN_FRONTEND:-} == noninteractive ]] || exit 1
    exit "${CLI_TEST_APT_STATUS:-0}"
fi
SH
for command in apt reboot poweroff systemctl; do ln -s record "$fixture/bin/$command"; done
cat > "$fixture/bin/curl" <<'SH'
#!/bin/bash
set -eu
[[ ${!#} == https://raw.githubusercontent.com/EduardRe/DebianLikeBitrixVM/13.x/update_menu.sh ]]
while [[ $1 != --output ]]; do shift; done
printf 'printf "update_menu|%%s\\n" "$1" >> "$CLI_TEST_TRACE"\n' > "$2"
SH
cat > "$fixture/bin/runuser" <<'SH'
#!/bin/bash
if [[ ${!#} == /bitrix/modules/main/include/prolog_before.php ]]; then
    cat >/dev/null
    printf '%s' "${CLI_TEST_EDITION-1С-Битрикс24: Энтерпрайз}"
    exit 0
fi
[[ $* == *' -- php -- '*'/bitrix' && -f ${!#}/.settings.php ]] || exit 1
cat >/dev/null
printf 'cli_test_db\ncli_test_user\n'
SH
printf '#!/bin/bash\nexit 1\n' > "$fixture/bin/dpkg-query"
printf '#!/bin/bash\nexit 0\n' > "$fixture/bin/ansible-doc"
printf '#!/bin/bash\nprintf "testlogin\\\\n"\n' > "$fixture/bin/pwgen"
printf '#!/bin/bash\nread -r password\nprintf "testlogin:testhash\\\\n"\n' > "$fixture/bin/htpasswd"
chmod +x "$fixture/bin/"[a-z]*

run() {
    local action=$1
    shift
    bash "$scripts/actions/$action.sh" "$@" </dev/null
}

for script in "$scripts"/actions/*.sh; do
    help=$(bash "$script" --help)
    if [[ $help != Usage:* ]]; then
        printf 'FAIL %s --help did not print Usage\n' "${script##*/}" >&2
        printf '%s\n' "$help" >&2
        exit 1
    fi
done
cli_help=$(bash "$scripts/cli.sh" --help)
[[ $cli_help == Usage:* && $cli_help == *create_site* && $cli_help == *list_sites* ]]
[[ $(bash "$scripts/cli.sh" -h) == "$cli_help" ]]
[[ $(bash "$scripts/cli.sh") == "$cli_help" ]]
if bash "$scripts/cli.sh" nosuch >"$fixture/cli-unknown.out" 2>"$fixture/cli-unknown.log"; then
    printf 'FAIL expected unknown CLI action to fail\n' >&2
    exit 1
fi
grep -Fq 'unknown action' "$fixture/cli-unknown.log"
grep -Fq create_site "$fixture/cli-unknown.log"
[[ $(bash "$scripts/cli.sh" --version) == 13.0.0 ]]
[[ $(bash "$scripts/cli.sh" -v) == 13.0.0 ]]
[[ $(bash "$scripts/cli.sh" create_site --version) == 13.0.0 ]]
printf 'PASS CLI help lists commands, prints the version and rejects unknown actions\n'
run list_sites > "$fixture/sites"
if ! grep -Fq 'site with spaces' "$fixture/sites"; then
    printf 'FAIL site list omitted a directory with spaces\n' >&2
    cat "$fixture/sites" >&2
    exit 1
fi
if grep -Fq "$fixture/web/tmp" "$fixture/sites"; then
    printf 'FAIL excluded tmp directory was listed\n' >&2
    cat "$fixture/sites" >&2
    exit 1
fi
run get_lets_encrypt_certificate --domain example.com
run get_lets_encrypt_certificate --domain full.example.com --path_site "$fixture/web/site with spaces" \
    --is_www Y --email admin@other.example.com --is_redirect_to_https N
run enable_or_disable_redirect_http_to_https --action disable
run enable_or_disable_redirect_http_to_https --site full.example.com --action enable
run change_php_version --php_version 8.4
run change_php_version --site full.example.com --php_version 8.2
run settings_smtp_sites --email_from noreply@example.com --host smtp.example.com --password 'test SMTP password'
run settings_smtp_sites --site full.example.com --email_from other@example.com --host relay.example.com \
    --port 587 --is_auth Y --login smtp-user --password 'password with spaces; "$value"' \
    --authentication_method plain --enable_tls N

for extension in sphinx netdata; do
    run "install_or_delete_$extension" --action install
    run "install_or_delete_$extension" --action delete --yes
done
run install_or_delete_file_conversion_server --action install --domain example.com
run install_or_delete_file_conversion_server --action install --domain full.example.com \
    --full_path_site "$fixture/web/full.example.com"
run install_or_delete_file_conversion_server --action delete --yes
run delete_site --site full.example.com --yes
run delete_site --site bx-site --yes
run emulate_bitrix_vm --action enable
run emulate_bitrix_vm --action enable
grep -Fx "PassEnv BITRIX_VA_VER" "$fixture/emulation.conf"
run emulate_bitrix_vm --action disable
run emulate_bitrix_vm --action disable
[[ ! -e $fixture/emulation.conf ]]
cmp "$fixture/original-envvars" "$fixture/envvars"
run update_server
run update_menu
run reboot_server --yes
run power_off_server --yes

python3 - "$fixture" <<'PY'
import json
import sys
from pathlib import Path

fixture = Path(sys.argv[1])
web = fixture / "web"
calls = [json.loads(line) for line in (fixture / "playbooks").read_text().splitlines()]
expected = [
    ("get_lets_encrypt_certificate.yaml", dict(domain="example.com", path_site=str(web / "bx-site"),
                                             is_www="N", email="admin@example.com", redirect_to_https="Y")),
    ("get_lets_encrypt_certificate.yaml", dict(domain="full.example.com", path_site=str(web / "site with spaces"),
                                             is_www="Y", email="admin@other.example.com", redirect_to_https="N")),
    ("enable_or_disable_redirect_http_to_https.yaml", dict(domain="bx-site", https_redirect_action="disable")),
    ("enable_or_disable_redirect_http_to_https.yaml", dict(domain="full.example.com", https_redirect_action="enable")),
    ("change_site_php.yaml", dict(domain="default", site_php_version="8.4")),
    ("change_site_php.yaml", dict(domain="full.example.com", site_php_version="8.2")),
    ("settings_smtp_sites.yaml", dict(account_name="default", email_from="noreply@example.com", smtp_host="smtp.example.com",
                                    smtp_port="465", is_auth="Y", login="noreply@example.com", password="test SMTP password",
                                    authentication_method="auto", enable_TLS="Y")),
    ("settings_smtp_sites.yaml", dict(account_name="full.example.com", email_from="other@example.com",
                                    smtp_host="relay.example.com", smtp_port="587", is_auth="Y", login="smtp-user",
                                    password='password with spaces; "$value"', authentication_method="plain", enable_TLS="N")),
    ("install_or_delete_sphinx.yaml", dict(sphinx_action="INSTALL")),
    ("install_or_delete_sphinx.yaml", dict(sphinx_action="DELETE")),
    ("install_or_delete_netdata.yaml", dict(netdata_action="INSTALL")),
    ("install_or_delete_netdata.yaml", dict(netdata_action="DELETE")),
    ("install_or_delete_file_conversion_server.yaml", dict(file_conversion_server_action="INSTALL",
                                                          full_path_site=str(web / "bx-site"), domain="example.com")),
    ("install_or_delete_file_conversion_server.yaml", dict(file_conversion_server_action="INSTALL",
                                                          full_path_site=str(web / "full.example.com"), domain="full.example.com")),
    ("install_or_delete_file_conversion_server.yaml", dict(file_conversion_server_action="DELETE")),
    ("delete_site.yaml", dict(site="full.example.com", type="full", db_name="cli_test_db", db_user="cli_test_user")),
    ("delete_site.yaml", dict(site="default", type="link", db_name="", db_user="")),
]
assert len(calls) == len(expected), calls
for (playbook, settings), (expected_playbook, fields) in zip(calls, expected):
    assert playbook == expected_playbook, playbook
    actual = {key: settings.get(key) for key in fields}
    assert actual == fields, (playbook, list(key for key in fields if actual[key] != fields[key]))
PY
cat > "$fixture/expected-trace" <<'TRACE'
systemctl|restart apache2
systemctl|restart apache2
apt|update -y
apt|upgrade -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold
update_menu|13.x
reboot|
poweroff|
TRACE
cmp "$fixture/expected-trace" "$CLI_TEST_TRACE"
printf 'PASS CLI actions use the menu operations and pass the documented options\n'

cp "$CLI_TEST_TRACE" "$fixture/before-trace"
cp "$CLI_TEST_PLAYBOOKS" "$fixture/before-playbooks"
expect_error() {
    local message=$1
    shift
    if run "$@" > "$fixture/error.log" 2>&1; then
        printf 'FAIL expected %s\n' "$message" >&2
        exit 1
    fi
    grep -Fq -- "$message" "$fixture/error.log"
}
for action in reboot_server power_off_server; do
    expect_error 'pass --yes' "$action"
done
for extension in sphinx netdata file_conversion_server; do
    expect_error 'pass --yes' "install_or_delete_$extension" --action delete
done
expect_error 'pass --yes' delete_site --site full.example.com
expect_error '--site is required' delete_site --yes
expect_error 'does not exist' delete_site --site ../full.example.com --yes
expect_error 'does not exist' delete_site --site tmp --yes
expect_error 'Could not read the database settings' delete_site --site empty.example.com --yes
expect_error 'choose an existing site' enable_or_disable_redirect_http_to_https --site ../ --action enable
expect_error 'valid --php_version' change_php_version --php_version invalid
expect_error '--port must be between' settings_smtp_sites --email_from noreply@example.com --host smtp.example.com --port 70000
expect_error '--password is required' settings_smtp_sites --email_from noreply@example.com --host smtp.example.com
expect_error 'unknown option' list_sites --site bx-site
expect_error 'Bitrix core not found' install_or_delete_file_conversion_server \
    --action install --domain empty.example.com --full_path_site "$fixture/web/empty.example.com"
CLI_TEST_EDITION='1С-Битрикс24: Корпоративный портал 50' expect_error 'requires Bitrix24 Enterprise' \
    install_or_delete_file_conversion_server --action install --domain example.com
CLI_TEST_EDITION='' expect_error 'Could not determine the Bitrix24 edition' \
    install_or_delete_file_conversion_server --action install --domain example.com
cmp "$fixture/before-trace" "$CLI_TEST_TRACE"
cmp "$fixture/before-playbooks" "$CLI_TEST_PLAYBOOKS"
printf 'PASS invalid and unconfirmed commands cause no changes\n'

status=0
CLI_TEST_APT_STATUS=7 run update_server || status=$?
[[ $status == 7 && $(tail -n 1 "$CLI_TEST_TRACE") == 'apt|update -y' ]]
printf 'PASS a failed package index update prevents upgrade\n'

status=0
CLI_TEST_PLAYBOOK_STATUS=42 run change_php_version --php_version 8.4 || status=$?
[[ $status == 42 ]]
printf 'PASS a failed PHP playbook returns a nonzero status\n'

: > "$CLI_TEST_TRACE"
: > "$CLI_TEST_PLAYBOOKS"
printf '3\nexample.com\n\n\n\n\nY\n\n4\n\ninvalid\nY\n\n4\n\nN\nR\nY\nP\nN\n0\n' |
    TERM=xterm timeout 30 bash "$fixture/vm_menu/menu.sh" > "$fixture/menu.log" 2>&1 || {
        printf 'FAIL menu confirmations\n' >&2
        cat "$fixture/menu.log" >&2
        exit 1
    }
if ! grep -Fq 'Please enter Y or N.' "$fixture/menu.log"; then
    printf 'FAIL menu did not ask to enter Y or N\n' >&2
    cat "$fixture/menu.log" >&2
    exit 1
fi
[[ $(cat "$CLI_TEST_TRACE") == 'reboot|' ]]
python3 - "$CLI_TEST_PLAYBOOKS" <<'PY'
import json
import sys
from pathlib import Path

certificate, play = Path(sys.argv[1]).read_text().splitlines()
name, options = json.loads(certificate)
assert name == "get_lets_encrypt_certificate.yaml"
assert options["is_www"] == "N" and options["redirect_to_https"] == "Y"
name, options = json.loads(play)
assert name == "enable_or_disable_redirect_http_to_https.yaml"
assert options["domain"] == "bx-site" and options["https_redirect_action"] == "enable"
PY
printf 'PASS menu confirmations invoke the same actions and honor cancellation\n'

: > "$CLI_TEST_TRACE"
: > "$CLI_TEST_PLAYBOOKS"
printf '7\n0\n2\n0\n9\n0\n0\n' |
    TERM=xterm timeout 30 bash "$fixture/vm_menu/menu.sh" > "$fixture/menu-cancel.log" 2>&1 || {
        printf 'FAIL menu prompt 0 cancel\n' >&2
        cat "$fixture/menu-cancel.log" >&2
        exit 1
    }
cancelled=$(grep -c 'Cancelled.' "$fixture/menu-cancel.log")
(( cancelled == 3 ))
[[ ! -s $CLI_TEST_TRACE && ! -s $CLI_TEST_PLAYBOOKS ]]
printf 'PASS entering 0 at a prompt cancels and returns to the menu\n'
