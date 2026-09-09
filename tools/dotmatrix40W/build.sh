#!/bin/bash

CONFIG=dotmatrix40W
BOARD=dotmatrix40W
IS_ZMK_VER_LTE_0_3=false

EXTRA_MODULES=("zmk-feature-non-lipo-battery-management" "zmk-input-inertia")

MODULE_DIR=$(pwd)/../../modules
CONFIG_DIR=$(pwd)/../../config
DEBUG=false
ZMK_STUDIO=true
LOG_LEVEL=2

for i in ${EXTRA_MODULES[@]}; do
    MODULE_STR="${MODULE_DIR}/$i;${MODULE_STR}"
done

function build_cmd () {
    local cmd="west build -p always"
    if [[ "${IS_ZMK_VER_LTE_0_3}" == "true" ]]; then
        cmd="${cmd} -b ${BOARD}"
    else
        cmd="${cmd} -b ${BOARD}//zmk"
    fi
    if [[ "${DEBUG}" == "true" ]]; then
        cmd="${cmd} -S zmk-usb-logging"
    fi
    if [[ "${ZMK_STUDIO}" == "true" ]]; then
        cmd="${cmd} -S studio-rpc-usb-uart"
    fi

    cmd="${cmd} -d build/${BOARD} -- "

    if [[ "${DEBUG}" == "true" ]]; then
        cmd="${cmd} -DCONFIG_LOG_DEFAULT_LEVEL=${LOG_LEVEL} -DCONFIG_LOG_MAX_LEVEL=${LOG_LEVEL}"
    fi
    if [[ "${ZMK_STUDIO}" == "true" ]]; then
        cmd="${cmd} -DCONFIG_ZMK_STUDIO=y"
    fi

    local config=${CONFIG_DIR}/zmk-config-${CONFIG}/config/
    local BOARD_DIR=${CONFIG_DIR}/zmk-config-${CONFIG}/

    ${cmd} \
        -DBOARD_ROOT="${BOARD_DIR}" \
        -DZMK_CONFIG="${config}" \
        -DZMK_EXTRA_MODULES="${MODULE_STR}"
}

build_cmd
