#!/bin/bash
set -eu
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
zig_bin=${ZIG:-$HOME/.local/zig/zig}
if [ ! -x "$zig_bin" ]; then
    zig_bin=$(command -v zig)
fi
zig_dir=$(cd "$(dirname "$zig_bin")" && pwd)
zig_lib=${ZIG_LIB_DIR:-$zig_dir/lib}
zig_cache=${ZIG_GLOBAL_CACHE_DIR:-/tmp/native-zig}
export ZIG="$zig_dir/$(basename "$zig_bin")"
export ZIG_GLOBAL_CACHE_DIR="$zig_cache"
tools="$repo/target/release-tools"
mkdir -p "$tools"
cp "$repo/zig-cc" "$tools/zig-cc"
cp "$repo/zig-cxx" "$tools/zig-cxx"
chmod +x "$tools/zig-cc" "$tools/zig-cxx"
export CC_aarch64_unknown_linux_musl="$tools/zig-cc"
export CXX_aarch64_unknown_linux_musl="$tools/zig-cxx"
# Use BoringSSL's small-footprint implementation on the speaker.
export CFLAGS_aarch64_unknown_linux_musl="${CFLAGS_aarch64_unknown_linux_musl:-} -DOPENSSL_SMALL"
export CXXFLAGS_aarch64_unknown_linux_musl="${CXXFLAGS_aarch64_unknown_linux_musl:-} -DOPENSSL_SMALL"
ar_bin=${AR_aarch64_unknown_linux_musl:-/usr/bin/ar}
ranlib_bin=${RANLIB:-/usr/bin/ranlib}
export AR="$ar_bin"
export RANLIB="$ranlib_bin"
export CMAKE_AR="$ar_bin"
export CMAKE_RANLIB="$ranlib_bin"
export AR_aarch64_unknown_linux_musl="$ar_bin"
export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_MUSL_LINKER=rust-lld
export BINDGEN_EXTRA_CLANG_ARGS="--target=aarch64-linux-musl -I$zig_lib/include -I$zig_lib/libc/include/aarch64-linux-musl -I$zig_lib/libc/include/generic-musl -I$zig_lib/libc/include/aarch64-linux-any -I$zig_lib/libc/include/any-linux-any"
export BORING_BSSL_RUST_CPPLIB=stdc++

cxx_libs="$repo/target/cxx-libs"
probe_dir=$(mktemp -d "${TMPDIR:-/tmp}/native-search-cxx.XXXXXX")
cleanup() { rm -rf "$probe_dir"; }
trap cleanup EXIT
mkdir -p "$cxx_libs" "$zig_cache"
cat > "$probe_dir/probe.cpp" <<'CPP'
#include <string>
int main() { std::string value = "x"; return static_cast<int>(value.size()); }
CPP
"$ZIG" c++ -target aarch64-linux-musl -static "$probe_dir/probe.cpp" -o "$probe_dir/probe"
find_arm64_lib() {
    local name=$1 file
    while IFS= read -r file; do
        if [ "$("$ar_bin" p "$file" | head -c 20 | od -An -tx1 -j18 -N2 | tr -d ' \n')" = b700 ]; then
            printf '%s\n' "$file"
            return 0
        fi
    done < <(find "$zig_cache/o" -type f -name "$name" 2>/dev/null)
    return 1
}
libcxx=$(find_arm64_lib libc++.a)
libcxxabi=$(find_arm64_lib libc++abi.a)
ln -sfn "$libcxx" "$cxx_libs/libstdc++.a"
ln -sfn "$libcxxabi" "$cxx_libs/libc++abi.a"
export RUSTFLAGS="-L native=$cxx_libs -C link-arg=-lc++abi -C link-arg=--icf=safe"
