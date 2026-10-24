#!/bin/bash

set -e

CONFIG_NAME=""
BUILD_YAML_IN=""
DO_UPDATE=false

while [[ $# -gt 0 ]]; do
    case $1 in
        -u|--update)
            DO_UPDATE=true
            shift
            ;;
        *)
            if [ -z "$CONFIG_NAME" ]; then
                CONFIG_NAME="$1"
            elif [ -z "$BUILD_YAML_IN" ]; then
                BUILD_YAML_IN="$1"
            else
                echo "[ERROR] Incorrect argument: $1"
                exit 1
            fi
            shift
            ;;
    esac
done

if [ -z "$CONFIG_NAME" ] || [ -z "$BUILD_YAML_IN" ]; then
    echo "Usage: $0 [--update] <config_dir_path> <build.yaml_path>"
    echo "  <path> should be relative path from zmk folder."
    echo "  e.g. (build)  : $0 ../config/zmk-config-A/config ../config/zmk-config-A/build.yaml"
    echo "  e.g. (update) : $0 --update ../config/zmk-config-A/config ../config/zmk-config-A/build.yaml"
    exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
WORKSPACE_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
ZMK_DIR="${WORKSPACE_DIR}/zmk"

cd ${ZMK_DIR}

CONFIG_DIR="$(cd "$(dirname "$CONFIG_NAME")" && pwd)/$(basename "$CONFIG_NAME")"
BOARD_DIR="$(cd "${CONFIG_DIR}/.." && pwd)"
MODULES_DIR="${WORKSPACE_DIR}/modules"
ZDK_BASE_PATH="${HOME}/develop/keyboard/zmk-projects/zephyr-sdk"
BUILD_YAML_PATH="$(cd "$(dirname "$BUILD_YAML_IN")" && pwd)/$(basename "$BUILD_YAML_IN")"

WEST_YML="${CONFIG_DIR}/west.yml"
if [ ! -f "${WEST_YML}" ]; then
    echo "[ERROR] Not found: ${WEST_YML}"
    exit 1
fi
if [ ! -f "${BUILD_YAML_PATH}" ]; then
    echo "[ERROR] Not found: ${BUILD_YAML_PATH}"
    exit 1
fi

if [ "$DO_UPDATE" = true ]; then
    echo "Analyzing west.yml..."
fi

MODULES_RAW=$(python3 -c "
import yaml
with open('${WEST_YML}', 'r') as f:
    data = yaml.safe_load(f) or {}
    projects = data.get('manifest', {}).get('projects', [])
    remotes = {r['name']: r.get('url-base', '') for r in data.get('manifest', {}).get('remotes', [])}

    for p in projects:
        name = p.get('name')
        if name in ['zmk', 'zephyr']:
            continue
        remote_name = p.get('remote')
        url = p.get('url', '')
        if remote_name in remotes and not url:
            url = f\"{remotes[remote_name]}/{name}\"
        rev = p.get('revision', 'main')
        print(f\"{name},{url},{rev}\")
" 2>/dev/null || true)

EXTRA_MODS_STR=""
mkdir -p "${MODULES_DIR}"

while IFS=',' read -r mod_name mod_url mod_rev; do
    [ -z "${mod_name}" ] && continue
    TARGET_MOD_PATH="${MODULES_DIR}/${mod_name}"

    if [ "$DO_UPDATE" = true ]; then
        if [ -d "${TARGET_MOD_PATH}" ]; then
            echo "  Found ${mod_name}"
        else
            echo "  Clone ${mod_name}..."
            git clone "${mod_url}" "${TARGET_MOD_PATH}"
            (cd "${TARGET_MOD_PATH}" && git checkout "${mod_rev}")
        fi
    fi

    EXTRA_MODS_STR="${EXTRA_MODS_STR:+$EXTRA_MODS_STR;}${TARGET_MOD_PATH}"
done <<< "${MODULES_RAW}"

ZMK_PROJECT=$(python3 - "${WEST_YML}" <<'PY'
import sys
import yaml

with open(sys.argv[1], encoding="utf-8") as f:
    manifest = yaml.safe_load(f)["manifest"]

remotes = {
    remote["name"]: remote["url-base"]
    for remote in manifest.get("remotes", [])
}
project = next(
    (p for p in manifest.get("projects", []) if p.get("name") == "zmk"),
    None,
)
if project is None:
    raise SystemExit("[ERROR] No zmk project in west.yml")

url = project.get("url")
if not url:
    url = f'{remotes[project["remote"]]}/zmk'

print(f'{url}\t{project["revision"]}')
PY
)

IFS=$'\t' read -r ZMK_URL ZMK_REVISION <<< "${ZMK_PROJECT}"

if [ "$DO_UPDATE" = true ]; then
    echo "Update workspace ZMK to ${ZMK_REVISION}..."
    git -C "${ZMK_DIR}" fetch "${ZMK_URL}" "${ZMK_REVISION}"
    git -C "${ZMK_DIR}" checkout --detach FETCH_HEAD
fi

echo "Update manifest path..."
west config manifest.path "${CONFIG_NAME}"

if [ "$DO_UPDATE" = true ]; then
    echo "Update Zephyr..."
    west update zephyr
else
    echo "Skip west update"
fi

cd "${ZMK_DIR}/app"

SDK_VER_FILE="${ZMK_DIR}/zephyr/SDK_VERSION"
if [ -f "${SDK_VER_FILE}" ]; then
    SDK_VERSION=$(cat "${SDK_VER_FILE}" | tr -d '[:space:]')
    export ZEPHYR_SDK_INSTALL_DIR="${ZDK_BASE_PATH}/zephyr-sdk-${SDK_VERSION}"
    export ZEPHYR_TOOLCHAIN_VARIANT=zephyr
    echo "Use Zephyr SDK Version: ${SDK_VERSION}"
else
    echo "Not found SDK_VERSION. Build with default envirionment"
fi

EXTRA_MODULES_ARG=""
if [ -n "${EXTRA_MODS_STR}" ]; then
    EXTRA_MODULES_ARG="-DZMK_EXTRA_MODULES=${EXTRA_MODS_STR}"
fi

echo "Read build target from build.yaml..."
BUILD_MATRIX=$(python3 -c "
import yaml
with open('${BUILD_YAML_PATH}', 'r') as f:
    content = yaml.safe_load(f) or {}
    include_list = content.get('include', [])
    for item in include_list:
        board = item.get('board', '')
        shield = item.get('shield', '')
        snippet = item.get('snippet', '')
        c_args = item.get('cmake-args', '')
        if isinstance(c_args, list):
            c_args = ' '.join(c_args)
        if board:
            print(f\"{board},{shield},{snippet},{c_args}\")
" 2>/dev/null || true)

if [ -z "${BUILD_MATRIX}" ]; then
    echo "[ERROR] Not found build target"
    exit 1
fi

while IFS=',' read -r tgt_board tgt_shield tgt_snippet tgt_c_args; do
    [ -z "${tgt_board}" ] && continue

    echo "Building: Board=[${tgt_board}] / Shield=[${tgt_shield}] / Snippet=[${tgt_snippet}]"

    SHIELD_FIRST_NAME=${tgt_shield%% *}
    OUTPUT_DIR_NAME="${SHIELD_FIRST_NAME:-$tgt_board}"
    DIR_ARG="-d build/${OUTPUT_DIR_NAME}"

    BUILD_CMD="west build -p always ${DIR_ARG} -b ${tgt_board} -S ${tgt_snippet}"

    SHIELD_ARG=""
    if [ -n "${tgt_shield}" ]; then
        SHIELD_ARG="-DSHIELD=\"${tgt_shield}\""
    fi

    ${BUILD_CMD} -- -DBOARD_ROOT="${BOARD_DIR}" -DSHIELD="${tgt_shield}" -DZMK_CONFIG="${CONFIG_DIR}" ${tgt_c_args} ${EXTRA_MODULES_ARG}

done <<< "${BUILD_MATRIX}"

echo "Completed"
