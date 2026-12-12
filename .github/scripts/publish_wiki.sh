#!/usr/bin/env bash
set -euo pipefail

if (( $# != 2 )); then
    printf 'Usage: %s <WIKI.md> <wiki-repository>\n' "$0" >&2
    exit 2
fi

source_file=$1
repository=$2
if [[ ! -f $source_file ]] || ! grep -q '[^[:space:]]' -- "$source_file"; then
    printf 'Wiki source is missing or empty: %s\n' "$source_file" >&2
    exit 1
fi

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
wiki="$work/wiki"
git_auth=(git -c credential.helper= -c 'credential.helper=!gh auth git-credential')

"${git_auth[@]}" clone --quiet -- "$repository" "$wiki"
if ! branch=$(git -C "$wiki" symbolic-ref --quiet HEAD) ||
    ! git -C "$wiki" rev-parse --verify --quiet HEAD > /dev/null; then
    printf 'The Wiki must have an existing default branch with a commit.\n' >&2
    exit 1
fi

install -m 0644 -T -- "$source_file" "$wiki/Home.md"
git -C "$wiki" add -- Home.md
if git -C "$wiki" diff --cached --quiet -- Home.md; then
    printf 'Wiki Home.md is already up to date.\n'
    exit 0
fi

git -C "$wiki" -c user.name='github-actions[bot]' \
    -c user.email='41898282+github-actions[bot]@users.noreply.github.com' \
    commit --quiet -m 'Update Wiki Home from WIKI.md'
"${git_auth[@]}" -C "$wiki" push origin "HEAD:$branch"
