# Android PWA アプリ切替時の UX 改善観点一覧（M81）

本ドキュメントは、Android 端末上で TamaTsuzura を PWA スタンドアロンモードで利用し、他のアプリと頻繁に行き来する際の UX 課題を構造化し、改善観点を網羅的に洗い出したものです。

- **対象マイルストーン**: M81（[milestones.md](../milestones.md)）
- **前提ベースライン**: M0〜M80 完了時点（M73 文書ダイレクト起動高速化・M75〜M80 全体リファクタリング完了後）
- **本ドキュメントの責務範囲**: 技術的難易度による早計な枝刈りを行わず、「執筆者の体験として改善価値がある観点」を全フェーズから網羅的に抽出・構造化する。各観点の実現可能性・具体的手法・メリット・デメリットの詳細評価および採否決定は後続の **M82**（`evaluation.md`）で実施する。

---

## 1. Android Chrome PWA におけるアプリ切替・メモリ破棄の実態

Android 端末でインストール済み PWA（WebAPK / Chrome スタンドアロン）を使用していて他アプリへ切り替えた場合、ブラウザプロセスは以下のライフサイクルを辿ります。

```mermaid
stateDiagram-v2
    [*] --> Active: PWA 表示中 (Foreground)
    Active --> Hidden: 他アプリへ切替 (visibilitychange: hidden)
    Hidden --> Active: 短時間復帰 (非破棄・メモリ維持)
    Hidden --> Frozen: バックグラウンド凍結 (Page Lifecycle: freeze)
    Frozen --> Active: 凍結解除 (resume -> visibilitychange: visible)
    Hidden --> Discarded: Android LMK / Chrome タブ破棄
    Frozen --> Discarded: Android LMK / Chrome タブ破棄
    Discarded --> ColdReboot: PWA へ復帰 (wasDiscarded=true / '/' 再起動)
    ColdReboot --> Active: SW -> HTML/JS/CSS/Wasm ロード -> Miso -> CodeMirror 復元
```

Android のメモリ回収（LMK: Low Memory Killer）はバックグラウンドプロセスの優先度（`oom_score_adj`）と実メモリ占有量（RSS/PSS）を基に終了対象を選定します。WebAssembly + 現代的ブラウザエンジンを伴う PWA はネイティブ軽量メモアプリと比較してプロセスメモリが大きくなりやすく、特にブラウザ・SNS・カメラ・地図等のメモリ消費が大きい他アプリへ切り替えると高い確率で `Discarded → ColdReboot` 経路に入ります。

---

## 2. 現行 TamaTsuzura（M80 完了時点）の現状棚卸し

ソースコード・完了記録（[M64.md](../history/M64.md)・[M73.md](../history/M73.md)・[M79.md](../history/M79.md)・[M80.md](../history/M80.md)）・既知課題（[backlog.md](../backlog.md)・[BROWSER_COMPATIBILITY.md](../../BROWSER_COMPATIBILITY.md)）および現行 `dist/web/` ビルド成果物の実測確認から判明した到達点と残存ギャップは以下の通りです（ファイルサイズ表記は 2 進接頭辞 `KiB` / `MiB` に統一）。

### 2-1. すでに実装済みの基盤（M10〜M80）

- **文書ファースト起動・一覧遅延ロード（M73）**: 個別文書 URL（`/documents/<id>`）および PWA スタンドアロン `/` 復帰時は、一覧・タグ・フォルダ・テンプレート・IDB 全件走査を初期クリティカルパスから除外し、初期 API を最小 2 本（`GET /api/me`・`GET /api/documents/<id>`）へ削減済み。
- **JS 先行 API プリフェッチと SWR 即時表示（M73）**: `bridge/boot-prefetch.js` が Wasm ロードと並列で API を先行取得し、`Update/Swr.hs` が有効期限内 `CachedAuthProfile` と単一キーキャッシュ文書からネットワーク完了前に描画可能。
- **PWA スタンドアロン限定最終閲覧文書記憶（M73）**: `bridge/pwa-restore.js` が `(appBasePath, ownerId)` 分離で最終閲覧文書 ID を `localStorage` へ記録し、`/` 再起動時に直前文書へダイレクト復元する（通常ブラウザ複数タブ非干渉、[BROWSER_COMPATIBILITY.md](../../BROWSER_COMPATIBILITY.md) §2-12）。
- **離脱時ドラフト・カーソル保護（M18 / M29 / M78）**: `bridge/lifecycle.js` の優先度調停（10: `editor-entry` → 20: `draft-storage` → 30: `offline-store`）により、`visibilitychange: hidden` / `pagehide` / `beforeunload` 時に 180ms 編集バッファを含む未保存ドラフトと単一カーソル位置（`head`・`scrollTop`）を IndexedDB へ同期開始フラッシュ済み。
- **配信最適化・ZIP 遅延ロード（M55 / M64 / M78）**: コンテンツハッシュ付与・Brotli/Gzip 事前圧縮・`wasm-opt -Oz`（本番 `WASM_OPT=1`）・`sw.js` ハッシュ差分更新・`<link rel="preload">` / `<link rel="modulepreload">` 注入・ZIP 読み書きチャンクのオンデマンド動的 `import()` は導入済み。

### 2-2. 現行実装に残る構造的ギャップ（観察事実）

1. **本番 Wasm バイナリの肥大化とビルド・RTS 最適化の未整備**:
   - 現行 `dist/web/tamatsuzura-client.07a330c7a616.wasm` は **M80 本番最適化ビルド（`scripts/build-client.sh`, `WASM_OPT=1`, `wasm-opt -Oz` + `br11`）そのもの** であり、実測 **19.08 MiB（19,534.2 KiB / 20,003,043 B raw）・Brotli 3.04 MiB（3,108.4 KiB）・147,571 関数**（`code` セクション 14.90 MiB、`data` 3.47 MiB、`element` 451.0 KiB、`memory` 初期 60 pages = 3.75 MiB / 上限なし、Wasm imports 196 / exports 38）に達している。M64 時点の本番値（13.71 MiB raw / 1.95 MiB br）から大きく増加しており、`WASM_OPT=0` 開発ビルドでは約 46.94 MiB raw（M79 計測値）にのぼる。
   - `cabal.project.wasm` の最適化設定は `shared: True` のみ（Cabal 既定 `-O1` のまま）で、`-split-sections`・`-optl-Wl,--gc-sections`・`-O2` 等は未構成。`tamatsuzura-client.cabal` も `-no-hs-main -optl-mexec-model=reactor` ビルドかつ `-rtsopts` / `-with-rtsopts` 未指定であり、`src/client/web/index.js`（L1022-1025）が渡す WASI `args: ["tamatsuzura-client"]` に RTS チューニング指定はない。
   - `ghc_wasm_jsffi` カスタムセクション（実測 110.0 KiB / 112,657 B）が `post-link.mjs` 生成後も配信バイナリ内に残留している。
2. **V8 Wasm コードキャッシュ無効化の構造的リスク（`index.js`）**:
   - `src/client/web/index.js` の `instantiateWasm` は進捗表示と `response.clone()` 撤廃のため、取得した `Response` を `new Response(trackedStream, ...)` へ合成し直してから `WebAssembly.instantiateStreaming` へ渡している。V8（Chromium）の Wasm コンパイル済みマシンコードキャッシュは URL に紐づく実 `Response` に対して適用されるため、Service Worker キャッシュヒット時（＝PWA 破棄後の再起動時）でも毎回 19.08 MiB・147,571 関数のフル再コンパイルが発生している可能性が高い。
3. **起動クリティカルパスの JS/CSS/SW/IndexedDB オーバーヘッド**:
   - 本番 `dist/web/` の初期ロード対象 JS/CSS は `editor-bridge.*.js` **730.9 KiB**（`br` 199.1 KiB）、`browser-bridge.*.js` **149.2 KiB**（`br` 33.6 KiB）、`styles.*.css` **263.0 KiB**（`br` 29.0 KiB）、`ghc_wasm_jsffi.*.js` **62.7 KiB**（`br` 9.9 KiB）、`index.*.js` **15.9 KiB**、`messages.*.js` **7.0 KiB**、`wasi-shim.*.js` **3.6 KiB** で合計約 **1.20 MiB（raw）** に及ぶ。
   - `index.js` では Wasm ロードと並列に API プリフェッチ（`startBootPrefetch`）および `editor-bridge.js` 動的 `import()` が走り、`index.html` の `preload`/`modulepreload` も付与されている一方、**IndexedDB のオープンおよび単一文書ローカルブートストラップ読み込みは Wasm 起動完了（`hs_start()` → Miso `Initialize` → `triggerSwrBootProbe`）まで開始されない**。また `triggerSwrBootProbe` 内で `loadAuthProfile`（Tx 1）→ `loadDocumentLocalBootstrap`（Tx 2、10 ストア開放、`cached_templates`・`user_local_state` 同梱＋本文含む単一巨大 JSON 往復）が直列実行される。
   - LMK 破棄時は Service Worker プロセス自体も停止していることが多く、再起動時に SW スレッドのコールド起動が走るうえ、`src/client/web/sw.js` は fetch リクエスト毎に `caches.open(CACHE_NAME)` と `getAllowedShellPathnames(scopeBase)`（`Set` / `new URL` 群）を毎回再生成している。
   - Wasm 起動完了までユーザーには `#tt-boot-status` の静的ローディング画面のみが表示される。
4. **定常およびバックグラウンド時のメモリ解放不在**:
   - `TabBecameHidden`（`Update/Auth.hs`）ではカーソル・設定のサーバ送信のみを行い、**メモリ解放は一切行っていない**。
   - Haskell 側には `cachedDocLru`（最大 8 文書のフル本文）、`EtagCache`（最大 32 件 / 4 MiB の `ByteString`）、`previewCache` / `outline` / `writingStats` の旧本文スナップショット参照保持（編集後・パネル非表示後も旧本文の GC 回収を阻害）、`viewCache`（差分・パレット・エクスポート等）、JS 側には CodeMirror の Undo 履歴・アンマウント中（プレビュー単体・一覧表示中）に旧 `EditorState` を丸ごと保持する `preservedMountState`・プレビュー DOM が常駐している。
   - 32-bit Wasm リニアメモリは仕様上 `memory.grow` のみで縮小できないため、GC や一時処理によるピーク水位上昇がそのまま永続的なメモリ占有となる。
5. **破棄復帰時の操作コンテキスト消失・ナビゲーション／ビューポート摩擦・OS 連携未整備**:
   - **消失する作業状態**: 選択範囲（`anchor != head`）、プレビュー単体モード／縦書きモードのスクロール位置、Undo / Redo 履歴、検索・置換パネルの開閉とクエリ、見出し／コードの折りたたみ状態、インスペクタタブ、一覧画面の検索・フィルタ・スクロール位置。
   - **Android「戻る」ジェスチャと分割画面**: PWA 破棄復帰時は `HistoryReplace` で履歴深さ 1 となるため、一覧へ戻るつもりで Android 端スワイプ「戻る」を行うと即座に PWA 終了・バックグラウンド化を招く（モーダル／ドロワーも未連動）。また `mobile-viewport.js` の `baselineHeights` は向き単位のみで Android 分割画面の高さ縮小時に `data-keyboard-open="true"` を誤判定する恐れがあり、`visibilitychange: visible` / `pageshow` での再同期もない（[BROWSER_COMPATIBILITY.md](../../BROWSER_COMPATIBILITY.md) §2-1 関連）。
   - **復帰時の通信・通知・ストレージ保護**: 非破棄の短時間復帰（`TabBecameVisible`）でクールダウンなしに毎回 `GET /api/me` と設定・カーソル同期が発火する一方、現在文書の他端末更新軽量チェック（`If-None-Match`/`304` 等）は行われない。破棄復帰時は Doze／一瞬断でオフライン降格するとスティッキー通知（`noticeOfflineAuthRestored`）と直後の再認証通知の往復が発生し、`ModeSwrPending` 中は保存予約（`swrPendingSave`）が待機状態である旨の視覚フィードバックやツールバー無効化理由が分かりにくい（SWR 差し替え UX 見直しは [backlog.md](../backlog.md) 既知課題）。また `navigator.storage.persist()` 未呼出のため端末ストレージ逼迫時に 19 MiB Wasm キャッシュや IDB が自動回収され得る。
   - **ライフサイクル・PWA マニフェスト**: `lifecycle.js` は Page Lifecycle API（`freeze` / `resume` / `document.wasDiscarded`）を未統合。`manifest.webmanifest` に `launch_handler`・`share_target`・`shortcuts` が未設定。

---

## 3. UX 改善観点カタログ（全 5 カテゴリ・28 観点）

観点は以下の 5 カテゴリに分類し、ユーザー体験への作用点（フェーズ）と現行実装とのギャップを整理します。

| カテゴリ | 対象領域 | 観点 ID 範囲 | 件数 |
| --- | --- | --- | ---: |
| **A. 起動のさらなる高速化** | 破棄後に再起動しても待たされない・途切れを感じさせない復帰速度と体感待ち時間の改善（既知観点 1 を細分化＋拡張） | `P-BOOT-01` 〜 `P-BOOT-06` | 6 |
| **B. メモリ使用量の節約** | 使用中およびバックグラウンド滞在中のプロセスメモリ（Wasm / JS / DOM）を抑え、LMK 破棄頻度を減らす（既知観点 2 を細分化＋拡張） | `P-MEM-01` 〜 `P-MEM-05` | 5 |
| **C. 状態・編集コンテキストの連続性とモバイル操作性** | 破棄を跨いでも直前の作業状態が自然に引き継がれ、Android「戻る」・分割画面・タッチ再開でも途切れない体験 | `P-STATE-01` 〜 `P-STATE-07` | 7 |
| **D. 切替前後のデータ保護・通信整合・復帰ノイズ低減** | 離脱時の取りこぼし・キャッシュ揮発防止、短時間復帰・Doze 復帰・他端末更新時の通信／通知／SWR 体験の洗練 | `P-SYNC-01` 〜 `P-SYNC-05` | 5 |
| **E. Android PWA / OS 連携と観測性** | PWA マニフェスト機能・共有／クリップボード連携による不要再起動・切替往復自体の削減と、実機計測による継続改善基盤 | `P-PWA-01` 〜 `P-PWA-05` | 5 |
| **合計** | | | **28** |

---

### カテゴリ A: 起動のさらなる高速化（破棄されても瞬時に復帰する）

| ID | 観点名 | 対象フェーズ | ユーザーの痛点（何がストレスか） | 現行実装とのギャップ |
| --- | --- | --- | --- | --- |
| **P-BOOT-01** | **V8 Wasm コードキャッシュ有効化（再コンパイル回避）** | 破棄後再起動（Wasm ロード） | オフラインキャッシュ済みのはずなのに、PWA 再起動のたびに数百 ms〜数秒の「初期化中」待ちが発生する | `index.js` の `instantiateWasm` が `new Response(trackedStream, ...)` へ合成ラップして `WebAssembly.instantiateStreaming` へ渡しており、Service Worker キャッシュヒット時でも V8 のコンパイル済みコードキャッシュが機能しない構造になっている |
| **P-BOOT-02** | **Wasm バイナリ軽量化・デッドコード除去・初期化高速化** | 破棄後再起動（Wasm ロード〜`hs_start`） | 本番最適化後でも 19.08 MiB（raw）・約 14.8 万関数にのぼる Wasm 本体の読み込み・デシリアライズ・GHC RTS 初期化がモバイル CPU で重い | M64→M80 で本番 Wasm が 13.71→19.08 MiB へ増加。`cabal.project.wasm` に `-split-sections` / `--gc-sections` / `-O2` 等が未構成で未使用関数が多数残存し、`ghc_wasm_jsffi` カスタムセクション（110.0 KiB）も残留。プリイニシャライズ（Wizer 等）や初期化パス短縮も未検討 |
| **P-BOOT-03** | **起動クリティカルパスの JS/CSS/IndexedDB 並列化・軽量化** | 破棄後再起動（HTML〜SWR 描画） | Wasm 完了前後に重い JS（730.9 KiB + 149.2 KiB）・CSS（263.0 KiB）のパースと直列 IDB 読み込み・巨大 JSON 往復が重なり編集開始が遅れる | Wasm と並列実行されるのは API プリフェッチと `editor-bridge.js` 動的 `import()` のみで、IDB オープンおよび対象文書読込は Wasm 起動後まで開始されない。`triggerSwrBootProbe` の IDB 2 段階直列読込・`loadDocumentLocalBootstrap` での不要ストア同梱（テンプレート等）と単一巨大 JSON 往復、巨大 JS/CSS 一括ロードが残存 |
| **P-BOOT-04** | **Service Worker コールド起動オーバーヘッド削減と更新適用最適化** | 破棄後再起動（ナビゲーション〜アセット供給） | LMK 破棄時は SW プロセスも落ちており、HTML/JS/CSS/Wasm 取得のたびに SW コールド起動と fetch ハンドラ処理の待ちが上乗せされる | `sw.js` は Static Routing API（`addRoutes` 等）未対応で、fetch 毎に `caches.open(CACHE_NAME)` および `getAllowedShellPathnames(scopeBase)`（`Set`・`new URL` 群）を再生成している。また待機中 SW のコールド起動時自動適用余地も未整理 |
| **P-BOOT-05** | **Wasm 起動完了前の即時表示・先行入力（Optimistic Resume Shell）** | 破棄後再起動（体感待ち時間） | 少し別アプリを見ただけで「起動しています...」画面で作業が中断され、読み返しやコピー直後の貼り付けが数秒ブロックされる | `#tt-boot-status` の静的ローディング画面のみ表示され、Wasm 起動完了まで本文の閲覧も入力も一切できない。IndexedDB にある直前文書を JS 側で先行表示（さらに可能なら先行入力バッファリング→Wasm 起動後無縫合引継ぎ）する仕組みがない |
| **P-BOOT-06** | **破棄復帰時の視覚的連続性とブート演出の最適化** | 破棄後再起動（視覚体験） | プログレスバー画面の一瞬のフラッシュやレイアウトジャンプにより「また強制再起動された」という強い中断感がある | 初回起動と PWA 破棄復帰（`document.wasDiscarded` / PWA 直前文書あり）を区別せず同一のブート画面・文言・進捗バーを表示している |

---

### カテゴリ B: メモリ使用量の節約（破棄される確率を下げる）

| ID | 観点名 | 対象フェーズ | ユーザーの痛点（何がストレスか） | 現行実装とのギャップ |
| --- | --- | --- | --- | --- |
| **P-MEM-01** | **Wasm バイナリ・関数数削減による V8 ネイティブコード／メタデータメモリ削減** | 使用中・バックグラウンド全般 | 短いメモ 1 件しか開いていないのにプロセス全体のメモリが大きく、軽い他アプリへ切り替えただけで LMK に破棄されやすい | 本番 `wasm-opt -Oz` 後でも 147,571 関数（code 14.90 MiB / data 3.47 MiB / element 451.0 KiB）を展開するため、V8 の Liftoff/TurboFan ネイティブコード領域および関数メタデータだけで数十 MiB 級のメモリを消費する構造 |
| **P-MEM-02** | **GHC RTS ヒープ・GC 戦略チューニングによる Wasm リニアメモリ高水位線抑止** | 使用中・編集時・バックグラウンド | 長時間執筆や数回文書を切り替えた後にアプリ切替すると途端に破棄されやすくなる（一度増えたメモリが二度と減らない） | Wasm リニアメモリは縮小不可である一方、`tamatsuzura-client.cabal`（`-no-hs-main -optl-mexec-model=reactor`）に `-rtsopts` / `-with-rtsopts` が未指定で、`index.js` の `args: ["tamatsuzura-client"]` にも RTS 設定（コンパクト GC `-c`・Nursery `-A`・ヒープ係数 `-F`・アイドル GC `-I` 等）がない |
| **P-MEM-03** | **Haskell アプリ状態・インメモリキャッシュ群の常駐フットプリント最適化** | 使用中・文書切替後 | 複数文書や差分・プレビューを開いた後、もう使っていない本文やキャッシュが RAM に残り続けてメモリを圧迫する | `cachedDocLru`（最大 8 文書フル本文）、`EtagCache`（最大 32 件 / 4 MiB）、`previewCache` / `outline` / `writingStats` による編集後・非表示後の旧本文スナップショット参照ピン留め、日英 `I18n`・`ViewCache` がモバイル狭幅端末でも一律上限で常駐している |
| **P-MEM-04** | **JS・CodeMirror 6・DOM 側の常駐メモリ削減** | 使用中・編集／プレビュー時 | Wasm だけでなくブラウザ側の JS ヒープ・DOM メモリも積み上がり、レンダラ全体の RSS/PSS を押し上げている | `editor-bridge.js`（730.9 KiB）の常時全機能展開（13 言語パーサ・マクロ・検索等）、アンマウント中（プレビュー単体・一覧表示中）に旧 `EditorState` を丸ごと保持する `preservedMountState`、長文編集時の CodeMirror 履歴膨張、プレビュー DOM が常駐 |
| **P-MEM-05** | **バックグラウンド遷移時（`hidden` / `freeze`）のプロアクティブなメモリ解放** | 他アプリへの離脱時・バックグラウンド滞在中 | フォアグラウンドでは快適さのためキャッシュを使いたいが、他アプリへ移った瞬間に重荷となって LMK の餌食になる | `TabBecameHidden` ではカーソル・設定のサーバ送信のみで、非必須キャッシュ（他文書 LRU・`EtagCache`・閉じたモーダル／差分キャッシュ・非表示プレビュー AST/DOM・`preservedMountState`・CodeMirror 補助キャッシュ等）の解放や GC 促進を行っていない |

---

### カテゴリ C: 状態・編集コンテキストの連続性とモバイル操作性

| ID | 観点名 | 対象フェーズ | ユーザーの痛点（何がストレスか） | 現行実装とのギャップ |
| --- | --- | --- | --- | --- |
| **P-STATE-01** | **選択範囲・相対行位置およびプレビュー／縦書きスクロール位置の完全復元** | 破棄後復帰（閲覧・編集再開） | テキストを選択して調べ物に行くと選択が消える。またプレビューや縦書きで読み返しながら他アプリと行き来すると先頭に戻される | `doc_cursor_positions` は単一点 `head` とエディタのピクセル `scrollTop` のみ保存。選択範囲（`anchor != head`）、プレビュー単体モードの `scrollTop`、縦書きモードの `scrollLeft` が永続化されていない |
| **P-STATE-02** | **Undo / Redo 履歴の破棄耐性（セッション内永続化・復元）** | 破棄後復帰（編集再開） | 書き換えた直後に他アプリを確認して戻ると Undo できなくなり、書き換え前に戻せない恐怖がある | CodeMirror 6 の `history` 状態（`historyField`）はメモリ上のみで管理されており、プロセス破棄で完全に失われる |
| **P-STATE-03** | **エディタ内検索・置換パネル状態およびクエリの復元** | 破棄後復帰（校正・検索作業） | 特定語句を検索・置換しながら別アプリと照合している途中で破棄されると、検索パネルも検索語・置換語・オプションも消えて入れ直しになる | `SearchPanelState` は `WorkspaceState` のインメモリ保持のみで、ローカル退避・復元対象外 |
| **P-STATE-04** | **折りたたみ・インスペクタタブ・一覧画面コンテキストの復元** | 破棄後復帰（長文執筆・文書探し） | 長文の見出し折りたたみ・開いていたアウトライン／診断タブ、あるいは一覧画面の検索語・フィルタ・スクロール位置が破棄のたびにリセットされる | CodeMirror の `foldedRanges`、`inspectorTab`、文書一覧の `FilterState`・スクロール位置は破棄耐性を持たない |
| **P-STATE-05** | **タッチ端末復帰時の入力再開・カーソル視認性・フォーカス体験** | 破棄後復帰（入力再開） | 入力途中で他アプリから戻るとカーソルが見当たらず、どこを打っていたか探してからタップし直す必要がある（一方で閲覧復帰時に勝手にキーボードが開くのも困る） | `scroll-cursor.js` は `pointer: coarse` で自動フォーカスを一律抑止しており、直前が「編集中」だったか「閲覧中」だったかの文脈保持や、復帰直後のカーソル行強調・ワンタップ入力再開導線がない |
| **P-STATE-06** | **Android「戻る」ジェスチャでの意図しない PWA 終了防止と UI 階層ナビゲーション整合** | 復帰後の画面遷移・操作全般 | 破棄復帰後に「一覧へ戻る」「モーダル／ドロワーを閉じる」つもりで Android 端スワイプ「戻る」をすると PWA ごと終了／バックグラウンド化し、再び破棄を誘発する | PWA 復帰時は `HistoryReplace` で履歴スタック深さ 1 のため「戻る」で即アプリ離脱する。モーダル・インスペクタドロワー・検索パネル開閉も History / `CloseWatcher` と未連動 |
| **P-STATE-07** | **Android マルチウィンドウ（分割画面／折りたたみ）切替・復帰時のビューポート計測整合** | 分割画面併用・他アプリからの復帰 | Android の分割画面でブラウザや辞書を並べて執筆するとヘッダ・ステータスバーが誤って消えたり、横画面アプリからの復帰直後に画面高さやキーボード追従がずれる | `mobile-viewport.js` の `baselineHeights` は向き（`portrait`/`landscape`）単位のみで分割画面の高さ縮小時に `data-keyboard-open="true"` を誤判定する恐れがあり、`visibilitychange: visible` / `pageshow` での再計測も未実装 |

---

### カテゴリ D: アプリ切替前後のデータ保護・通信整合・復帰ノイズ低減

| ID | 観点名 | 対象フェーズ | ユーザーの痛点（何がストレスか） | 現行実装とのギャップ |
| --- | --- | --- | --- | --- |
| **P-SYNC-01** | **離脱時（`hidden` / `freeze` / `pagehide`）の入力・メタデータ・IME 保護の隙間解消** | 他アプリへの離脱時 | タイトル・タグ編集直後や日本語 IME 変換途中に素早く他アプリへ切り替えて破棄されると、直前の数文字やメタデータ変更が失われる不安がある | 本文は 180ms バッファの同期回収があるが、メタデータ入力・Android Gboard `EditContext` 未確定入力・`freeze` 直前のフラッシュ完遂保証について境界ケースの点検と強化余地がある |
| **P-SYNC-02** | **離脱時 `keepalive` 通信と短時間非破棄復帰時の過剰 API クールダウン** | 短時間アプリ切替（非破棄） | 1〜2 秒だけ辞書や通知を見て戻っただけなのに、毎回 `GET /api/me` や設定・カーソル同期が走って CGI 負荷・バッテリー・通信を消費し、離脱時同期も途中で打ち切られやすい | `handleTabBecameVisible` にクールダウン時間がなく復帰ごとに無条件で `GET /api/me` 等を発火。`handleTabBecameHidden` の同期 `fetch` にも `keepalive: true` 指定がない |
| **P-SYNC-03** | **復帰時の通信揺らぎ・SWR 予約待機／差し替え UX・他端末更新検知・通知ノイズ最適化** | 破棄復帰・非破棄復帰直後 | 復帰直後の Doze／一瞬断でオフライン降格→再認証の通知往復が煩わしい。SWR 確認中の保存予約待機やツールバー無効化理由が分かりにくく、差し替え体験の見直しや非破棄復帰時の他端末更新検知も不足 | SWR オフライン降格時の `noticeOfflineAuthRestored` ⇔ `noticeOfflineAuthRevalidated` 往復、`ModeSwrPending` 中の `swrPendingSave` 予約待機フィードバック不足、SWR 差し替え UX 見直し（[backlog.md](../backlog.md) 既知課題）、非破棄復帰時の現在文書 `If-None-Match`/`304` 更新検知が未整備 |
| **P-SYNC-04** | **Page Lifecycle API（`freeze` / `resume` / `document.wasDiscarded`）の正式統合** | 全切替フェーズ（基盤） | 凍結前退避・凍結復帰（非破棄）・破棄復帰（再起動）の 3 パターンを区別できず、一律の重い処理や不適切なフォールバックが起きる | `bridge/lifecycle.js` は `visibilitychange` / `pagehide` / `pageshow` のみ購読しており、Chromium / Android Chrome の `freeze` / `resume` イベントおよび `document.wasDiscarded` を扱っていない |
| **P-SYNC-05** | **端末ストレージ圧迫時のキャッシュ／ドラフト揮発防止（Persistent Storage）** | バックグラウンド長期滞在・ストレージ逼迫時 | 端末ストレージ残量が減った際に best-effort の Cache Storage（19.08 MiB Wasm）や IDB が自動回収され、次回復帰で全量再ダウンロードやオフライン不能に陥る | `navigator.storage.persist()` / `navigator.storage.persisted()` の確認・要求が未実装（[BROWSER_COMPATIBILITY.md](../../BROWSER_COMPATIBILITY.md) §2-2 の ITP 制約とも関連） |

---

### カテゴリ E: Android PWA / OS 連携と実機観測性

| ID | 観点名 | 対象フェーズ | ユーザーの痛点（何がストレスか） | 現行実装とのギャップ |
| --- | --- | --- | --- | --- |
| **P-PWA-01** | **`launch_handler`（`focus-existing`）による既存クライアント再利用** | ホーム画面／アイコン／リンクからの復帰 | 生存している PWA があるのにホーム画面アイコンや通知・リンクから戻ると意図せず新規ロード／再ナビゲーションが起きる場合がある | `src/client/web/manifest.webmanifest` に `launch_handler` が未設定で、`window.launchQueue` コンシューマも未実装 |
| **P-PWA-02** | **他アプリとの双方向共有連携（Web Share Target 受信＋Web Share 送信）** | 他アプリとの引用・メモ受け渡し | 他アプリでテキストや URL をコピー→PWA へ切替→破棄再起動待ち→貼り付け（あるいは逆方向の書き出し）という往復自体が面倒で破棄を踏む機会を増やしている | `manifest.webmanifest` に `share_target`（受信）が未設定であり、クライアント側からも Android 標準共有シートへ送る `navigator.share`（送信）が未対応 |
| **P-PWA-03** | **他アプリ往復時のクリップボード連携・ワンタップ貼付／引用貼付導線** | 他アプリからのコピー復帰直後 | 別アプリでコピーして戻った後、Android の小さな編集領域を長押し→メニューから「貼り付け」を押す操作が煩雑で、カーソル位置もズレやすい | 現行はコピー出力とエディタ内 `paste` 時のスマートペーストのみで、復帰後やモバイル補助バーから直接呼べるワンタップ貼付／引用貼付導線（`navigator.clipboard.readText()` 等）がない |
| **P-PWA-04** | **PWA App Shortcuts によるアイコン長押しからのダイレクト起動** | アプリアイコンからの復帰・起動 | メモリ破棄後に「新規メモをすぐ書きたい」「直前の文書をすぐ開きたい」ときに最短経路を選べない | `manifest.webmanifest` に `shortcuts` が未定義 |
| **P-PWA-05** | **Android 実機での起動内訳・メモリ水位・破棄復帰の診断可視化** | 計測・継続改善（運用） | 実機 Android 上で「どれくらい速くなったか」「何 MiB 消費してどのあたりで LMK 破棄されたか」が開発者・ユーザーから見えず、改善効果の定量検証ができない | 設定モーダルの「アプリ情報」タブはビルド情報と SW 状態のみで、起動フェーズ別ミリ秒計測・Wasm リニアメモリ使用量（`memory.buffer.byteLength`）・`document.wasDiscarded` 復帰検知ログを持たない |

---

## 4. 次ステップ（M82）への引き継ぎ事項

後続の **M82** では、上記 **全 28 観点（`P-BOOT-01`〜`P-PWA-05`）** について以下を調査・評価し、ユーザーと採否を合意したうえで実装マイルストーン（M83〜）を起票します。

1. **ベースライン実測**: M80 本番 Wasm（19.08 MiB raw）の肥大化要因内訳と `-split-sections` / `--gc-sections` 等の削減余地、JS/CSS バンドル内訳、実ブラウザでの起動ウォーターフォール（V8 コードキャッシュ有無の差を含む）および Wasm リニアメモリ水位の計測。
2. **全 28 観点の技術評価**: 各観点の実現可能性（可／条件付き可／不可・制約大）、具体的な実装手法案、期待効果、メリット、デメリット（保守コスト・セキュリティ境界・Safari/PC 互換性・トレードオフ）、実装規模、観点間の依存関係。
3. **採否選択とマイルストーン化**: 費用対効果の高い組み合わせ・推奨実施順序（段階的マイルストーン M83〜案）を提示し、ユーザー合意のうえ起票する。
