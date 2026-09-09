#!/bin/bash

CONFIG=arcosplit
SHIELD=arcosplit
EXTRA_MODULES=("zmk-rgbled-widget")
MODULE_DIR=$(pwd)/../../modules
CONFIG_DIR=$(pwd)/../../config

for i in ${EXTRA_MODULES[@]}; do
    MODULE_STR="${MODULE_DIR}/$i;${MODULE_STR}"
done

function build_cmd () {
    local cmd="west build -p always -b seeeduino_xiao_ble"
    if [[ "$2" == "true" ]]; then
        cmd="${cmd} -S studio-rpc-usb-uart"
    fi

    cmd="${cmd} -d build/${SHIELD}/${1} -- "

    if [[ "$2" == "true" ]]; then
        cmd="${cmd} -DCONFIG_ZMK_STUDIO=y"
    fi

    local shield=${SHIELD}_$1
    local config=${CONFIG_DIR}/zmk-config-${CONFIG}/config/

    ${cmd} -DSHIELD="${shield} rgbled_adapter" \
        -DZMK_CONFIG="${config}" \
        -DZMK_EXTRA_MODULES="${MODULE_STR}"
}

build_cmd right false
build_cmd left true
# build_cmd left false
