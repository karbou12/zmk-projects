#!/bin/bash

SHIELD=nape

EXTRA_MODULES=("zmk-config-${SHIELD}" "zmk-pmw3610-driver" "zmk-rgbled-widget")

MODULE_DIR=$(pwd)/../../zmk-modules

for i in ${EXTRA_MODULES[@]}; do
    MODULE_STR="${MODULE_DIR}/$i;${MODULE_STR}"
done

west build -p always -b seeeduino_xiao_ble \
    -S studio-rpc-usb-uart \
    -d build/${SHIELD} \
    -- \
    -DSHIELD="${SHIELD} rgbled_adapter" \
    -DZMK_CONFIG="${MODULE_DIR}/zmk-config-${SHIELD}/config/" \
    -DZMK_EXTRA_MODULES="${MODULE_STR}" \
    -DCONFIG_ZMK_STUDIO=y
