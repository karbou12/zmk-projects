#!/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")/.." && pwd)"

exec "${SCRIPT_DIR}/flash.sh" nape_dya_studio
# exec "${SCRIPT_DIR}/flash.sh" nape_zephyr
# exec "${SCRIPT_DIR}/flash.sh" nape_console
