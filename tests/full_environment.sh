#!/usr/bin/env bash
set -euo pipefail

# Run after installing the environment in a disposable test VM.
. /etc/os-release
[[ $EUID -eq 0 ]]
case "$ID:${VERSION_ID:-}:${VERSION_CODENAME:-}" in
    debian:13:trixie|ubuntu:26.04:resolute) ;;
    *) exit 1 ;;
esac
[[ $(readlink /root/menu.sh) == /root/vm_menu/menu.sh && -x /root/menu.sh ]]
[[ -x /root/vm_menu/helpers/perl/translate.pl ]]
source /root/vm_menu/bash_scripts/merge_config.sh
for service in "$BS_SERVICE_NGINX_NAME" "$BS_SERVICE_APACHE_NAME" "$BS_SERVICE_MARIADB_NAME" \
    "$BS_SERVICE_REDIS_NAME" "php$BS_DEFAULT_PHP_VERSION-fpm" "$BS_SERVICE_CRON_NAME" "$BS_PUSH_SERVICE_NAME"@{pub,sub}; do
    systemctl is-active --quiet "$service"
    systemctl is-enabled --quiet "$service"
done
"${BS_APACHE_CONFIG_TEST_COMMAND[@]}"
"${BS_NGINX_CONFIG_TEST_COMMAND[@]}"
[[ $(redis-cli --raw -h "$BS_LOCAL_SERVICE_HOST" -p "$BS_REDIS_PORT" ping) == PONG ]]
for port in "$BS_REDIS_PORT" "$BS_PUSH_SUBSCRIBE_PORT" "$BS_APACHE_BACKEND_PORT" "$BS_PUSH_LOCAL_FRONTEND_PORT" "$BS_PUSH_PUBLISH_PORT"; do
    listener=$(ss -ltnH "sport = :$port" | awk '{print $4}')
    [[ $listener == "$BS_LOCAL_SERVICE_HOST:$port" ]]
done
echo 'PASS enabled services and configuration'

site_user=$(getent passwd "$BS_USER_SERVER_SITES")
[[ $site_user == *:${BS_SITE_USER_HOME}:${BS_SITE_USER_SHELL} ]]
[[ $(passwd -S "$BS_USER_SERVER_SITES" | awk '{print $2}') == P ]]
[[ -s $BS_INSTALL_SITE_USER_PASSWORD_FILE ]]
[[ $(stat -c %a "$BS_INSTALL_SITE_USER_PASSWORD_FILE") == "$((10#$BS_PRIVATE_FILE_MODE))" ]]
[[ -d /home/$BS_USER_SERVER_SITES/.ssh && -f /home/$BS_USER_SERVER_SITES/.ssh/id_rsa ]]
[[ -f /home/$BS_USER_SERVER_SITES/.ssh/authorized_keys ]]
[[ $(readlink -f "$BS_PATH_SITES/.ssh") == /home/$BS_USER_SERVER_SITES/.ssh ]]
[[ $(stat -c %U:%G /home/$BS_USER_SERVER_SITES/.ssh) == "$BS_USER_SERVER_SITES:$BS_GROUP_USER_SERVER_SITES" ]]
[[ $(runuser -l "$BS_USER_SERVER_SITES" -c 'pwd') == "$BS_SITE_USER_HOME" ]]
python3 - "$BS_INSTALL_SITE_USER_PASSWORD_FILE" "$BS_USER_SERVER_SITES" <<'PY'
import sys
from passlib.hash import sha512_crypt

password = open(sys.argv[1], encoding='utf-8').read().splitlines()[0]
hashed = ''
with open('/etc/shadow', encoding='utf-8') as shadow:
    for line in shadow:
        name, value, *_ = line.split(':')
        if name == sys.argv[2]:
            hashed = value
            break
assert hashed and sha512_crypt.verify(password, hashed)
PY
echo 'PASS site user is a login account with a usable password, home and SSH keys'

site=$BS_PATH_DEFAULT_SITE
start_page=$(curl -fsS --max-time 10 http://127.0.0.1/)
[[ $start_page == *bitrixsetup.php* && $start_page == *restore.php* ]]
for item in bitrixsetup.php restore.php; do
    [[ -s "$site/$item" ]]
    "php$BS_DEFAULT_PHP_VERSION" -l "$site/$item" >/dev/null
done

fixture=$(mktemp -d -- "$site/environment-smoke.XXXXXXXX")
trap 'rm -rf -- "$fixture"' EXIT INT TERM HUP
chmod 0755 "$fixture"
cat > "$fixture/.htaccess" <<'APACHE'
RewriteEngine On
RewriteRule ^pretty$ probe.php [L]
APACHE
cat > "$fixture/probe.php" <<'PHP'
<?php
$settings = require dirname(__DIR__) . '/bitrix/.settings.php';
$db = $settings['connections']['value']['default'];
$conn = new mysqli($db['host'], $db['login'], $db['password'], $db['database']);
$row = $conn->query('SELECT DATABASE(), @@character_set_server')->fetch_row();
echo PHP_MAJOR_VERSION, '.', PHP_MINOR_VERSION, '|', PHP_SAPI, '|',
    $row[0], '|', $row[1], '|', ini_get('sendmail_path'), '|', isset($_SERVER['HTTPS']) ? $_SERVER['HTTPS'] : 'off';
PHP
printf '<?php echo PHP_MAJOR_VERSION, ".", PHP_MINOR_VERSION;\n' > "$fixture/cli.php"
printf '%01024d\n' 1 > "$fixture/brotli.txt"
chmod 0644 "$fixture"/{.htaccess,probe.php,cli.php,brotli.txt}

uri="/${fixture##*/}"
expected="$BS_DEFAULT_PHP_VERSION|fpm-fcgi|$BS_DEFAULT_DB_NAME|$BS_DB_CHARACTER_SET_SERVER|$BS_SMTP_PATH_WRAPP_SCRIPT_SH $BS_DEFAULT_SITE_DOMAIN"
[[ $(curl -fsS --max-time 10 "http://127.0.0.1$uri/pretty") == "$expected|off" ]]
[[ $(curl -fksS --max-time 10 "https://127.0.0.1$uri/pretty") == "$expected|on" ]]
headers=$(curl -fsSI --max-time 10 -H 'Accept-Encoding: br' "http://127.0.0.1$uri/brotli.txt")
[[ ${headers,,} == *'content-encoding: br'* ]]
[[ $(stat -c %a "$site/bitrix/.settings.php") == "$((10#$BS_PRIVATE_FILE_MODE))" ]]
[[ $(stat -c %U:%G "$BS_SMTP_PATH_WRAPP_SCRIPT_SH") == "$BS_SMTP_FILE_USER_CONFIG:$BS_SMTP_FILE_GROUP_USER_CONFIG" ]]
site_php_config="$BS_PATH_APACHE_SITE_PHP/$BS_DEFAULT_SITE_DOMAIN.conf"
[[ $(runuser -u "$BS_USER_SERVER_SITES" -- "$BS_SITE_PHP_COMMAND" "$site_php_config" "$fixture/cli.php") == "$BS_DEFAULT_PHP_VERSION" ]]
cron_entries=$(crontab -l -u "$BS_USER_SERVER_SITES")
[[ $cron_entries == *"$site_php_config $site$BS_BX_CRON_AGENTS_PATH_FILE_AFTER_DOCUMENT_ROOT"* ]]
install -d -m 0755 -- "$fixture/bitrix/themes/.default"
printf 'ok-dotdefault' > "$fixture/bitrix/themes/.default/nginx-dotdefault-test.css"
chmod 0644 "$fixture/bitrix/themes/.default/nginx-dotdefault-test.css"
[[ $(curl -fsS --max-time 10 "http://127.0.0.1$uri/bitrix/themes/.default/nginx-dotdefault-test.css?time=5555") == ok-dotdefault ]]
echo 'PASS first site, HTTP/HTTPS, .htaccess, database, Brotli, SMTP wrapper and cron PHP'

node - "$BS_PUSH_PATH_PACKAGE" "$BS_PUSH_PATH_CONFIG" "$BS_LOCAL_SERVICE_HOST" \
    "$BS_PUSH_LOCAL_FRONTEND_PORT" "$BS_PUSH_PUBLISH_ROUTE" "$BS_PUSH_WEBSOCKET_ROUTE" <<'JS'
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const [packagePath, configPath, host, port, publishRoute, websocketRoute] = process.argv.slice(2);
const WebSocket = require(packagePath + '/package/node_modules/ws');
const { security } = require(configPath + '/sub.json');

const channel = crypto.randomBytes(16).toString('hex');
const signature = crypto.createHmac(security.algo, security.key).update(channel).digest('hex');
const message = 'push-test-' + channel;
const url = 'ws://127.0.0.1' + websocketRoute + '?CHANNEL_ID=' + channel + '.' + signature;
const socket = new WebSocket(url, { handshakeTimeout: 5000 });

const received = new Promise((resolve, reject) => {
    socket.on('message', buffer => {
        if (buffer.toString().includes(message)) {
            resolve();
        }
    });
    socket.once('error', reject);
    socket.once('close', () => reject(new Error('Push disconnected before delivering the message')));
});
const published = new Promise((resolve, reject) => {
    socket.once('error', reject);
    socket.once('open', async () => {
        try {
            const response = await fetch('http://' + host + ':' + port + publishRoute + '?CHANNEL_ID=' + channel, {
                method: 'POST',
                body: message,
                signal: AbortSignal.timeout(5000)
            });
            assert.equal(response.status, 200, 'Bitrix Push rejected the publication');
            await response.text();
            resolve();
        } catch (error) {
            reject(error);
        }
    });
});
const timer = setTimeout(() => socket.terminate(), 10000);
Promise.all([received, published]).catch(error => {
    console.error(error.message);
    process.exitCode = 1;
}).finally(() => {
    clearTimeout(timer);
    socket.close();
});
JS
echo 'PASS Bitrix Push message delivered through Redis and the Nginx WebSocket proxy'
