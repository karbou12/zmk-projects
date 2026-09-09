#!/bin/bash

CONFIG=loofie-focusgrow-zmk-config
SHIELD=LoofieFocusGrow

EXTRA_MODULES=("loofie-focusgrow-zmk-module")
EXTRA_MODULES_FOR_NAPE_FG=("zmk-rgbled-widget" "zmk-input-inertia" "zmk-mouse-gesture" "zmk-trackball-shift" "zmk-input-processor-report-rate-limit")
EXTRA_MODULES_FOR_NAPE_PERI=("zmk-rgbled-widget" "zmk-mouse-gesture" "zmk-trackball-shift" "zmk-input-processor-report-rate-limit")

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
    cmd="${cmd} -b xiao_ble/nrf52840/zmk"

    if [[ "${DEBUG}" == "true" ]]; then
        cmd="${cmd} -S zmk-usb-logging"
    fi
    if [[ "${ZMK_STUDIO}" == "true" ]]; then
        cmd="${cmd} -S studio-rpc-usb-uart"
    fi

    cmd="${cmd} -d build/${SHIELD}/${1} -- "

    if [[ "${DEBUG}" == "true" ]]; then
        cmd="${cmd} -DCONFIG_LOG_DEFAULT_LEVEL=${LOG_LEVEL} -DCONFIG_LOG_MAX_LEVEL=${LOG_LEVEL}"
    fi
    if [[ "${ZMK_STUDIO}" == "true" ]]; then
        cmd="${cmd} -DCONFIG_ZMK_STUDIO=y"
    fi

    local shield=${SHIELD}_$1
    local config=${CONFIG_DIR}/${CONFIG}/config/

    local modules="${MODULE_STR}"
    if [[ "${1}" == "NapePeri" ]]; then
        shield="${shield} rgbled_adapter"
        for i in ${EXTRA_MODULES_FOR_NAPE_PERI[@]}; do
            modules="${MODULE_DIR}/$i;${modules}"
        done
    elif [[ "${1}" == "NapeISO" ]]; then
        shield="${shield} rgbled_adapter"
        for i in ${EXTRA_MODULES_FOR_NAPE_FG[@]}; do
            modules="${MODULE_DIR}/$i;${modules}"
        done
    fi

    ${cmd} -DSHIELD="${shield}" \
        -DZMK_CONFIG="${config}" \
        -DZMK_EXTRA_MODULES="${modules}"
}

# build_cmd ISO
# build_cmd US
build_cmd NapeISO
# build_cmd NapePeri
