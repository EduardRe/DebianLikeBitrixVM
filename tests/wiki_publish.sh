#!/usr/bin/env bash
set -euo pipefail

project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
publisher="$project/.github/scripts/publish_wiki.sh"
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT

wiki="$fixture/wiki.git"
seed="$fixture/seed"
source_file="$fixture/docs/WIKI.md"
mkdir "$fixture/docs"
git init --quiet --bare --initial-branch=wiki-main "$wiki"
git init --quiet --initial-branch=wiki-main "$seed"
git -C "$seed" config user.name 'DebianLikeBitrixVM test'
git -C "$seed" config user.email 'test@example.invalid'
printf '# Old home\n' > "$seed/Home.md"
printf '# An existing page\n' > "$seed/Another-page.md"
git -C "$seed" add Home.md Another-page.md
git -C "$seed" commit --quiet -m 'Initial Wiki'
git -C "$seed" push --quiet "$wiki" HEAD
initial=$(git -C "$wiki" rev-parse HEAD)

printf '# Документация\n\nСодержимое главной страницы.\n' > "$source_file"
bash "$publisher" "$source_file" "$wiki"
published=$(git -C "$wiki" rev-parse HEAD)
[[ $(git -C "$wiki" rev-parse HEAD^) == "$initial" ]]
[[ $(git -C "$wiki" diff --name-only "$initial" "$published") == Home.md ]]
cmp "$source_file" <(git -C "$wiki" show HEAD:Home.md)
printf 'PASS publishes only Home.md to the default branch and keeps Wiki history\n'

bash "$publisher" "$source_file" "$wiki"
[[ $(git -C "$wiki" rev-parse HEAD) == "$published" ]]
printf 'PASS unchanged content creates no extra commit\n'

printf ' \n\t\n' > "$fixture/empty.md"
for invalid_source in "$fixture/missing.md" "$fixture/empty.md"; do
    if bash "$publisher" "$invalid_source" "$wiki" > "$fixture/error.log" 2>&1; then
        printf 'FAIL accepted a missing or empty Wiki source\n' >&2
        exit 1
    fi
    grep -Fq 'Wiki source is missing or empty' "$fixture/error.log"
    [[ $(git -C "$wiki" rev-parse HEAD) == "$published" ]]
done
printf 'PASS missing or empty source preserves the published Wiki\n'

empty_wiki="$fixture/empty-wiki.git"
git init --quiet --bare --initial-branch=wiki-main "$empty_wiki"
if bash "$publisher" "$source_file" "$empty_wiki" > "$fixture/error.log" 2>&1; then
    printf 'FAIL accepted a Wiki without an initial commit\n' >&2
    exit 1
fi
grep -Fq 'The Wiki must have an existing default branch' "$fixture/error.log"
[[ -z $(git -C "$empty_wiki" for-each-ref) ]]
printf 'PASS a Wiki without an initial commit is left untouched\n'
