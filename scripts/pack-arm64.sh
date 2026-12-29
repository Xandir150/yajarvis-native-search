#!/bin/bash
set -eu

version=5.3.1
case "$(uname -sm)" in
    "Linux x86_64")
        arch=amd64
        sha=a559745c9de96101f77cab4a71c396556181b748fcade73e51cc5a6268dcecad ;;
    "Linux aarch64")
        arch=arm64
        sha=e227cff8f0458b9754c9fa8747d094237b34be0ad5466d6fc89d7cee542963a8 ;;
    *) echo "UPX packaging requires Linux x86_64 or aarch64" >&2; exit 1 ;;
esac

tools=target/release-tools
name=upx-$version-${arch}_linux
archive=$tools/$name.tar.xz
if [ ! -f "$archive" ]; then
    if [ "${CARGO_NET_OFFLINE:-false}" = true ]; then
        echo "Offline build requires $archive" >&2
        exit 1
    fi
    curl -fsSL --retry 3 "https://github.com/upx/upx/releases/download/v$version/$name.tar.xz" -o "$archive.tmp"
    mv "$archive.tmp" "$archive"
fi
echo "$sha  $archive" | sha256sum --check
tar -xJf "$archive" -C "$tools" "$name/upx"

# Keep Cargo's output intact so subsequent incremental builds always start from an ELF.
upx=$tools/$name/upx
"$upx" --best --lzma --force-overwrite -o "$tools/plugin" target/aarch64-unknown-linux-musl/release/native-search
"$upx" -t "$tools/plugin"
