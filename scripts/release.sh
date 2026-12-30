#!/bin/sh
set -eu
version=${1:?usage: scripts/release.sh VERSION}
case "$version" in
  v*) tag=$version; version=${version#v} ;;
  *) tag=v$version ;;
esac
repo=${GITHUB_REPOSITORY:-an2arch/yajarvis-native-search}
actual=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"])' plugin.json)
[ "$actual" = "$version" ] || { echo "plugin.json is $actual, requested $version" >&2; exit 1; }
asset=jarvis-plugin-arm64.zip
if gh release view "$tag" --repo "$repo" >/dev/null 2>&1; then
  output=$(mktemp -d)
  trap 'rm -rf "$output"' EXIT
  gh release download "$tag" --repo "$repo" --pattern "$asset" --dir "$output"
  (cd "$output" && sha256sum "$asset" > SHA256SUMS)
  gh release upload "$tag" "$output/SHA256SUMS" --repo "$repo" --clobber
else
  ./build-release.sh
  (cd dist && sha256sum "$asset" > SHA256SUMS)
  gh release create "$tag" "dist/$asset" dist/SHA256SUMS --repo "$repo" --verify-tag --title "$tag" --generate-notes
fi
