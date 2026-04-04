#!/bin/bash

MODULE=nape
SHIELD=nape

EXTRA_MODULES=("zmk-config-${SHIELD}" "zmk-pmw3610-driver" "zmk-rgbled-widget")
MODULE_DIR=$(pwd)/../../zmk-modules
DEBUG=false
ZMK_STUDIO=false
LOG_LEVEL=2

for i in ${EXTRA_MODULES[@]}; do
    MODULE_STR="${MODULE_DIR}/$i;${MODULE_STR}"
done

function build_cmd () {
    local cmd="west build -p always -b seeeduino_xiao_ble"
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
    local config=${MODULE_DIR}/zmk-config-${MODULE}/config/

    ${cmd} -DSHIELD="${shield} rgbled_adapter" \
        -DZMK_CONFIG="${config}" \
        -DZMK_EXTRA_MODULES="${MODULE_STR}"
}

build_cmd
