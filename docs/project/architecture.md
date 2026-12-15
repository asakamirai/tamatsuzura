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

- `src/common/`: クライアント（Wasm）とサーバ（CGI/Warp）で共有される純粋なデータ型、差分・マージアルゴリズム、バリデーション、Markdown 共通構文基盤。外部フレームワークや `IO` 副作用を一切持たない。葉モジュール群（`Common.ToText`・`Common.Util`・`Common.Quantity`［`NonNegativeInt`/`PositiveInt`/`TrashRetentionDays`/`ConflictIndex`］）および共有基盤（多相線形空間 Myers エンジン `Common.Myers`・表示設定 Enum／`ResolvedLocale` `Common.Display`・拡張コマンドキー `Common.ExtensionKey`・Markdown 共通構文 `Common.Markdown.{Syntax,Frontmatter,Inline,Slug}`）を土台に、主要ドメインは公開ファサード配下へ責務分割する（`Common.Api.{Error,Query,Documents,Organize}`・`Common.Preferences.{Types,Validation}`・`Common.Diff.{Types,Unified}`・`Common.InlineDiff.{Types,Compute,Display}`・`Common.Ruby.{Parser,Format,Transform}`・`Common.Macro.{Types,Store}`）。全共通 DTO へ明示的 `Aeson.pairs` による `toEncoding`・`DocumentId` JSON キー・非 Nullable 既定項目への `.:!` 統一・7 領域別 `ValidationError` ADT を整備し、単体テスト（`src/common/test/`）は共通ヘルパ `TestHelpers` と 6 ドメイン別テストモジュール（`ApiAuthSpec`/`DocumentSearchSpec`/`DiffMergeSpec`/`RevisionShareSpec`/`MarkdownRubySpec`/`PreferencesMacroSpec`）へ分割管理する。
- `src/server/`: WAI/Servant ルーティング、CGI/Warp エントリポイント、SQLite 永続化、Cookie セッション認証などサーバ固有のインフラ層。ストレージ層は `Storage.hs`・`Storage/{Schema,Auth,RateLimit,IpCidr,Revision,Preferences,Share,Pool,FileMode,Types}.hs` および構造化 JSONL ログ `Logging.hs` へ責務分離し、IP/CIDR 判定は SQLite/IO 非依存の純粋モジュールとして切り出す。`Storage/Schema.hs` は宣言的マイグレーション配列で版管理し、Warp 常駐モードでは `Storage/Pool.hs` が `Data.Sequence` キュー・障害接続の即時破棄（再補填）・取得タイムアウト（`503`）付き SQLite 接続プールおよび `SIGTERM`/`SIGINT` グレースフルシャットダウンを行う。認証はルート属性表ゲート付き WAI ミドルウェア（`Auth/Middleware.hs`）が検証済み `AuthContext` を `Wai.vault` 経由でハンドラへ引き渡し、`register`/`login` の `Set-Cookie` は Servant `Headers` で直接返却する。
- `src/client/`: Miso UI 状態・ビュー・イベント処理、薄い JSFFI バインディング（CodeMirror 6 / IndexedDB / Service Worker / Wasm 起動並列プリフェッチ `bridge/boot-prefetch.js` / PWA スタンドアロン限定復帰 `bridge/pwa-restore.js`）、オフライン同期。コア層 (`client-core`) は公開ファサード `App` / `View` の背後に状態・アクション・純粋ロジック層（`State` / `State.SubStates` / `State.ViewCache` / `State.Helpers` / `Action` / `Action.SubActions` / `Logic`）、ドメイン更新層（`Update/{Core,PrefsSync,Nav,Auth,Display,Documents,Editor,Revisions,BackupExport,OfflineSync,Share,Templates,Swr}`）、ビュー層（`View/{Common,Chrome,List,Diff,Editor,Modals,Modals.Tools,PublicShare}`）を非循環に構成する。`ClientState` は 13 ドメイン別サブステート群（`State.SubStates`：`WorkspaceLoadState` を含む）と描画メモ化キャッシュ（`State.ViewCache`：Export / BackupPlan / MergePreview / CommandPalette / PublicShare / DiffRender / DocTimestamps、および `PreviewCacheState` の見出し・コードブロック事前トークン化）へ、`ClientAction` は 11 ドメイン別サブアクション群（`Action.SubActions` + `ShareAction`/`TemplateAction`/`BulkOrganizeAction`/`ShortcutEditorOp`）へ構造化し、`ClientAction` トップレベルおよび抽出した 7 サブアクション ADT・`ShareAction`・`TemplateAction` の全 6 アクション分類器を `_ ->` なしの完全網羅マッチで保護する。繰り返しリスト（文書一覧・診断・アウトライン・リビジョン・Markdown プレビュー最上位ブロック）には Miso 1.15 の Keyed VDOM（`Miso.Property.key_`）を適用しつつ、`.tt-shell`・`.tt-workspace`・`#tt-cm-editor` は無キーのまま固定インデックスを維持して CodeMirror 6 の再マウントを防ぐ。クライアントテスト（`src/client/test/`）も共通ヘルパ `TestHelpers` と 9 ドメイン別テストモジュールへ分割管理する。同梱拡張の結線（レジストリ）のみ `src/extensions/` を参照し、コア UI は `src/extension-api/` 経由で扱う（拡張の名称・説明・コマンド・診断・エラー文言は `Client/I18n.hs` へハードコードせず `ExtensionApi` v3 の `LocalizedText` / `ExtensionError` から動的解決する）。
- `src/extension-api/`: 外部 `.wasm` 拡張公開に向けて契約を凍結した最小限の公開インターフェース（`ExtensionApi` v3、`tamatsuzura-common` と `aeson` のみに依存）。`LocalizedText`・`ResolvedLocale`・`ExtensionParamType` ADT・3 状態 `PatchField`・`CommandFormatScope`・排他的 `CommandExecutionProfile`・`NonEmpty ExtensionCommand`・構造化 `ExtensionError` を定義し、全境界型で `ToJSON`/`FromJSON`（`toEncoding` 一致検証付き）を提供する。
- `src/extensions/`: 同梱標準拡張機能の実装（`src/extension-api/` および `src/common/` のみに依存し、`src/client/`・`src/server/` へ依存しない）。共通選択範囲スライス・フェンス保護走査を `Extensions.Internal` へ集約し、規模の大きい拡張は責務別サブモジュールへ分割する（`MarkdownTableTools.GfmTable`・`MarkdownStructureTools.{HeadingsAndLinks,StripMarkdown,FrontmatterSync}`・`JapaneseProseLint.{Types,Indexer,SegmentRules,SentenceRules}`）。単体テスト（`src/extensions/test/`）は 3 領域別テストモジュール（`FormattingExtensionsSpec`/`ManuscriptTableSpec`/`StructureLintSpec`）へ分割管理する。

---

## 3. データフローと一貫性モデル

- **編集中ドラフトと明示的保存**:
  - テキスト編集時は CodeMirror 6 の変更をローカルドラフトとして IndexedDB へ自動退避し、ネットワーク断やタブ終了から保護する。
  - ユーザーの明示的保存（`Ctrl+S` / Save ボタン）でサーバ API へ送信し、新しいリビジョンを確定・永続化する。
- **追記型リビジョン管理**:
  - 差分履歴は追記型（Append-only）で SQLite に保持し、過去データの改ざん・消失を防ぐ。
- **静的配信と API の分離**:
  - 本番 CGI 環境では静的アセット（HTML/JS/CSS/Wasm）を Web サーバから直接配信し、`/api/*` のみを CGI バイナリへ流すことで起動オーバーヘッドを最小化する。
- **文書ダイレクト起動と一覧遅延ロード（M73）**:
  - `/documents/<id>` 直接アクセス時および PWA スタンドアロンでの `/` 再起動時は、Wasm バイナリ取得・インスタンス化と並列に `bridge/boot-prefetch.js` が同一オリジン・`cache: "no-store"` で `GET /api/auth/me` と `GET /api/documents/<id>` を先行開始（単回消費）し、対象文書 1 件の単一キー IndexedDB ポイントルックアップおよび疎結合 SWR（`Update/Swr.hs`）により編集開始までの初期 API 発行本数（CGI プロセス起動数）を従来の 10 本から最小 2 本へ削減する。
  - 文書一覧・タグ・フォルダ・テンプレート・IndexedDB 全件走査はオンデマンド遅延ロードとし、非表示サイドバー（モバイル編集画面・PC 折りたたみ・Zen モード）では一覧 VDOM を構築せず `<div id="tt-doc-sidebar" class="tt-slot-empty" aria-hidden="true"></div>` で `.tt-shell` 子インデックスを不変に保ち CodeMirror 6 の再マウントを防ぐ。
