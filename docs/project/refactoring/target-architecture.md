# 本来あるべき姿 設計書（Target Architecture）

本ドキュメントは、TamaTsuzura のプロダクト根幹要件（[REQUIREMENTS.md](../../REQUIREMENTS.md)）を前提に、現行ソースコードの実装経緯にとらわれず **「最初から今ある機能群（M0〜M73 相当）を設計するならば、どのような構造であるべきか」** をゼロベースで定義した目標設計書です。

評価軸・移行スタンスの前提は [README.md](./README.md) を参照してください。

---

## 0. 全体設計原則とパッケージ依存の理想形

TamaTsuzura は以下の 4 つの物理制約を同時に満たす必要があります。

1. **CGI 1 リクエスト 1 プロセス制約**: HTTP リクエスト数＝OS プロセス起動＋SQLite オープン回数に直結するため、完全ステートレスかつ最小ラウンドトリップが命。
2. **SQLite 単一ファイル制約**: 書き込みロックは DB 単位で直列化されるため、書き込みトランザクション内は集合指向 SQL・O(1) 更新で極小時間に抑える必要がある。
3. **32-bit Wasm（特に iOS WebKit）メモリ制約**: 数 MB 文書編集・差分・校正・一括入出力時に O(N²) 走査・遅延サンク鎖・文字列/JSON の多重コピーを起こすと即座にフリーズや OOM を招く。
4. **モバイルファースト PWA＋厳格 CSP**: 狭幅タッチ操作・ソフトキーボード・オフライン同期・マルチタブ整合を、外部 CDN ゼロ・インラインスクリプトゼロで成立させる必要がある。

これらを満たすため、システム全体を貫く **5 つの設計原則** を置きます。

1. **単一真実源（Single Source of Truth）**: API 契約・ドメイン型・検証規則・設定スキーマ・拡張多言語メタデータ・CSS 密度トークンを複数層で重複定義しない。
2. **不正状態の型レベル排除（Make Illegal States Unrepresentable）**: セッション境界・排他モーダル・非同期状態機械・検証前後・トランザクション種別・非負/範囲数値を ADT・Newtype・Phantom Type で表現する（ただし [coding_rules_haskell.md](../../coding_rules_haskell.md) 4-1 に従い、過度な型レベル複雑化より可読性を優先する）。
3. **一方向レイヤリングと薄い境界**: 全パッケージ・全モジュールが一方向 DAG を成し、循環回避のための寄せ集めモジュールや、JS からの DOM スクレイピングによる状態の逆流を一切置かない。
4. **データ指向・ゼロコピーに近い性能設計**: CGI の起動本数削減、SQLite の集合指向/カバリング索引/コンテンツレスまたは外部コンテンツ FTS5、Wasm の O(N) 単一パス・正格評価・`Builder`・メタ/本文分離エンベロープ・描画メモ化＋Keyed VDOM を標準とする。
5. **UI 構造の合理化による全層簡素化**: 設定・モーダル・入出力・補助パネル・モバイル下部操作を少数の汎用 UI プリミティブへ統合することで、UX の見通し向上と State/Action/View/JS/CSS の構造簡素化を同時に達成する。

### 理想のパッケージ・内部レイヤー依存グラフ

```mermaid
flowchart TD
    subgraph Shared["共通・拡張パッケージ (純粋・IO 非依存)"]
        ToText["Common.ToText (葉)"]
        CoreTypes["Common.{Validation,Document,Auth,Revision,Share,Template,Display,Macro}"]
        Algo["Common.{Myers,Diff,InlineDiff,Merge,Search,Ruby,DocLink}"]
        MdSyntax["Common.Markdown.{Syntax,Frontmatter,Inline,Slug}"]
        ApiDto["Common.Api.{Error,Envelope,Query,Dto}"]
        ExtAPI["src/extension-api (LocalizedText / ParamType / JSON)"]
        Exts["src/extensions (純粋変換・単一パス校正)"]

        CoreTypes --> ToText
        MdSyntax --> ToText
        Algo --> CoreTypes
        Algo --> MdSyntax
        ApiDto --> CoreTypes
        ExtAPI --> CoreTypes
        Exts --> ExtAPI
        Exts --> MdSyntax
    end

    subgraph ServerPkg["src/server (WAI: CGI / Warp)"]
        SrvCfg["Config / Logging"]
        SrvTx["Storage.{Tx,Time,Pool,Migrations,Schema,Error}"]
        SrvRepo["Storage.{Document,Query,Organize,Revision,Auth,RateLimit,Preferences,Share,Template,Usage}"]
        SrvMw["Middleware.* (Wai.vault)"]
        SrvHdl["Api / Handler.* / Static / Admin"]

        SrvTx --> ApiDto
        SrvRepo --> SrvTx
        SrvRepo --> Algo
        SrvMw --> SrvCfg
        SrvMw --> SrvRepo
        SrvHdl --> SrvMw
        SrvHdl --> SrvRepo
    end

    subgraph ClientPkg["src/client (Miso + GHC Wasm)"]
        ClState["State.{Device,Session,Workspace,Modal,Async} / Action.*"]
        ClEnv["ClientEnv (全ブラウザ副作用の DI 境界)"]
        ClDomain["Markdown.* / QuickPalette / Shortcuts / BackupZip / I18n.*"]
        ClUpdate["Update.* (純粋状態遷移 + ClientEnv)"]
        ClView["View.* (軽量射影・Keyed VDOM・App 非依存)"]
        ClApp["App (client-core: MVU 組立・ポストフック)"]
        ClReg["ExtensionRegistry (結線層: src/)"]
        WebBridge["src/client/web (薄い JSFFI / IDB / CM6 / SW / CSS @layer)"]

        ClState --> ApiDto
        ClState --> ExtAPI
        ClDomain --> Algo
        ClDomain --> MdSyntax
        ClUpdate --> ClState
        ClUpdate --> ClEnv
        ClUpdate --> ClDomain
        ClView --> ClState
        ClView --> ClDomain
        ClApp --> ClUpdate
        ClApp --> ClView
        ClReg --> ClApp
        ClReg -. 同梱登録のみ .-> Exts
        ClEnv --> WebBridge
    end
```

---

## 1. API 仕様・構成のあるべき姿

### 1-1. リソース指向のエンドポイント構成

認証プロトコル（`/api/auth/*`）と認証済みユーザー自身のアカウント・設定リソース（`/api/me/*`）、ワークスペース機能（`/api/workspace/*`, `/api/documents/*`, `/api/tags/*`, `/api/folders/*`, `/api/templates/*`）、および未認証公開閲覧（`/api/public/*`）を明確に分離します。

| 領域 | エンドポイント群（理想案） | 設計ポイント |
| --- | --- | --- |
| **システム** | `GET /api/health`, `GET /api/system/version` | `/api/health` は軽量 DB 疎通＋登録可否のみ。`/api/system/version` は認証済み専用 |
| **認証・セッション** | `POST /api/auth/register`, `POST /api/auth/login`, `POST /api/auth/logout`, `GET /api/auth/sessions`, `DELETE /api/auth/sessions/{session_id}`, `POST /api/auth/sessions/revoke-others`, `POST /api/auth/sessions/revoke-all` | 純粋に認証・セッション管理のみを配置。パスパラメータは `snake_case` に統一 |
| **自アカウント・設定** | `GET /api/me`, `PUT /api/me/profile`, `PUT /api/me/password`, `POST /api/me/delete`, `GET /api/me/storage-usage`, `PUT /api/me/trash-retention`, `GET/PUT /api/me/preferences`, `GET/PUT /api/me/cursors` | 退会は RFC 9110 準拠で `DELETE` ボディを避け `POST /api/me/delete`（再認証パスワード付き）。`PUT /api/me/trash-retention` は自身の表現（`TrashRetentionResponse`）を返す |
| **ワークスペース統合（CGI 最適化）** | `GET /api/workspace/bootstrap?include=documents,tags,folders,templates,preferences,cursors,storage_usage` | 通常起動やサイドバー初回展開時の 4〜8 本並列 GET を **1 リクエスト（1 CGI プロセス・1 セッション照合）** に集約可能にする。文書ダイレクト起動時は従来通り `GET /api/me` + `GET /api/documents/{id}` の最小パスを維持 |
| **文書 CRUD・バッチ** | `GET/POST /api/documents`, `GET/PUT/DELETE /api/documents/{id}`, `POST /api/documents/{id}/restore`, `DELETE /api/documents/{id}/permanent`, `PUT /api/documents/{id}/pin`, `POST /api/documents/batch`, `POST /api/documents/batch-fetch`, `GET /api/documents/{id}/backlinks` | 論理削除（ゴミ箱移動）の HTTP ステータスと応答形式を統一。`POST /api/documents/batch-fetch`（件数・総バイト上限付き）によりバックアップ／ZIP 出力時の N 回 CGI 起動を劇的に削減。`GET /api/documents` は `?tag=a&tag=b` 反復指定でカンマ含有タグも安全に検索でき、カーソルページネーション（`cursor`）にも対応 |
| **リビジョン** | `GET /api/documents/{id}/revisions`, `GET /api/documents/{id}/revisions/{revision}`, `PUT /api/documents/{id}/revisions/{revision}/metadata`, `POST /api/documents/{id}/revisions/{revision}/restore`, `GET /api/documents/{id}/revisions/compare` | 単一版取得の既定 `context=3` 無再構成高速パスを維持しつつ、一覧もカーソルまたは一貫した総数算出方式に統一 |
| **共有・公開閲覧** | `GET/PUT/DELETE /api/documents/{id}/share`, `GET /api/public/shared/{token}`, `POST /api/public/shared/{token}/unlock` | 単一サブリソースの upsert は他リソースと揃え **`PUT`** に統一 |
| **タグ・フォルダ管理** | `GET /api/tags`, `POST /api/tags/rename`, `POST /api/tags/delete`, `GET /api/folders`, `POST /api/folders/rename`, `POST /api/folders/delete` | タグとフォルダを完全対称化。Apache CGI の `%2F` 制約回避のため重複していた `DELETE /api/tags/{tag}` と `DELETE /api/tags?tag=...` を `POST /api/tags/delete`（ボディ指定）へ一本化し、スラッシュ・特殊文字含有タグでも安全に動作させる。`TagListResponse` / `FolderListResponse` の冗長配列（`tags` vs `tag_counts`）を単一表現へ統一 |
| **テンプレート** | `GET/POST /api/templates`, `GET/PUT/DELETE /api/templates/{id}` | 単体 `GET` を揃えて CRUD を完結させる |

### 1-2. 2 段階検証・構造化エラー契約・シリアライズ統一

- **構文デコードとドメイン検証の分離**:
  - HTTP リクエストボディの `FromJSON` は JSON 構造・プリミティブ型のデコード（`RawCreateDocumentRequest` 等）に専念させ、ドメイン制約検証は純粋な `validate* :: Raw* -> Either ValidationError Validated*` 層で一括実行する。
  - これにより「JSON パース失敗（構文エラー）」と「フィールド値検証失敗（ドメインエラー）」が明確に分離され、**すべてのドメイン検証エラーで確実に `ApiError.field`（例: `"title"`, `"tags"`, `"preferences.saved_searches[0].name"`）が返る契約**を 100% 保証する。
- **HTTP ステータスとドメイン詳細理由の二層エラー型**:
  - `ApiError` に汎用 HTTP 連動コード（`error`: `conflict`, `payload_too_large` 等）に加え、機械判別可能な詳細コード **`reason`（または細分化された `ApiErrorCode`）**（例: `revision_conflict`, `updated_at_conflict`, `document_in_trash`, `document_not_trashed`, `quota_documents_exceeded`, `quota_storage_exceeded`, `quota_revisions_exceeded`, `quota_templates_exceeded`, `registration_closed`, `csrf_invalid`）を持たせる。クライアントは英語 `message` 文字列に一切依存せず分岐・多言語化できる。
- **条件付き GET（`ETag` / `If-None-Match`）と冪等性**:
  - プライバシー保護のため現行の `Cache-Control: no-store`（ブラウザのディスク HTTP キャッシュへ認証済み本文を残さない）を維持したまま、`GET /api/me/preferences`（`version`）・`GET /api/documents/{id}`（`revision` + `updated_at` + `is_pinned`）・一覧/タグ/フォルダ/テンプレートへ軽量 `ETag` を返却し、**クライアント側（`Client.Api` / IndexedDB）で ETag を保持して手動で `If-None-Match` を送信・`304 Not Modified` を処理する**方式とする（`no-store` 下ではブラウザ自動送信が行われないため。共有ホスティング Apache CGI での `HTTP_IF_NONE_MATCH` 透過も事前検証する）。
  - `POST /api/documents` の `Idempotency-Key` 既存ヒット時は `200 OK`（新規作成時のみ `201 Created`）または明示ヘッダで冪等リプレイを識別可能にする。
- **JSON 出力ポリシーの統一**:
  - 省略可能フィールドの `null` 出力 vs キー省略ルールを全 DTO で統一する（例：リソース表現では明示的 `null` 許容項目を `required` かつ `nullable: true` として常に `null` 出力し、部分更新・任意メタ入力はキー省略を基本とする）。`.:?`（`null` を省略扱い）と `.:!`（`null` 拒否）の混在も解消する。

### 1-3. Servant 型契約と OpenAPI 自動契約検証

- **Servant ルートの完全型付け**:
  - `DocumentId`, `SessionId`, `ShareToken`, `RevisionNumber`, `TemplateId`, `DocumentStatusFilter`, `DocumentSortOrder`, `TagMatchMode`, `NonNegativeInt`, `PositiveInt` に `FromHttpApiData` を実装し、`Server/Api.hs` から生 `Text` の `Capture`/`QueryParam` と 16 位置引数ハンドラを排除する。
  - 複数クエリパラメータは Servant の `NamedRoutes` またはクエリレコード型へ集約する。
  - 認証済みルートのクライアント IP・事前認証済みセッション・スライディング延長および `Set-Cookie` / `X-TamaTsuzura-User-Id` 付与は、ルート属性表でゲートした WAI ミドルウェア（未認証の `/api/health` や `/api/public/*` での不要な DB 照合を回避）で完結させ、`Wai.vault`（`vault` パッケージ依存追加）経由でハンドラへ渡す。一方、ハンドラ内でユーザー ID を新規確定する未認証ルート（`handleLogin` / `handleRegister`）は Servant の `Headers` 戻り値型で直接 `X-TamaTsuzura-User-Id` を返すことで、応答方向の `IORef` 2 本と公開 API の内部ヘッダ `X-TamaTsuzura-Client-IP`・未使用 `Set-Cookie` 型を完全に撤去する。
- **OpenAPI との自動契約テスト**:
  - `docs/api/openapi.yaml` を人手だけで保守し続けないよう、テストスイート内で Servant API の全エンドポイント（パス・HTTP メソッド）および全主要 DTO の `ToJSON`/`FromJSON` サンプル・必須キー・エラーコードが `openapi.yaml` と一致することを自動検証する契約テスト（あるいは Servant からのスキーマ検証・生成補助）を組み込む。

---

## 2. DB スキーマ・永続化層のあるべき姿

### 2-1. 宣言的マイグレーションとスキーマ同値性保証

- 手書きの O(N²) カスケード分岐を廃止し、`migrations :: [(SchemaVersion, StorageTx 'ReadWrite ())]` の宣言的レジストリから現在バージョンより大きいステップを順次適用する構造とする。
- 自動テストで「最小サポート版（または初期版）から全マイグレーションを適用した DB」と「最新版 DDL で新規初期化した DB」の `sqlite_master`（テーブル・制約・インデックス・トリガ定義）を正規化比較し、新規 DB と移行 DB のスキーマ乖離（現行 `sessions.session_id NOT NULL` 欠落のような事故）を CI で 100% 防止する。

### 2-2. 厳格なスキーマ制約・正規化・時刻表現

| テーブル | あるべき制約・構造設計 |
| --- | --- |
| **時刻列全般** | **【M74 確定：Unix マイクロ秒 `INTEGER` 採用】** 抜本刷新（M77・現行 UI バックアップによるエクスポート＆インポート移行）に合わせ、全時刻列を Unix マイクロ秒 `INTEGER`（8 バイト固定・辞書順バグ不可・索引省サイズ・`CHECK` 不要で単調順序）へ統一する（運用時の軽微な留意点は `sqlite3` CLI 生参照時に `datetime(col / 1000000.0, 'unixepoch')` 変換が必要な点のみ）。なお ISO 8601 UTC 文字列を維持する構成の場合は固定 27 文字（`YYYY-MM-DDTHH:MM:SS.ffffffZ`）の `CHECK` と事前正規化を強制する |
| **`documents`** | 案 B 外部コンテンツ FTS5 向けに `seq_id INTEGER PRIMARY KEY`・`id TEXT NOT NULL UNIQUE`・`VIRTUAL` 生成列（`title_lower`, `body_lower`）を採用。`UNIQUE (id, owner_id)`（子テーブルからの複合 FK 先）、`CHECK (deleted_at IS NULL OR is_pinned = 0)`（ゴミ箱内ピン留め不可）、`CHECK (revision >= 1)`、`CHECK (storage_bytes >= 0)` |
| **`document_tags`** | `(document_id, tag)` 主キーに加え、マルチユーザー検索高速化のため `owner_id` を含めた複合 FK `(document_id, owner_id) REFERENCES documents(id, owner_id) ON DELETE CASCADE` と生成列 `tag_lower TEXT GENERATED ALWAYS AS (lower(tag)) STORED` による `(owner_id, tag_lower, document_id)` 索引を配置 |
| **`document_revisions`** | `CHECK (added_lines >= 0 AND removed_lines >= 0)`、`CHECK (revision >= 1)`。チェックポイント間隔・本文上限の整合を維持 |
| **`document_links`** | 複合 FK `(source_doc_id, owner_id) REFERENCES documents(id, owner_id) ON DELETE CASCADE`、排他制約 `CHECK ((target_doc_id IS NOT NULL AND target_title_norm IS NULL) OR (target_doc_id IS NULL AND target_title_norm IS NOT NULL))`、および重複行を防ぐ部分ユニークインデックス（`WHERE target_doc_id IS NOT NULL` と `WHERE target_title_norm IS NOT NULL`）またはサロゲート PK＋UNIQUE |
| **`document_shares`** | 複合 FK `(document_id, owner_id) REFERENCES documents(id, owner_id) ON DELETE CASCADE`。`token` のユニーク制約は 1 本のみ（重複 `CREATE UNIQUE INDEX` を撤廃） |
| **`sessions`** | 新規・移行問わず `session_id TEXT NOT NULL UNIQUE`、`CHECK (expires_at > created_at)`、`CHECK (length(token_hash) = 64)`、`CHECK (session_id <> '')` |
| **`user_preferences` / `document_templates`** | JSON 列へ `CHECK (json_valid(preferences_json))` / `CHECK (json_valid(tags_json))` を付与。テンプレートのタグ・フォルダもフォルダ/タグ一括リネーム・削除時に連動更新する |
| **`rate_limit_*`** | 意味の異なる「指数バックオフ（失敗累積＋ロック期限）」と「固定窓バースト制限（要求カウント＋窓開始時刻）」を列構造で明確分離（または 2 テーブル分離）し、`kind`, `username`, `ip_bucket`, `token_hash` を構造化列＋専用インデックスとして `substr/instr` フルスキャンを撤廃 |

### 2-3. FTS5 全文検索・索引・クエリ・使用量・接続プールの理想設計

1. **スケーラブルな FTS5 設計**:
   - **本文・タイトルのみ FTS5 索引対象とし、`folder` を FTS5 から分離する**: フォルダ名変更・一括フォルダ移動で無関係な数百件の本文が再トークナイズされるロック爆発を構造的に根絶する。フォルダ語句の検索は `(owner_id, deleted_at, folder)` のカバリング索引スキャン（本文 BLOB 非読込）で高速処理する。
   - **本文二重保持（`%_content` 約 1 倍分）の排除と SQLite FTS5 整合制約への適合【M74 確定：案 B 採用】**: 現行 `documents` は `TEXT PRIMARY KEY` であり明示 `INTEGER PRIMARY KEY` を持たないため（`VACUUM` で暗黙 `rowid` が変化し得る）、かつ `lower()`＋`tokenize='trigram case_sensitive 1'` を採用しているため、無条件に `content='documents', content_rowid='rowid'` へ切り替えると `VACUUM` 後の索引破損および `integrity-check` / `rebuild` 破綻を起こす。以下 2 案を比較検証した結果（SQLite 3.46.1 実測および `direct-sqlite` バンドル SQLite3 内蔵を確認済み）、移行後構造に優れた **案 B を採用** する（いずれも削除・更新時は FTS5 専用の `'delete'` コマンドトリガを使用する）：

     | 比較観点 | 案 A：コンテンツレス FTS5 (`content=''`) ＋ `document_fts_map` 維持 | **案 B（採用）：外部コンテンツ FTS5 (`content='documents', content_rowid='seq_id'`) ＋ `VIRTUAL` 生成列** |
     | --- | --- | --- |
     | **中間テーブル (`document_fts_map`)** | 必要（1 テーブル＋同期トリガが残存） | **不要（完全廃止）**。`documents_fts.rowid = documents.seq_id` で直接 1:1 対応 |
     | **SQLite 標準 `rebuild` コマンド** | 不可（元コンテンツ非保持のためアプリ側全件再投入が必要） | **利用可能**（1 クエリで `documents` から完全再構築） |
     | **SQLite 標準 `integrity-check`** | 内容照合をスキップ（転置構造のみ検査） | **完全照合可能**（`documents` 本文との不整合を直接検知） |
     | **`VACUUM` 安全性・`lower()`＋`trigram` 整合** | 安全・整合 | **安全・整合**（明示 `seq_id INTEGER PRIMARY KEY`＋`VIRTUAL` 生成列 `title_lower`/`body_lower` で実測確認済み） |
     | **通常読取／書込コスト・容量** | `%_content` 削減（`%_data` は残存）。検索時は `document_fts_map` 経由で結合 | `%_content` 削減（`%_data` は残存）。`VIRTUAL` 生成列は通常クエリ非評価・ディスク消費ゼロ、`seq_id` 直接 B-tree 結合で最速 |
     | **移行コスト** | 既存 DB から `自動マイグレーション` で無損失移行可能 | `documents` 主キー構造刷新を伴うため移行コスト大（**M77 では現行 UI バックアップによるエクスポート＆インポート移行を採用**） |

   - **マルチユーザー所有者スコープ**: `owner_id UNINDEXED` だけでは FTS5 `MATCH` の転置走査自体は絞れないが、案 B では `documents_fts.rowid` が `documents.seq_id`（`INTEGER PRIMARY KEY`）に直接一致するため中間テーブル無しで即座に `JOIN documents d ON d.seq_id = documents_fts.rowid WHERE d.owner_id = ?` で絞り込める（あわせて `document_tags` へ `(owner_id, tag_lower, document_id)` 索引を持たせ、非相関 `UNION` の全ユーザー走査を排除する）。
   - **省メモリスニペット生成**: ヒット頁の本文を全件メモリ展開せず、SQLite `SQLite.fold` で 1 件ずつ逐次スニペット・一致件数・先頭一致行を抽出して即座に本文を解放する（最大数 MB の 1 文書分ピークメモリに抑える）。
2. **インデックスの最適化**:
   - 包含関係にある冗長インデックス（`idx_documents_owner_deleted_updated` 等）や完全重複インデックス（`idx_document_shares_token`）を排除する。
   - クエリ実態に一致する複合・部分インデックスを配置する：
     - `sessions (user_id, expires_at)`（アクティブセッション一覧・件数・失効）
     - `documents (owner_id, is_pinned DESC, updated_at DESC, id ASC) WHERE deleted_at IS NULL`（稼働中一覧を小さく高速に）
     - `documents (owner_id, deleted_at DESC, id ASC) WHERE deleted_at IS NOT NULL`（ゴミ箱一覧・期限パージ）
     - `documents (owner_id, deleted_at, folder)`（フォルダ集計カバリング）
     - `rate_limit_* (updated_at, locked_until)`（期限切れ掃除カバリング）
3. **集合指向 SQL とストリーミング**:
   - 一括文書操作（フォルダ移動・タグ追加/削除・ピン・ゴミ箱・復元・完全削除）は `WHERE owner_id = ? AND id IN (...)` や一時 CTE / `VALUES` による数クエリで完結させ、200 文書×50 タグの 10,000 ループ SQL を撤廃する。
   - カーソル一括保存は `INSERT ... ON CONFLICT(user_id, document_id) DO UPDATE SET ... WHERE excluded.updated_at >= user_cursor_positions.updated_at` による単一集合操作＋単一所有者検査へ集約する。
   - リビジョン巻戻しは `WHERE document_id = ? AND revision BETWEEN ? AND ? ORDER BY revision DESC` の単一クエリを `SQLite.fold` でストリーミング適用し、O(1) メモリ上限を維持しつつクエリ数を 1 本化する。
   - 保存時の不要な `SELECT COUNT(*)` は `currentRev`（欠番なし追記型）参照へ置換する。
4. **使用量カウンタの一貫管理**:
   - `user_storage_usage` の計上対象（文書本文/メタ・リビジョン差分/メタ・設定・テンプレート・リンク）を明確に定義し、差分更新ロジックを `Storage/Usage.hs`（または SQLite トリガ）に単一集約して更新漏れ・ドリフトを防ぐ。
5. **Warp 接続プール (`StoragePool`) の堅牢化**:
   - `Either StorageError a` の `Left (SqliteOperationError ...)` 返却時も障害接続を破棄してプールへ戻さない契約にする。
   - 待機キューを `Data.Sequence`（O(1)）へ変更し、設定可能な取得タイムアウト（超過時は明確な `StoragePoolTimeout` → `503 Service Unavailable`）を備える。

---

## 3. 共通層・拡張機構（`common` / `extension-api` / `extensions`）のあるべき姿

### 3-1. モジュール分割と単一実装基盤

- **葉モジュール `Common.ToText`**: 外部依存ゼロの極小モジュールとして独立させ、`ToText` のためだけに全パッケージが `Common.Ruby` や Markdown パーサへ推移依存する構造を解消する。
- **Markdown 構文共通基盤（`Common.Markdown.*`）**:
  - `Common.Markdown.Syntax`: コードフェンス状態 (`FenceState`)・インデント計測・ATX 見出し・水平線・引用・インラインコードスパン保護・URL 保護・UTF-16 位置/クランプ。
  - `Common.Markdown.Frontmatter`: YAML Frontmatter の単一厳格パーサ／分離器（`---` / `...`・YAML 検証）。`Common.DocLink`, `Extensions.MarkdownFormatter`, `Extensions.MarkdownStructureTools`, `Client.Markdown`, `Client.BackupZip` の全 5 箇所で共有し、挙動不一致や Frontmatter 破壊バグを根絶する。
  - `Common.Markdown.Inline` & `Common.Markdown.Slug`: 括弧リンク・強調デリミタ・Wiki リンク・見出しスラッグ生成・プレーンテキスト抽出を単一アルゴリズムへ統一（`Common.Text`・`Extensions.MarkdownStructureTools`・`Client.Markdown` の 3 重実装を撤廃）。
- **多相 Myers エンジン (`Common.Myers`)**:
  - 行差分（`Common.Diff`）とトークン差分（`Common.InlineDiff`）で共有する線形空間 Myers アルゴリズムを `MyersEnv` レコード＋多相要素型で 1 実装化し、予算制御・共通接頭辞/接尾辞トリミングを一元化する。
- **ドメイン別サブモジュールと共通設定型**:
  - `Common.Display`（テーマ・文字サイズ・書体・行間・幅・書字方向・ロケール等 7 Enum）と `Common.Macro`（`MacroStore` / `MacroSlot` / `MacroStep`）を `src/common/` に昇格させ、`Common.Preferences` ⇔ `Client.OfflineSync` / `Client.Macro` の二重定義および型なし `Aeson.Value`・上限ドリフト（64 vs 128 文字）を根絶する。
  - `Common.Api` は共通エンベロープ・エラー・クエリ基盤に限定し、文書/整理 DTO はドメインモジュールまたは `Common.Api.{Document,Organize,Auth,Preferences,Revision,Share,Template}` へ一貫配置する。
  - `src/common/test/` と `src/extensions/test/` もドメイン別テストモジュールへ分割する。

### 3-2. 型による保証範囲と効率的 JSON シリアライズ

- **検証前後・非負数値・直和型**:
  - `NonNegativeInt`, `PositiveInt`, `TrashRetentionDays`, `WritingGoal`, `ConflictIndex` を導入し、全 DTO の手書き `cnt < 0` 検査を撤廃する。
  - `SavedSearch` は `Common.Api` の `TagFilter` / `FolderFilter` / `SearchQuery` を再利用し、矛盾する絞り込み条件を型で禁止する。
  - `Share` DTO 群を直和型（`SharePasscodeUpdate = KeepPasscode | ClearPasscode | SetPasscode !SharePasscode`、`PublicSharePayload = ShareLocked !(Maybe UTCTime) | ShareUnlocked !PublicSharedDocument`、`DocumentShareState = NotShared | Shared !DocumentShareInfo`）へ刷新する。
  - `Document` は `DocumentSummary`（または `DocumentMeta`）を合成し、`RevisionDetail` も `RevisionSummary` を合成してフィールド・JSON 実装の重複をなくす。
  - `MergeOutcome` / `DocumentBatchResponse` / `RevisionCompareResponse` から派生可能な冗長カウンタ／フラグを外し、不整合を型レベルで消す。
  - `ValidationError` をドメイン別または構造化 `FieldValidationError !ValidationField !ConstraintError` に再編し、`Common.Preferences` の `Either ApiError` や `Either Text` の分裂をすべて統一検証型へ揃える。
- **ゼロ中間 AST シリアライズ**:
  - 全 DTO へ `Aeson.pairs` による明示 `toEncoding` を基本として実装し、5 MiB 本文や 256 KiB 設定のシリアライズ時に中間 `Aeson.Value` ツリーを構築しない（`Generic` + `DerivingVia` を採用する場合は GHC Wasm バイナリサイズ増分を実測確認する）。
  - `DocumentId` 等へ `ToJSONKey` / `FromJSONKey` を実装し、`Map DocumentId v` の手書き `KeyMap` 変換を撤廃する。

### 3-3. `ExtensionApi` の理想設計（疎結合・多言語・外部 Wasm 対応）

- **厳格な値型と矛盾排除**:
  - `ExtensionId`, `CommandId`, `ExtensionCommandKey = ExtensionCommandKey !ExtensionId !CommandId` にスマートコンストラクタを設け、`validateExtensionRegistry` で空 ID・重複 `paramKey`・選択値整合まで完全検証する。
  - `Extension.commands :: !(NonEmpty ExtensionCommand)` で空コマンド拡張を型レベル禁止し、未使用の `transformBuffer` を撤廃する。
  - `ExtensionParamSpec` の型と制約を直和型 `ExtensionParamType`（`ParamSelect !(NonEmpty ExtensionParamOption) !Text` | `ParamInt !(Maybe Int) !(Maybe Int) !Int` | `ParamBool !Bool` | `ParamText !Text !Int`）へ統合する。
  - `ExtensionMetadataPatch` の二重 `Maybe` を `data PatchField a = KeepField | SetField !a` へ、`ExtensionContext.locale` を `ResolvedLocale` ADT へ置換する。
  - 4 つの `Bool` フラグ（`supportsSaveHook`, `promptOnRun` 等）を矛盾不可能な実行プロファイル型へ整理する。
- **拡張自己完結の多言語化と構造化エラー**:
  - `data LocalizedText = LocalizedText { defaultText :: !Text, translations :: !(Map ResolvedLocale Text) }` と `ExtensionError`（コード＋ローカライズ文言）を導入し、拡張自身がメタデータ・パラメータ・サマリ・診断・エラーの多言語辞書を提供する設計とする。
  - これにより `Client/I18n.hs` からの同梱拡張 270 行ハードコードと、拡張内部での日本語エラー文字列逆翻訳を完全に撤去でき、将来の外部 `.wasm` 拡張もそのまま多言語対応できる。
- **JSON 境界契約**:
  - `ExtensionContext`, `ExtensionResult`, `ExtensionDiagnostic`, `ExtensionMetadata` 等の全公開型に `ToJSON`/`FromJSON` を実装し、将来の外部 `.wasm` / Web Worker 境界プロトコルを今から検証可能にする。

### 3-4. 32-bit Wasm・数 MB 文書向けアルゴリズムとメモリ原則

- **最悪 O(N) 保証**: 未閉鎖バッククォート・未閉鎖強調デリミタ・ネスト括弧 `[[[[...` に対し、必ず失敗済みデリミタ集合や事前対応表を用いて最悪 O(N) を保証する。
- **単一パス・ゼロ文字タプル展開**: 校正エンジン（`JapaneseProseLint`）やテキスト変換は、段落文字の 4 タプル／`[Char]` 展開や 75 パス反復・ループ内文字列生成を禁止し、事前構築済みルールテーブルに対する単一走査＋診断上限到達時の早期打ち切りで 5 MiB 文書でも数 MB 以下のピークヒープに収める。
- **正格評価と `Text.Lazy.Builder`**: すべての再帰ループのアキュムレータに `!` を付与し、大量の行・文字列連結（diff 描画・HTML 生成・変換出力）には `Data.Text.Lazy.Builder` を標準採用する。`mRawRange == Nothing` 時の不要な UTF-16 全文計測もスキップする。

---

## 4. サーバ実装 (`src/server/`) のあるべき姿

### 4-1. 型安全なトランザクションモナド（`Storage/Tx.hs`）

生の `SQLite.Connection` と `IO (Either StorageError a)` の 8 段ネストを撤廃し、トランザクションの読み書き権限をコンパイル時に保証する軽量モナドを導入します。

```haskell
data TxMode = ReadOnly | ReadWrite

newtype TxConn (m :: TxMode) = TxConn SQLite.Connection

newtype StorageTx (m :: TxMode) a = StorageTx
    { unStorageTx :: ReaderT (TxConn m) (ExceptT StorageError IO) a
    } deriving newtype (Functor, Applicative, Monad, MonadIO, MonadError StorageError)

-- 読み取り専用クエリは ReadOnly / ReadWrite 両方のトランザクション内で呼べる
loadDocumentInTx :: DocumentId -> StorageTx m (Maybe DocumentRow)

-- 書き込みクエリは ReadWrite トランザクション内でのみ呼べる（ReadOnly 内ではコンパイルエラー）
insertDocumentInTx :: ValidatedDocument -> StorageTx 'ReadWrite ()

runReadTx      :: StorageHandle -> StorageTx 'ReadOnly a  -> IO (Either StorageError a)
runImmediateTx :: StorageHandle -> StorageTx 'ReadWrite a -> IO (Either StorageError a)
```

あわせて、`updateDocumentAt` と `restoreDocumentRevisionAt` で重複する楽観ロック再試行パターンを `withOptimisticRetry` コンビネータへ共通化し、3 重重複している SQLite 接続オープン＆初期化を単一関数 `openConfiguredConnection` に集約します。

### 4-2. ドメイン別モジュール分割とレガシー撤去

| 層 | あるべきモジュール構成 | 解消される課題 |
| --- | --- | --- |
| **設定** | `Server/Config.hs`（`ConfigError` ADT＋`HttpSecurityConfig`, `AuthSessionConfig`, `StorageConfig`, `WarpConfig`, `AdminConfig` に責務分離）＋単一の `Origin` パーサ | `Auth/Cookie.hs` へのプロキシ/HSTS 混在、`Either Text` エラー、8 箇所の有界整数パーサ重複、Origin 二重実装 |
| **ミドルウェア** | `Server/Middleware/{Security,BodyLimit,AuthContext,ErrorNormalize,Cgi}.hs` | Warp での二重適用、`IORef` 2 本の応答ハック（認証済みルートはルート属性表ゲート付き `AuthContext` ミドルウェア＋`Wai.vault`、`login`/`register` は Servant `Headers` 直接返却）、公開 API への内部ヘッダ漏洩、ハードコードパス 4 分散 |
| **ハンドラ** | `Server/Handler/{Health,Auth,Account,Preferences,Document,Revision,Organize,Template,Share,PublicShare}.hs` ＋ 共通 `withAuthRateLimit` ガード | `App.hs` 2,074 行の肥大化、Argon2id レート制限 6 ハンドラ重複、12 種のアプリ構築ラッパ乱立（`ServerAppOptions` レコード 1 本へ統合） |
| **ストレージ** | `Server/Storage/{Tx,Time,Error,Connection,Pool,Migrations,Schema,Usage,IndexSync,Maintenance,Document,DocumentQuery,Organize,Backlink,Trash,Revision,Auth,RateLimit,Preferences,Share,Templates}.hs` | `Storage.hs` 2,604 行・`Schema.hs` 1,695 行の肥大化、`Logging.hs -> Schema.hs` 逆転依存、未使用エクスポート 20+ 個の整理、`FromRow` レコード化による 14 列タプル排除 |
| **運用・ログ** | `Server/Admin/{Cli,Handlers}.hs`、`CgiMain.hs` 含む全エントリポイントの JSONL 構造化ログ統一 | 219 行手書き CLI パーサ＋330 行単一ディスパッチ、CGI プレーンテキスト stderr の不統一 |

---

## 5. クライアント Haskell (`src/client/src-core/`) のあるべき姿

### 5-1. セッション境界・排他モーダル・状態機械の直和型モデル

150 フィールドが平坦に並ぶ `ClientState` を **ライフサイクル階層＋排他直和型** へ再設計します。

```haskell
data ClientState = ClientState
    { device  :: !DeviceState   -- 端末設定・ビューポート・ルーティング・ロケール・ネットワーク・SW・トースト
    , session :: !SessionState  -- 認証・ワークスペース・公開共有を排他分離
    }

data SessionState
    = SessionBooting !BootState
    | SessionUnauthenticated !AuthFormState !RegistrationPolicy
    | SessionPublicShare !PublicShareViewState
    | SessionWorkspace !WorkspaceAuthMode !WorkspaceState

data WorkspaceAuthMode
    = ModeOnline !AuthSessionResponse
    | ModeOffline !UserProfile
    | ModeSwrPending !UserProfile !SwrContext

data WorkspaceState = WorkspaceState
    { documents    :: !DocumentListState    -- 一覧・フィルタ・ページネーション・遅延ロード (AsyncData)
    , activeEditor :: !(Maybe ActiveEditor) -- 選択中文書・ドラフト・ダーティ・保存中・統計・キャッシュを一体化
    , inspector    :: !(Maybe InspectorTab) -- 文書インスペクタ (Outline | Organize | Diagnostics)
    , history      :: !(Maybe HistoryView)  -- リビジョン履歴・比較ビュー
    , offline      :: !OfflineState         -- LruCache / pendingSaves / conflicts / SyncLockState / ActiveSyncJob
    , prefsSync    :: !PrefsSyncState       -- 設定・カーソル同期
    , batchJob     :: !(Maybe ActiveBatchJob) -- 排他な一括出力/復元/インポート進行状態
    , activeModal  :: !(Maybe ActiveModal)  -- 全排他モーダルを単一 ADT へ集約
    , activeConfirm :: !(Maybe ConfirmDialog) -- 全確認ダイアログを単一 ADT へ集約
    , activeMenu   :: !(Maybe ActiveMenu)   -- オーバーフロー/行メニューを単一 ADT へ集約
    }
```

この構造がもたらす型レベル保証：

- **アカウント切替・ログアウト・401 失効時のデータ残留が型レベルで不可能**: `session = SessionUnauthenticated ...` へ切り替えるだけで全ワークスペース状態が破棄され、現行 146 行×3（計 440 行）の手書きリセット関数が消滅する。
- **モーダル・確認・メニューの排他漏れと閉鎖時メモリ残留が消滅**: `hasBlockingModalOpen` が `isJust ws.activeModal || isJust ws.activeConfirm` の 1 行になり、閉じたモーダル（アカウント設定 36 フィールド・バックアップ 23 フィールド等）のメモリが即時解放される。
- **文書未選択時のダーティ状態や保存中孤立状態が表現不可能**: `selectedDocument` と `draft`・`savingOp`・`editorStats`・`previewCache` が `ActiveEditor` に一体化される。
- **`AsyncData e a` と `SecretText` の標準化**: 20 個超の `isLoading*`/`*Error`/`Maybe *` 袋詰めを `AsyncData` へ、5 箇所の手書きマスク `Show` を `SecretText` へ統一する。

### 5-2. 型安全な Action・単一効果分類器・バッチジョブの整理

- **全ドメイン別サブアクション化**: フラットに残っている `ClientAction` を全ドメイン別サブアクション型へ整理し、`Action.*` 配下へ集約する。
- **単一網羅分類器**: 6 箇所に重複している約 2,900 行の分類関数を、`data ActionEffects = ActionEffects { flushPendingBody :: !Bool, affectPreview :: !Bool, affectWritingStats :: !Bool, closeOverflowMenus :: !Bool, mayChangeDocument :: !Bool, affectLinkCandidates :: !Bool }` を返す **1 関数 `classifyAction :: ClientAction -> ActionEffects`**（既定 `noSideEffects` からのレコード差分指定）へ統合する。`_ ->` なしの `-Werror` 網羅性保証を維持しつつ、新規アクション追加時の変更箇所を 6 箇所→1 箇所へ削減する。
- **世代番号・ハンドルの型安全化とバッチ引数の解消**: `newtype SessionSeq`, `newtype ReqSeq tag`, `newtype JsHandle tag` を導入し、バッチループの継続コンテキストは `WorkspaceState.batchJob :: Maybe ActiveBatchJob` 側で保持することで、10〜11 引数（7 連続 `!Int`）アクションと `Update/BackupExport.hs` の復元ハンドラ重複を根絶する。

### 5-3. レイヤリング健全化・モジュール分割・DI 徹底・Miso 性能最適化

- **一方向依存の回復**: 全 `View/*` から `Client.App` の import を禁止し、`State` / `Action` / 純粋クエリ層のみに依存させる。これにより任意の `Update/*` 変更時に全 `View/*`（約 1.3 万行）が連鎖再コンパイルされる問題を解消する。
- **巨大モジュールの責務分割**:
  - `OfflineSync.hs` (4,059 行) → `Settings`, `BrowserEnv`, `OfflineStore`, `PrefsStorage`, `SyncModel`（`OfflineStore` 56 フィールドの巨大レコードを関心事ごとの小さなポート型へ分割）。
  - `Markdown.hs` (5,541 行) → `Markdown.{Ast,Parser,Outline,Render.Miso,Render.Html,Render.Novel}`（通常／検索レンダラを `Maybe PreviewSearchSpec` で 1 系統化）。
  - `I18n.hs` (6,095 行) → ドメイン別カタログ `I18n.{Core,Auth,Documents,Editor,Revisions,Backup,Settings}` + ロケールごとの `LocaleFormatter` レコード（`isEnglishMessages` 二値分岐と拡張 ID ハードコード 270 行を撤廃）。
  - `View/Modals.hs` (4,078 行) → モーダル別モジュール + 共通部品（`modalShell`, `emptySlot`, `segmentedControl`）。
  - `Update/Core.hs` / `State/Helpers.hs` / `Logic.hs` → ドメイン別の小共有モジュールへ再配属。
- **`ClientEnv` DI の徹底**: `Update/*` からの直接 `Ffi.*` 呼び出し（`readLocationOrigin`, `scrollElementIntoViewById`, `discardBootPrefetch`）を全廃して `ClientEnv` へ収容し、認証応答ガードも `guardAuthResponse` へ統一する。
- **描画メモ化・Keyed VDOM・大容量本文境界**:
  - Export 変換結果、Backup/ZIP 復元計画、マージプレビュー差分、コマンドパレット候補、公開共有 AST、履歴/比較 `ParsedDiff`、ハイライト済みコードトークンを状態側へメモ化し、`View/*` 内の毎描画フル再計算をゼロにする。
  - 文書一覧・リビジョン一覧・診断行・アウトライン・Markdown ブロックへ Miso 1.15 の **Keyed VDOM（`Miso.Property.key_` / `keyProp` 等、`miso-1.15.0.0` 公開 API 準拠）** を導入し、重い領域は軽量メタ比較やコンポーネント境界で不要再構築を抑止する。
  - IndexedDB の大容量本文操作（`putCachedDocument`, `getCachedDocument`, `saveDraft`, `putPendingSave`）も `Ffi.hs` 同様のメタ JSON＋生本文エンベロープ分離へ統一し、静的ラベルの `MisoString` 事前エンコードと `Text.Lazy.Builder` を導入する。

---

## 6. Web / JS / CSS・UI 仕様のあるべき姿

### 6-1. UI 仕様の合理化（UX と全層簡素化の両立）

機能数が増えた現在、個々の機能を削るのではなく **「入口・入れ物・レイアウトのプリミティブを統一する」** ことで、操作の見通しを良くしながら State/Action/View/JS/CSS を劇的に簡素化します。

| 対象 UI | 現状の肥大・分散 | あるべき UI 構造 | 波及する簡素化効果 |
| --- | --- | --- | --- |
| **設定 UI 全般** | 6 箇所に分散（ヘッダ直下の表示設定バー、モバイル詳細ボトムシート、アカウント設定モーダル、拡張フルペイン、ショートカットモーダル、統計内 CPM）＋同期設定 UI が 2 箇所で重複 | **単一のタブ付き「設定モーダル」**（`表示・執筆` / `拡張機能` / `ショートカット` / `アカウント・同期` / `アプリ情報`）へ集約。ヘッダには高頻度トグル（テーマ切替等）＋「設定」ボタンのみ配置 | 表示設定バー（562 行）・モバイル専用詳細ボトムシート＋Escape ハック・拡張フルペイン（321 行）・重複同期 UI を撤廃 |
| **モーダル・確認ダイアログ** | 20 独立スロット＋5 種超の確認ダイアログ＋マクロ「繰返再生」独立モーダル | 単一 `ActiveModal` + 共通 `ConfirmDialog` + 共通モーダル外殻。マクロ繰返再生はマクロ管理またはパレット内ステップへ統合検討 | 20+ 個の開閉フラグ・`hasBlockingModalOpen` 17 条件手書き OR・JS 側モーダル識別ハックを撤廃 |
| **ヘッダ・ツールバー・入出力導線** | PC ヘッダ 14 項目・PC ツールバー 25+ 項目・クイック切替/コマンド 2 重ボタン・入出力 5 導線 | ランチャー入口を 1 本化（`⌘K`/`⌘⇧P` 両ショートカット維持）。PC ツールバーも主要 7〜8 操作＋構造化 `…` メニューへ整理。入出力を **文書単位（形式変換・出力）** と **ワークスペース単位（バックアップ・取込＋D&D）** の 2 系統に統一 | 重複ボタン・冗長アクション・ツールバー 612 行の複雑さを大幅削減 |
| **文書コンテキスト補助パネル** | 8 系統の補助 UI が異なる開閉・配置ルールで混在 | 拡張パネルを設定モーダルへ移管し、文書コンテキスト系（**アウトライン / 整理・バックリンク / 校正診断**）を共通の **「文書インスペクタ（タブ切替ドロワー）」** へ統一（履歴のみ独立比較ビューとして維持） | パネル相互排他・ショートカット判定・レスポンシブ CSS の組み合わせ爆発を解消 |
| **モバイル片手下部バー & 一括フォルダ選択** | `bottomMode` で View が完全二股分岐（540 行超の CSS、`isSwrPending` ガード漏れ実バグ発生）。一括フォルダ移動に `<datalist>` 残存 | 単一 DOM 構造＋CSS 順序／利き手属性で上下・左右を切替。一括フォルダ移動も整理パネルと共通のインライン候補チップ UI へ統一 | View 二股分岐とガード漏れバグを根絶し、モバイル方針と完全一致 |
| **設定データ分離** | `DisplaySettings` 25 項目に同期設定・端末レイアウト・一時開閉・前回エクスポート設定が混在 | **`SyncedDisplayPrefs`（同期対象 12 項目）** と **`DeviceLayoutPrefs`（端末固有設定）** を型・ストレージともに明確分離 | JS 側 13 項目手書きホワイトリスト (`scrubSyncedDisplaySettingsToGuest`) とフォールバック欠落ドリフトを根絶 |

### 6-2. CSS アーキテクチャ刷新

- **Cascade Layers の導入と 2 つの重要制約**:
  ```css
  @layer tokens, base, components, layout, density, utilities, print;
  ```
  ファイル読み込み順に依存する脆いカスケードを廃止し、層ごとの優先順位を宣言的に保証する。ただし CSS Cascade Layers 仕様上、以下 2 点を厳守する：
  1. **CodeMirror 6（`style-mod`）無層 `<style>` との共存**: CodeMirror 6 はランタイムで無層（unlayered）`<style>` を注入し、無層の通常ルールは全 `@layer` 通常ルールに勝つため、`.cm-*` 上書きは `EditorView.theme(...)` 側へ寄せるか意図的に無層（`@layer` 外）で管理する。
  2. **`!important` の優先順位逆転防止**: `@layer` 内では `!important` の強さが層順と逆転（先頭層が最強）するため、`@layer print` より前の層（`prefers-reduced-motion` 等）から `!important` を除去して設計を整合させる。
- **密度のトークン化＋単一属性**:
  - JS 側（`matchMedia('(max-width: 600px)')` の初期評価＋`change` リスナー追従、およびユーザー設定 `auto|standard|compact`）で単一属性 `data-effective-density="standard|compact"` を `<html ...>` に設定し、`tokens.css` 側で `--tt-ctrl-h`, `--tt-ctrl-px`, `--tt-ctrl-py`, `--tt-ctrl-font`, `--tt-bar-px`, `--tt-bar-py` 等の密度トークンを切り替える（初回ペイント時の跳ねを防ぐため起動画面スタイルは属性未設定時の既定値と整合させる）。
  - これにより 934 セレクタに及ぶ `:root[data-layout-density="compact"]` と `@media (max-width: 600px) :root[data-layout-density="auto"]` の二重コピペ（約 3,000〜4,000 行）を撤廃する。
- **責務別ファイル構成・3 ブレークポイント・トークン統一**:
  - マイルストーン年代順の 15 ファイルを、責務別（`tokens.css`, `base.css`, `layout.css`, `components/{buttons,header,sidebar,editor,preview,inspector,modals,diff,public-share}.css`, `print.css`）へ再編する。
  - `@media` 幅ブレークポイントを **3 段階**（`>= 900px` デスクトップ / `<= 600px` コンパクトモバイル / `<= 359px` 極狭セーフガード）へ統一する。
  - `z-index` を `tokens.css` の名前付きレイヤートークン（`--tt-z-sticky` 〜 `--tt-z-recovery`）に集約し、1 刻み過密衝突を解消する。
  - `@media print` を独立 `print.css` に集約し、テーマ変数リセットにより `!important`（現行 105 箇所）とハードコード色を大幅削減する。

### 6-3. 薄い JSFFI 境界と Web モジュール設計

- **DOM スクレイピング＋疑似 `.click()` の完全廃止**:
  - モーダル・パネル・Zen・トーストの優先順位と開閉状態は Miso の `ClientState` が唯一の真実源とする。JS は正規化イベント（`EscapePressed`, `GlobalShortcut`）を Wasm へ送るだけとし、`document.querySelector(...).click()` や二重 `requestAnimationFrame` フラグ抑止ハックを撤廃する。フォーカストラップのみ純粋な DOM 補助として残す。
- **責務別モジュール分割と単一名前空間**:
  - `offline-store.js` (2,646 行) を `idb-repo.js`（IndexedDB 専任）・`browser-env.js`（ビューポート/ポインタ/OS/タイムゾーン/ロケール）・`tab-sync.js`（`BroadcastChannel`＋分散ロック）・`display-dom.js`（DOM 属性・テーマ色適用）・`offline-search.js` へ分割する。
  - `editor-entry.js`（78 フィールド）を純粋な CodeMirror 6 アダプタに限定し、印刷・フォーカス・スクロール・分割リサイズ等の一般 DOM 操作を独立した `ui-bridge.js` へ分離する。
  - ライフサイクル（`pagehide`/`beforeunload`/`visibilitychange`/`online`）を単一コーディネータで調停し、グローバル橋渡し 17 変数を単一名前空間 `globalThis.__tamatsuzura` へ、共通定数（ストレージキー・正規表現・キャッシュ接頭辞）を単一ファイル `bridge/constants.js` へ集約する。
- **IndexedDB ストア分離と安全なバージョン移行**:
  - `user_ext_prefs` から高頻度更新の `recentDocIds`（`user_local_state`）と大容量オフラインキャッシュ `cachedTemplates`（`cached_templates`、最大 6.4 MiB）を分離し、文書オープンごとの巨大 JSON 再シリアライズ・書換増幅を根絶する。
  - `upgradeTamatsuzuraDb` は `event.oldVersion` ベースの段階マイグレーションとし、毎回全件カーソル走査しない構造にする。
- **プロトコル統一と低頻度コードの遅延ロード**:
  - FFI 戻り値エンベロープを単一形式（`{ ok: true, data }` / `{ ok: false, code, message }`＋大容量本文の 2 引数/エンベロープ分離）へ統一し、旧ショートカット個別イベントも汎用 `builtinShortcut` へ統合する。
  - 低頻度な `zip-reader.js`（756 行）と `zip-writer.js`（291 行）は初期バンドル・`modulepreload` から外し、モーダル利用時の動的 `import()` へ切り替える。

---

## 7. 横断規約（関数の粒度・命名規則・テスト構造）のあるべき姿

### 7-1. モジュール・関数の粒度ガイドライン

| 対象 | 推奨目安 | 分割トリガ |
| --- | --- | --- |
| **モジュール行数** | 200〜600 行 | 1,000 行超、または 2 つ以上の独立した責務が同居した時点で分割 |
| **関数行数** | 10〜50 行 | 100 行超、またはネスト 4 段超で純粋ヘルパ・サブ関数・コンビネータへ抽出 |
| **関数引数数** | 1〜4 個 | 同型プリミティブが 3 個以上連続する、または総引数 6 個超で名前付きレコード化 |
| **テストファイル** | 全パッケージでドメイン別分割 | `common/test`・`extensions/test` も `server/test`・`client/test` 同様にドメイン別分割 |

### 7-2. 命名の一貫基準（[coding_rules_haskell.md](../../coding_rules_haskell.md) 準拠）

| 対象 | あるべき命名規則 | 解消する現状の不統一 |
| --- | --- | --- |
| **レコードフィールド** | `DuplicateRecordFields + NoFieldSelectors + OverloadedRecordDot` を前提に **型名接頭辞を付けない短い意味名**（例: `tpl.id`, `share.expiresAt`, `search.query`） | `tpl*`, `ss*`, `share*`, `pubShare*`, `macro*`, `psj*`, `reqTpl*` 等の冗長・混在接頭辞 |
| **開閉状態** | 排他モーダル/パネルは直和型で表現し `Bool` を消去。残るトグルは `isOpen` に統一 | 11 通りの命名（`isOpen`, `modalOpen`, `isHistoryOpen`, `accountModalOpen`, `tplModalOpen` 等） |
| **`newtype` 展開** | `unWrap` に統一（[coding_rules_haskell.md](../../coding_rules_haskell.md) §8 準拠） | 位置引数 `newtype` と `{ unWrap :: ... }` の混在 |
| **`Show` / `ToText`** | 文字列表現を持つドメイン型は `ToText` 定義＋`Show` 委譲（デバッグ専用型は `#ifndef WASM` で `deriving Show`） | `ToText` と `deriving Show` の二重定義・Enum の `ToText` 欠落 |
| **クライアント Action** | 全サブアクション型を `*Action` に統一し `Action.*` 配下へ集約。入力変更動詞は `Set*`（直接設定）／`Edit*`（フォーム入力）／`Request*`（副作用起動）に整理 | `ShortcutEditorOp` のみ `Op`、`State.hs` への残置、`BulkAct*`/`TplAct*`/`*Act` 接頭辞・接尾辞の混在 |
| **サーバ Storage 関数** | 時刻注入サフィックスは `*At` に統一、ユーザー単位リソース操作の `User` 接頭辞ルールを統一 | `*With` / `*WithKey` / `*At`、`listUserTemplates` vs `listDocuments` の揺れ |
| **シリアライズ／キー命名** | 外部 REST API JSON・URL パラメータは `snake_case`、JSFFI 内部 JSON は `camelCase`、ローカルストレージ・IDB・BroadcastChannel キーは統一規約（例: `tt:<domain>:<key>:v1`） | `sessionId` のみ camelCase、JSFFI 内の snake/camel 混在、`-`/`_`/`:` 混在キー、`globalThis.__*` 3 規則混在 |
| **死蔵・互換ラッパ** | 呼び出し元のないレガシー関数・no-op 関数（`normalizeViewMode` 等）・未使用 CSS クラスは残さず削除 | サーバ未使用エクスポート 20+ 個、クライアント互換ラッパ群、死んだ CSS クラス |
