# リファクタリング項目カタログ（現状ギャップ分析・採否記録）

本ドキュメントは、[target-architecture.md](./target-architecture.md) で定義した「本来あるべき姿」と現行コードベース（M0〜M73 完了時点：約 190+ ファイル［`src/` 配下 194 ファイル］・約 22.5 万行 + `docs/api/openapi.yaml` 3,752 行）のギャップから抽出した **全 50 件のリファクタリング項目** を記録する永続カタログです。

**実際に対応するか否かにかかわらず** すべての項目をここに残し、Phase 3 の意思決定に基づき「採否」「判断理由」「割当マイルストーン」を確定記録しています。尺度の定義は [README.md](./README.md) を参照してください。

---

## 0-A. 採否確定サマリ（M74 Phase 3 決定事項）

2026-12-15 のユーザー合意により、**全 50 項目すべてを採用** し、依存順の **6 マイルストーン（M75〜M80）** へ分割実施することが確定しました（見送り・保留 0 件）。主要意思決定は以下の通りです。

1. **全領域フルスコープ採用（M75〜M80・50/50 件）**: P0 バグ・性能地雷の即時解消（M75）から、共通層・拡張機構（M76）、サーバ・DB・API 契約＆CGI 最適化（M77）、UI 仕様合理化＋CSS/JS 刷新（M78）、クライアント Haskell 状態モデル・モジュール刷新（M79）、API 名前空間刷新＆横断仕上げ（M80）まで段階的に実施する。
2. **UI 仕様合理化の全面採用（`RF-UI-01`〜`RF-UI-05`）**: 分散 6 箇所の設定 UI を単一タブ付き「設定モーダル」へ統合し、ヘッダ／ツールバー／入出力導線整理、文書コンテキスト補助 UI の共通インスペクタ化、モバイル片手下部バーの単一 DOM 化、および `DisplaySettings` の同期対象／端末ローカル型分離まで踏み込む。
3. **破壊的 API 刷新の安全移行（`RF-API-05`）**: `/api/auth/*` と `/api/me/*` の分離・`POST /api/me/delete`・`PUT /api/documents/{id}/share`・タグ/フォルダ対称化・`?tag=...` 反復クエリ等を全面採用し、旧 PWA / Service Worker キャッシュ過渡窓での未同期データ保護のため **過渡期ルートエイリアスを 1 リリース併置** する。
4. **DB 抜本刷新と移行方式（`RF-DB-04` 案 B ＋ `RF-DB-06` Unix マイクロ秒整数化）**: SQLite 3.46.1 実測および `direct-sqlite` バンドル版内蔵を確認したうえで、中間テーブル `document_fts_map` 不要かつ標準 `rebuild`/`integrity-check` が機能する **FTS5 案 B（外部コンテンツ `content='documents', content_rowid='seq_id'` ＋ `VIRTUAL` 生成列）** および **全時刻列の Unix マイクロ秒 `INTEGER` 化** を M77 で採用する。移行は現在実用ユーザー 1 名の前提に基づき **現行 UI バックアップ（JSON / ZIP）によるエクスポート＆インポート移行**（最新本文のみ復元・過去履歴／テンプレート／共有リンクのリセット許容）とし、旧世代 DB を誤って開いた際にサイレント破壊しない明示エラーガードを設ける。

---

## 0. マスター一覧（全 50 項目サマリ）

優先度目安の基準：
- **P0**: 実バグ・仕様ドリフト・契約破壊・深刻な性能／OOM リスクの是正
- **P1**: 保守性・型安全性・開発速度・描画／通信性能へのレバレッジが極めて高い構造改善
- **P2**: 中長期の拡張性・スケーラビリティ・仕様刷新（破壊的変更や移行を伴うものを含む）
- **P3**: 一貫性・仕上げ・衛生改善

| ID | 領域 | タイトル | 優先 | 規模 | 移行方式 | 依存先 | 採否 |
| --- | --- | --- | :---: | :---: | --- | --- | --- |
| `RF-API-01` | API | 2 段階検証分離による `ApiError.field` 契約修復と `Preferences` 検証統一 | P0 | M | 移行不要 | `RF-CMN-05` | 採用（M77） |
| `RF-API-02` | API | `ApiError` の機械判別可能な詳細エラー理由導入（409/413/403 細分化） | P1 | M | 互換吸収 | — | 採用（M77） |
| `RF-API-03` | API | Servant 型強化（ドメイン型 `Capture`/`QueryParam`）と OpenAPI 自動契約テスト | P1 | L | 移行不要 | `RF-SRV-03` | 採用（M77） |
| `RF-API-04` | API | CGI ラウンドトリップ最適化（ブートストラップ・一括取得・`ETag`/`304`） | P1 | L | 互換吸収 | — | 採用（M77） |
| `RF-API-05` | API | API 名前空間・HTTP メソッド・タグ/フォルダ対称化・`tags` 反復クエリ刷新 | P2 | XL | 互換吸収（過渡期エイリアス） | `RF-API-01` | 採用（M80） |
| `RF-API-06` | API | カーソル（キーセット）ページネーション導入と `total` 仕様統一 | P2 | M | 互換吸収 | `RF-DB-06` | 採用（M80） |
| `RF-API-07` | API | JSON `toEncoding`・`ToJSONKey`/`FromJSONKey` 導入と `null`/省略ポリシー統一 | P1 | M | 互換吸収 | — | 採用（M76） |
| `RF-DB-01` | DB | 宣言的マイグレーション基盤刷新＋スキーマ一致検証＋`sessions.session_id` 乖離修正 | P0 | M | 自動マイグレーション | — | 採用（M75） |
| `RF-DB-02` | DB | `StoragePool` 障害接続破棄バグ修正・`Seq` キュー化・取得タイムアウト (`503`) | P0 | S | 移行不要 | — | 採用（M75） |
| `RF-DB-03` | DB | バッチ更新・カーソル同期・リビジョン巻戻しの集合指向／ストリーミング SQL 化 | P0 | M | 移行不要 | — | 採用（M75） |
| `RF-DB-04` | DB | FTS5 構造刷新（`folder` 分離・案 B 外部コンテンツ＆所有者スコープ・省メモリスニペット） | P1 | L | エクスポート＆インポート | `RF-DB-01` | 採用（M77） |
| `RF-DB-05` | DB | `auth_rate_limits` の列意味分離・構造化索引化（フルスキャン・二重 SELECT 廃止） | P1 | M | エクスポート＆インポート | `RF-DB-01` | 採用（M77） |
| `RF-DB-06` | DB | スキーマ制約（`PK`/`CHECK`/複合 FK/Unix μs 整数時刻）強化と重複・不足インデックス整理 | P1 | L | エクスポート＆インポート | `RF-DB-01` | 採用（M77） |
| `RF-DB-07` | DB | `user_storage_usage` 計上対象整合・単一経路化とテンプレート参照の連動更新 | P2 | M | エクスポート＆インポート | `RF-DB-01` | 採用（M77） |
| `RF-CMN-01` | CMN | 32-bit Wasm・数 MB 文書向け O(N²)・ヒープ爆発・サンクリーク解消 | P0 | L | 移行不要 | — | 採用（M75） |
| `RF-CMN-02` | CMN | `Common.ToText` 独立と Markdown 構文共通基盤抽出（Frontmatter 破壊バグ修正含む） | P0 | L | 移行不要 | — | 採用（M75） |
| `RF-CMN-03` | CMN | 多相 Myers 差分エンジン抽出（380 行重複撤去）と `Builder` 省メモリ化 | P1 | M | 移行不要 | — | 採用（M76） |
| `RF-CMN-04` | CMN | `Common.Preferences` 型安全化（`MacroStore` 昇格で 64/128 文字ドリフト解消・Enum 重複撤去） | P0 | L | 互換吸収 | — | 採用（M76） |
| `RF-CMN-05` | CMN | ドメイン型・DTO の不正状態排除（`Share` 直和型・非負数値・合成・`ValidationError` 整理） | P1 | L | 互換吸収 | — | 採用（M76） |
| `RF-CMN-06` | CMN | `ExtensionApi` 型強化・`LocalizedText` 多言語化・構造化エラー・JSON 境界整備 | P1 | L | 移行不要 | `RF-CMN-05` | 採用（M76） |
| `RF-CMN-07` | CMN | `common` / `extensions` 巨大モジュール分割と小ユーティリティ重複整理 | P2 | M | 移行不要 | `RF-CMN-02`, `RF-CMN-03` | 採用（M76） |
| `RF-CMN-08` | CMN | `src/common/test/Spec.hs`・`src/extensions/test/Spec.hs` のドメイン別分割 | P3 | S | 移行不要 | — | 採用（M76） |
| `RF-SRV-01` | SRV | ファントム型 `StorageTx (m :: TxMode)` 導入・接続初期化＆楽観ロックリトライ共通化 | P1 | L | 移行不要 | — | 採用（M77） |
| `RF-SRV-02` | SRV | サーバ巨大モジュール（`Storage`/`App`/`Schema`）分割と未使用ラッパ 20+ 個撤去 | P1 | L | 移行不要 | `RF-SRV-01` | 採用（M77） |
| `RF-SRV-03` | SRV | WAI ミドルウェア刷新（`Wai.vault`・Warp 二重適用解消・パス集約・認証レート制限共通化） | P0 | M | 移行不要 | — | 採用（M75） |
| `RF-SRV-04` | SRV | 設定型分離（`Config` / `Auth/Cookie`）・`ConfigError` ADT・Origin パーサ一本化 | P2 | M | 移行不要 | — | 採用（M77） |
| `RF-SRV-05` | SRV | `StorageError` 構造化・`FromRow` レコード化（14 列タプル排除）・重複ヘルパ整理 | P2 | M | 移行不要 | `RF-SRV-01` | 採用（M77） |
| `RF-SRV-06` | SRV | `Admin.hs` 分割・構造化 CLI パーサ化と `CgiMain.hs` 構造化 JSONL ログ統一 | P3 | S | 移行不要 | — | 採用（M77） |
| `RF-CLH-01` | CLH | `View/*` 8 モジュールの `App.hs` 依存解除（レイヤリング逆転・再コンパイル連鎖解消） | P1 | M | 移行不要 | — | 採用（M79） |
| `RF-CLH-02` | CLH | `ClientState` セッション階層化（`WorkspaceState` 封じ込め・440 行リセット重複撤去） | P1 | XL | 移行不要 | `RF-CLH-01` | 採用（M79） |
| `RF-CLH-03` | CLH | 排他モーダル・確認ダイアログ・メニューの単一 ADT 化（`ActiveModal`/`ConfirmDialog`/`ActiveMenu`） | P1 | L | 移行不要 | `RF-UI-01` (相互連携推奨) | 採用（M79） |
| `RF-CLH-04` | CLH | サブステート状態機械の直和型化（`AsyncData`・`ActiveEditor`・`LruCache`・`SecretText`） | P1 | L | 移行不要 | `RF-CLH-02` | 採用（M79） |
| `RF-CLH-05` | CLH | 全サブアクション化・単一 `classifyAction` 統合（2,900 行圧縮）・世代/ハンドル `newtype`・バッチ状態化 | P1 | L | 移行不要 | — | 採用（M79） |
| `RF-CLH-06` | CLH | クライアント巨大モジュール分割（`OfflineSync`/`Markdown`/`View.Modals`/`Update.Core`/`Helpers`/`Logic`） | P1 | XL | 移行不要 | `RF-CLH-01`, `RF-CMN-02` | 採用（M79） |
| `RF-CLH-07` | CLH | `View/*` 未メモ化ホットパスのキャッシュ化・Keyed VDOM 導入・軽量状態比較 | P0 | L | 移行不要 | — | 採用（M75） |
| `RF-CLH-08` | CLH | `I18n.hs`（6,095 行）ドメイン分割・`LocaleFormatter` 化・静的 `MisoString` 化検討 | P2 | L | 移行不要 | `RF-CMN-06` | 採用（M79） |
| `RF-CLH-09` | CLH | `ClientEnv` DI 徹底（直接 `Ffi.*` 15 箇所収容・認証ガード統一）＆IDB 大容量本文エンベロープ分離 | P1 | M | 移行不要 | — | 採用（M79） |
| `RF-WEB-01` | WEB | CSS 密度トークン化＋単一属性 (`data-effective-density`) による 934 セレクタ重複削減 | P1 | L | 移行不要 | — | 採用（M78） |
| `RF-WEB-02` | WEB | CSS `@layer`・責務別再編・3 ブレークポイント・`z-index` トークン・独立 `print.css` | P1 | L | 移行不要 | `RF-WEB-01` | 採用（M78） |
| `RF-WEB-03` | WEB | DOM スクレイピング＋疑似 `.click()` 廃止（正規化キーイベント通知・二重 rAF 撤去） | P1 | M | 移行不要 | `RF-CLH-03` | 採用（M79） |
| `RF-WEB-04` | WEB | `offline-store.js` / `editor-entry.js` 分割・単一名前空間＆定数集約（実ドリフト 2 件修正含む） | P0 | L | 移行不要 | — | 採用（M75・M78） |
| `RF-WEB-05` | WEB | IndexedDB `user_ext_prefs` からの `cachedTemplates`/`recentDocIds` 分離と `oldVersion` 移行化 | P1 | M | 自動マイグレーション | `RF-WEB-04` | 採用（M78） |
| `RF-WEB-06` | WEB | FFI 結果エンベロープ・ショートカットプロトコル統一と `zip-reader`/`zip-writer` 遅延 `import()` | P2 | M | 移行不要 | `RF-WEB-04` | 採用（M78） |
| `RF-UI-01` | UI | 分散 6 箇所の設定 UI を単一タブ付き「設定モーダル」へ統合 | P1 | XL | 移行不要 | `RF-CLH-03` (相互連携推奨) | 採用（M78） |
| `RF-UI-02` | UI | ヘッダ・PC ツールバー・ランチャー・入出力 5 導線・マクロ繰返モーダルの整理統合 | P2 | L | 移行不要 | `RF-UI-01` | 採用（M78） |
| `RF-UI-03` | UI | 文書コンテキスト補助 UI（アウトライン／整理・バックリンク／校正診断）の共通インスペクタ化 | P2 | L | 移行不要 | `RF-UI-01` | 採用（M78） |
| `RF-UI-04` | UI | モバイル片手下部バーの単一 DOM 化（`isSwrPending` 漏れバグ修正含む）＆一括フォルダ `<datalist>` 置換 | P0 | M | 移行不要 | — | 採用（M75・M78） |
| `RF-UI-05` | UI | `DisplaySettings` の同期設定 vs 端末レイアウト状態の型・ストレージ分離 | P1 | M | 互換吸収 | `RF-CMN-04` | 採用（M78） |
| `RF-XCT-01` | XCT | レコードフィールド接頭辞・開閉フラグ・`unWrap`・`Show`/`ToText`・関数/キー命名統一 | P3 | L | 移行不要 / 互換吸収 | 各領域再編後 | 採用（M80） |
| `RF-XCT-02` | XCT | 巨大関数（100 行超 107 関数等）の分割整理と死蔵／no-op 互換ラッパ撤去 | P3 | M | 移行不要 | `RF-CLH-06`, `RF-SRV-02` | 採用（M80） |

---

## 1. API 仕様・構成 (`API`)

### `RF-API-01`: 2 段階検証分離による `ApiError.field` 契約修復と `Preferences` 検証統一
- **優先度 / 規模 / 移行方式**: `P0` / `M` / `移行不要`
- **対象箇所**: `src/server/src/TamaTsuzura/Server/Api.hs:931-945`, `src/common/src/TamaTsuzura/Common/{Document,Auth,Revision,Share,Template,Validation,Preferences}.hs`, `docs/api/openapi.yaml:3737-3752`
- **現状と理想のギャップ**: ドメイン型の `FromJSON` 内で `fail` するため Servant の `bodyParserErrorFormatter` に捕捉され、JSON ボディ検証エラーで `ApiError.field` が常に `null`・生 Aeson 文言になる（`openapi.yaml` のサンプルと実乖離、`validationErrorField` の過半が到達不能）。さらに `Common.Preferences` は `ValidationError` を経由せず直接 `Either ApiError` を返す。本来は構文デコードとドメイン検証を分離し、全検証エラーで正確な `field` を返す契約とすべき。
- **変更の概要**: リクエスト DTO を構文デコード型とドメイン検証済み型（またはパス付き検証層）へ分離し、全検証エラーを `ValidationError -> ApiError` に一本化する。`Common.Preferences` の検証も同一経路へ統合する。
- **リスク**: クライアントや Live API テストが 400 応答のメッセージ文言に依存している箇所の確認・更新が必要。
- **メリット**: **[型保証・可読性・拡張性]** OpenAPI 契約との乖離解消、フォーム入力欄への正確なフィールドエラー表示、検証ロジックの一元化。
- **依存関係**: `RF-CMN-05`（推奨）
- **採否**: `採用（M77）`

### `RF-API-02`: `ApiError` の機械判別可能な詳細エラー理由導入（409/413/403 細分化）
- **優先度 / 規模 / 移行方式**: `P1` / `M` / `互換吸収`
- **対象箇所**: `src/common/src/TamaTsuzura/Common/Api.hs:1187-1241`, `src/server/src/TamaTsuzura/Server/Storage/Types.hs:494-606`, `src/server/src/TamaTsuzura/Server/App.hs:807-809`
- **現状と理想のギャップ**: `ApiErrorCode` が HTTP ステータス 1 対 1 の 9 値のみで、`409` に 8 種の異なるドメイン競合、`413` にリクエストサイズ超過・文書数/容量/リビジョン/テンプレートクォータ超過・巻戻しメモリ上限、`403` に CSRF/Origin/登録閉鎖が潰されている。また 406/415 に `validation_error` が返る。本来はクライアントが英語文言に依存せず原因判別できる詳細コードを持つべき。
- **変更の概要**: `ApiError` に任意（将来必須）の `reason :: Maybe ApiErrorReason`（例: `revision_conflict`, `document_in_trash`, `quota_documents_exceeded`, `quota_storage_exceeded`, `registration_closed` 等）を追加し、`StorageError` から一貫写像する。
- **リスク**: 既存 `error` フィールドを維持した加法拡張なら破壊性低。クライアント分岐・OpenAPI・Live テストの同期更新が必要。
- **メリット**: **[拡張性・型保証・可読性]** 多言語エラー案内・クォータ種別ごとの的確な UI ガイダンス・英語メッセージ依存の排除。
- **依存関係**: なし
- **採否**: `採用（M77）`

### `RF-API-03`: Servant 型強化（ドメイン型 `Capture`/`QueryParam`）と OpenAPI 自動契約テスト
- **優先度 / 規模 / 移行方式**: `P1` / `L` / `移行不要`
- **対象箇所**: `src/server/src/TamaTsuzura/Server/Api.hs` (991 行), `src/server/src/TamaTsuzura/Server/App.hs:1140-1152,1449-1489`, `docs/api/openapi.yaml` (3,752 行), `scripts/lint-static.py`
- **現状と理想のギャップ**: Servant の全 `Capture`/`QueryParam` が生 `Text` で `handleListDocuments` が 16 引数（うち 14 連続 `Maybe Text`）になっており、`X-TamaTsuzura-Client-IP` や `GET /api/auth/me` の未使用 `Set-Cookie` 型が公開 API に漏洩。さらに OpenAPI と Servant/Common DTO の照合テストがゼロで 30 エンドポイントの 500 記載漏れ・`StorageUsageResponse` 古い例値・`413` 記載不統一等の乖離が蓄積している。
- **変更の概要**: ドメイン型に `FromHttpApiData` を実装して Servant 型とハンドラ引数を型安全化（クエリレコード化）し、公開 API 型から内部ヘッダを撤去する。あわせて Servant ルート・DTO スキーマ・`openapi.yaml` を自動照合する契約テストを追加し既存乖離を一掃する。
- **リスク**: Servant パース失敗時の 400 フォーマット調整（既存 `apiErrorFormatters` との整合）に注意が必要。
- **メリット**: **[型保証・保守性・可読性]** 引数順序バグの根絶、OpenAPI 仕様ドリフトの CI 検出、API 型定義の自己文書化。
- **依存関係**: `RF-SRV-03`（`Wai.vault` 移行後に内部ヘッダ撤去が自然）
- **採否**: `採用（M77）`

### `RF-API-04`: CGI ラウンドトリップ最適化（ブートストラップ・一括取得・`ETag`/`304`）
- **優先度 / 規模 / 移行方式**: `P1` / `L` / `互換吸収`
- **対象箇所**: `src/server/src/TamaTsuzura/Server/Api.hs`, `src/server/src/TamaTsuzura/Server/App.hs`, `src/client/src-core/TamaTsuzura/Client/Update/{Nav,BackupExport,Auth}.hs`
- **現状と理想のギャップ**: CGI 1 リクエスト 1 プロセス環境において、通常起動で 8 本、サイドバー初回展開で 4 本、200 文書 ZIP/JSON バックアップで 200+ 本の個別 GET（＝200+ 回の CGI プロセス起動と SQLite オープン）が発生している。また `ETag` / `If-None-Match` (`304`) が全 API で未対応。
- **変更の概要**: (1) `GET /api/workspace/bootstrap?include=...` で初回一覧・タグ・フォルダ・テンプレート・設定・使用量を 1 リクエスト化、(2) `POST /api/documents/batch-fetch`（件数・総バイト上限付き）で一括バックアップ／ZIP 出力の HTTP 数を 1/10〜1/20 に削減、(3) 現行の `Cache-Control: no-store`（ディスク HTTP キャッシュへの本文残留防止）を維持したまま、クライアント側（`Client.Api` / IndexedDB）で ETag を保持して手動で `If-None-Match` を送信・`304 Not Modified` を処理する条件付き GET を導入する。
- **リスク**: エンドポイント追加に伴う OpenAPI・クライアントキャッシュ整合・CGI レスポンス上限（バッチ上限設計）および共有ホスティング Apache CGI での `HTTP_IF_NONE_MATCH` ヘッダ透過検証が必要。
- **メリット**: **[パフォーマンス・スケーラビリティ]** 共有ホスティング CGI での体感起動速度・バックアップ速度・サーバ CPU 負荷を劇的に改善。
- **依存関係**: なし
- **採否**: `採用（M77）`

### `RF-API-05`: API 名前空間・HTTP メソッド・タグ/フォルダ対称化・`tags` 反復クエリ刷新
- **優先度 / 規模 / 移行方式**: `P2` / `XL` / `互換吸収（過渡期エイリアス）`（確定：旧 PWA / SW キャッシュ過渡窓での未同期データ保護のため過渡期ルートエイリアスを 1 リリース併置）
- **対象箇所**: `src/server/src/TamaTsuzura/Server/Api.hs:287-525`, `src/client/src-core/TamaTsuzura/Client/Api.hs`, `src/client/web/bridge/boot-prefetch.js:148`, `src/client/web/browser-bridge.test.mjs`, `docs/api/openapi.yaml`, `scripts/test-live-api.py`, `e2e/`
- **現状と理想のギャップ**: `/api/auth/*` にユーザー設定・クォータ・退会が混在、`DELETE /api/auth/account` が RFC 9110 非推奨の `DELETE` ボディを使用、`POST /api/documents/{id}/share` が他 upsert（`PUT`）と不統一、タグ削除が 2 系統重複・フォルダ削除と非対称、`GET /api/templates/{id}` 欠落、`GET /api/documents?tags=...` がカンマ分割のためカンマ含有タグを検索不能（実バグ）、`TagListResponse`/`FolderListResponse` に冗長配列残存、`Idempotency-Key` リプレイ時も 201 固定。
- **変更の概要**: [target-architecture.md](./target-architecture.md) §1-1 に沿い `/api/auth/*` と `/api/me/*` を分離し、`POST /api/me/delete`・`PUT /api/documents/{id}/share`・`POST /api/tags/delete`・`GET /api/templates/{id}`・`?tag=a&tag=b` 反復クエリ・`PUT /api/me/trash-retention` 専用応答へ全面整理する。
- **リスク**: **外部 API の破壊的変更**。サーバ・クライアント・`boot-prefetch.js`・SW・OpenAPI・Live API テスト・E2E の同時切替が必要。デプロイ直後にブラウザへ残る**旧 Service Worker / 旧 Wasm キャッシュ過渡窓**で未同期オフライン変更が `404` にならないよう、旧ルートへの透過エイリアスを 1 リリース併置して安全移行する（エイリアス撤去時期は M80 完了時に `backlog.md` へ記録）。
- **メリット**: **[可読性・拡張性・標準準拠]** REST 契約の一貫性回復、プロキシ/WAF での `DELETE` ボディ破棄回避、カンマ含有タグ検索バグの根本解消。
- **依存関係**: `RF-API-01`
- **採否**: `採用（M80）`（全面刷新＋過渡期ルートエイリアス 1 リリース併置で確定）

### `RF-API-06`: カーソル（キーセット）ページネーション導入と `total` 仕様統一
- **優先度 / 規模 / 移行方式**: `P2` / `M` / `互換吸収`
- **対象箇所**: `src/server/src/TamaTsuzura/Server/Storage.hs:836`, `Storage/Revision.hs:393-414`, `Storage.hs:1611`, `src/client/src-core/TamaTsuzura/Client/Update/Documents.hs:3712`
- **現状と理想のギャップ**: 文書一覧・リビジョン一覧が `OFFSET` のみで数千件規模の後半ページが O(offset) 走査＋編集中ドリフトで重複/欠落（クライアント側で重複排除ワークアラウンド中）。また `BacklinksResponse.total` は `LIMIT 200` 後の件数なのに `DocumentListResponse.total` 等と同名別意味。
- **変更の概要**: 文書一覧・履歴一覧へ不透明カーソル（`next_cursor`）方式を導入し、`BacklinksResponse` は `returned_count` / `truncated` 等の正確な意味名へ整理する。
- **リスク**: 6 種ソート順＋ピン留め先頭に対応するカーソル符号化とオフライン一覧との整合実装が必要。
- **メリット**: **[スケーラビリティ・パフォーマンス]** 文書数・履歴数が増えても O(log N) で一定応答、一覧の重複・取りこぼし根絶。
- **依存関係**: `RF-DB-06`
- **採否**: `採用（M80）`

### `RF-API-07`: JSON `toEncoding`・`ToJSONKey`/`FromJSONKey` 導入と `null`/省略ポリシー統一
- **優先度 / 規模 / 移行方式**: `P1` / `M` / `互換吸収`
- **対象箇所**: `src/common/src/TamaTsuzura/Common/*.hs`（99 `ToJSON` / 98 `FromJSON`）, `Api.hs:562-567,717-746,812,889`, `Preferences.hs:328-339,450-501`, `Document.hs:465,524`
- **現状と理想のギャップ**: 全 99 件の `ToJSON` で `toEncoding` 未実装のため、5 MiB 文書や 256 KiB 設定のたびに巨大な中間 `Aeson.Value` を構築している。`DocumentId` の `ToJSONKey`/`FromJSONKey` 不在で手書き `KeyMap` 変換が重複し、`SearchQuery` は `FromJSON` 欠落、`.:?` と `.:!` の `null` 扱いおよび `ToJSON` の `null` 出力 vs キー省略も不統一。
- **変更の概要**: `Aeson.pairs` による明示 `toEncoding` 導入を基本とし（`Generic` + `DerivingVia` を使う場合は Wasm バイナリサイズ増分を計測）、`DocumentId` キーインスタンス実装、`SearchQuery` `FromJSON` 追加、`.:?`/`.:!`・`null`/省略ルールの統一を行う。
- **リスク**: `null` 許容仕様の変更箇所は既存 JSON バックアップやテストケースとの互換確認が必要。
- **メリット**: **[パフォーマンス・メモリ効率・可読性]** 5 MiB DTO シリアライズのメモリ・CPU 削減、手書きボイラープレート削減、JSON 契約の一貫化。
- **依存関係**: なし
- **採否**: `採用（M76）`

---

## 2. DB スキーマ・永続化 (`DB`)

### `RF-DB-01`: 宣言的マイグレーション基盤刷新＋スキーマ一致検証＋`sessions.session_id` 乖離修正
- **優先度 / 規模 / 移行方式**: `P0` / `M` / `自動マイグレーション`
- **対象箇所**: `src/server/src/TamaTsuzura/Server/Storage/Schema.hs:243-382,1238-1321,1600-1613`
- **現状と理想のギャップ**: `initializeSchema` が v4〜v17 の三角行列状 120 行手書き分岐になっており、実際に **新規 v17 DB (`sessions.session_id TEXT NOT NULL`) と v15→v16 移行 DB (`ALTER TABLE ... ADD COLUMN session_id TEXT`、NOT NULL 欠落) でスキーマ乖離**が発生。`migrateV13ToV14` では `SQLite.fold_` 走査中に同一接続で同テーブルへ `UPDATE` している。
- **変更の概要**: `[(SchemaVersion, SQLite.Connection -> IO ())]` の宣言的マイグレーション配列へ置換（`RF-SRV-01` 適用時に `StorageTx 'ReadWrite ()` へ昇格）し、`sessions` テーブル制約の整合修正ステップと「旧版移行後 DB vs 新規作成 DB の `sqlite_master` 完全一致テスト」を追加する。
- **リスク**: 既存本番 DB の現行バージョン（v17）から安全にアップグレードできるよう冪等性検証が必須。
- **メリット**: **[拡張性・信頼性・可読性]** 今後のスキーマ変更が O(1) 追加で済み、新規 DB と移行 DB の乖離を CI で永久防止できる。
- **依存関係**: なし
- **採否**: `採用（M75）`（M75 で現行 v17 系の宣言的基盤＋乖離修正を実施し、M77 の新世代スキーマ刷新後は同基盤を新世代上で継続運用）

### `RF-DB-02`: `StoragePool` 障害接続破棄バグ修正・`Seq` キュー化・取得タイムアウト (`503`)
- **優先度 / 規模 / 移行方式**: `P0` / `S` / `移行不要`
- **対象箇所**: `src/server/src/TamaTsuzura/Server/Storage/Pool.hs:200-292`
- **現状と理想のギャップ**: ストレージ操作が SQLite 例外を `Left (SqliteOperationError ...)` へ変換して返すため、プールが「正常終了」と誤認して障害・破損状態の接続を再利用してしまう実バグがある。また `waiters` がリスト末尾連結 O(N) で取得タイムアウトもなく、全接続閉塞時にリクエストが永久ハングする。
- **変更の概要**: `Left (SqliteOperationError ...)` 返却時に接続を破棄するコールバック／判定を導入し、待機キューを `Data.Sequence` へ置換、設定可能な取得タイムアウト超過時に明確なエラー (`503`) を返す。
- **リスク**: 極小（Warp 常駐モードの安全性向上のみ）。
- **メリット**: **[信頼性・スケーラビリティ]** Warp 運用時の障害連鎖・接続ハングを根絶。
- **依存関係**: なし
- **採否**: `採用（M75）`

### `RF-DB-03`: バッチ更新・カーソル同期・リビジョン巻戻しの集合指向／ストリーミング SQL 化
- **優先度 / 規模 / 移行方式**: `P0` / `M` / `移行不要`
- **対象箇所**: `src/server/src/TamaTsuzura/Server/Storage.hs:1646-1820,2542-2550`, `Storage/Preferences.hs:227-323`, `Storage/Revision.hs:692-720,862-927`
- **現状と理想のギャップ**: `batchMutateDocumentsAt` の `BatchAddTags` が最大 200×50 = **10,000 個別 SQL** を `BEGIN IMMEDIATE` ロック内で実行、`upsertUserCursorPositionsAt` が最大 **150 SQL**、`rewindBodyToRevisionInTx` が世代ごと個別 `SELECT`、保存ごとに追記型で既知なリビジョン数の `SELECT COUNT(*)`、`reconstructRevisionSnapshotInTx` が不要な 5 MiB `snapshot_body` を読込破棄している。
- **変更の概要**: 集合指向 SQL（`IN (...)`・`ON CONFLICT ... DO UPDATE WHERE`）、単一範囲 `BETWEEN ... ORDER BY revision DESC` の `SQLite.fold` ストリーミング巻戻し、`currentRev` 参照による `COUNT(*)` 廃止、不要列フェッチ回避へ改修する。
- **リスク**: SQLite パラメータ上限（`SQLITE_MAX_VARIABLE_NUMBER`）を考慮したチャンク分割と、`batchMutateDocumentsAt` の件数・順序契約維持のテストが必要。
- **メリット**: **[パフォーマンス・スケーラビリティ]** SQLite 書き込みロック保持時間を桁違いに短縮し、CGI 並行実行時の `SQLITE_BUSY` を激減。
- **依存関係**: なし
- **採否**: `採用（M75）`

### `RF-DB-04`: FTS5 構造刷新（`folder` 分離・案 B 外部コンテンツ＆所有者スコープ・省メモリスニペット）
- **優先度 / 規模 / 移行方式**: `P1` / `L` / `エクスポート＆インポート`（確定：案 B 採用・現行 UI バックアップ移行＋旧世代 DB 誤オープン時の安全エラーガード付き）
- **対象箇所**: `src/server/src/TamaTsuzura/Server/Storage/Schema.hs:1408-1467`, `src/server/src/TamaTsuzura/Server/Storage.hs:888-890,1868-1874,2169-2204,2316-2351`
- **現状と理想のギャップ**: `documents_fts` が本文コピー（`%_content` 約 1 倍分）と `trigram` 転置索引（`%_data` 2〜4 倍分）を保持し DB サイズが増幅（クォータ未計上）、`folder` 更新だけで数百文書の全本文がロック内で再トークナイズされる、`owner_id` スコープ不在でマルチユーザー全件走査、さらに `fetchSearchMatchesBySummaries` が最大 200 文書の全本文を同時ヒープ展開し CGI 1 プロセスで 100 MiB+ 消費し得る。
- **変更の概要**: `folder` を FTS5 から外して `(owner_id, deleted_at, folder)` カバリング索引スキャンへ分離し、`SQLite.fold` による 1 件ずつストリーミングスニペット抽出へ刷新する。本文二重保持（`%_content`）排除については SQLite の `VACUUM` `rowid` 変動および `lower()`＋`trigram case_sensitive 1` と `integrity-check`/`rebuild` の制約を満たす **案 A（コンテンツレス FTS5 `content=''` ＋現行 `document_fts_map` 維持＋`'delete'` コマンドトリガ）** と **案 B（【M74 確定採用】明示 `seq_id INTEGER PRIMARY KEY`＋`VIRTUAL` 生成列 `title_lower`/`body_lower`＋外部コンテンツ FTS5 `content='documents', content_rowid='seq_id'`＋`'delete'` トリガ、`document_fts_map` 完全廃止）** を比較のうえ案 B を採用する。マルチユーザー絞り込みは `documents_fts.rowid = documents.seq_id` の直接結合で行う。
- **リスク**: 新世代スキーマでの案 B 外部コンテンツ FTS5＋`'delete'` コマンドトリガに対する `integrity-check`・`VACUUM`・`rebuild` 実測検証、および旧世代 DB 誤オープン時の非破壊エラーガード検証が必須（なお案 A＋自動マイグレーション案や管理 CLI 論理ダンプ案も比較検討したが、実用ユーザー 1 名の前提から現行 UI バックアップ移行＋履歴・テンプレート・共有リンクのリセット許容で合意済み）。
- **メリット**: **[パフォーマンス・メモリ効率・スケーラビリティ]** `%_content` 本文重複分（約 1 倍分）の DB 容量削減、フォルダリネーム時の本文再索引撤廃、CGI 検索メモリピークを数 MB へ圧縮、マルチユーザー性能改善。
- **依存関係**: `RF-DB-01`
- **採否**: `採用（M77）`（**案 B：外部コンテンツ FTS5 + `seq_id` + `VIRTUAL` 生成列** 採用・`document_fts_map` 廃止・現行 UI バックアップによるエクスポート＆インポート移行で確定）

### `RF-DB-05`: `auth_rate_limits` の列意味分離・構造化索引化（フルスキャン・二重 SELECT 廃止）
- **優先度 / 規模 / 移行方式**: `P1` / `M` / `エクスポート＆インポート`（M77 新世代スキーマ一括刷新に含めて適用）
- **対象箇所**: `src/server/src/TamaTsuzura/Server/Storage/Schema.hs:1512-1524`, `Storage/RateLimit.hs:202-340,470-601`, `Server/App.hs`（キー文字列直書き 6 箇所）
- **現状と理想のギャップ**: 1 テーブルの `updated_at` 列に「最終失敗時刻（バックオフ）」と「窓開始時刻（固定窓バースト）」という異なる意味が混在し、`rate_key` が自由文字列で `App.hs` と `RateLimit.hs` に暗黙共有。`unlockIpRateLimitsWithPrefix` が `substr/instr` 4 分岐 OR でフルスキャン、`reserveAuthLimitsAt` が全キーを 2 回ずつ `SELECT`。
- **変更の概要**: `RateLimitKey` ADT を導入し、テーブルを構造化カラム（`kind`, `username`, `ip_bucket`, `token_hash`）またはバックオフ／バースト 2 テーブル＋専用インデックスへ正規化し、チェック＋予約を 1 パス化する（M77 新世代スキーマ刷新に含めて新構造で構築。揮発性のレート制限レコードは移行不要）。
- **リスク**: `tamatsuzura-admin unlock-user / unlock-ip / purge-rate-limits` の同時更新とテスト検証が必要。
- **メリット**: **[型保証・パフォーマンス・保守性]** 新キー追加時の解除漏れバグ防止、インデックス活用による高速解除、モデル明快化。
- **依存関係**: `RF-DB-01`
- **採否**: `採用（M77）`

### `RF-DB-06`: スキーマ制約（`PK`/`CHECK`/複合 FK/Unix μs 整数時刻）強化と重複・不足インデックス整理
- **優先度 / 規模 / 移行方式**: `P1` / `L` / `エクスポート＆インポート`（確定：全時刻列の Unix マイクロ秒 `INTEGER` 化を含めて M77 新世代スキーマとして刷新し、現行 UI バックアップ移行＋旧世代 DB 安全エラーガードを適用）
- **対象箇所**: `src/server/src/TamaTsuzura/Server/Storage/Schema.hs:1335-1660`, `Storage/Auth.hs:480,496`, `Storage.hs:1568,1588`
- **現状と理想のギャップ**: `document_shares.token` に完全重複ユニーク索引が 2 本、`idx_documents_owner_deleted_updated` が `idx_documents_owner_deleted_pinned_updated` に包含され実質死蔵、`sessions (user_id, expires_at)` やゴミ箱用部分索引・フォルダカバリング索引が不足。また `document_links` に PK/UNIQUE/排他 `CHECK` がなく、`documents` のゴミ箱ピン禁止・複合 FK・`json_valid`・固定長時刻 `CHECK` も未設定。
- **変更の概要**: M77 新世代スキーマとして一括刷新し、重複・冗長インデックス削除、最適複合／部分インデックス追加、`document_links` / `documents` / `sessions` / `document_shares` / JSON 列の完全制約付与、全時刻列の Unix マイクロ秒 `INTEGER` 化、および旧世代 DB（v18 以前）誤オープン時の非破壊エラーガードを実装する。
- **リスク**: 新世代スキーマの外部キー・制約・Unix マイクロ秒時刻の境界テストおよび旧世代 DB 誤オープン時ガード検証が必須。現行 UI バックアップ移行では過去履歴・テンプレート・共有リンクが非復元となる点（合意済み）を含めた移行手順を `docs/DEPLOY.md` へ明記する。
- **メリット**: **[型/DB 保証・パフォーマンス・スケーラビリティ]** DB レベルでの不変条件強制、書き込み時の無駄な索引保守コスト削減、一覧・セッション・フォルダ・ゴミ箱クエリの高速化。
- **依存関係**: `RF-DB-01`
- **採否**: `採用（M77）`（全制約強化・重複索引削除・最適複合/部分索引・時刻列 Unix マイクロ秒 `INTEGER` 化を現行 UI バックアップ移行で確定）

### `RF-DB-07`: `user_storage_usage` 計上対象整合・単一経路化とテンプレート参照の連動更新
- **優先度 / 規模 / 移行方式**: `P2` / `M` / `エクスポート＆インポート`（M77 新世代スキーマ一括刷新に含めて適用）
- **対象箇所**: `src/server/src/TamaTsuzura/Server/Storage/Schema.hs:816-955,1395`, `Storage.hs`（手動差分更新 12 箇所）, `Storage/Preferences.hs:186`
- **現状と理想のギャップ**: 使用量カウンタが約 12 箇所のアプリコード手動加減算で保守されドリフトしやすく、v12〜v14 追加のリビジョンメモ/ラベル・テンプレート（最大 6.4 MiB）・リンクが未計上。またフォルダ/タグの一括リネーム・削除時にテンプレートの `folder`/`tags_json` や保存済み検索が連動しない。
- **変更の概要**: 使用量更新ロジックを `Storage/Usage.hs`（または SQLite トリガ）に集約し計上対象を明確化する（M77 新世代スキーマ刷新に組み込み、管理 CLI 再計算経路も整合）。あわせてテンプレートのフォルダ/タグ一括リネーム・削除時の連動更新を実装する。
- **リスク**: クォータ算出値が変わるため既存ユーザーの容量表示に軽微な変動が生じる。
- **メリット**: **[保守性・データ整合性]** クォータ抜け穴・カウンタドリフトの防止、フォルダ/タグ整理時のデータ一貫性向上。
- **依存関係**: `RF-DB-01`
- **採否**: `採用（M77）`

---

## 3. 共通層・拡張機構 (`CMN`)

### `RF-CMN-01`: 32-bit Wasm・数 MB 文書向け O(N²)・ヒープ爆発・サンクリーク解消
- **優先度 / 規模 / 移行方式**: `P0` / `L` / `移行不要`
- **対象箇所**: `src/extensions/src/TamaTsuzura/Extensions/{JapaneseProseLint,MarkdownStructureTools,TextTransform,Internal,MarkdownTableTools,JapaneseManuscriptFormatter,TrimTrailingSpaces,MarkdownFormatter}.hs`, `src/common/src/TamaTsuzura/Common/{Ruby,DocLink,Search,InlineDiff,Diff,Merge}.hs`
- **現状と理想のギャップ**:
  - `JapaneseProseLint.hs`: 1 文字ごとにボックス化 4 タプル展開＋`[Char]` 構築、ループ内 `stem <> "れ"` 最大 3,700 万回生成、75 パス走査、1 文ごとに全文向け `stripRubyText` 呼出、全生成後に `take 200`（5 MiB 文書で 32-bit Wasm OOM 危険）。
  - O(N²) 脆弱性 5 箇所：`MarkdownStructureTools.hs`（`stripFlankingDelimited`, `scanBracketLabel`）、`Common/Ruby.hs` & `Common/DocLink.hs`（`skipInlineCodeSpan`）、`TextTransform.hs`（`findClosingTicks` 左結合＋未閉鎖再走査・`Txt.length`）、`MarkdownTableTools.hs`（`formatGfmTable` O(R×C²)）。
  - サンク鎖・不要走査：`Extensions/Internal.hs:228` (`splitAtUtf16` の `!cpAcc` 欠落) 等 10 箇所の非正格アキュムレータ、非末尾再帰、`Common/Ruby.hs:713` の `mRawRange == Nothing` 時不要 UTF-16 全走査、`Common/Search.hs` の 6〜7 回フルスキャン。
- **変更の概要**: `JapaneseProseLint` を事前コンパイル済みルール表＋オフセット参照の単一パス・早期打ち切り設計へ刷新し、全 5 箇所の O(N²) 走査に失敗メモ化／事前対応表を導入、全ループアキュムレータを正格化・末尾再帰化し、`Ruby`/`Search` の不要走査を除去する。
- **リスク**: アルゴリズム刷新に伴う境界ケース回帰を防ぐため、既存単体テスト＋病的入力（未閉鎖記号 10 万文字・数 MB 段落）ベンチマークテストを追加する。
- **メリット**: **[パフォーマンス・メモリ効率・スケーラビリティ]** 32-bit Wasm（特に iOS WebKit）での数 MB 文書 OOM・フリーズ・ReDoS 相当の停止を根絶。
- **依存関係**: なし（任意で `RF-CMN-02` と同時推進すると重複コード修正が 1 回で済む）
- **採否**: `採用（M75）`

### `RF-CMN-02`: `Common.ToText` 独立と Markdown 構文共通基盤抽出（Frontmatter 破壊バグ修正含む）
- **優先度 / 規模 / 移行方式**: `P0` / `L` / `移行不要`
- **対象箇所**: `src/common/src/TamaTsuzura/Common/{Text,DocLink,Ruby}.hs`, `src/extensions/src/TamaTsuzura/Extensions/{Internal,MarkdownFormatter,MarkdownStructureTools,TextTransform,JapaneseManuscriptFormatter,JapaneseProseLint}.hs`, `src/client/src-core/TamaTsuzura/Client/{Markdown,BackupZip,EditorBridge}.hs`
- **現状と理想のギャップ**: `Common/Text.hs` に 8 行の `ToText` と 570 行の Markdown スラッグが同居し全パッケージが `Common.Ruby` へ推移依存＋マジック数 `255` ハードコード。さらにコードフェンス（4 重複）、YAML Frontmatter（3 重複で挙動不統一＋**`MarkdownFormatter.hs:127` で YAML 配列 `- tag` を `* tag` に破壊する実バグ**）、インライン Markdown 除去（3 重複）、リンク括弧（4 重複）、インラインコード保護（3 重複）、`decrementRuns`（5 重複）、UTF-16 計算（4 重複）が散乱。
- **変更の概要**: `Common.ToText` を依存ゼロ葉モジュールとして独立させ、`Common.Markdown.{Syntax,Frontmatter,Inline,Slug}` を抽出して `common`/`extensions`/`client` の多重実装を一本化し、`MarkdownFormatter` の Frontmatter 保護バグを修正する。
- **リスク**: 広範なモジュールの import 変更と、3 実装間の微妙なエッジケース差異の仕様統一確認が必要。
- **メリット**: **[可読性・保守性・品質]** 数千行の重複コード撤去、依存グラフ健全化、Frontmatter 破壊バグとパーサ仕様ドリフトの根絶。
- **依存関係**: なし
- **採否**: `採用（M75）`

### `RF-CMN-03`: 多相 Myers 差分エンジン抽出（380 行重複撤去）と `Builder` 省メモリ化
- **優先度 / 規模 / 移行方式**: `P1` / `M` / `移行不要`
- **対象箇所**: `src/common/src/TamaTsuzura/Common/{Diff,InlineDiff,Merge}.hs`
- **現状と理想のギャップ**: `Common/Diff.hs:586-965` と `Common/InlineDiff.hs:985-1366` に線形空間 Myers エンジン（約 380 行・13 引数関数 `findMiddleSnake`）が丸ごとコピペ。さらに `renderUnifiedDiff` / `joinLinesWithNewline` / `sliceArr` が毎行 `<> "\n"` コピー後に再度 `Txt.concat` し、5 MiB 文書で 10+ MiB 複製している。
- **変更の概要**: 多相な `Common.Myers`（環境を `MyersEnv` レコードへ束ね 13 引数を解消）を抽出し、`Diff`/`Merge` のテキスト結合へ `Data.Text.Lazy.Builder` を導入する。
- **リスク**: 低（既存の充実した `hspec` + `QuickCheck` で動作同値性を厳格検証可能）。
- **メリット**: **[保守性・メモリ効率・可読性]** 差分アルゴリズムの単一ソース化、13 引数関数の明快化、数 MB 文書 diff/merge のピークメモリ削減。
- **依存関係**: なし
- **採否**: `採用（M76）`

### `RF-CMN-04`: `Common.Preferences` 型安全化（`MacroStore` 昇格で 64/128 文字ドリフト解消・Enum 重複撤去）
- **優先度 / 規模 / 移行方式**: `P0` / `L` / `互換吸収`
- **対象箇所**: `src/common/src/TamaTsuzura/Common/Preferences.hs` (1,414 行), `src/client/src-core/TamaTsuzura/Client/{Macro,OfflineSync}.hs`
- **現状と理想のギャップ**: `UserPreferencesPayload.keyboardMacros` が型なし `Maybe Aeson.Value` で手作業 `KeyMap` 検証・3-way マージされており、**スロット名上限がサーバ 128 文字 vs クライアント 64 文字で既に仕様ドリフト発生**。`SavedSearch` も生 `Text` + 排他フラグで矛盾可能、`extension_params` のキー検証漏れあり。さらに表示設定 7 Enum が `Common.Preferences` と `Client.OfflineSync` で完全二重定義＋75 行の手書き相互変換が存在。
- **変更の概要**: `Common.Macro` と `Common.Display` を `src/common/` へ昇格させ、`keyboardMacros :: Maybe MacroStore`・`SavedSearch` での `TagFilter`/`FolderFilter` 再利用・`ExtensionCommandKey` 検証統一・クライアント側 7 Enum 重複撤去を行う。
- **リスク**: 既存 DB 内 `user_preferences.preferences_json` および既存 JSON インポート形式との JSON 後方互換（特にスロット名上限超過既存データの扱い）を厳格テストすること。
- **メリット**: **[型保証・保守性・可読性]** サーバ/クライアント間ドリフトの根絶、手書き JSON マージ・変換ボイラープレート数百行の削減。
- **依存関係**: なし
- **採否**: `採用（M76）`

### `RF-CMN-05`: ドメイン型・DTO の不正状態排除（`Share` 直和型・非負数値・合成・`ValidationError` 整理）
- **優先度 / 規模 / 移行方式**: `P1` / `L` / `互換吸収`
- **対象箇所**: `src/common/src/TamaTsuzura/Common/{Share,Document,Revision,Merge,InlineDiff,Search,Api,Validation,Auth,Template}.hs`
- **現状と理想のギャップ**: `Share` DTO 群（`passcodeRequired` + `Maybe doc`, `passcode` + `clearPasscode`, `shared` + `Maybe info`）や `InlineDiff` 行型・`MergeOutcome`・`DocumentBatchResponse`・`SearchTerm`・`Document`（`isPinned`+`deletedAt`）が矛盾状態を許容。非負 `Int` 検証が 10+ 箇所に手書き分散しつつ 4 箇所で検証漏れ。`Document`/`DocumentSummary` と `RevisionDetail`/`RevisionSummary` が各 10〜12 フィールド重複。`ValidationError` が 75 コンストラクタの巨大フラット ADT、検証関数も `T -> Either E T` で検証前後を型で区別していない。
- **変更の概要**: `NonNegativeInt`/`PositiveInt`/`TrashRetentionDays`/`ConflictIndex` 導入、`Share`・`InlineDiff` の直和型化、`Document`/`RevisionDetail` のメタデータ合成、冗長派生フィールド除去、`ValidationError` の構造化整理（および必要箇所での検証済み型分離）を行う。
- **リスク**: `common` 型変更のため `server`/`client` 双方の参照箇所を同時更新する手間がある（ただし `-Wall -Werror` が全更新箇所を静的検出してくれる）。外部 JSON 表現を維持すれば移行不要／互換吸収で済む。
- **メリット**: **[型による保証範囲・可読性]** 不正状態のコンパイル時排除、重複フィールド・手書き検証漏れの一掃。
- **依存関係**: なし
- **採否**: `採用（M76）`

### `RF-CMN-06`: `ExtensionApi` 型強化・`LocalizedText` 多言語化・構造化エラー・JSON 境界整備
- **優先度 / 規模 / 移行方式**: `P1` / `L` / `移行不要`
- **対象箇所**: `src/extension-api/src/TamaTsuzura/ExtensionApi.hs` (620 行), `src/extensions/src/TamaTsuzura/Extensions/*.hs`, `src/client/src-core/TamaTsuzura/Client/I18n.hs:5161-5440`
- **現状と理想のギャップ**: `ExtensionParamSpec` が矛盾可能な積型、`Extension.commands` が `[a]`（空許容）、`ExtensionId`/`CommandId` にスマートコンストラクタなし、`patchFolder` が二重 `Maybe`、`locale` が生 `Text`、4 つの `Bool` フラグが矛盾可能、死蔵 `transformBuffer` 残存、JSON インスタンス未実装。さらに多言語メタデータ不在のため **`Client/I18n.hs` に全 8 同梱拡張の ID・文言が 270 行ハードコード**され、拡張内部では日本語エラー文字列へのパターンマッチで英語逆翻訳している。
- **変更の概要**: `ExtensionParamType` ADT・`NonEmpty ExtensionCommand`・`ExtensionCommandKey`・`PatchField`・`ResolvedLocale`・`LocalizedText`・`ExtensionError`・全公開型の `ToJSON`/`FromJSON` を導入し、`transformBuffer` と `Client/I18n.hs` の拡張ハードコード 270 行を撤去する。
- **リスク**: 同梱 8 拡張とクライアント結線層の同時改修が必要。`docs/coding_rules_project.md` §1-1 の `src/extension-api/` 後方互換維持方針に対しては「外部 `.wasm` 拡張公開前の最終仕様刷新」として位置付け、刷新後に v3 契約を凍結する。
- **メリット**: **[拡張性・型保証・アーキテクチャ境界]** `client-core` と `extensions` の疎結合を回復し、将来の外部 `.wasm` 拡張の多言語対応・Worker シリアライズ基盤が完成する。
- **依存関係**: `RF-CMN-05`（任意）
- **採否**: `採用（M76）`

### `RF-CMN-07`: `common` / `extensions` 巨大モジュール分割と小ユーティリティ重複整理
- **優先度 / 規模 / 移行方式**: `P2` / `M` / `移行不要`
- **対象箇所**: `Common/{Preferences,InlineDiff,Api,Diff,Ruby}.hs`, `Extensions/{MarkdownStructureTools,JapaneseProseLint,Internal,MarkdownTableTools,TextTransform,TrimTrailingSpaces}.hs`
- **現状と理想のギャップ**: 1,000〜1,400 行超の巨大モジュールに無関係な責務が混在（例: `MarkdownStructureTools.hs` 1,283 行に 4 機能＋400 行独自 YAML パーサ、`Common/Api.hs` 1,300 行にドメイン関数 `isDescendantFolderPath` 同居）。`dedup*`（同一ファイル内 2 重定義含む 5 重複）、`normalizeLineEndings`（4 重複）、`isUrlSafeAsc`（5 重複）、`showInt`（3 重複）、選択範囲処理（4 重複）、GFM テーブル走査（2 重複）が散在。
- **変更の概要**: 各巨大モジュールを責務別サブモジュールへ分割し、小ユーティリティとテーブル走査／選択範囲処理を共通化する。
- **リスク**: 低（既存ファサード再エクスポートを保てば呼び出し側の変更も最小化可能）。
- **メリット**: **[可読性・保守性]** モジュール責務の明快化、バグ修正漏れ防止。
- **依存関係**: `RF-CMN-02`, `RF-CMN-03`
- **採否**: `採用（M76）`

### `RF-CMN-08`: `src/common/test/Spec.hs`・`src/extensions/test/Spec.hs` のドメイン別分割
- **優先度 / 規模 / 移行方式**: `P3` / `S` / `移行不要`
- **対象箇所**: `src/common/test/Spec.hs` (4,387 行), `src/extensions/test/Spec.hs` (1,163 行)
- **現状と理想のギャップ**: `server/test/` と `client/test/` はドメイン別分割済みだが、`common` と `extensions` だけ単一巨大ファイルのままでインクリメンタルビルドが遅く見通しが悪い。
- **変更の概要**: テストスイートをドメイン／拡張別 `*Spec.hs` モジュールへ分割する。
- **リスク**: 極小。
- **メリット**: **[保守性・開発速度]** テスト修正時の再コンパイル高速化・対象テストの探索性向上。
- **依存関係**: なし
- **採否**: `採用（M76）`

---

## 4. サーバ実装 (`SRV`)

### `RF-SRV-01`: ファントム型 `StorageTx (m :: TxMode)` 導入・接続初期化＆楽観ロックリトライ共通化
- **優先度 / 規模 / 移行方式**: `P1` / `L` / `移行不要`
- **対象箇所**: `src/server/src/TamaTsuzura/Server/Storage/{Schema,Auth,Revision,Preferences,Pool}.hs`, `Storage.hs:377-432,946-1207,1358-1542`
- **現状と理想のギャップ**: `*InTx` 関数が生 `SQLite.Connection` を取るため「読み取り Tx 内での書き込み（`SQLITE_BUSY` 即死）」「Tx 外呼び出し」「ネスト Tx」を型で防げない。`IO (Either StorageError a)` の手書きネストが最大 8 段に達し、`Auth`/`Preferences`/`Revision` が `runImmediateTx` を使わず手書き `catchSqliteErrors` を反復。さらに接続オープン＋初期化が 3 重重複、楽観ロックリトライ骨格が `updateDocumentAt`（261 行）と `restoreDocumentRevisionAt`（184 行）で重複。
- **変更の概要**: `Storage/Tx.hs` に `StorageTx (m :: TxMode) a`（`ReadOnly` / `ReadWrite`）を導入し、接続オープン初期化を 1 箇所化、楽観ロックリトライを `withOptimisticRetry` へ抽出する。
- **リスク**: 全ストレージ関数シグネチャの書き換えを伴うが、SQLite テスト網羅率が高いため安全に段階移行可能。
- **メリット**: **[型保証・可読性・信頼性]** トランザクション誤用をコンパイルエラー化し、8 段ピラミッドと重複コードを劇的に削減。
- **依存関係**: なし
- **採否**: `採用（M77）`

### `RF-SRV-02`: サーバ巨大モジュール（`Storage`/`App`/`Schema`）分割と未使用ラッパ 20+ 個撤去
- **優先度 / 規模 / 移行方式**: `P1` / `L` / `移行不要`
- **対象箇所**: `src/server/src/TamaTsuzura/Server/{Storage,App}.hs`, `Storage/{Schema,Auth,Revision,RateLimit}.hs`, `Auth/Middleware.hs`, `Logging.hs:33`
- **現状と理想のギャップ**: `Storage.hs`（2,604 行・9 ドメイン混在、`restoreDocumentRevision` が `Revision.hs` と分断）、`App.hs`（2,074 行・50 ハンドラ＋12 構築関数）、`Schema.hs`（1,695 行・DDL＋管理保守＋時刻ユーティリティで `Logging.hs -> Schema.hs` の逆転依存）が肥大化。またマイルストーン蓄積による**完全未使用エクスポートが 20 個以上**残存。
- **変更の概要**: [target-architecture.md](./target-architecture.md) §4-2 に沿って `Handler/*`・`Storage/*` へドメイン別分割し、アプリ構築を `ServerAppOptions` 1 本へ集約、完全未使用のレガシーラッパ 20+ 個を削除する。
- **リスク**: テストコードからの import 調整が必要（`Server/App.hs` のテスト専用ラッパ整理含む）。
- **メリット**: **[可読性・保守性・ビルド速度]** 責務境界の明快化、逆転依存解消、死蔵コード排除。
- **依存関係**: `RF-SRV-01`（並行または後続が効率的）
- **採否**: `採用（M77）`

### `RF-SRV-03`: WAI ミドルウェア刷新（`Wai.vault`・Warp 二重適用解消・パス集約・認証レート制限共通化）
- **優先度 / 規模 / 移行方式**: `P0` / `M` / `移行不要`
- **対象箇所**: `src/server/src/TamaTsuzura/Server/App.hs:440,451-479,550-556,701-711,826,946-1384,1626-1805`, `Auth/Middleware.hs:264-274,571-585`, `Static.hs:418`
- **現状と理想のギャップ**: **Warp モードで `normalizeRequestSecurityMiddlewareWith` が API リクエスト毎に二重実行**されている。`Set-Cookie`・`X-TamaTsuzura-User-Id` 伝播に `IORef` 2 本ハック、クライアント IP 伝播に合成ヘッダを使用。ルートパス文字列マッチが 4 箇所に分散。Argon2id レート制限ガードが 6 ハンドラで各 40〜80 行重複。
- **変更の概要**: ミドルウェア組立を単一化して Warp 二重実行を解消し、認証済みルートのセッション照合・スライディング延長・`Set-Cookie`/`X-TamaTsuzura-User-Id` 付与をルート属性表でゲートした WAI `AuthContext` ミドルウェア（未認証 `/api/health`・`/api/public/*` での不要な DB 照合を回避）＋`Wai.vault`（`vault` パッケージ追加）へ移行する。一方、ハンドラ内でユーザー ID を新規確定する `handleRegister`/`handleLogin` は Servant `Headers` 戻り値型で直接 `X-TamaTsuzura-User-Id` を返すことで `IORef` 2 本と合成ヘッダを完全廃止する。あわせて 6 ハンドラの認証レート制限を共通コンビネータ `withAuthRateLimit` へ抽出する。
- **リスク**: 認証・CSRF・セキュリティヘッダ・プロキシ IP 解決に関わるため、既存 `AuthApiSpec` / `ApiSpec` / Live API テストでの厳格検証が必須。
- **メリット**: **[信頼性・セキュリティ・保守性]** 二重ミドルウェア実行解消、新規ルート追加時の保護漏れ防止、認証ハンドラ数百行の重複削減。
- **依存関係**: なし
- **採否**: `採用（M75）`

### `RF-SRV-04`: 設定型分離（`Config` / `Auth/Cookie`）・`ConfigError` ADT・Origin パーサ一本化
- **優先度 / 規模 / 移行方式**: `P2` / `M` / `移行不要`
- **対象箇所**: `src/server/src/TamaTsuzura/Server/Config.hs` (1,018 行), `Auth/Cookie.hs:213-371`, `Auth/Middleware.hs:731-840`, `Server/Api.hs:977`
- **現状と理想のギャップ**: `AuthConfig` が `Auth/Cookie.hs` に置かれつつプロキシ・公開オリジン・HSTS・IPv6 レート制限設定まで丸抱えし、他の設定型も 6 モジュールに分散。`Config.hs` はエラーが `Either Text`、有界整数パーサが 8 重複、`resolveWarpConfig` が 6 段ネスト。Origin パーサが `Auth/Cookie.hs` と `Auth/Middleware.hs` に二重実装で細部挙動も乖離（ポート先頭ゼロ許可・IPv6 正規化有無）。
- **変更の概要**: 設定型を `HttpSecurityConfig` / `AuthSessionConfig` / `StorageConfig` / `WarpConfig` に整理し、`ConfigError` ADT・共通有界整数パーサ・単一の厳格 Origin パーサを導入する。
- **リスク**: 環境変数仕様自体は変更しないため運用互換影響なし。Origin パーサ統一時のエッジケーステスト確認のみ必要。
- **メリット**: **[セキュリティ・可読性・型保証]** Origin 検証の微妙な挙動差解消、設定読込の見通し改善。
- **依存関係**: なし
- **採否**: `採用（M77）`

### `RF-SRV-05`: `StorageError` 構造化・`FromRow` レコード化（14 列タプル排除）・重複ヘルパ整理
- **優先度 / 規模 / 移行方式**: `P2` / `M` / `移行不要`
- **対象箇所**: `Storage/Types.hs:368-415`, `Storage.hs:361-367`, `Storage/{Auth,Revision,Templates,Schema,Preferences}.hs`, `App.hs:1426-1429,2062-2067`, `Auth/Middleware.hs:907-912`
- **現状と理想のギャップ**: `StorageError` が 23 枝フラット ADT で `UserQuotaExceeded !Text` が非構造化。SQL デコードが最大 14 列の生タプル（同一型 `Text` 連続で列順ミスを型検出不能）。`isInternalStorageError`・`mapValidationToCorrupted`・ASCII 小文字化（6 重複）が重複し、`handleUpsertUserPreferences` で検証済み JSON を捨てて再エンコードしている。
- **変更の概要**: `QuotaKind` 構造化・`isInternalStorageError` 一元化、専用 `FromRow` レコード型＋`queryOptionalRow` 導入、重複ヘルパと二重 JSON エンコードの整理を行う。
- **リスク**: 低。
- **メリット**: **[型保証・保守性・パフォーマンス]** SQL 列順バグのコンパイル時防止、クォータ種別判別容易化。
- **依存関係**: `RF-SRV-01`
- **採否**: `採用（M77）`

### `RF-SRV-06`: `Admin.hs` 分割・構造化 CLI パーサ化と `CgiMain.hs` 構造化 JSONL ログ統一
- **優先度 / 規模 / 移行方式**: `P3` / `S` / `移行不要`
- **対象箇所**: `src/server/src/TamaTsuzura/Server/Admin.hs` (726 行), `src/server/app/CgiMain.hs:38,47,55`
- **現状と理想のギャップ**: `Admin.hs` が 219 行の手書き CLI パーサと 330 行の単一ディスパッチ関数を持つ。また `WarpMain` 等が構造化 JSONL ログなのに対し `CgiMain.hs` だけプレーンテキスト stderr を出力。
- **変更の概要**: `Admin` を CLI パーサとサブコマンドハンドラへ分割し、`CgiMain.hs` の起動時エラーログも `Logging.hs` の JSONL へ統一する。
- **リスク**: `CgiMain.hs` ログ出力を検査するテスト（CI 実 CGI テスト含む）の同期確認が必要。
- **メリット**: **[可読性・運用観測性]** 管理 CLI 保守性向上、ログ解析基盤との一貫性。
- **依存関係**: なし
- **採否**: `採用（M77）`

---

## 5. クライアント Haskell コア (`CLH`)

### `RF-CLH-01`: `View/*` 8 モジュールの `App.hs` 依存解除（レイヤリング逆転・再コンパイル連鎖解消）
- **優先度 / 規模 / 移行方式**: `P1` / `M` / `移行不要`
- **対象箇所**: `src/client/src-core/TamaTsuzura/Client/View.hs`, `View/{Common,Chrome,List,Diff,Editor,Modals,Modals/Tools}.hs`, `App.hs`
- **現状と理想のギャップ**: `View/*` 全 9 モジュールのうち `View/PublicShare.hs` を除く 8 モジュールが最上位であるはずの `Client.App` を import しており、任意の `Update/*` を 1 行修正するだけで `App.hs` → 全 `View/*`（約 1.3 万行）まで連鎖再コンパイルが発生する。
- **変更の概要**: `View/*` が `App` 経由で参照している型・純粋ヘルパを `State` / `Action` / 純粋クエリモジュールから直接 import するように変更し、`App.hs` を最上位の MVU 組立層に限定する。
- **リスク**: 極小（import 整理と必要に応じた数個の純粋ヘルパ移動のみ）。
- **メリット**: **[拡張性・開発速度・アーキテクチャ境界]** 一方向レイヤリングの回復、インクリメンタルビルド時間の大幅短縮、後続 `CLH-*` リファクタリングの安全な土台になる。
- **依存関係**: なし
- **採否**: `採用（M79）`

### `RF-CLH-02`: `ClientState` セッション階層化（`WorkspaceState` 封じ込め・440 行リセット重複撤去）
- **優先度 / 規模 / 移行方式**: `P1` / `XL` / `移行不要`
- **対象箇所**: `src/client/src-core/TamaTsuzura/Client/State.hs:1938-2239`, `State/Helpers.hs:617-762,2132-2426`, 全 `Update/*`・`View/*`・テスト
- **現状と理想のギャップ**: `ClientState` が 150 フィールドを平坦保持しており、未認証・公開共有画面でも認証済みワークスペース状態が同居。結果、約 146 行×3（計 440 行）の手書き `state { ... }` リセット関数が存在し、新規フィールド追加時のリセット漏れによる**アカウント間データ残留リスク**をコンパイラが検知できない。
- **変更の概要**: `ClientState` を `DeviceState` + `SessionState`（`SessionBooting | SessionUnauthenticated | SessionPublicShare | SessionWorkspace`）へ再構成し、全ワークスペース状態を `SessionWorkspace` 内側へ封じ込める。
- **リスク**: クライアント全体のフィールド参照・テスト（3.3 万行）に広く波及するため、段階移行（まず `WorkspaceState` レコード括り出し → `SessionState` 封じ込め）で進める必要がある。
- **メリット**: **[型保証・セキュリティ・保守性]** ログアウト／401／アカウント切替時のデータ残留を型レベルで根絶し、440 行のリセット重複を削除。
- **依存関係**: `RF-CLH-01`
- **採否**: `採用（M79）`

### `RF-CLH-03`: 排他モーダル・確認ダイアログ・メニューの単一 ADT 化（`ActiveModal`/`ConfirmDialog`/`ActiveMenu`）
- **優先度 / 規模 / 移行方式**: `P1` / `L` / `移行不要`
- **対象箇所**: `State.hs`, `State/Helpers.hs:2110-2128`, `App.hs:726-736,826-836`, `View/Modals.hs`, `Update/*`
- **現状と理想のギャップ**: 排他モーダル・確認ダイアログが 20+ 個の独立 `Bool`/`Maybe` に散在し、`hasBlockingModalOpen`（17 条件手書き OR）と `App.hs` の追加列挙で排他・閉じる制御を人力維持。閉鎖中も `AccountSettingsState`（36 フィールド）・`BackupZipModalState`（23 フィールド）等が常時ヒープ占有。
- **変更の概要**: `activeModal :: Maybe ActiveModal`・`activeConfirm :: Maybe ConfirmDialog`・`activeMenu :: Maybe ActiveMenu` へ統合し、閉鎖時は状態を自動解放する。
- **リスク**: モーダル開閉を扱う `Update/*`・`View/*`・テストの広範な更新が必要。なお `RF-UI-01`（設定モーダル統合）と同時または直後に実施すると二重改修を避けられる。
- **メリット**: **[型保証・メモリ効率・可読性]** モーダル重複表示の根絶、32-bit Wasm メモリ削減、`RF-WEB-03`（JS 疑似クリック廃止）の前提整備。
- **依存関係**: `RF-UI-01`（相互連携推奨）
- **採否**: `採用（M79）`（M78 の `RF-UI-01` 設計時から統合モーダル収束を前提に連携実装）

### `RF-CLH-04`: サブステート状態機械の直和型化（`AsyncData`・`ActiveEditor`・`LruCache`・`SecretText`）
- **優先度 / 規模 / 移行方式**: `P1` / `L` / `移行不要`
- **対象箇所**: `State.hs`, `State/SubStates.hs`, `Update/*`, `View/*`
- **現状と理想のギャップ**: `WorkspaceLoadState`（19 `Bool`+4 `Maybe`）、`AccountSettingsState`（20 `Bool`+9 `Maybe`）、`BackupZipModalState`（排他 `Maybe` 2 つ等）、`PublicShareViewState`（5 `Bool`+5 `Maybe`）、`PrefsSyncState`（7 `Bool`+4 `Maybe`）が矛盾状態を許容。さらに `selectedDocument` と `draft`/`saving*`/`editorStats`/`previewCache` が分離、`OutlineState` の見出しと文字数が並列リスト、パスワード 5 箇所に手書き赤字マスク `Show` 重複。
- **変更の概要**: `AsyncData e a`、`ActiveEditor`、`ActiveSaveOp`、`LruCache k v`、`SyncLockState`、`SecretText`（`Show` 自動マスク）、`FilterState` での `Common.Api.TagFilter` 再利用を導入する。
- **リスク**: サブステート単位で独立に段階移行できるためリスクは制御可能。
- **メリット**: **[型保証・可読性・安全性]** 状態機械の不整合バグ・パスワード漏洩ログ・並列リスト長さ不一致をコンパイル時に排除。
- **依存関係**: `RF-CLH-02`（段階移行なら単独先行も可）
- **採否**: `採用（M79）`

### `RF-CLH-05`: 全サブアクション化・単一 `classifyAction` 統合（2,900 行圧縮）・世代/ハンドル `newtype`・バッチ状態化
- **優先度 / 規模 / 移行方式**: `P1` / `L` / `移行不要`
- **対象箇所**: `src/client/src-core/TamaTsuzura/Client/Action.hs` (3,325 行), `Action/SubActions.hs` (1,493 行), `State.hs`（残置サブアクション 4 種）, `Update/BackupExport.hs:1485-1890`
- **現状と理想のギャップ**: 6 つの網羅分類器が全アクションを 6 回反復列挙し **約 2,900 行のボイラープレート**を生んでいる。サブアクション 4 種が `State.hs` に残置。世代・ハンドル・進捗が生 `Int` で `ZipRestoreEntryRead` 等が **最大 11 引数（うち 7 連続 `!Int`）**。`Update/BackupExport.hs` では JSON/ZIP 復元ハンドラ（94 行×2＋74 行×2）が完全コピペ。
- **変更の概要**: 残りアクションを全ドメイン別サブアクション化して `Action.*` へ集約、6 分類器を単一 `classifyAction :: ClientAction -> ActionEffects` へ統合、`SessionSeq`/`ReqSeq tag`/`JsHandle tag` を導入し、バッチループ継続状態を `ActiveBatchJob` レコードへ移管して復元ハンドラ重複を統合する。
- **リスク**: アクション型変更がテスト含め波及するが、純粋な静的型変換のため `-Werror` で安全に完結可能。
- **メリット**: **[可読性・型保証・保守性]** 約 2,000〜2,500 行のコード削減、7 連続 `Int` 引数取り違え防止、新アクション追加コストの劇的削減。
- **依存関係**: なし
- **採否**: `採用（M79）`

### `RF-CLH-06`: クライアント巨大モジュール分割（`OfflineSync`/`Markdown`/`View.Modals`/`Update.Core`/`Helpers`/`Logic`）
- **優先度 / 規模 / 移行方式**: `P1` / `XL` / `移行不要`
- **対象箇所**: `OfflineSync.hs` (4,059 行・fan_in=27・56 フィールド `OfflineStore`), `Markdown.hs` (5,541 行), `View/Modals.hs` (4,078 行), `Update/Core.hs` (2,234 行・fan_in=13), `State/Helpers.hs` (2,984 行・fan_in=16), `Logic.hs` (2,287 行), `Update/Editor.hs:411` (`UpdateDispatch`)
- **現状と理想のギャップ**: `OfflineSync.hs` に無関係な 7 責務が同居し `OfflineStore` が 56 フィールドに肥大化（M73 追加分が `Maybe` 化）。`Markdown.hs` は 6 責務同居＋通常/検索レンダラ二重保守。`View/Modals.hs` は 4,078 行かつモーダル外殻 16 箇所・空スロット 132 箇所・セグメントボタン 78 箇所を手書き重複。`Update/Core.hs`・`State/Helpers.hs`・`Logic.hs` が循環回避の寄せ集め化。
- **変更の概要**: [target-architecture.md](./target-architecture.md) §5-3 の通り各巨大モジュールを責務別サブモジュールへ分割し、`Markdown` の通常/検索レンダラを `Maybe PreviewSearchSpec` で 1 系統化、共通 View 部品（`modalShell`, `emptySlot`, `segmentedControl`）を抽出する。
- **リスク**: 分割対象が大きいため、1 モジュール群ずつ独立コミットで段階分割すること。
- **メリット**: **[可読性・拡張性・ビルド速度]** fan_in 爆発の緩和、テストのモック構成簡素化、View・Markdown 重複削減。
- **依存関係**: `RF-CLH-01`, `RF-CMN-02`
- **採否**: `採用（M79）`

### `RF-CLH-07`: `View/*` 未メモ化ホットパスのキャッシュ化・Keyed VDOM 導入・軽量状態比較
- **優先度 / 規模 / 移行方式**: `P0` / `L` / `移行不要`
- **対象箇所**: `View/Modals.hs:889,996,1006,1414,2610`, `View/PublicShare.hs:246-256`, `View/Diff.hs:794`, `View/Editor.hs:1989`, `Markdown.hs:3555,3576`, `View/List.hs:1647`, `App.hs:753`
- **現状と理想のギャップ**: 以下の重い処理が毎 VDOM 描画で再実行されている：(1) 形式変換＋サイト警告走査、(2) 復元ループ 1 件完了ごとの `planBackupRestore`/`planZipImport`、(3) 3-way マージプレビューの Myers 全文差分、(4) パレット上下キー毎の全候補再生成・再ソート、(5) 公開共有の全文 Markdown 再パース、(6) 差分パネルの `parseUnifiedDiff`＋文字差分、(7) プレビュー全コードブロックの再字句解析、(8) 全一覧行の `formatTime` `[Char]` 変換。さらに **Keyed VDOM（`key_` / `keyProp`）が 0 箇所**、`App.hs:753` の `selectedDocument /= st0.selectedDocument` が最大 5 MiB 本文を比較。
- **変更の概要**: 上記 8 ホットパスの派生結果を状態側へメモ化し、文書一覧・リビジョン・診断・アウトライン・Markdown ブロックへ Miso 1.15 の Keyed VDOM（`Miso.Property.key_` / `keyProp` 等、`miso-1.15.0.0` 公開 API 準拠）を導入、`App.hs:753` を軽量メタ比較へ置換する。
- **リスク**: キャッシュ無効化条件の漏れがあると stale 表示になるため、入力変更時の再計算テストを必ず併設する。
- **メリット**: **[パフォーマンス・メモリ効率]** 32-bit Wasm・モバイル端末でのモーダル／パレット／差分／一覧描画のレスポンスとバッテリー消費を劇的に改善。
- **依存関係**: なし
- **採否**: `採用（M75）`

### `RF-CLH-08`: `I18n.hs`（6,095 行）ドメイン分割・`LocaleFormatter` 化・静的 `MisoString` 化検討
- **優先度 / 規模 / 移行方式**: `P2` / `L` / `移行不要`
- **対象箇所**: `src/client/src-core/TamaTsuzura/Client/I18n.hs` (6,095 行・fan_in=31・1,636 フィールド), `I18n/En.hs` (1,688 行), `View/Modals/Tools.hs:1021`, `Update/Editor.hs:3151`
- **現状と理想のギャップ**: `I18n.hs` がクライアント最多の fan_in=31 で文言 1 件追加が全体の 2/3 を再コンパイル。`isEnglishMessages` 二値分岐が `View`/`Update` まで漏出し第 3 言語追加に耐えない。また 1,636 静的文言が `!Text` のため毎描画 1,757 箇所の `ms` 変換が発生。
- **変更の概要**: ドメイン別 `I18n.*` モジュールへ分割し、`isEnglishMessages` をロケールごとの `LocaleFormatter` 関数レコードへ置換する。あわせて静的 UI 文言の `MisoString` 事前エンコード（Wasm バイナリサイズと描画速度の実測トレードオフ評価付き）を検討・適用する。
- **リスク**: 全 View/Update の import 整理が必要。`MisoString` 化は非 Wasm ネイティブテストとの両立検証が必要。
- **メリット**: **[拡張性・ビルド速度・パフォーマンス]** 再コンパイル範囲極小化、多言語拡張性向上、毎描画の JSFFI 文字列変換削減。
- **依存関係**: `RF-CMN-06`（拡張ハードコード 270 行撤去を先または同時に実施）
- **採否**: `採用（M79）`

### `RF-CLH-09`: `ClientEnv` DI 徹底（直接 `Ffi.*` 15 箇所収容・認証ガード統一）＆IDB 大容量本文エンベロープ分離
- **優先度 / 規模 / 移行方式**: `P1` / `M` / `移行不要`
- **対象箇所**: `Update/Share.hs:241,257-283`, `Update/OfflineSync.hs:2485,2724`, `Update/{Auth,Swr,Core}.hs` (`discardBootPrefetch` 12 箇所), `Update/BackupExport.hs`, `OfflineSync.hs`, `DraftStorage.hs`, `Ffi.hs:119-154`
- **現状と理想のギャップ**: `ClientEnv` 境界を迂回する直接 `Ffi.*` 呼び出しが 15 箇所存在し単体テスト検証不能。認証応答ガードも `Share.hs`/`BackupExport.hs` で手動再実装。さらに IndexedDB の 5 MiB 本文書込／読込が未だ `LazyBS -> StrictBS -> Text -> JSString -> JSON.parse` の多重コピー経路を通っている。
- **変更の概要**: 3 種の直接 `Ffi.*` を `ClientEnv` ポートへ収容し、認証ガードを `guardAuthResponse` へ統一する。IndexedDB 大容量本文経路も `Ffi.hs` 同様のメタ JSON＋生本文 2 引数/エンベロープ分離へ移行し、旧 `Ffi.hs` ラッパを削除する。
- **リスク**: JS 側ブリッジ（`offline-store.js` / `draft-storage.js`）との同時更新と JS/HS 単体テスト同期が必要。
- **メリット**: **[テスト容易性・メモリ効率・信頼性]** テストで全副作用をモック検証可能になり、数 MB 文書ローカル保存時の 32-bit Wasm ピークメモリを大幅削減。
- **依存関係**: なし
- **採否**: `採用（M79）`

---

## 6. Web / JS / CSS 層 (`WEB`)

### `RF-WEB-01`: CSS 密度トークン化＋単一属性 (`data-effective-density`) による 934 セレクタ重複削減
- **優先度 / 規模 / 移行方式**: `P1` / `L` / `移行不要`
- **対象箇所**: `src/client/web/styles/compact-{editor,sidebar-chrome,panels-modals}.css` (4,090 行), `styles/{navigation-organize,macros-print-stats,backup-diff-sync,writing-modes,tokens}.css`, `bridge/layout-scroll.js`
- **現状と理想のギャップ**: 全 CSS 15,652 行の約 26〜30%（934 セレクタ）が `:root[data-layout-density="compact"]` と `@media (max-width: 600px) :root:is([data-layout-density="auto"], ...)` の二重コピペで構成されている。
- **変更の概要**: `applyDisplaySettingsToDom` + `matchMedia('(max-width: 600px)')` の初期評価および `change` リスナー追従で単一属性 `data-effective-density="standard|compact"` を `<html ...>` に設定し、`tokens.css` へ密度トークン（制御高さ・パディング・フォントサイズ等）を導入して **約 3,000〜4,000 行の重複 CSS を削減**する（初回ペイント時の跳ね防止に属性未設定時の既定値と整合させる）。
- **リスク**: モバイル狭幅（標準 44px vs コンパクト 24px+）・画面回転／リサイズ追従・`forced-colors`・旧 CSS セレクタ文字列を検査する JS 単体テスト（`browser-bridge.test.mjs:4202` 等）の更新・Playwright E2E 視覚回帰確認が必須。
- **メリット**: **[可読性・保守性・転送量削減]** CSS 量を約 25% 圧縮し、新 UI 追加時の 2 重ルール記述を永久廃止。
- **依存関係**: なし
- **採否**: `採用（M78）`

### `RF-WEB-02`: CSS `@layer`・責務別再編・3 ブレークポイント・`z-index` トークン・独立 `print.css`
- **優先度 / 規模 / 移行方式**: `P1` / `L` / `移行不要`
- **対象箇所**: `src/client/web/styles.css` および `styles/*.css` 全 15 ファイル（15,652 行）
- **現状と理想のギャップ**: `@layer` 未使用で 15 ファイルの読み込み順に依存。ファイル名と中身が乖離（`revisions.css` の 83% が拡張/校正/ステータスバー、`modals.css` に公開共有ページ、`responsive.css` に雑居）、50 クラスが 4〜8 ファイルに分散。ブレークポイント 10 種乱立、`z-index` が 1 刻み過密＋`60` で競合リスク、`@media print` が 2 ファイル分散＋105 `!important`＋死んだ `.tt-macro-step-more` とフォールバック hex 乖離。
- **変更の概要**: `@layer tokens, base, components, layout, density, utilities, print;` を導入し、責務別ファイル構成・3 ブレークポイント（`900px`/`600px`/`359px`）・`z-index` トークン・テーマ変数リセット型 `print.css` へ再編し、`build-assets.mjs` を同期更新する。なお CodeMirror 6（`style-mod`）が無層 `<style>` を注入する仕様を踏まえ `.cm-*` 上書きは `EditorView.theme(...)` 側へ寄せるか無層維持とし、`@layer` での `!important` 優先順位逆転を防ぐため `@layer print` 以前の層から `!important`（`prefers-reduced-motion` 等）を除去する。
- **リスク**: CSS 詳細度・カスケード順序変化・CodeMirror 6 スタイル上書きの負けによる崩れを Playwright E2E（デスクトップ・モバイル・印刷・ダーク/セピア/ハイコントラスト）で網羅確認する必要がある。
- **メリット**: **[保守性・拡張性・可読性]** 読み込み順依存の脆さを解消し、スタイルの発見性と変更安全性を飛躍的に向上。
- **依存関係**: `RF-WEB-01`（同時実施が最も効率的）
- **採否**: `採用（M78）`

### `RF-WEB-03`: DOM スクレイピング＋疑似 `.click()` 廃止（正規化キーイベント通知・二重 rAF 撤去）
- **優先度 / 規模 / 移行方式**: `P1` / `M` / `移行不要`
- **対象箇所**: `src/client/web/bridge/{mobile-viewport,toast-escape}.js`, `src/client/web/editor/shortcuts.js:601-607`
- **現状と理想のギャップ**: JS が 30 種以上の CSS クラス／`data-*` を `document.querySelector` で覗き見して認証・モーダル・パネル状態を推測し、ボタンへ疑似 `.click()` を発火して Miso へ逆流させている（`__ttSuppressNextPaletteInputFocus` の二重 rAF ハック、5 つの `should*OnEscape` 重複、`.tt-history-open, .tt-extensions-open` の乖離）。
- **変更の概要**: Escape・マージショートカット・グローバルショートカットは JS から正規化イベントとして Wasm へ渡し、Miso 側（`activeModal` / `activeConfirm` / `activeMenu` / `inspector` / `zenMode`）の単一状態機械で優先順位判定を行う。JS 側には純粋なフォーカストラップ補助のみを残す。
- **リスク**: IME 変換中や入力欄フォーカス中の Escape 挙動・フォーカストラップ復帰を E2E で厳格確認する必要がある。
- **メリット**: **[アーキテクチャ境界・信頼性・保守性]** DOM クラス変更によるサイレント動作破壊とタイミングハックを根絶。
- **依存関係**: `RF-CLH-03`（単一 `ActiveModal` ADT と組み合わせると最大限シンプルになる）
- **採否**: `採用（M79）`

### `RF-WEB-04`: `offline-store.js` / `editor-entry.js` 分割・単一名前空間＆定数集約（実ドリフト 2 件修正含む）
- **優先度 / 規模 / 移行方式**: `P0` / `L` / `移行不要`
- **対象箇所**: `src/client/web/bridge/{offline-store,boot-prefetch,db,diagnostics,layout-scroll,mobile-viewport,draft-storage}.js`, `editor-entry.js`, `editor/{commands,extensions,shortcuts}.js`, `messages.js`, `sw.js`, `OfflineSync.hs:3372,3380`
- **現状と理想のギャップ**:
  - **実ドリフト 2 件**: (1) `boot-prefetch.js:16` の `SHARE_TOKEN_PATTERN` が最小 16 文字（正は 32 文字、`sw.js`・`Validation.hs` と乖離）、(2) `OfflineSync.hs:3372,3380` の FFI フォールバック JSON に `locale` と `lastExportOptions` が欠落。
  - `offline-store.js`（2,646 行）に 6 責務混在、`editor-entry.js`（78 フィールド）に印刷・モーダルフォーカス・分割リサイズ等の非エディタ責務が間借り。ライフサイクルリスナー 4 分散、グローバル変数 17 種・3 命名規則混在、小ユーティリティ 7 件重複（`resolveEffectiveLocale` 等）。
- **変更の概要**: 実ドリフト 2 件を修正したうえで、`offline-store.js` を 5 モジュールへ分割、非エディタ DOM 操作を `ui-bridge.js` へ分離、ライフサイクルを一元調停し、`globalThis.__tamatsuzura` 単一名前空間と `bridge/constants.js` 単一定数ファイルへ統合する。
- **リスク**: JS 単体テスト（`browser-bridge.test.mjs` 5,166 行等）と `build-assets.mjs` の追従更新が必要。
- **メリット**: **[信頼性・可読性・保守性]** 仕様ドリフトの根絶、God Class 解消、JSFFI 境界の明快化。
- **依存関係**: なし（実ドリフト 2 件は単独即時修正も可）
- **採否**: `採用（M75・M78）`（実ドリフト 2 件を M75 で即時修正し、JS モジュール分割・名前空間／定数統合を M78 で実施）

### `RF-WEB-05`: IndexedDB `user_ext_prefs` からの `cachedTemplates`/`recentDocIds` 分離と `oldVersion` 移行化
- **優先度 / 規模 / 移行方式**: `P1` / `M` / `自動マイグレーション`
- **対象箇所**: `src/client/web/bridge/{db,offline-store}.js`, `src/client/src-core/TamaTsuzura/Client/OfflineSync.hs:1670-1704`
- **現状と理想のギャップ**: 1 レコードの `user_ext_prefs` に 14 フィールド（最大 6.4 MiB の `cachedTemplates`＋全マクロ＋`lastSyncedPayload`＋高頻度更新 `recentDocIds`）が同居し、文書を開くたびに巨大 JSON 全量シリアライズ＆IDB 上書きが発生。また `upgradeTamatsuzuraDb` が `event.oldVersion` を見ず毎バージョン更新時に `cached_docs` 全件カーソル走査を実行。
- **変更の概要**: `DB_VERSION` を 9 へ上げ、`cached_templates`・`user_local_state`（`recentDocIds` 等）を `user_ext_prefs`（同期設定本体）から分離する。`upgradeTamatsuzuraDb` も `event.oldVersion < N` の段階移行へ修正する。
- **リスク**: 既存 IndexedDB v8 からの移行テスト（ログアウト消去・所有者分離含む）を JS 単体テスト＋E2E で検証すること。
- **メリット**: **[パフォーマンス・メモリ効率・拡張性]** 文書切替時の不要な数 MB JSON 生成・IDB 書き込み増幅を根絶。
- **依存関係**: `RF-WEB-04`
- **採否**: `採用（M78）`

### `RF-WEB-06`: FFI 結果エンベロープ・ショートカットプロトコル統一と `zip-reader`/`zip-writer` 遅延 `import()`
- **優先度 / 規模 / 移行方式**: `P2` / `M` / `移行不要`
- **対象箇所**: `src/client/web/{build-assets.mjs,browser-bridge.js,zip-writer.js,editor/shortcuts.js}`, `src/client/web/bridge/zip-reader.js`, `Client/{FileTransfer,OfflineSync,EditorBridge}.hs`
- **現状と理想のギャップ**: FFI エラー応答が 4 形式混在、ショートカットイベントが個別イベント 12 種＋`builtinShortcut` に分裂、`fold_all`/`unfold_all` が無駄な JS→Wasm→JS 往復。さらに低頻度の `zip-reader.js`（756 行）が初期バンドルに静的同梱、`zip-writer.js`（291 行）が毎起動 `modulepreload` されている。
- **変更の概要**: FFI 結果形式とショートカットプロトコルを統一し、`zip-reader.js`/`zip-writer.js` をモーダル利用時の動的 `import()` へ切り替える（SW `APP_SHELL_ASSETS` でのオフラインキャッシュは維持）。
- **リスク**: SW プリキャッシュと `build-assets.mjs` ハッシュ置換・`build-assets.test.mjs` の同期更新が必要。
- **メリット**: **[パフォーマンス・保守性]** 初期起動 JS パース量削減、FFI プロトコルの簡潔化。
- **依存関係**: `RF-WEB-04`
- **採否**: `採用（M78）`

---

## 7. UI 仕様の合理化 (`UI`)

### `RF-UI-01`: 分散 6 箇所の設定 UI を単一タブ付き「設定モーダル」へ統合
- **優先度 / 規模 / 移行方式**: `P1` / `XL` / `移行不要`
- **対象箇所**: `View/Chrome.hs:262-823`, `View/Modals.hs:1788-1968`, `View/Editor.hs:1341-1661`, `View/Modals/Tools.hs:89-850`, `View/Editor.hs:2335+`, `bridge/toast-escape.js`, `docs/MANUAL_TESTS.md`, `e2e/`
- **現状と理想のギャップ**: 設定 UI が 6 箇所に分散（ヘッダ直下の表示設定バー 562 行、モバイル詳細ボトムシート＋独自 Escape、アカウント設定モーダル、拡張フルペイン 321 行、ショートカットモーダル 760 行、統計ポップオーバー内 CPM）し、表示設定同期 UI が 2 箇所で完全重複。ヘッダ直下を圧迫し、モバイル用独自シートの複雑さを生んでいる。
- **変更の概要**: 単一のタブ付き **「設定モーダル（表示・執筆 / 拡張機能 / ショートカット / アカウント・同期 / アプリ情報）」** へ統合し、ヘッダには高頻度トグル（テーマ切替等）＋「設定」ボタンのみを残す。表示設定バー・詳細ボトムシート・拡張フルペイン・重複同期 UI を撤廃する（バージョン情報も未ログイン時は認証画面リンク／ログイン時は設定タブから到達維持）。
- **リスク**: **UI 導線の大幅刷新**。既存の全 E2E テスト（設定・拡張・ショートカット・アカウント操作）と `docs/MANUAL_TESTS.md`・`docs/project/features.md`・`docs/BROWSER_COMPATIBILITY.md` §2-7 の同期更新が必要。
- **メリット**: **[可読性・UX・保守性・波及削減]** ユーザーが「設定はここ」と迷わなくなり、Haskell View・State・JS Escape 制御・CSS を合計数千行単位で簡素化できる最大レバレッジ項目。
- **依存関係**: `RF-CLH-03`（相互連携推奨）
- **採否**: `採用（M78）`（UI 仕様全面合理化として採用確定）

### `RF-UI-02`: ヘッダ・PC ツールバー・ランチャー・入出力 5 導線・マクロ繰返モーダルの整理統合
- **優先度 / 規模 / 移行方式**: `P2` / `L` / `移行不要`
- **対象箇所**: `View/Chrome.hs:824-1087`, `View/Editor.hs:429-1040`, `View/List.hs`, `View/Modals.hs:751,941-1350`, `View/Modals/Tools.hs`
- **現状と理想のギャップ**: PC 幅でヘッダ 14 項目・ツールバー 25+ 項目がフラット展開、同一モーダルの「クイック切替」「コマンド」が 2 ボタン並置、入出力導線が 5 箇所に分裂（原本出力は形式変換モーダルの最初の選択肢と重複、サイドバー一括保存は復元・ZIP モーダルと重複）、マクロはツールバー 4 ボタン直置き＋2 モーダル分裂。
- **変更の概要**: ランチャー入口を 1 本化（`⌘K`/`⌘⇧P` 両ショートカット維持）、PC ツールバーを主要 7〜8 操作＋構造化 `…` メニューへ整理、入出力を「文書単位（エクスポート／形式変換）」と「ワークスペース単位（バックアップ・取込＋D&D）」の 2 系統に統合、マクロ繰返再生をマクロ管理またはパレット内へ統合する。
- **リスク**: UI 変更に伴い E2E テスト・`docs/MANUAL_TESTS.md`・`docs/project/features.md`・`docs/BROWSER_COMPATIBILITY.md` §2-7（代替ボタン導線の記載）の同期更新が必要。パワーユーザー向けショートカットは一切削らず維持すること。
- **メリット**: **[UX・可読性・保守性]** 画面の視覚ノイズ大幅低減、ツールバー 612 行および重複モーダル／アクションの削減。
- **依存関係**: `RF-UI-01`
- **採否**: `採用（M78）`（UI 仕様全面合理化として採用確定）

### `RF-UI-03`: 文書コンテキスト補助 UI（アウトライン／整理・バックリンク／校正診断）の共通インスペクタ化
- **優先度 / 規模 / 移行方式**: `P2` / `L` / `移行不要`
- **対象箇所**: `View/Editor.hs`, `Update/Editor.hs`, `State.hs`, `styles/{revisions,navigation-organize,writing-modes}.css`
- **現状と理想のギャップ**: ワークスペース内に 8 系統の補助 UI が異なる表示方式（フルペイン置換・上段インライン展開・左レール・上段ドロワー・ポップオーバー）で混在し、相互排他やモバイル狭幅のレイアウト計算が複雑化。
- **変更の概要**: `RF-UI-01` で拡張パネルを設定モーダルへ移したうえで、文書コンテキスト系 3 パネル（**アウトライン / 整理・バックリンク / 校正診断**）を共通のタブ切替「文書インスペクタ（PC 右/左レール・モバイルドロワー）」へ統一する（リビジョン履歴のみ差分比較のため独立ビュー維持）。
- **リスク**: UI レイアウト変更に伴う CSS・E2E・手動テスト手順の更新、および CodeMirror 子インデックス不変条件（Undo 履歴保護）の厳格維持が必要。
- **メリット**: **[UX・保守性・型保証]** 3 パネルの開閉状態を単一 `Maybe InspectorTab` に集約し、相互排他とレスポンシブ CSS を劇的に簡素化。
- **依存関係**: `RF-UI-01`
- **採否**: `採用（M78）`（UI 仕様全面合理化として採用確定）

### `RF-UI-04`: モバイル片手下部バーの単一 DOM 化（`isSwrPending` 漏れバグ修正含む）＆一括フォルダ `<datalist>` 置換
- **優先度 / 規模 / 移行方式**: `P0` / `M` / `移行不要`
- **対象箇所**: `View/Editor.hs:230-265,429-463`, `View/List.hs:126-137,311-450,1448-1454`, `styles/compact-{editor,sidebar-chrome}.css`
- **現状と理想のギャップ**: `mobileToolbarPosition`（`bottomMode`）により View が完全に二股分岐し CSS 540 行超が重複。その結果、**`View/List.hs:434-438`（`viewListBottomDock` の新規作成ボタン）で `isSwrPending state` ガードが欠落する実バグ**が発生済み。また `View/List.hs:1448` に `features.md` 方針と矛盾する `<datalist>` が残存。
- **変更の概要**: まず `isSwrPending` ガード漏れを確実に修正したうえで、モバイル操作バーの DOM を 1 系統に統一し CSS `order` / `flex-direction` で上下・左右利き手を切り替える。一括フォルダ移動も整理パネル共通のインライン候補チップ UI へ統一する。
- **リスク**: モバイル狭幅＋ソフトキーボード展開時のアクセサリバー追従（iOS Safari `visualViewport` 含む）の丁寧な検証が必要。
- **メリット**: **[信頼性・保守性・UX]** 実バグ修正、View 二重保守と CSS 500 行超の撤去、モバイル候補選択 UX の統一。
- **依存関係**: なし（`isSwrPending` ガード修正自体は最小単独修正も可能）
- **採否**: `採用（M75・M78）`（`isSwrPending` ガード漏れ修正を M75 で即時実施し、単一 DOM 化・`<datalist>` 置換を M78 で実施）

### `RF-UI-05`: `DisplaySettings` の同期設定 vs 端末レイアウト状態の型・ストレージ分離
- **優先度 / 規模 / 移行方式**: `P1` / `M` / `互換吸収`
- **対象箇所**: `Client/OfflineSync.hs:1041-1092,1166-1240`, `bridge/layout-scroll.js:498-591,1164-1194`, `State/SubStates.hs:374`
- **現状と理想のギャップ**: `DisplaySettings` 25 項目に同期対象 12 項目・端末固有設定・一時 UI 開閉状態（`sidebarCollapsed`, `mdHelperCollapsed`, `splitRatioPercent`）・直近エクスポート選択肢（`lastExportOptions`）が混在。結果、JS 側 `scrubSyncedDisplaySettingsToGuest` に端末ローカル 13 項目の手書きホワイトリストが必要になり、Haskell 側コメント旧記載（`OfflineSync.hs:1077` / `State/SubStates.hs:374` の「11 項目」）やフォールバック欠落ドリフトを生んでいる。
- **変更の概要**: `SyncedDisplayPrefs`（サーバ同期対象・ログアウト時ゲスト基準スクラブ対象）と `DeviceLayoutPrefs`（端末固有・非同期）の 2 型（＋明確な `localStorage` キーまたはトップレベル 2 セクション）へ分離し、手書きホワイトリストを不要にする。
- **リスク**: 既存 `localStorage("tamatsuzura_display_settings")` および未ログイン用 `localStorage("tamatsuzura_guest_display_settings")` からの透過読込フォールバック（互換吸収）を実装して既存設定を維持する。
- **メリット**: **[型保証・セキュリティ・保守性]** ログアウト時スクラブ漏れを型構造で防止し、同期対象境界を自明化。
- **依存関係**: `RF-CMN-04`
- **採否**: `採用（M78）`

---

## 8. 横断規約・衛生改善 (`XCT`)

### `RF-XCT-01`: レコードフィールド接頭辞・開閉フラグ・`unWrap`・`Show`/`ToText`・関数/キー命名統一
- **優先度 / 規模 / 移行方式**: `P3` / `L` / `移行不要 / 互換吸収`（ストレージキー変更を含める場合は `互換吸収`）
- **対象箇所**: `Common/{Template,Preferences,Text,Document,Api,Auth,Revision}.hs`, `ExtensionApi.hs`, `Server/Storage/*.hs`, `Client/{State,Action,I18n}.hs`, `client/web/`
- **現状と理想のギャップ**: `DuplicateRecordFields + NoFieldSelectors + OverloadedRecordDot` 採用にもかかわらず `tpl*`/`ss*`/`share*`/`pubShare*`/`macro*`/`psj*` 等の冗長接頭辞が混在（`st.shareModal.shareModalOpen` 等の二重修飾）。開閉 `Bool` 11 命名、位置引数 `newtype` と `unWrap` 混在、`Show`/`ToText` 二重定義、`ShortcutEditorOp` のみ非 `*Action`、Storage 関数の `User` / `*At` 揺れ、JS/HS 内部 JSON の snake/camel 混在、`I18n` サブレコード名揺れ。
- **変更の概要**: [target-architecture.md](./target-architecture.md) §7-2 の規約に従い命名を一貫化する（外部 API JSON や既存 `localStorage`/IDB キー名を変える場合は互換読込または刷新マイルストーンに合わせる）。
- **リスク**: 変更ファイル数が多い（純粋リネーム中心のためコンパイルチェックで安全だが、他リファクタリングの最後に実施するとコンフリクトを避けられる）。
- **メリット**: **[可読性・一貫性]** コードベース全体の予測可能性・自己文書化向上。
- **依存関係**: 各領域の構造再編後に実施するのが最も効率的
- **採否**: `採用（M80）`

### `RF-XCT-02`: 巨大関数（100 行超 107 関数等）の分割整理と死蔵／no-op 互換ラッパ撤去
- **優先度 / 規模 / 移行方式**: `P3` / `M` / `移行不要`
- **対象箇所**: `View/List.hs` (`viewListFilters` 808 行), `View/Modals/Tools.hs` (`viewShortcutsHelpModal` 760 行), `View/Diff.hs` (`viewRevisionHistoryPanel` 644 行), `App.hs` (`updateClientCore` 642 行・`updateClient` 274 行), `EditorBridge.hs` (`extractNetProseLines` 583 行), `State/Helpers.hs:2626` (`normalizeViewMode` no-op), `Markdown.hs:46-65`（13 互換ラッパ）, `OfflineSync.hs:131-139`（7 互換ラッパ）
- **現状と理想のギャップ**: クライアントだけで 100 行超関数 107 個・300 行超関数 30 個が存在。また M67 以降の完全 no-op `normalizeViewMode`（9 箇所呼出残存）や 20 以上のレガシー互換ラッパが散在。
- **変更の概要**: 巨大関数を責務別サブ関数・ポストフックへ分割し、死蔵／no-op ラッパと不要な `<> [x]` リスト末尾結合を撤去する。
- **リスク**: 低（機能変更なし）。
- **メリット**: **[可読性・保守性]** 関数単位の理解容易性・変更時の局所性向上。
- **依存関係**: `RF-CLH-06`, `RF-SRV-02`
- **採否**: `採用（M80）`

---

## 9. 既存 `backlog.md` 項目との関連整理

[backlog.md](../backlog.md) の既存 11 件について、本カタログとの関係を整理しました。

| `backlog.md` の既存課題 | 本カタログとの関連 | 扱い方針 |
| --- | --- | --- |
| 外部 `.wasm` 拡張動的ロード＋Web Worker 分離 | **`RF-CMN-06`** が JSON 境界・多言語化・構造化エラーの前提基盤を整備 | 動的ロード実装自体は引き続き `backlog.md` 維持 |
| オフライン時バックリンクの `cached_doc_bodies` 全件拡張 | **`RF-DB-04`** / **`RF-CLH-09`**（省メモリ境界）と関連するが、32-bit Wasm メモリ制約のトレードオフあり | 引き続き `backlog.md` 維持 |
| 文書ダイレクト起動 SWR の最新化差し替え UX 見直し | **`RF-CLH-02`**（`ModeSwrPending` 型整理）・**`RF-UI-04`**（`isSwrPending` 漏れ修正）で堅牢化 | SWR 無効化オプション化等は引き続き `backlog.md` 維持 |
| その他 8 件（招待制、5 MiB 超ストリーミング、第三者拡張 CSP、2 ストロークキー、カスタムマージルール、IDB 静止時暗号化、`[[文書#見出し]]` アンカースクロール、ARM64 HLint） | 機能拡張・インフラ要件のため本リファクタリング対象外 | そのまま `backlog.md` 維持 |

---

## 10. 確定した実装マイルストーン構成（M75〜M80）

Phase 3 のユーザー合意により、全 50 項目を依存関係順に以下の **6 段階マイルストーン（M75〜M80）** として [milestones.md](../milestones.md) および [PROJECT.md](../../PROJECT.md) へ確定起票しました。

```mermaid
flowchart LR
    M75["M75: P0 バグ・ドリフト・性能地雷の即時解消"]
    M76["M76: 共通層・拡張機構の型安全化と基盤統一"]
    M77["M77: サーバ・DB・API 契約と永続化の刷新"]
    M78["M78: UI 仕様合理化 + CSS/JS 境界刷新"]
    M79["M79: クライアント Haskell 状態・モジュール刷新"]
    M80["M80: API v2/カーソル・横断命名/粒度仕上げ"]

    M75 --> M76
    M76 --> M77
    M76 --> M78
    M78 --> M79
    M77 --> M80
    M79 --> M80
```

| 確定マイルストーン | 担当項目 ID（全 50 件網羅） | 狙い・特徴 |
| --- | --- | --- |
| **M75（P0 緊急品質・性能・ドリフト修正）** | `RF-DB-01`, `RF-DB-02`, `RF-DB-03`, `RF-CMN-01`, `RF-CMN-02`, `RF-SRV-03`, `RF-CLH-07`, `RF-WEB-04`（ドリフト 2 件）, `RF-UI-04`（`isSwrPending` ガード漏れ） | 破壊的変更ゼロで実バグ・O(N²)/OOM 地雷・Warp 障害接続バグ・描画ホットパスを最速解消 |
| **M76（共通層・拡張機構の型安全化＆共通基盤）** | `RF-CMN-03`, `RF-CMN-04`, `RF-CMN-05`, `RF-CMN-06`, `RF-CMN-07`, `RF-CMN-08`, `RF-API-07` | サーバ・クライアント双方の土台である `common` と `extension-api` を先に綺麗にする |
| **M77（サーバ・DB 抜本刷新・API 契約＆CGI 最適化）** | `RF-API-01`, `RF-API-02`, `RF-API-03`, `RF-API-04`, `RF-DB-04`（案 B）, `RF-DB-05`, `RF-DB-06`（制約＋Unix μs 整数時刻）, `RF-DB-07`, `RF-SRV-01`, `RF-SRV-02`, `RF-SRV-04`, `RF-SRV-05`, `RF-SRV-06` | ファントム型 Tx・サーバ分割・新世代 DB スキーマ（案 B FTS5・Unix μs 整数時刻・エクスポート＆インポート移行）・CGI 起動削減・OpenAPI 契約保証 |
| **M78（UI 仕様合理化＋CSS/JS 境界刷新）** | `RF-UI-01`, `RF-UI-02`, `RF-UI-03`, `RF-UI-04`（単一 DOM 化・`<datalist>` 置換）, `RF-UI-05`, `RF-WEB-01`, `RF-WEB-02`, `RF-WEB-04`（残りの分割・統合）, `RF-WEB-05`, `RF-WEB-06` | 設定統合モーダル・ツールバー/インスペクタ/下部バー整理・CSS 4,000 行削減・IDB 分離・JS 分割 |
| **M79（クライアント Haskell 状態モデル・モジュール刷新＆JS 逆流廃止）** | `RF-CLH-01`, `RF-CLH-02`, `RF-CLH-03`, `RF-CLH-04`, `RF-CLH-05`, `RF-CLH-06`, `RF-CLH-08`, `RF-CLH-09`, `RF-WEB-03` | `SessionState`・`ActiveModal`・単一 `classifyAction`・`View` レイヤ健全化・巨大モジュール/I18n 分割・JS 疑似クリック廃止 |
| **M80（API 名前空間刷新・カーソル・横断命名仕上げ）** | `RF-API-05`（過渡期ルートエイリアス併置）, `RF-API-06`, `RF-XCT-01`, `RF-XCT-02` | 破壊的 API 刷新（1 リリース過渡期エイリアス付き）・カーソルページネーション・全パッケージ命名/粒度/死蔵コードの最終統一 |

> **補足**:
> - 全 11 件の `P0` のうち、`RF-CMN-04`（`MacroStore` 昇格・規模 L・互換吸収あり）は M76、`RF-API-01`（`RF-CMN-05` 依存）は M77 へ配置し、M75 は型刷新や互換吸収を伴わない即時修正 9 件に絞っています。
> - `RF-WEB-03`（JS 疑似クリック廃止）は `RF-CLH-03`（`ActiveModal` ADT）に依存するため M79 へ配置しています。M78 の `RF-UI-01` 実装時は M79 の `ActiveModal` ADT 収束を見据えた最小結合構造で進め、手戻りを抑えます。
