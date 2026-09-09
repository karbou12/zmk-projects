#!/bin/bash

CONFIG=LiNEA40
SHIELD=LiNEA40
IS_ZMK_VER_LTE_0_3=false

if [[ "${IS_ZMK_VER_LTE_0_3}" == "true" ]]; then
    EXTRA_MODULES=("zmk-rgbled-widget")
    EXTRA_MODULES_FOR_LEFT=("zmk-trackball-shift")
    EXTRA_MODULES_FOR_RIGHT=("zmk-pmw3610-driver" "zmk-trackball-shift")
else
    EXTRA_MODULES=("zmk-rgbled-widget" "zmk-trackball-shift" "zmk-input-inertia" "zmk-mouse-gesture" )
    EXTRA_MODULES_FOR_LEFT=()
    EXTRA_MODULES_FOR_RIGHT=()
fi

MODULE_DIR=$(pwd)/../../modules
CONFIG_DIR=$(pwd)/../../config
DEBUG=false
ZMK_STUDIO=true
LOG_LEVEL=3

for i in ${EXTRA_MODULES[@]}; do
    MODULE_STR="${MODULE_DIR}/$i;${MODULE_STR}"
done

function build_cmd () {
    local cmd="west build -p always"
    # local cmd="west build "
    if [[ "${IS_ZMK_VER_LTE_0_3}" == "true" ]]; then
        cmd="${cmd} -b seeeduino_xiao_ble"
    else
        cmd="${cmd} -b xiao_ble/nrf52840/zmk"
    fi
    if [[ "${DEBUG}" == "true" ]]; then
        cmd="${cmd} -S zmk-usb-logging"
    fi
    if [[ "${1}" == "right" ]]; then
        if [[ "${ZMK_STUDIO}" == "true" ]]; then
            cmd="${cmd} -S studio-rpc-usb-uart"
        fi
    fi

    if [[ "${IS_ZMK_VER_LTE_0_3}" == "true" ]]; then
        cmd="${cmd} -d build/${SHIELD}_0.3/${1} -- "
    else
        cmd="${cmd} -d build/${SHIELD}/${1} -- "
    fi


    if [[ "${DEBUG}" == "true" ]]; then
        cmd="${cmd} -DCONFIG_LOG_DEFAULT_LEVEL=${LOG_LEVEL} -DCONFIG_LOG_MAX_LEVEL=${LOG_LEVEL}"
    fi
    if [[ "${ZMK_STUDIO}" == "true" ]]; then
        cmd="${cmd} -DCONFIG_ZMK_STUDIO=y"
    fi

    local shield=${SHIELD}_$1
    local config=${CONFIG_DIR}/zmk-config-${CONFIG}/config/
    local BOARD_DIR=${CONFIG_DIR}/zmk-config-${CONFIG}/

    local modules="${MODULE_STR}"
    if [[ "${1}" == "left" ]]; then
        for i in ${EXTRA_MODULES_FOR_LEFT[@]}; do
            modules="${MODULE_DIR}/$i;${modules}"
        done
    else
        for i in ${EXTRA_MODULES_FOR_RIGHT[@]}; do
            modules="${MODULE_DIR}/$i;${modules}"
        done
    fi

    ${cmd} \
        -DBOARD_ROOT="${BOARD_DIR}" \
        -DSHIELD="${shield} rgbled_adapter" \
        -DZMK_CONFIG="${config}" \
        -DZMK_EXTRA_MODULES="${modules}"
}

build_cmd right
# build_cmd left
