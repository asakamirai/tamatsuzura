{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE StandaloneDeriving    #-}

module TamaTsuzura.Client.FileTransfer
    ( -- * エクスポート・インポート型
      ExportSpec(..)
    , ExportTarget(..)
    , ExportBoutenOption(..)
    , ExportConversionOptions(..)
    , defaultExportConversionOptions
    , ExportSiteWarningKind(..)
    , collectExportSiteWarnings
    , encodeExportTargetText
    , decodeExportTargetText
    , encodeExportBoutenOptionText
    , decodeExportBoutenOptionText
    , encodeHtmlBoutenStyleText
    , decodeHtmlBoutenStyleText
    , encodeHtmlWritingDirectionText
    , decodeHtmlWritingDirectionText
    , ImportedFile(..)
    , FileImportError(..)
    , withImportFileName
    , unwrapFileImportError
    , FilePickResult(..)
    , BackupOrZipPickResult(..)
    , ZipEntryReadResult(..)
    , FileDropEvent(..)
    , filePickToBackupOrZipPick
    , FileTransferClient(..)
    , importFileAcceptFilter
      -- * 純粋なファイル名生成・形式推論・インポート変換関数
    , exportMimeType
    , sanitizeExportBaseName
    , buildExportFileName
    , buildExportSpec
    , resolveEffectiveBoutenMode
    , buildConvertedExportFileName
    , buildConvertedExportSpec
    , buildConvertedExportSpecWithGfmBreaks
    , buildConvertedRichHtmlPayload
    , buildBulkExportFileName
    , maxBackupRevisionsPerDoc
    , encodeBulkExportHeader
    , encodeBulkExportHeaderWithOptions
    , encodeBulkExportDocJson
    , encodeBulkExportDocWithRevisionsJson
    , encodeBulkExportFooter
    , buildBulkExportSpec
    , inferDocumentFormatFromFileName
    , deriveTitleFromFileName
    , stripUtf8Bom
    , normalizeLineEndings
    , prepareImportedDocumentRequest
    , prepareImportedDocumentRequestWithFrontmatter
      -- * 純粋な JSFFI 応答デコード関数
    , decodeExportResultJson
    , decodeBulkBeginJson
    , decodeFilePickResultJson
    , decodeBackupOrZipPickResultJson
    , decodeZipEntryReadResultJson
    , decodeFileDropEventJson
      -- * ブラウザ実装・Miso Subscription
    , browserFileTransferClient
    , fileDropSub
    ) where

import           Control.Applicative           ((<|>))
import           Data.Aeson                    (FromJSON(..), ToJSON(..), (.!=), (.:?), (.=))
import qualified Data.Aeson                    as Aeson
import qualified Data.Aeson.KeyMap             as KeyMap
import           Data.Aeson.Types              (Parser)
import qualified Data.ByteString.Lazy          as LazyBS
import qualified Data.Char                     as Char
import           Data.Maybe                    (fromMaybe)
import           Data.Text                     (Text)
import qualified Data.Text                     as Txt
import qualified Data.Text.Encoding            as TxtEnc
import           Data.Time.Clock               (UTCTime)
import           Data.Time.Format              (defaultTimeLocale, formatTime)
import           Miso.Effect                   (Sub)
import           TamaTsuzura.Client.BackupZip
    ( BackupParseError(..)
    , ParsedFrontmatter(..)
    , ZipEntrySpec(..)
    , ZipScanEntry(..)
    , ZipScanIssue(..)
    , clampFolderPathSafe
    , clampTagsSafe
    , clampTitleSafe
    , maxBackupDocumentCount
    , maxBackupFileBytes
    , parseYamlFrontmatter
    )
import           TamaTsuzura.Client.Ffi        (decodeFfiUnit)
import           TamaTsuzura.Client.Ids
    ( BulkStreamTag
    , ImportSessionTag
    , JsHandle(..)
    , ZipReaderTag
    , ZipStreamTag
    , mkJsHandle
    )
import           TamaTsuzura.Client.Markdown
    ( HtmlBoutenStyle(..)
    , HtmlWritingDirection(..)
    , parseMarkdown
    , renderBlocksAsNovelPlainText
    , renderHtmlBodyFragmentWithOptions
    , renderPlainTextAsHtmlBodyFragmentWithOptions
    , renderPlainTextAsHtmlDocumentWithLayout
    , renderStandaloneHtmlDocumentWithOptions
    )
import           TamaTsuzura.Common.Api        (CreateDocumentRequest(..))
import           TamaTsuzura.Common.Document
    ( Document
    , DocumentBody(..)
    , DocumentFormat(..)
    , FolderPath
    , TagSet
    , mkDocumentTitle
    , validateDocumentBody
    )
import           TamaTsuzura.Common.Revision   (RevisionDetail(..))
import           TamaTsuzura.Common.Ruby
    ( BoutenConvertMode(..)
    , MatchOutcome(..)
    , RubyConvertOptions(..)
    , RubyStyle(..)
    , matchAozoraEscapeAt
    , matchBoutenAt
    , matchBraceRubyAt
    , matchExplicitAozoraRubyAt
    , matchKanjiShorthandRubyAt
    , maxRubyBaseLength
    , normalizeRubyText
    , stripRubyText
    )
import           TamaTsuzura.Common.Text       (ToText(..))
import           TamaTsuzura.Common.Validation
    ( ValidationError
    , maxDocumentBodyBytes
    , maxDocumentTitleLength
    )
#ifdef WASM
import           Data.Time.Clock.POSIX         (utcTimeToPOSIXSeconds)
import           GHC.Wasm.Prim                 (JSVal)
import           Miso.DSL                      (asyncCallback1, fromJSVal, toJSVal)
import           TamaTsuzura.Client.BackupZip
    ( backupFileAcceptFilter
    , backupOrZipFileAcceptFilter
    , buildZipExportFileName
    )
import           TamaTsuzura.Common.Preferences (maxUserPreferencesBytes)
#endif

-- | ダウンロード対象テキストファイルの出力仕様。
data ExportSpec = ExportSpec
    { fileName :: !Text
      -- ^ OS 禁止文字を除去済みのダウンロードファイル名
    , mimeType :: !Text
      -- ^ Blob 生成時の MIME タイプ
    , content  :: !Text
      -- ^ UTF-8 本文テキスト
    } deriving (Eq)

-- | 形式変換エクスポートの出力先ターゲット種別。
data ExportTarget
    = ExportOriginal
      -- ^ 原本そのまま (@.md@ / @.txt@)
    | ExportHtml
      -- ^ スタンドアロン HTML (@.html@、ルビ・傍点対応)
    | ExportNarou
      -- ^ 小説家になろう向けテキスト (@.txt@、既定で傍点を 1 文字ルビ展開)
    | ExportKakuyomu
      -- ^ カクヨム向けテキスト (@.txt@、既定で @《《》》@ 維持)
    | ExportAozora
      -- ^ 青空文庫向けテキスト (@.txt@、既定で青空傍点注記)
    | ExportPlainNoBouten
      -- ^ 傍点記法非対応サイト向け汎用テキスト (@.txt@、既定で傍点除去)
    deriving (Eq, Ord, Enum, Bounded)

-- | 外部小説サイト向けテキスト出力時の傍点変換オプション。
data ExportBoutenOption
    = ExportBoutenPreset
      -- ^ 選択した出力ターゲットの標準既定に従う
    | ExportBoutenKakuyomu
      -- ^ カクヨム専用傍点記法 (@《《強調》》@) を出力
    | ExportBoutenRubyDots
      -- ^ 傍点記法非対応サイト向けに 1 文字ずつルビ @・@ へ展開
    | ExportBoutenAozoraNote
      -- ^ 青空文庫注記 (@強調［＃「強調」に傍点］@) へ変換
    | ExportBoutenStrip
      -- ^ 傍点記法を除去して本文のみ出力 (傍点非対応サイト向け)
    deriving (Eq, Ord, Enum, Bounded)

-- | 形式変換エクスポートの選択オプション一式。
data ExportConversionOptions = ExportConversionOptions
    { target               :: !ExportTarget
      -- ^ 出力先ターゲット形式
    , boutenOption         :: !ExportBoutenOption
      -- ^ テキスト出力時の傍点変換モード (傍点記法の有無へ対応)
    , htmlBoutenStyle      :: !HtmlBoutenStyle
      -- ^ HTML 出力時の傍点表現スタイル
    , htmlWritingDirection :: !HtmlWritingDirection
      -- ^ HTML 出力時の書字方向レイアウト (横書き / 縦書き)
    , stripMarkdown        :: !Bool
      -- ^ 外部テキスト出力時に Markdown 装飾記号を除去するか ('FormatMarkdown' 時のみ有効)
    } deriving (Eq)

-- | 形式変換エクスポートの既定オプション (HTML スタンドアロン出力・既定傍点・横書き・装飾保持)。
defaultExportConversionOptions :: ExportConversionOptions
defaultExportConversionOptions = ExportConversionOptions
    { target               = ExportHtml
    , boutenOption         = ExportBoutenPreset
    , htmlBoutenStyle      = HtmlBoutenCss
    , htmlWritingDirection = HtmlWritingHorizontal
    , stripMarkdown        = False
    }

-- | 'ExportTarget' をシリアライズ／DOM @<select>@ 用キー文字列へ変換する。
encodeExportTargetText :: ExportTarget -> Text
encodeExportTargetText ExportOriginal      = "original"
encodeExportTargetText ExportHtml          = "html"
encodeExportTargetText ExportNarou         = "narou"
encodeExportTargetText ExportKakuyomu      = "kakuyomu"
encodeExportTargetText ExportAozora        = "aozora"
encodeExportTargetText ExportPlainNoBouten = "plain_no_bouten"

-- | キー文字列から 'ExportTarget' を安全に復元する（未知値は 'ExportHtml' へフォールバック）。
decodeExportTargetText :: Text -> ExportTarget
decodeExportTargetText "original"        = ExportOriginal
decodeExportTargetText "html"            = ExportHtml
decodeExportTargetText "narou"           = ExportNarou
decodeExportTargetText "kakuyomu"        = ExportKakuyomu
decodeExportTargetText "aozora"          = ExportAozora
decodeExportTargetText "plain_no_bouten" = ExportPlainNoBouten
decodeExportTargetText _                 = ExportHtml

-- | 'ExportBoutenOption' をシリアライズ／DOM @<select>@ 用キー文字列へ変換する。
encodeExportBoutenOptionText :: ExportBoutenOption -> Text
encodeExportBoutenOptionText ExportBoutenPreset     = "preset"
encodeExportBoutenOptionText ExportBoutenKakuyomu   = "kakuyomu"
encodeExportBoutenOptionText ExportBoutenRubyDots   = "ruby_dots"
encodeExportBoutenOptionText ExportBoutenAozoraNote = "aozora_note"
encodeExportBoutenOptionText ExportBoutenStrip      = "strip"

-- | キー文字列から 'ExportBoutenOption' を安全に復元する（未知値は 'ExportBoutenPreset' へフォールバック）。
decodeExportBoutenOptionText :: Text -> ExportBoutenOption
decodeExportBoutenOptionText "kakuyomu"    = ExportBoutenKakuyomu
decodeExportBoutenOptionText "ruby_dots"   = ExportBoutenRubyDots
decodeExportBoutenOptionText "aozora_note" = ExportBoutenAozoraNote
decodeExportBoutenOptionText "strip"       = ExportBoutenStrip
decodeExportBoutenOptionText _             = ExportBoutenPreset

-- | 'HtmlBoutenStyle' をシリアライズ／DOM @<select>@ 用キー文字列へ変換する。
encodeHtmlBoutenStyleText :: HtmlBoutenStyle -> Text
encodeHtmlBoutenStyleText HtmlBoutenCss      = "css"
encodeHtmlBoutenStyleText HtmlBoutenRubyDots = "ruby_dots"
encodeHtmlBoutenStyleText HtmlBoutenStrip    = "strip"

-- | キー文字列から 'HtmlBoutenStyle' を安全に復元する（未知値は 'HtmlBoutenCss' へフォールバック）。
decodeHtmlBoutenStyleText :: Text -> HtmlBoutenStyle
decodeHtmlBoutenStyleText "ruby_dots" = HtmlBoutenRubyDots
decodeHtmlBoutenStyleText "strip"     = HtmlBoutenStrip
decodeHtmlBoutenStyleText _           = HtmlBoutenCss

-- | 'HtmlWritingDirection' をシリアライズ／DOM @<select>@ 用キー文字列へ変換する。
encodeHtmlWritingDirectionText :: HtmlWritingDirection -> Text
encodeHtmlWritingDirectionText HtmlWritingHorizontal = "horizontal"
encodeHtmlWritingDirectionText HtmlWritingVertical   = "vertical"

-- | キー文字列から 'HtmlWritingDirection' を安全に復元する（未知値は 'HtmlWritingHorizontal' へフォールバック）。
decodeHtmlWritingDirectionText :: Text -> HtmlWritingDirection
decodeHtmlWritingDirectionText "vertical" = HtmlWritingVertical
decodeHtmlWritingDirectionText _          = HtmlWritingHorizontal

instance ToJSON ExportConversionOptions where
    toJSON opts = Aeson.object
        [ "target"               .= encodeExportTargetText opts.target
        , "boutenOption"         .= encodeExportBoutenOptionText opts.boutenOption
        , "htmlBoutenStyle"      .= encodeHtmlBoutenStyleText opts.htmlBoutenStyle
        , "htmlWritingDirection" .= encodeHtmlWritingDirectionText opts.htmlWritingDirection
        , "stripMarkdown"        .= opts.stripMarkdown
        ]

instance FromJSON ExportConversionOptions where
    parseJSON = Aeson.withObject "ExportConversionOptions" $ \ obj -> do
        rawTarget   <- obj .:? "target"               .!= "html"
        rawBouten   <- obj .:? "boutenOption"         .!= "preset"
        rawHtmlB    <- obj .:? "htmlBoutenStyle"      .!= "css"
        rawHtmlDir  <- obj .:? "htmlWritingDirection" .!= "horizontal"
        stripMd     <- obj .:? "stripMarkdown"        .!= False
        pure ExportConversionOptions
            { target               = decodeExportTargetText rawTarget
            , boutenOption         = decodeExportBoutenOptionText rawBouten
            , htmlBoutenStyle      = decodeHtmlBoutenStyleText rawHtmlB
            , htmlWritingDirection = decodeHtmlWritingDirectionText rawHtmlDir
            , stripMarkdown        = stripMd
            }

-- | 外部小説投稿サイト向けの形式変換時に検出されるサイト固有制限・記法互換の注意種別 (M67 Phase 3)。
data ExportSiteWarningKind
    = WarnNarouRubyBaseTooLong !Int
      -- ^ 小説家になろう: ルビ親文字が 10 文字を超える箇所数（上限 10 文字）
    | WarnNarouRubyReadingTooLong !Int
      -- ^ 小説家になろう: ルビ読みが 20 文字を超える箇所数（上限 20 文字）
    | WarnNarouKakuyomuBoutenUnsupported !Int
      -- ^ 小説家になろう: 未対応のカクヨム形式傍点 (@《《...》》@) が残存している箇所数
    | WarnKakuyomuRubyBaseTooLong !Int
      -- ^ カクヨム: ルビ親文字が 10 文字を超える箇所数（上限目安 10 文字）
    | WarnKakuyomuRubyReadingTooLong !Int
      -- ^ カクヨム: ルビ読みが 20 文字を超える箇所数（上限目安 20 文字）
    | WarnAozoraRubyLongReading !Int
      -- ^ 青空文庫: ルビ読みが 20 文字を超える箇所数
    | WarnAozoraKakuyomuBoutenUnsupported !Int
      -- ^ 青空文庫: カクヨム形式傍点 (@《《...》》@) が残存している箇所数
    | WarnPlainNoBoutenMarkupRemains !Int
      -- ^ 傍点非対応サイト向け出力: 傍点記法 (@《《...》》@) が残存している箇所数
    | WarnLongBodyChars !Int !Int
      -- ^ 変換後文字数がサイトの 1 話目安上限を超過 (現在文字数, 上限目安)
    deriving (Eq)

-- | 変換済み出力テキストを対象投稿サイトの仕様制限と照合し、注意喚起一覧を純粋に収集する (M67 Phase 3)。
collectExportSiteWarnings :: ExportTarget -> Text -> [ExportSiteWarningKind]
collectExportSiteWarnings ExportOriginal _ = []
collectExportSiteWarnings ExportHtml _     = []
collectExportSiteWarnings tgt convertedText =
    let (longBaseCnt, longReadCnt, boutenCnt) = scanMetrics convertedText
        totalChars :: Int
        totalChars = Txt.length convertedText
    in  case tgt of
            ExportNarou ->
                [ WarnNarouRubyBaseTooLong longBaseCnt           | longBaseCnt > 0 ]
                    <> [ WarnNarouRubyReadingTooLong longReadCnt | longReadCnt > 0 ]
                    <> [ WarnNarouKakuyomuBoutenUnsupported boutenCnt | boutenCnt > 0 ]
                    <> [ WarnLongBodyChars totalChars 70000      | totalChars > 70000 ]
            ExportKakuyomu ->
                [ WarnKakuyomuRubyBaseTooLong longBaseCnt         | longBaseCnt > 0 ]
                    <> [ WarnKakuyomuRubyReadingTooLong longReadCnt | longReadCnt > 0 ]
                    <> [ WarnLongBodyChars totalChars 100000      | totalChars > 100000 ]
            ExportAozora ->
                [ WarnAozoraRubyLongReading longReadCnt              | longReadCnt > 0 ]
                    <> [ WarnAozoraKakuyomuBoutenUnsupported boutenCnt | boutenCnt > 0 ]
            ExportPlainNoBouten ->
                [ WarnPlainNoBoutenMarkupRemains boutenCnt | boutenCnt > 0 ]
  where
    scanMetrics :: Text -> (Int, Int, Int)
    scanMetrics txt =
        foldl' scanLine (0, 0, 0) (Txt.splitOn "\n" txt)

    scanLine :: (Int, Int, Int) -> Text -> (Int, Int, Int)
    scanLine = goLine ""
      where
        recordRuby :: Text -> Text -> (Int, Int, Int) -> (Int, Int, Int)
        recordRuby base reading (!lb, !lr, !bt) =
            let lb' :: Int
                lb' = if Txt.length base > 10 then lb + 1 else lb
                lr' :: Int
                lr' = if Txt.length reading > 20 then lr + 1 else lr
            in  lb' `seq` lr' `seq` (lb', lr', bt)

        goLine :: Text -> (Int, Int, Int) -> Text -> (Int, Int, Int)
        goLine _ acc remTxt | Txt.null remTxt = acc
        goLine pending (!lb, !lr, !bt) remTxt = case Txt.uncons remTxt of
            Nothing -> (lb, lr, bt)
            Just ('《', _)
                | Txt.isPrefixOf "《《" remTxt ->
                    case matchBoutenAt remTxt of
                        MatchFound _ afterClose ->
                            let bt' :: Int
                                bt' = bt + 1
                            in  bt' `seq` goLine "" (lb, lr, bt') afterClose
                        _ ->
                            goLine "" (lb, lr, bt) (Txt.drop 2 remTxt)
                | otherwise ->
                    case matchKanjiShorthandRubyAt pending remTxt of
                        MatchFound (_, base, reading) afterClose ->
                            goLine "" (recordRuby base reading (lb, lr, bt)) afterClose
                        _ ->
                            goLine "" (lb, lr, bt) (Txt.drop 1 remTxt)
            Just (ch, rest)
                | ch == '｜' || ch == '|' ->
                    case matchAozoraEscapeAt remTxt of
                        Just (_, afterEsc) ->
                            goLine "" (lb, lr, bt) afterEsc
                        Nothing ->
                            case matchExplicitAozoraRubyAt remTxt of
                                MatchFound (base, reading) afterClose ->
                                    goLine "" (recordRuby base reading (lb, lr, bt)) afterClose
                                _ ->
                                    goLine "" (lb, lr, bt) rest
                | ch == '{' ->
                    case matchBraceRubyAt remTxt of
                        MatchFound (base, reading) afterClose ->
                            goLine "" (recordRuby base reading (lb, lr, bt)) afterClose
                        _ ->
                            goLine "" (lb, lr, bt) rest
                | otherwise ->
                    let (plain, more) = Txt.break isScanChar rest
                        nextPending :: Text
                        nextPending = Txt.takeEnd (maxRubyBaseLength + 1) (pending <> Txt.cons ch plain)
                    in  goLine nextPending (lb, lr, bt) more

        isScanChar :: Char -> Bool
        isScanChar c = c == '《' || c == '｜' || c == '|' || c == '{'

-- | ブラウザのファイル選択から読み込まれたテキストファイル。
data ImportedFile = ImportedFile
    { fileName :: !Text
      -- ^ 元のファイル名
    , content  :: !Text
      -- ^ UTF-8 デコード済みのファイル内容
    } deriving (Eq)

-- | ファイルインポート処理で発生しうる失敗理由。
data FileImportError
    = ImportFileTooLarge !Int !Int
      -- ^ ファイルサイズが上限 (5 MiB) を超えている (実際バイト数, 上限バイト数)
    | ImportInvalidUtf8 !Text
      -- ^ 有効な UTF-8 テキストではない (バイナリファイル等)
    | ImportValidationFailed !ValidationError
      -- ^ ドメイン検証 (タイトル・本文上限等) に違反した
    | ImportReadFailed !Text
      -- ^ ブラウザ側のファイル読み込みエラー
    | ImportFileErrorWithName !Text !FileImportError
      -- ^ 失敗対象ファイル名を付与したインポートエラー (ファイル名, 基底エラー)
    deriving (Eq)

-- | 非空のファイル名が存在する場合、'FileImportError' にファイル名コンテキストを付与する。
-- 既に 'ImportFileErrorWithName' でラップされている場合やファイル名が空白のみの場合はそのまま返す。
withImportFileName :: Text -> FileImportError -> FileImportError
withImportFileName rawName err = case err of
    ImportFileErrorWithName{} -> err
    _ ->
        let trimmed :: Text
            trimmed = Txt.strip rawName
        in  if Txt.null trimmed
                then err
                else ImportFileErrorWithName trimmed err

-- | 'ImportFileErrorWithName' のラッパを外し、基底の 'FileImportError' を取り出す。
unwrapFileImportError :: FileImportError -> FileImportError
unwrapFileImportError (ImportFileErrorWithName _ inner) = unwrapFileImportError inner
unwrapFileImportError err                               = err

-- | ファイル選択ダイアログの実行結果。
data FilePickResult
    = FilePickSelected !ImportedFile
      -- ^ 単一ファイルが選択され UTF-8 読み込みに成功した
    | FilePickSelectedMany ![ImportedFile] ![FileImportError]
      -- ^ 複数ファイルが選択された (後方互換・テスト用の一括読込結果)
    | FilePickSession !(JsHandle ImportSessionTag) ![Text]
      -- ^ 複数ファイルが選択され、JS 側逐次読込セッションハンドルが発行された (ハンドル, ファイル名一覧)
    | FilePickCancelled
      -- ^ ユーザーがファイル選択をキャンセルした
    | FilePickError !FileImportError
      -- ^ 読み込みまたは事前検証でエラーが発生した
    deriving (Eq)

-- | JSON バックアップまたはフォルダ階層 ZIP アーカイブの選択・事前スキャン結果。
data BackupOrZipPickResult
    = BackupPickCancelled
      -- ^ ファイル選択がキャンセルされた
    | BackupPickJson !ImportedFile
      -- ^ JSON バックアップファイルが選択された
    | BackupPickZip !Text !(JsHandle ZipReaderTag) !Int ![ZipScanEntry] ![ZipScanIssue]
      -- ^ ZIP アーカイブが事前スキャンされた (ファイル名, JS ハンドル, 総ファイル数, 有効エントリ一覧, 個別問題一覧)
    | BackupPickZipError !Text !BackupParseError
      -- ^ ZIP アーカイブの致命的な検証エラー (ファイル名, 解析エラー)
    | BackupPickError !FileImportError
      -- ^ ファイル読込エラー (サイズ超過・UTF-8 不正等)
    deriving (Eq)

-- | JS 側 ZIP インポートセッションからの 1 エントリオンデマンド読込結果。
data ZipEntryReadResult
    = ZipEntryReadOk !Text !Text
      -- ^ 読込成功 (エントリ相対パス, UTF-8 テキスト全文)
    | ZipEntryReadError !Text !Text
      -- ^ 読込失敗 (エラーコード, 詳細メッセージ)
    deriving (Eq)

-- | ワークスペースへのドラッグ＆ドロップ取り込みイベント。
data FileDropEvent
    = FileDropTextPick !FilePickResult ![Text]
      -- ^ @.md@ / @.txt@ ファイルのドロップ結果と、混在してスキップされた未対応ファイル名一覧
    | FileDropBackupOrZip !BackupOrZipPickResult
      -- ^ 単一の @.json@ または @.zip@ バックアップファイルのドロップ結果
    | FileDropUnsupported ![Text]
      -- ^ 未対応拡張子ファイルのみのドロップ (ファイル名一覧)
    | FileDropMixedBackup ![Text]
      -- ^ @.json@ / @.zip@ を含む複数ファイルの同時ドロップ (ファイル名一覧)
    deriving (Eq)

-- | 従来の単一 'FilePickResult' を 'BackupOrZipPickResult' へ変換する (テスト・後方互換用)。
filePickToBackupOrZipPick :: FilePickResult -> BackupOrZipPickResult
filePickToBackupOrZipPick FilePickCancelled             = BackupPickCancelled
filePickToBackupOrZipPick (FilePickSelected imp)        = BackupPickJson imp
filePickToBackupOrZipPick (FilePickSelectedMany (x:_) _) = BackupPickJson x
filePickToBackupOrZipPick (FilePickSelectedMany [] (e:_)) = BackupPickError e
filePickToBackupOrZipPick (FilePickSelectedMany [] [])  = BackupPickCancelled
filePickToBackupOrZipPick (FilePickSession _ _)         = BackupPickCancelled
filePickToBackupOrZipPick (FilePickError err)           = BackupPickError err

-- | 差し替え可能なローカルファイル入出力クライアント抽象。
data FileTransferClient = FileTransferClient
    { exportFile            :: !(ExportSpec -> IO (Either Text ()))
      -- ^ テキストファイルをブラウザからダウンロードする
    , pickImportFile        :: !(IO FilePickResult)
      -- ^ ファイル選択ダイアログを開き、選択されたテキストファイルを読み込む (複数選択時は逐次セッションを返す)
    , readImportSessionFile :: !(JsHandle ImportSessionTag -> Int -> IO FilePickResult)
      -- ^ 逐次マルチファイルインポートセッションから指定インデックスの 1 ファイルを読み込む (ハンドル, 0 始まり添字)
    , abortImportSession    :: !(JsHandle ImportSessionTag -> IO ())
      -- ^ 逐次マルチファイルインポートセッションを終了・解放する
    , pickBackupOrZipFile   :: !(IO BackupOrZipPickResult)
      -- ^ 単一の JSON バックアップ (@.json@) またはフォルダ階層 ZIP (@.zip@) を選択・事前スキャンする
    , readZipImportEntry    :: !(JsHandle ZipReaderTag -> Int -> IO ZipEntryReadResult)
      -- ^ JS 側 ZIP インポートセッションから指定エントリ番号の本文テキストをオンデマンド展開する (ハンドル, エントリ番号)
    , abortZipImport        :: !(JsHandle ZipReaderTag -> IO ())
      -- ^ JS 側 ZIP インポートセッションを終了・メモリ解放する
    , pickPrefsJsonFile     :: !(IO FilePickResult)
      -- ^ 単一の設定定義 JSON ファイル (@.json@、上限 256 KiB) を選択・読み込む
    , beginBulkExport       :: !(UTCTime -> IO (Either Text (JsHandle BulkStreamTag)))
      -- ^ 32-bit Wasm メモリ負荷を抑えるためのストリーミング一括エクスポートを開始し、チャンクハンドルを返す
    , beginBulkExportWithOptions :: !(UTCTime -> Bool -> Bool -> IO (Either Text (JsHandle BulkStreamTag)))
      -- ^ オプション付き (ゴミ箱含む・リビジョン履歴含む) のストリーミング一括エクスポートを開始する (M68 Phase 2)
    , appendBulkExportDoc   :: !(JsHandle BulkStreamTag -> Document -> IO (Either Text ()))
      -- ^ 進行中の一括エクスポートへ文書 1 件を JSON エンコードして逐次追記する
    , appendBulkExportDocWithRevisions :: !(JsHandle BulkStreamTag -> Document -> Maybe [RevisionDetail] -> IO (Either Text ()))
      -- ^ 進行中の一括エクスポートへ文書 1 件と任意リビジョン履歴配列を JSON エンコードして逐次追記する (M68 Phase 2)
    , finishBulkExport      :: !(JsHandle BulkStreamTag -> Int -> IO (Either Text ()))
      -- ^ 進行中の一括エクスポートを完結させ、Blob ダウンロードを実行する (ハンドル, 総件数)
    , abortBulkExport       :: !(JsHandle BulkStreamTag -> IO ())
      -- ^ キャンセル・エラー時に進行中の一括エクスポートチャンクを解放する
    , beginZipExport        :: !(UTCTime -> IO (Either Text (JsHandle ZipStreamTag)))
      -- ^ フォルダ階層付き ZIP 一括エクスポートを開始し、ストリーミングハンドルを返す
    , appendZipExportEntry  :: !(JsHandle ZipStreamTag -> ZipEntrySpec -> IO (Either Text ()))
      -- ^ 進行中の ZIP アーカイブへ 1 文書分のエントリを逐次追記する
    , finishZipExport       :: !(JsHandle ZipStreamTag -> IO (Either Text ()))
      -- ^ 進行中の ZIP アーカイブを完結させ、@.zip@ Blob ダウンロードを実行する
    , abortZipExport        :: !(JsHandle ZipStreamTag -> IO ())
      -- ^ キャンセル・エラー時に進行中の ZIP ライタとバッファを解放する
    , copyText              :: !(Text -> IO (Either Text ()))
      -- ^ テキストをブラウザのクリップボードへコピーする
    , copyRichHtml          :: !(Text -> Text -> IO (Either Text ()))
      -- ^ HTML フラグメント (@text/html@) およびプレーンテキスト代替 (@text/plain@) をリッチテキストとしてクリップボードへコピーする (M67 Phase 3)
    }

-- | ファイル選択ダイアログの @accept@ 属性値。
importFileAcceptFilter :: Text
importFileAcceptFilter = ".md,.markdown,.mkd,.mdown,.txt,.text,text/markdown,text/plain"

-- | エクスポートファイル名のベース部最大文字数 (拡張子を含めて各 OS の 255 バイト制限に余裕を持たせる)。
maxExportBaseNameLength :: Int
maxExportBaseNameLength = 80

-- | 'DocumentFormat' に対応する UTF-8 MIME タイプを返す。
exportMimeType :: DocumentFormat -> Text
exportMimeType FormatMarkdown  = "text/markdown;charset=utf-8"
exportMimeType FormatPlainText = "text/plain;charset=utf-8"

-- | 任意のタイトル文字列を各 OS で安全に保存可能なファイル名ベース文字列へ正規化する。
-- パス区切り・OS 禁止文字・制御文字を @_@ へ置換し、前後空白と先頭/末尾ドットを取り除いたうえで、
-- 空になる場合は @"untitled"@ へフォールバックする。
sanitizeExportBaseName :: Text -> Text
sanitizeExportBaseName raw =
    let replaced :: Text
        replaced = Txt.map replaceForbidden raw

        trimmed :: Text
        trimmed = Txt.dropWhileEnd isEdgeNoise (Txt.dropWhile isEdgeNoise replaced)

        collapsed :: Text
        collapsed = collapseUnderscores trimmed

        shortened :: Text
        shortened = Txt.dropWhileEnd isEdgeNoise (Txt.take maxExportBaseNameLength collapsed)
    in  if Txt.null shortened then "untitled" else shortened
  where
    replaceForbidden :: Char -> Char
    replaceForbidden ch
        | Char.isControl ch || isForbiddenFileChar ch = '_'
        | otherwise                                   = ch

    isForbiddenFileChar :: Char -> Bool
    isForbiddenFileChar ch =
        ch `elem` ['/', '\\', ':', '*', '?', '"', '<', '>', '|']

    isEdgeNoise :: Char -> Bool
    isEdgeNoise ch = Char.isSpace ch || ch == '.'

    collapseUnderscores :: Text -> Text
    collapseUnderscores txt =
        case Txt.uncons txt of
            Nothing -> ""
            Just _  -> Txt.intercalate "_" (filter (not . Txt.null) (Txt.splitOn "_" txt))

-- | タイトルとフォーマットから拡張子付きのダウンロードファイル名を構築する。
-- すでにフォーマットと一致する拡張子で終わっている場合は二重付与しない。
buildExportFileName :: Text -> DocumentFormat -> Text
buildExportFileName titleInput fmt =
    let base :: Text
        base = sanitizeExportBaseName titleInput

        lowerBase :: Text
        lowerBase = Txt.toLower base
    in  case fmt of
            FormatMarkdown
                | Txt.isSuffixOf ".md" lowerBase || Txt.isSuffixOf ".markdown" lowerBase -> base
                | otherwise -> base <> ".md"
            FormatPlainText
                | Txt.isSuffixOf ".txt" lowerBase -> base
                | otherwise -> base <> ".txt"

-- | タイトル・本文・フォーマットから 'ExportSpec' を構築する。
buildExportSpec :: Text -> DocumentBody -> DocumentFormat -> ExportSpec
buildExportSpec titleInput body fmt = ExportSpec
    { fileName = buildExportFileName titleInput fmt
    , mimeType = exportMimeType fmt
    , content  = toText body
    }

-- | 出力ターゲットとユーザー指定の 'ExportBoutenOption' から実効的な 'BoutenConvertMode' を解決する。
resolveEffectiveBoutenMode :: ExportTarget -> ExportBoutenOption -> BoutenConvertMode
resolveEffectiveBoutenMode tgt opt = case opt of
    ExportBoutenKakuyomu   -> BoutenKeepKakuyomu
    ExportBoutenRubyDots   -> BoutenToRubyDots
    ExportBoutenAozoraNote -> BoutenToAozoraNote
    ExportBoutenStrip      -> BoutenStrip
    ExportBoutenPreset     -> case tgt of
        ExportNarou         -> BoutenToRubyDots
        ExportKakuyomu      -> BoutenKeepKakuyomu
        ExportAozora        -> BoutenToAozoraNote
        ExportPlainNoBouten -> BoutenStrip
        ExportOriginal      -> BoutenKeepKakuyomu
        ExportHtml          -> BoutenKeepKakuyomu

-- | 形式変換エクスポート向けのダウンロードファイル名を生成する。
buildConvertedExportFileName :: Text -> DocumentFormat -> ExportTarget -> Text
buildConvertedExportFileName titleInput fmt tgt = case tgt of
    ExportOriginal ->
        buildExportFileName titleInput fmt
    ExportHtml ->
        base <> ".html"
    ExportNarou ->
        base <> "-narou.txt"
    ExportKakuyomu ->
        base <> "-kakuyomu.txt"
    ExportAozora ->
        base <> "-aozora.txt"
    ExportPlainNoBouten ->
        base <> "-plain.txt"
  where
    base :: Text
    base = stripKnownExportSuffix (sanitizeExportBaseName titleInput)

stripKnownExportSuffix :: Text -> Text
stripKnownExportSuffix name =
    let lower :: Text
        lower = Txt.toLower name
        exts :: [Text]
        exts = [".markdown", ".md", ".txt", ".html", ".htm"]
    in  case filter (`Txt.isSuffixOf` lower) exts of
            (ext : _) ->
                let trimmed :: Text
                    trimmed = Txt.take (Txt.length name - Txt.length ext) name
                in  if Txt.null trimmed then "untitled" else trimmed
            [] -> name

-- | 指定した 'ExportConversionOptions' に従い、原本・HTML・外部小説サイト向けテキストの 'ExportSpec' を構築する。
buildConvertedExportSpec ::
       Text
    -> DocumentBody
    -> DocumentFormat
    -> ExportConversionOptions
    -> ExportSpec
buildConvertedExportSpec = buildConvertedExportSpecWithGfmBreaks False

-- | GFM 単一改行反映設定を指定して、形式変換エクスポートの 'ExportSpec' を構築する (M67 Phase 1)。
buildConvertedExportSpecWithGfmBreaks ::
       Bool
    -> Text
    -> DocumentBody
    -> DocumentFormat
    -> ExportConversionOptions
    -> ExportSpec
buildConvertedExportSpecWithGfmBreaks gfmBreaks titleInput body fmt opts = case opts.target of
    ExportOriginal ->
        buildExportSpec titleInput body fmt
    ExportHtml ->
        let htmlContent :: Text
            htmlContent = case fmt of
                FormatMarkdown ->
                    renderStandaloneHtmlDocumentWithOptions
                        titleInput
                        opts.htmlBoutenStyle
                        opts.htmlWritingDirection
                        gfmBreaks
                        (parseMarkdown (toText body))
                FormatPlainText ->
                    renderPlainTextAsHtmlDocumentWithLayout
                        titleInput
                        opts.htmlBoutenStyle
                        opts.htmlWritingDirection
                        (toText body)
        in  ExportSpec
                { fileName = buildConvertedExportFileName titleInput fmt ExportHtml
                , mimeType = "text/html;charset=utf-8"
                , content  = htmlContent
                }
    tgt ->
        let effectiveBouten :: BoutenConvertMode
            effectiveBouten = resolveEffectiveBoutenMode tgt opts.boutenOption

            convertedText :: Text
            convertedText
                | opts.stripMarkdown && fmt == FormatMarkdown =
                    renderBlocksAsNovelPlainText RubyAozoraAuto effectiveBouten (parseMarkdown (toText body))
                | otherwise =
                    let convertOpts :: RubyConvertOptions
                        convertOpts = RubyConvertOptions
                            { rubyStyle             = RubyAozoraAuto
                            , boutenMode            = effectiveBouten
                            , convertBackslashAngle = True
                            }
                    in  normalizeRubyText convertOpts (toText body)
        in  ExportSpec
                { fileName = buildConvertedExportFileName titleInput fmt tgt
                , mimeType = "text/plain;charset=utf-8"
                , content  = convertedText
                }

-- | HTML 出力形式のリッチテキストコピー (@text/html@ + @text/plain@ 代替) 用ペイロード @(htmlFragment, plainFallback)@ を構築する (M67 Phase 3)。
buildConvertedRichHtmlPayload ::
       Bool
    -> DocumentBody
    -> DocumentFormat
    -> ExportConversionOptions
    -> (Text, Text)
buildConvertedRichHtmlPayload gfmBreaks body fmt opts =
    let rawBody :: Text
        rawBody = toText body

        htmlFrag :: Text
        htmlFrag = case fmt of
            FormatMarkdown ->
                renderHtmlBodyFragmentWithOptions
                    opts.htmlBoutenStyle
                    opts.htmlWritingDirection
                    gfmBreaks
                    (parseMarkdown rawBody)
            FormatPlainText ->
                renderPlainTextAsHtmlBodyFragmentWithOptions
                    opts.htmlBoutenStyle
                    opts.htmlWritingDirection
                    rawBody

        plainFallback :: Text
        plainFallback = case fmt of
            FormatMarkdown  -> renderBlocksAsNovelPlainText RubyAozoraAuto BoutenStrip (parseMarkdown rawBody)
            FormatPlainText -> stripRubyText True rawBody
    in  (htmlFrag, plainFallback)

-- | 一括エクスポート用の日付付き JSON ファイル名を生成する。
buildBulkExportFileName :: UTCTime -> Text
buildBulkExportFileName exportedAt =
    let dateSuffix :: Text
        dateSuffix = Txt.pack (formatTime defaultTimeLocale "%Y-%m-%d" exportedAt)
    in  "tamatsuzura-backup-" <> dateSuffix <> ".json"

-- | 完全バックアップ時に 1 文書あたり出力するリビジョン履歴の上限件数。
-- 共有ホスティング CGI 環境での過大なリクエスト連鎖と 32-bit Wasm メモリ圧迫を防ぐ。
maxBackupRevisionsPerDoc :: Int
maxBackupRevisionsPerDoc = 200

-- | ストリーミング一括エクスポートの JSON ヘッダ部を生成する。
encodeBulkExportHeader :: UTCTime -> Text
encodeBulkExportHeader exportedAt =
    encodeBulkExportHeaderWithOptions exportedAt False False

-- | オプション付きストリーミング一括エクスポートの JSON ヘッダ部を生成する (M68 Phase 2)。
-- 既定 (ゴミ箱・履歴とも無効) の場合は従来と完全同一のヘッダを生成し後方互換を保つ。
encodeBulkExportHeaderWithOptions :: UTCTime -> Bool -> Bool -> Text
encodeBulkExportHeaderWithOptions exportedAt includeTrashed includeRevisions =
    let tsJson :: Text
        tsJson = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (Aeson.encode exportedAt))

        optFields :: Text
        optFields
            | not includeTrashed && not includeRevisions = ""
            | otherwise =
                ",\"include_trashed\":"
                    <> (if includeTrashed then "true" else "false")
                    <> ",\"include_revisions\":"
                    <> (if includeRevisions then "true" else "false")
    in  "{\"version\":1,\"exported_at\":" <> tsJson <> optFields <> ",\"documents\":["

-- | ストリーミング一括エクスポートの 1 文書分 JSON 断片を生成する。
encodeBulkExportDocJson :: Document -> Text
encodeBulkExportDocJson =
    TxtEnc.decodeUtf8Lenient . LazyBS.toStrict . Aeson.encode

-- | 文書 1 件と任意リビジョン履歴配列を結合した JSON 断片を生成する (M68 Phase 2)。
-- @Nothing@ 指定時は 'encodeBulkExportDocJson' と完全に一致する。
encodeBulkExportDocWithRevisionsJson :: Document -> Maybe [RevisionDetail] -> Text
encodeBulkExportDocWithRevisionsJson doc Nothing = encodeBulkExportDocJson doc
encodeBulkExportDocWithRevisionsJson doc (Just revDetails) =
    case Aeson.toJSON doc of
        Aeson.Object obj ->
            let revVals :: [Aeson.Value]
                revVals = map encodeRevisionBackupEntry revDetails

                mergedObj :: Aeson.Object
                mergedObj = KeyMap.insert "revisions" (Aeson.toJSON revVals) obj
            in  TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (Aeson.encode (Aeson.Object mergedObj)))
        other ->
            TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (Aeson.encode other))
  where
    encodeRevisionBackupEntry :: RevisionDetail -> Aeson.Value
    encodeRevisionBackupEntry rev = Aeson.object
        [ "revision"       .= rev.revision
        , "title"          .= rev.title
        , "format"         .= rev.format
        , "body"           .= rev.body
        , "note"           .= rev.note
        , "snapshot_label" .= rev.snapshotLabel
        , "added_lines"    .= rev.addedLines
        , "removed_lines"  .= rev.removedLines
        , "created_at"     .= rev.createdAt
        ]

-- | ストリーミング一括エクスポートの JSON フッタ部を生成する。
encodeBulkExportFooter :: Int -> Text
encodeBulkExportFooter docCount =
    "],\"document_count\":" <> Txt.pack (show docCount) <> "}"

-- | 複数文書を JSON バックアップバンドルとして一括エクスポートするための 'ExportSpec' を構築する。
buildBulkExportSpec :: UTCTime -> [Document] -> ExportSpec
buildBulkExportSpec exportedAt docs =
    let payload :: Aeson.Value
        payload = Aeson.object
            [ "version"        Aeson..= (1 :: Int)
            , "exported_at"    Aeson..= exportedAt
            , "document_count" Aeson..= length docs
            , "documents"      Aeson..= docs
            ]
    in  ExportSpec
            { fileName = buildBulkExportFileName exportedAt
            , mimeType = "application/json;charset=utf-8"
            , content  = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (Aeson.encode payload))
            }

-- | インポートされたファイル名の拡張子から 'DocumentFormat' を推論する。
inferDocumentFormatFromFileName :: Text -> DocumentFormat
inferDocumentFormatFromFileName fileName =
    let lower :: Text
        lower = Txt.toLower (Txt.strip fileName)
    in  if any (`Txt.isSuffixOf` lower) markdownExtensions
            then FormatMarkdown
            else FormatPlainText

-- | インポートされたファイル名から文書タイトル候補を生成する。
-- パス区切りと既知拡張子を取り除き、制御文字を空白へ置換して 'maxDocumentTitleLength' 以内に収める。
deriveTitleFromFileName :: Text -> Text
deriveTitleFromFileName rawName =
    let lastSeg :: Text
        lastSeg = Txt.strip (extractFileNameSegment rawName)

        stem :: Text
        stem = stripKnownExtension lastSeg

        cleaned :: Text
        cleaned = Txt.strip (Txt.map replaceControl stem)
    in  Txt.take maxDocumentTitleLength cleaned
  where
    extractFileNameSegment :: Text -> Text
    extractFileNameSegment txt =
        case reverse (Txt.split isPathSep txt) of
            (seg : _) -> seg
            []        -> txt

    isPathSep :: Char -> Bool
    isPathSep ch = ch == '/' || ch == '\\'

    replaceControl :: Char -> Char
    replaceControl ch
        | Char.isControl ch = ' '
        | otherwise         = ch

    stripKnownExtension :: Text -> Text
    stripKnownExtension name =
        let lower :: Text
            lower = Txt.toLower name
        in  case filter (`Txt.isSuffixOf` lower) knownImportExtensions of
                (ext : _) -> Txt.take (Txt.length name - Txt.length ext) name
                []        -> name

-- | UTF-8 BOM (@U+FEFF@) が先頭にある場合のみ取り除く。
stripUtf8Bom :: Text -> Text
stripUtf8Bom txt = fromMaybe txt (Txt.stripPrefix "\xFEFF" txt)

-- | 改行コード (@CRLF@ / 単独 @CR@) を @LF@ へ正規化する。
-- Windows 等で作成されたファイルを取り込んだ後、CodeMirror 6 (@LF@ 基準) で編集した際に
-- 全行が改行差分による偽競合になるのを防ぐ。
normalizeLineEndings :: Text -> Text
normalizeLineEndings = Txt.replace "\r" "\n" . Txt.replace "\r\n" "\n"

-- | 読み込まれたファイルと現在のフォルダ・タグ選択から、
-- ドメイン検証済みの @POST /api/documents@ 用 'CreateDocumentRequest' を構築する。
prepareImportedDocumentRequest ::
       ImportedFile
    -> Maybe FolderPath
    -> TagSet
    -> Either FileImportError CreateDocumentRequest
prepareImportedDocumentRequest = prepareImportedDocumentRequestWithFrontmatter False

-- | 読み込まれたファイルと現在のフォルダ・タグ選択から 'CreateDocumentRequest' を構築する。
-- 第 1 引数が 'True' かつ Markdown ファイルの場合、先頭の有効な YAML Frontmatter から
-- タイトル・形式・フォルダ・タグ・ピン留めを安全クランプ付きで復元し、本文から Frontmatter を剥離する。
prepareImportedDocumentRequestWithFrontmatter ::
       Bool
    -> ImportedFile
    -> Maybe FolderPath
    -> TagSet
    -> Either FileImportError CreateDocumentRequest
prepareImportedDocumentRequestWithFrontmatter parseFrontmatter imported mFolder tags = do
    let derivedTitle :: Text
        derivedTitle = deriveTitleFromFileName imported.fileName

        inferredFormat :: DocumentFormat
        inferredFormat = inferDocumentFormatFromFileName imported.fileName
    if parseFrontmatter && inferredFormat == FormatMarkdown
        then case parseYamlFrontmatter imported.content of
            Just (fm, strippedBody) -> do
                let cleanBody :: DocumentBody
                    cleanBody = DocumentBody (normalizeLineEndings strippedBody)
                validTitle <- case fm.fmTitle of
                    Just rawTitle -> Right (clampTitleSafe rawTitle)
                    Nothing       -> mapValidation (mkDocumentTitle derivedTitle)
                validBody <- mapValidation (validateDocumentBody cleanBody)
                let resolvedFormat :: DocumentFormat
                    resolvedFormat = fromMaybe inferredFormat fm.fmFormat

                    resolvedFolder :: Maybe FolderPath
                    resolvedFolder = case fm.fmFolder of
                        Nothing         -> mFolder
                        Just Nothing    -> Nothing
                        Just (Just raw) -> clampFolderPathSafe raw

                    resolvedTags :: TagSet
                    resolvedTags = maybe tags clampTagsSafe fm.fmTags

                    resolvedPinned :: Bool
                    resolvedPinned = fromMaybe False fm.fmIsPinned
                Right CreateDocumentRequest
                    { title         = validTitle
                    , body          = validBody
                    , format        = resolvedFormat
                    , folder        = resolvedFolder
                    , tags          = resolvedTags
                    , isPinned      = resolvedPinned
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
            Nothing -> buildPlain derivedTitle inferredFormat
        else buildPlain derivedTitle inferredFormat
  where
    buildPlain :: Text -> DocumentFormat -> Either FileImportError CreateDocumentRequest
    buildPlain derivedTitle inferredFormat = do
        let cleanBody :: DocumentBody
            cleanBody = DocumentBody (normalizeLineEndings (stripUtf8Bom imported.content))
        validTitle <- mapValidation (mkDocumentTitle derivedTitle)
        validBody  <- mapValidation (validateDocumentBody cleanBody)
        Right CreateDocumentRequest
            { title         = validTitle
            , body          = validBody
            , format        = inferredFormat
            , folder        = mFolder
            , tags          = tags
            , isPinned      = False
            , revisionNote  = Nothing
            , snapshotLabel = Nothing
            }

    mapValidation :: Either ValidationError a -> Either FileImportError a
    mapValidation (Left err)  = Left (ImportValidationFailed err)
    mapValidation (Right val) = Right val

-- | JSFFI の @exportTextFile()@ 応答 JSON をデコードする。
decodeExportResultJson :: Text -> Either Text ()
decodeExportResultJson = decodeOkResultJson "export" "File export failed"

-- | JSFFI の統一結果エンベロープ (@{ ok: true, data }@ / @{ ok: false, code, message }@)
-- およびレガシー @{ ok, error }@ 応答 JSON を汎用デコードする。
decodeOkResultJson :: Text -> Text -> Text -> Either Text ()
decodeOkResultJson = decodeFfiUnit

instance FromJSON ImportedFile where
    parseJSON = Aeson.withObject "ImportedFile" $ \ obj ->
        ImportedFile
            <$> obj Aeson..: "fileName"
            <*> obj Aeson..: "content"

parseImportErrorObject :: Aeson.Object -> Parser FileImportError
parseImportErrorObject obj = do
    code <- obj Aeson..:? "code" Aeson..!= ("read_failed" :: Text)
    mFileName <- obj Aeson..:? "fileName"
    baseErr <- case code of
        "too_large" -> do
            actualRaw <- obj Aeson..:? "actualBytes" Aeson..!= toInteger (maxDocumentBodyBytes + 1)
            limitRaw  <- obj Aeson..:? "maxBytes"    Aeson..!= toInteger maxDocumentBodyBytes
            pure (ImportFileTooLarge (clampNonNegInt actualRaw) (clampNonNegInt limitRaw))
        "invalid_utf8" -> do
            msg <- obj Aeson..:? "message" Aeson..!= "Invalid UTF-8 file"
            pure (ImportInvalidUtf8 msg)
        _ -> do
            msg <- obj Aeson..:? "message" Aeson..!= "Failed to read file"
            pure (ImportReadFailed msg)
    pure (maybe baseErr (`withImportFileName` baseErr) mFileName)
  where
    clampNonNegInt :: Integer -> Int
    clampNonNegInt n
        | n < 0                               = 0
        | n > toInteger (maxBound :: Int)     = maxBound :: Int
        | otherwise                           = fromInteger n

instance FromJSON FileImportError where
    parseJSON = Aeson.withObject "FileImportError" parseImportErrorObject

parseFilePickBodyObject :: Aeson.Object -> Parser FilePickResult
parseFilePickBodyObject obj = do
    statusText <- obj Aeson..: "status" :: Parser Text
    case statusText of
        "cancelled" -> pure FilePickCancelled
        "selected"  -> do
            name <- obj Aeson..: "fileName"
            body <- obj Aeson..: "content"
            pure $ FilePickSelected ImportedFile
                { fileName = name
                , content  = body
                }
        "selected_many" -> do
            files  <- obj Aeson..:? "files"  Aeson..!= []
            errors <- obj Aeson..:? "errors" Aeson..!= []
            pure (FilePickSelectedMany files errors)
        "session" -> do
            handle    <- obj Aeson..:  "handle"
            fileNames <- obj Aeson..:? "fileNames" Aeson..!= []
            pure (FilePickSession (mkJsHandle handle) fileNames)
        "error" ->
            FilePickError <$> parseImportErrorObject obj
        other ->
            fail ("Unknown file pick status: " <> Txt.unpack other)

instance FromJSON FilePickResult where
    parseJSON = Aeson.withObject "FilePickResult" $ \ obj -> do
        mOk <- obj Aeson..:? "ok" :: Parser (Maybe Bool)
        case mOk of
            Just True -> do
                inner <- obj Aeson..: "data"
                Aeson.withObject "FilePickResultData" parseFilePickBodyObject inner
            Just False -> do
                mInner <- obj Aeson..:? "data"
                case mInner of
                    Just (Aeson.Object errObj) -> FilePickError <$> parseImportErrorObject errObj
                    _                          -> FilePickError <$> parseImportErrorObject obj
            Nothing ->
                parseFilePickBodyObject obj

-- | JSFFI の @pickTextFile()@ 応答 JSON を 'FilePickResult' へ純粋にデコードする。
decodeFilePickResultJson :: Text -> FilePickResult
decodeFilePickResultJson rawJson =
    case Aeson.eitherDecodeStrict' (TxtEnc.encodeUtf8 rawJson) of
        Left parseErr ->
            FilePickError (ImportReadFailed ("Malformed JSFFI file picker payload: " <> Txt.pack parseErr))
        Right res -> res

clampNonNegIntFromInteger :: Integer -> Int
clampNonNegIntFromInteger n
    | n < 0                           = 0
    | n > toInteger (maxBound :: Int) = maxBound :: Int
    | otherwise                       = fromInteger n

parseBackupOrZipBodyObject :: Aeson.Object -> Parser BackupOrZipPickResult
parseBackupOrZipBodyObject obj = do
    kindText <- obj Aeson..: "kind" :: Parser Text
    case kindText of
        "cancelled" -> pure BackupPickCancelled
        "json" -> do
            name <- obj Aeson..: "fileName"
            body <- obj Aeson..: "content"
            pure $ BackupPickJson ImportedFile
                { fileName = name
                , content  = body
                }
        "zip" -> do
            name     <- obj Aeson..:  "fileName"
            handle   <- obj Aeson..:  "handle"
            totalCnt <- obj Aeson..:  "totalEntryCount"
            entries  <- obj Aeson..:? "entries" Aeson..!= []
            issues   <- obj Aeson..:? "issues"  Aeson..!= []
            pure (BackupPickZip name (mkJsHandle handle) totalCnt entries issues)
        "zip_error" -> do
            name   <- obj Aeson..:? "fileName" Aeson..!= ""
            code   <- obj Aeson..:? "code"     Aeson..!= ("zip_malformed" :: Text)
            detail <- obj Aeson..:? "message"  Aeson..!= ("Malformed ZIP archive" :: Text)
            parseErr <- case code of
                "too_large" -> do
                    actualRaw <- obj Aeson..:? "actualBytes" Aeson..!= toInteger (maxBackupFileBytes + 1)
                    limitRaw  <- obj Aeson..:? "maxBytes"    Aeson..!= toInteger maxBackupFileBytes
                    pure (BackupFileTooLarge (clampNonNegIntFromInteger actualRaw) (clampNonNegIntFromInteger limitRaw))
                "zip_encrypted" ->
                    pure BackupZipEncrypted
                "zip_unsupported_method" ->
                    pure (BackupZipUnsupportedMethod detail)
                "zip_bomb" ->
                    pure (BackupZipBomb detail)
                "zip_path_traversal" ->
                    pure (BackupZipPathTraversal detail)
                "zip_empty" ->
                    pure BackupZipEmpty
                "zip_too_many_entries" -> do
                    actualRaw <- obj Aeson..:? "actualCount" Aeson..!= toInteger (maxBackupDocumentCount + 1)
                    limitRaw  <- obj Aeson..:? "maxCount"    Aeson..!= toInteger maxBackupDocumentCount
                    pure (BackupZipTooManyEntries (clampNonNegIntFromInteger actualRaw) (clampNonNegIntFromInteger limitRaw))
                _ ->
                    pure (BackupZipMalformed detail)
            pure (BackupPickZipError name parseErr)
        "error" ->
            BackupPickError <$> parseImportErrorObject obj
        other ->
            fail ("Unknown backup/zip pick kind: " <> Txt.unpack other)

instance FromJSON BackupOrZipPickResult where
    parseJSON = Aeson.withObject "BackupOrZipPickResult" $ \ obj -> do
        mOk <- obj Aeson..:? "ok" :: Parser (Maybe Bool)
        case mOk of
            Just True -> do
                inner <- obj Aeson..: "data"
                Aeson.withObject "BackupOrZipPickResultData" parseBackupOrZipBodyObject inner
            Just False -> do
                mInner <- obj Aeson..:? "data"
                case mInner of
                    Just (Aeson.Object errObj) ->
                        parseBackupOrZipBodyObject errObj
                    _ ->
                        BackupPickError <$> parseImportErrorObject obj
            Nothing ->
                parseBackupOrZipBodyObject obj

-- | JSFFI の @pickBackupOrZipFile()@ 応答 JSON を 'BackupOrZipPickResult' へ純粋にデコードする。
decodeBackupOrZipPickResultJson :: Text -> BackupOrZipPickResult
decodeBackupOrZipPickResultJson rawJson =
    case Aeson.eitherDecodeStrict' (TxtEnc.encodeUtf8 rawJson) of
        Left parseErr ->
            BackupPickError (ImportReadFailed ("Malformed JSFFI backup/zip picker payload: " <> Txt.pack parseErr))
        Right res -> res

instance FromJSON ZipEntryReadResult where
    parseJSON = Aeson.withObject "ZipEntryReadResult" $ \ obj -> do
        isOk <- obj Aeson..: "ok"
        if isOk
            then do
                mData <- obj Aeson..:? "data"
                case mData of
                    Just (Aeson.Object dObj) ->
                        ZipEntryReadOk
                            <$> dObj Aeson..: "entryPath"
                            <*> dObj Aeson..: "content"
                    _ ->
                        ZipEntryReadOk
                            <$> obj Aeson..: "entryPath"
                            <*> obj Aeson..: "content"
            else ZipEntryReadError
                <$> obj Aeson..:? "code"    Aeson..!= ("corrupt_entry" :: Text)
                <*> obj Aeson..:? "message" Aeson..!= ("Failed to read ZIP entry" :: Text)

-- | JSFFI の @readZipImportEntry()@ 応答 JSON を 'ZipEntryReadResult' へ純粋にデコードする。
decodeZipEntryReadResultJson :: Text -> ZipEntryReadResult
decodeZipEntryReadResultJson rawJson =
    case Aeson.eitherDecodeStrict' (TxtEnc.encodeUtf8 rawJson) of
        Left parseErr ->
            ZipEntryReadError "malformed_payload" ("Malformed JSFFI ZIP entry payload: " <> Txt.pack parseErr)
        Right res -> res

instance FromJSON FileDropEvent where
    parseJSON = Aeson.withObject "FileDropEvent" $ \ obj -> do
        evKind <- obj Aeson..: "eventKind" :: Parser Text
        case evKind of
            "text_pick" -> do
                pickRes     <- obj Aeson..:  "payload"
                unsupported <- obj Aeson..:? "unsupportedFileNames" Aeson..!= []
                pure (FileDropTextPick pickRes unsupported)
            "backup_or_zip" -> do
                bzRes <- obj Aeson..: "payload"
                pure (FileDropBackupOrZip bzRes)
            "unsupported" -> do
                names <- obj Aeson..:? "fileNames" Aeson..!= []
                pure (FileDropUnsupported names)
            "mixed_backup_drop" -> do
                names <- obj Aeson..:? "fileNames" Aeson..!= []
                pure (FileDropMixedBackup names)
            other ->
                fail ("Unknown file drop eventKind: " <> Txt.unpack other)

-- | JSFFI のドラッグ＆ドロップイベント JSON を 'FileDropEvent' へ純粋にデコードする。
decodeFileDropEventJson :: Text -> Either Text FileDropEvent
decodeFileDropEventJson rawJson =
    case Aeson.eitherDecodeStrict' (TxtEnc.encodeUtf8 rawJson) of
        Left parseErr -> Left ("Malformed JSFFI file drop payload: " <> Txt.pack parseErr)
        Right evt     -> Right evt

markdownExtensions :: [Text]
markdownExtensions =
    [ ".markdown"
    , ".mdown"
    , ".mkd"
    , ".md"
    ]

knownImportExtensions :: [Text]
knownImportExtensions =
    markdownExtensions <>
    [ ".text"
    , ".txt"
    ]

#ifdef WASM
foreign import javascript unsafe
    "(() => { const f = globalThis.__tamatsuzura && globalThis.__tamatsuzura.files; if (f && typeof f.exportTextFile === 'function') { return f.exportTextFile($1, $2, $3); } return JSON.stringify({ ok: false, code: 'bridge_unavailable', message: 'File transfer bridge is unavailable' }); })()"
    jsExportTextFile :: JSVal -> JSVal -> JSVal -> IO JSVal

foreign import javascript safe
    "(async () => { const f = globalThis.__tamatsuzura && globalThis.__tamatsuzura.files; if (f && typeof f.pickTextFile === 'function') { return await f.pickTextFile($1, $2); } return JSON.stringify({ ok: false, code: 'read_failed', message: 'File transfer bridge is unavailable', data: { code: 'read_failed', message: 'File transfer bridge is unavailable' } }); })()"
    jsPickTextFile :: JSVal -> Int -> IO JSVal

foreign import javascript unsafe
    "(() => { const f = globalThis.__tamatsuzura && globalThis.__tamatsuzura.files; if (f && typeof f.beginBulkExport === 'function') { return f.beginBulkExport($1, $2); } return JSON.stringify({ ok: false, code: 'bridge_unavailable', message: 'File transfer bridge is unavailable' }); })()"
    jsBeginBulkExport :: JSVal -> JSVal -> IO JSVal

foreign import javascript unsafe
    "(() => { const f = globalThis.__tamatsuzura && globalThis.__tamatsuzura.files; if (f && typeof f.appendBulkExportChunk === 'function') { return f.appendBulkExportChunk($1, $2); } return JSON.stringify({ ok: false, code: 'bridge_unavailable', message: 'File transfer bridge is unavailable' }); })()"
    jsAppendBulkExportChunk :: Int -> JSVal -> IO JSVal

foreign import javascript unsafe
    "(() => { const f = globalThis.__tamatsuzura && globalThis.__tamatsuzura.files; if (f && typeof f.finishBulkExport === 'function') { return f.finishBulkExport($1, $2); } return JSON.stringify({ ok: false, code: 'bridge_unavailable', message: 'File transfer bridge is unavailable' }); })()"
    jsFinishBulkExport :: Int -> JSVal -> IO JSVal

foreign import javascript unsafe
    "(() => { const f = globalThis.__tamatsuzura && globalThis.__tamatsuzura.files; if (f && typeof f.abortBulkExport === 'function') { f.abortBulkExport($1); } })()"
    jsAbortBulkExport :: Int -> IO ()

foreign import javascript safe
    "(async () => { const f = globalThis.__tamatsuzura && globalThis.__tamatsuzura.files; if (f && typeof f.pickSingleTextFile === 'function') { return await f.pickSingleTextFile($1, $2); } return JSON.stringify({ ok: false, code: 'read_failed', message: 'File transfer bridge is unavailable', data: { code: 'read_failed', message: 'File transfer bridge is unavailable' } }); })()"
    jsPickSingleTextFile :: JSVal -> Int -> IO JSVal

foreign import javascript safe
    "(async () => { const f = globalThis.__tamatsuzura && globalThis.__tamatsuzura.files; if (f && typeof f.beginZipExport === 'function') { return await f.beginZipExport($1); } return JSON.stringify({ ok: false, code: 'bridge_unavailable', message: 'File transfer bridge is unavailable' }); })()"
    jsBeginZipExport :: JSVal -> IO JSVal

foreign import javascript safe
    "(async () => { const f = globalThis.__tamatsuzura && globalThis.__tamatsuzura.files; if (f && typeof f.appendZipExportEntry === 'function') { return await f.appendZipExportEntry($1, $2, $3, $4); } return JSON.stringify({ ok: false, code: 'bridge_unavailable', message: 'File transfer bridge is unavailable' }); })()"
    jsAppendZipExportEntry :: Int -> JSVal -> JSVal -> Double -> IO JSVal

foreign import javascript unsafe
    "(() => { const f = globalThis.__tamatsuzura && globalThis.__tamatsuzura.files; if (f && typeof f.finishZipExport === 'function') { return f.finishZipExport($1); } return JSON.stringify({ ok: false, code: 'bridge_unavailable', message: 'File transfer bridge is unavailable' }); })()"
    jsFinishZipExport :: Int -> IO JSVal

foreign import javascript unsafe
    "(() => { const f = globalThis.__tamatsuzura && globalThis.__tamatsuzura.files; if (f && typeof f.abortZipExport === 'function') { f.abortZipExport($1); } })()"
    jsAbortZipExport :: Int -> IO ()

foreign import javascript safe
    "(async () => { const f = globalThis.__tamatsuzura && globalThis.__tamatsuzura.files; if (f && typeof f.copyText === 'function') { return await f.copyText($1); } return JSON.stringify({ ok: false, code: 'bridge_unavailable', message: 'Clipboard bridge is unavailable' }); })()"
    jsCopyText :: JSVal -> IO JSVal

foreign import javascript safe
    "(async () => { const f = globalThis.__tamatsuzura && globalThis.__tamatsuzura.files; if (f && typeof f.copyRichHtml === 'function') { return await f.copyRichHtml($1, $2); } return JSON.stringify({ ok: false, code: 'bridge_unavailable', message: 'Clipboard bridge is unavailable' }); })()"
    jsCopyRichHtml :: JSVal -> JSVal -> IO JSVal

foreign import javascript safe
    "(async () => { const f = globalThis.__tamatsuzura && globalThis.__tamatsuzura.files; if (f && typeof f.readImportSessionFile === 'function') { return await f.readImportSessionFile($1, $2, $3); } return JSON.stringify({ ok: false, code: 'read_failed', message: 'File transfer bridge is unavailable', data: { code: 'read_failed', message: 'File transfer bridge is unavailable' } }); })()"
    jsReadImportSessionFile :: Int -> Int -> Int -> IO JSVal

foreign import javascript unsafe
    "(() => { const f = globalThis.__tamatsuzura && globalThis.__tamatsuzura.files; if (f && typeof f.abortImportSession === 'function') { f.abortImportSession($1); } })()"
    jsAbortImportSession :: Int -> IO ()

foreign import javascript safe
    "(async () => { const f = globalThis.__tamatsuzura && globalThis.__tamatsuzura.files; if (f && typeof f.pickBackupOrZipFile === 'function') { return await f.pickBackupOrZipFile($1, $2, $3); } return JSON.stringify({ ok: false, code: 'read_failed', message: 'File transfer bridge is unavailable', data: { kind: 'error', code: 'read_failed', message: 'File transfer bridge is unavailable' } }); })()"
    jsPickBackupOrZipFile :: JSVal -> Int -> Int -> IO JSVal

foreign import javascript safe
    "(async () => { const f = globalThis.__tamatsuzura && globalThis.__tamatsuzura.files; if (f && typeof f.readZipImportEntry === 'function') { return await f.readZipImportEntry($1, $2); } return JSON.stringify({ ok: false, code: 'bridge_unavailable', message: 'File transfer bridge is unavailable' }); })()"
    jsReadZipImportEntry :: Int -> Int -> IO JSVal

foreign import javascript unsafe
    "(() => { const f = globalThis.__tamatsuzura && globalThis.__tamatsuzura.files; if (f && typeof f.abortZipImport === 'function') { f.abortZipImport($1); } })()"
    jsAbortZipImport :: Int -> IO ()

foreign import javascript unsafe
    "(() => { const f = globalThis.__tamatsuzura && globalThis.__tamatsuzura.files; if (f && typeof f.registerFileDropListener === 'function') { f.registerFileDropListener($1, $2, $3, $4); } })()"
    jsRegisterFileDropListener :: JSVal -> Int -> Int -> Int -> IO ()
#endif

-- | ブラウザの Blob / File API ブリッジを用いる標準 'FileTransferClient'。
-- ネイティブ (非 Wasm) ビルド時は安全なフォールバック実装を返す。
browserFileTransferClient :: FileTransferClient
browserFileTransferClient = FileTransferClient
    { exportFile            = exportFileBrowser
    , pickImportFile        = pickImportFileBrowser
    , readImportSessionFile = readImportSessionFileBrowser
    , abortImportSession    = abortImportSessionBrowser
    , pickBackupOrZipFile   = pickBackupOrZipFileBrowser
    , readZipImportEntry    = readZipImportEntryBrowser
    , abortZipImport        = abortZipImportBrowser
    , pickPrefsJsonFile     = pickPrefsJsonFileBrowser
    , beginBulkExport       = beginBulkExportBrowser
    , beginBulkExportWithOptions = beginBulkExportWithOptionsBrowser
    , appendBulkExportDoc   = appendBulkExportDocBrowser
    , appendBulkExportDocWithRevisions = appendBulkExportDocWithRevisionsBrowser
    , finishBulkExport      = finishBulkExportBrowser
    , abortBulkExport       = abortBulkExportBrowser
    , beginZipExport        = beginZipExportBrowser
    , appendZipExportEntry  = appendZipExportEntryBrowser
    , finishZipExport       = finishZipExportBrowser
    , abortZipExport        = abortZipExportBrowser
    , copyText              = copyTextBrowser
    , copyRichHtml          = copyRichHtmlBrowser
    }

data BulkBeginJsPayload = BulkBeginJsPayload
    { ok     :: !Bool
    , handle :: !(Maybe Int)
    , errMsg :: !(Maybe Text)
    } deriving (Eq)

instance FromJSON BulkBeginJsPayload where
    parseJSON = Aeson.withObject "BulkBeginJsPayload" $ \ obj -> do
        isOk <- obj Aeson..: "ok"
        mHandle <- do
            mData <- obj Aeson..:? "data"
            case mData of
                Just (Aeson.Object dObj) -> dObj Aeson..:? "handle"
                _                        -> obj Aeson..:? "handle"
        mMsg <- obj Aeson..:? "message"
        mErr <- obj Aeson..:? "error"
        pure BulkBeginJsPayload
            { ok     = isOk
            , handle = mHandle
            , errMsg = mMsg <|> mErr
            }

-- | JSFFI の @beginBulkExport()@ 応答 JSON をデコードし、ストリーミングハンドル番号を返す。
decodeBulkBeginJson :: Text -> Either Text Int
decodeBulkBeginJson rawJson =
    case (Aeson.eitherDecodeStrict' (TxtEnc.encodeUtf8 rawJson) :: Either String BulkBeginJsPayload) of
        Left parseErr ->
            Left ("Malformed JSFFI bulk export begin payload: " <> Txt.pack parseErr)
        Right payload
            | payload.ok, Just h <- payload.handle -> Right h
            | otherwise -> Left (fromMaybe "Failed to start bulk export" payload.errMsg)

beginBulkExportBrowser :: UTCTime -> IO (Either Text (JsHandle BulkStreamTag))
beginBulkExportBrowser exportedAt =
    beginBulkExportWithOptionsBrowser exportedAt False False

beginBulkExportWithOptionsBrowser :: UTCTime -> Bool -> Bool -> IO (Either Text (JsHandle BulkStreamTag))
#ifdef WASM
beginBulkExportWithOptionsBrowser exportedAt includeTrashed includeRevisions = do
    nameVal   <- toJSVal (buildBulkExportFileName exportedAt)
    headerVal <- toJSVal (encodeBulkExportHeaderWithOptions exportedAt includeTrashed includeRevisions)
    rawVal    <- jsBeginBulkExport nameVal headerVal
    mRawTxt   <- fromJSVal rawVal :: IO (Maybe Text)
    pure $ case mRawTxt of
        Nothing     -> Left "JSFFI beginBulkExport returned a non-string value"
        Just rawTxt -> fmap mkJsHandle (decodeBulkBeginJson rawTxt)
#else
beginBulkExportWithOptionsBrowser _exportedAt _includeTrashed _includeRevisions =
    pure (Left "Browser bulk export is only available in the WebAssembly runtime")
#endif

appendBulkExportDocBrowser :: JsHandle BulkStreamTag -> Document -> IO (Either Text ())
appendBulkExportDocBrowser handle doc =
    appendBulkExportDocWithRevisionsBrowser handle doc Nothing

appendBulkExportDocWithRevisionsBrowser :: JsHandle BulkStreamTag -> Document -> Maybe [RevisionDetail] -> IO (Either Text ())
#ifdef WASM
appendBulkExportDocWithRevisionsBrowser handle doc mRevs = do
    docVal  <- toJSVal (encodeBulkExportDocWithRevisionsJson doc mRevs)
    rawVal  <- jsAppendBulkExportChunk handle.unWrap docVal
    mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
    pure $ case mRawTxt of
        Nothing     -> Left "JSFFI appendBulkExportChunk returned a non-string value"
        Just rawTxt -> decodeExportResultJson rawTxt
#else
appendBulkExportDocWithRevisionsBrowser _handle _doc _mRevs =
    pure (Left "Browser bulk export is only available in the WebAssembly runtime")
#endif

finishBulkExportBrowser :: JsHandle BulkStreamTag -> Int -> IO (Either Text ())
#ifdef WASM
finishBulkExportBrowser handle docCount = do
    footerVal <- toJSVal (encodeBulkExportFooter docCount)
    rawVal    <- jsFinishBulkExport handle.unWrap footerVal
    mRawTxt   <- fromJSVal rawVal :: IO (Maybe Text)
    pure $ case mRawTxt of
        Nothing     -> Left "JSFFI finishBulkExport returned a non-string value"
        Just rawTxt -> decodeExportResultJson rawTxt
#else
finishBulkExportBrowser _handle _docCount =
    pure (Left "Browser bulk export is only available in the WebAssembly runtime")
#endif

abortBulkExportBrowser :: JsHandle BulkStreamTag -> IO ()
#ifdef WASM
abortBulkExportBrowser handle = jsAbortBulkExport handle.unWrap
#else
abortBulkExportBrowser _handle = pure ()
#endif

exportFileBrowser :: ExportSpec -> IO (Either Text ())
#ifdef WASM
exportFileBrowser spec = do
    nameVal <- toJSVal spec.fileName
    mimeVal <- toJSVal spec.mimeType
    bodyVal <- toJSVal spec.content
    rawVal  <- jsExportTextFile nameVal mimeVal bodyVal
    mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
    pure $ case mRawTxt of
        Nothing     -> Left "JSFFI exportTextFile returned a non-string value"
        Just rawTxt -> decodeExportResultJson rawTxt
#else
exportFileBrowser _spec =
    pure (Left "Browser file export is only available in the WebAssembly runtime")
#endif

pickImportFileBrowser :: IO FilePickResult
#ifdef WASM
pickImportFileBrowser = do
    acceptVal <- toJSVal importFileAcceptFilter
    rawVal    <- jsPickTextFile acceptVal maxDocumentBodyBytes
    mRawTxt   <- fromJSVal rawVal :: IO (Maybe Text)
    pure $ case mRawTxt of
        Nothing     -> FilePickError (ImportReadFailed "JSFFI pickTextFile returned a non-string value")
        Just rawTxt -> decodeFilePickResultJson rawTxt
#else
pickImportFileBrowser =
    pure FilePickCancelled
#endif

readImportSessionFileBrowser :: JsHandle ImportSessionTag -> Int -> IO FilePickResult
#ifdef WASM
readImportSessionFileBrowser handle idx = do
    rawVal  <- jsReadImportSessionFile handle.unWrap idx maxDocumentBodyBytes
    mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
    pure $ case mRawTxt of
        Nothing     -> FilePickError (ImportReadFailed "JSFFI readImportSessionFile returned a non-string value")
        Just rawTxt -> decodeFilePickResultJson rawTxt
#else
readImportSessionFileBrowser _handle _idx =
    pure (FilePickError (ImportReadFailed "Browser import session is only available in the WebAssembly runtime"))
#endif

abortImportSessionBrowser :: JsHandle ImportSessionTag -> IO ()
#ifdef WASM
abortImportSessionBrowser handle = jsAbortImportSession handle.unWrap
#else
abortImportSessionBrowser _handle = pure ()
#endif

pickBackupOrZipFileBrowser :: IO BackupOrZipPickResult
#ifdef WASM
pickBackupOrZipFileBrowser = do
    acceptVal <- toJSVal backupOrZipFileAcceptFilter
    rawVal    <- jsPickBackupOrZipFile acceptVal maxBackupFileBytes maxBackupFileBytes
    mRawTxt   <- fromJSVal rawVal :: IO (Maybe Text)
    pure $ case mRawTxt of
        Nothing     -> BackupPickError (ImportReadFailed "JSFFI pickBackupOrZipFile returned a non-string value")
        Just rawTxt -> decodeBackupOrZipPickResultJson rawTxt
#else
pickBackupOrZipFileBrowser =
    pure BackupPickCancelled
#endif

readZipImportEntryBrowser :: JsHandle ZipReaderTag -> Int -> IO ZipEntryReadResult
#ifdef WASM
readZipImportEntryBrowser handle entryIdx = do
    rawVal  <- jsReadZipImportEntry handle.unWrap entryIdx
    mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
    pure $ case mRawTxt of
        Nothing     -> ZipEntryReadError "malformed_payload" "JSFFI readZipImportEntry returned a non-string value"
        Just rawTxt -> decodeZipEntryReadResultJson rawTxt
#else
readZipImportEntryBrowser _handle _entryIdx =
    pure (ZipEntryReadError "unavailable" "Browser ZIP import is only available in the WebAssembly runtime")
#endif

abortZipImportBrowser :: JsHandle ZipReaderTag -> IO ()
#ifdef WASM
abortZipImportBrowser handle = jsAbortZipImport handle.unWrap
#else
abortZipImportBrowser _handle = pure ()
#endif

pickPrefsJsonFileBrowser :: IO FilePickResult
#ifdef WASM
pickPrefsJsonFileBrowser = do
    acceptVal <- toJSVal backupFileAcceptFilter
    rawVal    <- jsPickSingleTextFile acceptVal maxUserPreferencesBytes
    mRawTxt   <- fromJSVal rawVal :: IO (Maybe Text)
    pure $ case mRawTxt of
        Nothing     -> FilePickError (ImportReadFailed "JSFFI pickSingleTextFile returned a non-string value")
        Just rawTxt -> decodeFilePickResultJson rawTxt
#else
pickPrefsJsonFileBrowser =
    pure FilePickCancelled
#endif

beginZipExportBrowser :: UTCTime -> IO (Either Text (JsHandle ZipStreamTag))
#ifdef WASM
beginZipExportBrowser exportedAt = do
    nameVal <- toJSVal (buildZipExportFileName exportedAt)
    rawVal  <- jsBeginZipExport nameVal
    mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
    pure $ case mRawTxt of
        Nothing     -> Left "JSFFI beginZipExport returned a non-string value"
        Just rawTxt -> fmap mkJsHandle (decodeBulkBeginJson rawTxt)
#else
beginZipExportBrowser _exportedAt =
    pure (Left "Browser ZIP export is only available in the WebAssembly runtime")
#endif

appendZipExportEntryBrowser :: JsHandle ZipStreamTag -> ZipEntrySpec -> IO (Either Text ())
#ifdef WASM
appendZipExportEntryBrowser handle spec = do
    pathVal <- toJSVal spec.entryPath
    bodyVal <- toJSVal spec.content
    let mtimeMs :: Double
        mtimeMs = realToFrac (utcTimeToPOSIXSeconds spec.modifiedAt) * 1000.0
    rawVal  <- jsAppendZipExportEntry handle.unWrap pathVal bodyVal mtimeMs
    mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
    pure $ case mRawTxt of
        Nothing     -> Left "JSFFI appendZipExportEntry returned a non-string value"
        Just rawTxt -> decodeExportResultJson rawTxt
#else
appendZipExportEntryBrowser _handle _spec =
    pure (Left "Browser ZIP export is only available in the WebAssembly runtime")
#endif

finishZipExportBrowser :: JsHandle ZipStreamTag -> IO (Either Text ())
#ifdef WASM
finishZipExportBrowser handle = do
    rawVal  <- jsFinishZipExport handle.unWrap
    mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
    pure $ case mRawTxt of
        Nothing     -> Left "JSFFI finishZipExport returned a non-string value"
        Just rawTxt -> decodeExportResultJson rawTxt
#else
finishZipExportBrowser _handle =
    pure (Left "Browser ZIP export is only available in the WebAssembly runtime")
#endif

abortZipExportBrowser :: JsHandle ZipStreamTag -> IO ()
#ifdef WASM
abortZipExportBrowser handle = jsAbortZipExport handle.unWrap
#else
abortZipExportBrowser _handle = pure ()
#endif

copyTextBrowser :: Text -> IO (Either Text ())
#ifdef WASM
copyTextBrowser txt = do
    txtVal  <- toJSVal txt
    rawVal  <- jsCopyText txtVal
    mRawTxt <- fromJSVal rawVal :: IO (Maybe Text)
    pure $ case mRawTxt of
        Nothing     -> Left "JSFFI copyText returned a non-string value"
        Just rawTxt -> decodeOkResultJson "clipboard" "Clipboard copy failed" rawTxt
#else
copyTextBrowser _txt =
    pure (Left "Browser clipboard copy is only available in the WebAssembly runtime")
#endif

copyRichHtmlBrowser :: Text -> Text -> IO (Either Text ())
#ifdef WASM
copyRichHtmlBrowser htmlFrag plainFallback = do
    htmlVal  <- toJSVal htmlFrag
    plainVal <- toJSVal plainFallback
    rawVal   <- jsCopyRichHtml htmlVal plainVal
    mRawTxt  <- fromJSVal rawVal :: IO (Maybe Text)
    pure $ case mRawTxt of
        Nothing     -> Left "JSFFI copyRichHtml returned a non-string value"
        Just rawTxt -> decodeOkResultJson "clipboard" "Rich HTML clipboard copy failed" rawTxt
#else
copyRichHtmlBrowser _htmlFrag _plainFallback =
    pure (Left "Browser rich HTML clipboard copy is only available in the WebAssembly runtime")
#endif

-- | ブラウザのドラッグ＆ドロップ取り込みイベントを購読する Miso Subscription。
fileDropSub :: (FileDropEvent -> action) -> Sub model action
#ifdef WASM
fileDropSub toAction sink _getModel = do
    cb <- asyncCallback1 $ \ rawVal -> do
        mTxt <- fromJSVal rawVal :: IO (Maybe Text)
        case mTxt of
            Nothing  -> pure ()
            Just txt -> case decodeFileDropEventJson txt of
                Left _    -> pure ()
                Right evt -> sink (toAction evt)
    jsRegisterFileDropListener cb maxDocumentBodyBytes maxBackupFileBytes maxBackupFileBytes
#else
fileDropSub _toAction _sink _getModel = pure ()
#endif

-- Wasm ビルド時は不要な Show 辞書生成を省略してバイナリ肥大化を抑え、ネイティブテスト (shouldBe) のみ維持する。
#ifndef WASM
deriving instance Show ExportSpec
deriving instance Show ExportTarget
deriving instance Show ExportBoutenOption
deriving instance Show ExportConversionOptions
deriving instance Show ExportSiteWarningKind
deriving instance Show ImportedFile
deriving instance Show FileImportError
deriving instance Show FilePickResult
deriving instance Show BackupOrZipPickResult
deriving instance Show ZipEntryReadResult
deriving instance Show FileDropEvent
#endif
