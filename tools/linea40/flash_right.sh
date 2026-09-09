#!/bin/bash

SHIELD=LiNEA40
LR=right
DIRS=("/Volumes/NO NAME" "/Volumes/XIAO-SENSE")
IS_ZMK_VER_LTE_0_3=false

if [[ "${IS_ZMK_VER_LTE_0_3}" == "true" ]]; then
    SHIELD="${SHIELD}_0.3"
fi

seconds=10
while [ ${seconds} -gt 0 ]; do
    echo -ne "Please set ${LR} side as bootloader mode within ${seconds} sec...\r"
    sleep 1
    for i in ${DIRS[@]}; do
        if [ -e "${i}" ]; then
            echo "\n"
            echo Found ${i}, try to flash...
            west flash -d build/${SHIELD}/${LR}
            exit 0
        fi
    done
    ((seconds--))
done

echo "\n"
echo [ERROR] Not found xiao directory.
