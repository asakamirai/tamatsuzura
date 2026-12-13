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
    , backupOrZipFileAcceptFilter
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
      -- * YAML Frontmatter 解析・安全クランプ純粋ロジック
    , ParsedFrontmatter(..)
    , splitYamlFrontmatter
    , parseYamlFrontmatter
    , clampTitleSafe
    , clampFolderPathSafe
    , clampTagsSafe
      -- * ZIP インポート型・純粋ロジック
    , ZipScanEntry(..)
    , ZipScanIssue(..)
    , ZipImportCandidate(..)
    , ParsedZipArchive(..)
    , ZipImportPlan(..)
    , backupDuplicateKeyFromZipCandidate
    , buildParsedZipArchive
    , planZipImport
    , buildCreateRequestFromZipEntry
    ) where

import           Control.Applicative           ((<|>))
import           Data.Aeson                    (FromJSON(..))
import qualified Data.Aeson                    as Aeson
import qualified Data.Aeson.Key                as AesonKey
import qualified Data.Aeson.KeyMap             as KeyMap
import qualified Data.Aeson.Types              as AesonTypes
import qualified Data.Char                     as Char
import           Data.Either                   (fromRight)
import qualified Data.Foldable                 as Foldable
import qualified Data.List.NonEmpty            as NE
import           Data.Maybe                    (fromMaybe, isJust)
import           Data.Set                      (Set)
import qualified Data.Set                      as Set
import           Data.Text                     (Text)
import qualified Data.Text                     as Txt
import qualified Data.Text.Encoding            as TxtEnc
import qualified Data.Text.Foreign             as TxtForeign
import           Data.Time.Clock               (UTCTime)
import           Data.Time.Format              (defaultTimeLocale, formatTime)
import           Numeric                       (readHex, showHex)
import           TamaTsuzura.Common.Api        (CreateDocumentRequest(..))
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentBody(..)
    , DocumentFormat(..)
    , DocumentSummary(..)
    , DocumentTitle
    , FolderPath
    , TagSet
    , emptyDocumentTitle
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
import           TamaTsuzura.Common.Validation
    ( ValidationError(..)
    , maxDocumentTitleLength
    , maxFolderDepth
    , maxFolderPathLength
    , maxTagLength
    , maxTagsPerDocument
    )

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

-- | JSON バックアップまたはフォルダ階層 ZIP アーカイブ選択ダイアログの @accept@ 属性値。
backupOrZipFileAcceptFilter :: Text
backupOrZipFileAcceptFilter = ".json,.zip,application/json,application/zip,application/x-zip-compressed"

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
    , createdAt     :: !(Maybe UTCTime)
      -- ^ 元の作成日時 (任意メタデータ)
    , updatedAt     :: !(Maybe UTCTime)
      -- ^ 元の更新日時 (任意メタデータ)
    , deletedAt     :: !(Maybe UTCTime)
      -- ^ 元のゴミ箱移動日時 (完全バックアップでゴミ箱文書を含む場合の診断用; M68 Phase 2)
    , revisionCount :: !Int
      -- ^ 完全バックアップに同梱されていたリビジョン履歴件数 (診断表示用; M68 Phase 2)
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
    | BackupEntryZipIssue !Text !Text
      -- ^ ZIP エントリ固有の事前検証エラー (エラーコード, 詳細)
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
    | BackupZipEncrypted
      -- ^ 暗号化 (パスワード保護) された ZIP アーカイブは非対応
    | BackupZipUnsupportedMethod !Text
      -- ^ 未対応の ZIP 圧縮方式が含まれている
    | BackupZipBomb !Text
      -- ^ ZIP bomb (異常圧縮比・展開後サイズ上限超過・不正ヘッダ) を検知した
    | BackupZipPathTraversal !Text
      -- ^ パストラバーサル・絶対パス・シンボリックリンクなど危険なパスを検知した
    | BackupZipMalformed !Text
      -- ^ ZIP 構造破損または未対応形式 (ZIP64 / マルチディスク等)
    | BackupZipEmpty
      -- ^ ZIP 内に取り込み対象のファイルが 1 件も存在しない
    | BackupZipTooManyEntries !Int !Int
      -- ^ ZIP 内エントリ数が上限を超えている (実際件数, 上限件数)
    deriving (Eq)

-- | JSON バックアップファイルの解析・個別検証結果。
data ParsedBackupBundle = ParsedBackupBundle
    { version            :: !Int
      -- ^ 解析されたスキーマバージョン
    , exportedAt         :: !(Maybe UTCTime)
      -- ^ バックアップ出力日時 (任意)
    , totalCount         :: !Int
      -- ^ @documents@ 配列内の総要素数
    , trashedCount       :: !Int
      -- ^ 有効エントリのうち元バックアップ時点でゴミ箱に属していた件数 (M68 Phase 2)
    , totalRevisionCount :: !Int
      -- ^ 有効エントリに同梱されていたリビジョン履歴の合計件数 (M68 Phase 2)
    , validEntries       :: ![BackupDocumentEntry]
      -- ^ ドメイン検証を通過した復元候補一覧 (元の出現順を維持)
    , entryIssues        :: ![BackupEntryIssue]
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

                            orderedValid :: [BackupDocumentEntry]
                            orderedValid = reverse revValid

                            trashedCnt :: Int
                            trashedCnt = length (filter (isJust . (.deletedAt)) orderedValid)

                            totalRevCnt :: Int
                            totalRevCnt = Foldable.foldl' (\ acc e -> acc + e.revisionCount) 0 orderedValid
                        Right ParsedBackupBundle
                            { version            = ver
                            , exportedAt         = mExportedAt
                            , totalCount         = totalDocs
                            , trashedCount       = trashedCnt
                            , totalRevisionCount = totalRevCnt
                            , validEntries       = orderedValid
                            , entryIssues        = reverse revIssues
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

        mDeletedAt :: Maybe UTCTime
        mDeletedAt = extractOptionalUtcField "deleted_at" obj

        revCount :: Int
        revCount = case KeyMap.lookup "revisions" obj of
            Just (Aeson.Array arr) -> length arr
            _                      -> 0
    Right BackupDocumentEntry
        { sourceId      = mSourceId
        , title         = validTitle
        , body          = validBody
        , format        = validFormat
        , folder        = validFolder
        , tags          = validTags
        , isPinned      = validPinned
        , createdAt     = mCreatedAt
        , updatedAt     = mUpdatedAt
        , deletedAt     = mDeletedAt
        , revisionCount = revCount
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
    { title         = entry.title
    , body          = entry.body
    , format        = entry.format
    , folder        = entry.folder
    , tags          = entry.tags
    , isPinned      = entry.isPinned
    , revisionNote  = Nothing
    , snapshotLabel = Nothing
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

-- | YAML Frontmatter から抽出された文書メタデータ (M66 Phase 2)。
-- 未指定キーは 'Nothing' として呼び出し側のフォールバック (ファイル名・フォルダ階層・現在フィルタ) を尊重する。
data ParsedFrontmatter = ParsedFrontmatter
    { fmTitle    :: !(Maybe Text)
      -- ^ @title@ スカラー (空文字 @""@ も @Just ""@ として明示保持し無題文書の往復精度を守る)
    , fmFormat   :: !(Maybe DocumentFormat)
      -- ^ @format@ (@markdown@ / @plain_text@ 等)
    , fmFolder   :: !(Maybe (Maybe Text))
      -- ^ @folder@: @Nothing@ = キー省略, @Just Nothing@ = 明示的 @folder: null@, @Just (Just raw)@ = フォルダ指定
    , fmTags     :: !(Maybe [Text])
      -- ^ @tags@: @Nothing@ = キー省略, @Just xs@ = タグ配列 (空配列含む)
    , fmIsPinned :: !(Maybe Bool)
      -- ^ @is_pinned@ / @pinned@ 真偽値
    } deriving (Eq)

emptyParsedFrontmatter :: ParsedFrontmatter
emptyParsedFrontmatter = ParsedFrontmatter
    { fmTitle    = Nothing
    , fmFormat   = Nothing
    , fmFolder   = Nothing
    , fmTags     = Nothing
    , fmIsPinned = Nothing
    }

-- | テキスト先頭の YAML Frontmatter ブロック (@---\\n...\\n---@) と残りの本文へ分離する。
-- M52 'renderDocumentWithFrontmatter' がヘッダ直後に挿入する空行 1 行を対称に 1 行だけ除去するため、
-- 空行始まり本文や空本文を含めてバイト完全一致で往復できる。
-- 閉じ区切り @---@ が見つからない場合は 'Nothing' を返す。
splitYamlFrontmatter :: Text -> Maybe (Text, Text)
splitYamlFrontmatter rawInput =
    let withoutBom :: Text
        withoutBom = fromMaybe rawInput (Txt.stripPrefix "\xFEFF" rawInput)
    in  case stripOpeningDelimiter withoutBom of
            Nothing        -> Nothing
            Just afterOpen -> findClosingDelimiter [] afterOpen
  where
    stripOpeningDelimiter :: Text -> Maybe Text
    stripOpeningDelimiter txt =
        case Txt.stripPrefix "---\r\n" txt of
            Just rest -> Just rest
            Nothing   -> Txt.stripPrefix "---\n" txt

    stripSingleLeadingBlankLine :: Text -> Text
    stripSingleLeadingBlankLine txt =
        case Txt.stripPrefix "\r\n" txt of
            Just rest -> rest
            Nothing   -> fromMaybe txt (Txt.stripPrefix "\n" txt)

    findClosingDelimiter :: [Text] -> Text -> Maybe (Text, Text)
    findClosingDelimiter accRev remaining
        | Txt.null remaining = Nothing
        | otherwise =
            let (rawLine, afterLine) = Txt.breakOn "\n" remaining
                cleanLine :: Text
                cleanLine = fromMaybe rawLine (Txt.stripSuffix "\r" rawLine)

                restAfterNl :: Text
                restAfterNl = fromMaybe "" (Txt.stripPrefix "\n" afterLine)
            in  if cleanLine == "---"
                    then Just (Txt.intercalate "\n" (reverse accRev), stripSingleLeadingBlankLine restAfterNl)
                    else if Txt.null afterLine
                        then Nothing
                        else findClosingDelimiter (cleanLine : accRev) restAfterNl

-- | YAML Frontmatter を含むテキストを解析し、'(ParsedFrontmatter, 本文)' を返す。
-- 水平線 (@---@) で囲まれた通常 Markdown 本文を誤って剥離しないよう、
-- ブロック内の全トップレベル非空行が有効な YAML マッピング行 (@key: ...@) であり
-- かつ 1 件以上のキーを含む場合にのみ 'Just' を返す。
parseYamlFrontmatter :: Text -> Maybe (ParsedFrontmatter, Text)
parseYamlFrontmatter rawInput = do
    (yamlBlock, bodyText) <- splitYamlFrontmatter rawInput
    let rawLines :: [Text]
        rawLines = Txt.splitOn "\n" yamlBlock
    parsed <- parseYamlLines emptyParsedFrontmatter 0 rawLines
    pure (parsed, bodyText)
  where
    parseYamlLines :: ParsedFrontmatter -> Int -> [Text] -> Maybe ParsedFrontmatter
    parseYamlLines acc keyCount []
        | keyCount > 0 = Just acc
        | otherwise    = Nothing
    parseYamlLines acc keyCount (ln : rest)
        | isBlankOrComment ln = parseYamlLines acc keyCount rest
        | isIndentedLine ln   = Nothing
        | otherwise = do
            (keyName, rawVal) <- splitKeyValueLine ln
            let normKey :: Text
                normKey = Txt.toLower keyName

                trimmedVal :: Text
                trimmedVal = Txt.strip rawVal
            case normKey of
                "tags"
                    | Txt.null trimmedVal ->
                        let (blockItems, afterBlock) = collectBlockSequence rest
                        in  parseYamlLines (acc { fmTags = Just blockItems }) (keyCount + 1) afterBlock
                    | otherwise ->
                        let (afterCont, _) = spanBlockContinuation rest
                            parsedTags :: Maybe [Text]
                            parsedTags = parseInlineTagsValue trimmedVal
                        in  case parsedTags of
                                Nothing -> parseYamlLines acc (keyCount + 1) afterCont
                                Just ts -> parseYamlLines (acc { fmTags = Just ts }) (keyCount + 1) afterCont
                "title" ->
                    let (afterCont, _) = spanBlockContinuation rest
                        nextTitle :: Maybe Text
                        nextTitle = case parseYamlScalar trimmedVal of
                            Just (Just s) -> Just s
                            _             -> acc.fmTitle
                    in  parseYamlLines (acc { fmTitle = nextTitle }) (keyCount + 1) afterCont
                "format" ->
                    let (afterCont, _) = spanBlockContinuation rest
                        nextFmt :: Maybe DocumentFormat
                        nextFmt = case parseYamlScalar trimmedVal of
                            Just (Just s) -> parseFrontmatterFormat s
                            _             -> acc.fmFormat
                    in  parseYamlLines (acc { fmFormat = nextFmt }) (keyCount + 1) afterCont
                "folder" ->
                    let (afterCont, _) = spanBlockContinuation rest
                        nextFolder :: Maybe (Maybe Text)
                        nextFolder = case parseYamlScalar trimmedVal of
                            Just Nothing  -> Just Nothing
                            Just (Just s)
                                | Txt.null (Txt.strip s) -> Just Nothing
                                | otherwise              -> Just (Just s)
                            Nothing       -> acc.fmFolder
                    in  parseYamlLines (acc { fmFolder = nextFolder }) (keyCount + 1) afterCont
                k | k == "is_pinned" || k == "pinned" ->
                    let (afterCont, _) = spanBlockContinuation rest
                        nextPin :: Maybe Bool
                        nextPin = parseYamlBool trimmedVal <|> acc.fmIsPinned
                    in  parseYamlLines (acc { fmIsPinned = nextPin }) (keyCount + 1) afterCont
                _ ->
                    let (afterCont, _) = spanBlockContinuation rest
                    in  parseYamlLines acc (keyCount + 1) afterCont

    isBlankOrComment :: Text -> Bool
    isBlankOrComment ln =
        let t :: Text
            t = Txt.strip ln
        in  Txt.null t || Txt.isPrefixOf "#" t

    isIndentedLine :: Text -> Bool
    isIndentedLine ln =
        case Txt.uncons ln of
            Just (' ', _)  -> True
            Just ('\t', _) -> True
            _              -> False

    isValidYamlKeyChar :: Char -> Bool
    isValidYamlKeyChar ch =
        (Char.isAscii ch && Char.isAlphaNum ch) || ch == '_' || ch == '-' || ch == '.'

    splitKeyValueLine :: Text -> Maybe (Text, Text)
    splitKeyValueLine ln =
        let (kPart, restPart) = Txt.breakOn ":" ln
            trimmedKey :: Text
            trimmedKey = Txt.strip kPart
        in  case Txt.stripPrefix ":" restPart of
                Nothing -> Nothing
                Just afterColon
                    | Txt.null trimmedKey -> Nothing
                    | not (Txt.all isValidYamlKeyChar trimmedKey) -> Nothing
                    | not (Txt.null afterColon) && not (isYamlAfterColonSpace afterColon) -> Nothing
                    | otherwise -> Just (trimmedKey, afterColon)

    isYamlAfterColonSpace :: Text -> Bool
    isYamlAfterColonSpace txt = case Txt.uncons txt of
        Just (' ', _)  -> True
        Just ('\t', _) -> True
        _              -> False

    spanBlockContinuation :: [Text] -> ([Text], [Text])
    spanBlockContinuation ls =
        let (cont, after) = span (\ l -> isIndentedLine l || isBlankOrComment l) ls
        in  (after, cont)

    collectBlockSequence :: [Text] -> ([Text], [Text])
    collectBlockSequence = go []
      where
        go :: [Text] -> [Text] -> ([Text], [Text])
        go acc [] = (reverse acc, [])
        go acc (l : lsRest)
            | isBlankOrComment l = go acc lsRest
            | otherwise =
                let stripped :: Text
                    stripped = Txt.dropWhile (\ c -> c == ' ' || c == '\t') l
                in  case Txt.stripPrefix "- " stripped of
                        Just itemRaw ->
                            case parseYamlScalar (Txt.strip itemRaw) of
                                Just (Just itemTxt) -> go (itemTxt : acc) lsRest
                                _                   -> go acc lsRest
                        Nothing
                            | stripped == "-" -> go acc lsRest
                            | isIndentedLine l -> go acc lsRest
                            | otherwise -> (reverse acc, l : lsRest)

    parseFrontmatterFormat :: Text -> Maybe DocumentFormat
    parseFrontmatterFormat raw =
        let lower :: Text
            lower = Txt.toLower (Txt.strip raw)
        in  case parseDocumentFormat lower of
                Right fmt -> Just fmt
                Left _    -> case lower of
                    "md"        -> Just FormatMarkdown
                    "plaintext" -> Just FormatPlainText
                    "plain"     -> Just FormatPlainText
                    "txt"       -> Just FormatPlainText
                    _           -> Nothing

    parseYamlBool :: Text -> Maybe Bool
    parseYamlBool raw =
        let stripped :: Text
            stripped = stripUnquotedComment raw
        in  case Txt.toLower stripped of
                "true"    -> Just True
                "yes"     -> Just True
                "false"   -> Just False
                "no"      -> Just False
                "\"true\""  -> Just True
                "\"false\"" -> Just False
                "'true'"  -> Just True
                "'false'" -> Just False
                _         -> Nothing

    parseInlineTagsValue :: Text -> Maybe [Text]
    parseInlineTagsValue raw =
        let clean :: Text
            clean = stripQuoteAwareTrailingComment raw
        in  if Txt.null clean || clean == "[]" || Txt.toLower clean `elem` ["null", "~"]
                then Just []
                else if Txt.isPrefixOf "[" clean && Txt.isSuffixOf "]" clean
                    then
                        let inner :: Text
                            inner = Txt.strip (Txt.drop 1 (Txt.dropEnd 1 clean))
                        in  if Txt.null inner
                                then Just []
                                else Just (parseFlowSequenceItems inner)
                    else case parseYamlScalar clean of
                        Just (Just singleTag)
                            | Txt.null (Txt.strip singleTag) -> Just []
                            | otherwise                      -> Just [singleTag]
                        Just Nothing -> Just []
                        Nothing      -> Nothing

    -- Strip trailing YAML comment (" #..." or "\t#...") outside single/double quotes.
    stripQuoteAwareTrailingComment :: Text -> Text
    stripQuoteAwareTrailingComment input =
        Txt.strip (go False False False True [] (Txt.unpack input))
      where
        go :: Bool -> Bool -> Bool -> Bool -> [Char] -> [Char] -> Text
        go _ _ _ _ acc [] = Txt.pack (reverse acc)
        go inDbl inSgl escaped prevSpace acc (c : cs)
            | inDbl && escaped = go True False False False (c : acc) cs
            | inDbl && c == '\\' = go True False True False (c : acc) cs
            | inDbl && c == '"' = go False False False False (c : acc) cs
            | inSgl && c == '\'' = case cs of
                ('\'' : cs') -> go False True False False ('\'' : '\'' : acc) cs'
                _            -> go False False False False (c : acc) cs
            | not inDbl && not inSgl && c == '#' && prevSpace =
                Txt.pack (reverse acc)
            | not inDbl && not inSgl && c == '"' = go True False False False (c : acc) cs
            | not inDbl && not inSgl && c == '\'' = go False True False False (c : acc) cs
            | otherwise = go inDbl inSgl False (c == ' ' || c == '\t') (c : acc) cs

    parseFlowSequenceItems :: Text -> [Text]
    parseFlowSequenceItems txt =
        [ val
        | piece <- splitFlowCommas txt
        , Just (Just val) <- [parseYamlScalar (Txt.strip piece)]
        ]

    splitFlowCommas :: Text -> [Text]
    splitFlowCommas input = go False False False [] [] (Txt.unpack input)
      where
        go :: Bool -> Bool -> Bool -> [Char] -> [Text] -> [Char] -> [Text]
        go _ _ _ cur acc [] =
            reverse (Txt.pack (reverse cur) : acc)
        go inDbl inSgl escaped cur acc (c : cs)
            | inDbl && escaped = go True False False (c : cur) acc cs
            | inDbl && c == '\\' = go True False True (c : cur) acc cs
            | inDbl && c == '"' = go False False False (c : cur) acc cs
            | inSgl && c == '\'' = case cs of
                ('\'' : cs') -> go False True False ('\'' : '\'' : cur) acc cs'
                _            -> go False False False (c : cur) acc cs
            | not inDbl && not inSgl && c == '"' = go True False False (c : cur) acc cs
            | not inDbl && not inSgl && c == '\'' = go False True False (c : cur) acc cs
            | not inDbl && not inSgl && c == ',' =
                go False False False [] (Txt.pack (reverse cur) : acc) cs
            | otherwise = go inDbl inSgl False (c : cur) acc cs

    -- Returns Just Nothing for YAML null (~ / null / empty), Just (Just txt) for string scalar, Nothing on malformed quote.
    parseYamlScalar :: Text -> Maybe (Maybe Text)
    parseYamlScalar raw =
        let trimmed :: Text
            trimmed = Txt.strip raw
        in  if Txt.null trimmed
                then Just Nothing
                else case Txt.uncons trimmed of
                    Just ('"', rest) -> Just <$> parseYamlDoubleQuoted rest
                    Just ('\'', rest) -> Just <$> parseYamlSingleQuoted rest
                    _ ->
                        let plain :: Text
                            plain = stripUnquotedComment trimmed
                        in  if Txt.null plain || Txt.toLower plain == "null" || plain == "~"
                                then Just Nothing
                                else Just (Just plain)

    stripUnquotedComment :: Text -> Text
    stripUnquotedComment txt =
        let (beforeHash, _) = Txt.breakOn " #" txt
            (beforeTabHash, _) = Txt.breakOn "\t#" beforeHash
        in  Txt.strip beforeTabHash

    parseYamlSingleQuoted :: Text -> Maybe Text
    parseYamlSingleQuoted input = go [] (Txt.unpack input)
      where
        go :: [Char] -> [Char] -> Maybe Text
        go _ [] = Nothing
        go acc ('\'' : '\'' : cs) = go ('\'' : acc) cs
        go acc ('\'' : cs) =
            let tailTrim :: Text
                tailTrim = Txt.strip (Txt.pack cs)
            in  if Txt.null tailTrim || Txt.isPrefixOf "#" tailTrim
                    then Just (Txt.pack (reverse acc))
                    else Nothing
        go acc (c : cs) = go (c : acc) cs

    parseYamlDoubleQuoted :: Text -> Maybe Text
    parseYamlDoubleQuoted input = go [] (Txt.unpack input)
      where
        go :: [Char] -> [Char] -> Maybe Text
        go _ [] = Nothing
        go acc ('"' : cs) =
            let tailTrim :: Text
                tailTrim = Txt.strip (Txt.pack cs)
            in  if Txt.null tailTrim || Txt.isPrefixOf "#" tailTrim
                    then Just (Txt.pack (reverse acc))
                    else Nothing
        go acc ('\\' : c : cs) = case c of
            '\\' -> go ('\\' : acc) cs
            '"'  -> go ('"' : acc) cs
            '/'  -> go ('/' : acc) cs
            'n'  -> go ('\n' : acc) cs
            'r'  -> go ('\r' : acc) cs
            't'  -> go ('\t' : acc) cs
            '0'  -> go ('\0' : acc) cs
            'a'  -> go ('\a' : acc) cs
            'b'  -> go ('\b' : acc) cs
            'f'  -> go ('\f' : acc) cs
            'v'  -> go ('\v' : acc) cs
            'e'  -> go ('\x1b' : acc) cs
            ' '  -> go (' ' : acc) cs
            'x'  -> decodeHexEscape 2 acc cs
            'u'  -> decodeHexEscape 4 acc cs
            'U'  -> decodeHexEscape 8 acc cs
            _    -> go (c : acc) cs
        go _ ['\\'] = Nothing
        go acc (c : cs) = go (c : acc) cs

        decodeHexEscape :: Int -> [Char] -> [Char] -> Maybe Text
        decodeHexEscape n acc cs =
            let (hexDigits, rest) = splitAt n cs
            in  if length hexDigits == n && all Char.isHexDigit hexDigits
                    then case readHex hexDigits of
                        [(cp, "")]
                            | cp >= 0 && cp <= 0x10FFFF && not (cp >= 0xD800 && cp <= 0xDFFF) ->
                                go (Char.chr cp : acc) rest
                        _ -> Nothing
                    else Nothing

-- | 外部 ZIP / YAML Frontmatter 由来タイトルを安全クランプし、常に有効な 'DocumentTitle' を返す。
-- 制御文字を空白へ置換し、前後空白除去後に 'maxDocumentTitleLength' 文字以内へ収める。
clampTitleSafe :: Text -> DocumentTitle
clampTitleSafe raw =
    let cleaned :: Text
        cleaned = Txt.strip (Txt.take maxDocumentTitleLength (Txt.strip (Txt.map replaceCtrl raw)))
    in  fromRight emptyDocumentTitle (mkDocumentTitle cleaned)
  where
    replaceCtrl :: Char -> Char
    replaceCtrl ch
        | Char.isControl ch = ' '
        | otherwise         = ch

-- | 外部 ZIP / YAML Frontmatter 由来のフォルダパスを安全クランプし、有効な 'FolderPath' または 'Nothing' を返す。
-- 制御文字除去・不正セグメント (@.@/@..@/空) 除去・最大階層 ('maxFolderDepth') 制限・最大文字数 ('maxFolderPathLength') クランプを行う。
clampFolderPathSafe :: Text -> Maybe FolderPath
clampFolderPathSafe raw =
    let normalized :: Text
        normalized = Txt.map replaceCtrl (Txt.replace "\\" "/" raw)

        rawSegs :: [Text]
        rawSegs =
            [ cleanedSeg
            | seg <- Txt.splitOn "/" normalized
            , let cleanedSeg = Txt.strip seg
            , not (Txt.null cleanedSeg)
            , cleanedSeg /= "."
            , cleanedSeg /= ".."
            ]

        depthClamped :: [Text]
        depthClamped = take maxFolderDepth rawSegs

        joinedPath :: Text
        joinedPath = fitSegmentsWithinLimit maxFolderPathLength depthClamped
    in  if Txt.null joinedPath
            then Nothing
            else case mkFolderPath joinedPath of
                Right fp -> Just fp
                Left _   -> Nothing
  where
    replaceCtrl :: Char -> Char
    replaceCtrl ch
        | Char.isControl ch = ' '
        | otherwise         = ch

    fitSegmentsWithinLimit :: Int -> [Text] -> Text
    fitSegmentsWithinLimit _ [] = ""
    fitSegmentsWithinLimit maxLen (firstSeg : restSegs) =
        let safeFirst :: Text
            safeFirst = Txt.strip (Txt.take maxLen firstSeg)
        in  if Txt.null safeFirst
                then ""
                else go safeFirst restSegs
      where
        go :: Text -> [Text] -> Text
        go acc [] = acc
        go acc (s : ss) =
            let candidate :: Text
                candidate = acc <> "/" <> s
            in  if Txt.length candidate <= maxLen
                    then go candidate ss
                    else acc

-- | 外部 ZIP / YAML Frontmatter 由来のタグ一覧を安全クランプし、常に有効な 'TagSet' を返す。
-- 各タグの制御文字置換・'maxTagLength' クランプ・空除去・重複除去・'maxTagsPerDocument' 件数上限適用を行う。
clampTagsSafe :: [Text] -> TagSet
clampTagsSafe rawTags =
    let cleanedList :: [Text]
        cleanedList = dedupLimit maxTagsPerDocument Set.empty rawTags
    in  fromRight emptyTagSet (mkTagSetFromTexts cleanedList)
  where
    replaceCtrl :: Char -> Char
    replaceCtrl ch
        | Char.isControl ch = ' '
        | otherwise         = ch

    cleanOne :: Text -> Text
    cleanOne raw =
        Txt.strip (Txt.take maxTagLength (Txt.strip (Txt.map replaceCtrl raw)))

    dedupLimit :: Int -> Set Text -> [Text] -> [Text]
    dedupLimit _ _ [] = []
    dedupLimit remaining _ _ | remaining <= 0 = []
    dedupLimit remaining seen (t : ts) =
        let c :: Text
            c = cleanOne t
        in  if Txt.null c || Set.member c seen
                then dedupLimit remaining seen ts
                else c : dedupLimit (remaining - 1) (Set.insert c seen) ts

-- | JS 側 'ZipImportReader' のスキャン結果に含まれる 1 有効エントリの軽量メタデータ。
-- 32-bit Wasm メモリ負荷を抑えるため、本文全文は保持せず先頭 Frontmatter スニペットのみを受け取る。
data ZipScanEntry = ZipScanEntry
    { zipEntryIndex         :: !Int
      -- ^ アーカイブ内 1 始まりエントリ番号 ('readZipImportEntry' の取得キー)
    , zipEntryPath          :: !Text
      -- ^ 正規化済み相対パス (例: @"小説/本編/第1章.md"@)
    , zipFrontmatterSnippet :: !(Maybe Text)
      -- ^ 先頭 YAML Frontmatter スニペット (存在しない場合は 'Nothing')
    , zipUncompressedBytes  :: !Int
      -- ^ 展開後バイト長
    , zipModifiedAtMs       :: !(Maybe Double)
      -- ^ ZIP ヘッダの更新日時 (UTC ミリ秒・任意)
    } deriving (Eq)

instance FromJSON ZipScanEntry where
    parseJSON = Aeson.withObject "ZipScanEntry" $ \ obj ->
        ZipScanEntry
            <$> obj Aeson..:  "entryIndex"
            <*> obj Aeson..:  "entryPath"
            <*> obj Aeson..:? "frontmatterSnippet"
            <*> obj Aeson..:  "uncompressedBytes"
            <*> obj Aeson..:? "modifiedAtMs"

-- | JS 側 'ZipImportReader' のスキャン時に除外された個別エントリの診断情報。
data ZipScanIssue = ZipScanIssue
    { zipIssueIndex  :: !Int
      -- ^ 1 始まりエントリ番号
    , zipIssuePath   :: !Text
      -- ^ 対象エントリの相対パス
    , zipIssueCode   :: !Text
      -- ^ エラーコード (@unsupported_file_type@, @entry_too_large@, @corrupt_entry@, @invalid_utf8@ 等)
    , zipIssueDetail :: !Text
      -- ^ 詳細メッセージ
    } deriving (Eq)

instance FromJSON ZipScanIssue where
    parseJSON = Aeson.withObject "ZipScanIssue" $ \ obj ->
        ZipScanIssue
            <$> obj Aeson..: "entryIndex"
            <*> obj Aeson..: "entryPath"
            <*> obj Aeson..: "code"
            <*> obj Aeson..: "detail"

-- | ZIP アーカイブの事前スキャンから構築された 1 文書分の復元候補 (本文は復元時に逐次読込)。
data ZipImportCandidate = ZipImportCandidate
    { zipCandIndex    :: !Int
      -- ^ JS 側 'ZipImportReader' のエントリ取得キー
    , zipCandPath     :: !Text
      -- ^ ZIP 内相対パス
    , zipCandTitle    :: !DocumentTitle
      -- ^ 復元される安全クランプ済みタイトル
    , zipCandFormat   :: !DocumentFormat
      -- ^ 復元される記法フォーマット
    , zipCandFolder   :: !(Maybe FolderPath)
      -- ^ 復元される安全クランプ済みフォルダパス (ルート直下は 'Nothing')
    , zipCandTags     :: !TagSet
      -- ^ 復元される安全クランプ済みタグ集合
    , zipCandIsPinned :: !Bool
      -- ^ 復元されるピン留め状態
    , zipCandHasFm    :: !Bool
      -- ^ 先頭に有効な YAML Frontmatter が含まれているか
    } deriving (Eq)

-- | ZIP アーカイブ全体の事前スキャン結果 (軽量メタデータ一覧 + 除外エントリ一覧 + JS ハンドル)。
data ParsedZipArchive = ParsedZipArchive
    { zipHandle          :: !Int
      -- ^ JS 側 'ZipImportReader' のアクティブハンドル (完了・中断・クリア・ログアウト時に必ず解放する)
    , zipTotalCount      :: !Int
      -- ^ アーカイブ内のファイル総数 (ディレクトリ・macOS メタデータを除く)
    , zipValidCandidates :: ![ZipImportCandidate]
      -- ^ 復元候補一覧 (出現順を維持)
    , zipEntryIssues     :: ![BackupEntryIssue]
      -- ^ 個別検証で除外されたエントリのエラー一覧 (出現順を維持)
    } deriving (Eq)

-- | 衝突ポリシー適用後の ZIP 復元実行計画。
data ZipImportPlan = ZipImportPlan
    { zipEntriesToImport :: ![ZipImportCandidate]
      -- ^ 実際に復元作成する候補一覧
    , zipSkippedCount    :: !Int
      -- ^ 既存文書との重複によりスキップされる件数
    , zipInvalidEntries  :: ![BackupEntryIssue]
      -- ^ 事前スキャンで除外されたエントリ一覧
    } deriving (Eq)

-- | 'ZipImportCandidate' から重複スキップ判定キーを構築する。
backupDuplicateKeyFromZipCandidate :: ZipImportCandidate -> BackupDuplicateKey
backupDuplicateKeyFromZipCandidate cand = BackupDuplicateKey
    { title  = cand.zipCandTitle
    , folder = cand.zipCandFolder
    , format = cand.zipCandFormat
    }

-- | JS 側 'ZipImportReader' のスキャン結果から 'ParsedZipArchive' を純粋に構築する。
-- 各エントリの YAML Frontmatter とフォルダ階層パスからタイトル・形式・フォルダ・タグ・ピンを安全クランプ付きで復元する。
buildParsedZipArchive :: Int -> Int -> [ZipScanEntry] -> [ZipScanIssue] -> ParsedZipArchive
buildParsedZipArchive handle totalCnt scanEntries scanIssues = ParsedZipArchive
    { zipHandle          = handle
    , zipTotalCount      = totalCnt
    , zipValidCandidates = map zipScanEntryToCandidate scanEntries
    , zipEntryIssues     = map zipScanIssueToEntryIssue scanIssues
    }
  where
    zipScanIssueToEntryIssue :: ZipScanIssue -> BackupEntryIssue
    zipScanIssueToEntryIssue iss = BackupEntryIssue
        { entryIndex = iss.zipIssueIndex
        , rawTitle   = Just iss.zipIssuePath
        , reason     = BackupEntryZipIssue iss.zipIssueCode iss.zipIssueDetail
        }

    zipScanEntryToCandidate :: ZipScanEntry -> ZipImportCandidate
    zipScanEntryToCandidate entry =
        let (mDirPath, baseName) = splitZipPathDirAndBase entry.zipEntryPath
            derivedTitle :: DocumentTitle
            derivedTitle = clampTitleSafe (stripZipFileExt baseName)

            inferredFmt :: DocumentFormat
            inferredFmt = inferFormatFromZipName baseName

            pathFolder :: Maybe FolderPath
            pathFolder = mDirPath >>= clampFolderPathSafe
        in  case entry.zipFrontmatterSnippet >>= parseYamlFrontmatter of
                Just (fm, _) ->
                    let resolvedTitle :: DocumentTitle
                        resolvedTitle = maybe derivedTitle clampTitleSafe fm.fmTitle

                        resolvedFmt :: DocumentFormat
                        resolvedFmt = fromMaybe inferredFmt fm.fmFormat

                        resolvedFolder :: Maybe FolderPath
                        resolvedFolder = case fm.fmFolder of
                            Nothing        -> pathFolder
                            Just Nothing   -> Nothing
                            Just (Just fp) -> clampFolderPathSafe fp

                        resolvedTags :: TagSet
                        resolvedTags = maybe emptyTagSet clampTagsSafe fm.fmTags

                        resolvedPin :: Bool
                        resolvedPin = fromMaybe False fm.fmIsPinned
                    in  ZipImportCandidate
                            { zipCandIndex    = entry.zipEntryIndex
                            , zipCandPath     = entry.zipEntryPath
                            , zipCandTitle    = resolvedTitle
                            , zipCandFormat   = resolvedFmt
                            , zipCandFolder   = resolvedFolder
                            , zipCandTags     = resolvedTags
                            , zipCandIsPinned = resolvedPin
                            , zipCandHasFm    = True
                            }
                Nothing ->
                    ZipImportCandidate
                        { zipCandIndex    = entry.zipEntryIndex
                        , zipCandPath     = entry.zipEntryPath
                        , zipCandTitle    = derivedTitle
                        , zipCandFormat   = inferredFmt
                        , zipCandFolder   = pathFolder
                        , zipCandTags     = emptyTagSet
                        , zipCandIsPinned = False
                        , zipCandHasFm    = False
                        }

    splitZipPathDirAndBase :: Text -> (Maybe Text, Text)
    splitZipPathDirAndBase pathTxt =
        let (dirWithSlash, basePart) = Txt.breakOnEnd "/" pathTxt
        in  case Txt.stripSuffix "/" dirWithSlash of
                Just dirOnly | not (Txt.null dirOnly) -> (Just dirOnly, basePart)
                _                                     -> (Nothing, basePart)

    inferFormatFromZipName :: Text -> DocumentFormat
    inferFormatFromZipName name =
        let lower :: Text
            lower = Txt.toLower (Txt.strip name)
        in  if any (`Txt.isSuffixOf` lower) [".markdown", ".mdown", ".mkd", ".md"]
                then FormatMarkdown
                else FormatPlainText

    stripZipFileExt :: Text -> Text
    stripZipFileExt name =
        let lower :: Text
            lower = Txt.toLower name
            exts :: [Text]
            exts = [".markdown", ".mdown", ".mkd", ".md", ".text", ".txt"]
        in  case filter (`Txt.isSuffixOf` lower) exts of
                (ext : _) -> Txt.take (Txt.length name - Txt.length ext) name
                []        -> name

-- | 選択された衝突ポリシーと既存の稼働中文書サマリから、ZIP 復元実行計画を構築する。
planZipImport ::
       BackupRestoreConflictPolicy
    -> [DocumentSummary]
    -> ParsedZipArchive
    -> ZipImportPlan
planZipImport policy existingSummaries archive = case policy of
    BackupConflictCreateAll -> ZipImportPlan
        { zipEntriesToImport = archive.zipValidCandidates
        , zipSkippedCount    = 0
        , zipInvalidEntries  = archive.zipEntryIssues
        }
    BackupConflictSkipDuplicate ->
        let existingKeys :: Set BackupDuplicateKey
            existingKeys = Set.fromList
                [ backupDuplicateKeyFromSummary summary
                | summary <- existingSummaries
                , not (isSummaryTrashed summary)
                ]

            stepCand :: ([ZipImportCandidate], Int) -> ZipImportCandidate -> ([ZipImportCandidate], Int)
            stepCand (accKeep, accSkipped) cand
                | Set.member (backupDuplicateKeyFromZipCandidate cand) existingKeys =
                    let nextSkipped :: Int
                        nextSkipped = accSkipped + 1
                    in  nextSkipped `seq` (accKeep, nextSkipped)
                | otherwise =
                    let nextKeep :: [ZipImportCandidate]
                        nextKeep = cand : accKeep
                    in  nextKeep `seq` (nextKeep, accSkipped)

            (revKeep, skipped) = Foldable.foldl' stepCand ([], 0) archive.zipValidCandidates
        in  ZipImportPlan
                { zipEntriesToImport = reverse revKeep
                , zipSkippedCount    = skipped
                , zipInvalidEntries  = archive.zipEntryIssues
                }

-- | オンデマンド読み出し済みの ZIP エントリ生テキストと候補メタデータから、
-- ドメイン検証済みの 'CreateDocumentRequest' を構築する。
-- 先頭 YAML Frontmatter が存在する場合は対称剥離し、改行を LF へ正規化する。
buildCreateRequestFromZipEntry ::
       ZipImportCandidate
    -> Text
    -> Either ValidationError CreateDocumentRequest
buildCreateRequestFromZipEntry cand rawContent = do
    let extractedBody :: Text
        extractedBody =
            if cand.zipCandHasFm
                then case parseYamlFrontmatter rawContent of
                    Just (_, bodyPart) -> bodyPart
                    Nothing            -> stripBom rawContent
                else stripBom rawContent

        normalizedBody :: Text
        normalizedBody = Txt.replace "\r" "\n" (Txt.replace "\r\n" "\n" extractedBody)
    validBody <- validateDocumentBody (DocumentBody normalizedBody)
    Right CreateDocumentRequest
        { title         = cand.zipCandTitle
        , body          = validBody
        , format        = cand.zipCandFormat
        , folder        = cand.zipCandFolder
        , tags          = cand.zipCandTags
        , isPinned      = cand.zipCandIsPinned
        , revisionNote  = Nothing
        , snapshotLabel = Nothing
        }
  where
    stripBom :: Text -> Text
    stripBom txt = fromMaybe txt (Txt.stripPrefix "\xFEFF" txt)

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
deriving instance Show ParsedFrontmatter
deriving instance Show ZipScanEntry
deriving instance Show ZipScanIssue
deriving instance Show ZipImportCandidate
deriving instance Show ParsedZipArchive
deriving instance Show ZipImportPlan
#endif
