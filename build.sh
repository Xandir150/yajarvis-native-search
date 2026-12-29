#!/bin/bash
set -eu
cd "$(dirname "$0")"
./build-release.sh
cp target/release-tools/plugin plugin
cp dist/jarvis-plugin-arm64.zip native-search.zip
