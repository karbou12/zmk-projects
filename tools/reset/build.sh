#!/bin/bash
west build -p always -b xiao_ble/nrf52840/zmk -d build/reset -- -DSHIELD=settings_reset
