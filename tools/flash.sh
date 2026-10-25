#!/bin/bash

set -e

if [ "$#" -ne 1 ]; then
    echo "Usage: $0 <shield>" >&2
    exit 1
fi

SHIELD="$1"
BOOTLOADER_DIRS=(
    "/Volumes/NO NAME"
    "/Volumes/XIAO-SENSE"
)

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
WORKSPACE_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
APP_DIR="${WORKSPACE_DIR}/zmk/app"

seconds=10
BOOTLOADER_FOUND=false
while [ "${seconds}" -gt 0 ]; do
    echo -ne "Please set bootloader mode within ${seconds} sec...\r"
    for directory in "${BOOTLOADER_DIRS[@]}"; do
        if [ -e "${directory}" ]; then
            BOOTLOADER_FOUND=true
            break
        fi
    done
    [ "${BOOTLOADER_FOUND}" = true ] && break
    sleep 1
    ((seconds--))
done

echo

if [ "${BOOTLOADER_FOUND}" = true ]; then
    cd "${APP_DIR}"
    west flash -d "build/${SHIELD}"
else
    echo "[ERROR] Not found: ${BOOTLOADER_DIRS[*]}" >&2
    exit 1
fi
