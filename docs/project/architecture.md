# システムアーキテクチャ方針

本ドキュメントは、TamaTsuzura の全体アーキテクチャ、コンポーネント構成、およびデータフローの基本方針を定めます。

---

## 1. 全体構造

システムは以下の主要コンポーネントから構成されます。

```mermaid
graph LR
    subgraph Browser["Client (Browser / Mobile-First PWA)"]
        MisoUI["Haskell UI & Core (Miso / GHC Wasm)"]
        ExtAPI["Extension API (src/extension-api)"]
        ExtReg["Bundled Registry (Composition Root)"]
        Ext["Bundled Extensions (src/extensions)"]
        JSFFI["Thin JSFFI Glue (CodeMirror 6 / IndexedDB / SW)"]

        MisoUI --> ExtAPI
        ExtReg --> MisoUI
        ExtReg --> Ext
        Ext --> ExtAPI
        MisoUI --> JSFFI
    end

    WebServer["Web Server (Static Assets & /api/* CGI Router)"]
    Server["Server App (Haskell WAI: CGI / Warp)"]
    Storage[("Database (SQLite WAL)")]

    Browser <-->|"Static HTML/JS/Wasm & /api/* (CGI)"| WebServer
    WebServer -.->|"CGI exec (/api/*)"| Server
    Browser -.->|"Direct HTTP (Warp Dev/Standalone)"| Server
    Server <-->|"Read/Write"| Storage
```

1. **Client（フロントエンド: Haskell Miso + GHC Wasm）**:
   - **モバイルファースト** のレスポンシブ UI を Haskell（Miso + GHC Wasm バックエンド）で構築し、`src/common/` の型・差分ロジックをサーバと共有する。
   - CodeMirror 6（エディタコア）、IndexedDB（未保存ドラフト・オフラインキャッシュ）、Service Worker（PWA キャッシュ）などのブラウザ固有 API のみを薄い JSFFI 層に局所化する。
2. **Server（バックエンド: Haskell WAI — CGI 最優先 + Warp 両対応）**:
   - 認証（SQLite Cookie セッション）、文書 CRUD・論理削除、リビジョン履歴保存、差分計算・マージ調停を担う WAI アプリケーション。
   - **CGI（`wai-extra` の `Network.Wai.Handler.CGI`）** と **スタンドアロン HTTP サーバ（`warp`）** の 2 エントリポイントを持ち、M1 から双方の動作を保証する。
   - CGI の 1 リクエスト 1 プロセス起動モデルに合わせ、メモリ内状態を持たない完全ステートレス設計とする。
3. **Storage（永続化層: SQLite）**:
   - ファイルベース DB として SQLite を採用し、CGI の並行リクエストでも安全に書き込みできるよう WAL モードおよび `busy_timeout` を初期から設定する。
4. **Extension Mechanism（Haskell 拡張機能）**:
   - 初期フェーズ（M5）では `src/extension-api/` インターフェース経由で **同梱・ビルド時組み込みの Haskell 拡張** を Miso クライアント上で有効化・実行する。
   - クライアントのコア UI・ロジックは `src/extension-api/` のみに依存し、`src/extensions/` の具体実装はクライアントのエントリポイント／バンドル結線層（レジストリ）からのみ注入する。将来の外部 `.wasm` 動的ロードおよび Web Worker 分離実行への移行時は、この結線層のみを差し替える構成とする。

---

## 2. ドメイン境界とパッケージ構成方針

Haskell のモジュール構成はドメイン境界を明確にし、以下のように分離します（詳細は [docs/coding_rules_project.md](../coding_rules_project.md) を参照）。

- `src/common/`: クライアント（Wasm）とサーバ（CGI/Warp）で共有される純粋なデータ型、差分・マージアルゴリズム、バリデーション、Markdown 共通構文基盤。外部フレームワークや `IO` 副作用を一切持たない。葉モジュール群（`Common.ToText`・`Common.Util`・`Common.Quantity`［`NonNegativeInt`/`PositiveInt`/`TrashRetentionDays`/`ConflictIndex`］）および共有基盤（多相線形空間 Myers エンジン `Common.Myers`・表示設定 Enum／`ResolvedLocale` `Common.Display`・拡張コマンドキー `Common.ExtensionKey`・Markdown 共通構文 `Common.Markdown.{Syntax,Frontmatter,Inline,Slug}`）を土台に、主要ドメインは公開ファサード配下へ責務分割する（`Common.Api.{Error,Query,Documents,Organize,Raw,Workspace}`・`Common.Preferences.{Types,Validation}`・`Common.Diff.{Types,Unified}`・`Common.InlineDiff.{Types,Compute,Display}`・`Common.Ruby.{Parser,Format,Transform}`・`Common.Macro.{Types,Store}`）。全共通 DTO へ明示的 `Aeson.pairs` による `toEncoding`・`DocumentId` JSON キー・非 Nullable 既定項目への `.:!` 統一・7 領域別 `ValidationError` ADT を整備し、単体テスト（`src/common/test/`）は共通ヘルパ `TestHelpers` と 6 ドメイン別テストモジュール（`ApiAuthSpec`/`DocumentSearchSpec`/`DiffMergeSpec`/`RevisionShareSpec`/`MarkdownRubySpec`/`PreferencesMacroSpec`）へ分割管理する。
- `src/server/`: WAI/Servant ルーティング、CGI/Warp エントリポイント、SQLite 永続化、Cookie セッション認証などサーバ固有のインフラ層。API 契約は `Api.hs`・`Api/{Params,ETag}.hs` でドメイン型付き `Capture`/`QueryParam`・`QueryRecord`・弱 `ETag` (`304 Not Modified`)・型レベルルート抽出 (`HasApiRoutes`) を定義し、`OpenApiContractSpec` で Servant・`resolveApiRoutePolicy`・`docs/api/openapi.yaml` の 1:1 一致を機械検証する。WAI ミドルウェアは `Middleware/{AuthContext,Security,BodyLimit,ErrorNormalize,Cgi}.hs` および構造化 JSONL ログ `Logging.hs` へ集約し、ルート属性表ゲート付き `AuthContext` が検証済み認証情報を `Wai.vault` 経由でハンドラ（`Handler/{Common,Health,Auth,Account,Document,Organize,Revision,Share,PublicShare,Template,Preferences,Workspace}.hs`）へ引き渡し、`2xx`/`304` の双方で `X-TamaTsuzura-User-Id` および `Cache-Control: no-store` を維持する。ストレージ層は `Storage.hs`・`Storage/{Connection,Tx,Cursor,Document,DocumentQuery,DocumentRow,Backlink,IndexSync,Trash,Organize,Templates,Workspace,Usage,Maintenance,Migrations,Schema,Auth,RateLimit,IpCidr,Revision,Preferences,Share,Pool,FileMode,Time,Types,Error}.hs` へ責務分離し、`StorageTx 'ReadOnly` / `'ReadWrite` の phantom 型で読取専用・書込トランザクションを静的区別する。`Storage/Schema.hs`・`Storage/Migrations.hs` は宣言的マイグレーション配列で版管理し、Warp 常駐モードでは `Storage/Pool.hs` が `Data.Sequence` キュー・障害接続の即時破棄（再補填）・取得タイムアウト（`503`）付き SQLite 接続プールおよび `SIGTERM`/`SIGINT` グレースフルシャットダウンを行う。`GET /api/workspace/bootstrap`（単一読取トランザクション集約）と `POST /api/documents/batch-fetch`（8 MiB 上限の 2 パス取得）により CGI プロセス起動本数を削減する。
- `src/client/`: Miso UI 状態・ビュー・イベント処理、薄い JSFFI バインディング（`globalThis.__tamatsuzura` 名前空間と `bridge/constants.js` へ集約し、CodeMirror 6 `editor-entry.js` + `editor/*`・IndexedDB v9 リポジトリ `bridge/{db,idb-repo,offline-store,offline-search,draft-storage}.js`・表示設定物理分離 `bridge/display-dom.js`・UI 補助 `bridge/ui-bridge.js`・ライフサイクル優先度調停 `bridge/lifecycle.js`・環境／タブ同期 `bridge/{browser-env,tab-sync}.js`・ファイル転送＋動的遅延 `import()` ZIP チャンク `bridge/file-transfer.js` / `zip-writer.js` / `bridge/zip-reader.js`・Service Worker・Wasm 起動並列プリフェッチ `bridge/boot-prefetch.js`・PWA スタンドアロン限定復帰 `bridge/pwa-restore.js` へ責務分割）、オフライン同期。JSFFI 戻り値は `{ ok, data } / { ok, code, message }` 統一エンベロープと `builtinShortcut` 単一プロトコルで契約化し、大容量本文の IndexedDB 経路もメタ JSON＋生本文エンベロープ分離を用いる。JS 側からの DOM 状態スクレイピング・疑似 `.click()`・二重 rAF ハックを全廃し、Haskell 側から `ClientEnv.syncKeyContext` で差分同期する `UiKeyContext` と正規化キーイベント（`EvtEscapePressed` / `EvtMergeShortcut`）のみで 6 段 Escape 優先順位・メニューフォーカス復帰・3-way マージショートカットを一元制御する。コア層 (`client-core`、全 93 内部モジュール) は公開ファサード `App` / `View` / `Markdown` / `OfflineSync` / `I18n` の背後に完全非循環レイヤを構成し、全 `View/*` から `Client.App` への依存を禁止する（`State` / `State.{Primitives,SubStates,ViewCache,Helpers,DocHelpers,UiHelpers,SessionReset,ViewCacheSync}`、`Action` / `Action.{CoreActions,SubActions,Classify}`、`Logic` / `Logic.{Auth,Documents,Extensions,Revisions}`、`Markdown.{Ast,Outline,Parser,Parser.Inline,Render.{Miso,Html,Novel}}`、`OfflineSync.{Settings,PrefsStorage,SyncModel,Query,BrowserEnv,Store}`、`I18n.{Core,Ja,En,Backup,Documents,Editor,Revisions,Settings,Formatter,StaticLabels}`、`Update.{Core,Core/{Monad,AuthGuard,WorkspaceSync,DocumentOps},PrefsSync,Nav,Auth,Display,Documents,Editor,Revisions,BackupExport,OfflineSync,Share,Templates,Swr}`、`View.{Common,Chrome,List,Diff,Editor,Modals,Modals/{BackupZip,Confirm,DraftCenter,ExportPrompt,Merge,Palette,ShareTemplate,Tools},Settings,PublicShare}`）。`ClientState` は端末状態 `DeviceState` と排他直和型 `SessionState`（`SessionBooting | SessionUnauthenticated | SessionPublicShare | SessionWorkspace !WorkspaceAuthMode !WorkspaceState`）へ階層化し、排他モーダル・確認ダイアログ・オーバーフローメニューを単一 ADT（`ActiveModal` / `ConfirmDialog` / `ActiveMenu`）へ、`SecretText` / `AsyncData` / `LruCache` / `SyncLockState` / `ActiveEditor` / `ActiveSaveOp` / `ActiveBatchJob` を矛盾不可能な直和型・ラッパへ統合する。全アクション分類は `_ ->` なしの単一網羅関数 `classifyAction :: ClientAction -> ActionEffects` で保護し、世代番号・JS ハンドルを `SessionSeq` / `ReqSeq tag` / `JsHandle tag` で型安全化する。Markdown プレビューは通常／検索ハイライト双方を `Maybe PreviewSearchSpec` の単一 Miso レンダラへ統一し、多言語整形は `isEnglishMessages` 二値分岐を廃して `ResolvedLocale` 網羅ディスパッチの `LocaleFormatter` とホットパス向け事前エンコード CAF `StaticUiLabels`（176 `!MisoString` 項目）を採用する。M78 により CSS は `@layer tokens, base, components, layout, density, utilities, print;`＋単一属性 `data-effective-density="standard|compact"`＋密度トークン＋独立 `print.css` へ刷新し、さらに M88 によりクリティカル `styles.css`（初回文書・認証必須層、-54.3% 削減）・非ブロッキング `styles-deferred.css`（低優先度 `<link rel="preload" as="style" fetchpriority="low">`＋厳格 CSP 準拠ポストペイント JS 有効化、PC 広幅／`/shared/`／インスペクタ復元／404 サイドバーフォールバックでは即待機で FOUC ゼロ）・印刷専用 `styles-print.css`（`media="print"`）の 3 エントリへ分割（全 3 ファイル先頭で正規 `@layer` 順序を明示し、SW Static Routing・`deploy_assets/setup.sh` 展開と整合）している。設定 UI は単一タブ統合モーダル（`View/Settings.hs`）、補助パネルは共通 3 タブ文書インスペクタドロワー（`.tt-inspector-drawer`：`.tt-workspace` 子インデックス 0 固定で `.tt-cm-pane` のインデックス 1 不変を維持）、モバイル片手下部バーは単一 DOM＋CSS `order` 制御、表示設定は共通同期 12 項目（`SyncedDisplayPrefs`）と端末固有 13 項目（`DeviceLayoutPrefs`）へ物理分離している。繰り返しリスト（文書一覧・診断・アウトライン・リビジョン・Markdown プレビュー最上位ブロック）には Miso 1.15 の Keyed VDOM（`Miso.Property.key_`）を適用しつつ、`.tt-shell`・`.tt-workspace`・`#tt-cm-editor` は無キーのまま固定インデックスを維持して CodeMirror 6 の再マウントを防ぐ。クライアントテスト（`src/client/test/`）も共通ヘルパ `TestHelpers` と 9 ドメイン別テストモジュールへ分割管理する。同梱拡張の結線（レジストリ）のみ `src/extensions/` を参照し、コア UI は `src/extension-api/` 経由で扱う（拡張の名称・説明・コマンド・診断・エラー文言は `ExtensionApi` v3 の `LocalizedText` / `ExtensionError` から動的解決する）。
- `src/extension-api/`: 外部 `.wasm` 拡張公開に向けて契約を凍結した最小限の公開インターフェース（`ExtensionApi` v3、`tamatsuzura-common` と `aeson` のみに依存）。`LocalizedText`・`ResolvedLocale`・`ExtensionParamType` ADT・3 状態 `PatchField`・`CommandFormatScope`・排他的 `CommandExecutionProfile`・`NonEmpty ExtensionCommand`・構造化 `ExtensionError` を定義し、全境界型で `ToJSON`/`FromJSON`（`toEncoding` 一致検証付き）を提供する。
- `src/extensions/`: 同梱標準拡張機能の実装（`src/extension-api/` および `src/common/` のみに依存し、`src/client/`・`src/server/` へ依存しない）。共通選択範囲スライス・フェンス保護走査を `Extensions.Internal` へ集約し、規模の大きい拡張は責務別サブモジュールへ分割する（`MarkdownTableTools.GfmTable`・`MarkdownStructureTools.{HeadingsAndLinks,StripMarkdown,FrontmatterSync}`・`JapaneseProseLint.{Types,Indexer,SegmentRules,SentenceRules}`）。単体テスト（`src/extensions/test/`）は 3 領域別テストモジュール（`FormattingExtensionsSpec`/`ManuscriptTableSpec`/`StructureLintSpec`）へ分割管理する。

---

## 3. データフローと一貫性モデル

- **編集中ドラフトと明示的保存**:
  - テキスト編集時は CodeMirror 6 の変更をローカルドラフトとして IndexedDB へ自動退避し、ネットワーク断やタブ終了から保護する。
  - ユーザーの明示的保存（`Ctrl+S` / Save ボタン）でサーバ API へ送信し、新しいリビジョンを確定・永続化する。
- **追記型リビジョン管理と明示的過去履歴削除（M93）**:
  - 通常の保存では差分履歴を追記型（Append-only）で SQLite に保持し、過去データの改ざん・消失を防ぐ。容量逼迫時のみ、明示的な削除操作（Web API `POST /api/documents/{id}/revisions/prune` または管理 CLI `tamatsuzura-admin prune-revisions`）により最新リビジョンを保護した古い側からの連続削除を可能とし、単調増加するリビジョン番号・楽観ロック・残存履歴の整合性を維持したままデータ使用量を削減する（SQLite スキーマ v19→v20 無損失自動移行、Web API 側では自動 `VACUUM` を行わず通常ユースケースの負荷ゼロを維持）。
- **静的配信と API の分離**:
  - 本番 CGI 環境では静的アセット（HTML/JS/CSS/Wasm）を Web サーバから直接配信し、`/api/*` のみを CGI バイナリへ流すことで起動オーバーヘッドを最小化する。
- **文書ダイレクト起動と一覧遅延ロード（M73）**:
  - `/documents/<id>` 直接アクセス時および PWA スタンドアロンでの `/` 再起動時は、Wasm バイナリ取得・インスタンス化と並列に `bridge/boot-prefetch.js` が同一オリジン・`cache: "no-store"` で `GET /api/me` と `GET /api/documents/<id>` を先行開始（単回消費）し、さらに `bridge/boot-idb-prefetch.js` の並列単一トランザクション IndexedDB プリリード（M83）が `hs_start` 時点で解決済みの場合は 1 回の同期 FFI エンベロープ（`SYNCBOOT1`、M88 Phase 1）で `SessionBooting` 中間 VDOM を経由せず直接 `SessionWorkspace (ModeSwrPending ...)` を初回マウントする。初回表示モードが `ModePreview` の場合は `<tt-codemirror-editor>` の位置不変性を保ったまま CodeMirror 6 の `EditorState.create` / `EditorView` 構築を編集切替時まで遅延する（M88 Phase 2）。これにより編集開始までの初期 API 発行本数（CGI プロセス起動数）を従来の 10 本から最小 2 本へ削減し、プレビュー起動時間も大幅に短縮する。
  - 文書一覧・タグ・フォルダ・テンプレート・IndexedDB 全件走査はオンデマンド遅延ロードとし、非表示サイドバー（モバイル編集画面・PC 折りたたみ・Zen モード）では一覧 VDOM を構築せず `<div id="tt-doc-sidebar" class="tt-slot-empty" aria-hidden="true"></div>` で `.tt-shell` 子インデックスを不変に保ち CodeMirror 6 の再マウントを防ぐ。
- **CGI 呼び出し集約・型安全な 2 段階入力検証・条件付き GET / ETag（M77）**:
  - **2 段階入力検証と構造化エラー（`RF-API-01/02/03`）**: サーバ API の全 `ReqBody` を構文デコード用の `Raw*Request`（`Common.Api.Raw`）と純粋ドメイン検証関数へ 2 段階分離し、パス／クエリにはドメイン型付き `FromHttpApiData` ラッパと `QueryRecord` コンビネータ（`Server.Api.Params`）を導入することで、全検証失敗に正確な `ApiError.field` を付与する。さらに 409 / 413 / 403 / 406 / 415 には機械判読可能な `ApiError.reason`（`ApiErrorReason` 21 種）を添付し、クライアント側の英語 `message` 部分一致依存を撤廃した。また Servant 型イントロスペクション（`HasApiRoutes`）と純粋 Haskell パーサによる `OpenApiContractSpec` で、全 52 エンドポイント・認証要件・クエリ・ステータス・Enum・DTO スキーマと `docs/api/openapi.yaml` の 1:1 整合を自動検証する。
  - **ワークスペース統合ブートストラップ・一括文書取得・弱 `ETag`/304（`RF-API-04`）**: 単一 SQLite 読み取りトランザクションで最大 7 セクションを一括返却する `GET /api/workspace/bootstrap` により通常トップ起動の CGI 呼び出し数を 8 本→2 本、サイドバー展開を 3 本→1 本、アイドル同期を 2 本→1 本へ削減し、累積本文 8 MiB 上限付き `POST /api/documents/batch-fetch` により 200 件エクスポートの CGI 呼び出し数を 202 本→10 本へ削減した。認証済み GET 8 エンドポイント（M80 で単一テンプレート `GET /api/templates/{id}` を追加）は `Cache-Control: no-store` と `X-TamaTsuzura-User-Id` を維持したまま弱 `ETag` + `If-None-Match` → `304 Not Modified` に対応し、クライアントはユーザー分離・有界インメモリ `EtagCache`（最大 32 件 / 4 MiB / 単体 512 KiB 上限、変更操作・401・ログアウト・ユーザー不一致で即時破棄）で透過的に再検証する。
- **API 名前空間刷新・不透明カーソルページネーション・横断命名／粒度統一（M80）**:
  - **API 名前空間・メソッド・クエリ対称化と過渡期エイリアス（`RF-API-05`）**: 認証・セッション系（`/api/auth/{register,login,logout,sessions*}`）と自アカウント・設定系（`/api/me`, `/api/me/{profile,password,delete,storage-usage,trash-retention,preferences,cursors}`）を分離し、`POST /api/me/delete`・`PUT /api/documents/{id}/share`・`POST /api/tags/delete`・`GET /api/templates/{id}`（弱 `ETag`/304）・反復クエリ `?tag=a&tag=b`（カンマ含有タグ安全）・`PUT /api/me/trash-retention` 専用応答 `TrashRetentionResponse`・`POST /api/documents`＋`Idempotency-Key` の `201`/`200`（Servant `UVerb`）および `TagListResponse`/`FolderListResponse` の冗長配列廃止（`tag_counts`/`folder_counts` 単一化）を実装した。旧 PWA / Service Worker キャッシュ過渡窓での未同期データ保護のため、`TransitionalLegacyApi`（旧ルート 13 本）と `?tags=` フォールバックを 1 リリース併置しつつ、正規 `TamaTsuzuraApi` は `OpenApiContractSpec` で `docs/api/openapi.yaml` と 1:1 自動検証する。
  - **不透明キーセットカーソルページネーションとバックリンク切り詰め明示（`RF-API-06`）**: `GET /api/documents`（全 8 ソート順・`is_pinned DESC`・`title_lower`・nullable `deleted_at`・`id ASC` 対応）および `GET /api/documents/{id}/revisions` へ正規 Base64URL JSON 不透明カーソル（`Server/Storage/Cursor.hs`・`limit + 1` 先読みによる `next_cursor`・`offset` 排他検証・ソート／文書不一致 400）を導入し、クライアントの一覧・履歴・一括エクスポート／ZIP・復元事前走査・ゴミ箱一括走査をすべて `next_cursor` 駆動へ統一した。`BacklinksResponse` は誤認しやすい `total` を廃し `returned_count` と `truncated`（`LIMIT 201` 先読み）へ統一した。
  - **全パッケージ横断命名・関数粒度・衛生統一（`RF-XCT-01` / `RF-XCT-02`）**: `common` / `server` / `client` 全域で冗長レコード接頭辞除去・開閉 `Bool` 統一・非機密 `newtype` の `{ unWrap }` 統一・Enum `Show`/`ToText` 統一・`ShortcutEditorAction` / `*Action` / Server Storage `*At`＆`*Template*` 統一・巨大関数（`viewListFilters`・`viewEditorToolbar`・`viewRevisionHistoryPanelWs`・`viewShortcutsTabContentWs`・`viewMacroManagerModalWs`・`viewConflictMergeModal`・`extractNetProseLines`・`runUpdateClient`・`batchMutateDocumentsAt`）の適正粒度分割・死蔵／no-op 互換ラッパ（`normalizeViewMode`・`PaletteUiState`・旧 `reset*State` 11 関数・旧 `Markdown`/`OfflineSync` ラッパ）撤去・O(N²) 末尾リスト結合解消を完了した。
