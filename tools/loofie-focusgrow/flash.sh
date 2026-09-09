#!/bin/bash

# SHIELD=LoofieFocusGrow/ISO
# SHIELD=LoofieFocusGrow/US
SHIELD=LoofieFocusGrow/NapeISO
# SHIELD=LoofieFocusGrow/NapePeri

DIR_NONAME="/Volumes/NO NAME"
DIR_XIAO="/Volumes/XIAO-SENSE"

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
