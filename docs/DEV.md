# DEV.md — 開発者向けガイド

本ドキュメントは、本リポジトリでの環境構築、日常の開発サイクル、および各種コマンドの利用方法を説明します。

---

## 1. 前提条件

以下のいずれかの実行環境を用意してください。

- **ホスト環境 (推奨: Antigravity 標準サンドボックス対応)**: `stack`（またはホスト単独利用時の `cabal`）、`hlint`、Wasm ビルド用 `wasm32-wasi-cabal`（`~/.ghc-wasm/env` 自動読込対応。`WASM_OPT=1` / `scripts/build-client.sh` のホスト実行時は `ghc-wasm-meta` 同梱または別途導入の `wasm-opt` (`binaryen`) も必要）、およびフロントエンド CodeMirror 6 バンドル用の `node` / `pnpm` がインストールされていること。
- **Docker 環境 (再現性重視・ホスト非汚染)**: **Docker** および **Docker Compose** がインストールされていること（`docker/Dockerfile` はベースイメージダイジェスト固定・Stack / HLint / Node.js / スタンドアロン `pnpm` / `ghc-wasm-meta` `bootstrap.sh` の SHA-256 検証・非 `root` ユーザー `dev`（既定 UID/GID `1000:1000`、`DEV_UID`/`DEV_GID` ビルド引数で調整可）で構築され、`docker/docker-compose.yml` のポート公開は既定で `127.0.0.1` 限定（`DOCKER_BIND_HOST` で変更可）。成果物・依存は `.stack-work-docker/` / `dist-newstyle-docker/` および Docker 名前付きボリュームへ分離されるためホスト環境と競合しない）。
  - M32 以前の `root` コンテナ時代から Docker イメージを再ビルド更新する場合は、旧ボリューム内の `/root/...` キャッシュパスと所有権をリセットするため一度 `docker compose -f docker/docker-compose.yml down -v` を実行してから `docker compose -f docker/docker-compose.yml build` を実行してください。
  - `scripts/*.sh` はホストに Haskell ツールがあればホスト側を優先し、未導入環境または `USE_DOCKER=1` 指定時に自動で Docker Compose (`docker/docker-compose.yml`) を使用します。
  - Antigravity で Docker 経由実行を行う場合は、`/var/run/docker.sock` アクセスのため標準サンドボックス外 (`BypassSandbox: true`) での実行が必要になります。

---

## 2. 日常の開発サイクル

開発は以下のサイクルを基本とします。

1. **タスクの確認**: [PROJECT.md](./PROJECT.md) で現在地と着手する Phase を確認。
2. **コードの変更**: `src/` 配下のソースコードやテストコードを修正。
3. **検証**:
   ```bash
   scripts/check.sh
   ```
   - ビルド、テスト、Lint が順に実行されます。
   - 失敗した場合は `.check.log` を確認して原因を解消してください。
4. **完了条件の確認**: [AGENTS.md](../AGENTS.md) に従い、AI レビュー（サブエージェント活用）、ドキュメント同期、コミットを行います。

---

## 3. スクリプト一覧

| コマンド | 説明 |
| --- | --- |
| `scripts/check.sh` | build（ネイティブ + Wasm）→ test → lint を一括実行 |
| `scripts/build.sh` | プロジェクト全体のビルド（ネイティブ + Wasm。`SKIP_WASM=1` でネイティブのみ可） |
| `scripts/build-wasm.sh` | GHC Wasm クライアント（`cabal.project.wasm`）単体ビルド、`post-link.mjs` 生成、`src/client/web/build-assets.mjs` による `esbuild` 一括 minify（JS/CSS）・12 桁コンテンツハッシュ付与・`.br`/`.gz` 事前圧縮サイドカー生成（開発時 br q4/gz 6、`WASM_OPT=1` または `PRECOMPRESS_MAX=1` 指定時は br q11/gz 9）・Wasm import/export 検証、および `dist/web/` への原子的アセット出力（`WASM_OPT=1` 指定で `wasm-opt -Oz` 最適化を適用。開発時の既定は `0`） |
| `scripts/build-server.sh` | 共有ホスティング CGI 用 `tamatsuzura-cgi` バイナリをビルドし `dist/server/tamatsuzura-cgi` へ出力（glibc 互換性確保のため Docker 利用可能時は Docker を優先。`USE_DOCKER=0` でホスト `stack` を強制可） |
| `scripts/build-client.sh` | 本番・デプロイ向け Wasm クライアントビルド（既定で `WASM_OPT=1` を有効化して `scripts/build-wasm.sh` を呼び出し、`wasm-opt -Oz` 最適化・ハッシュ化・最高圧縮事前サイドカー [br q11/gz 9、単独指定は `PRECOMPRESS_MAX=1`] 付きアセット一式を `dist/web/` へ出力） |
| `scripts/package-deploy.sh` | `deploy_assets/` とビルド済みサーバ・クライアント資産から `dist/tamatsuzura-deploy.tar.gz` を生成 |
| `scripts/test.sh` | テストスイートの実行（Haskell `hspec`/`QuickCheck` および `src/client/web/` 配下の再帰的 `*.test.mjs` 探索。`SKIP_JS_TESTS=1` で JS 省略可） |
| `scripts/lint.sh` | 静的解析の実行（HLint＋シェルスクリプト構文／ShellCheck＋`scripts/lint-static.py`［OpenAPI 3.x スキーマ・CSS モジュール／カスタムプロパティ・JSON・CI YAML］＋JS 構文検証。`SKIP_HLINT=1` / `SKIP_STATIC_LINT=1` / `STRICT_LINT=1` 対応） |
| `scripts/verify-cgi-apache.sh` | `tamatsuzura-cgi` 実起動（CGI/1.1 環境変数）および Apache 2.4＋`setup.sh`＋`.htaccess` ルーティング／サイドカー圧縮／秘匿ファイル遮断／`TRUSTED_PROXIES` HTTPS リダイレクトの統合検証（`--require-apache` 対応） |
| `scripts/run-server.sh` | ローカル開発用サーバの起動 (ポート 8080、`dist/web/index.html` 存在時は自動的に静的アセット配信を有効化) |

---

## 4. サーバ起動オプションと環境変数

Warp サーバ (`tamatsuzura-server`) および CGI バイナリ (`tamatsuzura-cgi`) は以下の環境変数・CLI オプションをサポートします。同一項目が両方指定された場合は CLI 引数が優先されます。

| 項目 | 環境変数 | Warp CLI 引数 | 既定値 |
| --- | --- | --- | --- |
| 待受ホスト (Warp 専用) | `TAMATSUZURA_BIND_HOST` | `--host HOST` | `127.0.0.1` |
| 待受ポート | `PORT` | `--port PORT` | `8080` |
| SQLite DB パス | `TAMATSUZURA_DB_PATH` | `--db-path PATH` | `data/tamatsuzura.sqlite3` |
| SQLite `busy_timeout` (ms) | `TAMATSUZURA_DB_BUSY_TIMEOUT_MS` | `--busy-timeout-ms MS` | `5000` (範囲: `0..300000`) |
| SQLite 接続プール上限 (Warp 専用) | `TAMATSUZURA_DB_POOL_SIZE` | `--db-pool-size N` | `8` (範囲: `1..64`) |
| SQLite 接続プール取得待機タイムアウト (Warp 専用、ms) | `TAMATSUZURA_DB_POOL_ACQUIRE_TIMEOUT_MS` | — | `5000` (範囲: `1..300000`、超過時 HTTP 503) |
| SQLite ジャーナルモード | `TAMATSUZURA_SQLITE_JOURNAL_MODE` | — | `wal` (`wal` / `delete`) |
| グレースフルシャットダウン待機秒数 (Warp 専用) | `TAMATSUZURA_GRACEFUL_SHUTDOWN_SECONDS` | `--graceful-shutdown-seconds SEC` | `15` (範囲: `0..300`) |
| 構造化 JSONL アクセスログ (Warp 専用) | `TAMATSUZURA_ACCESS_LOG` | `--no-access-log` | `true` (`--no-access-log` または `false` で抑止) |
| 静的アセット配信ディレクトリ (Warp 専用) | `TAMATSUZURA_STATIC_DIR` | `--static-dir DIR` | 未指定 (`scripts/run-server.sh` は `dist/web/index.html` 存在時に `dist/web` を自動設定) |
| 新規ユーザー登録許可 | `TAMATSUZURA_ALLOW_REGISTRATION` | — | `true` (`false` で新規登録 API を `403` に制限) |
| セッション有効期間 (秒) | `TAMATSUZURA_SESSION_TTL_SECONDS` | — | `604800` (7 日、範囲: `60..31536000`) |
| ユーザー別同時セッション上限 | `TAMATSUZURA_MAX_SESSIONS_PER_USER` | — | `30` (範囲: `1..1000`) |
| IPv6 レート制限プレフィックス長 | `TAMATSUZURA_RATE_LIMIT_IPV6_PREFIX_BITS` | — | `64` (範囲: `32..128`) |
| ユーザー別クォータ（文書数 / リビジョン数 / 総バイト数） | `TAMATSUZURA_MAX_DOCUMENTS_PER_USER` / `TAMATSUZURA_MAX_REVISIONS_PER_DOCUMENT` / `TAMATSUZURA_MAX_USER_STORAGE_BYTES` | — | `5000` / `5000` / `268435456` (256 MiB) |
| セッション Cookie `Secure` 属性 | `TAMATSUZURA_COOKIE_SECURE` | — | `auto` (`auto` / `always` / `never`) |
| セッション Cookie 名 / `Path` | `TAMATSUZURA_COOKIE_NAME` / `TAMATSUZURA_COOKIE_PATH` | — | `tamatsuzura_session` / `/` |
| 明示的公開オリジン | `TAMATSUZURA_PUBLIC_ORIGIN` | — | 未指定（指定時は `Origin`/`Referer` 検証の正本として使用） |
| リバースプロキシヘッダ信頼 / 許可リスト | `TAMATSUZURA_TRUST_PROXY_HEADERS` / `TAMATSUZURA_TRUSTED_PROXIES` | — | `false` / 未指定（カンマ区切り IP/CIDR） |
| HSTS `includeSubDomains` | `TAMATSUZURA_HSTS_INCLUDE_SUBDOMAINS` | — | `false` |

---

## 5. モジュール構成（フロントエンド・クライアント・サーバストレージ）

M56 で大規模ファイルを責務別の非循環モジュール群へ分割しています。新規機能追加や不具合修正時は以下の責務単位で配置してください。

- **Web フロントエンド (`src/client/web/`)**:
  - **CSS**: `styles.css` をエントリポイントとして `@layer tokens, base, components, layout, density, utilities, print;` を宣言し、`styles/` 配下の 13 責務別モジュール（`tokens` / `base` / `layout` / `components/{buttons,header,sidebar,editor,preview,inspector,diff,modals,public-share}` / `print`）を `@import` で読み込み、`esbuild` で単一ファイルへ結合・minify します（CodeMirror 6 `.cm-*` の画面上書きのみ `style-mod` 共存のため意図的に無層維持）。
  - **JS ブリッジ**: `browser-bridge.js` は `bridge/` 配下の責務別モジュール群（`constants` / `namespace` / `lifecycle` / `db` / `idb-repo` / `browser-env` / `tab-sync` / `offline-search` / `display-dom` / `ui-bridge` / `toast-escape` / `layout-scroll` / `mobile-viewport` / `draft-storage` / `file-transfer` / `offline-store` / `diagnostics` / `boot-prefetch` / `pwa-restore`）を単一名前空間 `globalThis.__tamatsuzura` と単一ライフサイクル調停器の下で統合し、`build-assets.mjs` の `esbuild` バンドルへまとめます。低頻度な `zip-writer.js` と `bridge/zip-reader.js` は初期バンドル・`modulepreload` から外し、モーダル利用時の動的 `import()`（SW プリキャッシュ維持）へ分離しています。
  - **CodeMirror 6 エディタ**: `editor-entry.js` は純粋な CodeMirror 6 アダプタとして `editor/` 配下の 5 モジュール（`extensions` / `scroll-cursor` / `shortcuts` / `macro-runner` / `commands`）を組み合わせ、一般 DOM 操作は `bridge/ui-bridge.js` へ委譲します。
  - **JS 単体テスト**: `scripts/test.sh` および `pnpm --dir src/client/web test` は `src/client/web/` 配下の `*.test.mjs` をサブディレクトリ含め再帰的に探索実行します（`node_modules` 除外）。
- **Haskell クライアントコア (`src/client/src-core/TamaTsuzura/Client/`) およびテスト (`src/client/test/`)**:
  - 公開ファサード `App.hs` / `View.hs` を維持しつつ、`client-core` の内部 `other-modules` として状態・アクション・純粋ロジック層（`State.hs`, `State/SubStates.hs`, `State/ViewCache.hs`, `State/Helpers.hs`, `Action.hs`, `Action/SubActions.hs`, `Logic.hs`）、ドメイン更新層（`Update/{Core,PrefsSync,Nav,Auth,Display,Documents,Editor,Revisions,BackupExport,OfflineSync,Share,Templates,Swr}.hs`）、およびビュー層（`View/{Common,Chrome,List,Diff,Editor,Modals,Settings,PublicShare}.hs`, `View/Modals/Tools.hs`）へ非循環に分割しています（M56 / M72 Phase 3 / M73 / M78）。
  - `ClientState` は 12 ドメイン別サブステート（`State/SubStates.hs`）へ、`ClientAction` は 7 ドメイン別サブアクション（`Action/SubActions.hs`）＋既存 4 サブアクションへ再編しており、`Action.hs` の全 6 アクション分類器では `ClientAction` トップレベルおよび抽出した 7 サブアクション ADT・`ShareAction`・`TemplateAction` に対し `-Werror=incomplete-patterns` 下で `_ ->` ワイルドカードなしの完全網羅マッチを強制しています。
  - クライアントテスト（`tamatsuzura-client-test`）は軽量エントリ `Spec.hs`・共通モック `TestHelpers.hs`・9 ドメイン別モジュール（`ApiRoutingSpec`, `AuthAccountSpec`, `BackupTransferSpec`, `DocumentsOrganizeSpec`, `EditorDisplaySpec`, `ExtensionsMacrosSpec`, `MarkdownViewSpec`, `OfflineSyncSpec`, `RevisionsDiffSpec`）へ分割し、並列・インクリメンタルコンパイルを可能にしています。
- **Haskell サーバストレージ・ログ (`src/server/src/TamaTsuzura/Server/`)**:
  - `Storage/IpCidr.hs`（純粋な IPv4/IPv6/RFC 5952 正規化・CIDR・信頼プロキシ判定）、`Storage/RateLimit.hs`（SQLite ブルートフォース／バースト制限）、`Storage/Auth.hs`（ユーザー・セッション CRUD＋再エクスポート）、`Storage/Share.hs`（公開共有リンク CRUD）、`Storage/Schema.hs`（スキーマ初期化・共通トランザクションラッパ `runImmediateTx`/`runReadTx`）、`Storage/Pool.hs`（Warp 常駐モード向け非同期例外安全 SQLite 接続プール）、`Logging.hs`（構造化 JSONL ログ・`/shared/<token>` 伏せ字）、`Storage.hs`（文書 CRUD・楽観リトライ共通化）、および `Storage/{Revision,Preferences,FileMode,Types}.hs` へ責務分離しています。

---

## 6. GitHub Actions CI パイプライン

`.github/workflows/ci.yml` は `main` ブランチへの `push`・`pull_request`・週次スケジュール（`schedule`）・手動実行（`workflow_dispatch`、任意入力 `full_cross_browser`）ごとに、既存スクリプト群（`scripts/*`）を単一ソースとして呼び出す 8 ジョブ構成の自動検証を実行します。

- **セキュリティ・再現性ポリシー**:
  - ワークフロー権限は最小限の `permissions: { contents: read }` のみとし、すべての `actions/checkout` で `persist-credentials: false` を設定します。
  - 利用する外部アクションはすべて 40 桁コミット SHA で固定し、Node.js (`20.20.2`) はバージョンを、Stack (`3.11.1`)・HLint (`3.8`)・スタンドアロン `pnpm` (`12.21.0`)・`ghc-wasm-meta`（GHC 9.12、コミット固定）はバージョンおよび SHA-256 チェックサムを `docker/Dockerfile` と完全同期します。また `e2e/package-lock.json` による `npm ci` で Playwright 依存を固定しています。
  - `main` 以外のブランチ／PR では `concurrency` により旧実行を自動キャンセルし、全ジョブへ `timeout-minutes` を設定しています。

| ジョブ | 依存 | 主な実行内容・使用スクリプト | キャッシュ・成果物・ガード |
| --- | --- | --- | --- |
| `static-lint` | なし | `SKIP_HLINT=1 STRICT_LINT=1 USE_DOCKER=0 scripts/lint.sh`（ShellCheck・JS 構文・CSS モジュール／`--tt-*` 変数・OpenAPI 3.x スキーマ・JSON・CI YAML 検証） | 厳格モード（欠損ツールを黙殺しない） |
| `js-unit-tests` | なし | `pnpm --dir src/client/web install --frozen-lockfile --prefer-offline` → `pnpm --dir src/client/web test` | `~/.pnpm-store` キャッシュ（`pnpm_config_store_dir`） |
| `native-check` | なし | Ubuntu 22.04 上で `SKIP_WASM=1 USE_DOCKER=0 scripts/build.sh` → `SKIP_JS_TESTS=1 USE_DOCKER=0 scripts/test.sh`（JS 二重実行解消）→ `SKIP_STATIC_LINT=1 USE_DOCKER=0 scripts/lint.sh`（HLint）→ Warp バイナリ退避 → `MAX_GLIBC_VERSION=2.34 STACK_WORK=.stack-work-release USE_DOCKER=0 scripts/build-server.sh` | Ubuntu 22.04 用 Stack/HLint・`~/.stack`・`.stack-work` キャッシュ、`GLIBC <= 2.34` 上限検証、成果物 `cgi-server-bins` / `warp-server-bin` |
| `wasm-client` | なし | `USE_DOCKER=0 WASM_OPT=1 scripts/build-client.sh`（`wasm-opt -Oz`・`esbuild`・ハッシュ・事前圧縮 br11/gz9・Wasm import/export 検証） | `~/.ghc-wasm`・`dist-newstyle`・`~/.pnpm-store` キャッシュ、`$GITHUB_STEP_SUMMARY` サイズ表出力、Wasm 上限ガード（raw 16 MiB / Brotli 3.25 MiB）、成果物 `dist-web` |
| `live-api-and-e2e` | `native-check`, `wasm-client` | ローカル Warp サーバ（`TAMATSUZURA_COOKIE_SECURE=never`）を**別々の新規 SQLite DB** で起動し `scripts/test-live-api.sh` と `USE_DOCKER=0 scripts/test-live-e2e.sh`（`npm ci` + Chromium 全スイート）を順に実行 | `~/.cache/ms-playwright` キャッシュ（`e2e/package-lock.json` キー）、失敗時に Warp ログ出力＆`playwright-failure-artifacts` アップロード |
| `cross-browser-smoke-e2e` | `native-check`, `wasm-client` | ローカル Warp サーバ上で `USE_DOCKER=0 scripts/test-live-e2e.sh ... --cross-browser-smoke`（Firefox & WebKit スモーク `48-m72-cross-browser-smoke.spec.mjs`）を実行。週次 `schedule` または `workflow_dispatch` (`full_cross_browser=true`) 時はエンジンごとに独立した新規 SQLite DB・Warp プロセスで拡張スイート `49-m72-cross-browser-extended.spec.mjs`（所有者分離・履歴・ゴミ箱・アカウント／セッション・パスコード公開共有・テーマ／i18n）も Firefox / WebKit 双方で実行 | `~/.cache/ms-playwright`（Firefox/WebKit）キャッシュ、失敗時 `cross-browser-playwright-failure-artifacts` アップロード |
| `cgi-apache-verify` | `native-check`, `wasm-client` | Apache 2.4 (`apache2`) を導入し `scripts/verify-cgi-apache.sh --require-apache` で実 `tamatsuzura-cgi`（CGI/1.1）および実 Apache + `setup.sh` + `.htaccess`（ルーティング・`.br`/`.gz` サイドカー・秘匿ファイル／`api.cgi` 遮断・COOP/CORP・`icons/*` キャッシュ・`TRUSTED_PROXIES` フェイルクローズリダイレクト）を検証 | `AllowOverride FileInfo Limit` 制約下で実機検証 |
| `deploy-bundle` | `native-check`, `wasm-client` | `scripts/package-deploy.sh` で `dist/tamatsuzura-deploy.tar.gz` を生成し、一時ディレクトリへ展開・`deploy.conf` 非同梱確認・サブディレクトリ（`/editor`）およびオリジンルート（`""`）双方で `./setup.sh --dry-run` を検証 | 一時展開ディレクトリを `trap` で自動掃除 |

### ローカルでの CI 再現手順

ローカル環境では以下のコマンドで各 CI ジョブと同一の検証を再現できます（Docker 経由にする場合は `USE_DOCKER=1` を指定してください。実稼働 API / Playwright E2E の詳細は [LIVE_TESTS.md](./LIVE_TESTS.md) を参照）。

```bash
# 1. Native ビルド・Haskell/JS 全単体テスト・HLint（+ Wasm 開発ビルド）
scripts/check.sh

# 2. 本番 Wasm ビルド（wasm-opt -Oz + br11/gz9 事前圧縮 + import/export 検証）
scripts/build-client.sh

# 3. サーバ CGI/Admin ビルド + デプロイバンドル生成
scripts/build-server.sh
scripts/package-deploy.sh

# 4. ローカル Warp 起動での Live API / Playwright E2E（別々の新規 SQLite DB で実行）
TAMATSUZURA_COOKIE_SECURE=never stack exec tamatsuzura-server -- \
  --host 127.0.0.1 --port 18570 --db-path /tmp/tt-ci-api.sqlite3 --static-dir dist/web
scripts/test-live-api.sh http://127.0.0.1:18570
# （Warp を新規 DB /tmp/tt-ci-e2e.sqlite3 で再起動後）
scripts/test-live-e2e.sh http://127.0.0.1:18570
```
