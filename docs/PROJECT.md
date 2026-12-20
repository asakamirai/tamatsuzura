# PROJECT.md

プロジェクトの**現在地**と**次に行うべきタスク**を記録するドキュメントです。
本ファイルは常に短く簡潔に保ちます (目安 80 行以内)。
完了したタスクの詳細な記録は [project/history/](./project/history/) にマイルストーン単位で切り出します。

作業の進め方および実装完了条件は [AGENTS.md](../AGENTS.md) を参照してください。

---

## 現在地

M0〜M77（全 78 件）完了済み。次は **M78（全体リファクタリング Phase D：UI 仕様全面合理化＋CSS 密度トークン／`@layer`＋JS／IndexedDB 境界刷新）** に着手します。

| マイルストーン | 内容 | 状態 | 完了記録 |
| --- | --- | --- | --- |
| M0〜M77 | 基盤・MVP・認証・差分・拡張・PWA・性能・セキュリティ・コンパクト UI・マクロ・印刷・執筆統計・ライブアウトライン・縦書き・クイックスイッチャー・ピン留め／フォルダツリー・バックアップ／ZIP・保存前差分／Side-by-Side・マルチ端末同期・配信最適化／CI・FTS5・一括操作／テンプレート・リビジョン／ドラフト／3-way マージ・拡張 v2・モバイル／テーマ／i18n・アカウント／公開共有・セルフホスト／実 CGI・文書ダイレクト起動高速化・全体リファクタリング設計（M74）・Phase A P0 修正（M75）・Phase B 共通層＆拡張 v3 刷新（M76）・Phase C サーバ基盤／新世代 DB（案 B FTS5・Unix μs）／API 契約＆CGI 最適化（M77）（全 78 件） | **完了** | [完了履歴一覧](./project/history/README.md) |
| M78 | 全体リファクタリング Phase D：UI 仕様全面合理化＋CSS 密度トークン／`@layer`＋JS／IndexedDB 境界刷新（10 件） | 進行中 (Phase 1〜2 完了) | — |
| M79 | 全体リファクタリング Phase E：クライアント Haskell 状態モデル・モジュール／I18n 刷新＆JS 疑似クリック廃止（9 件） | 未着手 | — |
| M80 | 全体リファクタリング Phase F：API 名前空間刷新（過渡期エイリアス併置）・カーソルページネーション・横断命名／粒度仕上げ（4 件） | 未着手 | — |

※ 各マイルストーンの詳細は [project/milestones.md](./project/milestones.md)、全体リファクタリング設計・全 50 項目カタログ（うち `RF-WEB-04`・`RF-UI-04` の 2 件は M75/M78 へ段階分割）は [project/refactoring/README.md](./project/refactoring/README.md) を参照してください。

---

## 次のタスク

**M78: 全体リファクタリング Phase D（UI 仕様合理化＋CSS 密度トークン／`@layer`＋JS／IndexedDB 境界刷新）**

- [x] **Phase 1**: CSS アーキテクチャ刷新（`RF-WEB-01` `data-effective-density="standard|compact"`＋密度トークンで二重コピペ撤廃、`RF-WEB-02` `@layer` 導入・責務別ファイル再編・3 ブレークポイント統一・`z-index` トークン化・独立 `print.css`・`build-assets.mjs`／`lint-static.py` 同期）
- [x] **Phase 2**: JS・IndexedDB・設定ストレージ境界刷新（`RF-WEB-04` 残り `offline-store.js` 5 分割・`ui-bridge.js` 分離・ライフサイクル調停・`globalThis.__tamatsuzura`／`bridge/constants.js` 集約、`RF-WEB-05` IDB v9 分離＆`oldVersion` 段階移行、`RF-WEB-06` FFI エンベロープ／ショートカット統一＆ZIP 遅延 `import()`、`RF-UI-05` `SyncedDisplayPrefs`／`DeviceLayoutPrefs` 分離＆互換吸収）
- [ ] **Phase 3**: UI 仕様全面合理化・E2E・ドキュメント同期・完了アーカイブ（`RF-UI-01` 単一タブ統合設定モーダル、`RF-UI-02` ランチャー／ツールバー／入出力／マクロ再生整理、`RF-UI-03` 共通文書インスペクタドロワー、`RF-UI-04` 残り単一 DOM モバイル下部バー＆`<datalist>` 置換）

※ 完了条件は [AGENTS.md](../AGENTS.md)、手動検証手順は [MANUAL_TESTS.md](./MANUAL_TESTS.md)、実稼働テスト手順は [LIVE_TESTS.md](./LIVE_TESTS.md) を参照。
