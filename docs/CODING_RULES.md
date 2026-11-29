# CODING_RULES.md (コーディング規約)

本プロジェクトにおける設計・コーディング規約の案内（目次）です。
規約の重複を避けるため、実装時の軽量ガードレールは [src/AGENTS.md](../src/AGENTS.md)、詳細な正本は以下の 2 ドキュメントに分離して管理しています。

---

## 規約ドキュメント一覧

| ドキュメント | 役割・主な内容 | 読むべきタイミング |
| --- | --- | --- |
| **[src/AGENTS.md](../src/AGENTS.md)** | **実装時の軽量ガードレール（自動適用）**<br>・パッケージ依存境界の要点<br>・Haskell 必須チェックポイント（`-Wall -Werror`、レイアウト、`OsPath`、部分関数禁止、Haddock 等） | `src/` 配下を編集・レビューするとき（Antigravity が自動適用） |
| **[docs/coding_rules_project.md](coding_rules_project.md)** | **本プロジェクト固有の規約（正本）**<br>・パッケージ構成と責務境界 (`src/common/`, `src/server/`, `src/client/` 等)<br>・ドメイン層の純粋性と外部フレームワーク依存の禁止<br>・Web API 仕様 (OpenAPI) とモジュール Haddock 文書化<br>・テスト方針と手動検証 ([MANUAL_TESTS.md](MANUAL_TESTS.md))<br>・品質ゲートと実装完了条件 ([AGENTS.md](../AGENTS.md)) | 設計時、新機能・API追加時、モジュール境界の検討時 |
| **[docs/coding_rules_haskell.md](coding_rules_haskell.md)** | **Haskell コーディングルール（正本）**<br>・インデント (4スペース)・縦揃え・先頭カンマ<br>・モジュール構成・明示的 import・推奨言語拡張<br>・型シグネチャ (`where` 内も必須) と型設計 (`newtype` / `OsPath` / 不正状態の排除)<br>・パターンマッチ (`{}` 活用)・純粋性とメモリ効率・エラー処理 (`error` 禁止)<br>・命名規則・コメント・警告ゼロ原則 (`-Wall -Werror`) | Haskell コードを書く・修正する前、コードレビュー時 |
