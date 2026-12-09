{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE StandaloneDeriving    #-}

module TamaTsuzura.Client.BackupZip
    ( -- * 定数・フィルタ
      backupSchemaVersion
    , maxBackupFileBytes
    , maxBackupDocumentCount
    , maxZipSegmentLength
    , backupFileAcceptFilter
      -- * JSON バックアップ復元型
    , BackupRestoreConflictPolicy(..)
    , BackupDuplicateKey(..)
    , BackupDocumentEntry(..)
    , BackupEntryError(..)
    , BackupEntryIssue(..)
    , BackupParseError(..)
    , ParsedBackupBundle(..)
    , BackupRestorePlan(..)
      -- * JSON バックアップ復元純粋ロジック
    , backupDuplicateKeyFromSummary
    , backupDuplicateKeyFromEntry
    , parseBackupBundleJson
    , planBackupRestore
    , backupEntryToCreateRequest
      -- * フォルダ階層 ZIP エクスポート型
    , ZipExportScope(..)
    , ZipEntrySpec(..)
      -- * フォルダ階層 ZIP エクスポート純粋ロジック
    , buildZipExportFileName
    , sanitizeZipSegment
    , collectZipDirectoryPaths
    , buildZipEntryPath
    , renderYamlDoubleQuoted
    , renderDocumentWithFrontmatter
    , prepareZipEntry
    ) where

import           Data.Aeson                    (FromJSON(..))
import qualified Data.Aeson                    as Aeson
import qualified Data.Aeson.Key                as AesonKey
import qualified Data.Aeson.KeyMap             as KeyMap
import qualified Data.Aeson.Types              as AesonTypes
import qualified Data.Char                     as Char
import qualified Data.Foldable                 as Foldable
import qualified Data.List.NonEmpty            as NE
import           Data.Maybe                    (fromMaybe)
import           Data.Set                      (Set)
import qualified Data.Set                      as Set
import           Data.Text                     (Text)
import qualified Data.Text                     as Txt
import qualified Data.Text.Encoding            as TxtEnc
import qualified Data.Text.Foreign             as TxtForeign
import           Data.Time.Clock               (UTCTime)
import           Data.Time.Format              (defaultTimeLocale, formatTime)
import           Numeric                       (showHex)
import           TamaTsuzura.Common.Api        (CreateDocumentRequest(..))
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentBody(..)
    , DocumentFormat(..)
    , DocumentSummary(..)
    , DocumentTitle
    , FolderPath
    , TagSet
    , emptyTagSet
    , folderSegments
    , isSummaryTrashed
    , mkDocumentTitle
    , mkFolderPath
    , mkTagSetFromTexts
    , parseDocumentFormat
    , tagSetToList
    , validateDocumentBody
    )
import           TamaTsuzura.Common.Text       (ToText(..))
import           TamaTsuzura.Common.Validation (ValidationError(..), maxTagsPerDocument)

-- | サポートする JSON バックアップスキーマバージョン。
backupSchemaVersion :: Int
backupSchemaVersion = 1

-- | 復元インポートで受け入れるバックアップ JSON ファイルの最大 UTF-8 バイト数 (50 MiB)。
-- 32-bit Wasm の線形メモリ枯渇とブラウザタブの OOM を防ぐための安全な上限。
maxBackupFileBytes :: Int
maxBackupFileBytes = 50 * 1024 * 1024

-- | 1 回のバックアップ復元で受け入れる最大文書件数。
-- 共有ホスティング CGI 環境での過大な連続リクエストと UI 応答劣化を防ぐ。
maxBackupDocumentCount :: Int
maxBackupDocumentCount = 2000

-- | ZIP アーカイブ内の各パスセグメント (フォルダ名・ファイルベース名) の最大文字数。
-- 4 バイト UTF-8 文字のみで構成されても重複連番・拡張子込みで 255 バイト以内に収める。
maxZipSegmentLength :: Int
maxZipSegmentLength = 60

-- | JSON バックアップファイル選択ダイアログの @accept@ 属性値。
backupFileAcceptFilter :: Text
backupFileAcceptFilter = ".json,application/json"

-- | JSON バックアップ復元時に既存文書と重複するエントリを扱う方針。
data BackupRestoreConflictPolicy
    = BackupConflictCreateAll
      -- ^ 既存文書と重複していてもすべて新規文書として取り込む (既定・最も安全)
    | BackupConflictSkipDuplicate
      -- ^ 稼働中の既存文書と (タイトル, フォルダ, 形式) が一致するエントリをスキップする
    deriving (Eq, Ord, Enum, Bounded)

-- | 重複スキップ判定に用いる文書の一致キー。
data BackupDuplicateKey = BackupDuplicateKey
    { title  :: !DocumentTitle
      -- ^ 正規化済みタイトル
    , folder :: !(Maybe FolderPath)
      -- ^ 所属フォルダ (ルート直下は 'Nothing')
    , format :: !DocumentFormat
      -- ^ 記法フォーマット
    } deriving (Eq, Ord)

-- | バックアップ JSON から検証済みで抽出された 1 文書分の復元対象データ。
data BackupDocumentEntry = BackupDocumentEntry
    { sourceId  :: !(Maybe Text)
      -- ^ 元のバックアップ JSON に記載されていた文書 ID (診断表示用・復元時は新規採番)
    , title     :: !DocumentTitle
      -- ^ 検証済みタイトル
    , body      :: !DocumentBody
      -- ^ 5 MiB 以内を検証済みの本文
    , format    :: !DocumentFormat
      -- ^ 検証済み記法フォーマット
    , folder    :: !(Maybe FolderPath)
      -- ^ 検証済みフォルダパス (ルート直下は 'Nothing')
    , tags      :: !TagSet
      -- ^ 検証済みタグ集合
    , isPinned  :: !Bool
      -- ^ ピン留め状態 (M51 以前のバックアップでは省略されるため既定 'False')
    , createdAt :: !(Maybe UTCTime)
      -- ^ 元の作成日時 (任意メタデータ)
    , updatedAt :: !(Maybe UTCTime)
      -- ^ 元の更新日時 (任意メタデータ)
    } deriving (Eq)

-- | バックアップ配列内の個別文書エントリで発生した検証エラー種別。
data BackupEntryError
    = BackupEntryNotObject
      -- ^ エントリが JSON オブジェクトではない
    | BackupEntryMissingField !Text
      -- ^ 必須フィールドが欠落している (フィールド名)
    | BackupEntryInvalidField !Text !Text
      -- ^ フィールドの型または書式が不正である (フィールド名, 詳細)
    | BackupEntryValidationFailed !ValidationError
      -- ^ 共通ドメイン検証 (タイトル長・本文 5 MiB 上限・フォルダ・タグ等) に違反した
    deriving (Eq)

-- | バックアップ配列内で取り込めなかった個別エントリの診断情報。
data BackupEntryIssue = BackupEntryIssue
    { entryIndex :: !Int
      -- ^ @documents@ 配列内の 1 始まりインデックス
    , rawTitle   :: !(Maybe Text)
      -- ^ エラー表示用に抽出できた生タイトル文字列
    , reason     :: !BackupEntryError
      -- ^ 検証失敗理由
    } deriving (Eq)

-- | バックアップ JSON 全体の構文・スキーマ・上限検証で発生しうる致命エラー。
data BackupParseError
    = BackupFileTooLarge !Int !Int
      -- ^ ファイル全体の UTF-8 バイト長が上限を超えている (実際バイト数, 上限バイト数)
    | BackupMalformedJson !Text
      -- ^ JSON 構文不正またはルートオブジェクト不正
    | BackupMissingVersion
      -- ^ @version@ フィールドが存在しない
    | BackupUnsupportedVersion !Int
      -- ^ 未対応のスキーマバージョン (指定されたバージョン番号)
    | BackupMissingDocuments
      -- ^ @documents@ フィールドが欠落しているか配列ではない
    | BackupEmptyDocuments
      -- ^ @documents@ 配列に文書が 1 件も含まれていない
    | BackupTooManyDocuments !Int !Int
      -- ^ 文書件数が上限を超えている (実際件数, 上限件数)
    deriving (Eq)

-- | JSON バックアップファイルの解析・個別検証結果。
data ParsedBackupBundle = ParsedBackupBundle
    { version      :: !Int
      -- ^ 解析されたスキーマバージョン
    , exportedAt   :: !(Maybe UTCTime)
      -- ^ バックアップ出力日時 (任意)
    , totalCount   :: !Int
      -- ^ @documents@ 配列内の総要素数
    , validEntries :: ![BackupDocumentEntry]
      -- ^ ドメイン検証を通過した復元候補一覧 (元の出現順を維持)
    , entryIssues  :: ![BackupEntryIssue]
      -- ^ 個別検証で除外されたエントリのエラー一覧 (元の出現順を維持)
    } deriving (Eq)

-- | 衝突ポリシー適用後のバックアップ復元実行計画。
data BackupRestorePlan = BackupRestorePlan
    { entriesToImport :: ![BackupDocumentEntry]
      -- ^ 実際に作成 API へ送信する検証済み文書一覧 (元の出現順を維持)
    , skippedCount    :: !Int
      -- ^ 既存文書との重複によりスキップされる件数
    , invalidEntries  :: ![BackupEntryIssue]
      -- ^ 事前検証で除外されたエントリ一覧
    } deriving (Eq)

-- | 稼働中の既存文書サマリから重複判定キーを構築する。
backupDuplicateKeyFromSummary :: DocumentSummary -> BackupDuplicateKey
backupDuplicateKeyFromSummary summary = BackupDuplicateKey
    { title  = summary.title
    , folder = summary.folder
    , format = summary.format
    }

-- | バックアップ復元エントリから重複判定キーを構築する。
backupDuplicateKeyFromEntry :: BackupDocumentEntry -> BackupDuplicateKey
backupDuplicateKeyFromEntry entry = BackupDuplicateKey
    { title  = entry.title
    , folder = entry.folder
    , format = entry.format
    }

-- | @tamatsuzura-backup-*.json@ 形式の UTF-8 テキストを厳格検証し、
-- 有効な文書一覧と個別エントリエラー一覧へ分離して返す。
-- JSON 構文不正・未知バージョン・件数/サイズ上限超過は 'Left' で即座に拒否する。
parseBackupBundleJson :: Text -> Either BackupParseError ParsedBackupBundle
parseBackupBundleJson rawInput = do
    let rawBytes :: Int
        rawBytes = TxtForeign.lengthWord8 rawInput
    if rawBytes > maxBackupFileBytes
        then Left (BackupFileTooLarge rawBytes maxBackupFileBytes)
        else do
            let cleanText :: Text
                cleanText = fromMaybe rawInput (Txt.stripPrefix "\xFEFF" rawInput)
            rootVal <- case Aeson.eitherDecodeStrict' (TxtEnc.encodeUtf8 cleanText) of
                Left err  -> Left (BackupMalformedJson (Txt.pack err))
                Right val -> Right val
            obj <- case rootVal of
                Aeson.Object o -> Right o
                _              -> Left (BackupMalformedJson "Backup root must be a JSON object")
            ver <- parseVersionField obj
            mExportedAt <- parseOptionalUtcField "exported_at" obj
            docArr <- parseDocumentsArray obj
            let totalDocs :: Int
                totalDocs = length docArr
            if totalDocs == 0
                then Left BackupEmptyDocuments
                else if totalDocs > maxBackupDocumentCount
                    then Left (BackupTooManyDocuments totalDocs maxBackupDocumentCount)
                    else do
                        let (revValid, revIssues) =
                                Foldable.foldl' stepEntry ([], []) (zip [1 :: Int ..] (Foldable.toList docArr))
                        Right ParsedBackupBundle
                            { version      = ver
                            , exportedAt   = mExportedAt
                            , totalCount   = totalDocs
                            , validEntries = reverse revValid
                            , entryIssues  = reverse revIssues
                            }
  where
    parseVersionField :: Aeson.Object -> Either BackupParseError Int
    parseVersionField obj = case KeyMap.lookup "version" obj of
        Nothing  -> Left BackupMissingVersion
        Just val -> case AesonTypes.parseEither parseJSON val of
            Left err -> Left (BackupMalformedJson ("Invalid version field: " <> Txt.pack err))
            Right ver
                | ver == backupSchemaVersion -> Right ver
                | otherwise                  -> Left (BackupUnsupportedVersion ver)

    parseOptionalUtcField :: Aeson.Key -> Aeson.Object -> Either BackupParseError (Maybe UTCTime)
    parseOptionalUtcField key obj = case KeyMap.lookup key obj of
        Nothing         -> Right Nothing
        Just Aeson.Null -> Right Nothing
        Just val        -> case AesonTypes.parseEither parseJSON val of
            Left err -> Left (BackupMalformedJson ("Invalid timestamp field: " <> Txt.pack err))
            Right ts -> Right (Just ts)

    parseDocumentsArray :: Aeson.Object -> Either BackupParseError Aeson.Array
    parseDocumentsArray obj = case KeyMap.lookup "documents" obj of
        Just (Aeson.Array arr) -> Right arr
        _                      -> Left BackupMissingDocuments

    stepEntry ::
           ([BackupDocumentEntry], [BackupEntryIssue])
        -> (Int, Aeson.Value)
        -> ([BackupDocumentEntry], [BackupEntryIssue])
    stepEntry (accValid, accIssues) (idx, val) =
        case parseBackupDocumentEntry idx val of
            Right entry ->
                let nextValid :: [BackupDocumentEntry]
                    nextValid = entry : accValid
                in  nextValid `seq` (nextValid, accIssues)
            Left issue ->
                let nextIssues :: [BackupEntryIssue]
                    nextIssues = issue : accIssues
                in  nextIssues `seq` (accValid, nextIssues)

-- | @documents@ 配列内の 1 要素を検証し、'BackupDocumentEntry' または 'BackupEntryIssue' へ変換する。
parseBackupDocumentEntry :: Int -> Aeson.Value -> Either BackupEntryIssue BackupDocumentEntry
parseBackupDocumentEntry idx (Aeson.Object obj) = do
    rawTitleText <- requireTextField "title" obj
    validTitle <- mapValidation (mkDocumentTitle rawTitleText)
    rawBodyText <- requireTextField "body" obj
    validBody <- mapValidation (validateDocumentBody (DocumentBody rawBodyText))
    rawFormatText <- requireTextField "format" obj
    validFormat <- mapValidation (parseDocumentFormat rawFormatText)
    validFolder <- parseOptionalFolderField obj
    validTags <- parseOptionalTagsField obj
    validPinned <- parseOptionalPinnedField obj
    let mSourceId :: Maybe Text
        mSourceId = extractOptionalTextField "id" obj

        mCreatedAt :: Maybe UTCTime
        mCreatedAt = extractOptionalUtcField "created_at" obj

        mUpdatedAt :: Maybe UTCTime
        mUpdatedAt = extractOptionalUtcField "updated_at" obj
    Right BackupDocumentEntry
        { sourceId  = mSourceId
        , title     = validTitle
        , body      = validBody
        , format    = validFormat
        , folder    = validFolder
        , tags      = validTags
        , isPinned  = validPinned
        , createdAt = mCreatedAt
        , updatedAt = mUpdatedAt
        }
  where
    hintTitle :: Maybe Text
    hintTitle = extractOptionalTextField "title" obj

    failIssue :: BackupEntryError -> Either BackupEntryIssue a
    failIssue err = Left BackupEntryIssue
        { entryIndex = idx
        , rawTitle   = hintTitle
        , reason     = err
        }

    mapValidation :: Either ValidationError a -> Either BackupEntryIssue a
    mapValidation (Left vErr) = failIssue (BackupEntryValidationFailed vErr)
    mapValidation (Right val) = Right val

    requireTextField :: Aeson.Key -> Aeson.Object -> Either BackupEntryIssue Text
    requireTextField key targetObj = case KeyMap.lookup key targetObj of
        Nothing               -> failIssue (BackupEntryMissingField (AesonKey.toText key))
        Just (Aeson.String s) -> Right s
        Just _                -> failIssue (BackupEntryInvalidField (AesonKey.toText key) "expected string")

    parseOptionalFolderField :: Aeson.Object -> Either BackupEntryIssue (Maybe FolderPath)
    parseOptionalFolderField targetObj = case KeyMap.lookup "folder" targetObj of
        Nothing               -> Right Nothing
        Just Aeson.Null       -> Right Nothing
        Just (Aeson.String s) -> Just <$> mapValidation (mkFolderPath s)
        Just _                -> failIssue (BackupEntryInvalidField "folder" "expected string or null")

    parseOptionalTagsField :: Aeson.Object -> Either BackupEntryIssue TagSet
    parseOptionalTagsField targetObj = case KeyMap.lookup "tags" targetObj of
        Nothing               -> Right emptyTagSet
        Just Aeson.Null       -> Right emptyTagSet
        Just (Aeson.Array xs) ->
            let rawCount :: Int
                rawCount = length xs
            in  if rawCount > maxTagsPerDocument
                    then failIssue (BackupEntryValidationFailed (TooManyTags rawCount maxTagsPerDocument))
                    else do
                        rawTexts <- traverse decodeTagText (Foldable.toList xs)
                        mapValidation (mkTagSetFromTexts rawTexts)
        Just _                -> failIssue (BackupEntryInvalidField "tags" "expected array of strings")

    decodeTagText :: Aeson.Value -> Either BackupEntryIssue Text
    decodeTagText (Aeson.String s) = Right s
    decodeTagText _                = failIssue (BackupEntryInvalidField "tags" "every tag must be a string")

    parseOptionalPinnedField :: Aeson.Object -> Either BackupEntryIssue Bool
    parseOptionalPinnedField targetObj = case KeyMap.lookup "is_pinned" targetObj of
        Nothing             -> Right False
        Just Aeson.Null     -> Right False
        Just (Aeson.Bool b) -> Right b
        Just _              -> failIssue (BackupEntryInvalidField "is_pinned" "expected boolean")

    extractOptionalTextField :: Aeson.Key -> Aeson.Object -> Maybe Text
    extractOptionalTextField key targetObj = case KeyMap.lookup key targetObj of
        Just (Aeson.String s) -> Just s
        _                     -> Nothing

    extractOptionalUtcField :: Aeson.Key -> Aeson.Object -> Maybe UTCTime
    extractOptionalUtcField key targetObj = case KeyMap.lookup key targetObj of
        Just val -> case AesonTypes.parseEither parseJSON val of
            Right ts -> Just ts
            Left _   -> Nothing
        Nothing  -> Nothing
parseBackupDocumentEntry idx _ =
    Left BackupEntryIssue
        { entryIndex = idx
        , rawTitle   = Nothing
        , reason     = BackupEntryNotObject
        }

-- | 選択された衝突ポリシーと既存の文書サマリ一覧から、復元実行計画を構築する。
-- 重複スキップ判定はゴミ箱内の論理削除済み文書を除外し、稼働中文書のみを対象とする。
-- また、同一バックアップ内に同名キーの複数文書 (例: 異なる本文を持つ複数の「無題」メモ) が含まれる場合に
-- 意図せず欠落させないよう、既存文書集合に対してのみ照合しバックアップ内エントリ同士の重複は維持する。
planBackupRestore ::
       BackupRestoreConflictPolicy
    -> [DocumentSummary]
    -> ParsedBackupBundle
    -> BackupRestorePlan
planBackupRestore policy existingSummaries bundle = case policy of
    BackupConflictCreateAll -> BackupRestorePlan
        { entriesToImport = bundle.validEntries
        , skippedCount    = 0
        , invalidEntries  = bundle.entryIssues
        }
    BackupConflictSkipDuplicate ->
        let existingKeys :: Set BackupDuplicateKey
            existingKeys = Set.fromList
                [ backupDuplicateKeyFromSummary summary
                | summary <- existingSummaries
                , not (isSummaryTrashed summary)
                ]

            stepPlan :: ([BackupDocumentEntry], Int) -> BackupDocumentEntry -> ([BackupDocumentEntry], Int)
            stepPlan (accKeep, accSkipped) entry
                | Set.member (backupDuplicateKeyFromEntry entry) existingKeys =
                    let nextSkipped :: Int
                        nextSkipped = accSkipped + 1
                    in  nextSkipped `seq` (accKeep, nextSkipped)
                | otherwise =
                    let nextKeep :: [BackupDocumentEntry]
                        nextKeep = entry : accKeep
                    in  nextKeep `seq` (nextKeep, accSkipped)

            (revKeep, skipped) = Foldable.foldl' stepPlan ([], 0) bundle.validEntries
        in  BackupRestorePlan
                { entriesToImport = reverse revKeep
                , skippedCount    = skipped
                , invalidEntries  = bundle.entryIssues
                }

-- | 検証済みの 'BackupDocumentEntry' を @POST /api/documents@ 用の 'CreateDocumentRequest' へ変換する。
backupEntryToCreateRequest :: BackupDocumentEntry -> CreateDocumentRequest
backupEntryToCreateRequest entry = CreateDocumentRequest
    { title    = entry.title
    , body     = entry.body
    , format   = entry.format
    , folder   = entry.folder
    , tags     = entry.tags
    , isPinned = entry.isPinned
    }

-- | フォルダ階層 ZIP 一括エクスポートの対象範囲。
data ZipExportScope
    = ZipScopeAllActive
      -- ^ 稼働中のすべての文書を対象とする
    | ZipScopeCurrentFilter
      -- ^ 現在の検索・フォルダ・タグ絞り込みに一致する文書のみを対象とする
    deriving (Eq, Ord, Enum, Bounded)

-- | ZIP アーカイブへ書き込む 1 文書分のエントリ仕様。
data ZipEntrySpec = ZipEntrySpec
    { entryPath  :: !Text
      -- ^ パストラバーサル防止・OS 予約文字サニタイズ・重複解決済みの相対パス
    , content    :: !Text
      -- ^ YAML Frontmatter 付きの UTF-8 本文テキスト
    , modifiedAt :: !UTCTime
      -- ^ ZIP エントリへ記録する最終更新日時 (UTC)
    } deriving (Eq)

-- | フォルダ階層 ZIP 一括エクスポート用の日付付きファイル名を生成する。
buildZipExportFileName :: UTCTime -> Text
buildZipExportFileName exportedAt =
    let dateSuffix :: Text
        dateSuffix = Txt.pack (formatTime defaultTimeLocale "%Y-%m-%d" exportedAt)
    in  "tamatsuzura-archive-" <> dateSuffix <> ".zip"

-- | ZIP エントリの単一パスセグメント (フォルダ名またはファイルベース名) を OS 安全に正規化する。
-- パストラバーサル (@.@ / @..@)・パス区切り・OS 禁止文字・制御文字・Windows 予約デバイス名を排除し、
-- 空になる場合は @"untitled"@ へフォールバックする。
sanitizeZipSegment :: Text -> Text
sanitizeZipSegment raw =
    let replaced :: Text
        replaced = Txt.map replaceForbidden raw

        trimmed :: Text
        trimmed = trimEdgeNoise replaced

        collapsed :: Text
        collapsed = collapseUnderscores trimmed

        shortened :: Text
        shortened = trimEdgeNoise (Txt.take maxZipSegmentLength (trimEdgeNoise collapsed))

        nonEmpty :: Text
        nonEmpty = if Txt.null shortened then "untitled" else shortened
    in  neutralizeWindowsReserved nonEmpty
  where
    replaceForbidden :: Char -> Char
    replaceForbidden ch
        | Char.isControl ch || isForbiddenZipChar ch = '_'
        | otherwise                                  = ch

    isForbiddenZipChar :: Char -> Bool
    isForbiddenZipChar ch =
        ch `elem` ['/', '\\', ':', '*', '?', '"', '<', '>', '|']

    isEdgeNoise :: Char -> Bool
    isEdgeNoise ch = Char.isSpace ch || ch == '.'

    trimEdgeNoise :: Text -> Text
    trimEdgeNoise txt = Txt.dropWhileEnd isEdgeNoise (Txt.dropWhile isEdgeNoise txt)

    collapseUnderscores :: Text -> Text
    collapseUnderscores txt =
        case Txt.uncons txt of
            Nothing -> ""
            Just _  -> Txt.intercalate "_" (filter (not . Txt.null) (Txt.splitOn "_" txt))

    neutralizeWindowsReserved :: Text -> Text
    neutralizeWindowsReserved seg =
        let stemBeforeDot :: Text
            stemBeforeDot = Txt.toUpper (Txt.takeWhile (/= '.') seg)
        in  if Set.member stemBeforeDot windowsReservedNames
                then "_" <> seg
                else seg

windowsReservedNames :: Set Text
windowsReservedNames = Set.fromList
    [ "CON", "PRN", "AUX", "NUL"
    , "COM1", "COM2", "COM3", "COM4", "COM5", "COM6", "COM7", "COM8", "COM9"
    , "LPT1", "LPT2", "LPT3", "LPT4", "LPT5", "LPT6", "LPT7", "LPT8", "LPT9"
    ]

-- | エクスポート対象文書群のフォルダパス一覧から、小文字化済みの全ディレクトリ接頭辞集合を事前収集する。
-- 'buildZipEntryPath' の初期 @reservedLowerPaths@ に渡すことで、
-- フォルダ名と同一パスを持つファイル (例: フォルダ @notes.md/@ とルートファイル @notes.md@) の展開衝突を防ぐ。
collectZipDirectoryPaths :: [Maybe FolderPath] -> Set Text
collectZipDirectoryPaths = Foldable.foldl' addFolder Set.empty
  where
    addFolder :: Set Text -> Maybe FolderPath -> Set Text
    addFolder acc Nothing   = acc
    addFolder acc (Just fp) =
        let segs :: [Text]
            segs = map sanitizeZipSegment (NE.toList (folderSegments fp))
        in  fst (Foldable.foldl' addPrefix (acc, "") segs)

    addPrefix :: (Set Text, Text) -> Text -> (Set Text, Text)
    addPrefix (acc, prefix) seg =
        let nextPath :: Text
            nextPath = if Txt.null prefix then seg else prefix <> "/" <> seg

            nextAcc :: Set Text
            nextAcc = Set.insert (Txt.toLower nextPath) acc
        in  nextAcc `seq` (nextAcc, nextPath)

-- | フォルダパス・タイトル・記法フォーマットから、重複のない OS 安全な ZIP 内相対パスを生成する。
-- macOS / Windows の大文字小文字を区別しないファイルシステムに対応するため、
-- 既存パス集合 (@usedLowerPaths@) と大文字小文字非依存で衝突判定し、重複時は拡張子の直前へ @-2@, @-3@, ... を付与する。
buildZipEntryPath ::
       Set Text
    -> Maybe FolderPath
    -> DocumentTitle
    -> DocumentFormat
    -> (Text, Set Text)
buildZipEntryPath usedLowerPaths mFolder docTitle fmt =
    let dirPrefix :: Text
        dirPrefix = case mFolder of
            Nothing -> ""
            Just fp ->
                Txt.intercalate "/" (map sanitizeZipSegment (NE.toList (folderSegments fp))) <> "/"

        (stem, ext) = buildZipFileStemAndExt (toText docTitle) fmt

        initialCandidate :: Text
        initialCandidate = dirPrefix <> stem <> ext

        chosenPath :: Text
        chosenPath = resolveUniquePath 2 initialCandidate dirPrefix stem ext usedLowerPaths
    in  (chosenPath, Set.insert (Txt.toLower chosenPath) usedLowerPaths)
  where
    resolveUniquePath :: Int -> Text -> Text -> Text -> Text -> Set Text -> Text
    resolveUniquePath nextIdx candidate dirPrefix stem ext reserved
        | Set.member (Txt.toLower candidate) reserved =
            let nextCandidate :: Text
                nextCandidate = dirPrefix <> stem <> "-" <> Txt.pack (show nextIdx) <> ext
            in  resolveUniquePath (nextIdx + 1) nextCandidate dirPrefix stem ext reserved
        | otherwise = candidate

-- | タイトルと記法から重複連番を挿入しやすい @(ベース幹名, 拡張子)@ ペアを生成する。
buildZipFileStemAndExt :: Text -> DocumentFormat -> (Text, Text)
buildZipFileStemAndExt rawTitle fmt =
    let sanitized :: Text
        sanitized = sanitizeZipSegment rawTitle

        ext :: Text
        ext = case fmt of
            FormatMarkdown  -> ".md"
            FormatPlainText -> ".txt"

        stripped :: Text
        stripped = stripRedundantExt fmt sanitized

        finalStem :: Text
        finalStem = sanitizeZipSegment stripped
    in  (finalStem, ext)
  where
    stripRedundantExt :: DocumentFormat -> Text -> Text
    stripRedundantExt FormatMarkdown name =
        let lower :: Text
            lower = Txt.toLower name
        in  if Txt.isSuffixOf ".markdown" lower
                then Txt.take (Txt.length name - 9) name
                else if Txt.isSuffixOf ".md" lower
                    then Txt.take (Txt.length name - 3) name
                    else name
    stripRedundantExt FormatPlainText name =
        let lower :: Text
            lower = Txt.toLower name
        in  if Txt.isSuffixOf ".txt" lower
                then Txt.take (Txt.length name - 4) name
                else name

-- | 任意の Unicode テキストを YAML 1.2 準拠の安全な二重引用符スカラー (@"..."@) へエスケープする。
-- コロン・ハッシュ・YAML 予約語 (@true@ / @null@ 等)・改行・制御文字を含む値でも常に 1 行の有効な YAML となる。
renderYamlDoubleQuoted :: Text -> Text
renderYamlDoubleQuoted raw = "\"" <> Txt.concatMap escapeYamlChar raw <> "\""
  where
    escapeYamlChar :: Char -> Text
    escapeYamlChar '\\'     = "\\\\"
    escapeYamlChar '"'      = "\\\""
    escapeYamlChar '\n'     = "\\n"
    escapeYamlChar '\r'     = "\\r"
    escapeYamlChar '\t'     = "\\t"
    escapeYamlChar '\x2028' = "\\u2028"
    escapeYamlChar '\x2029' = "\\u2029"
    escapeYamlChar '\xFFFE' = "\\uFFFE"
    escapeYamlChar '\xFFFF' = "\\uFFFF"
    escapeYamlChar ch
        | Char.isControl ch = escapeCodePoint (Char.ord ch)
        | otherwise         = Txt.singleton ch

    escapeCodePoint :: Int -> Text
    escapeCodePoint cp
        | cp <= 0xFF = "\\x" <> padHex 2 cp
        | otherwise  = "\\u" <> padHex 4 cp

    padHex :: Int -> Int -> Text
    padHex width n =
        let hexStr :: Text
            hexStr = Txt.toUpper (Txt.pack (showHex n ""))

            padLen :: Int
            padLen = max 0 (width - Txt.length hexStr)
        in  Txt.replicate padLen "0" <> hexStr

-- | 文書のメタデータ (タイトル・形式・フォルダ・タグ・ピン留め・作成/更新日時) を
-- YAML Frontmatter として先頭へ付与したテキストを生成する。
renderDocumentWithFrontmatter :: Document -> Text
renderDocumentWithFrontmatter doc =
    let folderLine :: Text
        folderLine = case doc.folder of
            Nothing -> "folder: null"
            Just fp -> "folder: " <> renderYamlDoubleQuoted (toText fp)

        tagLines :: [Text]
        tagLines = case tagSetToList doc.tags of
            [] -> ["tags: []"]
            ts -> "tags:" : map (\ tag -> "  - " <> renderYamlDoubleQuoted (toText tag)) ts

        pinnedLine :: Text
        pinnedLine = if doc.isPinned then "is_pinned: true" else "is_pinned: false"

        createdLine :: Text
        createdLine = "created_at: " <> renderYamlDoubleQuoted (formatUtcIso doc.createdAt)

        updatedLine :: Text
        updatedLine = "updated_at: " <> renderYamlDoubleQuoted (formatUtcIso doc.updatedAt)

        frontmatterLines :: [Text]
        frontmatterLines =
            [ "---"
            , "title: " <> renderYamlDoubleQuoted (toText doc.title)
            , "format: " <> renderYamlDoubleQuoted (toText doc.format)
            , folderLine
            ] <> tagLines <>
            [ pinnedLine
            , createdLine
            , updatedLine
            , "---"
            ]

        header :: Text
        header = Txt.intercalate "\n" frontmatterLines <> "\n"

        bodyText :: Text
        bodyText = toText doc.body
    in  if Txt.null bodyText
            then header
            else header <> "\n" <> bodyText
  where
    formatUtcIso :: UTCTime -> Text
    formatUtcIso ts = Txt.pack (formatTime defaultTimeLocale "%Y-%m-%dT%H:%M:%SZ" ts)

-- | 1 件の 'Document' から重複解決済みの 'ZipEntrySpec' と更新後予約パス集合を生成する。
prepareZipEntry :: Set Text -> Document -> (ZipEntrySpec, Set Text)
prepareZipEntry usedLowerPaths doc =
    let (entryPathVal, nextUsed) = buildZipEntryPath usedLowerPaths doc.folder doc.title doc.format
        spec :: ZipEntrySpec
        spec = ZipEntrySpec
            { entryPath  = entryPathVal
            , content    = renderDocumentWithFrontmatter doc
            , modifiedAt = doc.updatedAt
            }
    in  (spec, nextUsed)

-- Wasm ビルド時は不要な Show 辞書生成を省略してバイナリ肥大化を抑え、ネイティブテスト (shouldBe) のみ維持する。
#ifndef WASM
deriving instance Show BackupRestoreConflictPolicy
deriving instance Show BackupDuplicateKey
deriving instance Show BackupDocumentEntry
deriving instance Show BackupEntryError
deriving instance Show BackupEntryIssue
deriving instance Show BackupParseError
deriving instance Show ParsedBackupBundle
deriving instance Show BackupRestorePlan
deriving instance Show ZipExportScope
deriving instance Show ZipEntrySpec
#endif
