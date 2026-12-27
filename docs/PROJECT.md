# PROJECT.md

プロジェクトの**現在地**と**次に行うべきタスク**を記録するドキュメントです。
本ファイルは常に短く簡潔に保ちます (目安 80 行以内)。
完了したタスクの詳細な記録は [project/history/](./project/history/) にマイルストーン単位で切り出します。

作業の進め方および実装完了条件は [AGENTS.md](../AGENTS.md) を参照してください。

---

## 現在地

計画済みマイルストーン M0〜M84 が完了済み（M84 で本番 Wasm `19.25→12.71 MiB` [-34.0%, code -39.8%]、GHC Wasm RTS `-F1.3 -A512k -I0` 導入によるリニアメモリ `-27〜-31%`、モバイルキャッシュ上限・遅延言語パーサ・`hidden`/`freeze` 派生キャッシュ解放を完了）。現在 **M85（Android PWA 切替同期・状態連続性・モバイル操作性・`launch_handler`）の Phase 1〜2** を完了し、**Phase 3** に着手します。

| マイルストーン | 内容 | 状態 | 完了記録 |
| --- | --- | --- | --- |
| M0〜M84 | 基盤・MVP・認証・差分・拡張・PWA・性能・セキュリティ・コンパクト UI・マクロ・印刷・執筆統計・ライブアウトライン・縦書き・クイックスイッチャー・ピン留め／フォルダツリー・バックアップ／ZIP・保存前差分／Side-by-Side・マルチ端末同期・配信最適化／CI・FTS5・一括操作／テンプレート・リビジョン／ドラフト／3-way マージ・拡張 v2・モバイル／テーマ／i18n・アカウント／公開共有・セルフホスト／実 CGI・文書ダイレクト起動高速化・全体リファクタリング設計（M74）〜全 6 段階実装（M75〜M80）・Android PWA 切替 UX 洗い出し（M81）・技術評価＆採否確定（M82）・起動即効高速化／SW バイパス／Page Lifecycle／診断基盤（M83）・Wasm バイナリ＆メモリ抜本削減／LMK 耐性強化（M84）（全 85 件） | **完了** | [完了履歴一覧](./project/history/README.md) |
| M85 | Android PWA 切替同期・状態連続性・モバイル操作性・`launch_handler`（11 観点） | **進行中** | — |
| M86 | Android PWA 即時閲覧シェル（案 A）・Undo 履歴永続化・App Shortcuts（3 観点） | **未着手** | — |

※ 各マイルストーンの詳細は [project/milestones.md](./project/milestones.md)、Android PWA 切替 UX 改善計画・評価カタログは [project/android-pwa-switching/README.md](./project/android-pwa-switching/README.md)、全体リファクタリング設計は [project/refactoring/README.md](./project/refactoring/README.md)、先送り課題・過渡期 API エイリアス撤去トラッキングは [project/backlog.md](./project/backlog.md) を参照してください。

---

## 次のタスク

### M85: Android PWA 切替同期・状態連続性・モバイル操作性・`launch_handler`
- [x] **Phase 1**: 離脱保護（`freeze` 10→20→30 フラッシュ・入力要素同期回収・`EditContext` 変換途中退避）、短時間離脱クールダウン＆合算 64 KiB `keepalive`、Doze リトライ／SWR 視覚表示／`ETag` 304 更新検知、Persistent Storage 要求（`P-SYNC-01`, `P-SYNC-02`, `P-SYNC-03`, `P-SYNC-05`）
- [x] **Phase 2**: 選択範囲・先頭表示行・プレビュースクロール復元、検索／置換状態・コード折りたたみ・インスペクタ・一覧フィルタ／スクロール復元、復元カーソル行ハイライト＆「続きを入力」再開導線（`P-STATE-01`, `P-STATE-03`, `P-STATE-04`, `P-STATE-05`）
- [ ] **Phase 3**: `CloseWatcher` 統合＆PWA 遅延履歴深さ 2 補完、分割画面ビューポート再同期・`baselineHeights` 修正、`launch_handler` 接続、検証＆完了アーカイブ（`P-STATE-06`, `P-STATE-07`, `P-PWA-01`）（← 次）

※ 完了条件は [AGENTS.md](../AGENTS.md)、手動検証手順は [MANUAL_TESTS.md](./MANUAL_TESTS.md)、実稼働テスト手順は [LIVE_TESTS.md](./LIVE_TESTS.md) を参照。
