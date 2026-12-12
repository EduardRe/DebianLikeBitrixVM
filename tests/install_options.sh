#!/usr/bin/env bash
set -euo pipefail

project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
installer="$project/install_full_environment.sh"
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT

help=$(bash "$installer" --help)
[[ $help == Usage:* ]]
help=$(bash "$installer" -h)
[[ $help == *'--local'* ]]
if bash "$installer" --unknown > "$fixture/error.log" 2>&1; then
    printf 'FAIL expected unknown option to fail\n' >&2
    exit 1
fi
grep -Fq 'Unknown option: --unknown' "$fixture/error.log"

cp "$installer" "$fixture/install_full_environment.sh"
if bash "$fixture/install_full_environment.sh" --local > "$fixture/local.log" 2>&1; then
    printf 'FAIL expected --local without vm_menu to fail\n' >&2
    exit 1
fi
grep -Fq 'contains vm_menu' "$fixture/local.log"
printf 'PASS installer help, unknown options and --local without sources\n'
