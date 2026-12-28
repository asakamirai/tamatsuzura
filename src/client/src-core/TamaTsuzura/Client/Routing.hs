{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE StandaloneDeriving    #-}

module TamaTsuzura.Client.Routing
    ( -- * アプリ内ルート表現と純粋パーサ・フォーマッタ
      AppRoute(..)
    , RouteParseResult(..)
    , HistoryMode(..)
    , PwaShortcutAction(..)
    , parseAppRoute
    , parsePwaShortcutAction
    , formatAppRoute
    , buildShareAbsoluteUrl
      -- * ブラウザ History API 抽象と購読
    , BrowserRouter(..)
    , noopBrowserRouter
    , browserRouter
    , popStateSub
    , launchQueueSub
    ) where

import qualified Data.Char                   as Char
import           Data.Maybe                  (fromMaybe)
import           Data.Text                   (Text)
import qualified Data.Text                   as Txt
import           Miso                        (Sub)
import           TamaTsuzura.Client.Api      (AppBasePath)
import qualified TamaTsuzura.Client.Ffi      as Ffi
import           TamaTsuzura.Common.Document (DocumentId, mkDocumentId)
import           TamaTsuzura.Common.Share    (ShareToken, mkShareToken)
import           TamaTsuzura.Common.Text     (ToText(..))
#ifdef WASM
import           GHC.Wasm.Prim               (JSVal)
import           Miso.DSL                    (asyncCallback1, fromJSVal)
#endif

-- | クライアントが扱うアプリ内の論理ルート。
data AppRoute
    = RouteHome
      -- ^ アプリルート (文書未選択 / 一覧画面: @<base>/@)
    | RouteDocument !DocumentId
      -- ^ 個別文書ディープリンク (@<base>/documents/<docId>@)
    | RouteShared !ShareToken
      -- ^ 未認証読み取り専用公開共有ルート (@<base>/shared/<token>@)
    deriving (Eq)

-- | ブラウザのパス文字列 (@window.location.pathname@) を解釈した結果。
data RouteParseResult
    = ParsedRoute !AppRoute
      -- ^ 正常なアプリ内ルート
    | InvalidDocumentRoute !Text
      -- ^ @<base>/documents/...@ 配下だが文書 ID が不正または余剰パスセグメントを含む
    | InvalidSharedRoute !Text
      -- ^ @<base>/shared/...@ 配下だが共有トークンが不正または余剰パスセグメントを含む
    deriving (Eq)

-- | ブラウザの History API 更新モード。
data HistoryMode
    = HistoryPush
      -- ^ 通常の画面遷移としてブラウザ履歴を 1 件追加する (@history.pushState@)
    | HistoryReplace
      -- ^ 現在の履歴エントリを置換する (@history.replaceState@: ID 昇格・起動時自動復元・不正 URL 復帰等)
    | HistoryReplaceWithPwaBackBase !Text
      -- ^ PWA スタンドアロン @/@ 復元時限定: 現在の履歴エントリを置換しつつ、初回ユーザー操作後に指定ホームパスを基底とする履歴深さ 2 を遅延補完する (M85 P-STATE-06)
    deriving (Eq)

-- | Web App Manifest の @shortcuts@ (@./?action=new@ / @./?action=list@) から起動または
-- @window.launchQueue@ で配信されたダイレクト起動アクション種別 (M86 P-PWA-04)。
data PwaShortcutAction
    = ShortcutCreateNew
      -- ^ 新規文書を作成して編集を開始する (@?action=new@)
    | ShortcutOpenList
      -- ^ 前回閲覧文書やドラフトの自動復元を抑止して文書一覧を開く (@?action=list@)
    deriving (Eq)

-- | 同一オリジンの 'AppBasePath' と論理ルート 'AppRoute' から、
-- History API へ渡す正規化済みパス文字列を生成する。
-- ルート配置 (@""@) では @"/"@ / @"/documents/<id>"@、
-- サブディレクトリ配置 (@"/editor"@) では @"/editor/"@ / @"/editor/documents/<id>"@ を返す。
formatAppRoute :: AppBasePath -> AppRoute -> Text
formatAppRoute appBase route =
    let baseText :: Text
        baseText = toText appBase
    in  case route of
            RouteHome           -> baseText <> "/"
            RouteDocument docId -> baseText <> "/documents/" <> toText docId
            RouteShared tok     -> baseText <> "/shared/" <> toText tok

-- | オリジン URL・アプリベースパス・'ShareToken' から共有リンク用の完全 URL (オリジン未取得時は同一オリジン相対パス) を組み立てる。
buildShareAbsoluteUrl :: Text -> AppBasePath -> ShareToken -> Text
buildShareAbsoluteUrl rawOrigin appBase token =
    let relPath :: Text
        relPath = formatAppRoute appBase (RouteShared token)

        trimmedOrigin :: Text
        trimmedOrigin = Txt.dropWhileEnd (== '/') (Txt.strip rawOrigin)
    in  if Txt.null trimmedOrigin
            then relPath
            else trimmedOrigin <> relPath

-- | ブラウザのパス文字列（クエリ・フラグメント除去後の @pathOnly@）を 'AppBasePath' 基準の相対パスへ正規化する。
-- @AppBasePath@ の外側のパスであれば 'Nothing' を返す。
resolveRelativeAppPath :: AppBasePath -> Text -> Maybe Text
resolveRelativeAppPath appBase pathOnly =
    let normalizedPath :: Text
        normalizedPath = case Txt.uncons pathOnly of
            Just ('/', _) -> "/" <> Txt.dropWhile (== '/') pathOnly
            _             -> "/"

        baseText :: Text
        baseText = toText appBase
    in  if Txt.null baseText
            then Just normalizedPath
            else if normalizedPath == baseText
                then Just "/"
                else case Txt.stripPrefix (baseText <> "/") normalizedPath of
                    Just rest -> Just ("/" <> rest)
                    Nothing   -> Nothing

-- | ブラウザの @window.location.pathname@ を 'AppBasePath' 基準で解析し、
-- 文書ディープリンク・ホームルート・不正文書ルートのいずれかへ分類する。
-- クエリ文字列・フラグメント・先頭連続スラッシュ・末尾スラッシュを安全に正規化する。
parseAppRoute :: AppBasePath -> Text -> RouteParseResult
parseAppRoute appBase rawPathname =
    let pathOnly :: Text
        pathOnly = Txt.takeWhile (\ ch -> ch /= '?' && ch /= '#') (Txt.strip rawPathname)
    in  case resolveRelativeAppPath appBase pathOnly of
            Nothing  -> ParsedRoute RouteHome
            Just rel -> parseRelativeRoute rel
  where
    parseRelativeRoute :: Text -> RouteParseResult
    parseRelativeRoute rel
        | rel == "/" || rel == "/index.html" =
            ParsedRoute RouteHome
        | rel == "/documents" || rel == "/documents/" =
            InvalidDocumentRoute ""
        | Just afterDocs <- Txt.stripPrefix "/documents/" rel =
            let withoutTrailing :: Text
                withoutTrailing = fromMaybe afterDocs (Txt.stripSuffix "/" afterDocs)
            in  if Txt.null withoutTrailing || Txt.any (== '/') withoutTrailing
                    then InvalidDocumentRoute afterDocs
                    else case mkDocumentId withoutTrailing of
                        Right docId -> ParsedRoute (RouteDocument docId)
                        Left _      -> InvalidDocumentRoute withoutTrailing
        | rel == "/shared" || rel == "/shared/" =
            InvalidSharedRoute ""
        | Just afterShared <- Txt.stripPrefix "/shared/" rel =
            let withoutTrailing :: Text
                withoutTrailing = fromMaybe afterShared (Txt.stripSuffix "/" afterShared)
            in  if Txt.null withoutTrailing || Txt.any (== '/') withoutTrailing
                    then InvalidSharedRoute afterShared
                    else case mkShareToken withoutTrailing of
                        Right tok -> ParsedRoute (RouteShared tok)
                        Left _    -> InvalidSharedRoute withoutTrailing
        | otherwise =
            ParsedRoute RouteHome

-- | アプリルートパス (@<base>/@ または @<base>/index.html@) に付与された PWA App Shortcut クエリ
-- (@?action=new@ / @?action=list@) を純粋に解析する (M86 P-PWA-04)。
-- @AppBasePath@ 外のパス・個別文書パス・公開共有パス・未知の @action@ 値はすべて 'Nothing' を返す。
parsePwaShortcutAction :: AppBasePath -> Text -> Maybe PwaShortcutAction
parsePwaShortcutAction appBase rawPathWithQuery =
    let withoutHash :: Text
        withoutHash = Txt.takeWhile (/= '#') (Txt.strip rawPathWithQuery)

        (pathOnly, restWithQ) = Txt.breakOn "?" withoutHash

        queryText :: Text
        queryText = fromMaybe "" (Txt.stripPrefix "?" restWithQ)
    in  case resolveRelativeAppPath appBase pathOnly of
            Just rel | (rel == "/" || rel == "/index.html") && not (Txt.null queryText) ->
                case findActionParam (Txt.splitOn "&" queryText) of
                    Just "new"  -> Just ShortcutCreateNew
                    Just "list" -> Just ShortcutOpenList
                    _           -> Nothing
            _ ->
                Nothing
  where
    findActionParam :: [Text] -> Maybe Text
    findActionParam []            = Nothing
    findActionParam (pair : rest) =
        let (key, rawVal) = Txt.breakOn "=" pair
        in  case Txt.stripPrefix "=" rawVal of
                Just val | decodeAsciiPercent key == "action" -> Just (decodeAsciiPercent val)
                _                                             -> findActionParam rest

    decodeAsciiPercent :: Text -> Text
    decodeAsciiPercent raw = Txt.pack (go (Txt.unpack raw))
      where
        go :: String -> String
        go [] = []
        go ('+' : xs) = ' ' : go xs
        go ('%' : h1 : h2 : xs)
            | Char.isHexDigit h1 && Char.isHexDigit h2 =
                let byteVal :: Int
                    byteVal = Char.digitToInt h1 * 16 + Char.digitToInt h2
                in  if byteVal >= 0x20 && byteVal <= 0x7e
                        then Char.chr byteVal : go xs
                        else '%' : h1 : h2 : go xs
        go (c : xs) = c : go xs

-- | ブラウザの現在 URL 読み取りおよび History API 更新を抽象化するハンドル。
-- 本番 (Wasm) では 'browserRouter' を使用し、単体テストではインメモリ記録モックを注入する。
data BrowserRouter = BrowserRouter
    { appBasePath       :: !AppBasePath
      -- ^ 同一オリジンのルーティング用アプリベースパス
    , readPathname      :: !(IO Text)
      -- ^ 現在の @window.location.pathname@ を読み取る
    , updateBrowserPath :: !(HistoryMode -> Text -> IO ())
      -- ^ 指定パスへブラウザ URL を更新する (同一パスへの重複呼び出しは抑止する)
    }

-- | 副作用を行わないテスト・フォールバック用の 'BrowserRouter'。
noopBrowserRouter :: AppBasePath -> BrowserRouter
noopBrowserRouter base = BrowserRouter
    { appBasePath       = base
    , readPathname      = pure (formatAppRoute base RouteHome)
    , updateBrowserPath = \ _mode _path -> pure ()
    }

-- | ブラウザ History API (@window.location.pathname@, @history.pushState@, @history.replaceState@) を
-- 用いる標準の 'BrowserRouter' を構築する。
browserRouter :: AppBasePath -> BrowserRouter
browserRouter base = BrowserRouter
    { appBasePath       = base
    , readPathname      = Ffi.readLocationPathname
    , updateBrowserPath = \ mode targetPath -> case mode of
        HistoryPush                           -> Ffi.pushBrowserPath targetPath
        HistoryReplace                        -> Ffi.replaceBrowserPath targetPath
        HistoryReplaceWithPwaBackBase homeUrl -> Ffi.replaceAndArmPwaBackPath homeUrl targetPath
    }

#ifdef WASM
foreign import javascript unsafe
    "(() => { if (typeof window !== 'undefined' && typeof window.addEventListener === 'function') { window.addEventListener('popstate', () => { if (window.location && typeof window.location.pathname === 'string') { $1(window.location.pathname); } }); } })()"
    jsSubscribePopState :: JSVal -> IO ()

foreign import javascript unsafe
    "(() => { const pwaNav = globalThis.__tamatsuzura && globalThis.__tamatsuzura.pwaNav; if (pwaNav && typeof pwaNav.subscribeLaunchQueue === 'function') { pwaNav.subscribeLaunchQueue($1); } })()"
    jsSubscribeLaunchQueue :: JSVal -> IO ()
#endif

-- | ブラウザの @popstate@ イベント (戻る／進む操作) を購読し、遷移後の @window.location.pathname@ を
-- Miso アクションとして通知するサブスクリプション。
-- 非 Wasm (ネイティブテスト) 環境では何も登録せず、単体テストから直接アクションを投入して検証する。
popStateSub :: (Text -> action) -> Sub model action
#ifdef WASM
popStateSub toAction sink _getModel = do
    cb <- asyncCallback1 $ \ rawVal -> do
        mPath <- fromJSVal rawVal :: IO (Maybe Text)
        case mPath of
            Just pathname -> sink (toAction pathname)
            Nothing       -> pure ()
    jsSubscribePopState cb
#else
popStateSub _toAction _sink _getModel = pure ()
#endif

-- | Web App Launch Handler (@window.launchQueue.setConsumer@) により既存 PWA クライアントへ配信された
-- 同一オリジン遷移先パスを購読するサブスクリプション (M85 P-PWA-01)。
-- 非 Wasm (ネイティブテスト) 環境では何も登録せず、単体テストから直接アクションを投入して検証する。
launchQueueSub :: (Text -> action) -> Sub model action
#ifdef WASM
launchQueueSub toAction sink _getModel = do
    cb <- asyncCallback1 $ \ rawVal -> do
        mPath <- fromJSVal rawVal :: IO (Maybe Text)
        case mPath of
            Just pathname -> sink (toAction pathname)
            Nothing       -> pure ()
    jsSubscribeLaunchQueue cb
#else
launchQueueSub _toAction _sink _getModel = pure ()
#endif

-- Wasm ビルド時は不要な Show 辞書生成を省略してバイナリ肥大化を抑え、ネイティブテスト (shouldBe) のみ維持する。
#ifndef WASM
deriving instance Show AppRoute
deriving instance Show RouteParseResult
deriving instance Show HistoryMode
deriving instance Show PwaShortcutAction
#endif
