#!/usr/bin/env bash
set -euo pipefail

# Run on the Debian 13 test VM after installing the environment and test sites.
. /etc/os-release
[[ $EUID -eq 0 && $ID:${VERSION_ID:-}:${VERSION_CODENAME:-} == debian:13:trixie ]]
project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source "$project/vm_menu/bash_scripts/merge_config.sh"

check_site() (
    local root=$1 host=$2
    local cache_root="$root/bitrix/html_pages"
    local marker="$cache_root/.enabled"
    [[ -d $root && ! -e $marker && ! -L $marker ]]

    local fixture page cache url headers body
    fixture=$(mktemp -d -- "$root/nginx-compatibility.XXXXXXXX")
    page="/${fixture##*/}"
    cache="$cache_root$page"
    trap 'rm -rf -- "$fixture" "$cache"; rm -f -- "$marker" "$root/bitrix/tmp/nginx-accel.txt"' EXIT INT TERM HUP
    chmod 0755 "$fixture"
    install -d -m 0755 "$fixture/catalog" "$cache/catalog"

    printf 'original-png' > "$fixture/image.png"
    printf 'variant-webp' > "$fixture/image.webp"
    printf 'original-jpg' > "$fixture/alone.jpg"
    printf 'ordinary-css' > "$fixture/style.css"
    printf 'hidden-png' > "$fixture/.private.png"
    printf 'secret' > "$fixture/.env"
    install -d -m 0755 "$fixture/.git"
    printf 'git' > "$fixture/.git/config"
    printf '<?php echo "apache-directory";\n' > "$fixture/catalog/index.php"
    printf '<?php echo "apache-php";\n' > "$fixture/page.php"
    printf '<?php echo $_SERVER["REQUEST_METHOD"], ":", file_get_contents("php://input");\n' > "$fixture/method.php"
    printf 'nginx-directory' > "$cache/catalog/index@.html"
    printf 'nginx-query' > "$cache/catalog/index@source=test.html"
    printf 'nginx-php' > "$cache/page@.html"
    cat > "$fixture/.htaccess" <<'APACHE'
RewriteEngine On
RewriteRule ^friendly$ page.php [L]
APACHE

    url="http://127.0.0.1$page"
    local -a request=(curl -fsS --max-time 10 -H "Host: $host")
    local -a status=(curl -sS --max-time 10 -o /dev/null -w '%{http_code}' -H "Host: $host")

    [[ $("${request[@]}" "$url/image.png") == original-png ]]
    [[ $("${request[@]}" -H 'Accept: image/webp' "$url/image.png") == variant-webp ]]
    [[ $("${request[@]}" -H 'Accept: image/webp' "$url/alone.jpg") == original-jpg ]]
    [[ $("${request[@]}" -k -H 'Accept: image/webp' "https://127.0.0.1$page/image.png") == variant-webp ]]
    headers=$("${request[@]}" -I -H 'Accept: image/webp' "$url/image.png")
    [[ ${headers,,} == *'content-type: image/webp'* && ${headers,,} == *'vary: accept'* ]]
    headers=$("${request[@]}" -I "$url/style.css")
    [[ ${headers,,} == *'cache-control: max-age=5184000'* ]]
    [[ $("${request[@]}" "$url/.private.png") == hidden-png ]]
    [[ $("${status[@]}" "$url/.env") == 404 ]]
    [[ $("${status[@]}" "$url/.git/config") == 404 ]]
    [[ $("${status[@]}" "$url/.htaccess") == 404 ]]
    install -d -m 0755 "$fixture/bitrix/themes/.default"
    printf 'theme-css' > "$fixture/bitrix/themes/.default/clock.min.css"
    chmod 0644 "$fixture/bitrix/themes/.default/clock.min.css"
    [[ $("${request[@]}" "$url/bitrix/themes/.default/clock.min.css?time=5555") == theme-css ]]
    printf 'PASS %s: original images, WebP, HTTPS and the 60-day static cache\n' "$host"

    [[ $("${request[@]}" "$url/catalog/") == apache-directory ]]
    [[ $("${request[@]}" --data 'probe=body' "$url/method.php") == POST:probe=body ]]
    touch "$marker"
    [[ $("${request[@]}" "$url/catalog/") == nginx-directory ]]
    [[ $("${request[@]}" "$url/catalog/?source=test") == nginx-query ]]
    [[ $("${request[@]}" "$url/page.php") == nginx-php ]]
    [[ $("${request[@]}" -k "https://127.0.0.1$page/catalog/") == nginx-directory ]]
    headers=$("${request[@]}" -D - -o /dev/null "$url/catalog/")
    [[ ${headers,,} == *'x-bitrix-composite: nginx (file)'* ]]
    for header in 'Cookie: PHPSESSID=test' 'Cookie: BITRIX_SM_NCC=Y' 'BX-Ajax: 1' \
        'Authorization: Basic dGVzdDp0ZXN0'; do
        [[ $("${request[@]}" -H "$header" "$url/catalog/") == apache-directory ]]
    done
    [[ $("${request[@]}" -X POST "$url/catalog/") == apache-directory ]]
    [[ $("${request[@]}" "$url/catalog/?source=missing") == apache-directory ]]
    [[ $("${request[@]}" "$url/friendly") == apache-php ]]
    [[ $("${request[@]}" "$url/method.php") == GET: ]]
    [[ $("${status[@]}" "http://127.0.0.1/bitrix/html_pages$page/catalog/index@.html") == 404 ]]
    rm -- "$marker"
    install -d -m 0755 "$root/bitrix/tmp"
    printf SUCCESS > "$root/bitrix/tmp/nginx-accel.txt"
    chmod 0644 "$root/bitrix/tmp/nginx-accel.txt"
    printf '<?php header("X-Accel-Redirect: /bitrix/tmp/nginx-accel.txt");\n' > "$fixture/accel.php"
    [[ $("${request[@]}" "$url/accel.php") == SUCCESS ]]
    [[ $("${status[@]}" "http://127.0.0.1/bitrix/tmp/nginx-accel.txt") == 404 ]]
    rm -f -- "$root/bitrix/tmp/nginx-accel.txt"
    body=$("${request[@]}" "$url/catalog/")
    [[ $body == apache-directory ]]
    printf 'PASS %s: Bitrix marker, file cache, Apache fallback and .htaccess\n' "$host"
)

site=$BS_PATH_SITES/php84.integration.test
if [[ ! -d $site ]]; then
    printf 'WARNING: skip nginx compatibility because %s is not present\n' "$site" >&2
    exit 77
fi
check_site "$site" php84.integration.test
