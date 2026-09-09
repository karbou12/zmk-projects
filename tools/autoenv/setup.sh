#!/bin/bash
if [[ -d "../../zmk/" ]]; then
    echo "copy autoenv files to zmk directoy."
    cp autoenv.zsh ../../zmk/.autoenv.zsh
    cp autoenv_leave.zsh ../../zmk/.autoenv_leave.zsh
else
    echo "no zmk directory."
fi

if [[ -d "../../zmk-keychron/" ]]; then
    echo "copy autoenv files to zmk directoy."
    cp autoenv_keychron.zsh ../../zmk-keychron/.autoenv.zsh
    cp autoenv_leave.zsh ../../zmk-keychron/.autoenv_leave.zsh
else
    echo "no zmk-keychron directory."
fi
