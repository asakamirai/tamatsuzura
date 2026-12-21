# Android PWA アプリ切替 UX 改善 技術評価カタログ（M82）

本ドキュメントは、[perspectives.md](./perspectives.md)（M81）で洗い出した **全 5 カテゴリ・28 観点（`P-BOOT-01`〜`P-PWA-05`）** について、現行 TamaTsuzura（M80 完了時点）のソースコード・ビルド成果物・実ブラウザ実測データおよび Web／Android Chrome／GHC Wasm 仕様に基づき、**実現可能性・具体的手法・メリット・デメリット・期待効果・リスク** を評価・比較したカタログです。

- **対象マイルストーン**: M82（[milestones.md](../milestones.md)）
- **前提ベースライン**: M80 本番最適化ビルド（`dist/web/`、`scripts/build-client.sh`、`WASM_OPT=1`、`wasm-opt -Oz` + Brotli q11）
- **現在のフェーズ**: **M82 完了（全 28 観点採否確定・実装マイルストーン M83〜M86 起票済み）**。採用 26 観点を M83〜M86 として起票し、保留 2 観点および見送りサブ案を [backlog.md](../backlog.md) へ記録済み。

---

## 1. 実測ベースラインとボトルネック定量分析

推測を排除するため、現行 M80 本番バンドル（`dist/web/`）・未最適化 Wasm オブジェクト群（`dist-newstyle-docker/`）・`esbuild` メタファイル・Playwright Chromium 136（モバイル `390×844`、CPU 1x および Android ミドルレンジ相当の CPU 4x スロットリング）で計測を行いました。

### 1-1. Wasm バイナリおよび JS/CSS バンドル内訳

#### (a) M80 本番 Wasm バイナリ実測（`tamatsuzura-client.07a330c7a616.wasm`）

| 指標 | M64 本番 | M80 本番（現行） | 変化・備考 |
| --- | ---: | ---: | --- |
| Raw サイズ | 13.71 MiB (14,034.2 KiB) | **19.08 MiB** (19,534.2 KiB) | **+5.37 MiB (+39.2%)** |
| Brotli (q11) サイズ | 1.95 MiB (1,992.6 KiB) | **3.04 MiB** (3,108.4 KiB) | **+1.09 MiB (+56.0%)** |
| 定義関数数 | — | **147,571 関数** | 未最適化 165,493 → `wasm-opt -Oz` 後も 89.2% 残存 |
| `code` / `data` / `element` | — | **14.90 MiB** / **3.47 MiB** / **451.0 KiB** | 初期メモリ 60 pages (**3.75 MiB**)・上限なし |
| 残留カスタムセクション | — | `ghc_wasm_jsffi`: **110.0 KiB** | `post-link.mjs` 完了後は実行時不要 |

#### (b) Wasm オブジェクト（`.o` 158 ファイル）のドメイン別サイズ解剖

未最適化 `.o` の Wasm `code`（合計 44.69 MiB / 202,605 関数）とリンク後未 strip Wasm（`code` 39.43 MiB / 165,493 関数）のシンボル解析により、以下の重要な事実が判明しました。

| 順位 | ドメイン | ファイル数 | `.o` code サイズ | 構成比 | `.o` data | 関数数 | 主因・所見 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | --- |
| 1 | **`Client.Update.*`** | 17 | **15.94 MiB** | **35.7%** | 743.7 KiB | 31,417 | `Update.Documents` (3.02 MiB)・`Editor` (2.37 MiB)・`BackupExport` (2.09 MiB)・`OfflineSync` (1.73 MiB)・`Auth` (1.45 MiB)。**107 フィールド単一レコード `WorkspaceState` への毎回コピー更新** が巨大コードを展開 |
| 2 | その他ドメイン群（`State`/`Markdown`/`Extensions`/`OfflineSync`/`ExtensionApi`/`Logic`/`Action`） | 52 | 8.45 MiB | 18.9% | 1,598.2 KiB | 47,747 | `ExtensionApi` 単独 864 KiB / 5,011 関数等 |
| 3 | `Common.*` | 44 | 7.15 MiB | 16.0% | 1,219.5 KiB | 42,611 | 共通 DTO・`Eq`/`ToJSON`/`FromJSON`・検証。未リンク `.o` には `Common.Api.Raw.o`（0.57 MiB / 104.1 KiB data / 3,400 関数）を含むが、リンク時はアーカイブ単位で **0 関数** 除去済み（リンク残存 `6.58 MiB` / `1,115.4 KiB data` / `39,211 関数`） |
| 4 | `Client.View.*` | 17 | 5.48 MiB | 12.3% | 814.6 KiB | 28,774 | `View.Editor` (1.05 MiB)・`View.Settings` (828 KiB)・`View.List` (739 KiB) 等 |
| 5 | `Client.Other`（`Main.o` 含む） | 17 | 4.18 MiB | 9.4% | 816.1 KiB | 25,756 | `EditorBridge` (744 KiB)・`FileTransfer` (530 KiB)・`Api`・`Main` (7.5 KiB / 43 関数) 等 |
| 6 | **`Client.I18n.*`** | 11 | **3.48 MiB** | **7.8%** | **1,219.3 KiB** | 26,300 | 日英全カタログ＋`StaticLabels` 静的埋込。全 `.o` `data` の **19.0%**（リンク時除去の `Common.Api.Raw.o` 除外後は **19.3%** でリンク済み単一ドメイン最大） |
| — | **合計（全 158 ファイル）** | **158** | **44.69 MiB** | **100.0%** | **6,411.4 KiB** | **202,605** | 各行の小数は四捨五入表示（code 合計 44.68 vs 44.69 MiB、構成比和 100.1% は丸め誤差） |

- **重要な否定事実**: GHC 9.12 Wasm（`wasm32-wasi-ghc 9.12.4`, native code generator）はアーカイブ（`.a`）のオブジェクト単位除去が機能しており、`Common.Api.Raw` はリンク後 **0 バイト**、`HasField` も **3 関数 / 366 B** のみです（なお同一モジュール内の未使用関数除去 `-split-sections` / `--gc-sections` の効き目は別途検証対象）。バイナリ肥大化の主因は外部ライブラリではなく **TamaTsuzura 自身の `Client.Update.*`（107 フィールドの巨大レコード `WorkspaceState` 更新）と `Client.I18n.*`・`Common.*`・`Client.View.*` の生成コード量** です。

#### (c) JS / CSS 初期バンドル内訳（`esbuild --metafile` 実測）

- `editor-bridge.*.js`（**730.9 KiB raw / 199.1 KiB br**）:
  - `@codemirror/view` 177.4 KiB (24.3%)、`@codemirror/state` 46.0 KiB、`@lezer/markdown` 35.5 KiB、`@codemirror/language` 30.8 KiB。
  - **重要発見**: `@lezer/javascript`（**76.0 KiB / 10.4%**）+ `@lezer/css`（16.8 KiB）+ `@lezer/html`（14.0 KiB）+ `@codemirror/lang-html`（13.7 KiB）+ `@codemirror/lang-css`（10.7 KiB）＝ **計 131.2 KiB（18.0%）** が、`@codemirror/lang-markdown` の **`markdown()` 関数およびモジュールトップレベルの `htmlNoMatch = html({ matchClosingTags: false })`**（既定の `htmlTagLanguage` 引数および `completeHTMLTags`）経由でインライン HTML 用パーサとして自動バンドルされている（フェンス内コードは独自の `code-languages.js` が処理しているため重複・過剰。なお `markdownLanguage` / `commonmarkLanguage` 自体ではなく `markdown()` 経路が引き込んでいる）。
  - `macro-engine.js`（19.1 KiB）+ `editor/macro-runner.js`（16.5 KiB）＝ **35.6 KiB** も起動時に同期ロードされている。
- `browser-bridge.*.js`（**149.2 KiB raw / 33.6 KiB br**）: `idb-repo.js` 19.6 KiB、`file-transfer.js` 16.7 KiB、`mobile-viewport.js` 14.8 KiB、`offline-store.js` 14.7 KiB 等。
- `styles.*.css`（**minify 後 263.0 KiB raw / 29.0 KiB br**、minify 前 `styles/` 13 ファイル合計 **339.6 KiB**）: minify 前ソース基準で `modals.css` 70.9 KiB・`sidebar.css` 43.4 KiB・`diff.css` 35.9 KiB・`preview.css` 22.3 KiB・`inspector.css` 22.0 KiB・`print.css` 10.1 KiB・`public-share.css` 9.2 KiB の計 7 ファイル（**213.8 KiB**）が **ソース全体の 63.0%** を占めており、文書ダイレクト編集の初回描画には不要なスタイルが大半を占める。

### 1-2. PWA スタンドアロン再起動ウォーターフォール実測（Chromium `390×844`）

キャッシュおよび IndexedDB が温まった状態で PWA ルート `/` から再起動し、`.cm-content` が編集可能になるまでの区間別実測値です（テスト文書サイズはいずれも UTF-8 バイト基準で小規模 **4.5 KiB**・中規模 **228 KiB**・後述の大規模 **1.11 MiB**、本ドキュメント全体で 2 進接頭辞 `KiB`/`MiB` に統一）。

| 起動フェーズ区間 | CPU 1x (228 KiB) | CPU 4x (4.5 KiB) | CPU 4x (228 KiB) | 構成比 (4x/228 KiB) | 実測から判明したボトルネック |
| --- | ---: | ---: | ---: | ---: | --- |
| 0 → `wasmInstStart` | 47.1 ms | 127.0 ms | **162.6 ms** | 10.0% | HTML + `styles.css` (263.0 KiB) + `index.js` + `browser-bridge.js` (149.2 KiB) + `ghc_wasm_jsffi.js` (62.7 KiB) 初期パース |
| `wasmInstStart` → `wasmInstEnd` | 103.9 ms | 475.8 ms | **506.8 ms** | **31.2%** | 19.08 MiB Wasm 取得＋合成 `Response` 経由 `instantiateStreaming`（並列 `editor-bridge.js` パース含む；CPU 1x では `editorBridgeDefined` 180.7 ms が Wasm 151.0 ms より遅く律速） |
| `wasmInstEnd` → `beforeHsStart` | 49.2 ms *(※1)* | 33.0 ms | **34.9 ms** | 2.2% | `wasi.initialize`（単独実測 **8.4 ms @ 1x / 27.7 ms @ 4x**）＋SW 登録開始 |
| `beforeHsStart` → `idbOpenStart` | 41.9 ms | 137.4 ms | **179.1 ms** | 11.0% | `hs_start()` → Miso 初期シェル描画（`misoShellMounted` 139 ms）＋`handleInitialize` 計 12 本 `io`（`Update/Auth.hs` 9 本＋`triggerSessionBootstrap` 2 本＋`triggerSwrBootProbe` 1 本） |
| `idbOpenStart` → `idbOpenDone` | 8.5 ms | 62.7 ms | **51.3 ms** | 3.2% | IndexedDB オープン（Wasm 起動完了後になって初めて開始） |
| **`idbOpenDone` → `cmMountStart`** | **124.3 ms** | **471.5 ms** | **484.7 ms** | **29.9%** | **★最大の隠れボトルネック★** `triggerSwrBootProbe` の IDB 2 段直列読込＋10 ストア開放＋本文含む巨大単一 JSON 往復＋起動時 15+ アクション連続到着による Miso VDOM 多重再計算＋`StaticUiLabels` 176 項目 CAF 初回評価 |
| `cmMountStart` → `cmMountEnd` | 91.0 ms | 142.3 ms | **198.9 ms** | 12.3% | CodeMirror 6 `EditorState.create`（`editor-entry.js` `mount()` L1049–L1055・`syncDocument()` L1345–L1352 で二重生成）＋Markdown Lezer パース＋初回レイアウト |
| **合計（Time-to-Editable）** *(※2)* | **467.3 ms** | **1,455.8 ms** | **1,623.4 ms** | **100.0%** | CPU 4x（Android ミドルレンジ相当）で約 **1.46〜1.62 秒** |

*※1 CPU 1x では `editorBridgeDefined`（180.7 ms）が `wasmInstEnd`（151.0 ms）より 29.7 ms 遅れて完了したため `Promise.all` 待機分を含む。*
*※2 合計行（Time-to-Editable）は `.cm-content` 編集可能到達時点の実測値であり、最終 `cmMountEnd` マークとの微小な計測ギャップおよび四捨五入により、上段 7 区間の単純和とは 1.4〜6.1 ms（例: 4x/228 KiB で区間和 1,618.3 ms vs 合計 1,623.4 ms、構成比和 99.8%）の差異がある。*

#### V8 Wasm コードキャッシュ実測（合成 `Response` vs 直接 `Response`）

| 条件 | 現行（合成 `new Response(trackedStream)`） | 直接 `Response` 渡し | 差分 | CDP `v8.wasm` トレース |
| --- | ---: | ---: | ---: | --- |
| 単独ベンチ（CPU 1x、3 回中央値） | 128.0 ms | **98.4 ms** | **-29.6 ms (-23.1%)** | `cached=0, hit=0` |
| 単独ベンチ（CPU 4x、3 回中央値） | 463.3 ms | **360.3 ms** | **-103.0 ms (-22.2%)** | `cached=0, hit=0` |
| フルアプリ PWA 復帰（CPU 4x） | 472.0 ms | **322.7 ms** | **-149.3 ms (-31.6%)** | `cached=0, hit=0` |

- **実測から判明したメカニズム**:
  1. 合成 `Response` を廃して `WebAssembly.instantiateStreaming(response, imports)` へ直接渡すだけで、**コードキャッシュ未ヒット時でも `ReadableStream` 19 MiB チャンクの JS 往復コスト消滅により CPU 4x で -103〜-149 ms（約 -22〜-32%）が即時短縮** されます。
  2. 短時間起動のみで `v8.wasm.cachedModule` が 0 件だったのは、147,571 関数のうち起動直後に実行される関数比率が V8 の TurboFan 階層化（tier-up）＋キャッシュ書込閾値に未達なためです。長時間執筆でホット関数が TurboFan へ昇格した際には、直接 `Response` 渡しであれば V8 コードキャッシュ（`v8.wasm.moduleCacheHit`）の恩恵も受けられるようになります。

### 1-3. メモリ水位推移の実測（Chromium `390×844` モバイル）

| 操作フェーズ | Wasm リニアメモリ | JS Heap Used | JS Heap Total | DOM Nodes |
| --- | ---: | ---: | ---: | ---: |
| `wasi.initialize` 直前（初期 60 pages） | **3.75 MiB** | — | — | — |
| `wasi.initialize` 直後（GHC RTS 初期化） | **12.19 MiB** | — | — | — |
| 4.5 KiB 文書 1 件ダイレクトオープン | **12.94 MiB** | 16.01 MiB | 23.22 MiB | 508 |
| 228 KiB 文書 1 件 PWA 復帰 | **18.06 MiB** | 14.10 MiB | 31.75 MiB | 540 |
| 1.11 MiB 文書 #1 オープン（編集） | **21.81 MiB** | 20.28 MiB | 50.83 MiB | 448 |
| 1.11 MiB 文書 #2 オープン（編集） | **23.19 MiB** | 18.77 MiB | 52.46 MiB | 448 |
| 4.5 KiB 文書へ復帰（直後） | **23.19 MiB** | 26.44 MiB | 53.59 MiB | 568 |
| **V8 強制 GC 後（4.5 KiB 文書表示中）** | **23.19 MiB（不変）** | **13.11 MiB (-50%)** | **14.94 MiB (-72%)** | 448 |

- **メモリ構造の核心**:
  1. **Wasm リニアメモリは縮小不可**: `wasi.initialize` で 3.75→12.19 MiB（+8.44 MiB）、228 KiB 文書 1 件で 18.06 MiB、1.11 MiB 文書 2 件で 23.19 MiB へ上昇し、4.5 KiB 文書へ戻して GC しても **1 バイトも減らない**。さらにこれとは別に、**14.90 MiB の Wasm `code`（147,571 関数）を展開する V8 Liftoff/TurboFan ネイティブコード領域（推定 25〜45 MiB）** がプロセスの匿名メモリを常時占有する。
  2. **JS ヒープは縮小可能**: 1.11 MiB 文書 2 件後に 53.59 MiB まで膨らんだ JS ヒープは、不要参照解放＋GC で **14.94 MiB（-38.65 MiB / -72%）** まで実際に縮む。よって「Wasm 側はバイナリ縮小とピーク高水位線の抑止」「JS/DOM 側は定常削減＋`hidden`/`freeze` 時の積極解放」という **2 層戦略** が最適解となる。

---

## 2. 評価基準の定義

| 評価軸 | 区分 | 定義 |
| --- | --- | --- |
| **実現可能性** | `可（高）` / `条件付き可` / `制約大` | 現行アーキテクチャ・Web 標準・Android Chrome・GHC 9.12 Wasm の制約下での技術的実現性 |
| **期待効果** | `極大` / `大` / `中` / `小` | Android PWA で他アプリと行き来する執筆者の体感 UX（速度・破棄頻度・連続性）への効き目 |
| **実装規模** | `S` / `M` / `L` / `XL` | `S`: 1 Phase 未満、`M`: 1〜2 Phase、`L`: 独立マイルストーン相当、`XL`: 構造刷新伴う大規模 |
| **推奨判定** | `★最優先推奨` / `◎強く推奨` / `○推奨` / `△選択可` / `×見送り推奨` | 費用対効果・リスク・保守性の総合推奨度（M82 Phase 2 の意思決定用たたき台） |

---

## 3. 全 28 観点 技術評価サマリマトリクス

| ID | 観点名 | 実現可能性 | 期待効果 | 規模 | 推奨判定 | 割当マイルストーン | 採否（確定） |
| --- | --- | --- | --- | --- | --- | --- | --- |
| **P-BOOT-01** | V8 Wasm コードキャッシュ有効化（直接 `Response` 渡し） | 可（高） | 大 | S | **★最優先推奨** | M83 | **採用（M83）** |
| **P-BOOT-02** | Wasm バイナリ軽量化・初期化高速化 | 可（高） *(※Wizer 除く)* | 極大 | L | **★最優先推奨** | M84 | **採用（M84・`wizer` 不採用）** |
| **P-BOOT-03** | 起動クリティカルパス JS/CSS/IDB 並列化・軽量化 | 可（高） | 極大 | M | **★最優先推奨** | M83 | **採用（M83）** |
| **P-BOOT-04** | Service Worker コールド起動オーバーヘッド削減 | 条件付き可 *(※cache ルートは Vary 要検証)* | 中〜大 | S | **◎強く推奨** | M83 | **採用（M83・Vary ゲート付き）** |
| **P-BOOT-05** | Wasm 起動前の即時表示・先行入力（Optimistic Shell） | 条件付き可 | 極大 | M〜L | **△選択可** *(案 A は ◎)* | M86 | **採用（M86・案 A のみ、案 B 保留）** |
| **P-BOOT-06** | 破棄復帰時の視覚連続性とブート演出最適化 | 可（高） | 中 | S | **◎強く推奨** | M83 | **採用（M83）** |
| **P-MEM-01** | Wasm バイナリ・関数数削減（V8 ネイティブコード削減） | 可（高） | 極大 | L | **★最優先推奨** | M84 | **採用（M84）** |
| **P-MEM-02** | GHC RTS ヒープ・GC 戦略チューニング | 条件付き可 | 中〜大 | S〜M | **◎強く推奨** *(実測ゲート)* | M84 | **採用（M84・実測ゲート付き）** |
| **P-MEM-03** | Haskell アプリ状態・インメモリキャッシュ最適化 | 可（高） | 大 | M | **★最優先推奨** | M84 | **採用（M84）** |
| **P-MEM-04** | JS・CodeMirror 6・DOM 側の常駐メモリ削減 | 可（高） | 中〜大 | M | **◎強く推奨** | M83/M84 | **採用（M83/M84）** |
| **P-MEM-05** | バックグラウンド遷移時（`hidden`/`freeze`）のメモリ解放 | 可（高） | 中〜大 | M | **◎強く推奨** | M84 | **採用（M84）** |
| **P-STATE-01** | 選択範囲・相対行位置・プレビュー／縦書きスクロール復元 | 可（高） | 大 | M | **◎強く推奨** | M85 | **採用（M85）** |
| **P-STATE-02** | Undo / Redo 履歴の破棄耐性（セッション永続化） | 条件付き可 | 中〜大 | M | **△選択可** | M86 | **採用（M86・有界＋本文一致ガード）** |
| **P-STATE-03** | エディタ内検索・置換パネル状態・クエリ復元 | 可（高） | 中 | S | **○推奨** | M85 | **採用（M85）** |
| **P-STATE-04** | 折りたたみ・インスペクタ・一覧コンテキスト復元 | 可（高） | 中 | M | **○推奨** | M85 | **採用（M85）** |
| **P-STATE-05** | タッチ端末復帰時の入力再開・カーソル視認性改善 | 条件付き可 | 中 | S | **○推奨** | M85 | **採用（M85）** |
| **P-STATE-06** | Android「戻る」ジェスチャ終了防止・UI 階層連動 | 条件付き可 *(CloseWatcher は高、履歴補完は制約あり)* | 大 | M | **◎強く推奨** | M85 | **採用（M85・実機ゲート付き）** |
| **P-STATE-07** | Android 分割画面・復帰時のビューポート計測整合 | 可（高） | 中〜大 | S | **◎強く推奨** | M85 | **採用（M85）** |
| **P-SYNC-01** | 離脱時（`hidden`/`freeze`/`pagehide`）入力・メタ・IME 保護 | 可（高） | 中〜大 | S | **◎強く推奨** | M85 | **採用（M85）** |
| **P-SYNC-02** | 離脱時 `keepalive` 通信＆短時間復帰 API クールダウン | 可（高） | 中〜大 | S | **★最優先推奨** | M85 | **採用（M85）** |
| **P-SYNC-03** | 復帰時 Doze 揺らぎ・SWR 待機/差し替え・他端末更新検知 | 可（高） | 大 | M | **◎強く推奨** | M85 | **採用（M85）** |
| **P-SYNC-04** | Page Lifecycle API（`freeze`/`resume`/`wasDiscarded`）統合 | 可（高） | 中〜大 *(基盤)* | S | **★最優先推奨** | M83 | **採用（M83）** |
| **P-SYNC-05** | Persistent Storage（`navigator.storage.persist()`）要求 | 可（高） | 中 | S | **◎強く推奨** | M85 | **採用（M85）** |
| **P-PWA-01** | `launch_handler`（`focus-existing`）既存クライアント再利用 | 可（高） | 中〜大 | S | **◎強く推奨** | M85 | **採用（M85）** |
| **P-PWA-02** | 双方向共有連携（Web Share Target 受信＋`navigator.share` 送信） | 条件付き可 | 中〜大 | M | **△選択可** | — | **保留（backlog）** |
| **P-PWA-03** | クリップボード連携・ワンタップ貼付／引用貼付導線 | 条件付き可 | 中 | S | **△選択可** | — | **保留（backlog）** |
| **P-PWA-04** | PWA App Shortcuts（アイコン長押しダイレクト起動） | 可（高） | 小〜中 | S | **○推奨** | M86 | **採用（M86）** |
| **P-PWA-05** | Android 実機向け起動内訳・メモリ水位・破棄回数診断 | 可（高） | 大 *(検証基盤)* | S | **★最優先推奨** | M83 | **採用（M83）** |

---

## 4. 全 28 観点 詳細技術評価

### カテゴリ A: 起動のさらなる高速化

#### P-BOOT-01: V8 Wasm コードキャッシュ有効化（合成 `Response` ラッパ解消）
- **実現可能性**: `可（高）`
- **具体的手法**:
  - `src/client/web/index.js` の `instantiateWasm` を改修し、Service Worker 制御下（キャッシュヒットが見込まれる 2 回目以降の起動、または `response` が高速到達する環境）では `new Response(trackedStream, ...)` による合成ラップをバイパスし、`fetch(url, { credentials: "same-origin" })` の実 `Response` を直接 `WebAssembly.instantiateStreaming(response, imports)` へ渡す。
  - 初回訪問（`!navigator.serviceWorker?.controller`）かつネットワーク配信時のみ進捗表示用 `ReadableStream` ラップを残すか、あるいは全経路で直接渡し＋不定進捗表示へ簡素化する（後者は実装が最もシンプルで初回でも V8 コードキャッシュ生成条件を満たせる）。
- **メリット・期待効果**:
  - **実測で Wasm インスタンス化時間が CPU 4x で 472 ms → 323 ms（-149 ms / -31.6%）短縮**。
  - 長時間執筆で V8 TurboFan コードキャッシュが生成された後は、次回破棄復帰時に `v8.wasm.moduleCacheHit` でさらなる短縮が期待できる。
  - 変更箇所は `index.js` と `boot-recovery.test.mjs` に閉じており低リスク・小規模（`S`）。
- **デメリット・トレードオフ**:
  - 直接渡し経路ではバイト単位の `%` 進捗表示ができなくなる（不定プログレスバー表示となる）。ただし現行でも Brotli/Gzip 圧縮配信時は既に不定進捗フォールバックしているため、実運用上の視覚退行はほぼゼロ。
  - タイムアウト制御は `Promise.race`＋`AbortController` へ組み替える必要がある。
- **依存関係・推奨判定**: 依存なし。**★最優先推奨**（M83 候補）。
- **採否ステータス**: **採用（M83）** — 低リスク・小規模で Wasm インスタンス化 -149 ms（CPU 4x）＋V8 コードキャッシュ有効化の即効効果が高いため採用。

#### P-BOOT-02: Wasm バイナリ軽量化・デッドコード除去・初期化高速化
- **実現可能性**: `可（高）`（バイナリ削減）／ `制約大`（Wizer プリイニシャライズ）
- **具体的手法（4 施策の比較）**:
  1. **`WorkspaceState`（107 フィールド）のドメイン別サブレコード分割（本命）**: `.o` 解剖で全体の **35.7%（15.94 MiB / 31,417 関数）** を占める `Client.Update.*` の膨張要因である巨大レコードコピー更新を解消（例: 8〜10 フィールド単位の 7〜8 サブレコードへ分割）。
  2. **`post-link.mjs` 実行後の `ghc_wasm_jsffi` カスタムセクション除去**: Docker 同梱の `wasm-tools strip -d ghc_wasm_jsffi` または `llvm-objcopy --remove-section=ghc_wasm_jsffi` で無リスクに **-110.0 KiB** 即時削減（`post-link.mjs` 抽出後に適用）。
  3. **GHC Wasm ビルド最適化フラグの実測検証**: `cabal.project.wasm` で `-O2` vs `-O1`、`-funfolding-use-threshold`（インライン閾値の縮小によるコードサイズ抑制）、`-split-sections` / `--gc-sections` による同一モジュール内未使用関数除去の実効性確認（`.a` オブジェクト単位除去とは別軸）、`shared: True` の要否確認（`ghc-wasm-meta` が Template Haskell／動的オブジェクト読込に使用するため影響確認が前提）、`Client.I18n` の英語カタログ外出し／軽量化、`Common` のクライアント未使用関数分離、不要な `deriving (Eq)` の最適化（Miso モデル比較は軽量比較／世代番号比較へ寄せる等）を計測しつつ適用。
  4. **Wizer プリイニシャライズ（非推奨）**: Docker 内に `wizer` は同梱されているが、実測で `wasi.initialize` 所要時間は **8.4 ms（1x）/ 27.7 ms（4x）** に過ぎない。一方、Wizer で初期化後ヒープをスナップショットすると **`data` セクションが最大 +8.44 MiB 膨張** し、バイナリ転送・キャッシュ・起動ロードを逆に悪化させ、JSFFI／ビルドパイプラインも複雑化する。
- **メリット・期待効果**:
  - `WorkspaceState` 分割＋ビルド最適化＋I18n/Eq 整理により、本番 Wasm（19.08 MiB / 147,571 関数）を **25〜45% 削減（11〜14 MiB 台・関数数数万個削減）** できる現実的見込みがあり、**起動速度（`P-BOOT-02`）と V8 ネイティブコードメモリ削減（`P-MEM-01`）の双方に同時に効く最大レバレッジ施策**。
- **デメリット・トレードオフ**:
  - `WorkspaceState` のサブレコード分割はクライアント Haskell 全体（`State` / `Update/*` / `View/*` / `test/*`）へ波及する中〜大規模リファクタリング（`L`）。ただし M79 で既に `DeviceState`/`SessionState` 分離と `-Wall -Werror` 体制が整っているため型安全に段階実施可能。
  - Wizer は費用対効果が負のため採用しない。
- **依存関係・推奨判定**: `P-MEM-01` と表裏一体。Wizer 以外の 1〜3 を **★最優先推奨**（M84 候補）。
- **採否ステータス**: **採用（M84、`wizer` プリイニシャライズは不採用確定）** — 1〜3 は起動速度・メモリ双方の最大レバレッジ施策として採用。`wizer` は実測 27.7 ms 短縮に対し `data` 最大 +8.44 MiB 膨張で費用対効果が負のため不採用。

#### P-BOOT-03: 起動クリティカルパスの JS/CSS/IndexedDB 並列化・軽量化
- **実現可能性**: `可（高）`
- **具体的手法（5 施策の組み合わせ）**:
  1. **Wasm ロードと並列の IndexedDB プリリード（`bridge/boot-idb-prefetch.js`）**: `index.js` の `boot()` 冒頭で API プリフェッチと同時に IndexedDB をオープンし、PWA 復元または `/documents/<id>` の対象文書 1 件について、**単一 read-only トランザクション内でまず `auth_profile` を読んで `ownerId` を確定し、同一 Tx 内のチェイン取得で** `cached_docs` + `cached_doc_bodies` + `drafts` + `pending_saves` + `sync_conflicts` + `doc_cursor_positions` + `doc_view_modes` + `user_ext_prefs`（および `local-*` オフライン新規文書への分岐対応）を先行読込開始。Wasm 起動時には既にメモリ上に結果が揃っており、単回消費（one-shot）で即時返却する（IDB オープン 51〜63 ms＋2 段階 Tx 直列待ちを完全隠蔽）。
  2. **`loadDocumentLocalBootstrap` のスリム化＆生本文エンベロープ分離**: 初回描画に不要な `cached_templates`・`user_local_state`（`recentDocIds`）をアイドル水和へ後回しにし、さらにキャッシュ本文・ドラフト本文を巨大単一 JSON 文字列に埋め込まずメタ JSON＋生本文エンベロープ分離（M79 `RF-CLH-09` と同方式）で `JSON.stringify` / `aeson` パース負荷と Wasm ピークメモリを同時削減。
  3. **起動アクションのバッチ統合**: `handleInitialize` で計 12 本（`Update/Auth.hs` L316–L337 の 9 本＋`triggerSessionBootstrap` 2 本＋`triggerSwrBootProbe` 1 本；うち同期読取系 10 本）の個別 `io` アクションをバラバラに発火して Miso VDOM diff を多重実行する構造を見直し、同期取得できる環境値（TZ オフセット・表示設定・ゲスト表示設定・幅判定・コンパクト判定・ポインタ・Mac・ロケール・PWA 判定・オンライン状態・初期パス）を **1 回の `BootDeviceSnapshot` FFI 呼び出し＋単一アクション** へ集約。
  4. **`editor-bridge.js` の最大 166.8 KiB 削減（-22.8%）**:
     - `@codemirror/lang-markdown` の `markdown()` 関数およびモジュールトップレベル `htmlNoMatch = html({ matchClosingTags: false })` の経路を排し、**`@lezer/markdown` の `parser.configure([GFM, parseCode({ codeParser })])` + `LRLanguage` + `LanguageSupport` で直接 Markdown 言語サポートを構成** する（`base: commonmarkLanguage` を `markdown()` へ渡すだけでは `htmlNoMatch` が tree-shake されないため不可）。これにより **`@lezer/javascript` / `html` / `css`・`@codemirror/lang-html` / `css` 計 131.2 KiB（-18.0%）を丸ごと除去** できる。あわせて `markdown()` が内包する `markdownKeymap`（`Enter`/`Backspace` リスト継続）・`pasteURLAsLink` の挙動を維持し、`esbuild --metafile` で完全除去を検証する。
     - `macro-engine.js` + `editor/macro-runner.js`（**35.6 KiB**）をマクロ操作時オンデマンド動的 `import()` 化（事前作業として `editor/extensions.js` L46 が静的 `import` している共有関数 `countCodePointsFromIter` を極小ユーティリティへ切り出し、`editor-entry.js` L41 の静的 `import` を動的化し、`build-assets.mjs` / `sw.js` へ `zip-reader.js` と同方式の遅延チャンクハッシュ＋プリキャッシュ対応を追加）。
     - `editor-entry.js` の二重 `EditorState.create`（`mount()` L1049–L1055 および `syncDocument()` L1345–L1352 の `probe` + 本体）を `Text.of` ベースの単一構築へ統合。
  5. **CSS クリティカル分割（任意・サブ施策）**: `styles/`（minify 前 339.6 KiB / minify 後 263.0 KiB）のうち初期編集に不要な `modals.css` (70.9 KiB)・`diff.css` (35.9 KiB)・`public-share.css` (9.2 KiB) を遅延またはメディア分離（`print.css` 10.1 KiB は `media="print"` 化、いずれも minify 前ソース基準）。
- **メリット・期待効果**:
  - 実測最大の隠れボトルネックである **`idbOpenDone → cmMountStart`（485 ms）＋`idbOpen`（51 ms）＋`editorBridge`／`cmMount`（199 ms）から合計 350〜550 ms（CPU 4x 基準で全体の 25〜35%）の短縮** が見込める。
  - `P-BOOT-01`（-150 ms）と合わせるだけで、Wasm 本体縮小前でも CPU 4x 起動が **1.62 秒 → 約 0.9〜1.1 秒** へ大幅高速化。
  - `editor-bridge.js` の -167 KiB は JS パース時間と V8 ヒープの双方を同時削減する。
- **デメリット・トレードオフ**:
  - HTML ネストパーサを外すことで、Markdown 内の **すべてのインライン／ブロック HTML タグ**（`<div>`・`<span>`・`<ruby>`・`<!-- comment -->`・`<script>`・`<style>` 等）のシンタックスハイライトが無効化される（ただし TamaTsuzura のルビ・傍点ハイライトは `editor-assist.js` の独自テキスト走査で動くため影響なし。フェンス付きコードブロックも `code-languages.js` で引き続きハイライトされ、HTML タグ自体は通常の Markdown テキストとして問題なく編集・プレビュー可能）。
  - `markdown()` から直接構成へ切り替える際に `markdownKeymap` / `pasteURLAsLink` の回帰テストが必要。また `BootDeviceSnapshot` 統合や IDB プリリードの単体テスト更新（所有者照合・単回消費・401 時破棄の厳守）が必須。
- **依存関係・推奨判定**: 依存なし（`P-BOOT-05` の土台にもなる）。**★最優先推奨**（M83 候補）。
- **採否ステータス**: **採用（M83）** — 最大の隠れボトルネック（IDB 並列化・生本文分離・起動 12 `io` 集約・`editor-bridge.js` -167 KiB・二重 `EditorState.create` 統合）を一掃するため採用。

#### P-BOOT-04: Service Worker コールド起動オーバーヘッド削減と更新適用最適化
- **実現可能性**: `条件付き可`（Chrome 123+ / Android Chrome で Static Routing API 対応・非対応ブラウザは自動フォールバック。ただし `cacheName` ルートは `.htaccess` の `Vary: Accept-Encoding` 下でのオフライン挙動検証が必須）
- **具体的手法**:
  1. **Service Worker Static Routing API（`event.addRoutes`）導入**: `sw.js` の `install` ハンドラ内で `if ('addRoutes' in event)` を検出し、以下の宣言ルールを登録：
     - 同一オリジンの `/api/*`・`/api.cgi/*` → `source: "network"`（SW スレッド起動を完全バイパス。無条件で安全）
     - 12 桁コンテンツハッシュ付き静的アセット（`sw.js` L18 の `HASHED_BASENAME_PATTERN` と揃えた `.js`/`.mjs`/`.css`/`.wasm`）→ **`source: { cacheName: CACHE_NAME }`**（正規プロパティ名は `cacheName`）。なお `addRoutes()` 仕様は正規表現キャプチャグループを含む `URLPattern`（`hasRegExpGroups === true`）を拒否し、また bare `[0-9a-f]{12}` は `URLPattern` 文字列内でリテラル扱いとなるため、拡張子別ワイルドカード（例: `urlPattern: { pathname: "${scopeBase}*.wasm", search: "" }` 等、かつ `CACHE_NAME` には正規ハッシュ資産のみ格納される前提）＋`requestMethod: "GET"` で定義し、SW スレッドを起動せず Cache Storage から直接返却する。
     - ナビゲーション（`/`, `/documents/*`, `/shared/*`）はバージョン整合のため従来の `fetch-event` を維持。
  2. **`sw.js` 内部の毎 fetch 再計算排除**: `CACHE_NAME` の `Promise<Cache>` と `getAllowedShellPathnames(scopeBase)` の `Set` をモジュールスコープでメモ化し、fetch 毎の `caches.open`・`new URL` ループを撤廃。
  3. **待機中 SW の安全適用見直し**: 制御下クライアントが 1 件でも存在する状態では既に旧 `index.html` が配信済みであり、そこで `skipWaiting()` → `activate` が走ると旧キャッシュ削除により新旧アセット混在（M14/M18 修正対象）が再発する。したがって自動 `skipWaiting()` を許容できるのは **未制御含むクライアント 0 件時（`clients.matchAll({ includeUncontrolled: true }).length === 0`）のみ** に限定し、通常は既存の安全なリロード時切替プロトコルを厳守する。
- **メリット・期待効果**:
  - Android LMK で SW プロセスも終了していた際のコールド復帰時、API およびハッシュ付き静的アセット（19.08 MiB Wasm・JS・CSS）が **SW スレッド起動待ち（Android で数十〜200 ms）をバイパス** できる。
  - `sw.js` 側の変更のみで小規模（`S`）、Firefox/Safari では `addRoutes` 未存在により従来の `fetch` ハンドラへ安全フォールバック。
- **デメリット・トレードオフ**:
  - **`Vary: Accept-Encoding` とオフライン起動要件（要件 3-2）との衝突リスク（重要検証ゲート）**: `deploy_assets/templates/htaccess.in` L120–L128 は全 `.wasm`/`.js`/`.css`/`.mjs` へ `Vary: Accept-Encoding` を付与しており、現行 `sw.js` L293 は `cache.match(canonicalAssetUrl, { ignoreVary: true })` で明示的に `Vary` を無視している。しかし現行 Static Routing API の `source: { cacheName }` は `ignoreVary: true` を指定できず、キャッシュミス時は `fetch-event` ではなく **ネットワークへ直接フォールバック** するため、`Vary` 不一致時に **オフライン起動が失敗するリスク** がある。M83 実装時は Apache `.htaccess`（`Vary: Accept-Encoding`＋`.br`/`.gz`）環境でのオフライン起動検証を必須ゲートとし、不一致が起きる場合は `cache.put` 時の `Vary` 正規化可否を検証するか、あるいは `addRoutes` は `/api/*` の `source: "network"`＋`sw.js` メモ化に留めて安全性を最優先する。
  - サブディレクトリ配置（`deploy_assets/setup.sh` の `PUBLIC_URL_PATH` 展開）と `urlPattern` の整合テスト（`sw.test.mjs`・E2E）が必須。
- **依存関係・推奨判定**: 依存なし。**◎強く推奨**（M83 候補、`cacheName` ルートは `Vary` オフライン検証ゲート付き）。
- **採否ステータス**: **採用（M83、`cacheName` ルートは `Vary` オフライン検証ゲート付き）** — `/api/*` バイパス・`sw.js` メモ化・0 クライアント限定適用を実装し、`cacheName` ルートは Apache `Vary: Accept-Encoding` 下でのオフライン起動検証を条件に適用。

#### P-BOOT-05: Wasm 起動完了前の即時表示・先行入力（Optimistic Resume Shell）
- **実現可能性**: `条件付き可`（案 A は `可（高）`、案 B は複雑性高）
- **具体的手法（2 段階案の比較）**:
  - **案 A（即時表示・閲覧可能シェル：Read-only Instant Snapshot）**:
    - `P-BOOT-03` の Wasm 並列 IDB プリリード完了時点（CPU 4x で **t ≈ 150〜250 ms**）で、有効期限内 `CachedAuthProfile` と所有者一致文書が存在すれば（未保存 `storedDraft` / `pendingSave` があれば `cached_doc_bodies` より優先して最新未保存本文を採用）、`#tt-boot-status` の代わりに **実エディタと同一のテーマ・フォント・余白でタイトル＋本文テキスト＋微細な「起動中」インジケータを即座に DOM 描画** し、直前のスクロール位置付近を表示する。Wasm + Miso + CodeMirror 起動完了時に無縫合で本エディタへ差し替える。
  - **案 B（先行入力・貼り付け可能な暫定 `<textarea>`／早期 CodeMirror マウント＋無縫合引継ぎ）**:
    - 案 A に加え、Wasm 完了前（t ≈ 200 ms〜）から軽量 `<textarea>` または先行マウント済み CodeMirror でユーザーが文字入力・貼り付けを開始でき、Wasm 起動完了時に変更内容・カーソル位置・未保存ドラフトを Miso `ActiveEditor` へマージ引き継ぎする。
- **メリット・期待効果**:
  - **体感待ち時間の革命的短縮**: 物理的な Wasm 起動が 1.0 秒前後かかっても、**0.2 秒程度で直前の執筆画面が目に飛び込む** ため、「落ちて再起動した」心理的ストレスが劇的に軽減。他アプリから戻って文章を読み返す用途は即座に完結。
  - 案 B まで行えば「辞書やブラウザからコピーして戻ってすぐ貼り付け」すら Wasm 完了を待たずに実行可能。
- **デメリット・トレードオフ**:
  - **案 A のトレードオフ**: 実装は中規模（`M`）で比較的クリーンだが、M33 セキュリティ境界（期限切れ `CachedAuthProfile` では絶対非表示、401 時即時消去）の厳守と、Miso の `document.body.textContent = ""` 切替瞬間の 1 フレームちらつき防止（`<html>` 側オーバーレイまたは差し替え同期）が必要。また表示直後の 0.5〜0.8 秒間は入力不可（閲覧のみ）。
  - **案 B のトレードオフ**: 実装規模・保守リスクが大（`L`）。Wasm 起動中に発生した編集・IME 変換途中文字・貼り付け・カーソル移動・選択範囲と、Miso 初期マウントおよび SWR 401/サーバ更新再検証との競合調停（レース条件）が極めて複雑になり、データ保護（M18/M33）の検証コストが高い。また `<textarea>` から CodeMirror へ切り替わる瞬間に Android ソフトキーボードや IME 変換が途切れるリスクがある（早期 CodeMirror マウントならキーボード維持しやすいが、今度は `editor-bridge.js` パース完了 350〜500 ms 待ちになる）。
- **依存関係・推奨判定**: `P-BOOT-03`（Wasm 並列 IDB プリリード）に依存。**△選択可**（ただし **案 A（即時閲覧シェル）は費用対効果が高く ◎推奨**、案 B は高複雑性のため M83/M84 による物理起動短縮の実機体感を見てから判断するのが安全；M86 候補）。
- **採否ステータス**: **採用（M86・案 A のみ採用、案 B は保留 → [backlog.md](../backlog.md)）** — 案 A（0.2 秒即時閲覧シェル、未保存ドラフト優先・M33 境界厳守）で体感待ち時間を大幅改善。案 B（先行入力）は高複雑性・IME 途切れリスクのため M83/M84/M86 案 A 完了後の実機体感を見て再検討。

#### P-BOOT-06: 破棄復帰時の視覚的連続性とブート演出の最適化
- **実現可能性**: `可（高）`
- **具体的手法**:
  - `index.html` / `index.js` / `display-dom.js` で、`document.wasDiscarded === true` または PWA スタンドアロンかつ `pwaLastDoc` 記録ありの起動を「レジューム起動」と判定。
  - レジューム起動時は初回用の大げさな「TamaTsuzura を起動しています...」進捗バー表示を 250〜300 ms 遅延表示（それ以内に完了すればプログレスバー自体を見せない）とし、保存済みテーマ背景色＋軽量スケルトン／「再開しています...」の落ち着いた表現へ切替（なお厳格 CSP 下でインラインスクリプト不可のため、`display-dom.js` によるテーマ同期適用は `<script type="module" src="/index.js">` 実行時に行われ、明示的 `dark`/`sepia`/`high-contrast` 選択時は `browser-bridge.js` 評価前の 1 フレームのみ既定配色になり得る制約がある）。
- **メリット・期待効果**:
  - 視覚フラッシュ・レイアウトジャンプが消え、「強制再起動させられた感」が大幅に和らぐ。規模 `S`・低リスク。
- **デメリット・トレードオフ**:
  - ネットワーク遅延や初回起動で本当に時間がかかっている場合に無反応に見えないよう、300 ms 閾値を超えたら確実に進捗インジケータを出す制御が必要。
- **依存関係・推奨判定**: `P-SYNC-04`（`wasDiscarded`）と連携すると精度向上。**◎強く推奨**（M83 候補）。
- **採否ステータス**: **採用（M83）** — M83 の `P-SYNC-04` と連携し、破棄復帰時の視覚フラッシュと遅延プログレス表示を最適化。

---

### カテゴリ B: メモリ使用量の節約

#### P-MEM-01: Wasm バイナリ・関数数削減による V8 ネイティブコード／メタデータメモリ削減
- **実現可能性**: `可（高）`
- **具体的手法**:
  - `P-BOOT-02` と同一の抜本施策群（`WorkspaceState` サブレコード分割、`Client.I18n` 軽量化／非使用ロケール外出し、`Common` / `View` / `Update` のコードサイズ削減、`ghc_wasm_jsffi` セクション除去、GHC 最適化フラグ調整）。
  - 追加検討として、**英語 UI カタログ（`I18n.En`）や低頻度機能（バックアップ／ZIP 計画・マクロ管理等の重いメッセージや変換テーブル）の Wasm 外出し（JS 遅延ロード化）** の効果を計測評価。
- **メリット・期待効果**:
  - **Android LMK 耐性への最大インパクト施策**。14.90 MiB の Wasm コード（147,571 関数）は V8 上で推定 **25〜45 MiB** のネイティブコード＋メタデータ匿名メモリを消費する。Wasm コードを 30〜40% 削減できれば、それだけで **10〜20 MiB 級の常駐 RSS/PSS 削減**（かつ起動時間・初回転送量も同時改善）が期待できる。
- **デメリット・トレードオフ**:
  - リファクタリング規模が `L`。英語 I18n 外出しまで踏み込むと Haskell 型安全メッセージカタログ（M79 `RF-CLH-08`）との設計トレードオフが生じるため、まずは **`WorkspaceState` 分割＋ビルドフラグ＋`ghc_wasm_jsffi` 除去** の型安全性を一切損なわない施策を優先すべき。
- **依存関係・推奨判定**: `P-BOOT-02` と一体実施。**★最優先推奨**（M84 候補）。
- **採否ステータス**: **採用（M84）** — V8 ネイティブコード匿名メモリ削減の本命施策として `P-BOOT-02` と一体実施。

#### P-MEM-02: GHC RTS ヒープ・GC 戦略チューニングによる Wasm リニアメモリ高水位線抑止
- **実現可能性**: `条件付き可`（`-no-hs-main` reactor モードでの RTS オプション注入方式と性能トレードオフの実測検証が必須）
- **具体的手法**:
  - `wasi.initialize` 時の初期メモリ（現行 3.75 → **12.19 MiB**）および 228 KiB〜1.11 MiB 文書処理時の高水位線（18〜23 MiB）を抑える GHC RTS 設定を実測比較：
    - **コンパクト GC（`-c`）**: 既定の 2 倍コピーリング GC を廃止し、旧世代の生存ヒープに対するメモリ倍率を 2× → ~1.1× へ抑止。
    - **ヒープ係数（`-F1.2`〜`-F1.5`）・Nursery（`-A256k`〜`-A512k`）・アイドル GC（`-I0`）**: Wasm 初期確保と一時ピークによる不要な `memory.grow` を抑止。
  - 注意：`tamatsuzura-client` は `-no-hs-main -optl-mexec-model=reactor` ビルドのため GHC 標準の `main` ラッパが生成されず、単純な `-with-rtsopts` が効かない可能性が高い。したがって Docker 実機ビルド＋Playwright で、**(a) `wasi-shim.js`（既に `environ_get` 実装済み）経由の `GHCRTS` 環境変数注入（＋`-rtsopts`）**、**(b) 極小 C スタブによる `ghc_rts_opts` / `hs_init_ghc` 指定**、**(c) `-with-rtsopts`** のいずれが実際に RTS へ反映されるかを最初の検証ゲートで確認する。
- **メリット・期待効果**:
  - 初期確保 12.19 MiB と 1.11 MiB 文書編集時の 23.19 MiB 高水位線を **20〜40%（数〜10 MiB）抑止** できる可能性があり、コード変更量は極小（`S`）。
- **デメリット・トレードオフ**:
  - コンパクト GC（`-c`）や小さい `-A`/`-F` は GC 頻度・CPU 停止時間（GC ポーズ）を増やすため、長文打鍵や Markdown プレビュー描画のレイテンシが悪化する恐れがある。必ず CPU 4x ベンチマークで速度とメモリのスイートスポットを実測選定する必要がある。
- **依存関係・推奨判定**: 実測ゲート付きで **◎強く推奨**（M84 候補）。
- **採否ステータス**: **採用（M84・実測ゲート付き）** — `-no-hs-main` reactor 環境での RTS オプション注入検証と CPU 4x レイテンシ／メモリ高水位線のスイートスポット実測を前提に採用。

#### P-MEM-03: Haskell アプリ状態・インメモリキャッシュ群の常駐フットプリント最適化
- **実現可能性**: `可（高）`
- **具体的手法**:
  - **モバイル狭幅／粗ポインタ環境向けの動的キャッシュ上限導入**:
    - `cachedDocLru`（現行 `maxInMemoryCachedDocs = 8`）：モバイル環境では **2 件**（現在文書＋直前 1 件）へ縮小（IndexedDB に全件あるためオフライン閲覧機能は一切損なわれない）。
    - `EtagCache`（現行 32 件 / 4 MiB / 単体 512 KiB）：モバイル環境では **8 件 / 1 MiB / 単体 256 KiB** へ縮小。
  - **非表示パネル・旧本文スナップショット参照の即時解放**:
    - `ModeEdit` へ戻った際やインスペクタを閉じた際に、`previewCache`（`cachedPreviewSource` / `cachedPreviewBlocks` / `cachedPreviewCodeTokens`）・`outline`（`cachedOutlineSource`）・`writingStats`（`cachedWritingStatsSource`）・`viewCache`（`vcDiffRender` / `vcExportModal` / `vcBackupPlan` / `vcMergePreview` / `vcPalette`）が旧本文スナップショットや巨大 AST をピン留めし続けないよう、文書切替・パネル閉鎖時にクリアする。
    - `storedDrafts`（全件読込時）に他文書の巨大本文を常時保持せず、メタデータ（ID/保存日時）のみ保持して本文は開く際に IDB から読む構成へ整理。
- **メリット・期待効果**:
  - 複数文書や長文プレビュー・差分を行き来した際の Wasm ヒープ生存集合（および GC 時の `memory.grow` 高水位線）を大幅抑制。実装規模 `M`、既存機能・オフライン保護への悪影響ゼロ。
- **デメリット・トレードオフ**:
  - モバイルで 3 件以上の文書を高速往復する場合やプレビュー⇔編集を頻繁に切り替える際、IDB 読込（数 ms）や Markdown 再パース（数十 ms）が都度走る。ただし狭幅モバイルで 8 文書を高速往復する頻度は低く、LMK 破棄回避のメリットが圧倒的に大きい。
- **依存関係・推奨判定**: `P-MEM-05` と相乗効果大。**★最優先推奨**（M84 候補）。
- **採否ステータス**: **採用（M84）** — モバイル向けキャッシュ上限縮小と非表示パネル・旧本文参照の即時解放により Wasm ピーク高水位線を抑止するため採用。

#### P-MEM-04: JS・CodeMirror 6・DOM 側の常駐メモリ削減
- **実現可能性**: `可（高）`
- **具体的手法**:
  - `P-BOOT-03` の `@lezer/markdown` 直接構成化（HTML ネストパーサ群 -131.2 KiB 除去）およびマクロ遅延 `import()`（-35.6 KiB）により、起動時から V8 の JS コード・AST・パーサメモリを削減。
  - CodeMirror 6 の `history({ minDepth })` 上限をモバイル環境で適切に有界化（既定 100 だが巨大ペースト／長文一括置換を多数積むと JS ヒープが膨張するため、履歴サイズ監視または上限調整を検討）。
  - `preservedMountState`（`editor-entry.js` `unmount()` 内 L1164–L1173）が一覧表示やプレビュー単体モード中もアンマウント済み `EditorState` を丸ごと保持し続ける挙動を見直し、別文書へ移った際や長文プレビュー中は破棄（またはバックグラウンド時に破棄）する。
  - `code-languages.js`（13 言語 StreamLanguage）をコードブロックを含む文書でのみ遅延生成・適用する。
- **メリット・期待効果**:
  - 実測で JSHeapTotal は 1.11 MiB 文書時に **53.59 MiB** まで膨らむが、不要参照解放＋GC で **14.94 MiB（-72%）** まで縮小可能であることを確認済み。JS 側の定常メモリ削減は Android LMK の RSS/PSS へ直接効く。
- **デメリット・トレードオフ**:
  - `preservedMountState` をプレビュー切替時に破棄するとプレビュー→編集復帰で Undo 履歴が消えるため、フォアグラウンドでのプレビュー⇔編集往復中は保持し、**一覧復帰時やバックグラウンド時（`P-MEM-05`）のみ解放** する設計が安全。
- **依存関係・推奨判定**: `P-BOOT-03`・`P-MEM-05` と連携。**◎強く推奨**（M83/M84 候補）。
- **採否ステータス**: **採用（M83 で JS バンドル削減分、M84 で常駐メモリ・`preservedMountState`・言語遅延化を実施）** — 実縮小が確認された JS ヒープの定常消費を削るため採用。

#### P-MEM-05: バックグラウンド遷移時（`hidden` / `freeze`）のプロアクティブなメモリ解放
- **実現可能性**: `可（高）`（JS/DOM メモリは実縮小を確認済み；Wasm 側は内部再利用促進のみ）
- **具体的手法**:
  - `visibilitychange: hidden`（短時間切替のチラつきを避けるため 3〜5 秒デバウンス、または `freeze` イベント発火時は即時）をトリガに「バックグラウンド省メモリモード」へ遷移：
    1. **Haskell 側**: 現在編集中文書以外の `cachedDocLru` を退避、`clearApiClientEtagCache`、非表示中の `previewCache`・`outline`・`viewCache`（差分／パレット／エクスポート等）をクリア、`System.Mem.performMajorGC` を実行して不要 `JSVal` 参照（`freeJSVal` 相当の最終化）を早期解放させる。
    2. **JS / DOM 側**: 非表示中の `preservedMountState`（`editor-entry.js` `unmount()` L1164–L1173）を解放（必要なら先に `P-STATE-02` へ退避；これにより `WeakMap` ベースの `docCodePointCache`・`docFoldIndexCache`・`searchMatchCache`（`editor/extensions.js` L103–L105 / `editor-extensions.js` L594–L596）に紐づく旧 `Text` キーも自動的に GC 回収対象となる）、プレビューブロック計測キャッシュ（`layout-scroll.js` 等）をクリア、プレビュー単体モードでなければ非表示プレビュー DOM を空にする。
  - フォアグラウンド復帰（`visible` / `resume`）時は現在のアクティブ文書・エディタ状態がそのまま残っているため瞬時に作業継続可能。
- **メリット・期待効果**:
  - フォアグラウンドの快適さ（キャッシュ効果）を一切犠牲にせず、**他アプリ滞在中の JS ヒープ＋DOM メモリ（実測で最大数十 MiB 変動）を最小化** して Android LMK の終了優先順位を下げられる。
  - Haskell 側の `performMajorGC` は Wasm リニアメモリ自体は縮めないものの、**Wasm が掴んでいる `JSVal` 参照（DOM・文字列・配列）を解放して V8 側メモリの縮小を可能にする** 重要な効果がある。
- **デメリット・トレードオフ**:
  - バックグラウンド遷移直後に実行する処理が重すぎると OS の凍結制限に引っかかるため、ドラフト・カーソルフラッシュ完了後（低優先度）に軽量な参照クリアのみ行う必要がある。
  - `hidden` 後のデバウンスタイマーは Android Chrome のバックグラウンドスロットリングで遅延・停止することがあるため、`hidden` 時の軽量即解放（`EtagCache`・非表示キャッシュ）と `freeze` 時の追加解放の 2 段構えが合理的。
- **依存関係・推奨判定**: `P-SYNC-04`（`freeze` 統合）・`P-MEM-03` と連携。**◎強く推奨**（M84 候補）。
- **採否ステータス**: **採用（M84）** — フォアグラウンド快適性を損なわずバックグラウンド時の JS ヒープ・DOM・`JSVal` 参照を解放するため採用。

---

### カテゴリ C: 状態・編集コンテキストの連続性とモバイル操作性

#### P-STATE-01: 選択範囲・相対行位置およびプレビュー／縦書きスクロール位置の完全復元
- **実現可能性**: `可（高）`
- **具体的手法**:
  - ローカルカーソル記憶（`doc_cursor_positions`、または新規 `doc_ui_state` / `sessionStorage`＋IDB 併用）へ以下を拡張保存（サーバ同期 DTO `DocumentCursorPosition` の後方互換を維持するため追加項目は端末ローカル保存とする）：
    - 選択範囲 `selectionAnchor` と `selectionHead`（`anchor == head` なら通常カーソル）
    - エディタ先頭表示行番号（`topVisibleLine`、既存の `getTopVisibleLineInfo()` を再利用！フォント変更やキーボード有無に強い）＋ピクセル `scrollTop` フォールバック
    - プレビュー単体モード（`.tt-preview-pane`）の `previewScrollTop` および縦書きモードの `previewScrollLeft`（および先頭表示 `[data-source-line]`）
  - `hidden` / `freeze` / `pagehide` 時に同期キャプチャして IDB（または軽量な `sessionStorage` へ同期書込＋IDB 非同期書込）へ保存し、復帰時に復元。
- **メリット・期待効果**:
  - プレビューや縦書きで長文を読み返しながら他アプリと行き来しても **先頭へ戻されなくなる**（執筆・校正時の大きなストレス解消）。範囲選択も維持され、コピー／装飾の続きを即再開できる。
- **デメリット・トレードオフ**:
  - `sessionStorage` はプロセス破棄復帰（`wasDiscarded`）では維持されるが、PWA をユーザーがスワイプ終了した場合は消えるため、IDB `doc_cursor_positions` のローカル拡張フィールドとして保存するのが確実（IDB スキーマは keyPath 不変なので `DB_VERSION` 上げずに後方互換拡張可能）。
- **依存関係・推奨判定**: 依存なし。**◎強く推奨**（M85 候補）。
- **採否ステータス**: **採用（M85）** — 選択範囲・相対行位置・プレビュー／縦書きスクロール復元の体感改善が大きいため採用。

#### P-STATE-02: Undo / Redo 履歴の破棄耐性（セッション内永続化・復元）
- **実現可能性**: `条件付き可`
- **具体的手法**:
  - CodeMirror 6 公式 API の `view.state.toJSON({ history: historyField })` / `EditorState.fromJSON(parsed, { extensions }, { history: historyField })` を利用し、`hidden` / `freeze` / `pagehide` 時（およびアイドル時）に現在文書の Undo/Redo 履歴スナップショットを IndexedDB（専用ストアまたは `drafts` 補助レコード、所有者分離・文書 ID＋本文ハッシュ整合チェック付き）へ退避。
  - 破棄復帰時に本文ハッシュ（または文字列一致）が一致した場合のみ `EditorState.fromJSON` で Undo/Redo 履歴を復元する。
  - メモリ・ストレージ肥大化を防ぐため、直近 N ステップ（または JSON 上限 256〜512 KiB）超過時は退避をスキップ／古い履歴を切り捨て、ログアウト・401 失効・文書削除時に確実に消去する。
- **メリット・期待効果**:
  - 「少し他アプリを見て戻ったら直前の書き換えを Undo できなくなった」という破棄特有の絶望感を解消できる。
- **デメリット・トレードオフ**:
  - `state.toJSON({ history: historyField })` は本文全体＋変更差分リストを含むため、数 MiB の文書で離脱のたびにシリアライズすると離脱時処理が重くなり、IDB 書き込み失敗や `hidden` 時の処理落ちリスクがある（上限バイト数ガードが必須）。
  - サーバ側で他端末更新があった場合や別バージョンと食い違った場合に不整合な履歴を適用しない厳格な本文一致検証が必要。
  - M33 セキュリティ境界（ログアウト／401 時消去・ユーザー分離）への組み込みが必要。
- **依存関係・推奨判定**: 依存なし。**△選択可**（有界サイズ・本文一致ガード前提で M86 候補）。
- **採否ステータス**: **採用（M86・有界サイズ＋本文一致＋M33 境界ガード付き）** — 破棄復帰直後に直前編集を Undo できる安心感を確保するため採用。

#### P-STATE-03: エディタ内検索・置換パネル状態およびクエリの復元
- **実現可能性**: `可（高）`
- **具体的手法**:
  - `SearchPanelState`（パネル開閉・検索語・置換語・大文字小文字区別・正規表現・単語単位）を `(appBasePath, ownerId, docId)` キーで `sessionStorage`（または IDB `user_local_state`）へ軽量保存し、破棄復帰時に復元する（ログアウト・401・別ユーザー時に即時消去）。
- **メリット・期待効果**:
  - 校正・検索中に他アプリと照合して破棄されても、検索パネルと検索条件がそのまま復帰し再入力不要。実装規模 `S`・低リスク。
- **デメリット・トレードオフ**:
  - 検索パネルが開いた状態で復帰すると狭幅画面の編集領域を数行消費するが、破棄直前に開いていた状態の再現であり期待通り（明示的に閉じれば記憶もクリア）。
- **依存関係・推奨判定**: 依存なし。**○推奨**（M85 候補）。
- **採否ステータス**: **採用（M85）** — 校正中の他アプリ往復ストレスを小規模変更で解消できるため採用。

#### P-STATE-04: 折りたたみ・インスペクタタブ・一覧画面コンテキストの復元
- **実現可能性**: `可（高）`
- **具体的手法**:
  - **折りたたみ（`foldedRanges`）**: CodeMirror の `foldedRanges(view.state)` から折りたたまれた行番号範囲の軽量配列 `[[startLine, endLine], ...]` を抽出し、`hidden` / `pagehide` 時にローカル退避。復帰時に `foldEffect.of(...)` で安全に再適用（存在しない行範囲は無視）。
  - **インスペクタタブ（`inspectorTab`）**: 開閉状態とタブ種別（アウトライン／整理／診断）をセッション内ローカル保持して復帰。
  - **一覧画面コンテキスト**: 検索クエリ・フィルタ・タブ（稼働中／ゴミ箱）・一覧スクロール位置を `sessionStorage` へ保持し、一覧表示中に破棄されても直前の絞り込み結果を復元（ログアウト・401 時は全消去）。
- **メリット・期待効果**:
  - 長文執筆時の見出し折りたたみ維持と、文書を探している最中の破棄復帰ストレスを解消。
- **デメリット・トレードオフ**:
  - 一覧画面復元は M73 の「文書ダイレクト起動」と競合しないよう、PWA 最終閲覧文書がクリアされている（一覧滞在中だった）ケースのみ一覧フィルタ復元を適用する優先順位整理が必要。
- **依存関係・推奨判定**: 依存なし。**○推奨**（M85 候補）。
- **採否ステータス**: **採用（M85）** — 見出し折りたたみ・インスペクタ・一覧フィルタの連続性を保つため採用。

#### P-STATE-05: タッチ端末復帰時の入力再開・カーソル視認性・フォーカス体験
- **実現可能性**: `条件付き可`（Android Chrome のセキュリティ制約により、ページ再ロード直後のスクリプト自動 `focus()` でのソフトキーボード自動展開は原則ブロックされる）
- **具体的手法**:
  - OS 制約に逆らって不安定な自動キーボード起動を狙うのではなく、現実的で確実な体験改善を行う：
    1. **復帰直後のカーソル位置視認性強化**: 破棄復帰で文書を開いた際、復元したカーソル行へ 1.5 秒程度の穏やかなハイライトアニメーション（`.tt-cm-resume-highlight`）とスクロール中央寄せ（画面外だった場合）を行い、「どこを書いていたか」を一目で分からせる。
    2. **ワンタップ入力再開導線**: 破棄復帰直前に編集フォーカス中だった場合、モバイル下部ドック（またはエディタ右下）に「続きを入力」フローティング再開チップ（ユーザータップ＝有効なユーザージェスチャで確実に `view.focus()`＋カーソル位置へキーボード展開！）を短時間または初回タップまで表示（あるいはエディタ任意箇所の単発タップでカーソル位置を飛ばさずに再開する配慮）。
- **メリット・期待効果**:
  - 閲覧復帰時の意図しないキーボード暴発を防ぎつつ、「書いていた場所を見失う・タップしたら別の行にカーソルが飛ぶ」ストレスを解消。規模 `S`。
- **デメリット・トレードオフ**:
  - 自動キーボード展開自体は Web プラットフォーム制約により不可（ネイティブアプリとの構造差は残る）。再開チップが邪魔にならないよう 1 タップまたはスクロールで自動消去する配慮が必要。
- **依存関係・推奨判定**: `P-SYNC-04`（`wasDiscarded` 検知）と組み合わせると精度が高い。**○推奨**（M85 候補）。
- **採否ステータス**: **採用（M85）** — 破棄復帰時のカーソル行ハイライトとワンタップ入力再開導線により視認性・再開性を高めるため採用。

#### P-STATE-06: Android「戻る」ジェスチャでの意図しない PWA 終了防止と UI 階層ナビゲーション整合
- **実現可能性**: `条件付き可`（`CloseWatcher` によるモーダル／パネル閉じは `可（高）`、起動時履歴補完は Android Chrome の **History Manipulation Intervention** 制約あり）
- **具体的手法**:
  1. **モーダル／ドロワー／検索パネル／メニューへの `CloseWatcher` 統合（高確実性）**: `ActiveModal`・`ConfirmDialog`・`ActiveMenu`・`inspectorTab`・`searchPanel` が開いた際（常にユーザー操作起点のため user activation 条件を自然に満たす）に `CloseWatcher` を生成し（未対応ブラウザは従来通り Escape のみ）、Android 端スワイプ「戻る」で即座に既存 `EvtEscapePressed` 相当の 6 段優先順位クローズを発火させる。
  2. **PWA 破棄復帰時の「文書 → 一覧」履歴エントリ補完（初回ユーザー操作時の遅延補完）**: PWA スタンドアロンモードで `/` からダイレクト復元（`/documents/<id>`）する際、現在は `HistoryReplace` で履歴深さ 1 のため「戻る」で即 PWA 終了となる。ただし Chromium / Android Chrome の **History Manipulation Intervention** により、**ユーザー操作（transient user activation）なしにスクリプトが追加した `history.pushState` エントリは「スキップ対象」となり「戻る」操作で素通りして PWA が終了** する。そのため起動直後に無条件 `pushState` するのではなく、**復帰後の初回ユーザー操作（タップ・キー入力・スクロール起点操作等の user activation 発生時）に基底 `/`（`replaceState`）＋現在文書 `/documents/<id>`（`pushState`）へ履歴深さ 2 を補完** し、1 度でも操作した後の「戻る」スワイプが自然に「文書一覧へ戻る」となるよう設計する（Android 実機での動作検証を必須ゲートとする）。
- **メリット・期待効果**:
  - **Android 実利用での体感改善が非常に大きい**。「モーダルや検索パネルを閉じたい」「執筆後に一覧へ戻りたい」で端スワイプして PWA を誤終了→再起動→また破棄、という悪循環を大幅に減らせる。
  - M79 で既に 6 段 Escape 優先順位テーブル（`resolveEscapeAction`）と `UiKeyContext` 同期が完成しているため、`CloseWatcher` との接続が極めて綺麗。
- **デメリット・トレードオフ**:
  - **History Manipulation Intervention の限界**: 破棄復帰直後に画面へ一切触れず（user activation ゼロで）いきなり端スワイプ「戻る」をしたケースは、ブラウザの濫用防止仕様によりスクリプト介入できない（この限界は仕様上不可避として受容する）。
  - 履歴深さ 2 化は **PWA スタンドアロンモードの `/` 復元時限定** とし、通常ブラウザのディープリンク直開き（ブラウザの「戻る」で元ページへ戻りたいケース）には一切適用しない厳格な分離が必要。
  - `CloseWatcher` はユーザージェスチャなし生成のグループ化制限があるため、モーダル・メニュー開閉（ユーザー操作起点）に合わせてライフサイクルを厳密管理する。
- **依存関係・推奨判定**: 依存なし。**◎強く推奨**（M85 候補、履歴補完は Android 実機検証ゲート付き）。
- **採否ステータス**: **採用（M85、履歴補完は Android 実機検証ゲート付き）** — `CloseWatcher` による UI 階層クローズと初回操作後履歴補完で意図しない PWA 終了ループを抑制するため採用。

#### P-STATE-07: Android マルチウィンドウ（分割画面／折りたたみ）切替・復帰時のビューポート計測整合
- **実現可能性**: `可（高）`
- **具体的手法**:
  - `src/client/web/bridge/mobile-viewport.js` の改善：
    1. `lifecycle.onVisible` および `lifecycle.onPageShow` で `scheduleViewportSync()` を発火させ、横画面他アプリやバックグラウンドからの復帰直後に `--tt-viewport-height`・`data-keyboard-open` を必ず再同期。
    2. 分割画面／マルチウィンドウ判定の精緻化：現行コード（`mobile-viewport.js` L279）は `if (isNarrow && editableFocused)` でガードされているため非フォーカス時の誤判定は起きないが、**入力フォーカス中（`editableFocused === true`）に分割画面へ移行・縮小した場合** に L272 の `!editableFocused` ガードで `baselineHeights` が古い全画面高さを保持し続け、`recordedBaseline - height >= 120` 等の判定でソフトキーボード非表示でも `data-keyboard-open="true"` を誤判定するバグがある。`window.innerHeight` 自体の縮小（分割画面／ウィンドウリサイズ）とフォーカス中の `visualViewport.height` 低下（ソフトキーボード出現）を分離して `baselineHeights` を適切に再補正する。
    3. 分割画面の極小縦幅（例：`height < 360px`）でも編集領域が 0px にならない最小高さ・省スペース CSS 調整。
- **メリット・期待効果**:
  - Android ユーザーが「破棄を避けるために分割画面でブラウザと TamaTsuzura を並べて執筆する」ワークフローが破綻なく快適になる。規模 `S`・低リスク。
- **デメリット・トレードオフ**:
  - iOS Safari の `visualViewport` 挙動（`BROWSER_COMPATIBILITY.md` §2-1）を壊さないよう、既存の iOS 回避策・ユニットテスト（`browser-bridge.test.mjs`）・WebKit E2E での無回帰確認が必要。
- **依存関係・推奨判定**: 依存なし。**◎強く推奨**（M85 候補）。
- **採否ステータス**: **採用（M85）** — Android 分割画面・復帰時のビューポート／キーボード誤判定を解消するため採用。

---

### カテゴリ D: アプリ切替前後のデータ保護・通信整合・復帰ノイズ低減

#### P-SYNC-01: 離脱時（`hidden` / `freeze` / `pagehide`）の入力・メタデータ・IME 保護の隙間解消
- **実現可能性**: `可（高）`
- **具体的手法**:
  - `lifecycle.js` の `freeze` イベントにも優先度 10→20→30 のフラッシュ連鎖を接続。
  - タイトル・フォルダ・タグ入力欄（`<input>`）にフォーカスがある状態で離脱した際、JS 側で DOM の最新 `input.value` と `activeDraftContext` の差分を同期回収するフォールバック（M18 の本文 180ms 同期回収のメタデータ版）を追加。
  - Android Gboard の `EditContext` 変換途中に `hidden`/`freeze` が来た場合でも `view.state.doc.toString()`（未確定文字列含む最新バッファ）が確実に `pendingRecords` へ取り込まれて IDB 書き込み開始されることを検証・テスト化。
- **メリット・期待効果**:
  - 素早いアプリ切替＋即 LMK 破棄でも 1 文字・1 メタデータ変更たりとも失わない安心感を完全化。規模 `S`。
- **デメリット・トレードオフ**:
  - `EditContext` 変換途中の未確定ひらがながそのままドラフトに退避されるケースがあるが、入力消失より安全側であり復元時にユーザーが編集継続できるため妥当。
- **依存関係・推奨判定**: `P-SYNC-04` と一体実施が自然。**◎強く推奨**（M85 候補）。
- **採否ステータス**: **採用（M85）** — `freeze` 連鎖フラッシュ・メタ入力同期回収・`EditContext` 変換途中保護により離脱時データ保全を完全化するため採用。

#### P-SYNC-02: 離脱時 `keepalive` 通信と短時間非破棄復帰時の過剰 API クールダウン
- **実現可能性**: `可（高）`
- **具体的手法**:
  - **短時間復帰クールダウン**: `handleTabBecameVisible`（`Update/Auth.hs`）へ最終認証チェック時刻（または `hidden` 滞在時間）の閾値（例：非表示滞在 30〜60 秒未満かつ最終確認から 60 秒未満なら `GET /api/me`・設定同期をスキップ）を導入。
  - **離脱時 `keepalive: true` 通信**: `handleTabBecameHidden`（`Update/Auth.hs` L2255：`prefsDirty` 未変更時は既存実装でスキップ済み）および `flushDirtyCursorsToServer`（`Update/PrefsSync.hs` L675：`dirtyCursorDocIds` 空時は既存実装でスキップ済み）で変更あり時のみ発火する `PUT /api/me/cursors`・`PUT /api/me/preferences` へ、`keepalive: true` オプションを渡せる経路を `Ffi.fetchRaw` へ追加し、バックグラウンド遷移直後のブラウザによるリクエスト打ち切りを防止。
- **メリット・期待効果**:
  - 辞書や通知を 2 秒見て戻っただけの切替で毎回 CGI プロセスが起動する無駄（通信・バッテリー・サーバ負荷・UI 状態チラつき）をゼロに削減。離脱時のカーソル同期成功率も向上。規模 `S`・極めて低リスク。
- **デメリット・トレードオフ**:
  - クールダウン窓（例: 60 秒）内に別端末で強制ログアウト・全セッション失効した場合は、次の保存または 60 秒後復帰で 401 検知となる（通常の保存・API 呼び出し時は即座に 401 検知＆多層防御リセットされるためセキュリティ影響は極小）。
  - **WHATWG Fetch の累積 64 KiB 制約**: `keepalive: true` の 64 KiB 上限は単一リクエストではなく **同時 in-flight 全 keepalive リクエストの合算（`inflightKeepaliveBytes`）** であり、`UserPreferencesPayload` 上限は **256 KiB**（`Common/Preferences/Validation.hs` L92）に達し得る。そのため `cursors`＋`preferences` 同時送信時は軽量な `PUT /api/me/cursors` を優先して合算バイト予算（64 KiB 未満）を管理し、超過するペイロードは自動的に通常 `fetch` へフォールバックさせる必要がある。
- **依存関係・推奨判定**: 依存なし。**★最優先推奨**（M85 候補）。
- **採否ステータス**: **採用（M85）** — 短時間往復時の無駄な CGI 起動削減と合算 64 KiB 予算管理付き `keepalive` 同期のため採用。

#### P-SYNC-03: 復帰時の通信揺らぎ・SWR 予約待機／差し替え UX・他端末更新検知・通知ノイズ最適化
- **実現可能性**: `可（高）`
- **具体的手法**:
  1. **Doze / 復帰直後の通信一瞬断に対する 1 回短時間リトライ**: 復帰直後（`visible` / `resume` / SWR 起動時）の `GET /api/me` がネットワークエラーだった場合、即座にオフライン降格＋スティッキー通知（`noticeOfflineAuthRestored`）を出さず、Android のネットワーク再確立を待つ短い猶予（例: 800ms〜1.2s 後に 1 回だけ再試行、`navigator.onLine === true` 時限定）を挟むことで、「オフラインになりました → 1 秒後にオンライン復帰しました」のノイズ往復を根絶。
  2. **SWR 確認中（`ModeSwrPending`）の視覚フィードバック改善と設定オプション化（[backlog.md](../backlog.md) 連動）**:
     - `swrPendingSave = True` 時は保存ボタンに「確認後に保存…」等の明示状態を表示し、ツールバー無効化も「確認中」と理解できる穏やかな表示にする。
     - 既存の `swrCacheFirstEnabled` 疎結合構造を活かし、将来的にユーザー設定または動作方針として「オンライン時は確認後に表示」を選べる余地（またはクリーン更新時の控えめな更新通知）を整理。
  3. **非破棄復帰時（クールダウン経過後）の現在文書軽量更新検知**: `handleVisibilityAuthChecked` 成功後、現在文書がクリーンかつオンラインであれば `refreshSelectedDocumentIfClean`（既に M77 で弱 `ETag` + `If-None-Match` → `304 Not Modified` 対応済み！）を発火し、PC 等での他端末編集を自動反映（未変更なら 304 で極小負荷）。
- **メリット・期待効果**:
  - Android 復帰直後の誤オフライン通知フラッシュが消え、PC⇔Android 併用時の「スマホを開いたら古い版のまま上書き競合した」事故も大幅減。
- **デメリット・トレードオフ**:
  - オンライン復帰時のリトライ猶予（~1 秒）は、本当に Lie-Fi（Wi-Fi 接続中だが実通信不可）な場合にオフライン確定が 1 秒遅れる（ただし SWR によりキャッシュ文書の編集自体は即座に継続できるため実害は小さい）。
  - `refreshSelectedDocumentIfClean` を復帰時に呼ぶと CGI リクエストが 1 本増えるため、`P-SYNC-02` のクールダウン（例: 60 秒以上離脱後のみ）とセットで発動させることが必須。
- **依存関係・推奨判定**: `P-SYNC-02` と一体設計。**◎強く推奨**（M85 候補）。
- **採否ステータス**: **採用（M85）** — Doze 揺らぎリトライ・SWR 確認中表示改善・クールダウン後 ETag 304 更新検知により復帰ノイズと上書き競合を減らすため採用。

#### P-SYNC-04: Page Lifecycle API（`freeze` / `resume` / `document.wasDiscarded`）の正式統合
- **実現可能性**: `可（高）`（Android Chrome / Chromium 標準実装済み、Firefox/Safari ではイベント未発火・`wasDiscarded` 未定義として安全にノーオペレーション）
- **具体的手法**:
  - `src/client/web/bridge/lifecycle.js` の `LIFECYCLE_EVENTS` へ `"freeze"`・`"resume"` を追加し、`document.addEventListener("freeze", ...)` / `"resume"` を優先度付き調停へ統合。
  - `wasDiscarded()` ヘルパ（`Boolean(document.wasDiscarded)`）を `bridge/browser-env.js` と `Ffi` / `OfflineSync` へ公開。
- **メリット・期待効果**:
  - `P-BOOT-06`（破棄復帰演出）、`P-MEM-05`（凍結前メモリ解放）、`P-SYNC-01`（凍結前最終フラッシュ）、`P-STATE-05`（破棄復帰カーソル強調）、`P-PWA-05`（破棄回数計測）の共通基盤となる。規模 `S`・極めて低リスク。
- **デメリット・トレードオフ**:
  - 特筆すべきデメリットなし（非対応ブラウザでの安全フォールバックを単体テストで担保するのみ）。
- **依存関係・推奨判定**: `P-BOOT-06`・`P-PWA-05`・`P-MEM-05`・`P-SYNC-01`・`P-STATE-05` の共通基盤。依存順序を整合させるため **★最優先推奨**（M83 基盤として先行導入）。
- **採否ステータス**: **採用（M83）** — 後続 M84/M85 の共通ライフサイクル基盤として M83 へ先行導入。

#### P-SYNC-05: 端末ストレージ圧迫時のキャッシュ／ドラフト揮発防止（Persistent Storage）
- **実現可能性**: `可（高）`（Android Chrome インストール済み PWA では高確率で自動許可、プロンプト不要）
- **具体的手法**:
  - 認証済みワークスペース起動後のアイドル時（または初回ログイン後）に、`navigator.storage?.persisted()` を確認し、未永続なら `navigator.storage.persist()` を 1 回だけ静かに呼び出す。結果を「アプリ情報」タブの診断欄に表示する。
- **メリット・期待効果**:
  - 端末の空き容量逼迫時に 19 MiB Wasm キャッシュや IndexedDB（未保存ドラフト・キャッシュ文書）が OS に自動削除されて次回復帰が激重・オフライン不能になるリスクを軽減。規模 `S`（数十行）・ゼロリスク。
- **デメリット・トレードオフ**:
  - ブラウザのヒューリスティック次第で `false` が返る場合がある（特に非インストールの通常ブラウザや Safari）ため、成功を前提にせずベストエフォート保護＋診断表示にとどめる。
- **依存関係・推奨判定**: `P-PWA-05`（診断表示）と好相性。**◎強く推奨**（M85 候補）。
- **採否ステータス**: **採用（M85）** — 低コスト・ゼロリスクでストレージ逼迫時のキャッシュ／ドラフト揮発リスクを抑えるため採用。

---

### カテゴリ E: Android PWA / OS 連携と実機観測性

#### P-PWA-01: `launch_handler`（`focus-existing`）による既存クライアント再利用
- **実現可能性**: `可（高）`（Chrome / Android WebAPK 標準対応、非対応ブラウザは無視）
- **具体的手法**:
  - `src/client/web/manifest.webmanifest` へ `"launch_handler": { "client_mode": ["focus-existing", "auto"] }` を追加。
  - `browser-bridge.js` / `Routing.hs` で `window.launchQueue.setConsumer(...)` を登録し、生存中クライアントへ外部リンクやショートカット経由の `targetURL` が届いた際にフルリロードせず SPA ルーティング（未保存確認保護付き）へ流す。
- **メリット・期待効果**:
  - 生存中の PWA へホーム画面アイコン・URL インテントから戻った際の不要な再ナビゲーション・状態リセットを確実に防止。規模 `S`。
- **デメリット・トレードオフ**:
  - サブディレクトリ配置時（`setup.sh`）の `targetURL` パス正規化と、未保存変更がある状態で別文書 URL が飛んできた際の既存 `PendingNavigation` 確認ダイアログ連携を丁寧にテストする必要がある。
- **依存関係・推奨判定**: `P-PWA-02` / `P-PWA-04` の前提にもなる。**◎強く推奨**（M85 候補）。
- **採否ステータス**: **採用（M85）** — 生存中クライアント再利用と `launchQueue` SPA ルーティングにより不要な再起動・リセットを防ぐため採用。

#### P-PWA-02: 他アプリとの双方向共有連携（Web Share Target 受信＋Web Share 送信）
- **実現可能性**: `条件付き可`（送信 `navigator.share` は `可（高）`、受信 `share_target` はサブディレクトリ配置＋認証状態＋未保存保護の設計注意が必要）
- **具体的手法**:
  - **送信側（Web Share API）**: モバイルのツールバー／エクスポートモーダルへ「他アプリへ共有」アクションを追加し、`navigator.share({ title, text })` で執筆テキストを他アプリへ直接送出（未対応環境では非表示）。
  - **受信側（Web Share Target API）**: `manifest.webmanifest` へ `share_target`（`method: "GET"`, `action: "./"`, `params: { title, text, url }`）を定義（`GET` なら `sw.js` や Apache CGI 側の特別な POST 処理が不要かつサブディレクトリ配置 `./` でそのまま動作！）。起動時／`launchQueue` でクエリ `?share_title=...&share_text=...&share_url=...` を検知したら即座に URL クエリを `replaceState` で掃除しつつ、新規文書作成ドラフトまたは「現在の文書末尾へ追記／新規文書として作成」選択モーダルへ渡す。
- **メリット・期待効果**:
  - ブラウザ・SNS・チャット等からの引用収集で「コピー→アプリ切替→（破棄再起動）→貼り付け」の往復自体を削減し、切替 UX を本質的に改善。
- **デメリット・トレードオフ**:
  - **`GET` 方式のセキュリティ／URL 長リスク**: Service Worker 未起動時やキャッシュミス時は共有テキスト本文が URL クエリとして共有ホスティングの **Apache アクセスログへ平文記録されるプライバシーリスク** があり、さらに Apache の既定 `LimitRequestLine`（約 8 KiB）超過で **HTTP 414 URI Too Long** となる。これを回避するには (a) `GET` 方式では短文・URL 向けと割り切り SW 側で確実に横取り＆サーバ無到達とする運用にするか、(b) `method: "POST"`＋SW `fetch` 横取り→IDB／一時キャッシュ経由リダイレクト（`303 See Other`）方式へ切り替える必要がある（後者は SW 実装がやや複雑化する）。また未ログイン時共有の保留扱いや、共有クエリの XSS・履歴残留対策（即時 `replaceState` 除去）も必須。
  - 既存の Android インストール済み WebAPK は `manifest.webmanifest` 更新後の WebAPK 再ミント（Chrome による自動更新、数日かかる場合あり）または再インストールまで共有シートへ反映されない。
- **依存関係・推奨判定**: `P-PWA-01`（`focus-existing`）と連携すると生存中 PWA へのシームレス追記が可能。**△選択可**（M86 候補）。
- **採否ステータス**: **保留（[backlog.md](../backlog.md) へ記録）** — `GET` 方式のアクセスログ漏洩・HTTP 414 リスクと `POST`+SW 横取り方式の複雑性を踏まえ、まずは中核の起動・省メモリ・状態連続性（M83〜M86）を優先し、他アプリからの共有受信ニーズが高まった段階で再検討する。

#### P-PWA-03: 他アプリ往復時のクリップボード連携・ワンタップ貼付／引用貼付導線
- **実現可能性**: `条件付き可`（Android Chrome の `navigator.clipboard.readText()` は初回にブラウザ権限プロンプトが表示され、ユーザージェスチャ起点が必須）
- **具体的手法**:
  - モバイル Markdown 入力補助バー（またはエディタ下部ドック）へ「貼付」ボタン（および長押し／メニューで「引用貼付 `> ...`」）を追加し、ユーザータップ時に `navigator.clipboard.readText()` を呼び出して現在のカーソル位置へ既存のスマートペースト（URL リンク化・TSV テーブル化含む）を通して挿入。権限拒否・非対応環境では控えめな案内トーストを表示。
- **メリット・期待効果**:
  - 他アプリからコピーして戻った直後、狭いスマホ画面で長押し→コンテキストメニュー「貼り付け」を狙う煩雑さとカーソル飛びミスを解消。規模 `S`。
- **デメリット・トレードオフ**:
  - ブラウザの「クリップボードの読み取りを許可しますか？」権限ダイアログが初回表示される（ユーザーによってはプライバシー面で拒否する可能性あり）。また一部環境（Firefox 等）では `readText()` が制限されるため、機能検出によるプログレッシブ対応が必須。
- **依存関係・推奨判定**: 依存なし。**△選択可**（M86 候補）。
- **採否ステータス**: **保留（[backlog.md](../backlog.md) へ記録）** — 初回クリップボード読み取り権限プロンプトの体験影響やブラウザ差異を踏まえ、今回は見送りとし、M83〜M86 完了後の実利用で要望が強まった段階で再検討する。

#### P-PWA-04: PWA App Shortcuts によるアイコン長押しからのダイレクト起動
- **実現可能性**: `可（高）`（Android Chrome WebAPK 標準対応）
- **具体的手法**:
  - `manifest.webmanifest` へ `shortcuts`（例: 「新規文書を作成」`./?action=new`、「文書一覧を開く」`./?action=list`）を追加し、起動時・`launchQueue` でアクションクエリを処理（直前文書再開は通常アイコンタップの M73 挙動が担うため重複不要）。
- **メリット・期待効果**:
  - 破棄後に「直前文書ではなくすぐ新しいメモを書きたい」時に、直前文書ロードを経由せずダイレクトに新規作成へ入れる。規模 `S`。
- **デメリット・トレードオフ**:
  - 未認証時・オフライン時・未保存ドラフト存在時の遷移保護（確認モーダル）と、`replaceState` によるクエリ即時除去の整備が必要。既存 WebAPK への反映には再ミント／再インストールが必要。
- **依存関係・推奨判定**: `P-PWA-01` と相性良。**○推奨**（M86 候補）。
- **採否ステータス**: **採用（M86）** — 低リスク・小規模でアイコン長押しからの新規作成／一覧ダイレクト起動を実現できるため採用。

#### P-PWA-05: Android 実機での起動内訳・メモリ水位・破棄復帰の診断可視化
- **実現可能性**: `可（高）`
- **具体的手法**:
  - `index.js` および各ブリッジで軽量な `performance.now()` タイムスタンプ（Wasm 取得／インスタンス化、`editor-bridge`、`wasi.initialize`、`hs_start`、IDB 読込、SWR 描画、編集可能到達）と `instance.exports.memory.buffer.byteLength`（現在 Wasm リニアメモリ・全ブラウザ確実取得）、`performance.memory`（Chromium 固有の非標準／非推奨 API のため補助参考値として利用可時のみ取得）、`document.wasDiscarded`（およびセッション内破棄復帰回数カウンタ）、`navigator.storage.persisted()` 状態を `diagnostics` ブリッジで収集（なお標準の `performance.measureUserAgentSpecificMemory()` は `COOP`＋`COEP` によるクロスオリジン分離を要求するのに対し現行サーバ／`.htaccess` は `COOP`＋`CORP` のみで `COEP` 未設定のため採用しない）。
  - 設定モーダルの **「アプリ情報」** タブへ折りたたみ可能な「パフォーマンス・メモリ診断」セクションを追加し、実機 Android 上で数値確認・クリップボードコピーできるようにする。
- **メリット・期待効果**:
  - **Android 実機での前後比較・LMK 発生時の水位把握に不可欠な観測基盤**。M83/M84/M85 の各最適化が自分の Android 端末で実際に何 ms・何 MiB 改善したかを実測検証できる。規模 `S`・オーバーヘッドほぼゼロ（数回の `performance.now()` のみ）。
- **デメリット・トレードオフ**:
  - 計測ロジックが本番起動を 1ms でも遅らせないよう、軽量マーク配列のみ記録し整形は「アプリ情報」タブを開いた時だけ遅延実行する。
- **依存関係・推奨判定**: 他の高速化・省メモリマイルストーンより先（または同時最初期）に入れると前後比較が正確になる。**★最優先推奨**（M83 候補）。
- **採否ステータス**: **採用（M83）** — Android 実機での前後計測・LMK 破棄監視の不可欠な検証基盤として M83 へ先行導入。

---

## 5. 確定採用セットと実装マイルストーン構成（M83〜M86）

M82 Phase 2 におけるユーザーとの合意に基づき、全 28 観点のうち **26 観点を採用して実装マイルストーン M83〜M86 として起票** し（[milestones.md](../milestones.md)）、**2 観点（`P-PWA-02`, `P-PWA-03`）および `P-BOOT-05` 案 B を [backlog.md](../backlog.md) へ保留**、`P-BOOT-02` 内の `wizer` プリイニシャライズを **不採用確定** としました。

```mermaid
flowchart LR
    M83["M83: 起動即効高速化・SW バイパス<br/>& Page Lifecycle / 実機診断基盤<br/>(P-BOOT-01/03/04/06, P-SYNC-04, P-PWA-05, P-MEM-04一部)"]
    M84["M84: Wasm バイナリ & メモリ<br/>フットプリント抜本削減<br/>(P-BOOT-02[wizer除], P-MEM-01..05)"]
    M85["M85: 切替同期・状態連続性<br/>& Android 操作性・launch_handler<br/>(P-SYNC-01..03/05, P-STATE-01/03..07, P-PWA-01)"]
    M86["M86: 即時閲覧シェル (案 A)・<br/>Undo 履歴永続化・App Shortcuts<br/>(P-BOOT-05[案A], P-STATE-02, P-PWA-04)"]

    M83 --> M84
    M83 --> M85
    M84 --> M86
    M85 --> M86
```

### 確定マイルストーン構成（計 26 観点採用）

| マイルストーン | 包含観点（確定） | 規模 | 狙いと期待される改善効果 |
| --- | --- | --- | --- |
| **M83: 起動即効高速化・SW バイパス・Lifecycle／実機診断基盤** | `P-BOOT-01`, `P-BOOT-03`, `P-BOOT-04`, `P-BOOT-06`, `P-SYNC-04`, `P-PWA-05`（＋`P-MEM-04` の JS バンドル削減分） | **M** | 低リスク・高即効性の起動ボトルネックと共通ライフサイクル基盤（`freeze`/`resume`/`wasDiscarded`）を先行整備。直接 `Response` 渡し（-150 ms）、並列 IDB プリリード＋生本文分離＋起動アクション集約（-350〜550 ms）、`editor-bridge.js` -167 KiB、SW Static Routing API（`Vary` オフライン検証ゲート付き）、実機診断画面により、**Wasm 本体変更前に CPU 4x 起動を ~1.6 秒 → ~0.9〜1.1 秒へ短縮** し、M84/M85 の前提基盤と前後計測基盤を確立 |
| **M84: Wasm バイナリ＆メモリ抜本削減（LMK 耐性強化）** | `P-BOOT-02`（`wizer` 不採用）, `P-MEM-01`, `P-MEM-02`, `P-MEM-03`, `P-MEM-04`（残り）, `P-MEM-05` | **L** | `WorkspaceState`（107 フィールド）サブレコード分割・ビルド最適化・`ghc_wasm_jsffi` 除去で **本番 Wasm 19.08 MiB → 11〜14 MiB 台（V8 ネイティブコード含め 10〜20 MiB 級削減）** を狙い、GHC RTS チューニング（実測ゲート付き）・モバイルキャッシュ上限縮小・`hidden`/`freeze` 時 JS/DOM 解放で **LMK 破棄頻度の大幅低減とさらなる起動高速化（~0.6〜0.8 秒目標）** を両立 |
| **M85: 切替同期・状態連続性・Android 操作性・`launch_handler`** | `P-SYNC-01`, `P-SYNC-02`, `P-SYNC-03`, `P-SYNC-05`, `P-STATE-01`, `P-STATE-03`, `P-STATE-04`, `P-STATE-05`, `P-STATE-06`, `P-STATE-07`, `P-PWA-01` | **M〜L** | 離脱保護・短時間復帰 API クールダウン＆`keepalive`（合算 64 KiB 予算管理）、Doze 揺らぎ＆他端末更新検知、`storage.persist()`、選択範囲・プレビュー／縦書きスクロール・検索・折りたたみ復元、**Android「戻る」ジェスチャ終了防止（`CloseWatcher`＋初回操作後履歴補完・実機検証ゲート付き）**、分割画面計測修正、`launch_handler`（`focus-existing`）を一括整備 |
| **M86: 即時閲覧シェル（案 A）・Undo 履歴永続化・App Shortcuts** | `P-BOOT-05`（案 A）, `P-STATE-02`, `P-PWA-04` | **M** | 破棄復帰時の **0.2 秒即時閲覧シェル（案 A：未保存ドラフト優先・M33 境界厳守）**、有界サイズ・本文一致・M33 境界ガード付き Undo/Redo 履歴永続化、および PWA App Shortcuts（アイコン長押しで新規作成／一覧へ直行）により破棄復帰時の体感待ち時間と操作の連続性を仕上げる |

### M82 Phase 2 確定記録（保留・不採用項目と再検討トリガ）

| 項目 | 判定 | 理由・再検討トリガ | 追跡先 |
| --- | --- | --- | --- |
| `P-BOOT-02` 内 `wizer` プリイニシャライズ | **不採用** | 実測 `wasi.initialize` は 8.4 ms（1x）/ 27.7 ms（4x）に過ぎず、ヒープスナップショットによる `data` 最大 +8.44 MiB 膨張で費用対効果が負のため | 本書・[M82.md](../history/M82.md) |
| `P-BOOT-05` 案 B（先行入力・貼り付け可能な暫定入力シェル） | **保留** | IME 途切れ・SWR/401/Miso マウントとの競合調停の複雑性が高いため。M83/M84/M86（案 A）完了後の実機体感を見て、なお起動前入力が必須と判断された段階で再検討 | [backlog.md](../backlog.md) |
| `P-PWA-02`（双方向共有連携：Web Share 送信＋Share Target 受信） | **保留** | `GET` 方式のアクセスログ漏洩・HTTP 414 制約 vs SW 横取り `POST` 方式の複雑性を踏まえ今回は中核UX改善を優先。他アプリからの共有受信ニーズが高まった段階で再検討 | [backlog.md](../backlog.md) |
| `P-PWA-03`（クリップボード連携・ワンタップ貼付／引用貼付導線） | **保留** | 初回読み取り権限プロンプトの体験影響やブラウザ差異を踏まえ今回は見送り。M83〜M86 完了後の実利用で貼付操作の要望が強まった段階で再検討 | [backlog.md](../backlog.md) |
