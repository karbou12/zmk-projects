# My zmk-projects to build on my local env: Mac Native.

日本語版: [README_ja.md](README_ja.md)

## My Environment

- Mac Native (Not use docker)
- Bash 4.3 or newer
- [mikefarah/yq](https://github.com/mikefarah/yq) v4

## Directory Structure

```
zmk-projects/
  |-tools/build.sh
  |-zmk/                # ZMK source checkout
  |-modules/            # module checkouts
  |-config/             # Keyboard configuration repositories
  |-.cache/
    |-venvs/            # Zephyr-revision-specific Python virtual environments
    |-west/             # West update cache
  |-zephyr-sdk/
    |-zephyr-sdk-<version>/
```

### What belongs in `config/` and `modules/`

- `config/` contains keyboard configuration repositories. A buildable
  repository has a workflow under `.github/workflows/`, a ZMK configuration
  directory (usually `config/`), a build matrix (usually `build.yaml`), and a
  West manifest (usually `config/west.yml`).
- `modules/` contains ZMK/Zephyr module repositories referenced by the
  configuration's West manifest, including modules in imported manifests.
  `build.sh --update` clones missing modules. For existing repositories, it
  reuses a remote with the manifest URL when available, otherwise adds the
  manifest remote, then fetches and checks out the specified revision.
- `zmk/` must contain the ZMK source checkout before running the build script.
  The script does not clone this initial source checkout.

### Required ZMK setup

Before using this script, complete steps 1 (**Install Zephyr Dependencies**) and
2 (**Source Code**) of the ZMK Mac Native Setup. In particular, the ZMK source
must already exist in `zmk/`.

Step 3 (**Get Zephyr and install Python dependencies**) does not need to be run
manually. Run `build.sh --update` instead; it provisions the revision-specific
Python environment, initializes/updates the West workspace, installs Python
dependencies, and installs the required Zephyr SDK if it is missing.

## How to build

Run `build.sh` from the `zmk-projects` directory. The workflow or project argument is
resolved relative to the `zmk-projects` directory.

Build from one workflow:

```
./tools/build.sh config/zmk-config-dotmatrix40W/.github/workflows/build.yml
```

Build every `build*.yml` workflow in a project's `.github/workflows` directory:

```
./tools/build.sh config/zmk-config-dotmatrix40W
```

Use `--help` (or `-h`) to display usage and all available options:

```
./tools/build.sh --help
```

| Option | Description |
| --- | --- |
| `-u`, `--update` | Create or update and activate the Zephyr-revision-specific virtual environment, and update workspace dependencies before building. |
| `-a`, `--all` | Build all workflows and firmware targets without selection prompts. |
| `-p`, `--pristine` | Run `west build -p always` for a pristine build. |
| `-q`, `--quiet` | Pass `-q` to West and silence SDK download progress. |
| `-f`, `--flash` | Flash firmware after building. A single selected target is flashed directly; when all targets are built, select which firmware to flash. Ignored when all workflows in a multi-workflow directory are selected. |
| `-k`, `--keep-descendants` | With `-u`, pass `-k` to `west update` and keep the current ZMK/module branch when the requested revision is its ancestor. Ignored without `-u`. |

When a project directory contains multiple `build*.yml` workflows, the script
prompts for one workflow; enter `a` to process all or `q` to quit. For a
workflow with multiple firmware targets, it similarly prompts for one target.
Entering `a` builds all targets, while `-a` skips both selection prompts.

For example, provision/update the environment and build a project:

```
./tools/build.sh --update config/zmk-config-dotmatrix40W
```

See the [build process diagram](tools/build-flow.svg)
([PlantUML source](tools/build-flow.puml)).

## How `build.sh` selects and builds targets

The script reads these optional values from the selected workflow's
`jobs.build.with`:

- `config_path`: configuration directory, relative to the configuration
  repository root. Defaults to `config`.
- `build_matrix_path`: build matrix file, relative to the configuration
  repository root. Defaults to `build.yaml`.

The build matrix's `include` list defines the targets. Each entry needs `board`
and can also specify `shield`, `snippet`, `artifact-name`, and `cmake-args`
(either a string or a list of strings). The script runs one `west build` for
each selected entry with a board. The build directory is
`build/<artifact-name>` when specified, otherwise it is based on the shield or
board. It passes the selected configuration as `ZMK_CONFIG`, adds the directory
containing that configuration as the board, snippet, and devicetree root, and
only passes `-DSHIELD` when a shield is specified.

The selected configuration directory's `west.yml` (usually `config/west.yml`)
selects the ZMK revision and declares module dependencies. The script resolves
those modules (including imported manifests) into `modules/` and supplies them
to the build through `ZMK_EXTRA_MODULES`. If the configuration repository has a
`zephyr/module.yml` with a `build.cmake` entry, that repository is also included
as a module; it does not need to list itself in `west.yml`.

Source versions come from the manifest, not from `build.yaml`: the `zmk`
project's `revision` selects ZMK, while the `zephyr` project's `revision`
selects Zephyr when present. With `--update`, a revision matching a remote
branch is checked out as a branch; tags and other revisions are checked out at
their fetched commit. The build matrix selects board targets, not source
versions.

When `--update` and `--keep-descendants` are both specified, `west update -k`
keeps the currently checked-out branch for West-managed projects only if the
new manifest revision is an ancestor of that branch. For ZMK and modules updated
directly by `build.sh`, the same check keeps the current branch when it passes;
otherwise their existing checkout behavior is used. `--keep-descendants` has
no effect without `--update`.

The Zephyr revision is read from the selected configuration directory's
`west.yml` when that manifest declares Zephyr. Otherwise, the script reads it
from the selected ZMK checkout's `app/west.yml`. This revision determines the
virtual environment name under `.cache/venvs/`, so projects using different
Zephyr revisions use separate environments. The matching environment is
activated for the build even when `--update` is not specified.

### What `--update` does

`--update` synchronizes the workspace before building:

1. Switches the ZMK checkout to the revision declared in the configuration's
   `west.yml`, and clones/switches its module dependencies in `modules/`.
   With `--keep-descendants`, a currently checked-out branch is kept when the
   requested revision is an ancestor of its tip.
2. Creates and activates `.cache/venvs/zephyr-<revision>` if it does not exist.
   It installs `west` when creating the environment, and initializes the local
   West workspace if it has not already been initialized.
3. Configures the local West update cache at `.cache/west`, runs `west update`,
   and updates Zephyr from the configuration manifest if it declares Zephyr
   directly.
4. When the Zephyr dependency marker does not match the selected Zephyr
   checkout, exports Zephyr and installs its Python dependencies. Zephyr 4 or
   newer uses `west packages pip --install`; older versions use Zephyr's
   `requirements-base.txt` and `requirements-extras.txt`. It also installs
   `setuptools<81` for Nanopb compatibility.
5. Reads the SDK version from Zephyr's `SDK_VERSION` (or uses `0.16.3` if the
   file is absent). If that SDK is not already installed under `zephyr-sdk/`,
   it downloads, verifies, and installs it.

For the ZMK checkout and existing module repositories, `--update` uses the
manifest remote when it exists in the checkout. If not, it reuses another
remote with the same URL, such as `origin`, or adds the manifest remote if no
match exists. If that remote cannot be queried or fetched, it looks for the
requested revision in the existing local checkout and then in the matching
repository's West cache. It reports an error if the revision is unavailable in
both places. A reachable remote that does not contain the requested revision
does not trigger this fallback. Once activated,
`west update` uses matching local West caches instead of synchronizing them
from their remotes. The requested revisions must already exist in those caches,
and any module that is not already present under `modules/` still requires
network access to clone.

Without `--update`, the West workspace, matching virtual environment and
dependencies, and the required SDK must already be present. The script checks
these prerequisites and reports when `--update` is needed.
