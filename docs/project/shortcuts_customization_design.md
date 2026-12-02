# M31: PC ブラウザ向けショートカットキーカスタマイズ 影響評価・詳細設計書

本ドキュメントは、[milestones.md](./milestones.md#m31-pc-ブラウザ向けショートカットキーのカスタマイズ対応) の **Phase 1（ベースライン実測・影響評価・技術設計・Go/No-Go 判定）** の成果物です。  
「**既存機能の性能や利便性が大きく低下するなら本マイルストーンは破棄する**」という前提条件に基づき、現行実装の精査・実測ベースライン・技術設計・リスク評価・定量／定性 Go/No-Go 基準を取りまとめています。

---

## 1. 総合判定案（エグゼクティブサマリ）

| 評価軸 | 判定 | 要約 |
| --- | --- | --- |
| **打鍵性能（数 MB 文書）** | **良好（現行同等以上）** | 確定済みキーマップを JS 側事前構築 `Map` で $O(1)$ 判定し、打鍵ごとの JS↔Wasm 往復はゼロ。録音状態も JS 側真偽値フラグで管理し、通常文字キーの早期リターンにより現行 `handleGlobalKeyDown` で毎打鍵走っていた `document.querySelector` 5 回を **0 回** へ削減できる。 |
| **バイナリ・バンドルサイズ** | **良好（増分微小）** | 本番最適化 Wasm（7.09 MiB）への増分見積りは +30〜90 KiB（+0.4〜1.2%）、`editor-bridge.js`（586.8 KiB）への増分は +8〜15 KiB（+1.4〜2.6%）、`browser-bridge.js`（84.9 KiB）は +0.5〜1.5 KiB 程度。 |
| **編集・入力の安全性** | **良好（構造的保護可）** | OS 別禁止キー検証・重複確認・記号修飾制約に加え、CodeMirror 組み込みキー（`defaultKeymap` の `Mod-/`・`Mod-]`・`Mod-[`・`Mod-i`、`historyKeymap` の OS 別プロパティ含む `undo`/`redo`）との旧既定キー残留発火を除外＋動的 `Compartment` で構造的に防止（`Tab`/`Shift+Tab` は基本インデント `indentWithTab` として固定維持）。録音中の修飾単独押下無視・フォーカス中ボタン誤発火防止・モーダル協調も二段構えで制御。 |
| **UI・モバイル非圧迫** | **良好（非圧迫）** | ヘッダ・ツールバー・表示設定バーへ新規ボタンは追加せず、既存「ショートカット一覧」モーダルへ閲覧ファーストで統合。狭幅タッチ環境（`isNarrowViewport && hasCoarsePointer`）では編集 UI を抑止し、モバイル操作性を損なわない。 |
| **アーキテクチャ整合性** | **良好** | サーバ API・SQLite・IndexedDB `DB_VERSION`（現行 5）を一切変更せず、既存 `user_ext_prefs` への防御的・後方互換フィールド追加＋`BroadcastChannel` 同期でアカウント分離・オフライン対応・`client-core` 非依存境界をすべて維持。 |

- **Phase 1 確定判定（ユーザー合意済み）**: **Go（Phase 2 以降の実装へ進む）**
- **確定オプション（ユーザー合意済み）**: `ScIndentMore` / `ScIndentLess` の **`Tab` / `Shift+Tab` はエディタ基本インデント（`indentWithTab`）として常に固定維持**し、カスタマイズ（変更・無効化・リセット）対象は `Mod+]` / `Mod+[` 側のみとする。
- ただし、Phase 4 の最終実測で本ドキュメント第 3 節の定量基準を大きく超過した場合や、実ブラウザ E2E で回復困難な入力互換問題が判明した場合は、破棄基準に従い実装を取り下げてマイルストーンを破棄する。

---

## 2. 現行コード精査とベースライン実測値

M30 完了時点（コミット `fa61c35` 相当の `dist/web/` ビルド成果物）における実測ベースラインは以下のとおりです。

### 2-1. アセットサイズ実測値（ベースライン）

| アセット | 非圧縮サイズ | gzip 転送サイズ | 備考 |
| --- | ---: | ---: | --- |
| `dist/web/tamatsuzura-client.wasm` | **7,436,668 bytes** (7,262.4 KiB / 7.09 MiB) | **2,212,180 bytes** (2,160.3 KiB / 2.11 MiB) | `wasm-opt -Oz` 適用済み（参考: GHC 9.12.4 未最適化出力 17,746,446 bytes） |
| `dist/web/editor-bridge.js` | **600,926 bytes** (586.8 KiB) | **200,302 bytes** (195.6 KiB) | esbuild バンドル（ソース: `editor-entry.js` 74,161 bytes + `markdown-edit.js` 16,341 bytes） |
| `dist/web/browser-bridge.js` | **86,896 bytes** (84.9 KiB) | **16,303 bytes** (15.9 KiB) | IndexedDB / 認証・表示設定・モーダル制御ブリッジ |
| `dist/web/styles.css` | **89,628 bytes** (87.5 KiB) | **11,853 bytes** (11.6 KiB) | 全画面 CSS |

### 2-2. 現行ショートカット・拡張・モーダル実装の精査結果

1. **ショートカット定義 (`TamaTsuzura.Client.Shortcuts`)**:
   - 全 30 操作（`ShortcutId`）をプラットフォーム別（`PlatformStandard` / `PlatformMac`）に一元定義。うち 7 操作が複数既定キー（エイリアス）を持つ：
     - `ScRedo` (`Ctrl+Y`/`Ctrl+Shift+Z`, macOS `⌘⇧Z`/`⌘Y`)
     - `ScReplace` (macOS `⌘⌥F`/`⌘⇧H`, 標準 `Ctrl+H`)
     - `ScFindNext` (`F3`/`Mod+G`)
     - `ScFindPrevious` (`Shift+F3`/`Mod+Shift+G`)
     - `ScStrikethrough` (標準 `Alt+Shift+5`/`Ctrl+Shift+X`, macOS `⌘⇧X`)
     - `ScIndentMore` (`Tab`/`Mod+]`)
     - `ScIndentLess` (`Shift+Tab`/`Mod+[`)
   - `formatTitleWithShortcut`（L227）および `formatEditorPlaceholder`（L232）は現在すべての操作にキーが存在する前提で固定連結している（無効化時の空キーフォールバック追加が必要）。
2. **キー実行とホットパス (`src/client/web/editor-entry.js`)**:
   - `window.addEventListener("keydown", this.handleGlobalKeyDown, { capture: true })` で一元捕捉している。
   - **重要所見（性能改善余地）**: 現行 `handleGlobalKeyDown`（L936–941）は、`Escape`/`Enter`/`F3` 判定より手前で **通常文字打鍵を含む全 `keydown` に対して `document.querySelector` を 5 回実行**している。カスタム対応で JS 側真偽値フラグ＋通常文字キー早期リターンを最前段に置けば、通常文字打鍵時の `querySelector` を **0 回** へ削減できる。
   - **重要所見（CodeMirror 組み込みキー重複）**: L1506 で `keymap.of([...defaultKeymap, ...historyKeymap, ...filteredSearchKeymap, indentWithTab])` を登録しており、以下の組み込みバインドが存在する：
     - `defaultKeymap`: `Mod-/`（`toggleComment`）、`Mod-]`（`indentMore`）、`Mod-[`（`indentLess`）、`Mod-i`（`selectParentSyntax`）
     - `historyKeymap`: `Mod-z`（`undo`）、`{ key: "Mod-y", mac: "Mod-Shift-z" }` および **`{ linux: "Ctrl-Shift-z" }`**（`key` 以外の OS 別プロパティで定義された `redo`）
     - `indentWithTab`: `Tab` / `Shift-Tab`
     - `filteredSearchKeymap`: `Mod-d` / `Mod-Shift-l` 等
     これらを適切に除外・動的ガードしないと、変更・無効化した旧既定キーが CodeMirror 側で残留発火する。
   - **重要所見（`preservedMountState` 再利用）**: L1535–1550 では `ModePreview` 切替や狭幅遷移後の再マウント時に `preservedMountState.state` をそのまま再利用するため、未マウント中に受信したカスタムキーマップ・プレースホルダー変更を再マウント時に `Compartment` 再構成で追従させる必要がある。
3. **モーダル制御 (`src/client/web/browser-bridge.js`)**:
   - L371–411 の `document` `keydown` リスナーが `.tt-modal-backdrop` 表示中に `Escape` で `[data-modal-close="true"]` をクリックしてモーダルを閉じ、`Tab` でフォーカストラップを行う。
   - キー録音中に録音キャンセルの `Escape` でモーダル全体が閉じないよう、`editor-entry.js` の `capture: true` 制御と `browser-bridge.js` の `[data-shortcut-recording="true"]` ガードを二段構えで協調させる必要がある。
4. **拡張機構とパッケージ境界 (`src/client/tamatsuzura-client.cabal`, `src/client/src-core/TamaTsuzura/Client/App.hs`)**:
   - `client-core` は `tamatsuzura-extensions` に依存せず、`tamatsuzura-extension-api` の `ExtensionId` / `CommandId` と実行時 `state.extensionCatalog` のみで扱う。
   - 同梱拡張は現行 4 拡張・計 9 コマンド（`trim-trailing-spaces`: 2、`markdown-formatter`: 2、`text-transform`: 3、`ruby-tools`: 2）。
   - `App.hs` の `requiresPendingBodyFlush`（L3707–3730）は外側の `ClientAction` 単位で判定されるため、拡張ショートカット受信イベント `EditorEventReceived EvtRunExtensionShortcut{}` も `requiresPendingBodyFlush` に登録する必要がある。
5. **ローカル永続化 (`TamaTsuzura.Client.OfflineSync`, `browser-bridge.js`, `App.hs`)**:
   - ユーザー別の拡張設定（`enabledExtensions`・`extensionParams`）は IndexedDB（`DB_VERSION = 5`）の `user_ext_prefs` ストア（`keyPath: "ownerId"`）に保存されている。
   - 現行 `App.hs` の `UpdateExtensionParam`（L5663）と `ToggleExtensionEnabled`（L5708）は `UserExtensionPrefs` 全体を上書き保存しており、`BroadcastChannel` 通知は未接続。`customShortcuts` を同居させる場合は全書き込み箇所を共通ヘルパへ統一し、マルチタブ通知と非同期ロード競合防御を組み合わせる必要がある。

---

## 3. Go/No-Go（破棄）判定の定量・定性基準

Phase 1 での合意および Phase 4 最終検証に用いる基準を以下に定義します。

### 3-1. 定量基準（ベースライン比の許容増分）

※ 単位は 2 進接頭辞（1 KiB = 1,024 bytes）で統一しています。

| 指標 | ベースライン（M30） | M31 見積り増分 | 破棄検討しきい値（許容上限） |
| --- | ---: | ---: | ---: |
| `dist/web/tamatsuzura-client.wasm`（最適化・非圧縮） | 7,436,668 bytes (7,262.4 KiB) | +30〜90 KiB (+0.4〜1.2%) | **+3.0% (+217.9 KiB / +223,100 bytes) 超** |
| `dist/web/tamatsuzura-client.wasm`（gzip） | 2,212,180 bytes (2,160.3 KiB) | +10〜30 KiB (+0.5〜1.4%) | **+3.5% (+75.6 KiB / +77,426 bytes) 超** |
| `dist/web/editor-bridge.js`（非圧縮 / gzip） | 586.8 KiB / 195.6 KiB | +8〜15 KiB / +2〜4 KiB | **+25 KiB / +8 KiB 超** |
| `dist/web/browser-bridge.js`（非圧縮） | 84.9 KiB | +0.5〜1.5 KiB | **+4 KiB 超** |
| `dist/web/styles.css`（非圧縮） | 87.5 KiB | +3〜5 KiB | **+8 KiB 超** |
| 通常文字打鍵の JS↔Wasm 往復回数 | 0 回 / 打鍵 | **0 回 / 打鍵（不変）** | **1 回以上発生したら即 No-Go** |
| 通常文字打鍵時の `document.querySelector` 実行回数 | 5 回 / 打鍵 | **0 回 / 打鍵（改善）** | **現行 5 回超または線形走査が発生したら No-Go** |

- **Phase 4 での打鍵負荷定量検証方法**:
  1. `src/client/web/shortcut-keymap.test.mjs` 併設または Node.js 計測コマンドで、通常文字打鍵（200,000 回）およびショートカット一致打鍵（200,000 回）の 1 打鍵あたり平均処理時間（目標: 通常打鍵 < 1 µs、ショートカット一致 < 5 µs）を実測記録する。
  2. Playwright E2E で数 MB 相当（または長文）文書編集中に通常文字打鍵時の `querySelector` 非呼び出し・打鍵遅延なし・メモリ異常増なしを確認する。

### 3-2. 定性基準

1. **入力・編集安全性**: 通常文字入力・日本語 IME 変換・`<input>`/`<textarea>`・CodeMirror 組み込み操作・OS 必須操作（コピー/ペースト/切り取り/全選択等）を破壊しないこと。変更・無効化した旧既定キーが CodeMirror 側で残留発火しないこと。
2. **モバイル UI 非圧迫**: エディタヘッダ・ツールバー・表示設定バーへ新規ボタンを増やさず、スマートフォン狭幅・タッチ環境でのレイアウトと既存ショートカット一覧の見やすさを維持すること。
3. **M30 後方互換**: 未カスタマイズ状態（既定値）において、全 30 操作の挙動・表記・既存 Playwright E2E（`01`〜`10`）が 100% 維持されること。

---

## 4. 詳細技術設計

### 4-1. キー表現モデルと正規化仕様

#### 4-1-1. データ型（`TamaTsuzura.Client.Shortcuts` — `client-core` 境界維持）

```haskell
-- | 単一キーコードの正規化表現。
-- Win/Linux では modPrimary = Ctrl、macOS/iPadOS では modPrimary = Cmd (Meta) を表す。
data KeyChord = KeyChord
    { modPrimary :: !Bool
      -- ^ 主修飾キー (Win/Linux: Ctrl, macOS/iPadOS: Cmd)
    , altKey     :: !Bool
      -- ^ Alt (macOS/iPadOS: Option)
    , shiftKey   :: !Bool
      -- ^ Shift
    , keyToken   :: !KeyToken
      -- ^ 主キー識別子
    } deriving (Eq, Ord, Show)

data KeyToken
    = KeyLetter !Char            -- ^ 'A'..'Z' (大文字正規化、event.code "KeyA".."KeyZ" 併用)
    | KeyDigit !Int              -- ^ 0..9 (event.code "Digit0".."Digit9")
    | KeyFunction !Int           -- ^ 1..12 (F1..F12、禁止判定で F1/F5/F11/F12 単独を除外)
    | KeySymbol !ShortcutSymbol  -- ^ 配列安全性を検証済みの記号集合 (5 種)
    deriving (Eq, Ord, Show)

-- | 配列差異・Shift/Option 記号化・ブラウザズーム予約キーを回避するため、
-- M30 既定キーおよび JIS/US 両配列で安全に扱える 5 記号に精選する。
-- ("-" / "=" は JIS 配列で "=" が Shift+"-" かつ物理 Equal が "^" となり衝突し、
-- さらにブラウザズーム予約キーでもあるため対象外とする。)
data ShortcutSymbol
    = SymBracketLeft   -- ^ "[" (JIS/US 物理位置差のため event.key === "[" 判定。Shift/Alt 併用禁止)
    | SymBracketRight  -- ^ "]" (JIS/US 物理位置差のため event.key === "]" 判定。Shift/Alt 併用禁止)
    | SymSlash         -- ^ "/" (code === "Slash" または key === "/")
    | SymPeriod        -- ^ "." (code === "Period" または key === "." / ">")
    | SymComma         -- ^ "," (code === "Comma" または key === "," / "<")
    deriving (Eq, Ord, Show, Enum, Bounded)

-- | カスタマイズ対象（標準 30 操作 + 拡張コマンド）。
-- client-core の依存境界に従い、tamatsuzura-extension-api の抽象 ID のみ使用する。
data ShortcutTarget
    = TargetBuiltin !ShortcutId
    | TargetExtension !ExtensionId !CommandId
    deriving (Eq, Ord, Show)

-- | 1 操作分のユーザーオーバーライド状態。
-- Map にキーが存在しない場合は、標準操作では「既定値（M30 の複数エイリアス含む）」、
-- 拡張コマンドでは「未割当」を表す。
-- ※拡張コマンドの解除／クリア時は OverrideDisabled を保存せず Map.delete で削除する。
data ShortcutOverride
    = OverrideChord !KeyChord  -- ^ 指定キー 1 件へ置換（標準操作・拡張コマンド共通）
    | OverrideDisabled         -- ^ 標準操作のショートカット無効化（標準操作専用）
    deriving (Eq, Ord, Show)

type CustomShortcutMap = Map ShortcutTarget ShortcutOverride
```

- **正規化シリアライズ文字列（JS ディスパッチテーブルキー兼 JSON 値）**:
  - 例: `"Mod+B"`, `"Mod+Shift+P"`, `"Mod+Alt+1"`, `"Alt+Shift+5"`, `"F3"`, `"Shift+F3"`, `"Mod+]"`
  - 修飾順序を常に `Mod` → `Alt` → `Shift` → `<Token>` に固定し、Haskell 側と JS 側（新規純粋モジュール `src/client/web/shortcut-keymap.js`）で完全一致させる。

#### 4-1-2. OS・キーボード配列差異の吸収ルール（M30 継承）

- **プラットフォーム依存の純粋解決**:
  - 既定バインド解決（`defaultKeyChords :: ShortcutPlatform -> ShortcutId -> [KeyChord]`）、禁止キー検証（`validateKeyChord :: ShortcutPlatform -> KeyChord -> Either ShortcutValidationError ()`）、重複判定（`findConflictingTargets :: ShortcutPlatform -> ...`）はすべて **`ShortcutPlatform` 依存の純粋関数** として定義する。
- **OS 別修飾キー制約**:
  - macOS / iPadOS (`PlatformMac`) では `Ctrl` 併用（`event.ctrlKey`）をカスタムショートカット対象外とし、macOS 標準のシステムキーバインド（`Ctrl+K` 行末削除、`Ctrl+A`/`E` 等）を奪わない。
  - Windows / Linux (`PlatformStandard`) では `Meta`（Windows / Super キー）を対象外とする。
  - Windows 欧州配列等の `AltGraph`（`event.getModifierState("AltGraph")`）時は判定をスキップする。
- **`event.code` と `event.key` の厳格な使い分け**:
  - `A`–`Z`・`0`–`9`・`/`・`.`・`,` は macOS `Option` 併用時の特殊記号化（`π`/`®`/`∂`/`ƒ` 等）および JIS/US `Shift+数字` 差を吸収するため `event.code` を優先併用する（`KeyA`–`KeyZ`, `Digit0`–`Digit9`, `Slash`, `Period`, `Comma`）。
  - JIS/US 配列間で物理位置が異なる `[`・`]`（`SymBracketLeft` / `SymBracketRight`）は `event.code` ではなく `event.key === "["` / `"]"` で判定する（M30 継承）。さらに `Shift` や macOS `Option` を併用すると `event.key` が `{` / `“` 等へ変化して一致不能になるため、**`SymBracketLeft` / `SymBracketRight` は `modPrimary && !altKey && !shiftKey`（すなわち `Mod+[` / `Mod+]`）のみ許可**する。

#### 4-1-3. 禁止キー・録音許可境界・複数既定キーおよび重複解決ルール

- **プラットフォーム別の録音許可組み合わせ**:
  1. `modPrimary == True`（`Mod+...`, `Mod+Shift+...`, `Mod+Alt+...`, `Mod+Alt+Shift+...`。ただし `SymBracketLeft`/`SymBracketRight` は `Mod+[`/`Mod+]` のみ）
  2. **`PlatformStandard`（Win/Linux）限定** で `!modPrimary && altKey && shiftKey`（`Alt+Shift+...` — M30 の Win/Linux `Alt+Shift+5` 互換。**macOS では `Option+Shift+<key>` が標準特殊文字入力 `€`/`—`/`¿` 等と衝突するため禁止**）
  3. 修飾なし／`Shift` 単独のファンクションキー **`F2`, `F3`, `F4`, `F6`–`F10`**（`F1`/`F5`/`F11`/`F12` 単独はブラウザ予約キーのため禁止）
- **明示的に禁止するキー（検証エラー＋理由表示）**:
  - 修飾なし・`Shift` 単独の文字／数字／記号キー（通常文字入力破壊防止）
  - `Alt` 単独（`!modPrimary && altKey && !shiftKey` — macOS 特殊文字入力・Windows メニューキー衝突防止）
  - `PlatformMac` での `Option+Shift`（`!modPrimary && altKey && shiftKey`）および OS 予約 `Mod+H`（アプリを隠す）・`Mod+M`（最小化）
  - `Enter`, `Backspace`, `Delete`, `Escape`, `Space`, 矢印キー, `Home`, `End`, `PageUp`, `PageDown`
  - `Tab` / `Shift+Tab`（録音不可：エディタ本文では CodeMirror の `indentWithTab` による基本インデントとして常に固定維持し、エディタ外ではフォーカス移動・モーダルフォーカストラップを維持する）
  - 全プラットフォーム共通の OS／ブラウザ必須・ズーム予約操作: `Mod+C`, `Mod+V`, `Mod+X`, `Mod+A`, `Mod+W`, `Mod+T`, `Mod+N`, `Mod+R`, `Mod+Q`, `Mod+L`, `Mod+0`（`Mod+Alt+0` の標準テキストは許可）
- **複数既定キーおよび `ScIndentMore`/`ScIndentLess` の変更・無効化仕様（確定）**:
  - **`ScIndentMore` / `ScIndentLess`（`Tab` / `Shift+Tab` 固定維持）**: `Tab` / `Shift+Tab` はエディタ基本インデント（`indentWithTab`）として変更・無効化の対象外で常に維持し、カスタマイズ対象は `Mod+]` / `Mod+[` 側のみとする（ショートカット一覧モーダルでは `Tab` / `Shift+Tab` を固定キー表記として併記し、カスタム変更・無効化の対象は `Mod+]` / `Mod+[` 側であることを明示する）。
  - **その他複数既定キーを持つ 5 操作（`ScRedo`, `ScReplace` macOS, `ScFindNext`, `ScFindPrevious`, `ScStrikethrough` 標準）**: `OverrideChord k` は当該操作の既定キー群すべてを `[k]` へ置換し、`OverrideDisabled` は `[]`（全停止）とする。これにより、旧エイリアスを他操作へ自由に再割り当てでき、「旧キー非発火」の意味も一貫する。
- **重複競合の検出・解決ルール（無効化中拡張も含む完全整合）**:
  - 重複判定は **すべての標準 30 操作の現在有効なバインド ＋ すべての拡張コマンドの保存済みバインド（無効化中の拡張に保持されているバインドも含む）** を対象に行う。
  - これにより「拡張 A に割当 → 拡張 A 無効化 → 別操作へ同一キー割当 → 拡張 A 再有効化」による重複復活を構造的に防止する。
  - 衝突検出時は即上書きせずインライン警告バナーを表示する（競合元が無効中の拡張であれば「（無効中の拡張）」と併記）。
  - 「上書きする」選択時：
    - 競合元が標準操作（`TargetBuiltin`）なら、競合元を `OverrideDisabled` へ設定する（複数エイリアス既定操作の部分衝突時も二重バインド防止のため全体を無効化し、操作名を明示）。
    - 競合元が拡張コマンド（`TargetExtension`）なら、`OverrideDisabled` は保存せず **`Map.delete` でエントリ削除** する（拡張コマンドの既定状態＝未割当と一貫させる）。
  - 防御的安全網として、万一外部改変された保存データに重複があった場合でも、JS 側ディスパッチテーブル生成時は決定論的優先順位（標準 `ShortcutId` 昇順 → 拡張 `(ExtensionId, CommandId)` 昇順、先勝ち）で一意化する。

---

### 4-2. 実行性能・CodeMirror 組み込みキーマップ動的制御（JS 側設計）

#### 4-2-1. 高速 $O(1)$ ディスパッチと通常打鍵の `querySelector` 0 回化

新規純粋 JS モジュール **`src/client/web/shortcut-keymap.js`**（`scripts/test.sh` および `src/client/web/package.json` を `src/client/web/*.test.mjs` 一括実行へ更新して Node.js 単体テスト統合）へ、イベント正規化とディスパッチテーブル生成を集約します。

```text
keydown (window, capture: true)
  ├─ 1. IME 変換中 (isComposing || keyCode === 229) → 即 return
  ├─ 2. 録音モード中 (this.isRecordingShortcut === true ← O(1) 真偽値参照、querySelector 0 回)
  │     ├─ event.repeat または単独修飾キー (Control/Shift/Alt/Meta/AltGraph/CapsLock/Dead/Process)
  │     │     → 録音待機を継続して return
  │     ├─ Escape (修飾なし)
  │     │     → preventDefault(); stopPropagation(); emit({ type: "shortcutRecordCancelled" }); return
  │     └─ その他すべてのキー (Enter/Space/Tab/禁止キー/有効キー含む)
  │           → preventDefault(); stopPropagation(); (フォーカス中ボタンの誤クリック/移動を完全遮断)
  │           → normalizeKeyEvent(event, isMacPlatform):
  │               成功 → emit({ type: "shortcutKeyRecorded", chord })
  │               失敗 → emit({ type: "shortcutRecordUnsupported", rawKey: event.key || event.code })
  │           → return (ScShortcutsHelp トグル閉鎖を含め通常ショートカット完全抑止)
  ├─ 3. 非カスタマイズ固定キー (Escape 検索閉じ / 検索欄 Enter) → 既存処理
  ├─ 4. 高速フィルタ: !ctrlKey && !metaKey && !altKey && !isFunctionKey
  │     └─ ★ 通常文字打鍵はここで即 return（DOM querySelector 0 回・Map 参照すら不要）
  ├─ 5. normalizeKeyEvent(event, isMacPlatform) → chord (例: "Mod+B")
  ├─ 6. this.shortcutDispatchMap.get(chord) → O(1) ルックアップ（ヒットしなければ即 return）
  └─ 7. ヒットした操作のコンテキストガード（モーダル / サイドパネル / ModePreview / 読み取り専用 / FormatPlainText / ネイティブ入力欄）
        └─ 実行（エディタ装飾・検索・Undo/Redo・インデント等は JS 完結、保存・プレビュー切替・コマンドパレット・ヘルプ・拡張コマンドは EditorEvent 送信）
```

- **録音プロトコル（`EditorCommand` / `EditorEvent`）**:
  - `EditorCommand`:
    - `CmdSyncShortcuts !ShortcutSyncPayload`（アクティブなディスパッチ項目配列 + 動的ガード用 CodeMirror キー配列 + 最新 `placeholder :: Text`）
    - `CmdSetShortcutRecording !Bool`（JS 側 `this.isRecordingShortcut` フラグの同期）
  - `EditorEvent`:
    - `EvtRunExtensionShortcut !ExtensionId !CommandId`
    - `EvtShortcutKeyRecorded !Text`（正規化済みキー文字列。禁止キー／重複判定の正本は Haskell 側 `TamaTsuzura.Client.Shortcuts`）
    - `EvtShortcutRecordCancelled`
    - `EvtShortcutRecordUnsupported !Text`

#### 4-2-2. CodeMirror 組み込みキーマップの旧キー残留発火防止と再マウント追従

1. **管理対象操作の CodeMirror 組み込みバインド除外（OS 別プロパティ網羅）**:
   - `historyKeymap`: `binding.run === undo || binding.run === redo` および `key`/`mac`/`win`/`linux` 全プロパティの照合により、`Mod-z`・`Mod-y`・`Mod-Shift-z`・**`linux: "Ctrl-Shift-z"`** を漏れなく除外した `filteredHistoryKeymap`（`Mod-u` / `Alt-u` の選択履歴 Undo/Redo のみ維持）を使用。
   - `defaultKeymap`: `key`/`mac`/`win`/`linux` 全プロパティ照合により **`Mod-/`（`toggleComment`）・`Mod-]`・`Mod-[`・`Mod-i`** を除外した `filteredDefaultKeymap` を使用。
   - `indentWithTab`: **`Tab` / `Shift+Tab` 固定維持方針に基づき CodeMirror にそのまま残す**。`ScIndentMore` / `ScIndentLess` のカスタマイズ可能キー（既定 `Mod+]` / `Mod+[`）のみを `defaultKeymap` から除外して `handleGlobalKeyDown` 側（`inEditorDom && isEditorEditableForShortcuts()` ガード付き）へ一元化する。
   - `ScUndo`（`undo(this.view)`）も現行の `ScRedo`（`redo(this.view)`）と同様に `handleGlobalKeyDown` で一元実行（`<input>`/`<textarea>` フォーカス時は `!inNativeInput` ガードでブラウザ標準 Undo を維持）。
2. **動的 `guardKeymap` (`this.shortcutGuardCompartment = new Compartment()`)**:
   - `CmdSyncShortcuts` 受信時に、現在アクティブな全ショートカット（例: ユーザーが `Mod+D` や `Mod+U` に割り当てた場合を含む）に対応する CodeMirror キー文字列を `Prec.highest(keymap.of(...))` へ動的再構成する。
   - これにより、旧既定キーの残留発火および CodeMirror 組み込みキー（`Mod-d`, `Mod-u`, `Mod-Shift-l` 等）との二重発火を構造的に 0 件にする。
3. **`preservedMountState` 再利用時およびプレースホルダーの即時同期**:
   - `CmdSyncShortcuts` ペイロードへ最新 `placeholder` を含め、受信時に `this.shortcutGuardCompartment` と `this.placeholderCompartment` を同時に再構成（`this.currentPlaceholder` と `this.pendingSync.placeholder` も同期更新）する。
   - `mount()` で `canReusePreserved == true` により既存 `EditorState`（Undo 履歴保持）を再利用する際も、未マウント中の `CmdSyncShortcuts` 更新を反映するため、直後に `shortcutGuardCompartment` および `placeholderCompartment` の `reconfigure` を適用する。

#### 4-2-3. 拡張コマンド実行経路と `App.hs` 連携

- `CmdSyncShortcuts` に含める拡張コマンドバインドは **`enabledExtensions` に含まれ、かつ `extensionCatalog` に実在するコマンドのみ** とし、各エントリへ `markdownOnly :: Bool` を付与する。
- JS 側で拡張コマンドキーに一致した際は、`inEditorDom && isEditorEditableForShortcuts()` および `!markdownOnly || isMarkdownFormatActive()` を満たすときのみ `flushPendingBodySync()` 後に `EvtRunExtensionShortcut extId cmdId` を通知する。
- `App.hs` 側では：
  - **`requiresPendingBodyFlush`** に `EditorEventReceived EvtRunExtensionShortcut{}` を追加し、既存 `RunExtensionCommand{}` と同等の 180ms 未同期本文同期回収を保証する。
  - **`mayAffectPreview`** ではショートカットモーダル／録音／設定変更系アクションを `False` 扱いとし、数 MB 文書編集中の不要な Markdown プレビュー再描画を防止する。
  - `EvtRunExtensionShortcut` 受信時は既存の `RunExtensionCommand extId cmdId` 実行経路へ合流し、読み取り専用・実行中ロック・有効化確認・フォーマット確認・カーソル/選択位置維持・ローカルドラフト同期を一貫適用する。

---

### 4-3. ローカル保存先の比較・選定とマルチタブ／競合防御

| 比較項目 | 案 A: 既存 IndexedDB `user_ext_prefs` へ後方互換フィールド追加（**推奨**） | 案 B: `localStorage`（ブラウザ単位） | 案 C: IndexedDB 新規ストア（`DB_VERSION = 6`） |
| --- | --- | --- | --- |
| **アカウント分離** | **○**（`ownerId` キーで完全分離） | ×（別アカウントへ漏洩、または平文ユーザー ID 残留） | **○**（`ownerId` キー） |
| **スキーマ移行リスク** | **なし**（`DB_VERSION = 5` 維持、旧レコード後方互換） | なし | あり（`DB_VERSION` 昇格＋移行テスト増） |
| **拡張設定との整合** | **◎**（`enabledExtensions`・`extensionParams` と同一レコード管理） | △（保存層が分断） | ○ |
| **追加 JSFFI / サイズ増** | **最小**（既存 `putUserExtPrefs`/`loadUserExtPrefs` 再利用、新規 FFI 0 本） | 中（新規 read/write FFI 追加） | 中（新規ストア・FFI 追加） |
| **起動時同期性** | 非同期（ログイン後読込 → `CmdSyncShortcuts` 反映。ログイン画面ではショートカット無効・CSS 非依存のため実害なし） | 同期 | 非同期 |
| **マルチタブ同期** | 既存 `BroadcastChannel` (`TabSyncEvent`) へ `TabUserPrefsUpdated !UserId` を 1 種追加で即時同期 | `storage` イベント | `BroadcastChannel` |

- **採用方針**: **案 A（既存 IndexedDB `user_ext_prefs` レコードへ任意フィールド `"customShortcuts"` を追加）**。
  - JSON 形式例（`user_ext_prefs` レコード内）:
    ```json
    {
      "ownerId": "user-123",
      "enabledExtensions": ["trim-trailing-spaces", "markdown-formatter", "ruby-tools"],
      "extensionParams": { ... },
      "customShortcuts": {
        "builtin:bold": "Mod+Shift+B",
        "builtin:bouten": null,
        "ext:markdown-formatter/format-markdown": "Mod+Shift+M"
      }
    }
    ```
    （標準操作の値 `null` = `OverrideDisabled`、文字列 = `OverrideChord`、キー不在 = 既定値。拡張コマンドの未割当・解除時はエントリ自体を出力しない。）
- **防御的 JSON デコード（既存拡張設定の巻き込み防止）**:
  - `OfflineSync.hs` の `UserExtPrefsRecord` では `"customShortcuts"` を厳格な `Map Text (Maybe Text)` ではなく **`Maybe Aeson.Value`** として取得する。
  - `Just (Aeson.Object obj)` の場合のみ各キー・値を個別に検査し、構文・ターゲット形式・キー表現・拡張ターゲットへの `null` の妥当性を `OfflineSync` 側で検証して不正エントリのみ安全に破棄する。さらにプラットフォーム依存の禁止キーおよび未知拡張コマンドのサニタイズは、現行 `enabledExtensions` / `extensionParams` と同様に `App.hs` の `UserExtensionPrefsLoaded` 側（`shortcutPlatform` / `extensionCatalog` を保持）で実施する。これにより `"customShortcuts"` の部分破損で `enabledExtensions` / `extensionParams` まで失われる事故を構造的に防ぎ、モジュール責務も分離する。
- **マルチタブ上書き消失・非同期ロード競合防御および同期ポイント**:
  - `UserExtensionPrefs` は `enabledIds` / `commandParams` / `customShortcuts` の 3 フィールドを持ち、**全書き込み箇所（`UpdateExtensionParam`・`ToggleExtensionEnabled`・ショートカット変更／無効化／リセット）を共通ヘルパへ統一**して 3 フィールドすべてを保存し、同時に `broadcastTabEvent (TabUserPrefsUpdated uid)` を配信する。
  - `ClientState` に `userPrefsMutationSeq :: !Int` を導入し、ローカル書き込みが先行した後に遅延到着した古い `UserExtensionPrefsLoaded` で最新ローカル変更が巻き戻されるレースを防止する（他タブの `TabUserPrefsUpdated uid` 受信時は最新シーケンスで再読込する）。
  - `CmdSyncShortcuts` 再同期ポイント: `UserExtensionPrefsLoaded` 完了時、`ToggleExtensionEnabled` 変更時、ショートカット変更／無効化／個別・一括リセット時、ログアウト・セッション失効（背景 401）・アカウント切替・`resetWorkspaceForOfflineCached` 時のすべてで実行し、未認証状態では必ず既定キーマップかつ録音フラグ `False` へ戻す。

---

### 4-4. UI 統合設計（既存ショートカット一覧モーダル・録音協調・モバイル非圧迫）

1. **閲覧ファーストのモーダル統合 (`viewShortcutsHelpModal`)**:
   - モーダルを開いた直後は現行と同じ見やすい 2 列一覧を表示する（カスタム変更済み項目には控えめな `変更済み` バッジ、無効化項目には `無効` 表示）。
   - ヘッダに `カスタマイズ` トグルボタン（編集モード時またはカスタム 1 件以上あるとき `すべて既定に戻す` ボタン）を配置する。
   - **モバイル非圧迫方針**:
     - ヘッダ・ツールバー・表示設定バーにはボタンを追加しない。
     - 狭幅かつタッチ主体の環境（**`state.isNarrowViewport && state.hasCoarsePointer`**）では編集モード切替ボタンを非表示として閲覧専用一覧を維持し、PC ブラウザや物理キーボード環境（非粗ポインタまたは広幅）では編集モードを利用可能にする。
2. **編集モード・キー録音 UX・モーダル二段構え協調**:
   - 各操作行に `変更`（録音開始）・`無効化`（標準操作で現在有効なとき、または拡張コマンドで割当済みのときの `解除`）・`戻す`（標準操作で既定と異なるとき）の軽量ボタンを配置する。
   - 既存 5 カテゴリの下に **「拡張コマンド」セクション** を追加し、同梱拡張の各コマンド（無効化中の拡張には「拡張が無効」の補足表示）へ任意キーを割り当て可能にする。
   - 録音開始時は対象行に `data-shortcut-recording="true"` を付与し、`CmdSetShortcutRecording True` を送信して「キーを押してください… (`Esc` でキャンセル)」を表示する。
   - `editor-entry.js` の `window` capture リスナーが `this.isRecordingShortcut === true` でキーを捕捉し、`Escape` キャンセルおよび非サポート／禁止キー含め `preventDefault()` + `stopPropagation()` で処理する。加えて **`browser-bridge.js`（L371）のモーダル `keydown` リスナー側でも `backdrop.querySelector('[data-shortcut-recording="true"]')` が存在するときは `Escape` 閉鎖・`Tab` フォーカストラップをスキップ**する二段構えとする。
3. **復帰導線と空キー表記フォールバック**:
   - **`ScShortcutsHelp` 無効化時の復帰保証**: ヘッダ内メニュー `≡` の「ショートカット」ボタンは常にアクセス可能であり、そこからモーダルを再オープンして個別リセット／すべて既定に戻すを実行できる。
   - **ボタン `title` ツールチップ**: `formatTitleWithShortcut` をカスタムマップ対応版へ拡張し、対象操作が無効化されている場合は `"保存 ()"` のような空括弧を出さずベースラベル `"保存"` のみを返す（`aria-label` とボタン表示テキストは一切変更しない）。
   - **エディタプレースホルダー**: `formatEditorPlaceholder` は `ScSave`・`ScFind`・`ScShortcutsHelp` のうち有効な操作のキー案内だけを組み立て、3 つすべて無効化されている場合は入力促し文言のみへ安全にフォールバックする。
   - **コマンドパレット**: `viewCommandPaletteModal` の各コマンド行に、割り当て済みカスタムショートカットがある場合のみ `<kbd class="tt-kbd">` を表示する。

---

## 5. 想定リスクと緩和策

| リスク | 発生時の影響 | 緩和策 |
| --- | --- | --- |
| ブラウザ予約キー（`Ctrl+Shift+P` や macOS `Cmd+[` 等）へカスタム割当しても一部ブラウザで奪われる | ユーザーが設定したのに動かない | 致命的予約キー（`Mod+W`/`T`/`N`/`R`/`Q`/`L`/`C`/`V`/`X`/`A`/`0`、macOS `Mod+H`/`Mod+M`、`F1`/`F5`/`F11`/`F12`）は禁止リストで事前拒否。ブラウザ依存で奪われ得るキーは既存どおりモーダル下部注記＋`BROWSER_COMPATIBILITY.md` で案内。 |
| 複数タブで片方が拡張設定またはショートカットを変更した際、他タブで古い状態のまま上書き消失する | 設定消失・操作不整合 | 全書き込みを 3 フィールド一括保存＋`BroadcastChannel` (`TabUserPrefsUpdated`) へ統一し、`userPrefsMutationSeq` で非同期ロード競合も防御。 |
| 過去リビジョンや不正 JSON が IndexedDB `user_ext_prefs` に残った場合 | 起動時エラー・拡張設定消失 | `"customShortcuts"` を `Maybe Aeson.Value` で防御的デコードし、不正エントリのみ破棄して `enabledExtensions` / `extensionParams` を保護。 |
| 録音モードのまま別操作（モーダル外クリック・ログアウト・`popstate` 等）でモーダルが閉じた場合 | 録音状態フラグが残留し通常ショートカットが効かなくなる | `CloseShortcutsModal` およびモーダル閉鎖を伴う全遷移で録音状態・競合確認状態を必ず `Nothing` へリセットし、`CmdSetShortcutRecording False` を送信することを単体テストで保証。 |

---

## 6. Phase 1 確定結果（Go/No-Go 合意記録）

ユーザーとの確認により、以下のとおり確定しました（Phase 1 完了 → Phase 2 着手）：

1. **Go/No-Go 判定**: **Go（採用確定）** — 本設計書のアーキテクチャおよび第 3 節の定量・定性基準に従い Phase 2 以降の実装へ進む。
2. **`ScIndentMore` / `ScIndentLess`（`Tab` / `Shift+Tab`）の扱い**: **案 2（`Tab` 固定維持）を採用** — `Tab` / `Shift+Tab` はエディタ基本インデント（`indentWithTab`）として常に維持し、カスタマイズ対象は `Mod+]` / `Mod+[` 側のみとする。
