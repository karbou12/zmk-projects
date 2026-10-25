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

MODULES_RAW=$(python3 - "${WEST_YML}" <<'PY'
import sys
import yaml

with open(sys.argv[1], encoding="utf-8") as f:
    data = yaml.safe_load(f) or {}
manifest = data.get("manifest", {})
projects = manifest.get("projects", [])
remotes = {
    remote["name"]: remote.get("url-base", "")
    for remote in manifest.get("remotes", [])
}

for project in projects:
    name = project.get("name")
    if name in ("zmk", "zephyr"):
        continue
    remote_name = project.get("remote")
    url = project.get("url", "")
    if remote_name in remotes and not url:
        url = f"{remotes[remote_name]}/{name}"
    revision = project.get("revision", "main")
    print(f"{name},{url},{revision}")
PY
)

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

HAS_ZEPHYR=$(python3 - "${WEST_YML}" <<'PY'
import sys
import yaml

with open(sys.argv[1], encoding="utf-8") as f:
    manifest = yaml.safe_load(f).get("manifest", {})

projects = manifest.get("projects", [])
print("true" if any(project.get("name") == "zephyr" for project in projects) else "false")
PY
)

IFS=$'\t' read -r ZMK_URL ZMK_REVISION <<< "${ZMK_PROJECT}"

if [ "$DO_UPDATE" = true ]; then
    echo "Update workspace ZMK to ${ZMK_REVISION}..."
    git -C "${ZMK_DIR}" fetch "${ZMK_URL}" "${ZMK_REVISION}"
    git -C "${ZMK_DIR}" checkout --detach FETCH_HEAD

    # to updaate zmk
    west config manifest.path app
    west update
    west zephyr-export

    if [ "${HAS_ZEPHYR}" = "true" ]; then
        echo "Update manifest path and Zephyr..."
        west config manifest.path "${CONFIG_NAME}"
        # west update --group-filter="-dev"
        west update zephyr
        west zephyr-export

        # revert manifest.path
        west config manifest.path app
    else
        echo "Skip Zephyr update: no zephyr project in west.yml"
    fi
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

echo "Read build target from build.yaml..."
BUILD_COMMANDS=$(python3 - "${BUILD_YAML_PATH}" "${BOARD_DIR}" "${CONFIG_DIR}" "${EXTRA_MODS_STR}" "${ZMK_DIR}/zephyr" <<'PY'
import shlex
import sys

import yaml

build_yaml, board_dir, config_dir, extra_modules, zephyr_base = sys.argv[1:]
with open(build_yaml, encoding="utf-8") as f:
    content = yaml.safe_load(f) or {}

include_list = content.get("include", [])
if not isinstance(include_list, list):
    raise SystemExit("[ERROR] build.yaml 'include' must be a list")

targets = [item for item in include_list if item.get("board")]
if not targets:
    raise SystemExit("[ERROR] Not found build target")

for item in targets:
    board = item["board"]
    shield = item.get("shield") or ""
    snippet = item.get("snippet") or ""
    cmake_args = item.get("cmake-args") or []

    if isinstance(cmake_args, str):
        cmake_args = shlex.split(cmake_args)
    elif not isinstance(cmake_args, list) or not all(
        isinstance(arg, str) for arg in cmake_args
    ):
        raise SystemExit(
            "[ERROR] build.yaml 'cmake-args' must be a string or a list of strings"
        )

    output_dir = shield.split()[0] if shield else board
    print(
        shlex.join(
            [
                "printf",
                "%s\\n",
                f"Building: Board=[{board}] / Shield=[{shield}] / Snippet=[{snippet}]",
            ]
        )
    )
    command = [
        "west",
        "build",
        "-p",
        "always",
        "-d",
        f"build/{output_dir}",
        "-b",
        board,
    ]
    if snippet:
        command.extend(["-S", snippet])

    command.extend(
        [
            "--",
            f"-DBOARD_ROOT={board_dir}",
            f"-DSNIPPET_ROOT={board_dir}",
            f"-DSHIELD={shield}",
            f"-DZMK_CONFIG={config_dir}",
            *cmake_args,
        ]
    )
    if extra_modules:
        command.append(f"-DZMK_EXTRA_MODULES={extra_modules}")

    print(shlex.join(command))
PY
)

eval "${BUILD_COMMANDS}"

echo "Completed"
