#!/bin/bash

BOARD=keychron

# SHIELD=keychron_b1_us
# SHIELD=keychron_b1_jis
# SHIELD=keychron_b6_jis
SHIELD=keychron_b6_jisn

function build_cmd () {
    local cmd="west build -p always"
    cmd="${cmd} -b ${BOARD}"
    cmd="${cmd} -d build/${SHIELD} -- "

    ${cmd} \
        -DSHIELD="${SHIELD}"
}

build_cmd
