# PROJECT.md

プロジェクトの**現在地**と**次に行うべきタスク**を記録するドキュメントです。
本ファイルは常に短く簡潔に保ちます (目安 80 行以内)。
完了したタスクの詳細な記録は [project/history/](./project/history/) にマイルストーン単位で切り出します。

作業の進め方および実装完了条件は [AGENTS.md](../AGENTS.md) を参照してください。

---

## 現在地

M0〜M87（全 88 件）および **M88 Phase 1〜Phase 2** が完了しました。次は **M88 Phase 3**（CSS クリティカル分割・前後ベンチマーク実測・総合検証＆完了アーカイブ）に着手します。

| マイルストーン | 内容 | 状態 | 完了記録 |
| --- | --- | --- | --- |
| M0〜M87 | 基盤・MVP・認証・差分・拡張・PWA・性能・セキュリティ・コンパクト UI・マクロ・印刷・執筆統計・ライブアウトライン・縦書き・クイックスイッチャー・ピン留め／フォルダツリー・バックアップ／ZIP・保存前差分／Side-by-Side・マルチ端末同期・配信最適化／CI・FTS5・一括操作／テンプレート・リビジョン／ドラフト／3-way マージ・拡張 v2・モバイル／テーマ／i18n・アカウント／公開共有・セルフホスト／実 CGI・文書ダイレクト起動高速化・全体リファクタリング設計（M74）〜全 6 段階実装（M75〜M80）・Android PWA 切替 UX 改善（M81〜M86）・文書起動時の視覚的ちらつき解消（M87）（全 88 件） | **完了** | [完了履歴一覧](./project/history/README.md) |
| M88 | 文書表示起動の物理高速化（Miso 同期ブートストラップ・プレビュー時 CodeMirror 遅延構築・CSS クリティカル分割） | 進行中 (Phase 2 完了) | — |

※ 各マイルストーンの詳細は [project/milestones.md](./project/milestones.md)、Android PWA 切替 UX 改善計画・評価カタログは [project/android-pwa-switching/README.md](./project/android-pwa-switching/README.md)、全体リファクタリング設計は [project/refactoring/README.md](./project/refactoring/README.md)、先送り課題・過渡期 API エイリアス撤去トラッキングは [project/backlog.md](./project/backlog.md) を参照してください。

---

## 次のタスク

**M88: 文書表示起動の物理高速化（Miso 同期ブートストラップ・プレビュー時 CodeMirror 遅延構築・CSS クリティカル分割）**（詳細・完了条件は [project/milestones.md](./project/milestones.md) を参照）

- [x] **Phase 1**: Miso 初回マウントの同期ブートストラップ統合（`SessionBooting` 初期 VDOM 二重計算排除・M33 フェイルクローズ維持）
- [x] **Phase 2**: `ModePreview` 起動時の CodeMirror 6 構築遅延化（プレビュー初回描画最速化・編集切替時 Undo／カーソル無回帰引き継ぎ）
- [ ] **Phase 3**: CSS クリティカル分割（厳格 CSP・`@layer` 順序・SW／`setup.sh` 整合）・前後ベンチマーク実測・総合検証＆完了アーカイブ

※ 完了条件は [AGENTS.md](../AGENTS.md)、手動検証手順は [MANUAL_TESTS.md](./MANUAL_TESTS.md)、実稼働テスト手順は [LIVE_TESTS.md](./LIVE_TESTS.md) を参照。
