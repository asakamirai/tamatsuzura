# PROJECT.md

プロジェクトの**現在地**と**次に行うべきタスク**を記録するドキュメントです。
本ファイルは常に短く簡潔に保ちます (目安 80 行以内)。
完了したタスクの詳細な記録は [project/history/](./project/history/) にマイルストーン単位で切り出します。

作業の進め方および実装完了条件は [AGENTS.md](../AGENTS.md) を参照してください。

---

## 現在地

M0〜M55 完了済み。現在は **M56: クライアント／CSS 巨大ファイルのモジュール分割リファクタリング** から M56〜M57 を順次進行中。

| マイルストーン | 内容 | 状態 | 完了記録 |
| --- | --- | --- | --- |
| M0〜M55 | 基盤・MVP・認証・差分・拡張・PWA・性能・セキュリティ・コンパクト UI・マクロ・パスワード表示切替・品質修正＆印刷対応・執筆統計＆形式変換コピー・ライブアウトライン＆折りたたみ＆不可視文字・執筆表示カスタマイズ＆Zen＆分割ペイン強化・縦書きプレビュー＆縦書き HTML 出力・文書クイックスイッチャー＆拡張コマンドパレット・ピン留め＆フォルダ階層ツリー＆文書複製・JSON バックアップ復元＆フォルダ階層 ZIP 一括出力・保存前差分確認＆インライン差分＆Side-by-Side 比較・ユーザー設定／ショートカット／マクロ／カーソル位置のマルチ端末サーバ同期・フロントエンド事前圧縮＆ハッシュキャッシュバスティング＆Wasm 起動・復旧体験改善（全 56 件） | **完了** | [完了履歴一覧](./project/history/README.md) |
| M56 | クライアント／CSS 巨大ファイルのモジュール分割リファクタリング | 進行中 | - |
| M57 | GitHub Actions CI ワークフロー整備と自動検証パイプライン構築 | 未着手 | - |

※ 詳細な目的・完了条件は [project/milestones.md](./project/milestones.md) を参照してください。

---

## 次のタスク

**M56: クライアント／CSS 巨大ファイルのモジュール分割リファクタリング**

- [x] Phase 1: Web フロントエンド CSS / JS（`styles.css`・`browser-bridge.js`・`editor-entry.js`）の機能別モジュール分割と `esbuild`／テスト探索統合
- [ ] Phase 2: Haskell クライアント `View.hs` / `App.hs` の機能別サブモジュール分割と `tamatsuzura-client.cabal` 更新
- [ ] Phase 3: サーバストレージ（`Server/Storage/Auth.hs`・`Server/Storage.hs`）の責務分離・重複整理と `tamatsuzura-server.cabal` 更新
- [ ] Phase 4: 全単体テスト・Wasm サイズ非退行確認・実稼働 API／Playwright E2E 全件リグレッション検証・ドキュメント同期・完了アーカイブ (`M56.md`)

※ 先送り課題は [project/backlog.md](./project/backlog.md)、完了条件は [AGENTS.md](../AGENTS.md)、手動検証手順は [MANUAL_TESTS.md](./MANUAL_TESTS.md) を参照。
