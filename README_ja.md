# Mac Nativeのローカル環境でZMKをビルドするためのプロジェクト

English: [README.md](README.md)

## 環境

- Mac: Dockerを使わないネイティブ環境
- Bash 4.3以上
- [mikefarah/yq](https://github.com/mikefarah/yq) v4

## ディレクトリ構成

```
zmk-projects/
  |-tools/build.sh
  |-zmk/                # ZMKソースコードのチェックアウト
  |-modules/            # tモジュールのチェックアウト
  |-config/             # キーボード設定リポジトリ
  |-.cache/
    |-venvs/            # ZephyrのrevisionごとのPython仮想環境
    |-west/             # Westの更新キャッシュ
  |-zephyr-sdk/
    |-zephyr-sdk-<version>/
```

### `config/` と `modules/` に配置するもの

- `config/` にはキーボード設定リポジトリを配置します。ビルド対象の
  リポジトリには、`.github/workflows/` 以下のworkflow、ZMK設定ディレクトリ
  （通常は `config/`）、ビルドマトリクス（通常は `build.yaml`）、
  West manifest（通常は `config/west.yml`）が必要です。
- `modules/` には設定側のWest manifestが参照するZMK/Zephyrモジュールの
  リポジトリを配置します。importされたmanifestで参照されるモジュールも
  対象です。`build.sh --update` は不足しているモジュールをcloneし、
  既存リポジトリではmanifestと同じURLのremoteがあれば再利用します。
  なければmanifestのremoteを追加し、指定revisionをfetchしてcheckoutします。
- `zmk/` にはビルドスクリプトを実行する前にZMKソースコードを配置して
  ください。初回のZMKソースコードのcloneはスクリプトでは行いません。

### 必要なZMKセットアップ

ZMK Mac Native Setupの手順1
(**Install Zephyr Dependencies**) と手順2 (**Source Code**) を完了して
ください。特に、`zmk/` にZMKソースコードが存在する必要があります。

手順3 (**Get Zephyr and install Python dependencies**) は手動で実行する
必要はありません。代わりに `build.sh --update` を実行してください。
revisionごとのPython仮想環境の準備、West workspaceの初期化・更新、
Python依存パッケージのインストールを行い、Zephyr SDKが未インストール
の場合はSDKもインストールします。

## ビルド方法

`zmk-projects` ディレクトリから `build.sh` を実行してください。workflowまたは
プロジェクトのパス引数は `zmk-projects` ディレクトリからの相対パスとして
解決されます。

workflowを1つ指定してビルド:

```
./tools/build.sh config/zmk-config-dotmatrix40W/.github/workflows/build.yml
```

プロジェクト内の `.github/workflows/` にある `build*.yml` をすべてビルド:

```
./tools/build.sh config/zmk-config-dotmatrix40W
```

`--help`（または `-h`）で使い方とオプションを表示できます:

```
./tools/build.sh --help
```

| オプション | 説明 |
| --- | --- |
| `-u`, `--update` | Zephyr revisionごとの仮想環境を作成または更新してactivateし、ビルド前にworkspaceの依存関係を更新します。 |
| `-a`, `--all` | 選択プロンプトを出さず、全workflow・全firmware targetをビルドします。 |
| `-p`, `--pristine` | pristine buildとして `west build -p always` を実行します。 |
| `-q`, `--quiet` | Westに `-q` を渡し、SDKダウンロードの進捗表示を抑制します。 |
| `-f`, `--flash` | ビルド後にファームウェアを書き込みます。targetを1つ選んだ場合はそのfirmwareを直接flashし、全targetをビルドした場合はflashするfirmwareを選択します。複数workflowを含むdirectoryで全workflowを選択した場合は無視します。 |
| `-k`, `--keep-descendants` | `-u` と併用すると `west update` に `-k` を渡し、要求revisionを祖先に持つ現在のZMK/module branchを維持します。`-u` なしでは無視します。 |

プロジェクトディレクトリに複数の `build*.yml` workflowがある場合は、
ビルドするworkflowを選択します。`a` ですべて、`q` で終了します。
workflowに複数のfirmware targetがある場合も同様に選択します。
`a` で全targetをビルドし、`-a` を指定すると両方の選択プロンプトを省略します。

環境を準備・更新してプロジェクトをビルドする例:

```
./tools/build.sh --update config/zmk-config-dotmatrix40W
```

処理フローは[図（SVG）](tools/build-flow.svg)を参照してください
（[PlantUMLソース](tools/build-flow.puml)）。

## `build.sh` によるtargetの選択とビルド

スクリプトは指定されたworkflowの `jobs.build.with` から、次の値を読み取ります。

- `config_path`: 設定ディレクトリ。設定リポジトリのルートからの相対パス
  です。省略時は `config` を使います。
- `build_matrix_path`: ビルドマトリクスファイル。設定リポジトリのルートから
  の相対パスです。省略時は `build.yaml` を使います。

ビルドマトリクスの `include` リストでtargetを定義します。各項目には
`board` が必要で、`shield`、`snippet`、`artifact-name`、`cmake-args`
（文字列または文字列のリスト）も指定できます。`board` がある各項目に
対して、選択された項目ごとに `west build` を実行します。ビルドディレクトリは
`artifact-name` があれば `build/<artifact-name>`、なければshieldまたは
boardをもとに決まります。選択した設定は `ZMK_CONFIG` として渡され、
設定ディレクトリをboard、snippet、devicetreeの各rootとして追加します。
shieldが指定されていない場合は `-DSHIELD` を渡しません。

選択した設定ディレクトリの `west.yml`（通常は `config/west.yml`）で
ZMKのrevisionとモジュール依存関係を指定します。スクリプトはimportされた
manifestも含めてモジュールを解決し、`modules/` に配置して
`ZMK_EXTRA_MODULES` 経由でビルドに渡します。設定リポジトリに
`zephyr/module.yml` があり、その中に `build.cmake` が指定されている場合は、
その設定リポジトリもモジュールとして追加します。この場合、設定リポジトリ
自身を `west.yml` に記載する必要はありません。

ソースのversionは `build.yaml` ではなくmanifestで指定します。`zmk`
projectの `revision` がZMKを選択し、manifestに `zephyr` projectがあれば
その `revision` がZephyrを選択します。`--update` 時は、revisionがremote
branch名と一致すればそのbranchに切り替え、tagなどの場合は取得したcommit
をcheckoutします。ビルドマトリクスが選択するのはboardなどのtargetであり、
ソースのversionではありません。

`--update` と `--keep-descendants` を併用すると、West管理projectでは
`west update -k` を実行し、新しいmanifest revisionが現在checkout中のbranchの
祖先である場合にそのbranchを維持します。`build.sh` が直接更新するZMKやmoduleも
同じ条件でbranchを維持し、条件を満たさない場合は従来のcheckout処理を行います。
`--update` なしでは `--keep-descendants` は無視されます。

Zephyrのrevisionは、選択した設定ディレクトリの `west.yml` にZephyrが
記載されていればそこから読み取ります。記載されていなければ、選択された
ZMK checkoutの `app/west.yml` を参照します。このrevisionをもとに
`.cache/venvs/` 以下の仮想環境名を決めるため、異なるZephyr revisionを
使うプロジェクトは別々の環境を使用します。`--update` を指定しない場合も、
該当する環境をビルド時にactivateします。

### `--update` の処理

`--update` はビルド前にworkspaceを同期します。

1. 設定の `west.yml` に指定されたrevisionにZMK checkoutを切り替え、
   `modules/` のモジュール依存関係をcloneまたは切り替えます。
   `--keep-descendants` 指定時は、要求revisionが現在branch先端の祖先であれば
   checkout中のbranchを維持します。
2. `.cache/venvs/zephyr-<revision>` がなければ作成してactivateします。
   仮想環境の作成時には `west` をインストールし、未初期化の場合はWest
   workspaceを初期化します。
3. ローカルWest update cacheを `.cache/west` に設定して `west update` を
   実行します。設定manifestがZephyrを直接指定している場合は、そこから
   Zephyrも更新します。
4. Zephyrの依存関係markerが選択されたZephyr checkoutと一致しない場合、
   Zephyrをexportし、Python依存パッケージをインストールします。
   Zephyr 4以降では `west packages pip --install` を使用し、それより古い
   versionではZephyrの `requirements-base.txt` と
   `requirements-extras.txt` を使用します。Nanopbとの互換性のため、
   `setuptools<81` もインストールします。
5. Zephyrの `SDK_VERSION` からSDK versionを読み取ります。ファイルが
   なければ `0.16.3` を使用します。該当versionのSDKが `zephyr-sdk/` に
   インストールされていない場合、ダウンロードしてchecksumを検証し、
   インストールします。

ZMK checkoutおよび既存module repositoryでは、`--update` はcheckoutにmanifestの
remoteがあればそれを使います。なければ`origin`など同じURLのremoteを再利用し、
一致するものがなければmanifestのremoteを追加します。remoteへの問い合わせまたは
fetchに失敗した場合は、要求されたrevisionを既存のローカルcheckout、次に同じ
repositoryのWest cacheから探します。どちらにもrevisionがなければエラーになります。
remoteに接続できるものの要求されたrevisionが存在しない場合は、このfallbackを
行いません。fallbackが有効になった後の `west update` は、remote同期の代わりに
URLが一致するローカルWest cacheを使用します。要求されたrevisionがcacheに存在
する必要があります。また、`modules/` にまだ存在しないモジュールのcloneには、
引き続きネットワーク接続が必要です。

`--update` を指定しない場合、West workspace、該当する仮想環境と依存
パッケージ、必要なSDKが事前に揃っている必要があります。不足がある場合は
スクリプトが `--update` の実行を案内します。
