#!/bin/bash

BOARD=dotmatrix40W

DIR_NONAME="/Volumes/NO NAME"
DIR_DOT="/Volumes/DOTMTRX40W"

seconds=10
while [ ${seconds} -gt 0 ]; do
    echo -ne "Please set bootloader mode within ${seconds} sec...\r"
    sleep 1
    if [ -e "${DIR_NONAME}" ]; then
        break
    fi
    if [ -e "${DIR_DOT}" ]; then
        break
    fi
    ((seconds--))
done

echo "\n"

if [ -e "${DIR_NONAME}" ]; then
    west flash -d build/${BOARD}
else
    if [ -e "${DIR_DOT}" ]; then
        west flash -d build/${BOARD}
    else
        echo [ERROR] Not found : ${DIR_NONAME} or ${DIR_DOT}
    fi
fi
