# PROJECT.md

プロジェクトの**現在地**と**次に行うべきタスク**を記録するドキュメントです。
本ファイルは常に短く簡潔に保ちます (目安 80 行以内)。
完了したタスクの詳細な記録は [project/history/](./project/history/) にマイルストーン単位で切り出します。

作業の進め方および実装完了条件は [AGENTS.md](../AGENTS.md) を参照してください。

---

## 現在地

M0〜M78（全 79 件）完了済み。現在 **M79（全体リファクタリング Phase E：クライアント Haskell 状態モデル・モジュール／I18n 刷新＆JS 疑似クリック廃止）** を進行中です（Phase 1〜2 完了）。

| マイルストーン | 内容 | 状態 | 完了記録 |
| --- | --- | --- | --- |
| M0〜M78 | 基盤・MVP・認証・差分・拡張・PWA・性能・セキュリティ・コンパクト UI・マクロ・印刷・執筆統計・ライブアウトライン・縦書き・クイックスイッチャー・ピン留め／フォルダツリー・バックアップ／ZIP・保存前差分／Side-by-Side・マルチ端末同期・配信最適化／CI・FTS5・一括操作／テンプレート・リビジョン／ドラフト／3-way マージ・拡張 v2・モバイル／テーマ／i18n・アカウント／公開共有・セルフホスト／実 CGI・文書ダイレクト起動高速化・全体リファクタリング設計（M74）・Phase A P0 修正（M75）・Phase B 共通層＆拡張 v3 刷新（M76）・Phase C サーバ基盤／新世代 DB／API 契約＆CGI 最適化（M77）・Phase D UI 全面合理化＋CSS `@layer`／密度トークン＋JS／IDB v9 刷新（M78）（全 79 件） | **完了** | [完了履歴一覧](./project/history/README.md) |
| M79 | 全体リファクタリング Phase E：クライアント Haskell 状態モデル・モジュール／I18n 刷新＆JS 疑似クリック廃止（9 件） | 進行中（Phase 1〜2 完了） | — |
| M80 | 全体リファクタリング Phase F：API 名前空間刷新（過渡期エイリアス併置）・カーソルページネーション・横断命名／粒度仕上げ（4 件） | 未着手 | — |

※ 各マイルストーンの詳細は [project/milestones.md](./project/milestones.md)、全体リファクタリング設計・全 50 項目カタログ（うち `RF-WEB-04`・`RF-UI-04` の 2 件は M75/M78 へ段階分割）は [project/refactoring/README.md](./project/refactoring/README.md) を参照してください。

---

## 次のタスク

**M79: 全体リファクタリング Phase E（クライアント Haskell 状態モデル・モジュール／I18n 刷新＆JS 疑似クリック廃止）**

- [x] **Phase 1**: レイヤリング健全化・アクション圧縮・DI 境界＆IDB エンベロープ（`RF-CLH-01` `View/*` の `Client.App` 依存全廃、`RF-CLH-05` 全サブアクション化・単一 `classifyAction` 統合・世代／ハンドル `newtype`・`ActiveBatchJob` 化＆復元重複撤去、`RF-CLH-09` 直接 `Ffi.*` 15 箇所の `ClientEnv` 収容・`guardAuthResponse` 統一・IDB 大容量本文エンベロープ分離）
- [x] **Phase 2**: 状態モデル全面刷新＆JS 疑似クリック廃止（`RF-CLH-02` `DeviceState`＋`SessionState` 階層化＆440 行リセット重複撤去、`RF-CLH-03` `ActiveModal` / `ConfirmDialog` / `ActiveMenu` 単一 ADT 化、`RF-CLH-04` `AsyncData` / `ActiveEditor` / `ActiveSaveOp` / `LruCache` / `SyncLockState` / `SecretText` 導入、`RF-WEB-03` JS DOM スクレイピング＋疑似 `.click()`・二重 rAF 廃止＆正規化キーイベント通知）
- [ ] **Phase 3**: 巨大モジュール・I18n 分割・検証・完了アーカイブ（`RF-CLH-06` `OfflineSync`/`Markdown`/`View.Modals`/`Update.Core`/`State.Helpers`/`Logic` 分割＆共通 View 部品抽出、`RF-CLH-08` `I18n.hs` ドメイン分割・`LocaleFormatter` 化・静的 `MisoString` 化実測適用）

※ 完了条件は [AGENTS.md](../AGENTS.md)、手動検証手順は [MANUAL_TESTS.md](./MANUAL_TESTS.md)、実稼働テスト手順は [LIVE_TESTS.md](./LIVE_TESTS.md) を参照。
