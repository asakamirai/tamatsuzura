# PROJECT.md

プロジェクトの**現在地**と**次に行うべきタスク**を記録するドキュメントです。
本ファイルは常に短く簡潔に保ちます (目安 80 行以内)。
完了したタスクの詳細な記録は [project/history/](./project/history/) にマイルストーン単位で切り出します。

作業の進め方および実装完了条件は [AGENTS.md](../AGENTS.md) を参照してください。

---

## 現在地

計画済みマイルストーン M0〜M83 が完了済み（M83 で Android PWA 文書リロード初回編集可能到達を CPU 4x・228 KiB で `1,623.4 ms` → `824.9 ms` [-49.2%] へ短縮し、`editor-bridge.js` -27.7% raw / -30.1% br・SW Static Routing バイパス・Page Lifecycle／実機診断基盤を整備）。現在 **M84（Android PWA Wasm バイナリ＆メモリフットプリント抜本削減・LMK 耐性強化）の Phase 1** に着手します。

| マイルストーン | 内容 | 状態 | 完了記録 |
| --- | --- | --- | --- |
| M0〜M83 | 基盤・MVP・認証・差分・拡張・PWA・性能・セキュリティ・コンパクト UI・マクロ・印刷・執筆統計・ライブアウトライン・縦書き・クイックスイッチャー・ピン留め／フォルダツリー・バックアップ／ZIP・保存前差分／Side-by-Side・マルチ端末同期・配信最適化／CI・FTS5・一括操作／テンプレート・リビジョン／ドラフト／3-way マージ・拡張 v2・モバイル／テーマ／i18n・アカウント／公開共有・セルフホスト／実 CGI・文書ダイレクト起動高速化・全体リファクタリング設計（M74）〜全 6 段階実装（M75〜M80）・Android PWA 切替 UX 洗い出し（M81）・技術評価＆採否確定（M82）・起動即効高速化／SW バイパス／Page Lifecycle／診断基盤（M83）（全 84 件） | **完了** | [完了履歴一覧](./project/history/README.md) |
| M84 | Android PWA Wasm バイナリ＆メモリフットプリント抜本削減・LMK 耐性強化（6 観点） | **進行中** | — |
| M85 | Android PWA 切替同期・状態連続性・モバイル操作性・`launch_handler`（11 観点） | **未着手** | — |
| M86 | Android PWA 即時閲覧シェル（案 A）・Undo 履歴永続化・App Shortcuts（3 観点） | **未着手** | — |

※ 各マイルストーンの詳細は [project/milestones.md](./project/milestones.md)、Android PWA 切替 UX 改善計画・評価カタログは [project/android-pwa-switching/README.md](./project/android-pwa-switching/README.md)、全体リファクタリング設計は [project/refactoring/README.md](./project/refactoring/README.md)、先送り課題・過渡期 API エイリアス撤去トラッキングは [project/backlog.md](./project/backlog.md) を参照してください。

---

## 次のタスク

### M84: Android PWA Wasm バイナリ＆メモリフットプリント抜本削減・LMK 耐性強化
- [x] **Phase 1**: `ghc_wasm_jsffi` カスタムセクション除去、`cabal.project.wasm` 最適化フラグ検証・適用（`-funfolding-use-threshold=8 -fno-full-laziness`・`shared: False`）、`WorkspaceState` 11 サブレコード分割（`P-BOOT-02`, `P-MEM-01` — 本番 Wasm `19.25→12.69 MiB` / code `-39.9%`）
- [x] **Phase 2**: GHC Wasm RTS チューニング実測ゲート＆導入（`-F1.3 -A512k -I0`、リニアメモリ `-27〜-31%`）、モバイル向け Haskell キャッシュ上限縮小・参照解放、`code-languages.js` 遅延化・CodeMirror 履歴有界化（`P-MEM-02`, `P-MEM-03`, `P-MEM-04` 残り）
- [ ] **Phase 3**: `hidden` / `freeze` 時バックグラウンドメモリ解放（Haskell GC＋JS/DOM キャッシュ破棄）、前後実測＆完了アーカイブ（`P-MEM-05`）（← 次）

※ 完了条件は [AGENTS.md](../AGENTS.md)、手動検証手順は [MANUAL_TESTS.md](./MANUAL_TESTS.md)、実稼働テスト手順は [LIVE_TESTS.md](./LIVE_TESTS.md) を参照。
