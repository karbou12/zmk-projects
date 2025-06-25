#!/bin/bash
if [[ -d "../../zmk/" ]]; then
    echo "copy autoenv files to zmk directoy."
    cp autoenv.zsh ../../zmk/.autoenv.zsh
    cp autoenv_leave.zsh ../../zmk/.autoenv_leave.zsh
else
    echo "no zmk directory."
fi
