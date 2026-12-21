# PROJECT.md

プロジェクトの**現在地**と**次に行うべきタスク**を記録するドキュメントです。
本ファイルは常に短く簡潔に保ちます (目安 80 行以内)。
完了したタスクの詳細な記録は [project/history/](./project/history/) にマイルストーン単位で切り出します。

作業の進め方および実装完了条件は [AGENTS.md](../AGENTS.md) を参照してください。

---

## 現在地

計画済みマイルストーン M0〜M82 が完了済み（M81〜M82 で Android PWA アプリ切替 UX 改善の全 28 観点を実測評価・採否確定し、採用 26 観点を M83〜M86 として起票）。現在 **M83（起動即効高速化・SW バイパス・Page Lifecycle／実機診断基盤）の Phase 2** を進行中です。

| マイルストーン | 内容 | 状態 | 完了記録 |
| --- | --- | --- | --- |
| M0〜M82 | 基盤・MVP・認証・差分・拡張・PWA・性能・セキュリティ・コンパクト UI・マクロ・印刷・執筆統計・ライブアウトライン・縦書き・クイックスイッチャー・ピン留め／フォルダツリー・バックアップ／ZIP・保存前差分／Side-by-Side・マルチ端末同期・配信最適化／CI・FTS5・一括操作／テンプレート・リビジョン／ドラフト／3-way マージ・拡張 v2・モバイル／テーマ／i18n・アカウント／公開共有・セルフホスト／実 CGI・文書ダイレクト起動高速化・全体リファクタリング設計（M74）および全 6 段階実装（M75〜M80）・Android PWA アプリ切替 UX 観点洗い出し（M81）および技術評価・採否確定（M82）（全 83 件） | **完了** | [完了履歴一覧](./project/history/README.md) |
| M83 | Android PWA 起動即効高速化・SW バイパス・Page Lifecycle／実機診断基盤（6 観点＋JS 削減） | **進行中** | — |
| M84 | Android PWA Wasm バイナリ＆メモリフットプリント抜本削減・LMK 耐性強化（6 観点） | **未着手** | — |
| M85 | Android PWA 切替同期・状態連続性・モバイル操作性・`launch_handler`（11 観点） | **未着手** | — |
| M86 | Android PWA 即時閲覧シェル（案 A）・Undo 履歴永続化・App Shortcuts（3 観点） | **未着手** | — |

※ 各マイルストーンの詳細は [project/milestones.md](./project/milestones.md)、Android PWA 切替 UX 改善計画・評価カタログは [project/android-pwa-switching/README.md](./project/android-pwa-switching/README.md)、全体リファクタリング設計は [project/refactoring/README.md](./project/refactoring/README.md)、先送り課題・過渡期 API エイリアス撤去トラッキングは [project/backlog.md](./project/backlog.md) を参照してください。

---

## 次のタスク

### M83: Android PWA 起動即効高速化・SW バイパス・Page Lifecycle／実機診断基盤
- [x] **Phase 1**: Page Lifecycle API（`freeze`/`resume`/`wasDiscarded`）統合（`P-SYNC-04`）、実機向け起動・メモリ・破棄診断可視化（`P-PWA-05`）、直接 `Response` Wasm インスタンス化（`P-BOOT-01`）
- [ ] **Phase 2**: Wasm 並列単一 Tx IDB プリリード、スリムブートストラップ＆生本文エンベロープ分離、起動アクション `BootDeviceSnapshot` 集約（`P-BOOT-03` 前半）（← 次）
- [ ] **Phase 3**: `editor-bridge.js` 軽量化（`@lezer/markdown` 直接構成・マクロ遅延 `import()`・二重 `EditorState.create` 統合）、SW Static Routing API（`Vary` オフライン検証ゲート付き）＆メモ化、レジューム演出最適化、前後実測＆完了アーカイブ（`P-BOOT-03` 後半・`P-MEM-04` 一部・`P-BOOT-04`・`P-BOOT-06`）

※ 完了条件は [AGENTS.md](../AGENTS.md)、手動検証手順は [MANUAL_TESTS.md](./MANUAL_TESTS.md)、実稼働テスト手順は [LIVE_TESTS.md](./LIVE_TESTS.md) を参照。
