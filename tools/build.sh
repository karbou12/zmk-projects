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
DO_ALL=false
DO_KEEP_DESCENDANTS=false
SELECT_ALL_TARGETS=false
MENU_SELECTION=""

select_menu_item() {
    local title="$1"
    shift
    local -a menu_items=("$@")
    local selection
    local selected_index
    local index

    echo "${title}"
    for ((index = 0; index < ${#menu_items[@]}; index++)); do
        printf '  %d) %s\n' "$((index + 1))" "${menu_items[index]}"
    done

    while true; do
        printf 'Enter a number, a for all, or q to quit: '
        if ! IFS= read -r selection; then
            echo
            echo "Selection cancelled."
            MENU_SELECTION=quit
            return
        fi

        case "${selection}" in
            a|A)
                MENU_SELECTION=all
                return
                ;;
            q|Q)
                echo "Selection cancelled."
                MENU_SELECTION=quit
                return
                ;;
        esac

        if [[ "${selection}" =~ ^[0-9]+$ ]]; then
            selected_index=$((10#${selection} - 1))
            if [ "${selected_index}" -ge 0 ] && [ "${selected_index}" -lt "${#menu_items[@]}" ]; then
                MENU_SELECTION="${selected_index}"
                return
            fi
        fi

        echo "Invalid selection. Choose a listed number, a, or q."
    done
}

show_help() {
    cat <<EOF
Usage: $0 [options] <workflow.yml_path|project_dir_path>

Options:
  -h, --help       Show this help message and exit.
  -u, --update     Create or update the Zephyr virtual environment and workspace
                   dependencies before building.
  -a, --all        Build all workflows and firmware targets without selection
                   prompts.
  -p, --pristine   Run west build with -p always for a pristine build.
  -q, --quiet      Pass -q to west and silence SDK download progress.
  -f, --flash      Flash firmware after building. Ignored when all workflows in
                   a multi-workflow project directory are selected.
  -k, --keep-descendants
                   Keep checked-out branches that descend from the requested
                   manifest revision while updating. Ignored without -u.

For multiple workflows or firmware targets, choose a number to select one,
'a' to build all, or 'q' to quit. Use -a to build all without prompting.
The path should be relative to the zmk-projects folder.

Examples:
  $0 config/zmk-config-A/.github/workflows/build.yml
  $0 --update config/zmk-config-A
  $0 --pristine --quiet --flash config/zmk-config-A/.github/workflows/build.yml
EOF
}

while [[ $# -gt 0 ]]; do
    case $1 in
        -h|--help)
            show_help
            exit 0
            ;;
        -u|--update)
            DO_UPDATE=true
            shift
            ;;
        -a|--all)
            DO_ALL=true
            shift
            ;;
        -p|--pristine)
            DO_PRISTINE=true
            shift
            ;;
        -q|--quiet)
            DO_QUIET=true
            shift
            ;;
        -f|--flash)
            DO_FLASH=true
            shift
            ;;
        -k|--keep-descendants)
            DO_KEEP_DESCENDANTS=true
            shift
            ;;
        --)
            shift
            while [[ $# -gt 0 ]]; do
                if [ -z "$WORKFLOW_YML_IN" ]; then
                    WORKFLOW_YML_IN="$1"
                else
                    echo "[ERROR] Incorrect argument: $1" >&2
                    show_help >&2
                    exit 2
                fi
                shift
            done
            ;;
        -*)
            echo "[ERROR] Unknown option: $1" >&2
            show_help >&2
            exit 2
            ;;
        *)
            if [ -z "$WORKFLOW_YML_IN" ]; then
                WORKFLOW_YML_IN="$1"
            else
                echo "[ERROR] Incorrect argument: $1" >&2
                show_help >&2
                exit 2
            fi
            shift
            ;;
    esac
done

if [ -z "$WORKFLOW_YML_IN" ]; then
    show_help
    exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
WORKSPACE_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
ZMK_DIR="${WORKSPACE_DIR}/zmk"
WEST_CACHE_DIR="${WORKSPACE_DIR}/.cache/west"
WEST_OFFLINE_MODE=false

if [[ "${WORKFLOW_YML_IN}" != /* ]]; then
    WORKFLOW_YML_IN="${WORKSPACE_DIR}/${WORKFLOW_YML_IN}"
fi

cd "${ZMK_DIR}"

if [ -d "${WORKFLOW_YML_IN}" ]; then
    PROJECT_DIR="$(cd "${WORKFLOW_YML_IN}" && pwd)"
    shopt -s nullglob
    PROJECT_WORKFLOWS=("${PROJECT_DIR}"/.github/workflows/build*.yml)
    if [ "${#PROJECT_WORKFLOWS[@]}" -eq 0 ]; then
        echo "[ERROR] No build*.yml workflows found in ${PROJECT_DIR}/.github/workflows" >&2
        exit 1
    fi

    SELECTED_WORKFLOWS=()
    SELECT_ALL_WORKFLOWS="${DO_ALL}"
    if [ "${#PROJECT_WORKFLOWS[@]}" -gt 1 ] && [ "${DO_ALL}" != true ]; then
        WORKFLOW_LABELS=()
        for workflow_path in "${PROJECT_WORKFLOWS[@]}"; do
            WORKFLOW_LABELS+=("$(basename "${workflow_path}")")
        done

        select_menu_item "Select build workflow:" "${WORKFLOW_LABELS[@]}"
        case "${MENU_SELECTION}" in
            quit)
                exit 0
                ;;
            all)
                SELECT_ALL_WORKFLOWS=true
                SELECTED_WORKFLOWS=("${PROJECT_WORKFLOWS[@]}")
                ;;
            *)
                SELECTED_WORKFLOWS=("${PROJECT_WORKFLOWS[MENU_SELECTION]}")
                ;;
        esac
    else
        SELECTED_WORKFLOWS=("${PROJECT_WORKFLOWS[@]}")
    fi

    if [ "${#PROJECT_WORKFLOWS[@]}" -gt 1 ] &&
        [ "${SELECT_ALL_WORKFLOWS}" = true ] &&
        [ "${DO_FLASH}" = true ]; then
        echo "[WARNING] -f is ignored when all workflows in a project directory are selected." >&2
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
    if [ "${SELECT_ALL_WORKFLOWS}" = true ]; then
        FORWARDED_ARGS+=(--all)
    fi
    if [ "${DO_FLASH}" = true ]; then
        FORWARDED_ARGS+=(-f)
    fi
    if [ "${DO_KEEP_DESCENDANTS}" = true ]; then
        FORWARDED_ARGS+=(-k)
    fi

    for workflow_path in "${SELECTED_WORKFLOWS[@]}"; do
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

relative_path() {
    local source_path target_path relative_path=""
    local common_parts=0
    local index
    local -a source_parts target_parts

    source_path="$(cd "$1" && pwd)"
    target_path="$(cd "$2" && pwd)"
    IFS='/' read -r -a source_parts <<< "${source_path#/}"
    IFS='/' read -r -a target_parts <<< "${target_path#/}"

    while [ "${common_parts}" -lt "${#source_parts[@]}" ] &&
        [ "${common_parts}" -lt "${#target_parts[@]}" ] &&
        [ "${source_parts[common_parts]}" = "${target_parts[common_parts]}" ]; do
        common_parts=$((common_parts + 1))
    done

    for ((index = common_parts; index < ${#source_parts[@]}; index++)); do
        relative_path+="../"
    done
    for ((index = common_parts; index < ${#target_parts[@]}; index++)); do
        relative_path+="${target_parts[index]}/"
    done

    relative_path="${relative_path%/}"
    printf '%s\n' "${relative_path:-.}"
}

if [[ "${CONFIG_PATH}" = /* ]]; then
    CONFIG_DIR="${CONFIG_PATH}"
else
    CONFIG_DIR="${CONFIG_REPO_DIR}/${CONFIG_PATH}"
fi
if [ ! -d "${CONFIG_DIR}" ]; then
    echo "[ERROR] Not found config directory: ${CONFIG_DIR}" >&2
    exit 1
fi
CONFIG_DIR="$(cd "${CONFIG_DIR}" && pwd)"
CONFIG_NAME="$(relative_path "${ZMK_DIR}" "${CONFIG_DIR}")"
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
            ($project.remote // $manifest.defaults.remote // "null"),
            (if $project.import == true then "true" else "false" end)
        ] | @tsv
    ' "$1"
}

EXTRA_MODS_STR=""
mkdir -p "${MODULES_DIR}"

manifest_project_count() {
    YQ_PROJECT_NAME="$2" yq -r '
        [.manifest.projects[] | select(.name == strenv(YQ_PROJECT_NAME))] | length
    ' "$1"
}

read_manifest_project() {
    local manifest_path="$1"
    local project_name="$2"
    local project_count
    local remote_url_base

    project_count=$(manifest_project_count "${manifest_path}" "${project_name}")
    if [ "${project_count}" -ne 1 ]; then
        echo "[ERROR] Expected exactly one '${project_name}' project in ${manifest_path}" >&2
        return 1
    fi

    PROJECT_URL=$(YQ_PROJECT_NAME="${project_name}" yq -r '
        (.manifest // {}) as $manifest |
        $manifest.projects[] |
        select(.name == strenv(YQ_PROJECT_NAME)) |
        (.url // "")
    ' "${manifest_path}")
    PROJECT_REMOTE=$(YQ_PROJECT_NAME="${project_name}" yq -r '
        (.manifest // {}) as $manifest |
        $manifest.projects[] |
        select(.name == strenv(YQ_PROJECT_NAME)) |
        (.remote // $manifest.defaults.remote // "")
    ' "${manifest_path}")
    PROJECT_REVISION=$(YQ_PROJECT_NAME="${project_name}" yq -r '
        (.manifest // {}) as $manifest |
        $manifest.projects[] |
        select(.name == strenv(YQ_PROJECT_NAME)) |
        (.revision // $manifest.defaults.revision // "")
    ' "${manifest_path}")
    PROJECT_PATH=$(YQ_PROJECT_NAME="${project_name}" yq -r '
        (.manifest // {}) as $manifest |
        $manifest.projects[] |
        select(.name == strenv(YQ_PROJECT_NAME)) |
        (.path // .name)
    ' "${manifest_path}")
    PROJECT_REPO_PATH=$(YQ_PROJECT_NAME="${project_name}" yq -r '
        (.manifest // {}) as $manifest |
        $manifest.projects[] |
        select(.name == strenv(YQ_PROJECT_NAME)) |
        (."repo-path" // .name)
    ' "${manifest_path}")

    if [ -z "${PROJECT_URL}" ]; then
        if [ -z "${PROJECT_REMOTE}" ]; then
            echo "[ERROR] Cannot resolve remote or URL for '${project_name}' in ${manifest_path}" >&2
            return 1
        fi

        remote_url_base=$(YQ_REMOTE_NAME="${PROJECT_REMOTE}" yq -r '
            (.manifest.remotes // [])[] |
            select(.name == strenv(YQ_REMOTE_NAME)) |
            ."url-base"
        ' "${manifest_path}")
        if [ -z "${remote_url_base}" ] || [ "${remote_url_base}" = "null" ]; then
            echo "[ERROR] Cannot resolve remote '${PROJECT_REMOTE}' in ${manifest_path}" >&2
            return 1
        fi
        PROJECT_URL="${remote_url_base%/}/${PROJECT_REPO_PATH}"
    fi

    if [ -z "${PROJECT_REVISION}" ] || [ -z "${PROJECT_PATH}" ]; then
        echo "[ERROR] Cannot resolve revision or path for '${project_name}' in ${manifest_path}" >&2
        return 1
    fi
}

normalize_git_url() {
    local url="$1"
    url="${url%/}"
    url="${url%.git}"
    printf '%s' "${url}"
}

find_auto_cache_repo() {
    local project_name="$1"
    local remote_url="$2"
    local info_file
    local cached_url
    local cache_repo
    local -a info_files=("${WEST_CACHE_DIR}/${project_name}"/*.info)

    for info_file in "${info_files[@]}"; do
        [ -f "${info_file}" ] || continue
        cached_url=$(sed -n 's/^- Project Url:[[:space:]]*//p' "${info_file}")
        if [ "$(normalize_git_url "${cached_url}")" = "$(normalize_git_url "${remote_url}")" ]; then
            cache_repo="${info_file%.info}"
            if git --git-dir="${cache_repo}" rev-parse --git-dir >/dev/null 2>&1; then
                printf '%s\n' "${cache_repo}"
                return 0
            fi
        fi
    done

    return 1
}

run_west_update() {
    if [ "${WEST_OFFLINE_MODE}" != true ]; then
        west update "$@"
        return
    fi

    # West refreshes auto-caches before use, so redirect those fetches locally.
    (
        local info_file
        local cached_url
        local cache_repo
        local mapping_count="${GIT_CONFIG_COUNT:-0}"
        local -a info_files=("${WEST_CACHE_DIR}"/*/*.info)

        case "${mapping_count}" in
            '') mapping_count=0 ;;
            *[!0-9]*)
                echo "[ERROR] Invalid GIT_CONFIG_COUNT: ${mapping_count}" >&2
                return 1
                ;;
        esac
        mapping_count=$((10#${mapping_count}))

        for info_file in "${info_files[@]}"; do
            [ -f "${info_file}" ] || continue
            cached_url=$(sed -n 's/^- Project Url:[[:space:]]*//p' "${info_file}")
            [ -n "${cached_url}" ] || continue

            cache_repo="${info_file%.info}"
            if ! git --git-dir="${cache_repo}" rev-parse --git-dir >/dev/null 2>&1; then
                continue
            fi

            export "GIT_CONFIG_KEY_${mapping_count}=url.file://${cache_repo}.insteadOf"
            export "GIT_CONFIG_VALUE_${mapping_count}=${cached_url}"
            mapping_count=$((mapping_count + 1))
        done

        export GIT_CONFIG_COUNT="${mapping_count}"
        echo "[WARNING] Remote unavailable; using matching local West caches for west update." >&2
        west update "$@"
    )
}

should_keep_current_branch() {
    local repo_path="$1"
    local target_sha="$2"
    local current_branch
    local command_status

    KEEP_CURRENT_BRANCH=false
    if [ "${DO_UPDATE}" != true ] || [ "${DO_KEEP_DESCENDANTS}" != true ]; then
        return 0
    fi

    if current_branch=$(git -C "${repo_path}" symbolic-ref --quiet --short HEAD); then
        :
    else
        command_status=$?
        if [ "${command_status}" -eq 1 ]; then
            return 0
        fi
        echo "[ERROR] Cannot determine the current branch in ${repo_path}" >&2
        return "${command_status}"
    fi

    if git -C "${repo_path}" merge-base --is-ancestor "${target_sha}" HEAD; then
        KEEP_CURRENT_BRANCH=true
        echo "Keep ${repo_path} on descendant branch ${current_branch}"
        return 0
    else
        command_status=$?
    fi

    if [ "${command_status}" -eq 1 ]; then
        return 0
    fi

    echo "[ERROR] Cannot check whether ${target_sha} is an ancestor of ${current_branch} in ${repo_path}" >&2
    return "${command_status}"
}

checkout_local_cached_revision() {
    local repo_path="$1"
    local remote_name="$2"
    local remote_url="$3"
    local revision="$4"
    local project_name="${repo_path##*/}"
    local cache_repo
    local cache_remote="${remote_name:-west-cache}"
    local cached_commit
    local target_sha

    WEST_OFFLINE_MODE=true
    echo "[WARNING] Remote unavailable for ${project_name}; checking local checkout and West cache for '${revision}'." >&2

    if git -C "${repo_path}" show-ref --verify --quiet "refs/heads/${revision}"; then
        target_sha=$(git -C "${repo_path}" rev-parse --verify "refs/heads/${revision}^{commit}")
        should_keep_current_branch "${repo_path}" "${target_sha}"
        if [ "${KEEP_CURRENT_BRANCH}" = true ]; then
            return 0
        fi
        git -C "${repo_path}" switch "${revision}"
        return 0
    fi

    if [ -n "${remote_name}" ] &&
        git -C "${repo_path}" show-ref --verify --quiet "refs/remotes/${remote_name}/${revision}"; then
        target_sha=$(git -C "${repo_path}" rev-parse --verify "refs/remotes/${remote_name}/${revision}^{commit}")
        should_keep_current_branch "${repo_path}" "${target_sha}"
        if [ "${KEEP_CURRENT_BRANCH}" = true ]; then
            return 0
        fi
        git -C "${repo_path}" switch --create "${revision}" --track "${remote_name}/${revision}"
        return 0
    fi

    if git -C "${repo_path}" show-ref --verify --quiet "refs/tags/${revision}"; then
        target_sha=$(git -C "${repo_path}" rev-parse --verify "refs/tags/${revision}^{commit}")
        should_keep_current_branch "${repo_path}" "${target_sha}"
        if [ "${KEEP_CURRENT_BRANCH}" = true ]; then
            return 0
        fi
        git -C "${repo_path}" switch --detach "${revision}"
        return 0
    fi

    if target_sha=$(git -C "${repo_path}" rev-parse --verify --quiet "${revision}^{commit}"); then
        should_keep_current_branch "${repo_path}" "${target_sha}"
        if [ "${KEEP_CURRENT_BRANCH}" = true ]; then
            return 0
        fi
        git -C "${repo_path}" switch --detach "${revision}"
        return 0
    fi

    if ! cache_repo=$(find_auto_cache_repo "${project_name}" "${remote_url}"); then
        echo "[ERROR] Revision '${revision}' is not available in the local checkout or matching West cache for ${project_name}" >&2
        return 1
    fi

    if git --git-dir="${cache_repo}" show-ref --verify --quiet "refs/heads/${revision}"; then
        git -C "${repo_path}" fetch "${cache_repo}" \
            "+refs/heads/${revision}:refs/remotes/${cache_remote}/${revision}"
        target_sha=$(git -C "${repo_path}" rev-parse --verify "refs/remotes/${cache_remote}/${revision}^{commit}")
        should_keep_current_branch "${repo_path}" "${target_sha}"
        if [ "${KEEP_CURRENT_BRANCH}" = true ]; then
            return 0
        fi
        if [ -n "${remote_name}" ]; then
            git -C "${repo_path}" switch --create "${revision}" --track "${cache_remote}/${revision}"
        else
            git -C "${repo_path}" switch --create "${revision}" --no-track "${cache_remote}/${revision}"
        fi
        return 0
    fi

    if git --git-dir="${cache_repo}" show-ref --verify --quiet "refs/tags/${revision}"; then
        git -C "${repo_path}" fetch "${cache_repo}" \
            "+refs/tags/${revision}:refs/tags/${revision}"
        target_sha=$(git -C "${repo_path}" rev-parse --verify "refs/tags/${revision}^{commit}")
        should_keep_current_branch "${repo_path}" "${target_sha}"
        if [ "${KEEP_CURRENT_BRANCH}" = true ]; then
            return 0
        fi
        git -C "${repo_path}" switch --detach "${revision}"
        return 0
    fi

    if cached_commit=$(git --git-dir="${cache_repo}" rev-parse --verify --quiet "${revision}^{commit}"); then
        git -C "${repo_path}" fetch "${cache_repo}" "${cached_commit}"
        should_keep_current_branch "${repo_path}" "${cached_commit}"
        if [ "${KEEP_CURRENT_BRANCH}" = true ]; then
            return 0
        fi
        git -C "${repo_path}" switch --detach FETCH_HEAD
        return 0
    fi

    echo "[ERROR] Revision '${revision}' is not available in the matching West cache for ${project_name}" >&2
    return 1
}

ensure_git_remote() {
    local repo_path="$1"
    local remote_name="$2"
    local remote_url="$3"
    local candidate_remote
    local existing_url

    [ -z "${remote_name}" ] && return 0
    if ! git -C "${repo_path}" rev-parse --git-dir >/dev/null 2>&1; then
        echo "[ERROR] Not a Git repository: ${repo_path}" >&2
        return 1
    fi

    ENSURED_REMOTE_NAME="${remote_name}"
    if git -C "${repo_path}" remote get-url "${remote_name}" >/dev/null 2>&1; then
        existing_url=$(git -C "${repo_path}" remote get-url "${remote_name}")
        if [ "$(normalize_git_url "${existing_url}")" != "$(normalize_git_url "${remote_url}")" ]; then
            echo "[ERROR] Git remote '${remote_name}' in ${repo_path} points to ${existing_url}, expected ${remote_url}" >&2
            return 1
        fi
    else
        while IFS= read -r candidate_remote; do
            existing_url=$(git -C "${repo_path}" remote get-url "${candidate_remote}")
            if [ "$(normalize_git_url "${existing_url}")" = "$(normalize_git_url "${remote_url}")" ]; then
                ENSURED_REMOTE_NAME="${candidate_remote}"
                echo "Use existing Git remote ${candidate_remote} for ${repo_path}"
                return 0
            fi
        done < <(git -C "${repo_path}" remote)

        echo "Add Git remote ${remote_name} to ${repo_path}"
        git -C "${repo_path}" remote add "${remote_name}" "${remote_url}"
    fi
}

checkout_manifest_revision() {
    local repo_path="$1"
    local remote_name="$2"
    local remote_url="$3"
    local revision="$4"
    local remote_target
    local branch_ref
    local tag_ref
    local target_sha

    if [ -n "${remote_name}" ]; then
        ensure_git_remote "${repo_path}" "${remote_name}" "${remote_url}"
        remote_name="${ENSURED_REMOTE_NAME}"
    fi
    remote_target="${remote_name:-${remote_url}}"

    if ! branch_ref=$(git -C "${repo_path}" ls-remote --heads "${remote_target}" "refs/heads/${revision}" 2>/dev/null); then
        checkout_local_cached_revision "${repo_path}" "${remote_name}" "${remote_url}" "${revision}"
        return
    fi

    if [ -n "${branch_ref}" ]; then
        if [ -n "${remote_name}" ]; then
            if ! git -C "${repo_path}" fetch "${remote_name}" \
                "+refs/heads/${revision}:refs/remotes/${remote_name}/${revision}"; then
                if ! git -C "${repo_path}" ls-remote "${remote_target}" >/dev/null 2>&1; then
                    checkout_local_cached_revision "${repo_path}" "${remote_name}" "${remote_url}" "${revision}"
                    return
                fi
                return 1
            fi
            target_sha=$(git -C "${repo_path}" rev-parse --verify \
                "refs/remotes/${remote_name}/${revision}^{commit}")
            if git -C "${repo_path}" show-ref --verify --quiet "refs/heads/${revision}"; then
                should_keep_current_branch "${repo_path}" "${target_sha}"
                if [ "${KEEP_CURRENT_BRANCH}" = true ]; then
                    return 0
                fi
                git -C "${repo_path}" switch "${revision}"
                git -C "${repo_path}" merge --ff-only "refs/remotes/${remote_name}/${revision}"
            else
                should_keep_current_branch "${repo_path}" "${target_sha}"
                if [ "${KEEP_CURRENT_BRANCH}" = true ]; then
                    return 0
                fi
                git -C "${repo_path}" switch --create "${revision}" --track \
                    "${remote_name}/${revision}"
            fi
        else
            if ! git -C "${repo_path}" fetch "${remote_target}" "refs/heads/${revision}"; then
                if ! git -C "${repo_path}" ls-remote "${remote_target}" >/dev/null 2>&1; then
                    checkout_local_cached_revision "${repo_path}" "${remote_name}" "${remote_url}" "${revision}"
                    return
                fi
                return 1
            fi
            target_sha=$(git -C "${repo_path}" rev-parse --verify "FETCH_HEAD^{commit}")
            if git -C "${repo_path}" show-ref --verify --quiet "refs/heads/${revision}"; then
                should_keep_current_branch "${repo_path}" "${target_sha}"
                if [ "${KEEP_CURRENT_BRANCH}" = true ]; then
                    return 0
                fi
                git -C "${repo_path}" switch "${revision}"
                git -C "${repo_path}" merge --ff-only FETCH_HEAD
            else
                should_keep_current_branch "${repo_path}" "${target_sha}"
                if [ "${KEEP_CURRENT_BRANCH}" = true ]; then
                    return 0
                fi
                git -C "${repo_path}" switch --create "${revision}" FETCH_HEAD
            fi
        fi
        return
    fi

    if ! tag_ref=$(git -C "${repo_path}" ls-remote --tags "${remote_target}" "refs/tags/${revision}" 2>/dev/null); then
        checkout_local_cached_revision "${repo_path}" "${remote_name}" "${remote_url}" "${revision}"
        return
    fi

    if [ -n "${tag_ref}" ]; then
        if ! git -C "${repo_path}" fetch "${remote_target}" "refs/tags/${revision}"; then
            if ! git -C "${repo_path}" ls-remote "${remote_target}" >/dev/null 2>&1; then
                checkout_local_cached_revision "${repo_path}" "${remote_name}" "${remote_url}" "${revision}"
                return
            fi
            return 1
        fi
        target_sha=$(git -C "${repo_path}" rev-parse --verify "FETCH_HEAD^{commit}")
        should_keep_current_branch "${repo_path}" "${target_sha}"
        if [ "${KEEP_CURRENT_BRANCH}" = true ]; then
            return 0
        fi
        git -C "${repo_path}" switch --detach FETCH_HEAD
        return
    fi

    if ! git -C "${repo_path}" fetch "${remote_target}" "${revision}"; then
        if ! git -C "${repo_path}" ls-remote "${remote_target}" >/dev/null 2>&1; then
            checkout_local_cached_revision "${repo_path}" "${remote_name}" "${remote_url}" "${revision}"
            return
        fi
        return 1
    fi
    target_sha=$(git -C "${repo_path}" rev-parse --verify "FETCH_HEAD^{commit}")
    should_keep_current_branch "${repo_path}" "${target_sha}"
    if [ "${KEEP_CURRENT_BRANCH}" = true ]; then
        return 0
    fi
    git -C "${repo_path}" switch --detach FETCH_HEAD
}

MODULES_RAW=$(read_manifest_projects "${WEST_YML}")
MODULE_QUEUE=()
while IFS= read -r module; do
    [ -n "${module}" ] && MODULE_QUEUE+=("${module}")
done <<< "${MODULES_RAW}"

SEEN_MODULES=()
for ((module_index = 0; module_index < ${#MODULE_QUEUE[@]}; module_index++)); do
    IFS=$'\t' read -r mod_name mod_url mod_rev mod_remote mod_import <<< "${MODULE_QUEUE[module_index]}"
    [ -z "${mod_name}" ] && continue
    if [ "${mod_name}" = "null" ] || [ -z "${mod_url}" ] || [[ "${mod_url}" == /* ]]; then
        echo "[ERROR] Cannot resolve URL for project '${mod_name}' in west manifest" >&2
        exit 1
    fi
    [ "${mod_remote}" = "null" ] && mod_remote=""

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
        else
            echo "  Clone ${mod_name}..."
            git clone "${mod_url}" "${TARGET_MOD_PATH}"
        fi
        checkout_manifest_revision "${TARGET_MOD_PATH}" "${mod_remote}" "${mod_url}" "${mod_rev}"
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

manifest_project_path() {
    local project_path="$1"
    if [[ "${project_path}" = /* ]]; then
        printf '%s' "${project_path}"
    else
        printf '%s/%s' "${ZMK_DIR}" "${project_path}"
    fi
}

read_manifest_project "${WEST_YML}" zmk
ZMK_URL="${PROJECT_URL}"
ZMK_REMOTE="${PROJECT_REMOTE}"
ZMK_REVISION="${PROJECT_REVISION}"

HAS_ZEPHYR=$(yq -r '[.manifest.projects[] | select(.name == "zephyr")] | length' "${WEST_YML}")
if [ "${HAS_ZEPHYR}" -gt 1 ]; then
    echo "[ERROR] Expected at most one zephyr project in ${WEST_YML}" >&2
    exit 1
fi

if [ "${DO_UPDATE}" = true ] &&
    [ -e "${ZMK_DIR}/.west" ] &&
    [ ! -f "${ZMK_DIR}/.west/config" ]; then
    echo "[ERROR] Incomplete West workspace: ${ZMK_DIR}/.west exists without config" >&2
    exit 1
fi

if [ "${DO_UPDATE}" = true ]; then
    ensure_git_remote "${ZMK_DIR}" "${ZMK_REMOTE}" "${ZMK_URL}"
    echo "Update workspace ZMK to ${ZMK_REVISION}..."
    checkout_manifest_revision "${ZMK_DIR}" "${ZMK_REMOTE}" "${ZMK_URL}" "${ZMK_REVISION}"
    if [ "${HAS_ZEPHYR}" -gt 0 ]; then
        ZEPHYR_MANIFEST="${WEST_YML}"
    else
        ZEPHYR_MANIFEST="${ZMK_DIR}/app/west.yml"
    fi
elif [ -f "${ZMK_DIR}/.west/config" ]; then
    ACTIVE_MANIFEST_PATH=$(git config -f "${ZMK_DIR}/.west/config" manifest.path || true)
    ACTIVE_MANIFEST_YML="${ZMK_DIR}/${ACTIVE_MANIFEST_PATH}/west.yml"
    if [ -f "${ACTIVE_MANIFEST_YML}" ] &&
        [ "$(manifest_project_count "${ACTIVE_MANIFEST_YML}" zephyr)" -gt 0 ]; then
        ZEPHYR_MANIFEST="${ACTIVE_MANIFEST_YML}"
    else
        ZEPHYR_MANIFEST="${ZMK_DIR}/app/west.yml"
    fi
else
    echo "[ERROR] West workspace is not initialized in ${ZMK_DIR}; run with -u first" >&2
    exit 1
fi

if [ ! -f "${ZEPHYR_MANIFEST}" ]; then
    echo "[ERROR] Zephyr manifest not found: ${ZEPHYR_MANIFEST}" >&2
    exit 1
fi
read_manifest_project "${ZEPHYR_MANIFEST}" zephyr
ZEPHYR_URL="${PROJECT_URL}"
ZEPHYR_REMOTE="${PROJECT_REMOTE}"
ZEPHYR_REVISION="${PROJECT_REVISION}"
ZEPHYR_DIR=$(manifest_project_path "${PROJECT_PATH}")

if [ "${DO_UPDATE}" = true ] && [ -d "${ZEPHYR_DIR}" ]; then
    ensure_git_remote "${ZEPHYR_DIR}" "${ZEPHYR_REMOTE}" "${ZEPHYR_URL}"
fi

VENV_REVISION="${ZEPHYR_REVISION//\//~}"
VENV_REVISION="${VENV_REVISION//[^a-zA-Z0-9._+-]/_}"
VENV_DIR="${WORKSPACE_DIR}/.cache/venvs/zephyr-${VENV_REVISION}"
VENV_CREATED=false

if [ ! -d "${VENV_DIR}" ]; then
    if [ "${DO_UPDATE}" != true ]; then
        echo "[ERROR] Virtual environment not found for Zephyr revision '${ZEPHYR_REVISION}': ${VENV_DIR}" >&2
        echo "Run this build with -u to create and provision it." >&2
        exit 1
    fi

    echo "Create virtual environment for Zephyr ${ZEPHYR_REVISION}: ${VENV_DIR}"
    mkdir -p "$(dirname "${VENV_DIR}")"
    python3 -m venv "${VENV_DIR}"
    VENV_CREATED=true
fi

if [ ! -f "${VENV_DIR}/bin/activate" ]; then
    echo "[ERROR] Virtual environment is incomplete: ${VENV_DIR}" >&2
    exit 1
fi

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

if [ "${VENV_CREATED}" = true ]; then
    python -m pip install west
fi
if ! command -v west >/dev/null 2>&1; then
    echo "[ERROR] west is not available in ${VENV_DIR}; run with -u to provision the environment" >&2
    exit 1
fi

if [ "${DO_UPDATE}" = true ]; then
    if [ ! -f "${ZMK_DIR}/.west/config" ]; then
        echo "Initialize West workspace from app..."
        (cd "${ZMK_DIR}" && west init -l app)
    fi
fi

if [ "$DO_UPDATE" = true ]; then
    mkdir -p "${WEST_CACHE_DIR}"
    west config --local update.auto-cache "${WEST_CACHE_DIR}"
    west config --local update.narrow true
    WEST_UPDATE_ARGS=()
    if [ "${DO_KEEP_DESCENDANTS}" = true ]; then
        WEST_UPDATE_ARGS+=(-k)
    fi
    echo '--------------------------------------------------------------------------------'
    west config manifest.path app
    run_west_update "${WEST_UPDATE_ARGS[@]}" --fetch-opt=--depth=1

    if [ "${HAS_ZEPHYR}" -gt 0 ]; then
        echo '--------------------------------------------------------------------------------'
        echo "Update manifest path and Zephyr..."
        west config manifest.path "${CONFIG_NAME}"
        run_west_update "${WEST_UPDATE_ARGS[@]}" zephyr --fetch-opt=--depth=1
    fi
    west config manifest.path app
    if [ -d "${ZEPHYR_DIR}" ]; then
        ensure_git_remote "${ZEPHYR_DIR}" "${ZEPHYR_REMOTE}" "${ZEPHYR_URL}"
    fi
else
    echo "Skip west update"
fi

if ! git -C "${ZEPHYR_DIR}" rev-parse --git-dir >/dev/null 2>&1; then
    echo "[ERROR] Zephyr project is not available at ${ZEPHYR_DIR}" >&2
    exit 1
fi

cd "${ZMK_DIR}/app"

ZEPHYR_COMMIT=$(git -C "${ZEPHYR_DIR}" rev-parse HEAD)
VENV_DEPENDENCY_MARKER="${VENV_DIR}/.zephyr-dependencies"
EXPECTED_VENV_DEPENDENCY_MARKER="${ZEPHYR_COMMIT}:pkg-resources-compat-v1"
PREVIOUS_VENV_DEPENDENCY_MARKER=""
if [ -f "${VENV_DEPENDENCY_MARKER}" ]; then
    PREVIOUS_VENV_DEPENDENCY_MARKER=$(<"${VENV_DEPENDENCY_MARKER}")
fi
if [ "${PREVIOUS_VENV_DEPENDENCY_MARKER}" != "${EXPECTED_VENV_DEPENDENCY_MARKER}" ]; then
    if [ "${DO_UPDATE}" != true ]; then
        echo "[ERROR] Virtual environment dependencies do not match Zephyr ${ZEPHYR_COMMIT}" >&2
        echo "Run this build with -u to synchronize them." >&2
        exit 1
    fi

    echo "Export Zephyr and install Python dependencies..."
    west zephyr-export
    ZEPHYR_VERSION_MAJOR=$(awk -F= '
        /^[[:space:]]*VERSION_MAJOR[[:space:]]*=/ {
            gsub(/[[:space:]]/, "", $2)
            print $2
            exit
        }
    ' "${ZEPHYR_DIR}/VERSION")
    if [[ ! "${ZEPHYR_VERSION_MAJOR}" =~ ^[0-9]+$ ]]; then
        echo "[ERROR] Cannot read Zephyr VERSION_MAJOR from ${ZEPHYR_DIR}/VERSION" >&2
        exit 1
    fi

    if ((ZEPHYR_VERSION_MAJOR >= 4)); then
        west packages pip --install
    else
        python -m pip install \
            -r "${ZEPHYR_DIR}/scripts/requirements-base.txt" \
            -r "${ZEPHYR_DIR}/scripts/requirements-extras.txt"
    fi

    # Nanopb still imports pkg_resources, which setuptools 81 and newer removed.
    python -m pip install 'setuptools<81'

    printf '%s\n' "${EXPECTED_VENV_DEPENDENCY_MARKER}" > "${VENV_DEPENDENCY_MARKER}.tmp"
    mv "${VENV_DEPENDENCY_MARKER}.tmp" "${VENV_DEPENDENCY_MARKER}"
fi

SDK_VER_FILE="${ZEPHYR_DIR}/SDK_VERSION"
if [ -f "${SDK_VER_FILE}" ]; then
    SDK_VERSION=$(tr -d '[:space:]' < "${SDK_VER_FILE}")
else
    echo "Not found SDK_VERSION; use fallback version 0.16.3"
    SDK_VERSION=0.16.3
fi
if [[ ! "${SDK_VERSION}" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]]; then
    echo "[ERROR] Invalid SDK version in ${SDK_VER_FILE}: ${SDK_VERSION}" >&2
    exit 1
fi
SDK_INSTALL_DIR="${SDK_BASE_PATH}/zephyr-sdk-${SDK_VERSION}"
if [ "${DO_UPDATE}" = true ] && [ ! -d "${SDK_INSTALL_DIR}" ]; then
    if [ "$(uname -s)" != "Darwin" ]; then
        echo "[ERROR] Automatic Zephyr SDK installation is only supported on macOS" >&2
        exit 1
    fi

    case "$(uname -m)" in
        arm64|aarch64)
            SDK_HOST_ARCH=aarch64
            ;;
        x86_64)
            SDK_HOST_ARCH=x86_64
            ;;
        *)
            echo "[ERROR] Unsupported macOS architecture: $(uname -m)" >&2
            exit 1
            ;;
    esac

    SDK_ARCHIVE="zephyr-sdk-${SDK_VERSION}_macos-${SDK_HOST_ARCH}.tar.xz"
    SDK_RELEASE_URL="https://github.com/zephyrproject-rtos/sdk-ng/releases/download/v${SDK_VERSION}"
    SDK_TEMP_DIR=$(mktemp -d "${WORKSPACE_DIR}/.cache/sdk-install.XXXXXX")
    trap 'rm -rf -- "${SDK_TEMP_DIR}"' EXIT
    CURL_ARGS=(--fail --location --show-error)
    if [ "${DO_QUIET}" = true ]; then
        CURL_ARGS+=(--silent)
    fi
    echo "Download Zephyr SDK ${SDK_VERSION}..."
    curl "${CURL_ARGS[@]}" \
        "${SDK_RELEASE_URL}/${SDK_ARCHIVE}" \
        --output "${SDK_TEMP_DIR}/${SDK_ARCHIVE}"
    curl "${CURL_ARGS[@]}" \
        "${SDK_RELEASE_URL}/sha256.sum" \
        --output "${SDK_TEMP_DIR}/sha256.sum"

    EXPECTED_SHA256=$(awk -v archive="${SDK_ARCHIVE}" '$2 == archive { print $1; exit }' \
        "${SDK_TEMP_DIR}/sha256.sum")
    if [ -n "${EXPECTED_SHA256}" ]; then
        ACTUAL_SHA256=$(shasum -a 256 "${SDK_TEMP_DIR}/${SDK_ARCHIVE}" | awk '{print $1}')
        if [ "${ACTUAL_SHA256}" != "${EXPECTED_SHA256}" ]; then
            echo "[ERROR] SHA-256 checksum mismatch for ${SDK_ARCHIVE}" >&2
            exit 1
        fi
    else
        echo "SHA-256 checksum unavailable; verify with the release MD5 checksum."
        curl "${CURL_ARGS[@]}" \
            "${SDK_RELEASE_URL}/md5.sum" \
            --output "${SDK_TEMP_DIR}/md5.sum"
        EXPECTED_MD5=$(awk -v archive="${SDK_ARCHIVE}" '$2 == archive { print $1; exit }' \
            "${SDK_TEMP_DIR}/md5.sum")
        if [ -z "${EXPECTED_MD5}" ]; then
            echo "[ERROR] No published checksum found for ${SDK_ARCHIVE}" >&2
            exit 1
        fi
        ACTUAL_MD5=$(md5 -q "${SDK_TEMP_DIR}/${SDK_ARCHIVE}")
        if [ "${ACTUAL_MD5}" != "${EXPECTED_MD5}" ]; then
            echo "[ERROR] MD5 checksum mismatch for ${SDK_ARCHIVE}" >&2
            exit 1
        fi
    fi

    tar -xJf "${SDK_TEMP_DIR}/${SDK_ARCHIVE}" -C "${SDK_TEMP_DIR}"
    if [ ! -x "${SDK_TEMP_DIR}/zephyr-sdk-${SDK_VERSION}/setup.sh" ]; then
        echo "[ERROR] SDK archive did not contain setup.sh for version ${SDK_VERSION}" >&2
        exit 1
    fi
    mkdir -p "${SDK_BASE_PATH}"
    mv "${SDK_TEMP_DIR}/zephyr-sdk-${SDK_VERSION}" "${SDK_INSTALL_DIR}"
    if ! "${SDK_INSTALL_DIR}/setup.sh" -c; then
        echo "[ERROR] Zephyr SDK setup failed for ${SDK_VERSION}" >&2
        rm -rf -- "${SDK_INSTALL_DIR}"
        exit 1
    fi
elif [ ! -d "${SDK_INSTALL_DIR}" ]; then
    echo "[ERROR] Zephyr SDK ${SDK_VERSION} is not installed at ${SDK_INSTALL_DIR}" >&2
    echo "Run this build with -u to install it." >&2
    exit 1
fi

if [ ! -x "${SDK_INSTALL_DIR}/setup.sh" ]; then
    echo "[ERROR] Zephyr SDK installation is incomplete: ${SDK_INSTALL_DIR}" >&2
    exit 1
fi

export ZEPHYR_SDK_INSTALL_DIR="${SDK_INSTALL_DIR}"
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
        "/Volumes/DOTMTRX40W"
    )

    if [ "${firmware_count}" -eq 0 ]; then
        echo "[ERROR] No firmware build is available to flash" >&2
        return 1
    fi

    if [ "${firmware_count}" -gt 1 ] || [ "${SELECT_ALL_TARGETS}" = true ]; then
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
TARGET_MENU_INDEXES=()
TARGET_MENU_LABELS=()
TARGET_IS_SELECTED=()

for ((target_index = 0; target_index < BUILD_TARGET_COUNT; target_index++)); do
    TARGET_EXPR=".include[${target_index}]"
    TARGET_BOARD=$(yq -r "${TARGET_EXPR}.board // \"\"" "${BUILD_YAML_PATH}")
    [ -z "${TARGET_BOARD}" ] && continue

    TARGET_SHIELD=$(yq -r "${TARGET_EXPR}.shield // \"\"" "${BUILD_YAML_PATH}")
    TARGET_ARTIFACT_NAME=$(yq -r "${TARGET_EXPR}[\"artifact-name\"] // \"\"" "${BUILD_YAML_PATH}")
    TARGET_MENU_INDEXES+=("${target_index}")
    TARGET_MENU_LABEL="${TARGET_ARTIFACT_NAME:-${TARGET_SHIELD:-${TARGET_BOARD}}} (board=${TARGET_BOARD}"
    if [ -n "${TARGET_SHIELD}" ]; then
        TARGET_MENU_LABEL+=", shield=${TARGET_SHIELD}"
    fi
    TARGET_MENU_LABEL+=")"
    TARGET_MENU_LABELS+=("${TARGET_MENU_LABEL}")
done

if [ "${DO_ALL}" = true ]; then
    SELECT_ALL_TARGETS=true
    for target_index in "${TARGET_MENU_INDEXES[@]}"; do
        TARGET_IS_SELECTED[target_index]=true
    done
elif [ "${#TARGET_MENU_INDEXES[@]}" -le 1 ]; then
    for target_index in "${TARGET_MENU_INDEXES[@]}"; do
        TARGET_IS_SELECTED[target_index]=true
    done
else
    select_menu_item "Select firmware target to build:" "${TARGET_MENU_LABELS[@]}"
    case "${MENU_SELECTION}" in
        quit)
            exit 0
            ;;
        all)
            DO_ALL=true
            SELECT_ALL_TARGETS=true
            for target_index in "${TARGET_MENU_INDEXES[@]}"; do
                TARGET_IS_SELECTED[target_index]=true
            done
            ;;
        *)
            target_index="${TARGET_MENU_INDEXES[MENU_SELECTION]}"
            TARGET_IS_SELECTED[target_index]=true
            ;;
    esac
fi

for ((target_index = 0; target_index < BUILD_TARGET_COUNT; target_index++)); do
    if [ "${TARGET_IS_SELECTED[$target_index]:-false}" != true ]; then
        continue
    fi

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
    )
    if [ -n "${TARGET_SHIELD}" ]; then
        BUILD_COMMAND+=("-DSHIELD=${TARGET_SHIELD}")
    fi
    BUILD_COMMAND+=(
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
