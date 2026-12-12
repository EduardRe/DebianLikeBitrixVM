#!/usr/bin/env bash
set -euo pipefail
umask 022

# Use only packages and services already available on the test VM.

fail() {
  printf '%s\n' "$*" >&2
  exit 1
}

[[ $EUID -eq 0 ]] || fail "Run this test as root on the Debian 13 test VM."
source /etc/os-release
[[ $ID == debian && ${VERSION_ID:-} == 13 && ${VERSION_CODENAME:-} == trixie ]] ||
  fail "This test requires Debian 13 (trixie)."
if [[ -e /root/vm_menu || -L /root/vm_menu ]]; then
  printf 'WARNING: skip debian13_php_fpm.sh because the environment is already installed\n' >&2
  exit 0
fi

project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
htaccess="$project/vm_menu/ansible/playbooks/roles/create_site/files/site_files/.htaccess"
[[ -r "$htaccess" ]] || fail "Cannot read the project .htaccess file."

packages=(
  apache2-bin nginx mariadb-server curl openssl
  php8.4-{fpm,cli,mysql,curl,gd,mbstring,xml,zip}
  php5.6-{fpm,cli,mysql,curl,gd,mbstring,xml,zip}
)

for package in "${packages[@]}"; do
  if [[ $(dpkg-query -W -f='${db:Status-Status}' "$package" 2>/dev/null) != installed ]]; then
    printf 'Missing package: %s\n' "$package" >&2
    exit 77
  fi
done
for service in mariadb php5.6-fpm php8.4-fpm; do
  if ! systemctl is-active --quiet "$service"; then
    printf 'Inactive service: %s\n' "$service" >&2
    exit 77
  fi
done

cleanup() {
  local status=$?
  trap - EXIT
  if [[ -n "$nginx_pid" ]]; then
    kill "$nginx_pid" 2>/dev/null || :
    wait "$nginx_pid" 2>/dev/null || :
  fi
  if [[ -n "$apache_pid" ]]; then
    kill "$apache_pid" 2>/dev/null || :
    wait "$apache_pid" 2>/dev/null || :
  fi
  if [[ -n "$database" ]]; then
    if ! mariadb <<SQL
DROP DATABASE IF EXISTS \`$database\`;
DROP USER IF EXISTS '$database'@'localhost';
SQL
    then
      printf 'Could not remove test database or user %s.\n' "$database" >&2
      status=1
    fi
  fi
  if (( status != 0 )); then
    for log in apache-error.log nginx-error.log; do
      if [[ -s "$work/$log" ]]; then
        tail -n 15 "$work/$log" >&2
      fi
    done
  fi
  rm -rf -- "$work"
  exit "$status"
}

work=$(mktemp -d /var/tmp/php-fpm-test.XXXXXXXX)
chmod 0755 "$work"
database=
apache_pid=
nginx_pid=
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

for version in 5.6 8.4; do
  [[ -S "/run/php/php$version-fpm.sock" ]] || fail "Missing PHP $version FPM socket."
  [[ "$(/usr/bin/php"$version" -r 'echo PHP_MAJOR_VERSION, ".", PHP_MINOR_VERSION;')" == "$version" ]] ||
    fail "Wrong CLI version for PHP $version."
done

database="php_test_$(openssl rand -hex 8)"
password=$(openssl rand -hex 24)
mariadb <<SQL
CREATE DATABASE \`$database\`;
CREATE TABLE \`$database\`.probe (result VARCHAR(10));
INSERT INTO \`$database\`.probe VALUES ('db-ok');
CREATE USER '$database'@'localhost' IDENTIFIED BY '$password';
GRANT SELECT ON \`$database\`.* TO '$database'@'localhost';
SQL

mkdir -p "$work/sites/php56" "$work/sites/php84"
install -m 0640 -g www-data /dev/null "$work/db.php"
cat > "$work/db.php" <<PHP
<?php
return array('$database', '$password');
PHP
unset password
cat > "$work/sites/php56/probe.php" <<'PHP'
<?php
list($database, $password) = require dirname(dirname(__DIR__)) . '/db.php';
$db = new mysqli('localhost', $database, $password, $database);
$result = $db->query('SELECT result FROM probe');
$row = $result->fetch_row();
echo PHP_MAJOR_VERSION, '.', PHP_MINOR_VERSION, ' ', $row[0], "\n";
PHP
cp "$work/sites/php56/probe.php" "$work/sites/php84/probe.php"
for site in php56 php84; do
  install -m 0644 "$htaccess" "$work/sites/$site/.htaccess"
  mkdir -- "$work/sites/$site/bitrix"
  cat > "$work/sites/$site/bitrix/urlrewrite.php" <<'PHP'
<?php
require dirname(__DIR__) . '/probe.php';
PHP
done

cat > "$work/apache.conf" <<APACHE
ServerRoot "$work"
PidFile "$work/apache.pid"
Listen 127.0.0.1:18090
ServerName localhost
LoadModule mpm_event_module /usr/lib/apache2/modules/mod_mpm_event.so
LoadModule authz_core_module /usr/lib/apache2/modules/mod_authz_core.so
LoadModule proxy_module /usr/lib/apache2/modules/mod_proxy.so
LoadModule proxy_fcgi_module /usr/lib/apache2/modules/mod_proxy_fcgi.so
LoadModule rewrite_module /usr/lib/apache2/modules/mod_rewrite.so
User www-data
Group www-data
ErrorLog "$work/apache-error.log"
APACHE
for version in 5.6 8.4; do
  site="php${version/./}"
  cat >> "$work/apache.conf" <<APACHE
<VirtualHost 127.0.0.1:18090>
    ServerName $site.test
    DocumentRoot "$work/sites/$site"
    <Directory "$work/sites/$site">
        Require all granted
        AllowOverride All
        Options -Indexes
    </Directory>
    <FilesMatch "\\.php$">
        SetHandler "proxy:unix:/run/php/php$version-fpm.sock|fcgi://localhost/"
    </FilesMatch>
</VirtualHost>
APACHE
done

cat > "$work/nginx.conf" <<NGINX
worker_processes 1;
pid "$work/nginx.pid";
error_log "$work/nginx-error.log";
events {}
http {
    access_log off;
    server {
        listen 127.0.0.1:18080;
        location / {
            proxy_set_header Host \$host;
            proxy_pass http://127.0.0.1:18090;
        }
    }
}
NGINX

apache2 -t -f "$work/apache.conf"
nginx -t -c "$work/nginx.conf" -p "$work"
apache2 -DFOREGROUND -f "$work/apache.conf" &
apache_pid=$!
nginx -c "$work/nginx.conf" -p "$work" -g 'daemon off;' &
nginx_pid=$!

for version in 5.6 8.4; do
  site="php${version/./}"
  response=
  for attempt in {1..10}; do
    kill -0 "$apache_pid" "$nginx_pid" || fail "A test server could not start."
    if response=$(curl --noproxy '*' --fail --silent --max-time 3 -H "Host: $site.test" \
      http://127.0.0.1:18080/probe.php); then
      break
    fi
    sleep 1
  done
  [[ "$response" == "$version db-ok" ]] || fail "Unexpected response from $site.test."
  rewritten=$(curl --noproxy '*' --fail --silent --show-error --max-time 3 -H "Host: $site.test" \
    http://127.0.0.1:18080/php-rewrite-probe)
  [[ "$rewritten" == "$version db-ok" ]] || fail "The .htaccess route failed for $site.test."
  printf 'PASS %s.test: PHP %s, MariaDB and .htaccess rewrite\n' "$site" "$version"
done

dpkg-query -W -f='${binary:Package}\t${Version}\n' nginx apache2-bin mariadb-server php5.6-fpm php8.4-fpm
