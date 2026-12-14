{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE ScopedTypeVariables   #-}
{-# LANGUAGE StandaloneDeriving    #-}
{-# LANGUAGE TupleSections         #-}

-- | 文書クイックスイッチャーおよび拡張コマンドパレットの純粋データモデル・
-- マルチトークン／ファジー検索スコア算出・MRU (最近使用順) ランキングコア。
-- UI・DOM・I/O から完全に分離しており、単体テストおよび QuickCheck で直接検証できる。
module TamaTsuzura.Client.QuickPalette
    ( -- * パレットモード・コマンド識別子・UI 状態型
      PaletteMode(..)
    , EffectivePaletteInput(..)
    , resolveEffectivePaletteInput
    , parseGoToLineNumber
    , AppCommandCategory(..)
    , AppCommandId(..)
    , MacroBasicCommand(..)
    , macroBasicCommandKey
    , PaletteCommandKey(..)
    , PaletteUiState(..)
    , initialPaletteUiState
    , maxRecentDocuments
    , maxRecentCommands
      -- * 候補アイテム型
    , QuickDocCandidate(..)
    , QuickCommandCandidate(..)
    , QuickHeadingCandidate(..)
      -- * クエリ正規化・ファジーマッチング・スコア算出・一致ハイライト
    , tokenizePaletteQuery
    , matchFuzzyToken
    , scoreMultiFieldQuery
    , highlightPaletteText
      -- * MRU リスト管理
    , recordMruItem
    , removeMruItem
    , renameMruItem
    , mruRankBonus
      -- * 文書統合・ランキング・キーボード選択カーソル制御
    , mergeQuickDocSummaries
    , rankQuickDocCandidates
    , rankQuickDocCandidatesWithServerMatches
    , rankQuickCommandCandidates
    , rankQuickHeadingCandidates
    , clampActiveIndex
    , moveActiveIndex
    ) where

import qualified Data.Char                    as Char
import           Data.List                    (sortOn)
import           Data.Map.Strict              (Map)
import qualified Data.Map.Strict              as Map
import           Data.Maybe                   (isNothing, mapMaybe)
import           Data.Ord                     (Down(..))
import           Data.Set                     (Set)
import qualified Data.Set                     as Set
import           Data.Text                    (Text)
import qualified Data.Text                    as Txt
import           Data.Time.Clock              (UTCTime)
import           TamaTsuzura.Client.Macro     (MacroSlotId)
import           TamaTsuzura.Client.Markdown  (OutlineHeading(..))
import           TamaTsuzura.Client.Shortcuts (ShortcutId)
import           TamaTsuzura.Common.Document  (DocumentId, DocumentSummary(..), tagSetToList)
import           TamaTsuzura.Common.Template  (TemplateId)
import           TamaTsuzura.Common.Text      (ToText(..))
import           TamaTsuzura.ExtensionApi     (CommandId, ExtensionId)

-- | 統合パレットモーダルの表示モード。
data PaletteMode
    = PaletteModeCommands
      -- ^ コマンドパレット (アプリ操作・同梱拡張コマンド・マクロ操作・個別マクロスロット)
    | PaletteModeQuickSwitcher
      -- ^ 文書クイックスイッチャー (タイトル・フォルダ・タグの複数語／ファジー検索＋MRU 切替)
    deriving (Eq, Ord, Enum, Bounded)

-- | パレット入力欄の先頭プレフィックス (@>@ / @\@@ / @:@、全角記号含む) を解釈した実効モード。
data EffectivePaletteInput
    = PaletteInputDocs !Text
      -- ^ 文書クイックスイッチャー検索 (クエリ本文)
    | PaletteInputCommands !Text
      -- ^ コマンドパレット検索 (クエリ本文)
    | PaletteInputHeadings !Text
      -- ^ @\@@ プレフィックス: 現在文書の見出しジャンプ (絞り込みクエリ)
    | PaletteInputGoToLine !Text !(Maybe Int)
      -- ^ @:@ プレフィックス: 行番号ジャンプ (入力テキスト, 1 始まり正整数パース結果)
    deriving (Eq)

-- | パレット現在タブ ('PaletteMode') と入力文字列から実効入力モードとクエリ本文を解決する。
-- 先頭の @>@ / @＞@ はコマンド、@\@@ / @＠@ は見出しジャンプ、@:@ / @：@ は行番号ジャンプへ即時切替する。
resolveEffectivePaletteInput :: PaletteMode -> Text -> EffectivePaletteInput
resolveEffectivePaletteInput baseMode rawQuery =
    let trimmedStart :: Text
        trimmedStart = Txt.stripStart rawQuery
    in  case Txt.uncons trimmedStart of
            Just (c, rest)
                | c == '>' || c == '\xFF1E' ->
                    PaletteInputCommands (Txt.stripStart rest)
                | c == '@' || c == '\xFF20' ->
                    PaletteInputHeadings (Txt.stripStart rest)
                | c == ':' || c == '\xFF1A' ->
                    let rawLinePart :: Text
                        rawLinePart = Txt.strip rest
                    in  PaletteInputGoToLine rawLinePart (parseGoToLineNumber rawLinePart)
            _ -> case baseMode of
                PaletteModeQuickSwitcher -> PaletteInputDocs rawQuery
                PaletteModeCommands      -> PaletteInputCommands rawQuery

-- | 行ジャンプ入力文字列（半角・全角数字、前後空白許容）から 1 始まりの正の行番号を安全にパースする。
-- 空欄・非数字・0 以下は 'Nothing' を返し、過大な桁数は 10,000,000 に飽和クランプしてオーバーフローを防ぐ。
parseGoToLineNumber :: Text -> Maybe Int
parseGoToLineNumber raw =
    let cleaned :: Text
        cleaned = Txt.strip raw

        maxParsedLine :: Int
        maxParsedLine = 10000000

        digitVal :: Char -> Maybe Int
        digitVal ch
            | Char.isDigit ch                  = Just (Char.ord ch - Char.ord '0')
            | ch >= '\xFF10' && ch <= '\xFF19' = Just (Char.ord ch - Char.ord '\xFF10')
            | otherwise                        = Nothing

        step :: Maybe Int -> Char -> Maybe Int
        step Nothing _ = Nothing
        step (Just !acc) ch = case digitVal ch of
            Nothing -> Nothing
            Just d  -> Just (min maxParsedLine (acc * 10 + d))
    in  if Txt.null cleaned
            then Nothing
            else case Txt.foldl' step (Just 0) cleaned of
                Just n | n >= 1 -> Just n
                _               -> Nothing

-- | 拡張コマンドパレットの操作カテゴリ。
data AppCommandCategory
    = PalCatDocument
      -- ^ 文書操作 (新規作成・保存・クイック切替・ゴミ箱・入出力・印刷)
    | PalCatEditor
      -- ^ 編集・検索・折りたたみ・整理・履歴パネル
    | PalCatView
      -- ^ 表示モード・アウトライン・Zen・縦書き・サイドバー・テーマ／密度
    | PalCatSyncAccount
      -- ^ 手動同期・ショートカット・アカウント・バージョン情報
    | PalCatExtension
      -- ^ 同梱 Haskell 拡張コマンド
    | PalCatMacro
      -- ^ キーボードマクロ基本操作・個別マクロスロット実行
    deriving (Eq, Ord, Enum, Bounded)

-- | コマンドパレットから直接実行できるアプリ主要操作の型安全識別子。
data AppCommandId
    = AppCmdNewDocument
      -- ^ 新規文書を作成
    | AppCmdOpenTemplateModal
      -- ^ テンプレートから新規作成・管理モーダルを開く (M66 Phase 3)
    | AppCmdSaveDocument
      -- ^ 現在の文書を保存
    | AppCmdOpenDiffBeforeSave
      -- ^ 保存前の未保存変更差分モーダルを開く
    | AppCmdOpenQuickSwitcher
      -- ^ 文書クイックスイッチャーを開く
    | AppCmdTogglePinDocument
      -- ^ 現在の文書のピン留めを切り替え
    | AppCmdDuplicateDocument
      -- ^ 現在の文書を複製
    | AppCmdMoveToTrash
      -- ^ 現在の文書をゴミ箱へ移動
    | AppCmdExportOriginal
      -- ^ 原本エクスポート
    | AppCmdOpenExportModal
      -- ^ 形式変換出力モーダルを開く
    | AppCmdImportDocument
      -- ^ ローカルファイルからインポート
    | AppCmdOpenBackupZipModal
      -- ^ バックアップ復元・フォルダ階層 ZIP 一括出力モーダルを開く
    | AppCmdOpenDraftCenter
      -- ^ 全フォルダ横断ドラフトセンターモーダルを開く (M68 Phase 2)
    | AppCmdPrintDocument
      -- ^ 現在の文書を印刷 (ブラウザ印刷ダイアログ起動)
    | AppCmdToggleSearch
      -- ^ 文書内検索を開く
    | AppCmdToggleReplace
      -- ^ 検索と置換を開く
    | AppCmdGoToLine
      -- ^ 指定行へジャンプ (パレット : モード)
    | AppCmdToggleMetadata
      -- ^ 整理パネル (フォルダ・タグ) を開閉
    | AppCmdToggleHistory
      -- ^ リビジョン履歴パネルを開閉
    | AppCmdToggleExtensions
      -- ^ 拡張機能管理パネルを開閉
    | AppCmdToggleOutline
      -- ^ ライブアウトラインパネルを開閉
    | AppCmdFoldAll
      -- ^ 見出し・コードブロックをすべて折りたたむ
    | AppCmdUnfoldAll
      -- ^ 折りたたみをすべて展開する
    | AppCmdToggleTaskDone
      -- ^ 選択中のタスクリスト完了状態 (@[ ]@ ↔ @[x]@) を切り替え (M67 Phase 2)
    | AppCmdInsertTable
      -- ^ Markdown テーブル雛形を挿入 (M67 Phase 2)
    | AppCmdTableAddRow
      -- ^ テーブルの下に行を追加 (M67 Phase 2)
    | AppCmdTableDeleteRow
      -- ^ テーブルの現在行を削除 (M67 Phase 2)
    | AppCmdTableAddColumn
      -- ^ テーブルの右に列を追加 (M67 Phase 2)
    | AppCmdTableDeleteColumn
      -- ^ テーブルの現在列を削除 (M67 Phase 2)
    | AppCmdRenumberOrderedList
      -- ^ 番号付きリストを連番に振り直す (M67 Phase 2)
    | AppCmdModeEdit
      -- ^ 表示モード: 編集
    | AppCmdModeSplit
      -- ^ 表示モード: 分割
    | AppCmdModePreview
      -- ^ 表示モード: プレビュー
    | AppCmdToggleVerticalPreview
      -- ^ 縦書き／横書きプレビュー切替
    | AppCmdToggleZenMode
      -- ^ 集中（Zen）モード切替
    | AppCmdToggleDesktopSidebar
      -- ^ デスクトップサイドバーの折りたたみ／展開
    | AppCmdCycleTheme
      -- ^ 配色テーマを切替 (自動 → ライト → ダーク → セピア → ハイコントラスト)
    | AppCmdCycleLocale
      -- ^ UI 表示言語を切替 (自動 → 日本語 → English) (M70 Phase 3)
    | AppCmdCycleLayoutDensity
      -- ^ レイアウト密度を切替 (自動 → 標準 → コンパクト)
    | AppCmdToggleDisplaySettings
      -- ^ 表示設定パネルを開閉
    | AppCmdSyncNow
      -- ^ 未同期の変更を今すぐ同期
    | AppCmdOpenShortcutsHelp
      -- ^ ショートカット一覧を表示
    | AppCmdOpenAccountSettings
      -- ^ アカウント設定を開く
    | AppCmdOpenDocumentShare
      -- ^ 現在の文書の公開共有リンク管理を開く (M71 Phase 3)
    | AppCmdOpenVersionInfo
      -- ^ バージョン情報を表示
    deriving (Eq, Ord, Enum, Bounded)

-- | コマンドパレットから起動するマクロ基本操作 (4 種) の型安全識別子。
data MacroBasicCommand
    = MacroBasicToggleRecord
      -- ^ マクロ録画開始／停止
    | MacroBasicPlayActive
      -- ^ アクティブマクロ 1 回再生
    | MacroBasicPlayRepeat
      -- ^ マクロ回数指定／末尾まで再生モーダル
    | MacroBasicOpenManager
      -- ^ マクロ管理モーダル
    deriving (Eq, Ord, Enum, Bounded)

-- | 'MacroBasicCommand' に対応する MRU 追跡用 'PaletteCommandKey' を返す。
macroBasicCommandKey :: MacroBasicCommand -> PaletteCommandKey
macroBasicCommandKey MacroBasicToggleRecord = PalKeyMacroToggleRecord
macroBasicCommandKey MacroBasicPlayActive   = PalKeyMacroPlayActive
macroBasicCommandKey MacroBasicPlayRepeat   = PalKeyMacroPlayRepeat
macroBasicCommandKey MacroBasicOpenManager  = PalKeyMacroOpenManager

-- | コマンド MRU 優先表示のための一意なコマンド識別キー。
data PaletteCommandKey
    = PalKeyApp !AppCommandId
      -- ^ アプリ標準操作
    | PalKeyExt !ExtensionId !CommandId
      -- ^ 同梱拡張コマンド
    | PalKeyMacroToggleRecord
      -- ^ マクロ録画開始／停止
    | PalKeyMacroPlayActive
      -- ^ アクティブマクロ 1 回再生
    | PalKeyMacroPlayRepeat
      -- ^ マクロ回数指定／末尾まで再生モーダル
    | PalKeyMacroOpenManager
      -- ^ マクロ管理モーダル
    | PalKeyMacroRunSlot !MacroSlotId
      -- ^ 個別マクロスロットの直接 1 回再生
    | PalKeyTemplateCreate !TemplateId
      -- ^ 指定文書テンプレートからの直接新規作成 (M66 Phase 3)
    deriving (Eq, Ord)

-- | クイックスイッチャーおよびコマンドパレットの共有 UI・MRU 状態。
data PaletteUiState = PaletteUiState
    { paletteOpen        :: !Bool
      -- ^ モーダルが開いているか
    , paletteMode        :: !PaletteMode
      -- ^ 現在のパレットモード (コマンド / 文書クイックスイッチャー)
    , paletteQuery       :: !Text
      -- ^ 検索入力文字列
    , paletteActiveIndex :: !Int
      -- ^ キーボード選択中の候補インデックス (0 始まり)
    , recentDocIds       :: ![DocumentId]
      -- ^ 最近開いた文書 ID リスト (先頭が最新、最大 'maxRecentDocuments' 件)
    , recentCmdKeys      :: ![PaletteCommandKey]
      -- ^ 最近実行したコマンドキーリスト (先頭が最新、最大 'maxRecentCommands' 件)
    } deriving (Eq)

-- | 文書 MRU リストの最大保持件数。
maxRecentDocuments :: Int
maxRecentDocuments = 32

-- | コマンド MRU リストの最大保持件数。
maxRecentCommands :: Int
maxRecentCommands = 32

-- | 初期状態の 'PaletteUiState'。
initialPaletteUiState :: PaletteUiState
initialPaletteUiState = PaletteUiState
    { paletteOpen        = False
    , paletteMode        = PaletteModeCommands
    , paletteQuery       = ""
    , paletteActiveIndex = 0
    , recentDocIds       = []
    , recentCmdKeys      = []
    }

-- | 文書クイックスイッチャーの 1 候補データ。
data QuickDocCandidate = QuickDocCandidate
    { summary   :: !DocumentSummary
      -- ^ 文書サマリ (タイトル・フォルダ・タグ・更新日時等)
    , isCurrent :: !Bool
      -- ^ 現在エディタで開いている文書か
    , isRecent  :: !Bool
      -- ^ 最近開いた文書 (MRU) に含まれるか
    , isCached  :: !Bool
      -- ^ オフラインキャッシュ済みか
    } deriving (Eq)

-- | コマンドパレットの 1 候補データ (実行アクション型 @a@ でパラメータ化)。
data QuickCommandCandidate a = QuickCommandCandidate
    { key          :: !PaletteCommandKey
      -- ^ MRU 追跡用の一意キー
    , category     :: !AppCommandCategory
      -- ^ 操作カテゴリ
    , categoryName :: !Text
      -- ^ 表示・検索用のローカライズ済みカテゴリ名
    , label        :: !Text
      -- ^ 表示用の操作タイトル
    , description  :: !Text
      -- ^ 補足説明テキスト
    , keywords     :: ![Text]
      -- ^ 検索補助キーワード (英語別名・同義語・拡張名等)
    , shortcutId   :: !(Maybe ShortcutId)
      -- ^ 紐づく標準ショートカット ID (あればキートップ表示に使用)
    , isDisabled   :: !Bool
      -- ^ 現在コンテキストで実行不可か
    , isRecent     :: !Bool
      -- ^ 最近使用したコマンド (MRU) に含まれるか
    , action       :: !a
      -- ^ 選択時に送出するアクション
    } deriving (Eq)

-- | パレット @\@@ 見出しジャンプモードの 1 候補データ。
data QuickHeadingCandidate = QuickHeadingCandidate
    { heading  :: !OutlineHeading
      -- ^ 見出し情報 (レベル・タイトル・アンカー ID・1 始まりソース行番号)
    , isActive :: !Bool
      -- ^ 現在カーソル行が属するアクティブ見出しか
    } deriving (Eq)

-- | クエリ文字列を小文字化し、半角空白および全角スペース (@'　'@) で複数語トークンへ分割する。
tokenizePaletteQuery :: Text -> [Text]
tokenizePaletteQuery raw =
    filter (not . Txt.null) (Txt.split isQuerySep (Txt.toLower (Txt.strip raw)))
  where
    isQuerySep :: Char -> Bool
    isQuerySep c = Char.isSpace c || c == '\x3000'

-- | 単一の正規化済みトークン @tok@ が候補文字列 @rawField@ に一致するかを判定し、
-- 一致強度を表す非負のスコアを返す（空トークン時は @Just 0@、非一致時は 'Nothing'）。
--
-- スコア階層 (互いに厳密に非重複):
-- 1. 完全一致: 1200
-- 2. 前方一致: 820〜900 (短い候補ほど高評価)
-- 3. 語頭／区切り直後の部分一致: 650〜750 (先頭に近いほど高評価)
-- 4. 連続部分一致: 480〜598 (先頭に近いほど高評価)
-- 5. 順序保持ファジー一致 (2 文字以上): 50〜390 (連続一致・語頭一致を加点、ギャップを減点)
matchFuzzyToken :: Text -> Text -> Maybe Int
matchFuzzyToken rawTok rawField
    | Txt.null tok   = Just 0
    | Txt.null field = Nothing
    | field == tok   = Just 1200
    | tok `Txt.isPrefixOf` field =
        let extraLen :: Int
            extraLen = max 0 (Txt.length field - Txt.length tok)
        in  Just (900 - min 80 extraLen)
    | otherwise = case Txt.breakOnAll tok field of
        hits@(_ : _) ->
            let scoreHit :: (Text, Text) -> Int
                scoreHit (before, _) =
                    let pos :: Int
                        pos = Txt.length before
                        atBoundary :: Bool
                        atBoundary = case Txt.unsnoc before of
                            Nothing      -> True
                            Just (_, ch) -> isTokenBoundaryChar ch
                    in  if atBoundary
                            then 750 - min 100 pos
                            else 600 - min 120 (pos * 2)
            in  case map scoreHit hits of
                    []          -> Nothing
                    (s0 : rest) -> Just (foldl' max s0 rest)
        []
            | Txt.length tok >= 2 -> scoreSubsequence tok field
            | otherwise           -> Nothing
  where
    tok :: Text
    tok = Txt.toLower rawTok

    field :: Text
    field = Txt.toLower rawField

    isTokenBoundaryChar :: Char -> Bool
    isTokenBoundaryChar c =
        Char.isSpace c
            || c `elem` ("/-_.:()[]{}（）「」【】・、" :: String)

    -- | 線形時間 O(|tok| + |field|)・定数空間の順序保持ファジーマッチ。
    scoreSubsequence :: Text -> Text -> Maybe Int
    scoreSubsequence = go True False False 0 0 0
      where
        go :: Bool -> Bool -> Bool -> Int -> Int -> Int -> Text -> Text -> Maybe Int
        go !_ !_ !_ !accScore !_ !_ remNeedle _
            | Txt.null remNeedle = Just (max 50 (min 390 accScore))
        go !_ !_ !_ !_ !_ !_ _ remHay
            | Txt.null remHay = Nothing
        go !isBoundary !hasStarted !prevMatched !accScore !leadPenalty !gapCount remNeedle remHay =
            case (Txt.uncons remNeedle, Txt.uncons remHay) of
                (Just (nc, nextNeedle), Just (hc, nextHay))
                    | nc == hc ->
                        let streakBonus :: Int
                            streakBonus = if prevMatched then 35 else 0
                            boundaryBonus :: Int
                            boundaryBonus = if isBoundary then 25 else 0
                            gapPenalty :: Int
                            gapPenalty = min 80 (gapCount * 4)
                            startPenalty :: Int
                            startPenalty = if hasStarted then 0 else min 35 (leadPenalty * 2)
                            basePoint :: Int
                            basePoint = max 10 (45 + streakBonus + boundaryBonus - gapPenalty - startPenalty)
                            nextAcc :: Int
                            nextAcc = accScore + basePoint
                        in  go (isTokenBoundaryChar hc) True True nextAcc 0 0 nextNeedle nextHay
                    | otherwise ->
                        let nextLead :: Int
                            nextLead = if hasStarted then leadPenalty else leadPenalty + 1
                            nextGap :: Int
                            nextGap = if hasStarted then gapCount + 1 else gapCount
                        in  go (isTokenBoundaryChar hc) hasStarted False accScore nextLead nextGap remNeedle nextHay
                _ -> Nothing

-- | 重み付き複数フィールド @[(重み, フィールド値)]@ に対し、全クエリトークンが
-- いずれかのフィールドへ一致する (AND 検索) 場合の合計スコアを返す。
-- クエリが空の場合は @Just 0@ を返す。
scoreMultiFieldQuery :: [Text] -> [(Int, Text)] -> Maybe Int
scoreMultiFieldQuery [] _ = Just 0
scoreMultiFieldQuery tokens fields =
    go 0 tokens
  where
    go :: Int -> [Text] -> Maybe Int
    go !total [] = Just total
    go !total (tok : rest) =
        case bestTokenScore tok of
            Nothing -> Nothing
            Just s  -> go (total + s) rest

    bestTokenScore :: Text -> Maybe Int
    bestTokenScore tok =
        case mapMaybe scoreField fields of
            []          -> Nothing
            (s0 : rest) -> Just (foldl' max s0 rest)
      where
        scoreField :: (Int, Text) -> Maybe Int
        scoreField (weight, val)
            | weight <= 0 || Txt.null val = Nothing
            | otherwise                   = (* weight) <$> matchFuzzyToken tok val

-- | パレット候補テキスト (@rawTxt@) のうちクエリトークン群 (@rawTokens@) に一致した文字区間を
-- @(ハイライト対象か, テキスト片)@ の非空連続セグメント列へ分割する。
-- @Txt.map Char.toLower@ の 1 文字対 1 文字写像を用いるため、結合時は常に元の @rawTxt@ と厳密一致する。
highlightPaletteText :: [Text] -> Text -> [(Bool, Text)]
highlightPaletteText rawTokens rawTxt
    | Txt.null rawTxt  = []
    | null cleanTokens = [(False, rawTxt)]
    | otherwise =
        let lowerHay :: Text
            lowerHay = Txt.map Char.toLower rawTxt

            hitIndices :: Set Int
            hitIndices = foldl' (\ acc tok -> Set.union acc (matchTokenIndices tok lowerHay)) Set.empty cleanTokens
        in  if Set.null hitIndices
                then [(False, rawTxt)]
                else groupIndexedRuns hitIndices rawTxt
  where
    cleanTokens :: [Text]
    cleanTokens = filter (not . Txt.null) (map (Txt.map Char.toLower) rawTokens)

    matchTokenIndices :: Text -> Text -> Set Int
    matchTokenIndices tok lowerHay =
        case Txt.breakOnAll tok lowerHay of
            ((before, _) : _) ->
                let startIdx :: Int
                    startIdx = Txt.length before
                    tokLen :: Int
                    tokLen = Txt.length tok
                in  Set.fromList [startIdx .. startIdx + tokLen - 1]
            []
                | Txt.length tok >= 2 -> greedySubseqIndices 0 tok lowerHay Set.empty
                | otherwise           -> Set.empty

    greedySubseqIndices :: Int -> Text -> Text -> Set Int -> Set Int
    greedySubseqIndices !idx remNeedle remHay !acc =
        case (Txt.uncons remNeedle, Txt.uncons remHay) of
            (Nothing, _) -> acc
            (_, Nothing) -> Set.empty
            (Just (nc, nextNeedle), Just (hc, nextHay))
                | nc == hc  -> greedySubseqIndices (idx + 1) nextNeedle nextHay (Set.insert idx acc)
                | otherwise -> greedySubseqIndices (idx + 1) remNeedle nextHay acc

    groupIndexedRuns :: Set Int -> Text -> [(Bool, Text)]
    groupIndexedRuns hitSet txt =
        let indexed :: [(Int, Char)]
            indexed = zip [0 ..] (Txt.unpack txt)

            go :: [(Int, Char)] -> [(Bool, Text)]
            go [] = []
            go ((i0, c0) : rest) =
                let flag0 :: Bool
                    flag0 = Set.member i0 hitSet
                    (same, remaining) = span (\ (i, _) -> Set.member i hitSet == flag0) rest
                in  (flag0, Txt.pack (c0 : map snd same)) : go remaining
        in  go indexed

-- | MRU リストの先頭へ要素を記録し、重複を除去したうえで最大 @maxLen@ 件に収める。
recordMruItem :: Eq a => Int -> a -> [a] -> [a]
recordMruItem maxLen item existing
    | maxLen <= 0 = []
    | otherwise   = take maxLen (item : filter (/= item) existing)

-- | MRU リストから指定要素を削除する。
removeMruItem :: Eq a => a -> [a] -> [a]
removeMruItem target = filter (/= target)

-- | オフライン作成文書の ID 昇格 (@local-*@ → サーバ ID) 時に MRU リストの要素を付け替える。
-- 付け替え先 ID が既に存在する場合は最上位の位置を優先して重複を除去する。
renameMruItem :: Eq a => a -> a -> [a] -> [a]
renameMruItem oldId newId
    | oldId == newId = id
    | otherwise      = dedupePreserveOrder . map (\ x -> if x == oldId then newId else x)
  where
    dedupePreserveOrder :: Eq b => [b] -> [b]
    dedupePreserveOrder []       = []
    dedupePreserveOrder (x : xs) = x : dedupePreserveOrder (filter (/= x) xs)

-- | MRU リスト内の順位に応じた優先ボーナス点を返す (先頭 400 点、以降 12 点刻みで減衰、未登録は 0 点)。
mruRankBonus :: forall a. Eq a => [a] -> a -> Int
mruRankBonus mruList target =
    go 0 mruList
  where
    go :: Int -> [a] -> Int
    go _ [] = 0
    go !idx (x : xs)
        | x == target = max 16 (400 - idx * 12)
        | otherwise   = go (idx + 1) xs

-- | サーバ一覧の文書サマリ・オフラインキャッシュの文書サマリ・現在選択中文書を統合し、
-- ゴミ箱内文書を除外しつつ重複排除したアクティブ文書一覧を返す。
-- 同一 ID が複数ソースに存在する場合は @(updatedAt, revision)@ の新しい方を優先し、
-- 完全同値時は @mSelected > serverDocs > cachedDocs@ の優先順位で採用する。
mergeQuickDocSummaries ::
       [DocumentSummary]
    -> [DocumentSummary]
    -> Maybe DocumentSummary
    -> [DocumentSummary]
mergeQuickDocSummaries serverDocs cachedDocs mSelected =
    let insertPreferFresher :: Map DocumentId DocumentSummary -> DocumentSummary -> Map DocumentId DocumentSummary
        insertPreferFresher acc doc =
            Map.insertWith chooseFresher doc.id doc acc

        chooseFresher :: DocumentSummary -> DocumentSummary -> DocumentSummary
        chooseFresher incoming existing
            | (incoming.updatedAt, incoming.revision) >= (existing.updatedAt, existing.revision) = incoming
            | otherwise                                                                          = existing

        step1 :: Map DocumentId DocumentSummary
        step1 = foldl' insertPreferFresher Map.empty cachedDocs

        step2 :: Map DocumentId DocumentSummary
        step2 = foldl' insertPreferFresher step1 serverDocs

        step3 :: Map DocumentId DocumentSummary
        step3 = maybe step2 (insertPreferFresher step2) mSelected

        activeOnly :: [DocumentSummary]
        activeOnly = filter (isNothing . (.deletedAt)) (Map.elems step3)
    in  sortOn (\ d -> (Down d.updatedAt, toText d.id)) activeOnly

-- | 文書クイックスイッチャー向けに、クエリ文字列（タイトル・フォルダ・タグの複数語／ファジー検索）と
-- MRU リストに基づき候補を絞り込み・ランキングする。
-- クエリ空時は MRU 順（最近開いた文書優先）→ ピン留め優先 → 更新日時降順で返す。
rankQuickDocCandidates ::
       Text
    -> Text
    -> [DocumentId]
    -> Maybe DocumentId
    -> Set DocumentId
    -> [DocumentSummary]
    -> [QuickDocCandidate]
rankQuickDocCandidates rawQuery untitledLabel recentIds mCurrentId cachedIds =
    rankQuickDocCandidatesWithServerMatches rawQuery untitledLabel recentIds mCurrentId cachedIds Set.empty

-- | サーバ全文検索 (FTS5) が一致を返した文書 ID 集合 (@serverMatchedIds@) も考慮して
-- 文書クイックスイッチャー候補をランキングする。タイトル・フォルダ・タグ一致を上位に置きつつ、
-- 本文のみ一致したサーバ検索結果も取りこぼさず下位スコアで保持する。
rankQuickDocCandidatesWithServerMatches ::
       Text
    -> Text
    -> [DocumentId]
    -> Maybe DocumentId
    -> Set DocumentId
    -> Set DocumentId
    -> [DocumentSummary]
    -> [QuickDocCandidate]
rankQuickDocCandidatesWithServerMatches rawQuery untitledLabel recentIds mCurrentId cachedIds serverMatchedIds docs =
    let tokens :: [Text]
        tokens = tokenizePaletteQuery rawQuery

        scoreDoc :: DocumentSummary -> Maybe (Int, Int, Bool, Down UTCTime, Text, QuickDocCandidate)
        scoreDoc doc =
            let titleTxt :: Text
                titleTxt =
                    let rawTitle = Txt.strip (toText doc.title)
                    in  if Txt.null rawTitle then untitledLabel else rawTitle

                folderTxt :: Text
                folderTxt = maybe "" toText doc.folder

                tagTexts :: [Text]
                tagTexts = map toText (tagSetToList doc.tags)

                fields :: [(Int, Text)]
                fields =
                    [ (3, titleTxt)
                    , (2, folderTxt)
                    ]
                        <> map (2,) tagTexts

                mruBonus :: Int
                mruBonus = mruRankBonus recentIds doc.id

                cand :: QuickDocCandidate
                cand = QuickDocCandidate
                    { summary   = doc
                    , isCurrent = mCurrentId == Just doc.id
                    , isRecent  = mruBonus > 0
                    , isCached  = Set.member doc.id cachedIds
                    }
            in  case scoreMultiFieldQuery tokens fields of
                    Nothing
                        | not (null tokens) && Set.member doc.id serverMatchedIds ->
                            Just (10 + mruBonus, mruBonus, doc.isPinned, Down doc.updatedAt, toText doc.id, cand)
                        | otherwise -> Nothing
                    Just matchScore ->
                        let totalScore :: Int
                            totalScore =
                                if null tokens
                                    then mruBonus
                                    else matchScore + mruBonus
                        in  Just (totalScore, mruBonus, doc.isPinned, Down doc.updatedAt, toText doc.id, cand)
    in  map (\ (_, _, _, _, _, cand) -> cand)
            ( sortOn
                (\ (totalScore, mruBonus, pinnedFlag, updatedDesc, docIdTxt, _) ->
                    (Down totalScore, Down mruBonus, Down pinnedFlag, updatedDesc, docIdTxt)
                )
                (mapMaybe scoreDoc docs)
            )

-- | パレット @\@@ モード向けに、現在文書の見出し一覧 (@OutlineHeading@) をクエリで絞り込み・ランキングする。
-- クエリ空時は文書内の出現順を維持し、非空時は一致スコア降順・同点時は文書内出現順で返す。
rankQuickHeadingCandidates ::
       Text
    -> Maybe Int
    -> [OutlineHeading]
    -> [QuickHeadingCandidate]
rankQuickHeadingCandidates rawQuery mActiveIdx headings =
    let tokens :: [Text]
        tokens = tokenizePaletteQuery rawQuery

        scoreHeading :: (Int, OutlineHeading) -> Maybe (Int, Int, QuickHeadingCandidate)
        scoreHeading (idx, h) =
            let lineTag :: Text
                lineTag = "L" <> Txt.pack (show h.sourceLine)

                fields :: [(Int, Text)]
                fields =
                    [ (3, h.title)
                    , (1, lineTag)
                    ]

                cand :: QuickHeadingCandidate
                cand = QuickHeadingCandidate
                    { heading  = h
                    , isActive = mActiveIdx == Just idx
                    }
            in  case scoreMultiFieldQuery tokens fields of
                    Nothing -> Nothing
                    Just sc -> Just (sc, idx, cand)
    in  if null tokens
            then zipWith (\ idx h -> QuickHeadingCandidate h (mActiveIdx == Just idx)) [0 ..] headings
            else map (\ (_, _, cand) -> cand)
                    (sortOn (\ (sc, idx, _) -> (Down sc, idx)) (mapMaybe scoreHeading (zip [0 ..] headings)))

-- | 拡張コマンドパレット向けに、クエリ文字列（操作名・カテゴリ・説明・キーワードの複数語／ファジー検索）と
-- MRU リストに基づきコマンド候補を絞り込み・ランキングする。
-- 有効なコマンドを無効なコマンドより優先し、同点時は MRU 順→カタログ登録順を維持する。
rankQuickCommandCandidates ::
       forall a.
       Text
    -> [PaletteCommandKey]
    -> [QuickCommandCandidate a]
    -> [QuickCommandCandidate a]
rankQuickCommandCandidates rawQuery recentKeys entries =
    let tokens :: [Text]
        tokens = tokenizePaletteQuery rawQuery

        scoreEntry :: (Int, QuickCommandCandidate a) -> Maybe (Bool, Int, Int, Int, QuickCommandCandidate a)
        scoreEntry (origIdx, entry) =
            let fields :: [(Int, Text)]
                fields =
                    [ (3, entry.label)
                    , (2, entry.categoryName)
                    , (1, entry.description)
                    ]
                        <> map (2,) entry.keywords

                mruBonus :: Int
                mruBonus = mruRankBonus recentKeys entry.key

                tagged :: QuickCommandCandidate a
                tagged = QuickCommandCandidate
                    { key          = entry.key
                    , category     = entry.category
                    , categoryName = entry.categoryName
                    , label        = entry.label
                    , description  = entry.description
                    , keywords     = entry.keywords
                    , shortcutId   = entry.shortcutId
                    , isDisabled   = entry.isDisabled
                    , isRecent     = mruBonus > 0
                    , action       = entry.action
                    }
            in  case scoreMultiFieldQuery tokens fields of
                    Nothing -> Nothing
                    Just matchScore ->
                        let totalScore :: Int
                            totalScore =
                                if null tokens
                                    then mruBonus
                                    else matchScore + mruBonus
                        in  Just (entry.isDisabled, totalScore, mruBonus, origIdx, tagged)
    in  map (\ (_, _, _, _, cand) -> cand)
            ( sortOn
                (\ (disabledFlag, totalScore, mruBonus, origIdx, _) ->
                    (disabledFlag, Down totalScore, Down mruBonus, origIdx)
                )
                (mapMaybe scoreEntry (zip [0 ..] entries))
            )

-- | 候補件数 @count@ の範囲 @[0, count - 1]@ へ選択インデックスを安全にクランプする。
-- 候補が 0 件以下の場合は @0@ を返す。
clampActiveIndex :: Int -> Int -> Int
clampActiveIndex count idx
    | count <= 0   = 0
    | idx < 0      = 0
    | idx >= count = count - 1
    | otherwise    = idx

-- | 候補件数 @count@ の範囲内で選択インデックスを @delta@ 分だけ循環移動する。
-- 候補が 0 件以下の場合は @0@ を返す。
moveActiveIndex :: Int -> Int -> Int -> Int
moveActiveIndex count currentIdx delta
    | count <= 0 = 0
    | otherwise  = (clampActiveIndex count currentIdx + delta) `mod` count

-- Wasm ビルド時は不要な Show 辞書生成を省略してバイナリ肥大化を抑え、ネイティブテスト (shouldBe) のみ維持する。
#ifndef WASM
deriving instance Show PaletteMode
deriving instance Show EffectivePaletteInput
deriving instance Show AppCommandCategory
deriving instance Show AppCommandId
deriving instance Show MacroBasicCommand
deriving instance Show PaletteCommandKey
deriving instance Show PaletteUiState
deriving instance Show QuickDocCandidate
deriving instance Show a => Show (QuickCommandCandidate a)
deriving instance Show QuickHeadingCandidate
#endif
