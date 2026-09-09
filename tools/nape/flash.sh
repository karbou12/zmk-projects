#!/bin/bash

SHIELD=nape
DIR_NONAME="/Volumes/NO NAME"
DIR_XIAO="/Volumes/XIAO-SENSE"
IS_ZMK_VER_LTE_0_3=false

if [[ "${IS_ZMK_VER_LTE_0_3}" == "true" ]]; then
    SHIELD="${SHIELD}_0.3"
fi

seconds=10
while [ ${seconds} -gt 0 ]; do
    echo -ne "Please set bootloader mode within ${seconds} sec...\r"
    sleep 1
    if [ -e "${DIR_NONAME}" ]; then
        break
    fi
    if [ -e "${DIR_XIAO}" ]; then
        break
    fi
    ((seconds--))
done

echo "\n"

if [ -e "${DIR_NONAME}" ]; then
    west flash -d build/${SHIELD}
else
    if [ -e "${DIR_XIAO}" ]; then
        west flash -d build/${SHIELD}
    else
        echo [ERROR] Not found : ${DIR_NONAME} or ${DIR_XIAO}
    fi
fi
