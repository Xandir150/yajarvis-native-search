#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p dist target/release-tools
source scripts/arm64-env.sh
cargo build --locked --release --target aarch64-unknown-linux-musl
bash scripts/pack-arm64.sh
python3 - <<'PY'
import json
import zipfile

manifest = json.load(open("plugin.json", encoding="utf-8"))
with zipfile.ZipFile("dist/jarvis-plugin-arm64.zip", "w", zipfile.ZIP_DEFLATED, compresslevel=9) as package:
    package.write("plugin.json")
    package.write("target/release-tools/plugin", manifest["main"])
PY
unzip -tq dist/jarvis-plugin-arm64.zip
