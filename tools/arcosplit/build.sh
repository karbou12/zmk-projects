#!/bin/bash

SHIELD=arcosplit

EXTRA_MODULES=("zmk-rgbled-widget")

MODULE_DIR=$(pwd)/../../zmk-modules

for i in ${EXTRA_MODULES[@]}; do
    MODULE_STR="${MODULE_DIR}/$i;${MODULE_STR}"
done

function build_cmd () {
    local cmd="west build -p always -b seeeduino_xiao_ble \
        -S studio-rpc-usb-uart \
        -d build/${SHIELD}/${1} -- "

    if [[ "$2" == "true" ]]; then
        cmd="${cmd} -DCONFIG_ZMK_STUDIO=y"
    fi

    local shield=${SHIELD}_$1
    local config=${MODULE_DIR}/zmk-config-${SHIELD}/config/

    ${cmd} -DSHIELD="${shield} rgbled_adapter" \
        -DZMK_CONFIG="${config}" \
        -DZMK_EXTRA_MODULES="${MODULE_STR}"
}

build_cmd left true
# build_cmd left false
build_cmd right false

# west flash -d build/${SHIELD}/left
# west flash -d build/${SHIELD}/right
