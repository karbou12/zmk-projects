#!/bin/bash

CONFIG=LalaPad
SHIELD=lalapad
EXTRA_MODULES=("zmk-rgbled-widget" "cirque-input-module")
MODULE_DIR=$(pwd)/../../modules
CONFIG_DIR=$(pwd)/../../config
DEBUG=false
LOG_LEVEL=4

for i in ${EXTRA_MODULES[@]}; do
    MODULE_STR="${MODULE_DIR}/$i;${MODULE_STR}"
done

function build_cmd () {
    local ZMK_STUDIO=${2:-false}

    local cmd="west build -p always -b seeeduino_xiao_ble"
    if [[ "${DEBUG}" == "true" ]]; then
        cmd="${cmd} -S zmk-usb-logging"
    fi
    if [[ "${ZMK_STUDIO}" == "true" ]]; then
        cmd="${cmd} -S studio-rpc-usb-uart"
    fi

    cmd="${cmd} -d build/${SHIELD}/${1} -- "

    if [[ "${ZMK_STUDIO}" == "true" ]]; then
        cmd="${cmd} -DCONFIG_ZMK_STUDIO=y"
    fi

    local shield=${SHIELD}_$1
    local config=${CONFIG_DIR}/zmk-config-${MODULE}/config/

    ${cmd} -DSHIELD="${shield} rgbled_adapter" \
        -DZMK_CONFIG="${config}" \
        -DZMK_EXTRA_MODULES="${MODULE_STR}"
}

build_cmd right false
# build_cmd left true
build_cmd left false
