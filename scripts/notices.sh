#!/bin/bash
# Gathers the full licences and NOTICE files of the packages into the text that goes inside the app. Run it after
# changing a dependency. On Linux, which does not resolve the packages of macOS, give the folders of their checkouts.
# usage: notices.sh [folder of a package ...]
set -euo pipefail
export LC_ALL=C
root=$(cd "$(dirname "$0")/.." && pwd)
kit=$root/Packages/NocthlyKit
out=$root/App/Resources/THIRD_PARTY_NOTICES.txt

[ $# -gt 0 ] || swift package --package-path "$kit" resolve
work=$(mktemp -d); trap 'rm -rf "$work" "$work.txt"' EXIT
for package in "$kit"/.build/checkouts/*/ "$@"; do
  [ -d "$package" ] || continue
  package=${package%/}; ln -sfn "$(cd "$package" && pwd)" "$work/$(basename "$package")"
done
for name in $(sed -nE 's|.*url: "https://github.com/[^/]+/([^"]+)".*|\1|p' "$kit/Package.swift"); do
  [ -d "$work/${name%.git}" ] || { echo "no checkout of ${name%.git}"; exit 1; }
done

texts() {
  find -L . -maxdepth 1 -type f \( -iname 'license*' -o -iname 'copying*' -o -iname 'notice*' \)
  # Code of others inside the package. Tests, tools and optional parts stay out of the app.
  if [ -d Sources ]; then find Sources -type f \( -iname 'license*' -o -iname 'notice*' \); fi
  # Only what the Diarizer trait uses. The TTS trait brings data under the GPL and must stay off.
  for part in fastcluster vbx; do
    if [ -f "ThirdPartyLicenses/$part-LICENSE.md" ]; then echo "ThirdPartyLicenses/$part-LICENSE.md"; fi
  done
}

{
  echo "Nocthly includes software written by others, under the licences below."
  line=$(printf '=%.0s' {1..80})
  for package in "$work"/*; do
    name=$(basename "$package"); cd "$package"
    files=$(texts | sed 's|^\./||' | sort)
    [ -n "$files" ] || { echo "$name has no licence" >&2; exit 1; }
    while IFS= read -r file; do
      printf '\n%s\n%s: %s\n%s\n\n' "$line" "$name" "$file" "$line"
      cat "$file"; echo
    done <<< "$files"
  done
  # What came as files, not as packages.
  for file in "$kit/Sources/NocthlyDesign/Resources/Fonts/OFL.txt" "$root"/scripts/licences/*.txt; do
    name=$(basename "$file" .txt); [ "$name" = OFL ] && name="Geist and Geist Mono"
    printf '\n%s\n%s\n%s\n\n' "$line" "$name" "$line"
    cat "$file"; echo
  done
  for file in "$root"/Vendor/*/LICENSE; do
    printf '\n%s\n%s\n%s\n\n' "$line" "$(basename "$(dirname "$file")")" "$line"
    cat "$file"; echo
  done
} > "$work.txt"
mv "$work.txt" "$out"
echo "wrote ${out#"$root"/}"
