#!/bin/bash

CONFIG=loofie-focusgrow-zmk-config
SHIELD=LoofieFocusGrow_ISO
IS_ZMK_VER_LTE_0_3=false

if [[ "${IS_ZMK_VER_LTE_0_3}" == "true" ]]; then
    EXTRA_MODULES=("loofie-focusgrow-zmk-module")
else
    EXTRA_MODULES=("loofie-focusgrow-zmk-module")
fi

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
        cmd="${cmd} -b seeeduino_xiao_ble"
    else
        cmd="${cmd} -b xiao_ble/nrf52840/zmk"
    fi
    if [[ "${DEBUG}" == "true" ]]; then
        cmd="${cmd} -S zmk-usb-logging"
    fi
    if [[ "${ZMK_STUDIO}" == "true" ]]; then
        cmd="${cmd} -S studio-rpc-usb-uart"
    fi

    cmd="${cmd} -d build/${SHIELD} -- "

    if [[ "${DEBUG}" == "true" ]]; then
        cmd="${cmd} -DCONFIG_LOG_DEFAULT_LEVEL=${LOG_LEVEL} -DCONFIG_LOG_MAX_LEVEL=${LOG_LEVEL}"
    fi
    if [[ "${ZMK_STUDIO}" == "true" ]]; then
        cmd="${cmd} -DCONFIG_ZMK_STUDIO=y"
    fi

    local shield=${SHIELD}
    local config=${CONFIG_DIR}/${CONFIG}/config/

    ${cmd} -DSHIELD="${shield}" \
        -DZMK_CONFIG="${config}" \
        -DZMK_EXTRA_MODULES="${MODULE_STR}"
}

build_cmd
