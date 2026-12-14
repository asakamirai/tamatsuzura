# deploy_assets

共有ホスティング等の Apache + CGI 環境へ TamaTsuzura をデプロイするための資材一式です。
背景・環境変数仕様・手動検証手順は [../docs/DEPLOY.md](../docs/DEPLOY.md) および [../docs/MANUAL_TESTS.md](../docs/MANUAL_TESTS.md) を参照してください。

## 配置レイアウト

Web 公開ディレクトリ (`PUBLIC_DIR`) と Web ルート外の内部ディレクトリ (`INTERNAL_DIR`) を厳密に分離します。

```text
<INTERNAL_DIR>/                    (Web ルート外)
├── bin/tamatsuzura-cgi            CGI 実行バイナリ
├── bin/tamatsuzura-admin          管理 CLI 環境変数ラッパ (DB パス・ジャーナルモード自動設定)
├── bin/tamatsuzura-admin.bin      管理 CLI 実体バイナリ
└── data/tamatsuzura.sqlite3       SQLite データベース (WAL ファイル含む)

<PUBLIC_DIR>/                      (公開 URL: <PUBLIC_ORIGIN><PUBLIC_URL_PATH>/)
├── index.html, index.js, sw.js, ...  クライアント静的資産 (dist/web/)
├── icons/...
├── api.cgi                        環境変数を渡して内部バイナリを exec する薄いラッパ
└── .htaccess                      /api/* リライト・MIME・キャッシュ再検証・防御ルール
```

## 同梱ファイル一覧

| ファイル | 役割 |
| --- | --- |
| `setup.sh` | デプロイ先ホスト上で実行するインストーラ (`--dry-run` 対応) |
| `deploy.conf.example` | 環境固有設定のテンプレート (`deploy.conf` へコピーして使用。`deploy.conf` は `.gitignore` 済み) |
| `crontab.example` | 定期保守・バックアップ用の cron 設定サンプル (`tamatsuzura-admin` の各種メンテコマンド例を収録) |
| `templates/api.cgi.in` | 公開ディレクトリへ生成する `api.cgi` のテンプレート（ビルド・デプロイメタデータ環境変数含む） |
| `templates/admin-wrapper.sh.in` | 内部ディレクトリへ生成する `tamatsuzura-admin` 環境変数ラッパのテンプレート |
| `templates/htaccess.in` | 公開ディレクトリへ生成する `.htaccess` のテンプレート |
| `build-meta.env` | `scripts/package-deploy.sh` がバンドル生成時に自動出力するビルドメタデータ（コミット・コミット日時・ビルド日時） |

## デプロイ手順

### 1. 設定ファイルの作成 (初回のみ)

```bash
cp deploy_assets/deploy.conf.example deploy_assets/deploy.conf
vi deploy_assets/deploy.conf
```

主な設定項目:

| 項目 | 説明 |
| --- | --- |
| `INTERNAL_DIR` | 内部ディレクトリ。`$HOME` そのものや `PUBLIC_DIR` 配下は指定不可 |
| `PUBLIC_DIR` | Apache 公開ディレクトリ |
| `PUBLIC_URL_PATH` | 公開 URL のパスプレフィックス（例: `"/editor"`、オリジン直下なら `""`） |
| `PUBLIC_ORIGIN` | 公開オリジン（例: `"https://example.com"`、末尾スラッシュなし） |
| `USE_HTTPS` | HTTPS 公開時は `true`（`TAMATSUZURA_COOKIE_SECURE=always`） |
| `ALLOW_REGISTRATION` | ブラウザからの新規ユーザー登録許可（`true` / `false`） |
| `COOKIE_NAME` | セッション Cookie 名（既定 `tamatsuzura_session`、同一オリジン複数アプリ運用時に変更） |
| `COOKIE_PATH` | セッション Cookie の `Path` 属性（既定 `"/"`。`__Host-` 接頭辞使用時は `"/"` 固定。同一オリジンのサブディレクトリ配置では `PUBLIC_URL_PATH` 合わせを推奨） |
| `SESSION_TTL_SECONDS` | セッション有効期間秒数（`60..31536000`、既定 `604800`） |
| `MAX_SESSIONS_PER_USER` | ユーザーあたりの同時有効セッション数上限（`1..1000`、既定 `30`） |
| `RATE_LIMIT_IPV6_PREFIX_BITS` | IPv6 レート制限サブネットバケット長（`32..128`、既定 `64`。`api.cgi` と `tamatsuzura-admin` ラッパ双方へ自動反映） |
| `MAX_DOCUMENTS_PER_USER` | ユーザー別最大文書数クォータ（`1..1000000`、既定 `5000`） |
| `MAX_REVISIONS_PER_DOCUMENT` | 文書別最大リビジョン数クォータ（`1..1000000`、既定 `5000`） |
| `MAX_USER_STORAGE_BYTES` | ユーザー別最大ストレージ合計バイト数（`1024..107374182400`、既定 `268435456` = 256 MiB） |
| `DB_BUSY_TIMEOUT_MS` | SQLite `busy_timeout` ミリ秒（`0..300000`、既定 `5000`） |
| `SQLITE_JOURNAL_MODE` | SQLite ジャーナルモード（`wal` または `delete`、既定 `wal`。WAL 非対応 NFS 等では `delete`） |
| `TRUST_PROXY_HEADERS` | リバースプロキシの `X-Forwarded-*` ヘッダ信頼（`true` / `false`） |
| `TRUSTED_PROXIES` | 信頼プロキシ IP / CIDR 許可リスト（例: `"127.0.0.1,10.0.0.0/8,::1"`、`TRUST_PROXY_HEADERS=true` 時は設定を強く推奨。非空時はフェイルクローズ＋多段ホップ右→左ストリップ） |
| `HSTS_INCLUDE_SUBDOMAINS` | HTTPS 時の HSTS へ `includeSubDomains` を付与するか（`true` / `false`、共有ドメイン副作用防止のため既定 `false`） |
| `SW_ALLOW_LEGACY_BARE_SCOPE` | サブディレクトリ配置時に旧 M18〜M32 裸パス SW 登録からの自動更新移行を許可するか（`true`: `Service-Worker-Allowed: <PUBLIC_URL_PATH>` 既定 / `false`: `<PUBLIC_URL_PATH>/` 厳格化。ルート配置時は常に `/`） |
| `PERMISSION_PRESET` | `own`（suexec 等で自アカウント実行、既定）・`group`（Web サーバと共有グループ/ACL で実行）・`other`（共有グループ/ACL 不可の別ユーザー環境向け） |

### 2. ビルドとバンドル作成 (開発環境)

```bash
scripts/build-server.sh && scripts/build-client.sh
scripts/package-deploy.sh
# => dist/tamatsuzura-deploy.tar.gz
```

`scripts/build-server.sh` はデプロイ先との glibc 互換性確保のため Docker 利用可能時は既定で Docker 環境でビルドし（最大 `GLIBC_2.34` 上限を自動検証、`MAX_GLIBC_VERSION` で上書き可）、ホスト `stack` 強制は `USE_DOCKER=0` を指定します。`scripts/build-client.sh` はクライアントビルド情報（Git コミット・最終コミット日時・ビルド日時・SW キャッシュ世代）を `dist/web/index.html` へ自動埋め込みし、`scripts/package-deploy.sh` はバンドルへ `build-meta.env` と `crontab.example` を自動同梱します。`deploy_assets/deploy.conf` が存在する場合はバンドル内へ `0600` で自動同梱され、生成された `dist/tamatsuzura-deploy.tar.gz` も `0600` に制限されます。

### 3. 転送とインストール (デプロイ先ホスト)

```bash
scp dist/tamatsuzura-deploy.tar.gz <host>:~/
ssh <host>
tar xzf tamatsuzura-deploy.tar.gz
cd deploy
./setup.sh --dry-run
./setup.sh
```

### 4. 疎通確認

```bash
curl -i https://example.com/editor/api/health
curl -i https://example.com/editor/
curl -i https://example.com/editor/documents/550e8400-e29b-41d4-a716-446655440000
```

サブディレクトリ配置の場合、生成された `.htaccess` により末尾スラッシュなしのオンラインアクセス (`https://example.com/editor`) は自動的に `https://example.com/editor/` へ 301 リダイレクトされ、文書ディープリンク (`https://example.com/editor/documents/<docId>`) は `GET`/`HEAD` に限り `index.html` へ内部フォールバックされます。また `setup.sh` が `index.html` 内のアセット参照・`<meta name="tamatsuzura-api-base">`・`<meta name="tamatsuzura-app-base">`・`sw.js` のデプロイパスタグおよび `Service-Worker-Allowed` を `PUBLIC_URL_PATH` 基準へ自動展開するため、配下パスから直接アクセスしても CSS/JS/Wasm/Service Worker・API が正しく解決され、`index.js`（末尾 `/` スコープ登録＋旧裸パス登録の自動解除）と `sw.js`（末尾 `/` 正規化済み `scopeBase` ガード）により同一オリジンの隣接パス（例: `/editor2/`）へ Service Worker が誤介入しません。既定（`SW_ALLOW_LEGACY_BARE_SCOPE=true`）では M18〜M32 の旧裸パス SW（`<PUBLIC_URL_PATH>`）が残る端末からの自動更新デッドロックを防ぐため `Service-Worker-Allowed: <PUBLIC_URL_PATH>` を出力し、新規環境または全端末移行後は `SW_ALLOW_LEGACY_BARE_SCOPE=false` で `Service-Worker-Allowed: <PUBLIC_URL_PATH>/` へ厳格化できます。

## 更新 (2 回目以降)

開発環境で再度 `scripts/build-server.sh && scripts/build-client.sh && scripts/package-deploy.sh` を実行し、バンドルを転送・展開して `./setup.sh` を再実行します。

- 既存の SQLite データベース (`<INTERNAL_DIR>/data/tamatsuzura.sqlite3`) は保持されます。
- CGI バイナリ・管理 CLI・静的アセット（`PUBLIC_URL_PATH` 展開済み `index.html` / `sw.js` 含む）・`api.cgi`・`.htaccess` は一時ファイル／一時ステージディレクトリへ配置してから `mv` で原子的に差し替えます。
- **M25 以前からの更新時**: 文書ごとの一意 URL（`/documents/<docId>`）の SPA フォールバックとアセット展開を有効化するため、必ず `./setup.sh` を再実行して `.htaccess`・`index.html`・`sw.js` を更新してください。
- **M32 以前からの更新時（および M33〜M36 適用済み環境での旧端末救済）**: 既存の `deploy.conf` のまま `./setup.sh` を再実行すれば新設環境変数（クォータ・セッション上限・IPv6 `/64`・`TAMATSUZURA_PUBLIC_ORIGIN`）および `.htaccess` の HTTP→HTTPS リダイレクト・外部 `api.cgi` 直アクセス遮断・厳格 API CSP 分離が自動的に反映されます。`TRUST_PROXY_HEADERS=true` を使用している環境では、あわせて `deploy.conf` に `TRUSTED_PROXIES`（リバースプロキシの IP/CIDR 一覧）を追記して再実行してください。サブディレクトリ配置では既定の `SW_ALLOW_LEGACY_BARE_SCOPE=true` により旧 M18〜M32 の末尾スラッシュなし SW 登録が残るブラウザ（すでに M33〜M36 を適用して更新デッドロック状態になっていた既存端末を含む）でも更新バナー経由で自動更新され、初回起動時に `index.js` が無ノイズで末尾スラッシュ付きスコープ（`<PUBLIC_URL_PATH>/`）へ移行して旧 SW を自動 `unregister()` します（全端末の移行完了後に HTTP ヘッダも厳格化したい場合は `SW_ALLOW_LEGACY_BARE_SCOPE=false` を設定して再実行してください）。
- **M38 以降のバージョン・更新診断**: `./setup.sh` 実行時にデプロイ日時（UTC ISO 8601）が `index.html`（`<meta name="tamatsuzura-deployed-at">`）・`sw.js`（`DEPLOY_TIMESTAMP` による再デプロイ時キャッシュ更新）・`api.cgi`（`TAMATSUZURA_BUILD_*` / `TAMATSUZURA_DEPLOYED_AT`）へ自動反映されます。デプロイ後はブラウザの **表示**（モバイルでは **メニュー** → **表示**）末尾の **バージョン情報** モーダルから、クライアント側／サーバ側（ログイン済みオンライン時のみ `GET /api/system/version` で取得）のコミット・日時・一致状態、および Service Worker 稼働状態の確認と手動「更新を確認」を行えます。

## 管理 CLI (`tamatsuzura-admin`) の利用

`setup.sh` は `<INTERNAL_DIR>/bin/tamatsuzura-admin` として `TAMATSUZURA_DB_PATH`・`TAMATSUZURA_DB_BUSY_TIMEOUT_MS`・`TAMATSUZURA_SQLITE_JOURNAL_MODE`・`TAMATSUZURA_RATE_LIMIT_IPV6_PREFIX_BITS` を自動適用するラッパを生成します（実体は `tamatsuzura-admin.bin`）。これにより `--db-path` や `TAMATSUZURA_SQLITE_JOURNAL_MODE=delete`・IPv6 プレフィックス長の指定忘れを防げます。M32 より平文 `--password <pw>` 引数は廃止されたため、パスワード指定には **`--password-stdin`（パイプまたは非エコー対話 TTY 入力）** を使用してください。

```bash
# ユーザー一覧 (ラッパが DB パスとジャーナルモードを自動設定)
<INTERNAL_DIR>/bin/tamatsuzura-admin list-users

# 新規ユーザー作成 (--password-stdin 必須)
printf '%s\n' 'StrongPassword123!' | <INTERNAL_DIR>/bin/tamatsuzura-admin create-user --username alice --display-name "Alice" --password-stdin

# パスワード強制リセット (全セッション失効＋レート制限ロック自動解除)
printf '%s\n' 'NewStrongPassword123!' | <INTERNAL_DIR>/bin/tamatsuzura-admin reset-password --username alice --password-stdin

# ロック解除 (ユーザー / IP) / セッション強制失効 / 期限切れ掃除 / カウンタ再計算
<INTERNAL_DIR>/bin/tamatsuzura-admin unlock-user --username alice
<INTERNAL_DIR>/bin/tamatsuzura-admin unlock-ip --ip 203.0.113.10
<INTERNAL_DIR>/bin/tamatsuzura-admin revoke-sessions --username alice
<INTERNAL_DIR>/bin/tamatsuzura-admin purge-sessions
<INTERNAL_DIR>/bin/tamatsuzura-admin purge-rate-limits
<INTERNAL_DIR>/bin/tamatsuzura-admin purge-trash --older-than-days 30
<INTERNAL_DIR>/bin/tamatsuzura-admin purge-trash --user-retention
<INTERNAL_DIR>/bin/tamatsuzura-admin recalculate-storage

# SQLite 運用保守・診断・オンラインバックアップ (出力ファイルは自動で 0600 に保護)
<INTERNAL_DIR>/bin/tamatsuzura-admin wal-checkpoint --mode truncate
<INTERNAL_DIR>/bin/tamatsuzura-admin vacuum
<INTERNAL_DIR>/bin/tamatsuzura-admin integrity-check
<INTERNAL_DIR>/bin/tamatsuzura-admin db-info
<INTERNAL_DIR>/bin/tamatsuzura-admin backup --output ~/tamatsuzura-backup.sqlite3
```

定期保守ジョブの雛形はバンドル同梱の `crontab.example` を参照してください。

### `PERMISSION_PRESET="group"` / `"other"` 時の DB / WAL 権限運用ガイド

Web サーバ（`www-data` / `apache` / `nobody` 等）と SSH ユーザーが異なる環境では、まず最小権限の **`PERMISSION_PRESET="group"`**（`internal` `750`、`data/` `770`、DB ファイル `660`）の使用を検討してください。

- **グループ共有（`PERMISSION_PRESET="group"`、推奨）**: Web サーバ実行グループと SSH ユーザーが共有グループに属している場合、`chgrp -R <web-group> <INTERNAL_DIR> && chmod g+s <INTERNAL_DIR>/bin <INTERNAL_DIR>/data` を実行します（`bin/` にも `g+s` を付与することで、以後の `./setup.sh` 更新時に原子置換される `tamatsuzura-cgi` も共有グループを継承します）。
- **POSIX ACL（`PERMISSION_PRESET="group"`、共有グループ不可の場合）**: `setfacl` が使える環境では、Web サーバ実行ユーザー（例: `www-data`）へ限定して ACL を付与します（`./setup.sh` でバイナリを更新した際は `tamatsuzura-cgi` の ACL を再適用してください）。
  ```bash
  setfacl -m u:www-data:rX <INTERNAL_DIR> <INTERNAL_DIR>/bin
  setfacl -d -m u:www-data:rx <INTERNAL_DIR>/bin
  setfacl -m u:www-data:rx <INTERNAL_DIR>/bin/tamatsuzura-cgi
  setfacl -m u:www-data:rwX -d -m u:www-data:rwX -d -m u:<ssh-user>:rwX <INTERNAL_DIR>/data
  setfacl -m u:www-data:rw <INTERNAL_DIR>/data/tamatsuzura.sqlite3
  ```
- **その他ユーザー許可（`PERMISSION_PRESET="other"`、共有ホスティング向けフォールバック）**: `chgrp` や `setfacl` が利用できず、`group` では Web サーバから `500` エラーとなる共有ホスティング環境では `PERMISSION_PRESET="other"`（`internal` `755`、`data/` `777`、DB ファイル `666`）を指定してください。他ローカルユーザーから参照・書き込み可能になるリスクを把握したうえで使用し、必要に応じて `deploy.conf` の個別モード上書き（`INTERNAL_DIR_MODE` / `DATA_DIR_MODE` 等）で最小限に絞ってください。
- **WAL サイドカー対策**: 複数ユーザー間で SQLite の WAL モード（`-wal` / `-shm`）による権限エラーが起きる場合は `SQLITE_JOURNAL_MODE="delete"` を指定して `./setup.sh` を再実行してください（生成された `tamatsuzura-admin` ラッパにも自動的に反映されます）。

## トラブルシュート

| 症状 | 原因と対処 |
| --- | --- |
| `/api/health` が `404` または `api.cgi` の中身がそのまま表示される | ホスト側で `.cgi` 実行が許可されていないか `.htaccess` の `AllowOverride` が制限されています。Apache 設定で `ExecCGI` および `AddHandler cgi-script .cgi` が有効か確認してください。 |
| `/api/health` が `500` でエラーログに `unable to open database file` や権限エラーが出る | Web サーバが別ユーザーで動作している可能性があります。共有グループまたは `setfacl` が使える環境では `PERMISSION_PRESET="group"` に変更して `./setup.sh` を再実行し上記ガイド通り `chgrp` / `setfacl` を付与してください。利用できない共有ホスティングでは `PERMISSION_PRESET="other"` に変更して再実行してください（`-wal` / `-shm` 権限エラー時は `SQLITE_JOURNAL_MODE="delete"` も併用）。 |
| `/api/health` が `500` で共有ライブラリエラー (`GLIBC_*` / `libgmp.so.10` 等) が出る | 開発環境とデプロイ先ホストの OS・アーキテクチャ（`x86_64` Linux）・`glibc` / `libgmp` 互換性が一致していません。ターゲットホストと互換性のある環境（Docker コンテナ等）で `scripts/build-server.sh` をビルドしてください。 |
| ログインや保存など状態変更 API が `403` (`Origin` 不一致) になる | リバースプロキシ配下で TLS 終端されており、CGI 側に `HTTPS=on` が渡っていない可能性があります。`deploy.conf` で `TRUST_PROXY_HEADERS=true` を設定して再実行してください。 |
| サブディレクトリ配置で画面や API 接続が壊れる | `.htaccess` の `mod_rewrite` リダイレクトが効かず末尾スラッシュなし（例: `/editor`）のまま配信されているか、`setup.sh` を使わず `dist/web/` を直接コピーして `index.html` の `/` 基準パスが未展開のままになっている可能性があります。`AllowOverride FileInfo` を確認のうえ `./setup.sh` で配置し直してください。 |
| `/documents/<docId>` への直接アクセスが `404` になる | `.htaccess` の文書 URL フォールバック（`RewriteRule "^documents/[A-Za-z0-9_-]{1,64}/?$" ...`）が反映されていないか、`mod_rewrite` が無効です。`./setup.sh` を再実行し `AllowOverride FileInfo` を確認してください。 |
| `USE_HTTPS=true` のまま HTTP でアクセスするとログイン状態が維持されない | `Secure` 属性付き Cookie は平文 HTTP では送信されません。HTTPS でアクセスするか、検証用途のみ `USE_HTTPS=false` にしてください。 |
