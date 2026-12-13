{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | 文書間リンク（@[[文書タイトル]]@ 記法およびアプリ内 @/documents/<id>@ リンク）の
-- 純粋な抽出・正規化・バックリンク応答 DTO モジュール。
-- サーバ側 SQLite リンク索引とクライアント側プレビュー／オフラインバックリンク算出の双方で共有し、
-- 外部フレームワークや @IO@ に一切依存しない。
module TamaTsuzura.Common.DocLink
    ( -- * 抽出リンク型・バックリンク DTO
      ExtractedDocLink(..)
    , ParsedWikiLink(..)
    , BacklinkItem(..)
    , BacklinksResponse(..)
      -- * 上限定数
    , maxBacklinksPerQuery
    , maxExtractedLinksPerDocument
    , maxBacklinkSnippetChars
      -- * 純粋な正規化・解析・抽出関数
    , normalizeDocLinkTitle
    , parseWikiLinkAt
    , extractInternalDocumentIdFromUrl
    , extractDocumentLinksWithSnippets
    ) where

import           Data.Aeson                    (FromJSON(..), ToJSON(..), (.!=), (.:), (.:?), (.=))
import qualified Data.Aeson                    as Aeson
import qualified Data.Char                     as Char
import qualified Data.List                     as List
import           Data.Maybe                    (fromMaybe)
import           Data.Set                      (Set)
import qualified Data.Set                      as Set
import           Data.Text                     (Text)
import qualified Data.Text                     as Txt
import           Data.Time.Clock               (UTCTime)
import           TamaTsuzura.Common.Document
    ( DocumentFormat(..)
    , DocumentId
    , DocumentTitle
    , FolderPath
    , mkDocumentId
    )
import           TamaTsuzura.Common.Search     (normalizeSearchText)
import           TamaTsuzura.Common.Text
    ( ParsedWikiLink(..)
    , parseWikiLinkAtWithMax
    )
import           TamaTsuzura.Common.Validation (maxDocumentTitleLength)

-- | 文書本文から抽出された他文書へのリンク参照先。
data ExtractedDocLink
    = LinkByDocId !DocumentId
      -- ^ @/documents/<id>@ 形式の明示的文書 ID リンク
    | LinkByTitle !Text
      -- ^ @[[文書タイトル]]@ 形式のタイトル参照（未正規化の元タイトル文字列）
    deriving (Eq, Ord, Show)

-- | 対象文書へリンクしている参照元文書 1 件のサマリと抜粋スニペット。
data BacklinkItem = BacklinkItem
    { id        :: !DocumentId
      -- ^ 参照元文書 ID
    , title     :: !DocumentTitle
      -- ^ 参照元文書タイトル
    , folder    :: !(Maybe FolderPath)
      -- ^ 参照元文書フォルダ
    , format    :: !DocumentFormat
      -- ^ 参照元文書フォーマット
    , updatedAt :: !UTCTime
      -- ^ 参照元文書の最終更新日時 (UTC)
    , snippet   :: !Text
      -- ^ リンク箇所前後の抜粋スニペット (最大 'maxBacklinkSnippetChars' 文字)
    } deriving (Eq, Show)

instance ToJSON BacklinkItem where
    toJSON item = Aeson.object
        [ "id"         .= item.id
        , "title"      .= item.title
        , "folder"     .= item.folder
        , "format"     .= item.format
        , "updated_at" .= item.updatedAt
        , "snippet"    .= item.snippet
        ]

instance FromJSON BacklinkItem where
    parseJSON = Aeson.withObject "BacklinkItem" $ \ obj ->
        BacklinkItem
            <$> obj .:  "id"
            <*> obj .:  "title"
            <*> obj .:  "folder"
            <*> obj .:  "format"
            <*> obj .:  "updated_at"
            <*> obj .:? "snippet" .!= ""

-- | @GET /api/documents/{id}/backlinks@ のレスポンス本体。
data BacklinksResponse = BacklinksResponse
    { backlinks :: ![BacklinkItem]
      -- ^ 更新日時降順のバックリンク一覧
    , total     :: !Int
      -- ^ 返却件数 (上限 'maxBacklinksPerQuery')
    } deriving (Eq, Show)

instance ToJSON BacklinksResponse where
    toJSON res = Aeson.object
        [ "backlinks" .= res.backlinks
        , "total"     .= res.total
        ]

instance FromJSON BacklinksResponse where
    parseJSON = Aeson.withObject "BacklinksResponse" $ \ obj -> do
        items <- obj .: "backlinks"
        tot   <- obj .: "total"
        if tot < 0
            then fail "BacklinksResponse.total must be non-negative"
            else pure BacklinksResponse
                { backlinks = items
                , total     = tot
                }

-- | 1 回のバックリンク照会で返却する最大件数。
maxBacklinksPerQuery :: Int
maxBacklinksPerQuery = 200

-- | 1 文書から索引登録するユニークリンク参照先の上限件数（DoS・肥大化防止）。
maxExtractedLinksPerDocument :: Int
maxExtractedLinksPerDocument = 256

-- | バックリンク抜粋スニペットの最大文字数（Unicode コードポイント数）。
maxBacklinkSnippetChars :: Int
maxBacklinkSnippetChars = 160

-- | 文書タイトルを SQLite の @lower(trim(title))@ と一致する比較キーへ正規化する。
-- 'normalizeSearchText' により ASCII @A-Z@ のみを小文字化し、非 ASCII 文字は保持する。
normalizeDocLinkTitle :: Text -> Text
normalizeDocLinkTitle = normalizeSearchText . Txt.strip

-- | 先頭が @[[@ で始まるテキストから Wiki リンク (@[[タイトル]]@ / @[[タイトル|表示名]]@ /
-- @[[タイトル#見出し|表示名]]@) を 1 件解析する。
-- @[[_TOC_]]@ マーカー、空タイトル、ネストした @[@/@]@、改行・制御文字、上限超のタイトルは拒否する。
parseWikiLinkAt :: Text -> Maybe (ParsedWikiLink, Text)
parseWikiLinkAt = parseWikiLinkAtWithMax maxDocumentTitleLength

-- | リンク URL がアプリ内文書ルート (@/documents/<docId>@ または @<appBase>/documents/<docId>@) を
-- 指している場合、検証済みの 'DocumentId' を抽出する。
-- クエリ文字列 (@?...@)・フラグメント (@#...@)・末尾スラッシュを安全に除去し、
-- プロトコル相対 (@//@) や外部スキーム (@https://...@ 等) は拒否する。
extractInternalDocumentIdFromUrl :: Text -> Text -> Maybe DocumentId
extractInternalDocumentIdFromUrl rawAppBase rawUrl =
    let trimmed :: Text
        trimmed = Txt.strip rawUrl
    in  if Txt.null trimmed || Txt.isPrefixOf "//" trimmed || not (Txt.isPrefixOf "/" trimmed)
            then Nothing
            else
                let pathOnly :: Text
                    pathOnly = Txt.takeWhile (\ ch -> ch /= '?' && ch /= '#') trimmed

                    normalizedPath :: Text
                    normalizedPath = "/" <> Txt.dropWhile (== '/') pathOnly

                    cleanBase :: Text
                    cleanBase =
                        let b :: Text
                            b = Txt.dropWhileEnd (== '/') (Txt.strip rawAppBase)
                        in  if Txt.null b || b == "/" then "" else b

                    mAfterDocs :: Maybe Text
                    mAfterDocs
                        | not (Txt.null cleanBase)
                        , Just rest <- Txt.stripPrefix (cleanBase <> "/documents/") normalizedPath =
                            Just rest
                        | Just rest <- Txt.stripPrefix "/documents/" normalizedPath =
                            Just rest
                        | otherwise = Nothing
                in  case mAfterDocs of
                        Nothing -> Nothing
                        Just afterDocs ->
                            let withoutTrailing :: Text
                                withoutTrailing = fromMaybe afterDocs (Txt.stripSuffix "/" afterDocs)
                            in  if Txt.null withoutTrailing || Txt.any (== '/') withoutTrailing
                                    then Nothing
                                    else case mkDocumentId withoutTrailing of
                                        Right docId -> Just docId
                                        Left _      -> Nothing

-- | フェンスドコードブロックの状態。
data FenceState = FenceState
    { fChar   :: !Char
    , fLen    :: !Int
    , fIndent :: !Int
    } deriving (Eq)

-- | 重複排除キー（@LinkByDocId@ と正規化済み @LinkByTitle@ を区別）。
data LinkDedupKey
    = DedupDocId !DocumentId
    | DedupTitleNorm !Text
    deriving (Eq, Ord)

-- | 文書本文から重複排除済みの他文書リンク先および初回出現スニペット一覧を純粋に抽出する。
-- 'FormatPlainText' は Markdown／Wiki リンクを解釈しないため空リストを返す。
-- 'FormatMarkdown' では先頭 YAML Frontmatter・フェンスドコードブロック・HTML コメント・
-- インラインコードスパン内を除外しつつ、@[[タイトル]]@・@[ラベル](/documents/<id>)@・
-- 参照リンク定義 (@[ref]: /documents/<id>@) を線形時間で抽出する。
extractDocumentLinksWithSnippets :: DocumentFormat -> Text -> [(ExtractedDocLink, Text)]
extractDocumentLinksWithSnippets FormatPlainText _ = []
extractDocumentLinksWithSnippets FormatMarkdown rawInput =
    let normalized :: Text
        normalized = Txt.replace "\r" "\n" (Txt.replace "\r\n" "\n" rawInput)

        allLines :: [Text]
        allLines = Txt.splitOn "\n" normalized

        bodyLines :: [Text]
        bodyLines = stripYamlFrontmatterLines allLines

        indexedBodyLines :: [(Int, Text)]
        indexedBodyLines = zip [1 :: Int ..] bodyLines

        lastCloseCommentLine :: Int
        lastCloseCommentLine =
            List.foldl' (\ best (ln, l) -> if "-->" `Txt.isInfixOf` l then ln else best) 0 indexedBodyLines

        (_, _, revFound) = scanLines lastCloseCommentLine Nothing False Set.empty 0 [] indexedBodyLines
    in  reverse revFound
  where
    scanLines ::
           Int
        -> Maybe FenceState
        -> Bool
        -> Set LinkDedupKey
        -> Int
        -> [(ExtractedDocLink, Text)]
        -> [(Int, Text)]
        -> (Set LinkDedupKey, Int, [(ExtractedDocLink, Text)])
    scanLines _ _ _ seen !cnt acc [] = (seen, cnt, acc)
    scanLines lastCloseLn mFence inComment seen !cnt acc ((ln, line) : rest)
        | cnt >= maxExtractedLinksPerDocument = (seen, cnt, acc)
        | Just fence <- mFence =
            let nextFence :: Maybe FenceState
                nextFence = if isClosingFence fence line then Nothing else Just fence
            in  scanLines lastCloseLn nextFence inComment seen cnt acc rest
        | inComment =
            let (_, closePart) = Txt.breakOn "-->" line
            in  if Txt.null closePart
                    then scanLines lastCloseLn Nothing True seen cnt acc rest
                    else
                        let afterClose :: Text
                            afterClose = Txt.drop 3 closePart
                            (stillInComment, seen1, cnt1, acc1) =
                                scanLineWithComments (ln < lastCloseLn) line afterClose seen cnt acc
                        in  scanLines lastCloseLn Nothing stillInComment seen1 cnt1 acc1 rest
        | Just newFence <- parseOpeningFence line =
            scanLines lastCloseLn (Just newFence) False seen cnt acc rest
        | Just (docId, snip) <- parseInternalRefLinkDef line =
            let (seen1, cnt1, acc1) = addLink (DedupDocId docId) (LinkByDocId docId) snip seen cnt acc
            in  scanLines lastCloseLn Nothing False seen1 cnt1 acc1 rest
        | otherwise =
            let (stillInComment, seen1, cnt1, acc1) =
                    scanLineWithComments (ln < lastCloseLn) line line seen cnt acc
            in  scanLines lastCloseLn Nothing stillInComment seen1 cnt1 acc1 rest

    scanLineWithComments ::
           Bool
        -> Text
        -> Text
        -> Set LinkDedupKey
        -> Int
        -> [(ExtractedDocLink, Text)]
        -> (Bool, Set LinkDedupKey, Int, [(ExtractedDocLink, Text)])
    scanLineWithComments hasLaterClose fullLine = goSeg
      where
        goSeg ::
               Text
            -> Set LinkDedupKey
            -> Int
            -> [(ExtractedDocLink, Text)]
            -> (Bool, Set LinkDedupKey, Int, [(ExtractedDocLink, Text)])
        goSeg remTxt seen !cnt acc
            | Txt.null remTxt || cnt >= maxExtractedLinksPerDocument = (False, seen, cnt, acc)
            | otherwise =
                let (beforeCmt, cmtRest) = Txt.breakOn "<!--" remTxt
                in  if Txt.null cmtRest
                        then
                            let (seen1, cnt1, acc1) = scanSingleLine fullLine beforeCmt seen cnt acc
                            in  (False, seen1, cnt1, acc1)
                        else
                            -- インラインコード内の <!-- を誤ってコメント開始扱いしないため、
                            -- beforeCmt 内に未閉鎖のバッククォートがある場合はそのまま 1 行として走査する
                            if hasUnclosedBacktick beforeCmt
                                then
                                    let (seen1, cnt1, acc1) = scanSingleLine fullLine remTxt seen cnt acc
                                    in  (False, seen1, cnt1, acc1)
                                else
                                    let (seen1, cnt1, acc1) = scanSingleLine fullLine beforeCmt seen cnt acc
                                        afterOpen :: Text
                                        afterOpen = Txt.drop 4 cmtRest
                                        (_, closeRest) = Txt.breakOn "-->" afterOpen
                                    in  if Txt.null closeRest
                                            then
                                                if hasLaterClose
                                                    then (True, seen1, cnt1, acc1)
                                                    -- 末尾まで --> が無い未閉鎖コメントは Client.Markdown と同様に本文扱いとする
                                                    else goSeg afterOpen seen1 cnt1 acc1
                                            else goSeg (Txt.drop 3 closeRest) seen1 cnt1 acc1

    scanSingleLine ::
           Text
        -> Text
        -> Set LinkDedupKey
        -> Int
        -> [(ExtractedDocLink, Text)]
        -> (Set LinkDedupKey, Int, [(ExtractedDocLink, Text)])
    scanSingleLine fullLine seg seen0 cnt0 acc0 =
        goInline seen0 cnt0 acc0 seg
      where
        lineSnippet :: Text
        lineSnippet = buildBacklinkSnippet fullLine

        goInline ::
               Set LinkDedupKey
            -> Int
            -> [(ExtractedDocLink, Text)]
            -> Text
            -> (Set LinkDedupKey, Int, [(ExtractedDocLink, Text)])
        goInline seen !cnt acc remTxt
            | Txt.null remTxt || cnt >= maxExtractedLinksPerDocument = (seen, cnt, acc)
            | otherwise = case Txt.uncons remTxt of
                Nothing -> (seen, cnt, acc)
                Just ('\\', afterSlash) ->
                    case Txt.uncons afterSlash of
                        Just (_, afterEsc) -> goInline seen cnt acc afterEsc
                        Nothing            -> (seen, cnt, acc)
                Just ('`', _) ->
                    let (ticks, afterTicks) = Txt.span (== '`') remTxt
                        tickLen :: Int
                        tickLen = Txt.length ticks
                    in  case skipInlineCodeSpan tickLen afterTicks of
                            Just afterCode -> goInline seen cnt acc afterCode
                            Nothing        -> goInline seen cnt acc afterTicks
                Just ('!', afterBang)
                    | Txt.isPrefixOf "[" afterBang ->
                        case splitBalancedBracket (Txt.drop 1 afterBang) of
                            Just (_, afterClose) ->
                                case Txt.stripPrefix "(" afterClose of
                                    Just afterParen ->
                                        case extractLinkDestInParens afterParen of
                                            Just (_, afterImg) -> goInline seen cnt acc afterImg
                                            Nothing            -> goInline seen cnt acc afterBang
                                    Nothing -> goInline seen cnt acc afterBang
                            Nothing -> goInline seen cnt acc afterBang
                    | otherwise ->
                        goInline seen cnt acc afterBang
                Just ('[', _)
                    | Txt.isPrefixOf "[[" remTxt ->
                        case parseWikiLinkAt remTxt of
                            Just (wl, afterClose) ->
                                let key :: LinkDedupKey
                                    key = DedupTitleNorm (normalizeDocLinkTitle wl.wikiTargetTitle)
                                    (seen1, cnt1, acc1) = addLink key (LinkByTitle wl.wikiTargetTitle) lineSnippet seen cnt acc
                                in  goInline seen1 cnt1 acc1 afterClose
                            Nothing ->
                                goInline seen cnt acc (Txt.drop 2 remTxt)
                    | otherwise ->
                        case parseInlineMarkdownInternalLink remTxt of
                            Just (docId, afterLink) ->
                                let (seen1, cnt1, acc1) = addLink (DedupDocId docId) (LinkByDocId docId) lineSnippet seen cnt acc
                                in  goInline seen1 cnt1 acc1 afterLink
                            Nothing ->
                                goInline seen cnt acc (Txt.drop 1 remTxt)
                Just (_, rest) ->
                    let (_, nextSpecial) = Txt.break isInlineSpecial rest
                    in  goInline seen cnt acc nextSpecial

    isInlineSpecial :: Char -> Bool
    isInlineSpecial ch = ch == '\\' || ch == '`' || ch == '!' || ch == '['

    addLink ::
           LinkDedupKey
        -> ExtractedDocLink
        -> Text
        -> Set LinkDedupKey
        -> Int
        -> [(ExtractedDocLink, Text)]
        -> (Set LinkDedupKey, Int, [(ExtractedDocLink, Text)])
    addLink key linkVal snip seen !cnt acc
        | cnt >= maxExtractedLinksPerDocument || Set.member key seen = (seen, cnt, acc)
        | otherwise =
            let nextCnt :: Int
                nextCnt = cnt + 1
            in  nextCnt `seq` (Set.insert key seen, nextCnt, (linkVal, snip) : acc)

    parseInlineMarkdownInternalLink :: Text -> Maybe (DocumentId, Text)
    parseInlineMarkdownInternalLink raw = case Txt.stripPrefix "[" raw of
        Nothing -> Nothing
        Just afterOpen -> do
            (_, afterClose) <- splitBalancedBracket afterOpen
            afterParen <- Txt.stripPrefix "(" afterClose
            (destRaw, afterLink) <- extractLinkDestInParens afterParen
            docId <- extractInternalDocumentIdFromUrl "" destRaw
            Just (docId, afterLink)

    splitBalancedBracket :: Text -> Maybe (Text, Text)
    splitBalancedBracket = goB (0 :: Int) (0 :: Int)
      where
        goB :: Int -> Int -> Text -> Maybe (Text, Text)
        goB !depth !idx remTxt
            | idx > 512 = Nothing
            | otherwise = case Txt.uncons remTxt of
                Nothing -> Nothing
                Just ('\\', rest) -> case Txt.uncons rest of
                    Just (_, r2) -> goB depth (idx + 2) r2
                    Nothing      -> Nothing
                Just ('[', rest) -> goB (depth + 1) (idx + 1) rest
                Just (']', rest)
                    | depth == 0 -> Just ("", rest)
                    | otherwise  -> goB (depth - 1) (idx + 1) rest
                Just (_, rest) -> goB depth (idx + 1) rest

    extractLinkDestInParens :: Text -> Maybe (Text, Text)
    extractLinkDestInParens raw =
        let trimmed :: Text
            trimmed = Txt.dropWhile (\ c -> c == ' ' || c == '\t') raw
        in  case Txt.uncons trimmed of
                Just ('<', afterLt) ->
                    let (dest, rest) = Txt.break (\ c -> c == '>' || c == '\n' || c == '\r') afterLt
                    in  case Txt.stripPrefix ">" rest of
                            Nothing -> Nothing
                            Just afterGt -> do
                                afterEnd <- consumeOptionalTitleAndParen afterGt
                                Just (dest, afterEnd)
                _ ->
                    let (dest, rest) = Txt.break (\ c -> c == ')' || c == ' ' || c == '\t' || c == '\n' || c == '\r') trimmed
                    in  if Txt.null dest
                            then Nothing
                            else do
                                afterEnd <- consumeOptionalTitleAndParen rest
                                Just (dest, afterEnd)

    consumeOptionalTitleAndParen :: Text -> Maybe Text
    consumeOptionalTitleAndParen raw = case Txt.uncons raw of
        Just (')', afterClose) -> Just afterClose
        Just (ws, _) | ws == ' ' || ws == '\t' ->
            let wsTrimmed :: Text
                wsTrimmed = Txt.dropWhile (\ c -> c == ' ' || c == '\t') raw
            in  case Txt.uncons wsTrimmed of
                    Just (')', afterClose) -> Just afterClose
                    Just (q, afterOpen) | q == '"' || q == '\'' || q == '(' ->
                        let closeChar :: Char
                            closeChar = if q == '(' then ')' else q
                        in  case skipQuotedTitle closeChar (0 :: Int) afterOpen of
                                Just afterTitle ->
                                    let tailAfter :: Text
                                        tailAfter = Txt.dropWhile (\ c -> c == ' ' || c == '\t') afterTitle
                                    in  Txt.stripPrefix ")" tailAfter
                                Nothing -> Nothing
                    _ -> Nothing
        _ -> Nothing

    skipQuotedTitle :: Char -> Int -> Text -> Maybe Text
    skipQuotedTitle closeCh !idx remTxt
        | idx > 256 = Nothing
        | otherwise = case Txt.uncons remTxt of
            Nothing -> Nothing
            Just ('\n', _) -> Nothing
            Just ('\r', _) -> Nothing
            Just ('\\', afterSlash) -> case Txt.uncons afterSlash of
                Just (_, r2) -> skipQuotedTitle closeCh (idx + 2) r2
                Nothing      -> Nothing
            Just (c, rest)
                | c == closeCh -> Just rest
                | closeCh == ')' && c == '(' -> Nothing
                | otherwise    -> skipQuotedTitle closeCh (idx + 1) rest

    parseInternalRefLinkDef :: Text -> Maybe (DocumentId, Text)
    parseInternalRefLinkDef line =
        let trimmed :: Text
            trimmed = stripUpTo3Spaces line
        in  case Txt.stripPrefix "[" trimmed of
                Nothing -> Nothing
                Just afterOpen
                    | Txt.isPrefixOf "^" afterOpen -> Nothing
                    | otherwise -> do
                        (_, afterClose) <- splitBalancedBracket afterOpen
                        afterColon <- Txt.stripPrefix ":" afterClose
                        let destRaw :: Text
                            destRaw =
                                let s :: Text
                                    s = Txt.stripStart afterColon
                                in  case Txt.stripPrefix "<" s of
                                        Just afterLt -> Txt.takeWhile (/= '>') afterLt
                                        Nothing      -> Txt.takeWhile (not . Char.isSpace) s
                        docId <- extractInternalDocumentIdFromUrl "" destRaw
                        Just (docId, buildBacklinkSnippet line)

    buildBacklinkSnippet :: Text -> Text
    buildBacklinkSnippet rawLine =
        let collapsed :: Text
            collapsed = Txt.unwords (Txt.words rawLine)
        in  if Txt.length collapsed <= maxBacklinkSnippetChars
                then collapsed
                else Txt.take (maxBacklinkSnippetChars - 1) collapsed <> "…"

    hasUnclosedBacktick :: Text -> Bool
    hasUnclosedBacktick = goBt
      where
        goBt :: Text -> Bool
        goBt s =
            let (_, rest) = Txt.break (== '`') s
            in  not (Txt.null rest)
                    && let (ticks, afterTicks) = Txt.span (== '`') rest
                       in  maybe True goBt (skipInlineCodeSpan (Txt.length ticks) afterTicks)

    skipInlineCodeSpan :: Int -> Text -> Maybe Text
    skipInlineCodeSpan targetLen = scanCode
      where
        scanCode :: Text -> Maybe Text
        scanCode remTxt =
            let (_, rest) = Txt.break (== '`') remTxt
            in  if Txt.null rest
                    then Nothing
                    else
                        let (run, afterRun) = Txt.span (== '`') rest
                        in  if Txt.length run == targetLen
                                then Just afterRun
                                else scanCode afterRun

    stripYamlFrontmatterLines :: [Text] -> [Text]
    stripYamlFrontmatterLines (firstL : rest)
        | firstL == "---" || Txt.stripEnd firstL == "---" =
            case List.break (\ l -> let s = Txt.stripEnd l in s == "---" || s == "...") rest of
                (_, _ : afterClose) -> afterClose
                _                   -> firstL : rest
    stripYamlFrontmatterLines other = other

    stripUpTo3Spaces :: Text -> Text
    stripUpTo3Spaces = goSp (3 :: Int)
      where
        goSp :: Int -> Text -> Text
        goSp 0 t = t
        goSp n t = case Txt.stripPrefix " " t of
            Just rest -> goSp (n - 1) rest
            Nothing   -> t

    measureIndent :: Text -> (Int, Text)
    measureIndent = goInd 0
      where
        goInd :: Int -> Text -> (Int, Text)
        goInd !acc s = case Txt.uncons s of
            Just (' ', rest)  -> goInd (acc + 1) rest
            Just ('\t', rest) -> goInd (acc + (4 - (acc `mod` 4))) rest
            _                 -> (acc, s)

    parseOpeningFence :: Text -> Maybe FenceState
    parseOpeningFence line =
        let (ind, stripped) = measureIndent line
        in  case Txt.uncons stripped of
                Just (ch, _) | ch == '`' || ch == '~' ->
                    let (ticks, info) = Txt.span (== ch) stripped
                        len :: Int
                        len = Txt.length ticks
                    in  if len >= 3 && not (ch == '`' && Txt.any (== '`') info)
                            then Just FenceState { fChar = ch, fLen = len, fIndent = ind }
                            else Nothing
                _ -> Nothing

    isClosingFence :: FenceState -> Text -> Bool
    isClosingFence fence line =
        let (ind, stripped) = measureIndent line
            (ticks, rest) = Txt.span (== fence.fChar) stripped
        in  ind <= fence.fIndent + 3
                && Txt.length ticks >= fence.fLen
                && Txt.all (\ c -> c == ' ' || c == '\t') rest
