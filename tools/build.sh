#!/usr/bin/env bash

if ((BASH_VERSINFO[0] < 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] < 3))); then
    echo "[ERROR] Bash 4.3 or newer is required" >&2
    exit 1
fi

set -e

WORKFLOW_YML_IN=""
DO_UPDATE=false
DO_PRISTINE=false
DO_QUIET=false
DO_FLASH=false

while [[ $# -gt 0 ]]; do
    case $1 in
        -u|--update)
            DO_UPDATE=true
            shift
            ;;
        -p)
            DO_PRISTINE=true
            shift
            ;;
        -q)
            DO_QUIET=true
            shift
            ;;
        -f)
            DO_FLASH=true
            shift
            ;;
        *)
            if [ -z "$WORKFLOW_YML_IN" ]; then
                WORKFLOW_YML_IN="$1"
            else
                echo "[ERROR] Incorrect argument: $1"
                exit 1
            fi
            shift
            ;;
    esac
done

if [ -z "$WORKFLOW_YML_IN" ]; then
    echo "Usage: $0 [--update] [-p] [-q] [-f] <workflow.yml_path|project_dir_path>"
    echo "  <path> should be relative path from zmk folder."
    echo "  e.g. (build)  : $0 ../config/zmk-config-A/.github/workflows/build.yml"
    echo "  e.g. (project): $0 ../config/zmk-config-A"
    echo "  e.g. (update) : $0 --update ../config/zmk-config-A/.github/workflows/build.yml"
    echo "  -p: run west build with -p always"
    echo "  -q: pass -q to west"
    echo "  -f: flash after building (disabled for projects with multiple build*.yml workflows)"
    exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
WORKSPACE_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
ZMK_DIR="${WORKSPACE_DIR}/zmk"

cd "${ZMK_DIR}"

if [ -d "${WORKFLOW_YML_IN}" ]; then
    PROJECT_DIR="$(cd "${WORKFLOW_YML_IN}" && pwd)"
    shopt -s nullglob
    PROJECT_WORKFLOWS=("${PROJECT_DIR}"/.github/workflows/build*.yml)
    if [ "${#PROJECT_WORKFLOWS[@]}" -eq 0 ]; then
        echo "[ERROR] No build*.yml workflows found in ${PROJECT_DIR}/.github/workflows" >&2
        exit 1
    fi

    if [ "${DO_FLASH}" = true ] && [ "${#PROJECT_WORKFLOWS[@]}" -gt 1 ]; then
        echo "[WARNING] -f is ignored because multiple build*.yml workflows were found in ${PROJECT_DIR}/.github/workflows" >&2
        DO_FLASH=false
    fi

    FORWARDED_ARGS=()
    if [ "${DO_UPDATE}" = true ]; then
        FORWARDED_ARGS+=(--update)
    fi
    if [ "${DO_PRISTINE}" = true ]; then
        FORWARDED_ARGS+=(-p)
    fi
    if [ "${DO_QUIET}" = true ]; then
        FORWARDED_ARGS+=(-q)
    fi
    if [ "${DO_FLASH}" = true ]; then
        FORWARDED_ARGS+=(-f)
    fi

    for workflow_path in "${PROJECT_WORKFLOWS[@]}"; do
        workflow_name="$(basename "${workflow_path}")"
        workflow_input="${WORKFLOW_YML_IN%/}/.github/workflows/${workflow_name}"
        printf '\n================================================================================\n'
        printf 'Processing workflow: %s\n' "${workflow_name}"
        "${SCRIPT_DIR}/build.sh" "${FORWARDED_ARGS[@]}" "${workflow_input}"
    done
    exit 0
fi

WORKFLOW_YML_PATH="$(cd "$(dirname "${WORKFLOW_YML_IN}")" && pwd)/$(basename "${WORKFLOW_YML_IN}")"
if [ ! -f "${WORKFLOW_YML_PATH}" ]; then
    echo "[ERROR] Not found workflow: ${WORKFLOW_YML_PATH}" >&2
    exit 1
fi

WORKFLOW_DIR="$(dirname "${WORKFLOW_YML_PATH}")"
if [ "$(basename "${WORKFLOW_DIR}")" != "workflows" ] ||
    [ "$(basename "$(dirname "${WORKFLOW_DIR}")")" != ".github" ]; then
    echo "[ERROR] Workflow must be located in a .github/workflows directory: ${WORKFLOW_YML_PATH}" >&2
    exit 1
fi
CONFIG_REPO_DIR="$(cd "${WORKFLOW_DIR}/../.." && pwd)"
MODULES_DIR="${WORKSPACE_DIR}/modules"
SDK_BASE_PATH="${WORKSPACE_DIR}/zephyr-sdk"

if ! command -v yq >/dev/null 2>&1; then
    echo "[ERROR] mikefarah/yq v4 is required to parse YAML" >&2
    exit 1
fi

YQ_VERSION=$(yq --version 2>&1)
if [[ "${YQ_VERSION}" != *"https://github.com/mikefarah/yq/"* ]] ||
    [[ ! "${YQ_VERSION}" =~ version[[:space:]]v?4\. ]]; then
    echo "[ERROR] Expected mikefarah/yq v4; found: ${YQ_VERSION}" >&2
    exit 1
fi

CONFIG_PATH_TAG=$(yq -r '.jobs.build.with.config_path | tag' "${WORKFLOW_YML_PATH}")
case "${CONFIG_PATH_TAG}" in
    "!!null")
        CONFIG_PATH="config"
        ;;
    "!!str")
        CONFIG_PATH=$(yq -r '.jobs.build.with.config_path' "${WORKFLOW_YML_PATH}")
        ;;
    *)
        echo "[ERROR] Workflow 'jobs.build.with.config_path' must be a string" >&2
        exit 1
        ;;
esac
if [ -z "${CONFIG_PATH}" ]; then
    echo "[ERROR] Workflow 'jobs.build.with.config_path' must not be empty" >&2
    exit 1
fi

BUILD_MATRIX_PATH_TAG=$(yq -r '.jobs.build.with.build_matrix_path | tag' "${WORKFLOW_YML_PATH}")
case "${BUILD_MATRIX_PATH_TAG}" in
    "!!null")
        BUILD_MATRIX_PATH="build.yaml"
        ;;
    "!!str")
        BUILD_MATRIX_PATH=$(yq -r '.jobs.build.with.build_matrix_path' "${WORKFLOW_YML_PATH}")
        ;;
    *)
        echo "[ERROR] Workflow 'jobs.build.with.build_matrix_path' must be a string" >&2
        exit 1
        ;;
esac
if [ -z "${BUILD_MATRIX_PATH}" ]; then
    echo "[ERROR] Workflow 'jobs.build.with.build_matrix_path' must not be empty" >&2
    exit 1
fi

if [[ "${CONFIG_PATH}" = /* ]]; then
    CONFIG_DIR="${CONFIG_PATH}"
    CONFIG_NAME="${CONFIG_PATH}"
else
    CONFIG_DIR="${CONFIG_REPO_DIR}/${CONFIG_PATH}"
    CONFIG_NAME="$(dirname "${WORKFLOW_YML_IN}")/../../${CONFIG_PATH}"
fi
if [ ! -d "${CONFIG_DIR}" ]; then
    echo "[ERROR] Not found config directory: ${CONFIG_DIR}" >&2
    exit 1
fi
CONFIG_DIR="$(cd "${CONFIG_DIR}" && pwd)"
BOARD_DIR="$(cd "${CONFIG_DIR}/.." && pwd)"

if [[ "${BUILD_MATRIX_PATH}" = /* ]]; then
    BUILD_YAML_PATH="${BUILD_MATRIX_PATH}"
else
    BUILD_YAML_PATH="${CONFIG_REPO_DIR}/${BUILD_MATRIX_PATH}"
fi
if [ ! -f "${BUILD_YAML_PATH}" ]; then
    echo "[ERROR] Not found build matrix: ${BUILD_YAML_PATH}" >&2
    exit 1
fi
BUILD_YAML_PATH="$(cd "$(dirname "${BUILD_YAML_PATH}")" && pwd)/$(basename "${BUILD_YAML_PATH}")"

WEST_YML="${CONFIG_DIR}/west.yml"
if [ ! -f "${WEST_YML}" ]; then
    echo "[ERROR] Not found: ${WEST_YML}"
    exit 1
fi

if [ "$DO_UPDATE" = true ]; then
    echo "Analyzing west.yml..."
fi

read_manifest_projects() {
    yq -r '
        (.manifest // {}) as $manifest |
        ($manifest.projects // [])[] |
        . as $project |
        select($project.name != "zmk" and $project.name != "zephyr") |
        [
            $project.name,
            (
                if ($project.url // "") != "" then
                    $project.url
                else
                    (
                        ([
                            $manifest.remotes[] |
                            select(.name == ($project.remote // $manifest.defaults.remote)) |
                            ."url-base"
                        ][0] // "") +
                        "/" +
                        ($project."repo-path" // $project.name)
                    )
                end
            ),
            ($project.revision // $manifest.defaults.revision // "main"),
            (if $project.import == true then "true" else "false" end)
        ] | @tsv
    ' "$1"
}

EXTRA_MODS_STR=""
mkdir -p "${MODULES_DIR}"

MODULES_RAW=$(read_manifest_projects "${WEST_YML}")
MODULE_QUEUE=()
while IFS= read -r module; do
    [ -n "${module}" ] && MODULE_QUEUE+=("${module}")
done <<< "${MODULES_RAW}"

SEEN_MODULES=()
for ((module_index = 0; module_index < ${#MODULE_QUEUE[@]}; module_index++)); do
    IFS=$'\t' read -r mod_name mod_url mod_rev mod_import <<< "${MODULE_QUEUE[module_index]}"
    [ -z "${mod_name}" ] && continue
    if [ "${mod_name}" = "null" ] || [ -z "${mod_url}" ] || [[ "${mod_url}" == /* ]]; then
        echo "[ERROR] Cannot resolve URL for project '${mod_name}' in west manifest" >&2
        exit 1
    fi

    MODULE_SEEN=false
    for seen_module in "${SEEN_MODULES[@]}"; do
        if [ "${seen_module}" = "${mod_name}" ]; then
            MODULE_SEEN=true
            break
        fi
    done
    if [ "${MODULE_SEEN}" = true ]; then
        continue
    fi
    SEEN_MODULES+=("${mod_name}")

    TARGET_MOD_PATH="${MODULES_DIR}/${mod_name}"

    if [ "$DO_UPDATE" = true ]; then
        if [ -d "${TARGET_MOD_PATH}" ]; then
            echo "  Found ${mod_name}"
            (cd "${TARGET_MOD_PATH}" && git switch "${mod_rev}")
        else
            echo "  Clone ${mod_name}..."
            git clone "${mod_url}" "${TARGET_MOD_PATH}"
            (cd "${TARGET_MOD_PATH}" && git checkout "${mod_rev}")
        fi
    fi

    EXTRA_MODS_STR="${EXTRA_MODS_STR:+$EXTRA_MODS_STR;}${TARGET_MOD_PATH}"

    if [ "${mod_import}" = "true" ]; then
        IMPORT_WEST_YML="${TARGET_MOD_PATH}/west.yml"
        if [ ! -f "${IMPORT_WEST_YML}" ]; then
            echo "[ERROR] Imported manifest not found: ${IMPORT_WEST_YML}" >&2
            exit 1
        fi
        IMPORTED_MODULES=$(read_manifest_projects "${IMPORT_WEST_YML}")
        while IFS= read -r module; do
            [ -n "${module}" ] && MODULE_QUEUE+=("${module}")
        done <<< "${IMPORTED_MODULES}"
    fi
done

LOCAL_MODULE_DIR="${BOARD_DIR}"
LOCAL_MODULE_YML="${LOCAL_MODULE_DIR}/zephyr/module.yml"
if [ -f "${LOCAL_MODULE_YML}" ]; then
    LOCAL_MODULE_BUILD_TAG=$(yq -r '.build | tag' "${LOCAL_MODULE_YML}")
    if [[ "${LOCAL_MODULE_BUILD_TAG}" != "!!map" && "${LOCAL_MODULE_BUILD_TAG}" != "!!null" ]]; then
        echo "[ERROR] Invalid 'build' section in ${LOCAL_MODULE_YML}" >&2
        exit 1
    fi
    LOCAL_MODULE_HAS_CMAKE=$(yq -r '(.build // {}) | has("cmake")' "${LOCAL_MODULE_YML}")

    if [ "${LOCAL_MODULE_HAS_CMAKE}" = "true" ]; then
        LOCAL_MODULE_FOUND=false
        IFS=';' read -r -a EXTRA_MODULE_PATHS <<< "${EXTRA_MODS_STR}"
        for module_path in "${EXTRA_MODULE_PATHS[@]}"; do
            if [ "${module_path}" = "${LOCAL_MODULE_DIR}" ]; then
                LOCAL_MODULE_FOUND=true
                break
            fi
        done

        if [ "${LOCAL_MODULE_FOUND}" = false ]; then
            EXTRA_MODS_STR="${EXTRA_MODS_STR:+${EXTRA_MODS_STR};}${LOCAL_MODULE_DIR}"
        fi
    fi
fi

ZMK_PROJECT_COUNT=$(yq -r '[.manifest.projects[] | select(.name == "zmk")] | length' "${WEST_YML}")
if [ "${ZMK_PROJECT_COUNT}" -ne 1 ]; then
    echo "[ERROR] Expected exactly one zmk project in ${WEST_YML}" >&2
    exit 1
fi

ZMK_PROJECT=$(yq -r '
    .manifest as $manifest |
    $manifest.projects[] |
    . as $project |
    select($project.name == "zmk") |
    [
        (
            if ($project.url // "") != "" then
                $project.url
            else
                (
                    ([
                        $manifest.remotes[] |
                        select(.name == ($project.remote // $manifest.defaults.remote)) |
                        ."url-base"
                    ][0] // "") +
                    "/zmk"
                )
            end
        ),
        ($project.revision // $manifest.defaults.revision // "main")
    ] | @tsv
' "${WEST_YML}")

IFS=$'\t' read -r ZMK_URL ZMK_REVISION <<< "${ZMK_PROJECT}"
if [ -z "${ZMK_URL}" ] || [ -z "${ZMK_REVISION}" ]; then
    echo "[ERROR] Cannot resolve ZMK URL or revision from ${WEST_YML}" >&2
    exit 1
fi

HAS_ZEPHYR=$(yq -r '
    [.manifest.projects[].name == "zephyr"] | any
' "${WEST_YML}")

case "${ZMK_REVISION}" in
    v0.3-branch|v0.3|v0.3.0)
        VENV_DIR="${ZMK_DIR}/.venv_v0.3"
        ;;
    *)
        VENV_DIR="${ZMK_DIR}/.venv"
        ;;
esac

if [ "${VIRTUAL_ENV:-}" != "${VENV_DIR}" ]; then
    if [ -n "${VIRTUAL_ENV:-}" ]; then
        OLD_VENV_BIN="${VIRTUAL_ENV%/}/bin"
        IFS=: read -r -a PATH_ENTRIES <<< "${PATH}"
        FILTERED_PATH_ENTRIES=()

        for path_entry in "${PATH_ENTRIES[@]}"; do
            if [ "${path_entry}" != "${OLD_VENV_BIN}" ]; then
                FILTERED_PATH_ENTRIES+=("${path_entry}")
            fi
        done

        PATH="$(IFS=:; printf '%s' "${FILTERED_PATH_ENTRIES[*]}")"
        export PATH
    fi

    unset VIRTUAL_ENV
    echo "Activate ${VENV_DIR}"
    source "${VENV_DIR}/bin/activate"
fi

if [ "$DO_UPDATE" = true ]; then
    echo "Update workspace ZMK to ${ZMK_REVISION}..."
    git -C "${ZMK_DIR}" fetch "${ZMK_URL}" "${ZMK_REVISION}"
    git -C "${ZMK_DIR}" checkout --detach FETCH_HEAD

    # to updaate zmk
    echo '--------------------------------------------------------------------------------'
    west config manifest.path app
    west update
    # west zephyr-export

    if [ "${HAS_ZEPHYR}" = "true" ]; then
        echo '--------------------------------------------------------------------------------'
        echo "Update manifest path and Zephyr..."
        west config manifest.path "${CONFIG_NAME}"
        # west update --group-filter="-dev"
        west update zephyr
        # west zephyr-export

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
else
    echo "Not found SDK_VERSION. Build with default envirionment"
    SDK_VERSION=0.16.3
fi
export ZEPHYR_SDK_INSTALL_DIR="${SDK_BASE_PATH}/zephyr-sdk-${SDK_VERSION}"
export ZEPHYR_TOOLCHAIN_VARIANT=zephyr
echo "Use Zephyr SDK Version: ${SDK_VERSION}"

split_shell_words() {
    local -n output_words="$1"
    local input_words="$2"
    local quote=""
    local token=""
    local char=""
    local char_index
    local next_char
    local escaped=false
    local token_started=false

    output_words=()

    for ((char_index = 0; char_index < ${#input_words}; char_index++)); do
        char="${input_words:char_index:1}"

        if [ "${escaped}" = true ]; then
            token+="${char}"
            escaped=false
            token_started=true
            continue
        fi

        if [ -n "${quote}" ]; then
            if [ "${char}" = "${quote}" ]; then
                quote=""
            elif [ "${char}" = "\\" ] && [ "${quote}" = '"' ]; then
                if ((char_index + 1 < ${#input_words})); then
                    next_char="${input_words:char_index+1:1}"
                    if [ "${next_char}" = '"' ] || [ "${next_char}" = "\\" ]; then
                        char_index=$((char_index + 1))
                        token+="${next_char}"
                    else
                        token+="${char}"
                    fi
                else
                    escaped=true
                fi
            else
                token+="${char}"
            fi
            token_started=true
            continue
        fi

        case "${char}" in
            "'"|'"')
                quote="${char}"
                token_started=true
                ;;
            "\\")
                escaped=true
                token_started=true
                ;;
            *)
                if [[ "${char}" == [[:space:]] ]]; then
                    if [ "${token_started}" = true ]; then
                        output_words+=("${token}")
                        token=""
                        token_started=false
                    fi
                else
                    token+="${char}"
                    token_started=true
                fi
                ;;
        esac
    done

    if [ "${escaped}" = true ] || [ -n "${quote}" ]; then
        echo "[ERROR] Invalid quoting in build.yaml cmake-args" >&2
        return 1
    fi

    if [ "${token_started}" = true ]; then
        output_words+=("${token}")
    fi
}

flash_firmware() {
    local firmware_count="${#FIRMWARE_BUILD_DIRS[@]}"
    local selected_index=0
    local selection
    local index
    local seconds=10
    local BOOTLOADER_FOUND=false
    local BOOTLOADER_DIRS=(
        "/Volumes/NO NAME"
        "/Volumes/XIAO-SENSE"
    )

    if [ "${firmware_count}" -eq 0 ]; then
        echo "[ERROR] No firmware build is available to flash" >&2
        return 1
    fi

    if [ "${firmware_count}" -gt 1 ]; then
        echo "Select firmware to flash:"
        for ((index = 0; index < firmware_count; index++)); do
            printf '  %d) %s (%s)\n' \
                "$((index + 1))" \
                "${FIRMWARE_LABELS[index]}" \
                "${FIRMWARE_BUILD_DIRS[index]}"
        done

        while true; do
            printf 'Enter a number, or q to quit: '
            if ! IFS= read -r selection; then
                echo
                echo "Flash cancelled."
                return 0
            fi

            case "${selection}" in
                q|Q)
                    echo "Flash cancelled."
                    return 0
                    ;;
            esac

            if [[ "${selection}" =~ ^[0-9]+$ ]]; then
                selected_index=$((10#${selection} - 1))
                if [ "${selected_index}" -ge 0 ] && [ "${selected_index}" -lt "${firmware_count}" ]; then
                    break
                fi
            fi
            echo "Invalid selection. Choose a listed number or q."
        done
    fi

    printf 'Selected firmware: %s (%s)\n' \
        "${FIRMWARE_LABELS[selected_index]}" \
        "${FIRMWARE_BUILD_DIRS[selected_index]}"

    while [ "${seconds}" -gt 0 ]; do
        printf 'Please set bootloader mode within %d sec...\r' "${seconds}"
        for bootloader_dir in "${BOOTLOADER_DIRS[@]}"; do
            if [ -e "${bootloader_dir}" ]; then
                BOOTLOADER_FOUND=true
                break
            fi
        done
        [ "${BOOTLOADER_FOUND}" = true ] && break
        sleep 1
        ((seconds--))
    done

    echo
    if [ "${BOOTLOADER_FOUND}" = true ]; then
        if [ "${DO_QUIET}" = true ]; then
            west -q flash -d "${FIRMWARE_BUILD_DIRS[selected_index]}"
        else
            west flash -d "${FIRMWARE_BUILD_DIRS[selected_index]}"
        fi
    else
        echo "[ERROR] Not found: ${BOOTLOADER_DIRS[*]}" >&2
        return 1
    fi
}

echo "Read build target from build.yaml..."
BUILD_INCLUDE_TAG=$(yq -r '.include | tag' "${BUILD_YAML_PATH}")
if [ "${BUILD_INCLUDE_TAG}" != "!!seq" ]; then
    echo "[ERROR] build.yaml 'include' must be a list" >&2
    exit 1
fi

BUILD_TARGET_COUNT=$(yq -r '.include | length' "${BUILD_YAML_PATH}")
BUILD_TARGET_FOUND=false
FIRMWARE_BUILD_DIRS=()
FIRMWARE_LABELS=()

for ((target_index = 0; target_index < BUILD_TARGET_COUNT; target_index++)); do
    TARGET_EXPR=".include[${target_index}]"
    TARGET_BOARD=$(yq -r "${TARGET_EXPR}.board // \"\"" "${BUILD_YAML_PATH}")
    [ -z "${TARGET_BOARD}" ] && continue
    BUILD_TARGET_FOUND=true

    TARGET_SHIELD=$(yq -r "${TARGET_EXPR}.shield // \"\"" "${BUILD_YAML_PATH}")
    TARGET_SNIPPET=$(yq -r "${TARGET_EXPR}.snippet // \"\"" "${BUILD_YAML_PATH}")
    TARGET_ARTIFACT_NAME=$(yq -r "${TARGET_EXPR}[\"artifact-name\"] // \"\"" "${BUILD_YAML_PATH}")
    TARGET_CMAKE_ARGS_TAG=$(yq -r "${TARGET_EXPR}[\"cmake-args\"] | tag" "${BUILD_YAML_PATH}")
    TARGET_CMAKE_ARGS=()

    case "${TARGET_CMAKE_ARGS_TAG}" in
        "!!null")
            ;;
        "!!str")
            TARGET_CMAKE_ARGS_TEXT=$(yq -r "${TARGET_EXPR}[\"cmake-args\"]" "${BUILD_YAML_PATH}")
            split_shell_words TARGET_CMAKE_ARGS "${TARGET_CMAKE_ARGS_TEXT}"
            ;;
        "!!seq")
            TARGET_CMAKE_ARGS_COUNT=$(yq -r "${TARGET_EXPR}[\"cmake-args\"] | length" "${BUILD_YAML_PATH}")
            for ((arg_index = 0; arg_index < TARGET_CMAKE_ARGS_COUNT; arg_index++)); do
                TARGET_CMAKE_ARG_TAG=$(yq -r "${TARGET_EXPR}[\"cmake-args\"][${arg_index}] | tag" "${BUILD_YAML_PATH}")
                if [ "${TARGET_CMAKE_ARG_TAG}" != "!!str" ]; then
                    echo "[ERROR] build.yaml 'cmake-args' list items must be strings" >&2
                    exit 1
                fi
                TARGET_CMAKE_ARGS+=("$(yq -r "${TARGET_EXPR}[\"cmake-args\"][${arg_index}]" "${BUILD_YAML_PATH}")")
            done
            ;;
        *)
            echo "[ERROR] build.yaml 'cmake-args' must be a string or a list of strings" >&2
            exit 1
            ;;
    esac

    if [ -n "${TARGET_ARTIFACT_NAME}" ]; then
        OUTPUT_DIR="${TARGET_ARTIFACT_NAME}"
    elif [ -n "${TARGET_SHIELD}" ]; then
        read -r OUTPUT_DIR _ <<< "${TARGET_SHIELD}"
    else
        OUTPUT_DIR="${TARGET_BOARD}"
    fi

    printf 'Building: Board=[%s] / Shield=[%s] / Snippet=[%s]\n' \
        "${TARGET_BOARD}" "${TARGET_SHIELD}" "${TARGET_SNIPPET}"

    BUILD_COMMAND=(west)
    if [ "${DO_QUIET}" = true ]; then
        BUILD_COMMAND+=(-q)
    fi
    BUILD_COMMAND+=(build)
    if [ "${DO_PRISTINE}" = true ]; then
        BUILD_COMMAND+=(-p always)
    fi
    BUILD_COMMAND+=(-d "build/${OUTPUT_DIR}" -b "${TARGET_BOARD}")
    if [ -n "${TARGET_SNIPPET}" ]; then
        BUILD_COMMAND+=(-S "${TARGET_SNIPPET}")
    fi

    BUILD_COMMAND+=(
        --
        "-DBOARD_ROOT=${BOARD_DIR}"
        "-DSNIPPET_ROOT=${BOARD_DIR}"
        "-DDTS_ROOT=${BOARD_DIR}"
        "-DSHIELD=${TARGET_SHIELD}"
        "-DZMK_CONFIG=${CONFIG_DIR}"
        "${TARGET_CMAKE_ARGS[@]}"
    )
    if [ -n "${EXTRA_MODS_STR}" ]; then
        BUILD_COMMAND+=("-DZMK_EXTRA_MODULES=${EXTRA_MODS_STR}")
    fi

    echo '--------------------------------------------------------------------------------'
    "${BUILD_COMMAND[@]}"

    if [ "${DO_FLASH}" = true ]; then
        BUILD_OUTPUT_DIR="build/${OUTPUT_DIR}"
        FIRMWARE_ALREADY_ADDED=false
        for existing_build_dir in "${FIRMWARE_BUILD_DIRS[@]}"; do
            if [ "${existing_build_dir}" = "${BUILD_OUTPUT_DIR}" ]; then
                FIRMWARE_ALREADY_ADDED=true
                break
            fi
        done
        if [ "${FIRMWARE_ALREADY_ADDED}" = false ]; then
            FIRMWARE_BUILD_DIRS+=("${BUILD_OUTPUT_DIR}")
            FIRMWARE_LABELS+=("${TARGET_ARTIFACT_NAME:-${TARGET_SHIELD:-${TARGET_BOARD}}}")
        fi
    fi
done

if [ "${BUILD_TARGET_FOUND}" = false ]; then
    echo "[ERROR] Not found build target" >&2
    exit 1
fi

if [ "${DO_FLASH}" = true ]; then
    flash_firmware
fi

echo "Completed"
