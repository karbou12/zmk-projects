echo   0: main
echo   1: 0.3
read "ver?Input the number corresponding to the version for activation: "

case "$ver" in
    "0")
        source .venv_main/bin/activate
        git switch main
        west update
        export ZEPHYR_SDK_INSTALL_DIR=${HOME}/develop/keyboard/zmk-projects/zephyr-sdk/zephyr-sdk-0.17.0
        ;;
    "1")
        source .venv/bin/activate
        git switch v0.3-branch
        west update
        export ZEPHYR_SDK_INSTALL_DIR=${HOME}/develop/keyboard/zmk-projects/zephyr-sdk/zephyr-sdk-0.16.3
        ;;
    *)
        echo "ERROR: incorrect number. execute activate by yourself."
        ;;
esac

export ZEPHYR_TOOLCHAIN_VARIANT=zephyr
