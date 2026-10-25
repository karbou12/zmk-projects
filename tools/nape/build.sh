#!/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")/.." && pwd)"

"${SCRIPT_DIR}/build.sh" "$@" "../modules/zmk-config-nape/config_dya_studio" "../modules/zmk-config-nape/build_dya_studio.yaml"
"${SCRIPT_DIR}/build.sh" "$@" "../modules/zmk-config-nape/config_zephyr" "../modules/zmk-config-nape/build_zephyr.yaml"
"${SCRIPT_DIR}/build.sh" "$@" "../modules/zmk-config-nape/config_console" "../modules/zmk-config-nape/build_console.yaml"
