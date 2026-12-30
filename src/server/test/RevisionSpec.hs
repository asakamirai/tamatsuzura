{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module RevisionSpec
    ( revisionSpec
    ) where

import           Control.Concurrent                 (forkIO, newEmptyMVar, putMVar, takeMVar, tryPutMVar)
import           Control.Exception                  (bracket, finally, try)
import           Control.Monad                      (forM_, when)
import           Control.Monad.IO.Class             (liftIO)
import qualified Data.Aeson                         as Aeson
import           Data.ByteString                    (ByteString)
import qualified Data.ByteString.Char8              as BS8
import qualified Data.ByteString.Lazy               as LazyBS
import           Data.Int                           (Int64)
import           Data.Maybe                         (fromMaybe, isJust)
import           Data.Text                          (Text)
import qualified Data.Text                          as Txt
import qualified Data.Text.Encoding                 as TxtEnc
import           Data.Time.Calendar                 (fromGregorian)
import           Data.Time.Clock                    (UTCTime(..), secondsToDiffTime)
import qualified Data.UUID                          as UUID
import qualified Data.UUID.V4                       as UUID4
import           Database.SQLite.Simple             (Only(..))
import qualified Database.SQLite.Simple             as SQLite
import qualified Network.HTTP.Types                 as Http
import qualified Network.Wai                        as Wai
import qualified Network.Wai.Test                   as WaiTest
import qualified System.Directory.OsPath            as DirOS
import           System.OsPath                      (OsPath)
import qualified System.OsPath                      as OS
import           TamaTsuzura.Common.Api
    ( ApiError(..)
    , ApiErrorCode(..)
    , CreateDocumentRequest(..)
    , DocumentListResponse(..)
    , DocumentSortOrder(..)
    , ListCursor
    , ListLimit
    , UpdateDocumentRequest(..)
    , defaultListLimitValue
    , defaultListOffsetValue
    , listCursorValue
    , listLimitValue
    , listOffsetValue
    , mkListLimit
    , mkListOffset
    , mkSearchQuery
    )
import           TamaTsuzura.Common.Auth
    ( AuthSessionResponse(..)
    , UserId
    , UserProfile(..)
    , mkPassword
    , mkUserId
    , mkUsername
    )
import           TamaTsuzura.Common.Diff
    ( UnifiedDiff
    , defaultContextLines
    , emptyUnifiedDiff
    , generateUnifiedDiff
    , generateUnifiedDiffWithContext
    )
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentBody(..)
    , DocumentFormat(..)
    , DocumentId
    , emptyDocumentTitle
    , emptyTagSet
    , initialRevisionNumber
    , mkDocumentId
    , mkDocumentTitle
    , mkFolderPath
    , mkRevisionNumber
    , mkTagSetFromTexts
    , revisionNumberValue
    )
import           TamaTsuzura.Common.Quantity
    ( nonNegativeInt64Value
    , nonNegativeIntValue
    , onePositiveInt
    , positiveIntValue
    )
import           TamaTsuzura.Common.Revision
    ( PruneRevisionsRequest(..)
    , PruneRevisionsResponse(..)
    , PruneRevisionsTarget(..)
    , RestoreRevisionRequest(..)
    , RevisionCompareResponse(..)
    , RevisionDetail(..)
    , RevisionListResponse(..)
    , RevisionSummary(..)
    , UpdateRevisionMetadataRequest(..)
    , defaultRestoreRevisionRequest
    , mkPruneKeepLatest
    , mkRevisionNote
    , mkSnapshotLabel
    )
import           TamaTsuzura.Common.Text            (ToText(..))
import           TamaTsuzura.Common.Validation      (QueryValidationError(..), ValidationError(..), maxListCursorLength)
import           TamaTsuzura.Server.Api
    ( CompareRevisionsQuery(..)
    , RawRevisionListQuery(..)
    , RevisionListQuery(..)
    , defaultRevisionListQuery
    , emptyRawRevisionListQuery
    , parseCompareRevisionsQuery
    , parseDiffContextParam
    , parseRevisionListQuery
    , parseRevisionNumberParam
    )
import           TamaTsuzura.Server.App                    (ServerAppOptions(..), defaultServerAppOptions, mkServerApplication)
import           TamaTsuzura.Server.Auth.Crypto
    ( fastTestPasswordHashParams
    , hashPasswordWithSalt
    )
import           TamaTsuzura.Server.Config                 (AuthSessionConfig(..), defaultAuthSessionConfig)
import           TamaTsuzura.Server.Middleware.AuthContext (csrfHeaderName)
import           TamaTsuzura.Server.Storage
    ( QuotaKind(..)
    , RevisionListFilter(..)
    , StorageConfig(..)
    , StorageError(..)
    , StorageHandle
    , StorageRecalculateReport(..)
    , UserStorageQuotas(..)
    , compareDocumentRevisions
    , compareDocumentRevisionsWithContext
    , createDocumentAt
    , defaultRevisionListFilter
    , defaultStorageConfig
    , defaultUserStorageQuotas
    , getDocument
    , getDocumentRevision
    , getDocumentRevisionWithContext
    , getUserStorageUsage
    , inMemoryStorageConfig
    , listDocumentRevisions
    , listDocumentRevisionsFiltered
    , listDocumentRevisionsFilteredWithCursor
    , mkBusyTimeoutMs
    , permanentDeleteDocument
    , pruneDocumentRevisions
    , recalculateStorageUsage
    , restoreDocumentRevisionAt
    , softDeleteDocumentAt
    , storageErrorToApiError
    , totalStorageBytes
    , updateDocumentAt
    , updateRevisionMetadata
    , withStorage
    )
import           TamaTsuzura.Server.Storage.Auth     (StoredUser(..), createUserAt)
import           TamaTsuzura.Server.Storage.Cursor   (DocumentCursorKey(..), encodeDocumentCursor)
import           TamaTsuzura.Server.Storage.Revision (computeRevisionContentHash)
import           TamaTsuzura.Server.Storage.Time     (utcTimeToUnixMicros)
import           Test.Hspec                         (Spec, describe, expectationFailure, it, shouldBe, shouldNotBe, shouldSatisfy)

data SessionHeaders = SessionHeaders
    { cookie :: !ByteString
    , csrf   :: !ByteString
    } deriving (Eq, Show)

revisionSpec :: Spec
revisionSpec = do
    revisionParamParserSpec
    revisionStorageSpec
    revisionApiSpec
    m68RevisionPhase1Spec
    m80RevisionCursorPaginationSpec
    m93RevisionPruningSpec

revisionParamParserSpec :: Spec
revisionParamParserSpec = describe "Revision query and path parameter validation" $ do
    it "parses revision list pagination defaults and valid bounds" $ do
        parseRevisionListQuery emptyRawRevisionListQuery `shouldBe` Right defaultRevisionListQuery
        parsed <- mustRight $ parseRevisionListQuery RawRevisionListQuery
            { rawNamedOnly = Nothing
            , rawSearch    = Nothing
            , rawLimit     = Just "20"
            , rawOffset    = Just "5"
            , rawCursor    = Nothing
            }
        listLimitValue parsed.limit `shouldBe` 20
        listOffsetValue parsed.offset `shouldBe` 5
        parsed.cursor `shouldBe` Nothing

        parsedCur <- mustRight $ parseRevisionListQuery emptyRawRevisionListQuery
            { rawLimit  = Just "10"
            , rawCursor = Just "eyJ2IjoxfQ"
            }
        fmap listCursorValue parsedCur.cursor `shouldBe` Just "eyJ2IjoxfQ"

    it "validates revision path parameters and reports exact field names" $ do
        r1 <- mustRight (parseRevisionNumberParam "1")
        revisionNumberValue r1 `shouldBe` 1
        r42 <- mustRight (parseRevisionNumberParam "42")
        revisionNumberValue r42 `shouldBe` 42

        assertFieldError "revision" (parseRevisionNumberParam "0")
        assertFieldError "revision" (parseRevisionNumberParam "-1")
        assertFieldError "revision" (parseRevisionNumberParam "abc")
        assertFieldError "revision" (parseRevisionNumberParam "99999999999999999999999")
        assertFieldError "limit" (parseRevisionListQuery emptyRawRevisionListQuery { rawLimit = Just "0" })
        assertFieldError "limit" (parseRevisionListQuery emptyRawRevisionListQuery { rawLimit = Just "201" })
        assertFieldError "offset" (parseRevisionListQuery emptyRawRevisionListQuery { rawOffset = Just "-1" })
        assertFieldError "cursor" (parseRevisionListQuery emptyRawRevisionListQuery { rawCursor = Just "" })
        assertFieldError "cursor" (parseRevisionListQuery emptyRawRevisionListQuery { rawCursor = Just "bad!cursor" })
        assertFieldError "cursor" (parseRevisionListQuery emptyRawRevisionListQuery { rawCursor = Just (Txt.replicate (maxListCursorLength + 1) "a") })
        assertFieldError "cursor" (parseRevisionListQuery emptyRawRevisionListQuery { rawCursor = Just "eyJ2IjoxfQ", rawOffset = Just "0" })

    it "maps RevisionNotFound and RevisionConflict to structured ApiError" $ do
        docId <- mustRight (mkDocumentId "doc-rev")
        r1 <- mustRight (mkRevisionNumber 1)
        r2 <- mustRight (mkRevisionNumber 2)

        let notFoundErr :: ApiError
            notFoundErr = storageErrorToApiError (RevisionNotFound docId r2)
        notFoundErr.code `shouldBe` ErrNotFound
        notFoundErr.field `shouldBe` Nothing

        let conflictErr :: ApiError
            conflictErr = storageErrorToApiError (RevisionConflict docId r1 r2)
        conflictErr.code `shouldBe` ErrConflict
        conflictErr.field `shouldBe` Just "base_revision"

revisionStorageSpec :: Spec
revisionStorageSpec = describe "Revision history SQLite storage" $ do
    it "records initial revision on create, appends diffs on content changes, skips metadata-only edits, and reconstructs every revision" $
        withInMemory $ \ storage -> do
            ownerId <- seedUser storage "user-1" "alice"
            docId <- mustRight (mkDocumentId "doc-history")
            t1Title <- mustRight (mkDocumentTitle "初版タイトル")
            t2Title <- mustRight (mkDocumentTitle "初版タイトル")
            t3Title <- mustRight (mkDocumentTitle "改題後タイトル")
            folder1 <- mustRight (mkFolderPath "notes/v1")
            folder2 <- mustRight (mkFolderPath "notes/v2")
            tags1 <- mustRight (mkTagSetFromTexts ["draft"])
            tags2 <- mustRight (mkTagSetFromTexts ["published", "review"])

            let ts1 :: UTCTime
                ts1 = utcAt 2026 11 21 10 0 0

                ts2 :: UTCTime
                ts2 = utcAt 2026 11 21 10 5 0

                ts3 :: UTCTime
                ts3 = utcAt 2026 11 21 10 10 0

                ts4 :: UTCTime
                ts4 = utcAt 2026 11 21 10 15 0

                body1 :: DocumentBody
                body1 = DocumentBody "1行目\n2行目\n3行目"

                body2 :: DocumentBody
                body2 = DocumentBody "1行目\n2行目を改訂\n3行目\n4行目を追加\n"

            -- r1: 新規作成
            d1 <- mustRight =<< createDocumentAt storage ownerId docId ts1 CreateDocumentRequest
                { title    = t1Title
                , body     = body1
                , format   = FormatMarkdown
                , folder   = Just folder1
                , tags     = tags1
                , isPinned = False
                , revisionNote = Nothing
                , snapshotLabel = Nothing
                }
            d1.revision `shouldBe` initialRevisionNumber

            -- r2: 本文変更 (base_revision = 1 一致)
            d2 <- mustRight =<< updateDocumentAt storage ownerId docId ts2 UpdateDocumentRequest
                { title         = t2Title
                , body          = body2
                , format        = FormatMarkdown
                , folder        = Just folder1
                , tags          = tags1
                , isPinned      = Nothing
                , baseRevision  = Just initialRevisionNumber
                , baseUpdatedAt = Nothing
                , revisionNote  = Nothing
                , snapshotLabel = Nothing
                }
            r2 <- mustRight (mkRevisionNumber 2)
            d2.revision `shouldBe` r2

            -- メタデータのみ変更 (folder / tags のみ): リビジョンは r2 のまま増えない
            d2Meta <- mustRight =<< updateDocumentAt storage ownerId docId ts3 UpdateDocumentRequest
                { title         = t2Title
                , body          = body2
                , format        = FormatMarkdown
                , folder        = Just folder2
                , tags          = tags2
                , isPinned      = Nothing
                , baseRevision  = Just r2
                , baseUpdatedAt = Nothing
                , revisionNote  = Nothing
                , snapshotLabel = Nothing
                }
            d2Meta.revision `shouldBe` r2
            d2Meta.folder `shouldBe` Just folder2
            d2Meta.tags `shouldBe` tags2

            -- base_revision 不一致時は RevisionConflict (DB は変更されない)
            eConflict <- updateDocumentAt storage ownerId docId ts4 UpdateDocumentRequest
                { title         = t3Title
                , body          = body2
                , format        = FormatPlainText
                , folder        = Just folder2
                , tags          = tags2
                , isPinned      = Nothing
                , baseRevision  = Just initialRevisionNumber
                , baseUpdatedAt = Nothing
                , revisionNote  = Nothing
                , snapshotLabel = Nothing
                }
            eConflict `shouldBe` Left (RevisionConflict docId initialRevisionNumber r2)

            -- r3: タイトルとフォーマットのみ変更 (本文は同一なので diff は空文字列)
            d3 <- mustRight =<< updateDocumentAt storage ownerId docId ts4 UpdateDocumentRequest
                { title         = t3Title
                , body          = body2
                , format        = FormatPlainText
                , folder        = Just folder2
                , tags          = tags2
                , isPinned      = Nothing
                , baseRevision  = Just r2
                , baseUpdatedAt = Nothing
                , revisionNote  = Nothing
                , snapshotLabel = Nothing
                }
            r3 <- mustRight (mkRevisionNumber 3)
            d3.revision `shouldBe` r3

            -- リビジョン一覧 (降順: r3, r2, r1) とページネーション
            allRevs <- mustRight =<< listDocumentRevisions storage ownerId docId defaultListLimitValue defaultListOffsetValue
            nonNegativeIntValue allRevs.total `shouldBe` 3
            map (\ s -> s.revision) allRevs.revisions `shouldBe` [r3, r2, initialRevisionNumber]
            case allRevs.revisions of
                [s3, s2, s1] -> do
                    s1.parentRevisionId `shouldBe` Nothing
                    s2.parentRevisionId `shouldBe` Just s1.id
                    s3.parentRevisionId `shouldBe` Just s2.id
                    s1.createdAt `shouldBe` ts1
                    s2.createdAt `shouldBe` ts2
                    s3.createdAt `shouldBe` ts4
                _ -> expectationFailure "Expected exactly 3 revision summaries"

            lim1 <- mustRight (mkListLimit 1)
            off1 <- mustRight (mkListOffset 1)
            pagedRevs <- mustRight =<< listDocumentRevisions storage ownerId docId lim1 off1
            nonNegativeIntValue pagedRevs.total `shouldBe` 3
            map (\ s -> s.revision) pagedRevs.revisions `shouldBe` [r2]

            -- 全リビジョンの再構成と diff / contentHash 検証
            det1 <- mustRight =<< getDocumentRevision storage ownerId docId initialRevisionNumber
            det1.title `shouldBe` t1Title
            det1.format `shouldBe` FormatMarkdown
            det1.body `shouldBe` body1
            det1.diff `shouldBe` generateUnifiedDiff "" (toText body1)
            h1 <- mustRight (computeRevisionContentHash t1Title FormatMarkdown body1)
            det1.contentHash `shouldBe` h1

            det2 <- mustRight =<< getDocumentRevision storage ownerId docId r2
            det2.title `shouldBe` t2Title
            det2.format `shouldBe` FormatMarkdown
            det2.body `shouldBe` body2
            det2.diff `shouldBe` generateUnifiedDiff (toText body1) (toText body2)

            det3 <- mustRight =<< getDocumentRevision storage ownerId docId r3
            det3.title `shouldBe` t3Title
            det3.format `shouldBe` FormatPlainText
            det3.body `shouldBe` body2
            det3.diff `shouldBe` emptyUnifiedDiff

            -- 存在しないリビジョンは RevisionNotFound
            r99 <- mustRight (mkRevisionNumber 99)
            eMissing <- getDocumentRevision storage ownerId docId r99
            eMissing `shouldBe` Left (RevisionNotFound docId r99)

    it "restores historical revisions as append-only new revisions while preserving folder/tags and skipping identical restores" $
        withInMemory $ \ storage -> do
            ownerId <- seedUser storage "user-1" "alice"
            docId <- mustRight (mkDocumentId "doc-restore")
            title1 <- mustRight (mkDocumentTitle "第1版")
            title2 <- mustRight (mkDocumentTitle "第2版")
            folderLatest <- mustRight (mkFolderPath "current/folder")
            tagsLatest <- mustRight (mkTagSetFromTexts ["keep-me"])

            let ts1 :: UTCTime
                ts1 = utcAt 2026 11 21 11 0 0

                ts2 :: UTCTime
                ts2 = utcAt 2026 11 21 11 10 0

                ts3 :: UTCTime
                ts3 = utcAt 2026 11 21 11 20 0

                ts4 :: UTCTime
                ts4 = utcAt 2026 11 21 11 30 0

            _ <- mustRight =<< createDocumentAt storage ownerId docId ts1 CreateDocumentRequest
                { title    = title1
                , body     = DocumentBody "v1 line 1\nv1 line 2\n"
                , format   = FormatMarkdown
                , folder   = Nothing
                , tags     = emptyTagSet
                , isPinned = False
                , revisionNote = Nothing
                , snapshotLabel = Nothing
                }
            d2 <- mustRight =<< updateDocumentAt storage ownerId docId ts2 UpdateDocumentRequest
                { title         = title2
                , body          = DocumentBody "v2 line 1\nv2 line 2\n"
                , format        = FormatPlainText
                , folder        = Just folderLatest
                , tags          = tagsLatest
                , isPinned      = Nothing
                , baseRevision  = Nothing
                , baseUpdatedAt = Nothing
                , revisionNote  = Nothing
                , snapshotLabel = Nothing
                }
            r2 <- mustRight (mkRevisionNumber 2)
            r3 <- mustRight (mkRevisionNumber 3)
            d2.revision `shouldBe` r2

            -- base_revision 不一致時は RevisionConflict
            eBadBase <- restoreDocumentRevisionAt storage ownerId docId initialRevisionNumber ts3 RestoreRevisionRequest
                { baseRevision = Just initialRevisionNumber
                }
            eBadBase `shouldBe` Left (RevisionConflict docId initialRevisionNumber r2)

            -- r1 へ復元 -> r3 が追記され、title/format/body は r1、folder/tags は現行 (r2) を維持
            d3 <- mustRight =<< restoreDocumentRevisionAt storage ownerId docId initialRevisionNumber ts3 RestoreRevisionRequest
                { baseRevision = Just r2
                }
            d3.revision `shouldBe` r3
            d3.title `shouldBe` title1
            d3.format `shouldBe` FormatMarkdown
            d3.body `shouldBe` DocumentBody "v1 line 1\nv1 line 2\n"
            d3.folder `shouldBe` Just folderLatest
            d3.tags `shouldBe` tagsLatest
            d3.updatedAt `shouldBe` ts3

            -- 既に同一内容 (r1 と同じ contentHash) へ再復元しても重複リビジョンを増やさない
            d3Again <- mustRight =<< restoreDocumentRevisionAt storage ownerId docId initialRevisionNumber ts4 defaultRestoreRevisionRequest
            d3Again `shouldBe` d3

            -- 復元後も r1, r2, r3 すべてが正確に再構成できる
            det1 <- mustRight =<< getDocumentRevision storage ownerId docId initialRevisionNumber
            det2 <- mustRight =<< getDocumentRevision storage ownerId docId r2
            det3 <- mustRight =<< getDocumentRevision storage ownerId docId r3
            det1.body `shouldBe` DocumentBody "v1 line 1\nv1 line 2\n"
            det2.body `shouldBe` DocumentBody "v2 line 1\nv2 line 2\n"
            det3.body `shouldBe` DocumentBody "v1 line 1\nv1 line 2\n"
            det3.diff `shouldBe` generateUnifiedDiff "v2 line 1\nv2 line 2\n" "v1 line 1\nv1 line 2\n"

            -- ゴミ箱内文書の履歴閲覧は可能、復元は DocumentInTrash
            _ <- mustRight =<< softDeleteDocumentAt storage ownerId docId ts4
            revListTrashed <- mustRight =<< listDocumentRevisions storage ownerId docId defaultListLimitValue defaultListOffsetValue
            nonNegativeIntValue revListTrashed.total `shouldBe` 3
            eRestoreTrashed <- restoreDocumentRevisionAt storage ownerId docId r2 ts4 defaultRestoreRevisionRequest
            eRestoreTrashed `shouldBe` Left (DocumentInTrash docId)

    it "cascades deletion of multi-revision chains on permanentDeleteDocument and detects tampered diff/hash as CorruptedData" $
        withTempDbPath "rev-integrity.sqlite3" $ \ dbPath -> do
            let cfg :: StorageConfig
                cfg = defaultStorageConfig dbPath
            ownerId <- mustRight =<< withStorage cfg (\ h -> Right <$> seedUser h "user-1" "alice")
            docCascade <- mustRight (mkDocumentId "doc-cascade")
            docTamper <- mustRight (mkDocumentId "doc-tamper")
            let ts1 :: UTCTime
                ts1 = utcAt 2026 11 21 12 0 0

                ts2 :: UTCTime
                ts2 = utcAt 2026 11 21 12 5 0

                ts3 :: UTCTime
                ts3 = utcAt 2026 11 21 12 10 0

            -- 複数リビジョンチェーンを持つ文書の完全削除で外部キー制約違反が起きず全行消える
            _ <- mustRight =<< withStorage cfg (\ h -> do
                _ <- mustRight =<< createDocumentAt h ownerId docCascade ts1 CreateDocumentRequest
                    { title    = emptyDocumentTitle
                    , body     = DocumentBody "line 1\n"
                    , format   = FormatMarkdown
                    , folder   = Nothing
                    , tags     = emptyTagSet
                    , isPinned = False
                    , revisionNote = Nothing
                    , snapshotLabel = Nothing
                    }
                _ <- mustRight =<< updateDocumentAt h ownerId docCascade ts2 UpdateDocumentRequest
                    { title         = emptyDocumentTitle
                    , body          = DocumentBody "line 1\nline 2\n"
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , isPinned      = Nothing
                    , baseRevision  = Nothing
                    , baseUpdatedAt = Nothing
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
                _ <- mustRight =<< updateDocumentAt h ownerId docCascade ts3 UpdateDocumentRequest
                    { title         = emptyDocumentTitle
                    , body          = DocumentBody "line 1\nline 2\nline 3\n"
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , isPinned      = Nothing
                    , baseRevision  = Nothing
                    , baseUpdatedAt = Nothing
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
                _ <- mustRight =<< softDeleteDocumentAt h ownerId docCascade ts3
                permanentDeleteDocument h ownerId docCascade)

            -- sqlite-simple の withConnection には OsPath 版がないため検証時のみ String へ変換する
            dbStr <- OS.decodeFS dbPath
            remainingRevs <- SQLite.withConnection dbStr $ \ conn ->
                SQLite.query
                    conn
                    "SELECT COUNT(*) FROM document_revisions WHERE document_id = ?"
                    (Only (toText docCascade))
                    :: IO [Only Int]
            remainingRevs `shouldBe` [Only 0]

            -- 改ざん検知テスト: diff が破損していると CorruptedData を返す
            _ <- mustRight =<< withStorage cfg (\ h -> do
                _ <- mustRight =<< createDocumentAt h ownerId docTamper ts1 CreateDocumentRequest
                    { title    = emptyDocumentTitle
                    , body     = DocumentBody "original\n"
                    , format   = FormatMarkdown
                    , folder   = Nothing
                    , tags     = emptyTagSet
                    , isPinned = False
                    , revisionNote = Nothing
                    , snapshotLabel = Nothing
                    }
                updateDocumentAt h ownerId docTamper ts2 UpdateDocumentRequest
                    { title         = emptyDocumentTitle
                    , body          = DocumentBody "modified\n"
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , isPinned      = Nothing
                    , baseRevision  = Nothing
                    , baseUpdatedAt = Nothing
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    })
            SQLite.withConnection dbStr $ \ conn ->
                SQLite.execute
                    conn
                    "UPDATE document_revisions SET diff = 'corrupted-diff' WHERE document_id = ? AND revision = 2"
                    (Only (toText docTamper))
            eCorruptedDiff <- withStorage cfg (\ h -> getDocumentRevision h ownerId docTamper initialRevisionNumber)
            eCorruptedDiff `shouldSatisfy` isCorruptedData

            -- 改ざん検知テスト: content_hash が不一致だと CorruptedData を返す
            r2 <- mustRight (mkRevisionNumber 2)
            SQLite.withConnection dbStr $ \ conn ->
                SQLite.execute
                    conn
                    "UPDATE document_revisions SET content_hash = ? WHERE document_id = ? AND revision = 2"
                    (Txt.replicate 64 "0", toText docTamper)
            eCorruptedHash <- withStorage cfg (\ h -> getDocumentRevision h ownerId docTamper r2)
            eCorruptedHash `shouldSatisfy` isCorruptedData

            -- 文書取得自体は正常 (documents 行は壊れていない)
            docStillReadable <- mustRight =<< withStorage cfg (\ h -> getDocument h ownerId docTamper)
            docStillReadable.revision `shouldBe` r2

    it "deletes deep (>1000) revision chains via permanentDeleteDocument and user deletion without hitting SQLite trigger depth limit" $
        withTempDbPath "deep-chain.sqlite3" $ \ dbPath -> do
            let cfg :: StorageConfig
                cfg = defaultStorageConfig dbPath
            (aliceId, bobId) <- mustRight =<< withStorage cfg (\ h -> do
                a <- seedUser h "user-deep-a" "deep_alice"
                b <- seedUser h "user-deep-b" "deep_bob"
                pure (Right (a, b)))
            docAlice <- mustRight (mkDocumentId "doc-deep-alice")
            docBob <- mustRight (mkDocumentId "doc-deep-bob")
            let ts :: UTCTime
                ts = utcAt 2026 11 21 13 0 0

                tsUs :: Int64
                tsUs = utcTimeToUnixMicros ts

                zeroHash :: Text
                zeroHash = Txt.replicate 64 "a"

            _ <- mustRight =<< withStorage cfg (\ h -> createDocumentAt h aliceId docAlice ts CreateDocumentRequest
                { title    = emptyDocumentTitle
                , body     = DocumentBody ""
                , format   = FormatMarkdown
                , folder   = Nothing
                , tags     = emptyTagSet
                , isPinned = False
                , revisionNote = Nothing
                , snapshotLabel = Nothing
                })
            _ <- mustRight =<< withStorage cfg (\ h -> createDocumentAt h bobId docBob ts CreateDocumentRequest
                { title    = emptyDocumentTitle
                , body     = DocumentBody ""
                , format   = FormatMarkdown
                , folder   = Nothing
                , tags     = emptyTagSet
                , isPinned = False
                , revisionNote = Nothing
                , snapshotLabel = Nothing
                })

            -- 各文書に 1,100 件 (SQLITE_MAX_TRIGGER_DEPTH = 1000 超) の parent_revision_id 連鎖を構築
            -- sqlite-simple の withConnection には OsPath 版がないためテストデータ生成時のみ String へ変換する
            dbStr <- OS.decodeFS dbPath
            let seedDeepChain :: Text -> Text -> IO ()
                seedDeepChain rawDocId prefix =
                    SQLite.withConnection dbStr $ \ conn -> do
                        SQLite.execute_ conn "PRAGMA foreign_keys = ON"
                        SQLite.execute_ conn "BEGIN IMMEDIATE"
                        [Only r1Id] <- SQLite.query
                            conn
                            "SELECT id FROM document_revisions WHERE document_id = ? AND revision = 1"
                            (Only rawDocId)
                            :: IO [Only Text]
                        forM_ ([2 .. 1100] :: [Int]) $ \ revNum -> do
                            let revId :: Text
                                revId = prefix <> "-r" <> Txt.pack (show revNum)

                                parentId :: Text
                                parentId
                                    | revNum == 2 = r1Id
                                    | otherwise   = prefix <> "-r" <> Txt.pack (show (revNum - 1))
                            SQLite.execute
                                conn
                                "INSERT INTO document_revisions\
                                \ (id, document_id, revision, parent_revision_id, title, format, diff, content_hash, created_at)\
                                \ VALUES (?, ?, ?, ?, '', 'markdown', '', ?, ?)"
                                (revId, rawDocId, revNum, parentId, zeroHash, tsUs)
                        SQLite.execute
                            conn
                            "UPDATE documents SET revision = 1100 WHERE id = ?"
                            (Only rawDocId)
                        SQLite.execute_ conn "COMMIT"

            seedDeepChain (toText docAlice) "alice"
            seedDeepChain (toText docBob) "bob"

            -- 1. Alice の 1,100 リビジョン文書をゴミ箱移動→完全削除
            _ <- mustRight =<< withStorage cfg (\ h -> softDeleteDocumentAt h aliceId docAlice ts)
            _ <- mustRight =<< withStorage cfg (\ h -> permanentDeleteDocument h aliceId docAlice)

            -- 2. Bob のユーザー削除による 1,100 リビジョン連鎖カスケード削除
            SQLite.withConnection dbStr $ \ conn -> do
                SQLite.execute_ conn "PRAGMA foreign_keys = ON"
                SQLite.execute conn "DELETE FROM users WHERE id = ?" (Only (toText bobId))
                revCount <- SQLite.query_ conn "SELECT COUNT(*) FROM document_revisions" :: IO [Only Int]
                revCount `shouldBe` [Only 0]

    it "allows non-blocking WAL revision reads during an active write lock and detects missing/out-of-sync revision chains" $
        withTempDbPath "rev-wal-corrupt.sqlite3" $ \ dbPath -> do
            let baseCfg :: StorageConfig
                baseCfg = defaultStorageConfig dbPath
            ownerId <- mustRight =<< withStorage baseCfg (\ h -> Right <$> seedUser h "user-wal" "wal_user")
            docId <- mustRight (mkDocumentId "doc-wal")
            let ts1 :: UTCTime
                ts1 = utcAt 2026 11 21 14 0 0

                ts2 :: UTCTime
                ts2 = utcAt 2026 11 21 14 5 0

                ts3 :: UTCTime
                ts3 = utcAt 2026 11 21 14 10 0

            _ <- mustRight =<< withStorage baseCfg (\ h -> createDocumentAt h ownerId docId ts1 CreateDocumentRequest
                { title    = emptyDocumentTitle
                , body     = DocumentBody "v1\n"
                , format   = FormatMarkdown
                , folder   = Nothing
                , tags     = emptyTagSet
                , isPinned = False
                , revisionNote = Nothing
                , snapshotLabel = Nothing
                })
            _ <- mustRight =<< withStorage baseCfg (\ h -> updateDocumentAt h ownerId docId ts2 UpdateDocumentRequest
                { title         = emptyDocumentTitle
                , body          = DocumentBody "v2\n"
                , format        = FormatMarkdown
                , folder        = Nothing
                , tags          = emptyTagSet
                , isPinned      = Nothing
                , baseRevision  = Nothing
                , baseUpdatedAt = Nothing
                , revisionNote  = Nothing
                , snapshotLabel = Nothing
                })
            _ <- mustRight =<< withStorage baseCfg (\ h -> updateDocumentAt h ownerId docId ts3 UpdateDocumentRequest
                { title         = emptyDocumentTitle
                , body          = DocumentBody "v3\n"
                , format        = FormatMarkdown
                , folder        = Nothing
                , tags          = emptyTagSet
                , isPinned      = Nothing
                , baseRevision  = Nothing
                , baseUpdatedAt = Nothing
                , revisionNote  = Nothing
                , snapshotLabel = Nothing
                })

            -- sqlite-simple の withConnection には OsPath 版がないためロック検証時のみ String へ変換する
            dbStr <- OS.decodeFS dbPath
            lockAcquired <- newEmptyMVar
            releaseSignal <- newEmptyMVar
            lockDone <- newEmptyMVar
            _ <- forkIO $
                SQLite.withConnection dbStr
                    ( \ conn -> do
                        SQLite.execute_ conn "BEGIN IMMEDIATE"
                        putMVar lockAcquired (Right ())
                        takeMVar releaseSignal
                        _ <- try (SQLite.execute_ conn "ROLLBACK") :: IO (Either SQLite.SQLError ())
                        pure ()
                    )
                    `finally` ( do
                        _ <- tryPutMVar lockAcquired (Left ("Lock thread exited early" :: Text))
                        _ <- tryPutMVar lockDone ()
                        pure ()
                    )
            _ <- mustRight =<< takeMVar lockAcquired
            zeroTimeout <- mustRight (mkBusyTimeoutMs 0)
            let noWaitCfg :: StorageConfig
                noWaitCfg = (defaultStorageConfig dbPath) { busyTimeoutMs = zeroTimeout }
            eListDuringLock <- withStorage noWaitCfg (\ h -> listDocumentRevisions h ownerId docId defaultListLimitValue defaultListOffsetValue)
            eDetailDuringLock <- withStorage noWaitCfg (\ h -> getDocumentRevision h ownerId docId initialRevisionNumber)
            putMVar releaseSignal ()
            takeMVar lockDone

            fmap (nonNegativeIntValue . (.total)) eListDuringLock `shouldBe` Right 3
            fmap (\ det -> det.body) eDetailDuringLock `shouldBe` Right (DocumentBody "v1\n")

            -- 中間リビジョン行 (r2) が欠損している破損 DB では CorruptedData を返す
            SQLite.withConnection dbStr $ \ conn -> do
                SQLite.execute_ conn "PRAGMA foreign_keys = OFF"
                SQLite.execute
                    conn
                    "DELETE FROM document_revisions WHERE document_id = ? AND revision = 2"
                    (Only (toText docId))
            eMissingMid <- withStorage baseCfg (\ h -> getDocumentRevision h ownerId docId initialRevisionNumber)
            eMissingMid `shouldSatisfy` isCorruptedData

            -- document_revisions.revision > documents.revision の不整合を CorruptedData として検出する
            r3 <- mustRight (mkRevisionNumber 3)
            SQLite.withConnection dbStr $ \ conn ->
                SQLite.execute
                    conn
                    "UPDATE documents SET revision = 1 WHERE id = ?"
                    (Only (toText docId))
            eExceedsCurrent <- withStorage baseCfg (\ h -> getDocumentRevision h ownerId docId r3)
            eExceedsCurrent `shouldSatisfy` isCorruptedData

    it "stores empty diff for r1, saves periodic checkpoints at r20, and reconstructs/compares via checkpoints" $
        withTempDbPath "rev-checkpoints.sqlite3" $ \ dbPath -> do
            let baseCfg :: StorageConfig
                baseCfg = defaultStorageConfig dbPath
            ownerId <- mustRight =<< withStorage baseCfg (\ h -> Right <$> seedUser h "user-cp" "cp_user")
            docId <- mustRight (mkDocumentId "doc-checkpoint")
            _ <- mustRight =<< withStorage baseCfg (\ h -> createDocumentAt h ownerId docId (utcAt 2026 11 22 0 0 0) CreateDocumentRequest
                { title    = emptyDocumentTitle
                , body     = DocumentBody "rev-1\n"
                , format   = FormatMarkdown
                , folder   = Nothing
                , tags     = emptyTagSet
                , isPinned = False
                , revisionNote = Nothing
                , snapshotLabel = Nothing
                })
            -- Update 24 times -> revisions r2..r25 (checkpoint saved at r20)
            mapM_
                ( \ revNum -> do
                    let nextBody :: DocumentBody
                        nextBody = DocumentBody ("rev-" <> Txt.pack (show revNum) <> "\n")
                    _ <- mustRight =<< withStorage baseCfg (\ h -> updateDocumentAt h ownerId docId (utcAt 2026 11 22 0 0 revNum) UpdateDocumentRequest
                        { title         = emptyDocumentTitle
                        , body          = nextBody
                        , format        = FormatMarkdown
                        , folder        = Nothing
                        , tags          = emptyTagSet
                        , isPinned      = Nothing
                        , baseRevision  = Nothing
                        , baseUpdatedAt = Nothing
                        , revisionNote  = Nothing
                        , snapshotLabel = Nothing
                        })
                    pure ()
                )
                [2 .. 25 :: Int]

            -- Verify r1 stored diff in SQLite is empty, while snapshot_body is populated at r20 only
            dbStr <- OS.decodeFS dbPath
            (r1RawDiff, cpRevs) <- SQLite.withConnection dbStr $ \ conn -> do
                r1Rows <- SQLite.query
                    conn
                    "SELECT diff FROM document_revisions WHERE document_id = ? AND revision = 1"
                    (Only (toText docId))
                    :: IO [Only Text]
                cpRows <- SQLite.query
                    conn
                    "SELECT revision FROM document_revisions WHERE document_id = ? AND snapshot_body IS NOT NULL ORDER BY revision ASC"
                    (Only (toText docId))
                    :: IO [Only Int]
                pure (r1Rows, map (\ (Only n) -> n) cpRows)
            r1RawDiff `shouldBe` [Only ""]
            cpRevs `shouldBe` [20]

            -- Verify GET r1 synthesizes diff on demand and GET r5 / r20 / compare r5..r25 all work accurately
            r1  <- mustRight (mkRevisionNumber 1)
            r5  <- mustRight (mkRevisionNumber 5)
            r20 <- mustRight (mkRevisionNumber 20)
            r25 <- mustRight (mkRevisionNumber 25)
            det1  <- mustRight =<< withStorage baseCfg (\ h -> getDocumentRevision h ownerId docId r1)
            det5  <- mustRight =<< withStorage baseCfg (\ h -> getDocumentRevision h ownerId docId r5)
            det20 <- mustRight =<< withStorage baseCfg (\ h -> getDocumentRevision h ownerId docId r20)
            det1.body `shouldBe` DocumentBody "rev-1\n"
            det1.diff `shouldBe` generateUnifiedDiff "" "rev-1\n"
            det5.body `shouldBe` DocumentBody "rev-5\n"
            det20.body `shouldBe` DocumentBody "rev-20\n"

            cmpFwd <- mustRight =<< withStorage baseCfg (\ h -> compareDocumentRevisions h ownerId docId r5 r25)
            cmpRev <- mustRight =<< withStorage baseCfg (\ h -> compareDocumentRevisions h ownerId docId r25 r5)
            cmpFwd.bodyDiff `shouldBe` generateUnifiedDiff "rev-5\n" "rev-25\n"
            cmpRev.bodyDiff `shouldBe` generateUnifiedDiff "rev-25\n" "rev-5\n"

            -- Direct storage compareDocumentRevisionsWithContext clamps out-of-range context to [0, 50]
            docClampId <- mustRight (mkDocumentId "doc-ctx-clamp")
            let clampLines :: [Text]
                clampLines = ["pad-" <> Txt.pack (show i) | i <- [1 .. 60 :: Int]]
                clampBody1 :: Text
                clampBody1 = Txt.unlines (clampLines <> ["mid-v1"] <> clampLines)
                clampBody2 :: Text
                clampBody2 = Txt.unlines (clampLines <> ["mid-v2"] <> clampLines)
            _ <- mustRight =<< withStorage baseCfg (\ h -> createDocumentAt h ownerId docClampId (utcAt 2026 11 22 0 5 0) CreateDocumentRequest
                { title    = emptyDocumentTitle
                , body     = DocumentBody clampBody1
                , format   = FormatMarkdown
                , folder   = Nothing
                , tags     = emptyTagSet
                , isPinned = False
                , revisionNote = Nothing
                , snapshotLabel = Nothing
                })
            _ <- mustRight =<< withStorage baseCfg (\ h -> updateDocumentAt h ownerId docClampId (utcAt 2026 11 22 0 5 1) UpdateDocumentRequest
                { title         = emptyDocumentTitle
                , body          = DocumentBody clampBody2
                , format        = FormatMarkdown
                , folder        = Nothing
                , tags          = emptyTagSet
                , isPinned      = Nothing
                , baseRevision  = Nothing
                , baseUpdatedAt = Nothing
                , revisionNote  = Nothing
                , snapshotLabel = Nothing
                })
            r2 <- mustRight (mkRevisionNumber 2)
            cmpClampNeg <- mustRight =<< withStorage baseCfg (\ h -> compareDocumentRevisionsWithContext h ownerId docClampId r1 r2 (-5))
            cmpClampMax <- mustRight =<< withStorage baseCfg (\ h -> compareDocumentRevisionsWithContext h ownerId docClampId r1 r2 999)
            cmpClampNeg.bodyDiff `shouldBe` generateUnifiedDiffWithContext 0 clampBody1 clampBody2
            cmpClampMax.bodyDiff `shouldBe` generateUnifiedDiffWithContext 50 clampBody1 clampBody2

            -- Tampering with r20 checkpoint snapshot_body must be caught by content_hash verification
            SQLite.withConnection dbStr $ \ conn ->
                SQLite.execute
                    conn
                    "UPDATE document_revisions SET snapshot_body = 'corrupted\n' WHERE document_id = ? AND revision = 20"
                    (Only (toText docId))
            eTamperedCp <- withStorage baseCfg (\ h -> getDocumentRevision h ownerId docId r20)
            eTamperedCp `shouldSatisfy` isCorruptedData

    it "M32 Phase 2: auto-checkpoints large full-rewrite diffs (>64 KiB & >body) and aborts rewind exceeding 32 MiB cumulative diff budget" $
        withTempDbPath "rev-m32-guards.sqlite3" $ \ dbPath -> do
            let baseCfg :: StorageConfig
                baseCfg = defaultStorageConfig dbPath
            ownerId <- mustRight =<< withStorage baseCfg (\ h -> Right <$> seedUser h "user-m32-rev" "m32_rev_user")
            docId <- mustRight (mkDocumentId "doc-m32-giant")
            let bodyA :: Text
                bodyA = Txt.unlines (map (\ i -> "alpha-line-" <> Txt.pack (show i) <> "-" <> Txt.replicate 50 "A") [1 .. 1100 :: Int])
                bodyB :: Text
                bodyB = Txt.unlines (map (\ i -> "beta-line-" <> Txt.pack (show i) <> "-" <> Txt.replicate 50 "B") [1 .. 1100 :: Int])
            _ <- mustRight =<< withStorage baseCfg (\ h -> createDocumentAt h ownerId docId (utcAt 2026 11 22 1 0 0) CreateDocumentRequest
                { title    = emptyDocumentTitle
                , body     = DocumentBody bodyA
                , format   = FormatMarkdown
                , folder   = Nothing
                , tags     = emptyTagSet
                , isPinned = False
                , revisionNote = Nothing
                , snapshotLabel = Nothing
                })
            -- Replacing 70+ KiB bodyA with 70+ KiB bodyB produces ~140 KiB diff (>64 KiB & >body) -> forces checkpoint at r2!
            _ <- mustRight =<< withStorage baseCfg (\ h -> updateDocumentAt h ownerId docId (utcAt 2026 11 22 1 0 1) UpdateDocumentRequest
                { title         = emptyDocumentTitle
                , body          = DocumentBody bodyB
                , format        = FormatMarkdown
                , folder        = Nothing
                , tags          = emptyTagSet
                , isPinned      = Nothing
                , baseRevision  = Nothing
                , baseUpdatedAt = Nothing
                , revisionNote  = Nothing
                , snapshotLabel = Nothing
                })
            dbStr <- OS.decodeFS dbPath
            cpRevs <- SQLite.withConnection dbStr $ \ conn -> do
                rows <- SQLite.query
                    conn
                    "SELECT revision FROM document_revisions WHERE document_id = ? AND snapshot_body IS NOT NULL ORDER BY revision ASC"
                    (Only (toText docId))
                    :: IO [Only Int]
                pure (map (\ (Only n) -> n) rows)
            cpRevs `shouldBe` [2]

            -- Simulate legacy DB with huge chained diffs > 32 MiB and verify RewindMemoryLimitExceeded guard triggers
            docLegacy <- mustRight (mkDocumentId "doc-m32-rewind-cap")
            _ <- mustRight =<< withStorage baseCfg (\ h -> createDocumentAt h ownerId docLegacy (utcAt 2026 11 22 2 0 0) CreateDocumentRequest
                { title    = emptyDocumentTitle
                , body     = DocumentBody "v1\n"
                , format   = FormatMarkdown
                , folder   = Nothing
                , tags     = emptyTagSet
                , isPinned = False
                , revisionNote = Nothing
                , snapshotLabel = Nothing
                })
            mapM_ (\ revNum -> do
                _ <- mustRight =<< withStorage baseCfg (\ h -> updateDocumentAt h ownerId docLegacy (utcAt 2026 11 22 2 0 revNum) UpdateDocumentRequest
                    { title         = emptyDocumentTitle
                    , body          = DocumentBody ("v" <> Txt.pack (show revNum) <> "\n")
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , isPinned      = Nothing
                    , baseRevision  = Nothing
                    , baseUpdatedAt = Nothing
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    })
                pure ()
                ) [2 .. 5 :: Int]
            -- Inject valid synthetic ~12 MiB unified diffs on r3..r5 (36 MiB cumulative > 32 MiB guard) with no checkpoints
            let b5 :: Text
                b5 = Txt.replicate (6 * 1024 * 1024) "e" <> "\n"

                b4 :: Text
                b4 = Txt.replicate (6 * 1024 * 1024) "d" <> "\n"

                b3 :: Text
                b3 = Txt.replicate (6 * 1024 * 1024) "c" <> "\n"

                b2 :: Text
                b2 = Txt.replicate (6 * 1024 * 1024) "b" <> "\n"

                mkReplaceDiff :: Text -> Text -> Text
                mkReplaceDiff oldLine newLine = "@@ -1 +1 @@\n-" <> oldLine <> "+" <> newLine
            SQLite.withConnection dbStr $ \ conn -> do
                SQLite.execute
                    conn
                    "UPDATE documents SET body = ? WHERE id = ?"
                    (b5, toText docLegacy)
                SQLite.execute
                    conn
                    "UPDATE document_revisions SET diff = ?, snapshot_body = NULL WHERE document_id = ? AND revision = 5"
                    (mkReplaceDiff b4 b5, toText docLegacy)
                SQLite.execute
                    conn
                    "UPDATE document_revisions SET diff = ?, snapshot_body = NULL WHERE document_id = ? AND revision = 4"
                    (mkReplaceDiff b3 b4, toText docLegacy)
                SQLite.execute
                    conn
                    "UPDATE document_revisions SET diff = ?, snapshot_body = NULL WHERE document_id = ? AND revision = 3"
                    (mkReplaceDiff b2 b3, toText docLegacy)
            r1 <- mustRight (mkRevisionNumber 1)
            eRewindCap <- withStorage baseCfg (\ h -> getDocumentRevision h ownerId docLegacy r1)
            case eRewindCap of
                Left (RewindMemoryLimitExceeded did _) -> did `shouldBe` docLegacy
                other -> expectationFailure ("Expected RewindMemoryLimitExceeded, got: " <> show other)

revisionApiSpec :: Spec
revisionApiSpec = describe "Revision history HTTP REST API endpoints" $ do
    it "serves revision listing, detail reconstruction, append-only rollback, base_revision conflicts, CSRF, and owner isolation" $
        withTestApp $ \ app -> do
            -- WaiTest.Session は Cookie Jar を自動保持するため、2 ユーザーの登録は独立セッションで行う
            alice <- WaiTest.runSession (registerTestUser "rev_alice") app
            bob <- WaiTest.runSession (registerTestUser "rev_bob") app

            WaiTest.runSession
                ( do
                    let aliceRead :: Http.RequestHeaders
                        aliceRead = [(Http.hCookie, alice.cookie)]

                        aliceWrite :: Http.RequestHeaders
                        aliceWrite = [(Http.hCookie, alice.cookie), (csrfHeaderName, alice.csrf)]

                        bobRead :: Http.RequestHeaders
                        bobRead = [(Http.hCookie, bob.cookie)]

                        bobWrite :: Http.RequestHeaders
                        bobWrite = [(Http.hCookie, bob.cookie), (csrfHeaderName, bob.csrf)]

                    -- 1. Alice creates a document (r1)
                    let createPayload :: LazyBS.ByteString
                        createPayload = Aeson.encode $ Aeson.object
                            [ "title"  Aeson..= ("初版" :: Text)
                            , "body"   Aeson..= ("line 1\nline 2\n" :: Text)
                            , "format" Aeson..= ("markdown" :: Text)
                            , "folder" Aeson..= ("docs/spec" :: Text)
                            , "tags"   Aeson..= (["m4"] :: [Text])
                            ]
                    resCreate <- sendJsonRequest Http.methodPost "/api/documents" aliceWrite (Just createPayload)
                    WaiTest.assertStatus 201 resCreate
                    doc1 <- liftDecode resCreate :: WaiTest.Session Document
                    liftEq (revisionNumberValue doc1.revision) 1

                    let docPath :: ByteString
                        docPath = "/api/documents/" <> TxtEnc.encodeUtf8 (toText doc1.id)

                        revsPath :: ByteString
                        revsPath = docPath <> "/revisions"

                    -- 2. Unauthenticated -> 401, missing CSRF on restore -> 403
                    resUnauthList <- sendJsonRequest Http.methodGet revsPath [] Nothing
                    WaiTest.assertStatus 401 resUnauthList

                    resUnauthDetail <- sendJsonRequest Http.methodGet (revsPath <> "/1") [] Nothing
                    WaiTest.assertStatus 401 resUnauthDetail

                    resNoCsrfRestore <- sendJsonRequest Http.methodPost (revsPath <> "/1/restore") aliceRead (Just "{}")
                    WaiTest.assertStatus 403 resNoCsrfRestore

                    -- 3. Update content with matching base_revision -> r2
                    let updatePayload2 :: LazyBS.ByteString
                        updatePayload2 = Aeson.encode $ Aeson.object
                            [ "title"         Aeson..= ("第2版" :: Text)
                            , "body"          Aeson..= ("line 1\nline 2 edited\nline 3\n" :: Text)
                            , "format"        Aeson..= ("plain_text" :: Text)
                            , "folder"        Aeson..= ("docs/spec/v2" :: Text)
                            , "tags"          Aeson..= (["m4", "updated"] :: [Text])
                            , "base_revision" Aeson..= (1 :: Int)
                            ]
                    resUpd2 <- sendJsonRequest Http.methodPut docPath aliceWrite (Just updatePayload2)
                    WaiTest.assertStatus 200 resUpd2
                    doc2 <- liftDecode resUpd2 :: WaiTest.Session Document
                    liftEq (revisionNumberValue doc2.revision) 2

                    -- 4. Update with stale base_revision -> 409 Conflict with field "base_revision"
                    resStalePut <- sendJsonRequest Http.methodPut docPath aliceWrite (Just updatePayload2)
                    WaiTest.assertStatus 409 resStalePut
                    staleErr <- liftDecode resStalePut :: WaiTest.Session ApiError
                    liftEq staleErr.code ErrConflict
                    liftEq staleErr.field (Just "base_revision")

                    -- 5. Metadata-only update does not create r3
                    let metaOnlyPayload :: LazyBS.ByteString
                        metaOnlyPayload = Aeson.encode $ Aeson.object
                            [ "title"         Aeson..= ("第2版" :: Text)
                            , "body"          Aeson..= ("line 1\nline 2 edited\nline 3\n" :: Text)
                            , "format"        Aeson..= ("plain_text" :: Text)
                            , "folder"        Aeson..= ("docs/archive" :: Text)
                            , "tags"          Aeson..= (["archived"] :: [Text])
                            , "base_revision" Aeson..= (2 :: Int)
                            ]
                    resMetaOnly <- sendJsonRequest Http.methodPut docPath aliceWrite (Just metaOnlyPayload)
                    WaiTest.assertStatus 200 resMetaOnly
                    doc2Meta <- liftDecode resMetaOnly :: WaiTest.Session Document
                    liftEq (revisionNumberValue doc2Meta.revision) 2

                    -- 6. Bob cannot inspect or restore Alice's revisions (404)
                    resBobList <- sendJsonRequest Http.methodGet revsPath bobRead Nothing
                    WaiTest.assertStatus 404 resBobList
                    resBobDetail <- sendJsonRequest Http.methodGet (revsPath <> "/1") bobRead Nothing
                    WaiTest.assertStatus 404 resBobDetail
                    resBobRestore <- sendJsonRequest Http.methodPost (revsPath <> "/1/restore") bobWrite (Just "{}")
                    WaiTest.assertStatus 404 resBobRestore

                    -- 7. List revisions (GET /api/documents/{id}/revisions)
                    resList <- sendJsonRequest Http.methodGet (revsPath <> "?limit=10&offset=0") aliceRead Nothing
                    WaiTest.assertStatus 200 resList
                    revList <- liftDecode resList :: WaiTest.Session RevisionListResponse
                    liftEq (nonNegativeIntValue revList.total) 2
                    liftEq (map (\ s -> revisionNumberValue s.revision) revList.revisions) [2, 1]

                    -- 8. Get historical revision detail (GET /api/documents/{id}/revisions/1)
                    resDet1 <- sendJsonRequest Http.methodGet (revsPath <> "/1") aliceRead Nothing
                    WaiTest.assertStatus 200 resDet1
                    det1 <- liftDecode resDet1 :: WaiTest.Session RevisionDetail
                    liftEq (revisionNumberValue det1.revision) 1
                    liftEq (toText det1.title) "初版"
                    liftEq det1.format FormatMarkdown
                    liftEq (toText det1.body) "line 1\nline 2\n"

                    -- 9. Invalid document ID / query params / revision param -> 400, missing revision -> 404
                    resBadDocId <- sendJsonRequest Http.methodGet "/api/documents/bad!id/revisions" aliceRead Nothing
                    WaiTest.assertStatus 400 resBadDocId
                    badDocIdErr <- liftDecode resBadDocId :: WaiTest.Session ApiError
                    liftEq badDocIdErr.code ErrValidation
                    liftEq badDocIdErr.field (Just "id")

                    resBadLimit <- sendJsonRequest Http.methodGet (revsPath <> "?limit=0") aliceRead Nothing
                    WaiTest.assertStatus 400 resBadLimit
                    badLimitErr <- liftDecode resBadLimit :: WaiTest.Session ApiError
                    liftEq badLimitErr.code ErrValidation
                    liftEq badLimitErr.field (Just "limit")

                    resBadOffset <- sendJsonRequest Http.methodGet (revsPath <> "?offset=-1") aliceRead Nothing
                    WaiTest.assertStatus 400 resBadOffset
                    badOffsetErr <- liftDecode resBadOffset :: WaiTest.Session ApiError
                    liftEq badOffsetErr.code ErrValidation
                    liftEq badOffsetErr.field (Just "offset")

                    resBadRev <- sendJsonRequest Http.methodGet (revsPath <> "/0") aliceRead Nothing
                    WaiTest.assertStatus 400 resBadRev
                    badRevErr <- liftDecode resBadRev :: WaiTest.Session ApiError
                    liftEq badRevErr.code ErrValidation
                    liftEq badRevErr.field (Just "revision")

                    resMissingRev <- sendJsonRequest Http.methodGet (revsPath <> "/99") aliceRead Nothing
                    WaiTest.assertStatus 404 resMissingRev
                    missingRevErr <- liftDecode resMissingRev :: WaiTest.Session ApiError
                    liftEq missingRevErr.code ErrNotFound

                    -- 10. Restore validation (malformed JSON / empty body / base_revision=0 -> 400), stale base_revision -> 409,
                    --     matching base_revision -> r3 (preserving folder/tags), null base_revision & self-restore -> no duplicate revision
                    resMalformedRestore <- sendJsonRequest Http.methodPost (revsPath <> "/1/restore") aliceWrite (Just "{bad-json")
                    WaiTest.assertStatus 400 resMalformedRestore

                    resEmptyRestore <- sendJsonRequest Http.methodPost (revsPath <> "/1/restore") aliceWrite (Just "")
                    WaiTest.assertStatus 400 resEmptyRestore

                    resZeroBaseRestore <- sendJsonRequest Http.methodPost (revsPath <> "/1/restore") aliceWrite (Just "{\"base_revision\":0}")
                    WaiTest.assertStatus 400 resZeroBaseRestore

                    resBadBaseRestore <- sendJsonRequest Http.methodPost (revsPath <> "/1/restore") aliceWrite (Just "{\"base_revision\":1}")
                    WaiTest.assertStatus 409 resBadBaseRestore
                    badBaseErr <- liftDecode resBadBaseRestore :: WaiTest.Session ApiError
                    liftEq badBaseErr.code ErrConflict
                    liftEq badBaseErr.field (Just "base_revision")

                    resRestore1 <- sendJsonRequest Http.methodPost (revsPath <> "/1/restore") aliceWrite (Just "{\"base_revision\":2}")
                    WaiTest.assertStatus 200 resRestore1
                    doc3 <- liftDecode resRestore1 :: WaiTest.Session Document
                    liftEq (revisionNumberValue doc3.revision) 3
                    liftEq (toText doc3.title) "初版"
                    liftEq doc3.format FormatMarkdown
                    liftEq (toText doc3.body) "line 1\nline 2\n"
                    liftEq (fmap toText doc3.folder) (Just "docs/archive")
                    liftEq doc3.tags doc2Meta.tags

                    -- 11. Restoring same content (including base_revision: null and self-restore r3 -> r3) does not create r4
                    resRestoreSame <- sendJsonRequest Http.methodPost (revsPath <> "/1/restore") aliceWrite (Just "{\"base_revision\":null}")
                    WaiTest.assertStatus 200 resRestoreSame
                    doc3Same <- liftDecode resRestoreSame :: WaiTest.Session Document
                    liftEq doc3Same doc3

                    resRestoreSelf <- sendJsonRequest Http.methodPost (revsPath <> "/3/restore") aliceWrite (Just "{}")
                    WaiTest.assertStatus 200 resRestoreSelf
                    doc3Self <- liftDecode resRestoreSelf :: WaiTest.Session Document
                    liftEq doc3Self doc3

                    -- 12. Trashed document allows revision list & detail inspection (200) but rejects rollback (409)
                    resTrash <- sendJsonRequest Http.methodDelete docPath aliceWrite Nothing
                    WaiTest.assertStatus 200 resTrash
                    trashed <- liftDecode resTrash :: WaiTest.Session Document
                    liftSatisfy trashed.deletedAt isJust

                    resTrashedRevs <- sendJsonRequest Http.methodGet revsPath aliceRead Nothing
                    WaiTest.assertStatus 200 resTrashedRevs

                    resTrashedRevDetail <- sendJsonRequest Http.methodGet (revsPath <> "/1") aliceRead Nothing
                    WaiTest.assertStatus 200 resTrashedRevDetail
                    trashedRev1 <- liftDecode resTrashedRevDetail :: WaiTest.Session RevisionDetail
                    liftEq (toText trashedRev1.body) "line 1\nline 2\n"

                    resTrashedRollback <- sendJsonRequest Http.methodPost (revsPath <> "/2/restore") aliceWrite (Just "{}")
                    WaiTest.assertStatus 409 resTrashedRollback
                    trashedRollbackErr <- liftDecode resTrashedRollback :: WaiTest.Session ApiError
                    liftEq trashedRollbackErr.code ErrConflict
                )
                app

    it "returns masked 500 JSON ApiError when stored revision diff chain is corrupted" $
        withTempDbPath "rev-api-corrupt.sqlite3" $ \ dbPath -> do
            let app :: Wai.Application
                app = mkServerApplication (defaultServerAppOptions (defaultStorageConfig dbPath))
                    { appAuth = defaultAuthSessionConfig { passwordHashParams = fastTestPasswordHashParams }
                    }
            alice <- WaiTest.runSession (registerTestUser "corrupt_api_user") app
            let aliceRead :: Http.RequestHeaders
                aliceRead = [(Http.hCookie, alice.cookie)]

                aliceWrite :: Http.RequestHeaders
                aliceWrite = [(Http.hCookie, alice.cookie), (csrfHeaderName, alice.csrf)]

            doc1 <- WaiTest.runSession
                ( do
                    res1 <- sendJsonRequest Http.methodPost "/api/documents" aliceWrite (Just "{\"body\":\"v1\\n\"}")
                    WaiTest.assertStatus 201 res1
                    d1 <- liftDecode res1 :: WaiTest.Session Document
                    let p :: ByteString
                        p = "/api/documents/" <> TxtEnc.encodeUtf8 (toText d1.id)
                    res2 <- sendJsonRequest Http.methodPut p aliceWrite (Just "{\"title\":\"\",\"body\":\"v2\\n\",\"format\":\"markdown\",\"tags\":[]}")
                    WaiTest.assertStatus 200 res2
                    pure d1
                )
                app

            -- sqlite-simple の withConnection には OsPath 版がないため破損データ注入時のみ String へ変換する
            dbStr <- OS.decodeFS dbPath
            SQLite.withConnection dbStr $ \ conn ->
                SQLite.execute
                    conn
                    "UPDATE document_revisions SET diff = 'broken-diff' WHERE document_id = ? AND revision = 2"
                    (Only (toText doc1.id))

            WaiTest.runSession
                ( do
                    let rev1Path :: ByteString
                        rev1Path = "/api/documents/" <> TxtEnc.encodeUtf8 (toText doc1.id) <> "/revisions/1"
                    res500 <- sendJsonRequest Http.methodGet rev1Path aliceRead Nothing
                    WaiTest.assertStatus 500 res500
                    err500 <- liftDecode res500 :: WaiTest.Session ApiError
                    liftEq err500.code ErrInternalServer
                    liftEq err500.message "Internal server error"
                    liftEq err500.field Nothing
                )
                app

    it "compares any two revisions with metadata flags, handles reverse/same revision, validates params, and enforces owner isolation" $
        withTestApp $ \ app -> do
            assertFieldError "from"    (parseCompareRevisionsQuery Nothing (Just "2") Nothing)
            assertFieldError "to"      (parseCompareRevisionsQuery (Just "1") Nothing Nothing)
            assertFieldError "from"    (parseCompareRevisionsQuery (Just "0") (Just "2") Nothing)
            assertFieldError "to"      (parseCompareRevisionsQuery (Just "1") (Just "abc") Nothing)
            assertFieldError "context" (parseCompareRevisionsQuery (Just "1") (Just "2") (Just "-1"))
            assertFieldError "context" (parseCompareRevisionsQuery (Just "1") (Just "2") (Just "51"))
            assertFieldError "context" (parseCompareRevisionsQuery (Just "1") (Just "2") (Just "abc"))
            assertFieldError "context" (parseCompareRevisionsQuery (Just "1") (Just "2") (Just ""))
            assertFieldError "context" (parseCompareRevisionsQuery (Just "1") (Just "2") (Just "99999999999999999999999"))
            parsedDefCtx <- mustRight (parseCompareRevisionsQuery (Just "1") (Just "2") Nothing)
            parsedDefCtx.contextLines `shouldBe` defaultContextLines
            parsedZeroCtx <- mustRight (parseCompareRevisionsQuery (Just "1") (Just "2") (Just "0"))
            parsedZeroCtx.contextLines `shouldBe` 0
            parsedMaxCtx <- mustRight (parseCompareRevisionsQuery (Just "1") (Just "2") (Just "50"))
            parsedMaxCtx.contextLines `shouldBe` 50

            WaiTest.runSession
                ( do
                    alice <- registerTestUser "cmp_alice"
                    let aliceRead :: Http.RequestHeaders
                        aliceRead = [(Http.hCookie, alice.cookie)]

                        aliceWrite :: Http.RequestHeaders
                        aliceWrite = [(Http.hCookie, alice.cookie), (csrfHeaderName, alice.csrf)]

                    let payload1 :: LazyBS.ByteString
                        payload1 = Aeson.encode $ Aeson.object
                            [ "title"  Aeson..= ("初版タイトル" :: Text)
                            , "body"   Aeson..= ("line1\nline2\n" :: Text)
                            , "format" Aeson..= ("markdown" :: Text)
                            ]

                        payload2 :: LazyBS.ByteString
                        payload2 = Aeson.encode $ Aeson.object
                            [ "title"  Aeson..= ("初版タイトル" :: Text)
                            , "body"   Aeson..= ("line1\nline2-v2\n" :: Text)
                            , "format" Aeson..= ("markdown" :: Text)
                            , "tags"   Aeson..= ([] :: [Text])
                            ]

                        payload3 :: LazyBS.ByteString
                        payload3 = Aeson.encode $ Aeson.object
                            [ "title"  Aeson..= ("改訂タイトル" :: Text)
                            , "body"   Aeson..= ("line1\nline2-v3\nline3\n" :: Text)
                            , "format" Aeson..= ("plain_text" :: Text)
                            , "tags"   Aeson..= ([] :: [Text])
                            ]

                    resCreate <- sendJsonRequest Http.methodPost "/api/documents" aliceWrite (Just payload1)
                    WaiTest.assertStatus 201 resCreate
                    doc1 <- liftDecode resCreate :: WaiTest.Session Document
                    let docPath :: ByteString
                        docPath = "/api/documents/" <> TxtEnc.encodeUtf8 (toText doc1.id)

                        cmpBase :: ByteString
                        cmpBase = docPath <> "/revisions/compare"

                    resU2 <- sendJsonRequest Http.methodPut docPath aliceWrite (Just payload2)
                    WaiTest.assertStatus 200 resU2
                    resU3 <- sendJsonRequest Http.methodPut docPath aliceWrite (Just payload3)
                    WaiTest.assertStatus 200 resU3

                    -- 1. Forward comparison r1 -> r3
                    resFwd <- sendJsonRequest Http.methodGet (cmpBase <> "?from=1&to=3") aliceRead Nothing
                    WaiTest.assertStatus 200 resFwd
                    cmpFwd <- liftDecode resFwd :: WaiTest.Session RevisionCompareResponse
                    liftEq cmpFwd.documentId doc1.id
                    liftEq (revisionNumberValue cmpFwd.fromRevision.revision) 1
                    liftEq (revisionNumberValue cmpFwd.toRevision.revision) 3
                    liftEq cmpFwd.titleChanged True
                    liftEq cmpFwd.formatChanged True
                    liftEq cmpFwd.bodyDiff (generateUnifiedDiff "line1\nline2\n" "line1\nline2-v3\nline3\n")

                    -- 1b. Custom context query on multi-line body verifies distinct 0 / 3 / 10 contexts & 400 validation
                    let bodyLong1 :: Text
                        bodyLong1 = Txt.unlines ["ctx1", "ctx2", "ctx3", "ctx4", "ctx5", "target-v1", "ctx6", "ctx7", "ctx8", "ctx9", "ctx10"]
                        bodyLong2 :: Text
                        bodyLong2 = Txt.unlines ["ctx1", "ctx2", "ctx3", "ctx4", "ctx5", "target-v2", "ctx6", "ctx7", "ctx8", "ctx9", "ctx10"]
                        payloadCtx1 :: LazyBS.ByteString
                        payloadCtx1 = Aeson.encode $ Aeson.object
                            [ "title"  Aeson..= ("コンテキスト確認" :: Text)
                            , "body"   Aeson..= bodyLong1
                            , "format" Aeson..= ("markdown" :: Text)
                            ]
                        payloadCtx2 :: LazyBS.ByteString
                        payloadCtx2 = Aeson.encode $ Aeson.object
                            [ "title"  Aeson..= ("コンテキスト確認" :: Text)
                            , "body"   Aeson..= bodyLong2
                            , "format" Aeson..= ("markdown" :: Text)
                            , "tags"   Aeson..= ([] :: [Text])
                            ]
                    resCtxDoc <- sendJsonRequest Http.methodPost "/api/documents" aliceWrite (Just payloadCtx1)
                    WaiTest.assertStatus 201 resCtxDoc
                    ctxDoc <- liftDecode resCtxDoc :: WaiTest.Session Document
                    let ctxDocPath :: ByteString
                        ctxDocPath = "/api/documents/" <> TxtEnc.encodeUtf8 (toText ctxDoc.id)
                        ctxCmpBase :: ByteString
                        ctxCmpBase = ctxDocPath <> "/revisions/compare"
                    resCtxUpd <- sendJsonRequest Http.methodPut ctxDocPath aliceWrite (Just payloadCtx2)
                    WaiTest.assertStatus 200 resCtxUpd

                    resCtx0 <- sendJsonRequest Http.methodGet (ctxCmpBase <> "?from=1&to=2&context=0") aliceRead Nothing
                    WaiTest.assertStatus 200 resCtx0
                    cmpCtx0 <- liftDecode resCtx0 :: WaiTest.Session RevisionCompareResponse
                    liftEq cmpCtx0.bodyDiff (generateUnifiedDiffWithContext 0 bodyLong1 bodyLong2)

                    resCtxDef <- sendJsonRequest Http.methodGet (ctxCmpBase <> "?from=1&to=2") aliceRead Nothing
                    WaiTest.assertStatus 200 resCtxDef
                    cmpCtxDef <- liftDecode resCtxDef :: WaiTest.Session RevisionCompareResponse
                    liftEq cmpCtxDef.bodyDiff (generateUnifiedDiffWithContext 3 bodyLong1 bodyLong2)

                    resCtx10 <- sendJsonRequest Http.methodGet (ctxCmpBase <> "?from=1&to=2&context=10") aliceRead Nothing
                    WaiTest.assertStatus 200 resCtx10
                    cmpCtx10 <- liftDecode resCtx10 :: WaiTest.Session RevisionCompareResponse
                    liftEq cmpCtx10.bodyDiff (generateUnifiedDiffWithContext 10 bodyLong1 bodyLong2)
                    liftEq (cmpCtx0.bodyDiff /= cmpCtxDef.bodyDiff && cmpCtxDef.bodyDiff /= cmpCtx10.bodyDiff) True

                    resCtxNeg <- sendJsonRequest Http.methodGet (ctxCmpBase <> "?from=1&to=2&context=-1") aliceRead Nothing
                    WaiTest.assertStatus 400 resCtxNeg
                    errCtxNeg <- liftDecode resCtxNeg :: WaiTest.Session ApiError
                    liftEq errCtxNeg.code ErrValidation
                    liftEq errCtxNeg.field (Just "context")
                    resCtxOver <- sendJsonRequest Http.methodGet (ctxCmpBase <> "?from=1&to=2&context=51") aliceRead Nothing
                    WaiTest.assertStatus 400 resCtxOver

                    -- 2. Reverse comparison r3 -> r1
                    resRev <- sendJsonRequest Http.methodGet (cmpBase <> "?from=3&to=1") aliceRead Nothing
                    WaiTest.assertStatus 200 resRev
                    cmpRev <- liftDecode resRev :: WaiTest.Session RevisionCompareResponse
                    liftEq cmpRev.bodyDiff (generateUnifiedDiff "line1\nline2-v3\nline3\n" "line1\nline2\n")

                    -- 3. Same revision r2 -> r2 yields empty diff and no metadata changes
                    resSame <- sendJsonRequest Http.methodGet (cmpBase <> "?from=2&to=2") aliceRead Nothing
                    WaiTest.assertStatus 200 resSame
                    cmpSame <- liftDecode resSame :: WaiTest.Session RevisionCompareResponse
                    liftEq cmpSame.titleChanged False
                    liftEq cmpSame.formatChanged False
                    liftEq cmpSame.bodyDiff emptyUnifiedDiff

                    -- 4. Missing query param returns 400
                    resBad <- sendJsonRequest Http.methodGet (cmpBase <> "?from=1") aliceRead Nothing
                    WaiTest.assertStatus 400 resBad

                    -- 5. Non-existent revision returns 404 (both to and from)
                    resNoRevTo <- sendJsonRequest Http.methodGet (cmpBase <> "?from=1&to=99") aliceRead Nothing
                    WaiTest.assertStatus 404 resNoRevTo
                    resNoRevFrom <- sendJsonRequest Http.methodGet (cmpBase <> "?from=99&to=1") aliceRead Nothing
                    WaiTest.assertStatus 404 resNoRevFrom

                    -- 6. Trashed document revisions remain comparable (200)
                    resTrash <- sendJsonRequest Http.methodDelete docPath aliceWrite Nothing
                    WaiTest.assertStatus 200 resTrash
                    resTrashedCmp <- sendJsonRequest Http.methodGet (cmpBase <> "?from=1&to=3") aliceRead Nothing
                    WaiTest.assertStatus 200 resTrashedCmp

                    -- 7. Another user cannot compare Alice's revisions (404)
                    bob <- registerTestUser "cmp_bob"
                    let bobRead :: Http.RequestHeaders
                        bobRead = [(Http.hCookie, bob.cookie)]
                    resBob <- sendJsonRequest Http.methodGet (cmpBase <> "?from=1&to=3") bobRead Nothing
                    WaiTest.assertStatus 404 resBob
                    pure cmpBase
                )
                app
                >>= \ cmpBasePath ->
                    -- 8. Unauthenticated request in a clean session returns 401
                    WaiTest.runSession
                        ( do
                            resUnauth <- sendJsonRequest Http.methodGet (cmpBasePath <> "?from=1&to=3") [] Nothing
                            WaiTest.assertStatus 401 resUnauth
                        )
                        app

m68RevisionPhase1Spec :: Spec
m68RevisionPhase1Spec = describe "M68 Phase 1: Revision notes, snapshot labels, line counts, filtering, and single-revision custom context" $ do
    it "parses named_only, q, and diff context query parameters with exact field error reporting" $ do
        qVal <- mustRight $ parseRevisionListQuery RawRevisionListQuery
            { rawNamedOnly = Just "true"
            , rawSearch    = Just "初稿 -draft"
            , rawLimit     = Just "10"
            , rawOffset    = Just "0"
            , rawCursor    = Nothing
            }
        qVal.namedOnly `shouldBe` True
        fmap toText qVal.search `shouldBe` Just "初稿 -draft"
        assertFieldError "named_only" (parseRevisionListQuery emptyRawRevisionListQuery { rawNamedOnly = Just "yes" })
        assertFieldError "q" (parseRevisionListQuery emptyRawRevisionListQuery { rawSearch = Just "bad\nquery" })

        parseDiffContextParam Nothing `shouldBe` Right defaultContextLines
        parseDiffContextParam (Just "0") `shouldBe` Right 0
        parseDiffContextParam (Just "3") `shouldBe` Right 3
        parseDiffContextParam (Just "50") `shouldBe` Right 50
        assertFieldError "context" (parseDiffContextParam (Just "-1"))
        assertFieldError "context" (parseDiffContextParam (Just "51"))
        assertFieldError "context" (parseDiffContextParam (Just "abc"))

    it "persists notes, snapshot labels, line counts, supports filtering/search/metadata updates, and preserves context=3 fast path" $
        withTempDbPath "m68-rev-phase1.sqlite3" $ \ dbPath -> do
            let cfg :: StorageConfig
                cfg = defaultStorageConfig dbPath
            (alice, bob, docId, r2, r3) <- mustRight =<< withStorage cfg (\ storage -> do
                alice <- seedUser storage "user-m68-a" "m68_alice"
                bob   <- seedUser storage "user-m68-b" "m68_bob"
                docId <- mustRight (mkDocumentId "doc-m68-1")
                t1    <- mustRight (mkDocumentTitle "序章")
                t2    <- mustRight (mkDocumentTitle "第一章")
                note1 <- mustRight (mkRevisionNote "初期プロット作成")
                lbl1  <- mustRight (mkSnapshotLabel "v0.1 プロット")
                note2 <- mustRight (mkRevisionNote "中盤の描写を加筆")
                lbl2  <- mustRight (mkSnapshotLabel "初稿完了")
                let body1 :: Text
                    body1 = Txt.unlines (map (\ i -> "line-" <> Txt.pack (show i)) [1 :: Int .. 20])
                    body2 :: Text
                    body2 = Txt.unlines (map (\ i -> if i == 10 then "line-10-edited" else "line-" <> Txt.pack (show i)) [1 :: Int .. 20] <> ["line-21"])
                    body3 :: Text
                    body3 = Txt.unlines (map (\ i -> if i == 10 then "line-10-final" else "line-" <> Txt.pack (show i)) [1 :: Int .. 19])
                _ <- mustRight =<< createDocumentAt storage alice docId (utcAt 2026 12 14 1 0 0) CreateDocumentRequest
                    { title         = t1
                    , body          = DocumentBody body1
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , isPinned      = False
                    , revisionNote  = Just note1
                    , snapshotLabel = Just lbl1
                    }
                _ <- mustRight =<< updateDocumentAt storage alice docId (utcAt 2026 12 14 2 0 0) UpdateDocumentRequest
                    { title         = t2
                    , body          = DocumentBody body2
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , isPinned      = Nothing
                    , baseRevision  = Just initialRevisionNumber
                    , baseUpdatedAt = Nothing
                    , revisionNote  = Just note2
                    , snapshotLabel = Just lbl2
                    }
                rev2 <- mustRight (mkRevisionNumber 2)
                _ <- mustRight =<< updateDocumentAt storage alice docId (utcAt 2026 12 14 3 0 0) UpdateDocumentRequest
                    { title         = t2
                    , body          = DocumentBody body3
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , isPinned      = Nothing
                    , baseRevision  = Just rev2
                    , baseUpdatedAt = Nothing
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
                rev3 <- mustRight (mkRevisionNumber 3)
                pure (Right (alice, bob, docId, rev2, rev3))
                )

            -- Verify line counts, notes, snapshot labels
            allRevs <- mustRight =<< withStorage cfg (\ h -> listDocumentRevisions h alice docId defaultListLimitValue defaultListOffsetValue)
            map (\ s -> (revisionNumberValue s.revision, nonNegativeIntValue s.addedLines, nonNegativeIntValue s.removedLines, fmap toText s.note, fmap toText s.snapshotLabel)) allRevs.revisions
                `shouldBe`
                    [ (3, 1, 3, Nothing, Nothing)
                    , (2, 2, 1, Just "中盤の描写を加筆", Just "初稿完了")
                    , (1, 20, 0, Just "初期プロット作成", Just "v0.1 プロット")
                    ]

            -- named_only filter returns only r2 and r1
            namedRevs <- mustRight =<< withStorage cfg (\ h ->
                listDocumentRevisionsFiltered h alice docId (RevisionListFilter True Nothing) defaultListLimitValue defaultListOffsetValue)
            nonNegativeIntValue namedRevs.total `shouldBe` 2
            map (revisionNumberValue . (.revision)) namedRevs.revisions `shouldBe` [2, 1]

            -- Keyword search across note, snapshot_label, title, and rN (with -exclude)
            qNote <- mustRight (mkSearchQuery "描写")
            byNote <- mustRight =<< withStorage cfg (\ h ->
                listDocumentRevisionsFiltered h alice docId (RevisionListFilter False qNote) defaultListLimitValue defaultListOffsetValue)
            map (revisionNumberValue . (.revision)) byNote.revisions `shouldBe` [2]

            qExclude <- mustRight (mkSearchQuery "第一章 -初稿")
            byExclude <- mustRight =<< withStorage cfg (\ h ->
                listDocumentRevisionsFiltered h alice docId (RevisionListFilter False qExclude) defaultListLimitValue defaultListOffsetValue)
            map (revisionNumberValue . (.revision)) byExclude.revisions `shouldBe` [3]

            qRevNum <- mustRight (mkSearchQuery "r1")
            byRevNum <- mustRight =<< withStorage cfg (\ h ->
                listDocumentRevisionsFiltered h alice docId (RevisionListFilter False qRevNum) defaultListLimitValue defaultListOffsetValue)
            map (revisionNumberValue . (.revision)) byRevNum.revisions `shouldBe` [1]

            -- Update revision metadata on r3 and verify owner isolation & missing revision
            newNote3 <- mustRight (mkRevisionNote "推敲済み")
            newLbl3  <- mustRight (mkSnapshotLabel "提出版")
            upd3 <- mustRight =<< withStorage cfg (\ h ->
                updateRevisionMetadata h alice docId r3 UpdateRevisionMetadataRequest
                    { note          = Just newNote3
                    , snapshotLabel = Just newLbl3
                    })
            fmap toText upd3.note `shouldBe` Just "推敲済み"
            fmap toText upd3.snapshotLabel `shouldBe` Just "提出版"

            -- Clear metadata on r3
            cleared3 <- mustRight =<< withStorage cfg (\ h ->
                updateRevisionMetadata h alice docId r3 UpdateRevisionMetadataRequest
                    { note          = Nothing
                    , snapshotLabel = Nothing
                    })
            cleared3.note `shouldBe` Nothing
            cleared3.snapshotLabel `shouldBe` Nothing

            -- Cross-owner returns DocumentNotFound; missing revision returns RevisionNotFound
            eBobMeta <- withStorage cfg (\ h ->
                updateRevisionMetadata h bob docId r3 UpdateRevisionMetadataRequest { note = Nothing, snapshotLabel = Nothing })
            eBobMeta `shouldBe` Left (DocumentNotFound docId)
            r99 <- mustRight (mkRevisionNumber 99)
            eMissingRev <- withStorage cfg (\ h ->
                updateRevisionMetadata h alice docId r99 UpdateRevisionMetadataRequest { note = Nothing, snapshotLabel = Nothing })
            eMissingRev `shouldBe` Left (RevisionNotFound docId r99)

            -- Custom context lines on single revision detail (r1 on-demand initial diff & r2) vs default context=3
            let expectedBody1 :: DocumentBody
                expectedBody1 = DocumentBody (Txt.unlines (map (\ i -> "line-" <> Txt.pack (show i)) [1 :: Int .. 20]))
                expectedR1Diff :: UnifiedDiff
                expectedR1Diff = generateUnifiedDiff "" (toText expectedBody1)
            detR1Ctx0  <- mustRight =<< withStorage cfg (\ h -> getDocumentRevisionWithContext h alice docId initialRevisionNumber 0)
            detR1Ctx3  <- mustRight =<< withStorage cfg (\ h -> getDocumentRevisionWithContext h alice docId initialRevisionNumber defaultContextLines)
            detR1Ctx10 <- mustRight =<< withStorage cfg (\ h -> getDocumentRevisionWithContext h alice docId initialRevisionNumber 10)
            detR1Ctx0.diff `shouldBe` expectedR1Diff
            detR1Ctx3.diff `shouldBe` expectedR1Diff
            detR1Ctx10.diff `shouldBe` expectedR1Diff
            detR1Ctx0.body `shouldBe` expectedBody1

            detCtx0  <- mustRight =<< withStorage cfg (\ h -> getDocumentRevisionWithContext h alice docId r2 0)
            detCtx3  <- mustRight =<< withStorage cfg (\ h -> getDocumentRevisionWithContext h alice docId r2 defaultContextLines)
            detCtx10 <- mustRight =<< withStorage cfg (\ h -> getDocumentRevisionWithContext h alice docId r2 10)
            detCtx0.body `shouldBe` detCtx3.body
            detCtx10.body `shouldBe` detCtx3.body
            Txt.length (toText detCtx0.diff) `shouldSatisfy` (< Txt.length (toText detCtx3.diff))
            Txt.length (toText detCtx10.diff) `shouldSatisfy` (> Txt.length (toText detCtx3.diff))

            -- Fast-path proof: tampering r2's stored content_hash does NOT break context=3 on r3 (never reconstructs r2),
            -- whereas custom context=0 on r3 DOES rewind to r2 and detects the tampered hash!
            dbStr <- OS.decodeFS dbPath
            SQLite.withConnection dbStr $ \ conn ->
                SQLite.execute conn
                    "UPDATE document_revisions SET content_hash = ? WHERE document_id = ? AND revision = 2"
                    (Txt.replicate 64 "0", toText docId)
            detFast <- mustRight =<< withStorage cfg (\ h -> getDocumentRevisionWithContext h alice docId r3 defaultContextLines)
            detFast.revision `shouldBe` r3
            eCustomRewind <- withStorage cfg (\ h -> getDocumentRevisionWithContext h alice docId r3 0)
            eCustomRewind `shouldSatisfy` isCorruptedData

    it "serves M68 Phase 1 REST APIs (filtered revisions, ?context=, PUT metadata with CSRF/trash/owner checks)" $
        withTestApp $ \ app -> do
            alice <- WaiTest.runSession (registerTestUser "m68_api_alice") app
            bob   <- WaiTest.runSession (registerTestUser "m68_api_bob") app
            WaiTest.runSession
                ( do
                    let authHdrs s = [("Cookie", s.cookie)]
                        csrfHdrs s = [("Cookie", s.cookie), (csrfHeaderName, s.csrf)]

                    -- Create doc with revision_note & snapshot_label on r1
                    let body1 :: Text
                        body1 = Txt.unlines (map (\ i -> "alpha-" <> Txt.pack (show i)) [1 :: Int .. 15])
                        body2 :: Text
                        body2 = Txt.unlines (map (\ i -> if i == 8 then "alpha-8-mod" else "alpha-" <> Txt.pack (show i)) [1 :: Int .. 15])
                    resCreate <- sendJsonRequest Http.methodPost "/api/documents" (csrfHdrs alice)
                        (Just (Aeson.encode (Aeson.object
                            [ "title"          Aeson..= ("API 履歴テスト" :: Text)
                            , "body"           Aeson..= body1
                            , "format"         Aeson..= ("markdown" :: Text)
                            , "revision_note"  Aeson..= ("初版メモ" :: Text)
                            , "snapshot_label" Aeson..= ("v1.0" :: Text)
                            ])))
                    WaiTest.assertStatus 201 resCreate
                    doc1 <- liftDecode resCreate :: WaiTest.Session Document
                    let docPath = "/api/documents/" <> TxtEnc.encodeUtf8 (toText doc1.id)

                    -- Update doc with revision_note (no snapshot_label) -> r2
                    resUpd <- sendJsonRequest Http.methodPut docPath (csrfHdrs alice)
                        (Just (Aeson.encode (Aeson.object
                            [ "title"         Aeson..= ("API 履歴テスト v2" :: Text)
                            , "body"          Aeson..= body2
                            , "format"        Aeson..= ("markdown" :: Text)
                            , "tags"          Aeson..= ([] :: [Text])
                            , "base_revision" Aeson..= (1 :: Int)
                            , "revision_note" Aeson..= ("8行目を修正" :: Text)
                            ])))
                    WaiTest.assertStatus 200 resUpd

                    -- GET /revisions?named_only=true -> only r1
                    resNamed <- sendJsonRequest Http.methodGet (docPath <> "/revisions?named_only=true") (authHdrs alice) Nothing
                    WaiTest.assertStatus 200 resNamed
                    namedList <- liftDecode resNamed :: WaiTest.Session RevisionListResponse
                    liftEq (map (revisionNumberValue . (.revision)) namedList.revisions) [1]

                    -- GET /revisions?q=v2 -> only r2
                    resSearch <- sendJsonRequest Http.methodGet (docPath <> "/revisions?q=v2") (authHdrs alice) Nothing
                    WaiTest.assertStatus 200 resSearch
                    searchList <- liftDecode resSearch :: WaiTest.Session RevisionListResponse
                    liftEq (map (revisionNumberValue . (.revision)) searchList.revisions) [2]

                    -- GET /revisions/1?context=0..10 (r1 on-demand initial diff matches default) and /revisions/2?context=0 vs default vs context=10 vs invalid context=99
                    resR1Ctx0 <- sendJsonRequest Http.methodGet (docPath <> "/revisions/1?context=0") (authHdrs alice) Nothing
                    WaiTest.assertStatus 200 resR1Ctx0
                    detR1 <- liftDecode resR1Ctx0 :: WaiTest.Session RevisionDetail
                    liftEq detR1.diff (generateUnifiedDiff "" body1)
                    liftEq detR1.body (DocumentBody body1)

                    resCtx0 <- sendJsonRequest Http.methodGet (docPath <> "/revisions/2?context=0") (authHdrs alice) Nothing
                    WaiTest.assertStatus 200 resCtx0
                    det0 <- liftDecode resCtx0 :: WaiTest.Session RevisionDetail

                    resCtxDef <- sendJsonRequest Http.methodGet (docPath <> "/revisions/2") (authHdrs alice) Nothing
                    WaiTest.assertStatus 200 resCtxDef
                    detDef <- liftDecode resCtxDef :: WaiTest.Session RevisionDetail

                    resCtx10 <- sendJsonRequest Http.methodGet (docPath <> "/revisions/2?context=10") (authHdrs alice) Nothing
                    WaiTest.assertStatus 200 resCtx10
                    det10 <- liftDecode resCtx10 :: WaiTest.Session RevisionDetail

                    liftSatisfy (Txt.length (toText det0.diff)) (< Txt.length (toText detDef.diff))
                    liftSatisfy (Txt.length (toText det10.diff)) (> Txt.length (toText detDef.diff))

                    resBadCtx <- sendJsonRequest Http.methodGet (docPath <> "/revisions/2?context=99") (authHdrs alice) Nothing
                    WaiTest.assertStatus 400 resBadCtx

                    -- PUT /revisions/2/metadata: missing CSRF -> 403
                    let metaPayload = Aeson.encode (Aeson.object
                            [ "note"           Aeson..= ("更新メモ" :: Text)
                            , "snapshot_label" Aeson..= ("確定版" :: Text)
                            ])
                    resNoCsrf <- sendJsonRequest Http.methodPut (docPath <> "/revisions/2/metadata") (authHdrs alice) (Just metaPayload)
                    WaiTest.assertStatus 403 resNoCsrf

                    -- PUT /revisions/2/metadata: cross-owner -> 404
                    resBob <- sendJsonRequest Http.methodPut (docPath <> "/revisions/2/metadata") (csrfHdrs bob) (Just metaPayload)
                    WaiTest.assertStatus 404 resBob

                    -- PUT /revisions/2/metadata: valid -> 200
                    resMetaOk <- sendJsonRequest Http.methodPut (docPath <> "/revisions/2/metadata") (csrfHdrs alice) (Just metaPayload)
                    WaiTest.assertStatus 200 resMetaOk
                    sum2 <- liftDecode resMetaOk :: WaiTest.Session RevisionSummary
                    liftEq (fmap toText sum2.note) (Just "更新メモ")
                    liftEq (fmap toText sum2.snapshotLabel) (Just "確定版")

                    -- PUT /revisions/2/metadata: invalid control char -> 400
                    resBadMeta <- sendJsonRequest Http.methodPut (docPath <> "/revisions/2/metadata") (csrfHdrs alice)
                        (Just (Aeson.encode (Aeson.object [ "note" Aeson..= ("line1\nline2" :: Text) ])))
                    WaiTest.assertStatus 400 resBadMeta

                    -- Soft-delete doc -> PUT metadata returns 409 Conflict
                    resDel <- sendJsonRequest Http.methodDelete docPath (csrfHdrs alice) Nothing
                    WaiTest.assertStatus 200 resDel
                    resTrashMeta <- sendJsonRequest Http.methodPut (docPath <> "/revisions/2/metadata") (csrfHdrs alice) (Just metaPayload)
                    WaiTest.assertStatus 409 resTrashMeta
                )
                app

m80RevisionCursorPaginationSpec :: Spec
m80RevisionCursorPaginationSpec = describe "M80 Phase 2 (RF-API-06): Revision list keyset cursor pagination" $ do
    it "paginates revisions via cursor with named_only/q filters, stays stable across appends, and rejects foreign/wrong-kind cursors" $
        withInMemory $ \ storage -> do
            alice <- seedUser storage "m80-rev-a" "m80_rev_alice"
            bob   <- seedUser storage "m80-rev-b" "m80_rev_bob"
            doc1  <- mustRight (mkDocumentId "doc-m80-rev-1")
            doc2  <- mustRight (mkDocumentId "doc-m80-rev-2")
            t1    <- mustRight (mkDocumentTitle "改訂テスト")
            lbl1  <- mustRight (mkSnapshotLabel "snap-1")
            lbl3  <- mustRight (mkSnapshotLabel "snap-3")
            lbl5  <- mustRight (mkSnapshotLabel "snap-5")
            lbl7  <- mustRight (mkSnapshotLabel "snap-7")
            note2 <- mustRight (mkRevisionNote "milestone alpha")
            note5 <- mustRight (mkRevisionNote "milestone beta")
            note7 <- mustRight (mkRevisionNote "milestone gamma")

            _ <- mustRight =<< createDocumentAt storage alice doc1 (utcAt 2026 12 20 10 0 1) CreateDocumentRequest
                { title         = t1
                , body          = DocumentBody "v1\n"
                , format        = FormatMarkdown
                , folder        = Nothing
                , tags          = emptyTagSet
                , isPinned      = False
                , revisionNote  = Nothing
                , snapshotLabel = Just lbl1
                }
            _ <- mustRight =<< createDocumentAt storage alice doc2 (utcAt 2026 12 20 10 0 1) CreateDocumentRequest
                { title         = t1
                , body          = DocumentBody "other\n"
                , format        = FormatMarkdown
                , folder        = Nothing
                , tags          = emptyTagSet
                , isPinned      = False
                , revisionNote  = Nothing
                , snapshotLabel = Nothing
                }

            let updates :: [(Int, Maybe Text, Maybe Text)]
                updates =
                    [ (2, Just (toText note2), Nothing)
                    , (3, Nothing,             Just (toText lbl3))
                    , (4, Nothing,             Nothing)
                    , (5, Just (toText note5), Just (toText lbl5))
                    , (6, Nothing,             Nothing)
                    , (7, Just (toText note7), Just (toText lbl7))
                    ]
            forM_ updates $ \ (revIdx, mRawNote, mRawLbl) -> do
                mNote <- traverse (mustRight . mkRevisionNote) mRawNote
                mLbl  <- traverse (mustRight . mkSnapshotLabel) mRawLbl
                _ <- mustRight =<< updateDocumentAt storage alice doc1 (utcAt 2026 12 20 10 0 revIdx) UpdateDocumentRequest
                    { title         = t1
                    , body          = DocumentBody ("v" <> Txt.pack (show revIdx) <> "\n")
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , isPinned      = Nothing
                    , baseRevision  = Nothing
                    , baseUpdatedAt = Nothing
                    , revisionNote  = mNote
                    , snapshotLabel = mLbl
                    }
                pure ()

            lim2 <- mustRight (mkListLimit 2)
            lim1 <- mustRight (mkListLimit 1)

            -- 1. Unfiltered walk yields [7..1]
            allWalked <- walkRevisionPages storage alice doc1 defaultRevisionListFilter lim2 7
            allWalked `shouldBe` [7, 6, 5, 4, 3, 2, 1]

            -- 2. named_only=true walk yields [7, 5, 3, 1]
            let namedFlt :: RevisionListFilter
                namedFlt = RevisionListFilter { namedOnly = True, search = Nothing }
            namedWalked <- walkRevisionPages storage alice doc1 namedFlt lim2 4
            namedWalked `shouldBe` [7, 5, 3, 1]

            -- 3. q="milestone" walk with limit=1 yields [7, 5, 2]
            mQ <- mustRight (mkSearchQuery "milestone")
            let qFlt :: RevisionListFilter
                qFlt = RevisionListFilter { namedOnly = False, search = mQ }
            qWalked <- walkRevisionPages storage alice doc1 qFlt lim1 3
            qWalked `shouldBe` [7, 5, 2]

            -- 4. Mid-pagination stability when r8 is appended between page 1 and page 2
            p1 <- mustRight =<< listDocumentRevisionsFilteredWithCursor storage alice doc1 defaultRevisionListFilter lim2 defaultListOffsetValue Nothing
            map (revisionNumberValue . (.revision)) p1.revisions `shouldBe` [7, 6]
            cur1 <- case p1.nextCursor of
                Just c  -> pure c
                Nothing -> fail "Expected nextCursor on revision page 1"

            _ <- mustRight =<< updateDocumentAt storage alice doc1 (utcAt 2026 12 20 10 1 0) UpdateDocumentRequest
                { title         = t1
                , body          = DocumentBody "v8\n"
                , format        = FormatMarkdown
                , folder        = Nothing
                , tags          = emptyTagSet
                , isPinned      = Nothing
                , baseRevision  = Nothing
                , baseUpdatedAt = Nothing
                , revisionNote  = Nothing
                , snapshotLabel = Nothing
                }
            p2 <- mustRight =<< listDocumentRevisionsFilteredWithCursor storage alice doc1 defaultRevisionListFilter lim2 defaultListOffsetValue (Just cur1)
            map (revisionNumberValue . (.revision)) p2.revisions `shouldBe` [5, 4]
            nonNegativeIntValue p2.total `shouldBe` 8

            -- 5. Cross-document cursor, document-kind cursor, and owner isolation
            eWrongDoc <- listDocumentRevisionsFilteredWithCursor storage alice doc2 defaultRevisionListFilter lim2 defaultListOffsetValue (Just cur1)
            eWrongDoc `shouldSatisfy` isInvalidRevCursorStorage

            docCur <- mustRight $ encodeDocumentCursor SortUpdatedDesc DocumentCursorKey
                { isPinned   = 0
                , updatedAt  = 1
                , createdAt  = 1
                , titleLower = ""
                , deletedAt  = Nothing
                , docId      = doc1
                }
            eWrongKind <- listDocumentRevisionsFilteredWithCursor storage alice doc1 defaultRevisionListFilter lim2 defaultListOffsetValue (Just docCur)
            eWrongKind `shouldSatisfy` isInvalidRevCursorStorage

            eBob <- listDocumentRevisionsFilteredWithCursor storage bob doc1 defaultRevisionListFilter lim2 defaultListOffsetValue (Just cur1)
            eBob `shouldBe` Left (DocumentNotFound doc1)

    it "serves GET /api/documents/{id}/revisions?cursor=... over HTTP and rejects invalid/conflicting cursors with 400 field=cursor" $
        withTestApp $ \ app -> do
            alice <- WaiTest.runSession (registerTestUser "m80_rev_http") app
            let readHdrs :: Http.RequestHeaders
                readHdrs = [(Http.hCookie, alice.cookie)]
                writeHdrs :: Http.RequestHeaders
                writeHdrs = [(Http.hCookie, alice.cookie), (csrfHeaderName, alice.csrf)]
            WaiTest.runSession
                ( do
                    resD1 <- sendJsonRequest Http.methodPost "/api/documents" writeHdrs
                        (Just "{\"title\":\"RevDoc1\",\"body\":\"r1\\n\",\"snapshot_label\":\"s1\"}")
                    WaiTest.assertStatus 201 resD1
                    d1 <- liftDecode resD1 :: WaiTest.Session Document

                    resD2 <- sendJsonRequest Http.methodPost "/api/documents" writeHdrs
                        (Just "{\"title\":\"RevDoc2\",\"body\":\"other\\n\"}")
                    WaiTest.assertStatus 201 resD2
                    d2 <- liftDecode resD2 :: WaiTest.Session Document

                    let d1Path :: ByteString
                        d1Path = "/api/documents/" <> TxtEnc.encodeUtf8 (toText d1.id)
                        d1RevsPath :: ByteString
                        d1RevsPath = d1Path <> "/revisions"
                        d2RevsPath :: ByteString
                        d2RevsPath = "/api/documents/" <> TxtEnc.encodeUtf8 (toText d2.id) <> "/revisions"

                    forM_ [2 :: Int .. 5] $ \ n -> do
                        let payload :: LazyBS.ByteString
                            payload = Aeson.encode $ Aeson.object
                                [ "title"          Aeson..= ("RevDoc1" :: Text)
                                , "body"           Aeson..= ("r" <> Txt.pack (show n) <> "\n")
                                , "format"         Aeson..= ("markdown" :: Text)
                                , "tags"           Aeson..= ([] :: [Text])
                                , "snapshot_label" Aeson..= (if odd n then Just ("s" <> Txt.pack (show n)) else Nothing :: Maybe Text)
                                ]
                        resU <- sendJsonRequest Http.methodPut d1Path writeHdrs (Just payload)
                        WaiTest.assertStatus 200 resU

                    -- Walk pages via next_cursor with limit=2: [5,4] -> [3,2] -> [1]
                    resP1 <- sendJsonRequest Http.methodGet (d1RevsPath <> "?limit=2") readHdrs Nothing
                    WaiTest.assertStatus 200 resP1
                    p1 <- liftDecode resP1 :: WaiTest.Session RevisionListResponse
                    liftEq (nonNegativeIntValue p1.total) 5
                    liftEq (map (revisionNumberValue . (.revision)) p1.revisions) [5, 4]
                    cur1 <- case p1.nextCursor of
                        Just c  -> pure c
                        Nothing -> liftIO (expectationFailure "Missing next_cursor on page 1") >> liftIO (fail "unreachable")

                    let cur1Bytes :: ByteString
                        cur1Bytes = TxtEnc.encodeUtf8 (listCursorValue cur1)
                    resP2 <- sendJsonRequest Http.methodGet (d1RevsPath <> "?limit=2&cursor=" <> cur1Bytes) readHdrs Nothing
                    WaiTest.assertStatus 200 resP2
                    p2 <- liftDecode resP2 :: WaiTest.Session RevisionListResponse
                    liftEq (nonNegativeIntValue p2.total) 5
                    liftEq (map (revisionNumberValue . (.revision)) p2.revisions) [3, 2]
                    cur2 <- case p2.nextCursor of
                        Just c  -> pure c
                        Nothing -> liftIO (expectationFailure "Missing next_cursor on page 2") >> liftIO (fail "unreachable")

                    resP3 <- sendJsonRequest Http.methodGet (d1RevsPath <> "?limit=2&cursor=" <> TxtEnc.encodeUtf8 (listCursorValue cur2)) readHdrs Nothing
                    WaiTest.assertStatus 200 resP3
                    p3 <- liftDecode resP3 :: WaiTest.Session RevisionListResponse
                    liftEq (nonNegativeIntValue p3.total) 5
                    liftEq (map (revisionNumberValue . (.revision)) p3.revisions) [1]
                    liftEq p3.nextCursor Nothing

                    -- Filtered walk with named_only=true & limit=2: [5,3] -> [1]
                    resNamed1 <- sendJsonRequest Http.methodGet (d1RevsPath <> "?named_only=true&limit=2") readHdrs Nothing
                    WaiTest.assertStatus 200 resNamed1
                    named1 <- liftDecode resNamed1 :: WaiTest.Session RevisionListResponse
                    liftEq (nonNegativeIntValue named1.total) 3
                    liftEq (map (revisionNumberValue . (.revision)) named1.revisions) [5, 3]
                    namedCur <- case named1.nextCursor of
                        Just c  -> pure c
                        Nothing -> liftIO (expectationFailure "Missing next_cursor on named_only page 1") >> liftIO (fail "unreachable")

                    resNamed2 <- sendJsonRequest Http.methodGet (d1RevsPath <> "?named_only=true&limit=2&cursor=" <> TxtEnc.encodeUtf8 (listCursorValue namedCur)) readHdrs Nothing
                    WaiTest.assertStatus 200 resNamed2
                    named2 <- liftDecode resNamed2 :: WaiTest.Session RevisionListResponse
                    liftEq (nonNegativeIntValue named2.total) 3
                    liftEq (map (revisionNumberValue . (.revision)) named2.revisions) [1]
                    liftEq named2.nextCursor Nothing

                    -- Obtain a document cursor from GET /api/documents?limit=1 to verify kind mismatch rejection
                    resDocPage <- sendJsonRequest Http.methodGet "/api/documents?limit=1" readHdrs Nothing
                    WaiTest.assertStatus 200 resDocPage
                    docPage <- liftDecode resDocPage :: WaiTest.Session DocumentListResponse
                    docCur <- case docPage.nextCursor of
                        Just c  -> pure c
                        Nothing -> liftIO (expectationFailure "Missing document next_cursor") >> liftIO (fail "unreachable")

                    let badRequests :: [ByteString]
                        badRequests =
                            [ d1RevsPath <> "?cursor=" <> cur1Bytes <> "&offset=0"
                            , d1RevsPath <> "?cursor=a"
                            , d1RevsPath <> "?cursor=bm90LWpzb24"
                            , d1RevsPath <> "?cursor=" <> TxtEnc.encodeUtf8 (listCursorValue docCur)
                            , d2RevsPath <> "?cursor=" <> cur1Bytes
                            ]
                    forM_ badRequests $ \ badUrl -> do
                        resBad <- sendJsonRequest Http.methodGet badUrl readHdrs Nothing
                        WaiTest.assertStatus 400 resBad
                        badErr <- liftDecode resBad :: WaiTest.Session ApiError
                        liftEq badErr.code ErrValidation
                        liftEq badErr.field (Just "cursor")
                )
                app

walkRevisionPages ::
       StorageHandle
    -> UserId
    -> DocumentId
    -> RevisionListFilter
    -> ListLimit
    -> Int
    -> IO [Int]
walkRevisionPages storage ownerId docId flt lim expectedTotal = go Nothing []
  where
    go :: Maybe ListCursor -> [[Int]] -> IO [Int]
    go mCur accRev = do
        res <- mustRight =<< listDocumentRevisionsFilteredWithCursor storage ownerId docId flt lim defaultListOffsetValue mCur
        nonNegativeIntValue res.total `shouldBe` expectedTotal
        let pageRevs :: [Int]
            pageRevs = map (revisionNumberValue . (.revision)) res.revisions

            nextAcc :: [[Int]]
            nextAcc = pageRevs : accRev
        when (isJust mCur) $
            pageRevs `shouldNotBe` []
        case res.nextCursor of
            Nothing      -> pure (concat (reverse nextAcc))
            Just nextCur -> go (Just nextCur) nextAcc

isInvalidRevCursorStorage :: Either StorageError a -> Bool
isInvalidRevCursorStorage (Left (StorageValidationError (QueryValError InvalidListCursor{}))) = True
isInvalidRevCursorStorage _                                                                    = False

seedUser :: StorageHandle -> Text -> Text -> IO UserId
seedUser storage rawUid rawUname = do
    uid <- mustRight (mkUserId rawUid)
    uname <- mustRight (mkUsername rawUname)
    pw <- mustRight (mkPassword "valid-password")
    pwHash <- mustRight (hashPasswordWithSalt fastTestPasswordHashParams "1234567890abcdef" pw)
    stored <- mustRight =<< createUserAt storage uid (utcAt 2026 11 20 0 0 0) uname Nothing pwHash
    pure stored.profile.id

registerTestUser :: Text -> WaiTest.Session SessionHeaders
registerTestUser uname = do
    let payload :: LazyBS.ByteString
        payload = Aeson.encode $ Aeson.object
            [ "username" Aeson..= uname
            , "password" Aeson..= ("valid-test-password" :: Text)
            ]
    res <- sendJsonRequest Http.methodPost "/api/auth/register" [] (Just payload)
    WaiTest.assertStatus 201 res
    authRes <- liftDecode res :: WaiTest.Session AuthSessionResponse
    case lookup "Set-Cookie" (WaiTest.simpleHeaders res) of
        Nothing -> do
            liftIO (expectationFailure "Missing Set-Cookie on register")
            liftIO (fail "Unreachable after expectationFailure")
        Just rawSetCookie ->
            case BS8.split ';' rawSetCookie of
                pair : _ -> pure SessionHeaders
                    { cookie = pair
                    , csrf   = TxtEnc.encodeUtf8 (toText authRes.csrfToken)
                    }
                [] -> do
                    liftIO (expectationFailure "Malformed Set-Cookie header")
                    liftIO (fail "Unreachable after expectationFailure")

m93RevisionPruningSpec :: Spec
m93RevisionPruningSpec = describe "M93 Phase 1: pruning past revisions (storage, quota, reconstruction, and HTTP API)" $ do
    it "prunes revisions contiguously (dry-run, keep_latest, before_revision), clears latest checkpoint, keeps remaining diffs/compare/restore/custom-context working, unlocks revision quota, and preserves exact storage_bytes" $
        withTempDbPath "m93-prune-storage.sqlite3" $ \ dbPath -> do
            let tightQuotas :: UserStorageQuotas
                tightQuotas = defaultUserStorageQuotas { maxRevisionsPerDocument = 21 }
                cfg :: StorageConfig
                cfg = (defaultStorageConfig dbPath) { quotas = tightQuotas }
            _ <- mustRight =<< withStorage cfg (\ storage -> do
                ownerId <- seedUser storage "u-m93-prune" "m93_prune_user"
                docId <- mustRight (mkDocumentId "doc-m93-big")
                let t0 :: UTCTime
                    t0 = utcAt 2026 12 1 10 0 0
                tInit <- mustRight (mkDocumentTitle "Rev 1")
                lbl2 <- mustRight (mkSnapshotLabel "draft-2")
                lbl18 <- mustRight (mkSnapshotLabel "draft-18")
                _ <- mustRight =<< createDocumentAt storage ownerId docId t0 CreateDocumentRequest
                    { title         = tInit
                    , body          = DocumentBody ("line 1\n" <> Txt.replicate 400 "a" <> "\n")
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , isPinned      = False
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
                -- Create r2..r21 (r20 hits the checkpoint interval and stores snapshot_body; r21 reaches tight quota=21)
                forM_ ([2 .. 21] :: [Int]) $ \ n -> do
                    ttl <- mustRight (mkDocumentTitle ("Rev " <> Txt.pack (show n)))
                    let mLbl = case n of
                            2  -> Just lbl2
                            18 -> Just lbl18
                            _  -> Nothing
                    _ <- mustRight =<< updateDocumentAt storage ownerId docId (utcAt 2026 12 1 10 n 0) UpdateDocumentRequest
                        { title         = ttl
                        , body          = DocumentBody ("rev " <> Txt.pack (show n) <> "\n" <> Txt.replicate 400 (Txt.pack (show (n `mod` 10))) <> "\n")
                        , format        = FormatMarkdown
                        , folder        = Nothing
                        , tags          = emptyTagSet
                        , isPinned      = Nothing
                        , baseRevision  = Nothing
                        , baseUpdatedAt = Nothing
                        , revisionNote  = Nothing
                        , snapshotLabel = mLbl
                        }
                    pure ()
                -- Saving r22 fails with QuotaRevisionsPerDocument while all 21 revisions are present
                ttl22 <- mustRight (mkDocumentTitle "Rev 22")
                eQuotaHit <- updateDocumentAt storage ownerId docId (utcAt 2026 12 1 11 0 0) UpdateDocumentRequest
                    { title = ttl22, body = DocumentBody "rev 22\n", format = FormatMarkdown, folder = Nothing, tags = emptyTagSet, isPinned = Nothing, baseRevision = Nothing, baseUpdatedAt = Nothing, revisionNote = Nothing, snapshotLabel = Nothing }
                eQuotaHit `shouldBe` Left (UserQuotaExceeded (QuotaRevisionsPerDocument 21))

                usageBefore <- mustRight =<< getUserStorageUsage storage ownerId
                keep5 <- mustRight (mkPruneKeepLatest 5)

                -- 1. Dry-run keep_latest=5 (r1..r16 deleted, r17..r21 kept; r2 is a named snapshot, r18 is kept)
                dry5 <- mustRight =<< pruneDocumentRevisions storage ownerId docId PruneRevisionsRequest
                    { target = PruneKeepLatest keep5, baseRevision = Nothing, dryRun = True }
                dry5.dryRun `shouldBe` True
                nonNegativeIntValue dry5.deletedCount `shouldBe` 16
                positiveIntValue dry5.remainingCount `shouldBe` 5
                nonNegativeIntValue dry5.deletedNamedSnapshotCount `shouldBe` 1
                revisionNumberValue dry5.oldestRemainingRevision `shouldBe` 17
                revisionNumberValue dry5.currentRevision `shouldBe` 21
                nonNegativeInt64Value dry5.freedBytes `shouldSatisfy` (> 0)
                usageAfterDry <- mustRight =<< getUserStorageUsage storage ownerId
                usageAfterDry `shouldBe` usageBefore

                -- 2. Apply keep_latest=5
                res5 <- mustRight =<< pruneDocumentRevisions storage ownerId docId PruneRevisionsRequest
                    { target = PruneKeepLatest keep5, baseRevision = Nothing, dryRun = False }
                res5.dryRun `shouldBe` False
                nonNegativeIntValue res5.deletedCount `shouldBe` 16
                positiveIntValue res5.remainingCount `shouldBe` 5
                nonNegativeInt64Value res5.freedBytes `shouldBe` nonNegativeInt64Value dry5.freedBytes
                revisionNumberValue res5.oldestRemainingRevision `shouldBe` 17

                -- Verify storage_bytes & user_storage_usage have 0 drift
                usageAfter5 <- mustRight =<< getUserStorageUsage storage ownerId
                totalStorageBytes usageAfter5 `shouldBe` totalStorageBytes usageBefore - nonNegativeInt64Value res5.freedBytes
                recalc5 <- mustRight =<< recalculateStorageUsage storage
                recalc5.driftedUserCount `shouldBe` 0
                recalc5.driftedDocumentCount `shouldBe` 0

                -- 3. Verify deleted revision r16 returns RevisionNotFound, while r17..r21 reconstruct/compare/context cleanly
                r16 <- mustRight (mkRevisionNumber 16)
                r17 <- mustRight (mkRevisionNumber 17)
                r18 <- mustRight (mkRevisionNumber 18)
                r21 <- mustRight (mkRevisionNumber 21)
                eMissing16 <- getDocumentRevision storage ownerId docId r16
                eMissing16 `shouldBe` Left (RevisionNotFound docId r16)

                d17 <- mustRight =<< getDocumentRevision storage ownerId docId r17
                d17.summary.parentRevisionId `shouldBe` Nothing
                toText d17.body `shouldSatisfy` Txt.isPrefixOf "rev 17\n"
                d17.diff `shouldBe` generateUnifiedDiff "" (toText d17.body)
                -- Custom context on pruned base revision r17 works without needing deleted r16
                d17Ctx <- mustRight =<< getDocumentRevisionWithContext storage ownerId docId r17 10
                d17Ctx.body `shouldBe` d17.body

                cmp <- mustRight =<< compareDocumentRevisions storage ownerId docId r17 r21
                revisionNumberValue cmp.fromRevision.revision `shouldBe` 17
                revisionNumberValue cmp.toRevision.revision `shouldBe` 21

                -- 4. Revision quota is now unlocked because actual stored count (5) < 21; next save produces monotonic r22
                doc22 <- mustRight =<< updateDocumentAt storage ownerId docId (utcAt 2026 12 1 11 1 0) UpdateDocumentRequest
                    { title = ttl22, body = DocumentBody "rev 22\n", format = FormatMarkdown, folder = Nothing, tags = emptyTagSet, isPinned = Nothing, baseRevision = Just r21, baseUpdatedAt = Nothing, revisionNote = Nothing, snapshotLabel = Nothing }
                revisionNumberValue doc22.revision `shouldBe` 22

                -- 5. Rollback to remaining revision r18 works and produces r23
                doc23 <- mustRight =<< restoreDocumentRevisionAt storage ownerId docId r18 (utcAt 2026 12 1 11 2 0) defaultRestoreRevisionRequest
                revisionNumberValue doc23.revision `shouldBe` 23
                toText doc23.body `shouldSatisfy` Txt.isPrefixOf "rev 18\n"

                -- 6. before_revision=20 deletes r17..r19 (including named snapshot r18); repeating is idempotent no-op
                r20 <- mustRight (mkRevisionNumber 20)
                resBefore <- mustRight =<< pruneDocumentRevisions storage ownerId docId PruneRevisionsRequest
                    { target = PruneBeforeRevision r20, baseRevision = Nothing, dryRun = False }
                nonNegativeIntValue resBefore.deletedCount `shouldBe` 3
                nonNegativeIntValue resBefore.deletedNamedSnapshotCount `shouldBe` 1
                revisionNumberValue resBefore.oldestRemainingRevision `shouldBe` 20

                resIdem <- mustRight =<< pruneDocumentRevisions storage ownerId docId PruneRevisionsRequest
                    { target = PruneBeforeRevision r18, baseRevision = Nothing, dryRun = False }
                nonNegativeIntValue resIdem.deletedCount `shouldBe` 0
                nonNegativeInt64Value resIdem.freedBytes `shouldBe` 0
                revisionNumberValue resIdem.oldestRemainingRevision `shouldBe` 20

                -- 7. before_revision > currentRev returns RevisionNotFound
                r99 <- mustRight (mkRevisionNumber 99)
                eFuture <- pruneDocumentRevisions storage ownerId docId PruneRevisionsRequest
                    { target = PruneBeforeRevision r99, baseRevision = Nothing, dryRun = False }
                eFuture `shouldBe` Left (RevisionNotFound docId r99)

                -- 8. keep_latest=1 leaves only r23 and clears r23 diff/snapshot with zero drift
                resKeep1 <- mustRight =<< pruneDocumentRevisions storage ownerId docId PruneRevisionsRequest
                    { target = PruneKeepLatest onePositiveInt, baseRevision = Nothing, dryRun = False }
                positiveIntValue resKeep1.remainingCount `shouldBe` 1
                revisionNumberValue resKeep1.oldestRemainingRevision `shouldBe` 23
                recalcEnd <- mustRight =<< recalculateStorageUsage storage
                recalcEnd.driftedUserCount `shouldBe` 0
                recalcEnd.driftedDocumentCount `shouldBe` 0

                -- 9. Single-revision (r1) document prune is a clean no-op
                docSingle <- mustRight (mkDocumentId "doc-m93-single")
                _ <- mustRight =<< createDocumentAt storage ownerId docSingle t0 CreateDocumentRequest
                    { title = tInit, body = DocumentBody "single rev body\n", format = FormatMarkdown, folder = Nothing, tags = emptyTagSet, isPinned = False, revisionNote = Nothing, snapshotLabel = Nothing }
                resSingle <- mustRight =<< pruneDocumentRevisions storage ownerId docSingle PruneRevisionsRequest
                    { target = PruneKeepLatest onePositiveInt, baseRevision = Nothing, dryRun = False }
                nonNegativeIntValue resSingle.deletedCount `shouldBe` 0
                positiveIntValue resSingle.remainingCount `shouldBe` 1
                nonNegativeInt64Value resSingle.freedBytes `shouldBe` 0
                revisionNumberValue resSingle.oldestRemainingRevision `shouldBe` 1

                -- 10. keep_latest=1 directly at checkpoint revision r20 clears non-NULL snapshot_body and accounts for it accurately
                docCp <- mustRight (mkDocumentId "doc-m93-cp20")
                _ <- mustRight =<< createDocumentAt storage ownerId docCp t0 CreateDocumentRequest
                    { title = tInit, body = DocumentBody ("cp1\n" <> Txt.replicate 600 "z" <> "\n"), format = FormatMarkdown, folder = Nothing, tags = emptyTagSet, isPinned = False, revisionNote = Nothing, snapshotLabel = Nothing }
                forM_ ([2 .. 20] :: [Int]) $ \ n -> do
                    ttl <- mustRight (mkDocumentTitle ("CP " <> Txt.pack (show n)))
                    _ <- mustRight =<< updateDocumentAt storage ownerId docCp (utcAt 2026 12 2 10 n 0) UpdateDocumentRequest
                        { title = ttl, body = DocumentBody ("cp " <> Txt.pack (show n) <> "\n" <> Txt.replicate 600 "q" <> "\n"), format = FormatMarkdown, folder = Nothing, tags = emptyTagSet, isPinned = Nothing, baseRevision = Nothing, baseUpdatedAt = Nothing, revisionNote = Nothing, snapshotLabel = Nothing }
                    pure ()
                resCp <- mustRight =<< pruneDocumentRevisions storage ownerId docCp PruneRevisionsRequest
                    { target = PruneKeepLatest onePositiveInt, baseRevision = Nothing, dryRun = False }
                nonNegativeIntValue resCp.deletedCount `shouldBe` 19
                positiveIntValue resCp.remainingCount `shouldBe` 1
                revisionNumberValue resCp.oldestRemainingRevision `shouldBe` 20
                nonNegativeInt64Value resCp.freedBytes `shouldSatisfy` (> 600)
                dCp20 <- mustRight =<< getDocumentRevision storage ownerId docCp r20
                toText dCp20.body `shouldSatisfy` Txt.isPrefixOf "cp 20\n"
                recalcCp <- mustRight =<< recalculateStorageUsage storage
                recalcCp.driftedUserCount `shouldBe` 0
                recalcCp.driftedDocumentCount `shouldBe` 0
                pure (Right ()))
            -- Verify r20's snapshot_body was physically cleared to NULL in SQLite
            dbStr <- OS.decodeFS dbPath
            SQLite.withConnection dbStr $ \ conn -> do
                snapRows <- SQLite.query conn
                    "SELECT snapshot_body FROM document_revisions WHERE document_id = ? AND revision = 20"
                    (Only ("doc-m93-cp20" :: Text))
                    :: IO [Only (Maybe Text)]
                snapRows `shouldBe` [Only Nothing]

    it "serves POST /api/documents/{id}/revisions/prune with CSRF, validation, optimistic lock, trash guard, and owner isolation" $
        withTestApp $ \ app -> do
            alice <- WaiTest.runSession (registerTestUser "m93_api_alice") app
            bob <- WaiTest.runSession (registerTestUser "m93_api_bob") app

            WaiTest.runSession
                ( do
                    let aliceRead :: Http.RequestHeaders
                        aliceRead = [(Http.hCookie, alice.cookie)]
                        aliceWrite :: Http.RequestHeaders
                        aliceWrite = [(Http.hCookie, alice.cookie), (csrfHeaderName, alice.csrf)]
                        bobWrite :: Http.RequestHeaders
                        bobWrite = [(Http.hCookie, bob.cookie), (csrfHeaderName, bob.csrf)]

                    resCreate <- sendJsonRequest Http.methodPost "/api/documents" aliceWrite $ Just $ Aeson.encode $ Aeson.object
                        [ "title" Aeson..= ("API Prune" :: Text)
                        , "body"  Aeson..= ("v1\n" <> Txt.replicate 500 "a" <> "\n")
                        , "format" Aeson..= ("markdown" :: Text)
                        , "tags"  Aeson..= ([] :: [Text])
                        ]
                    WaiTest.assertStatus 201 resCreate
                    doc1 <- liftDecode resCreate :: WaiTest.Session Document
                    let docPath :: ByteString
                        docPath = "/api/documents/" <> TxtEnc.encodeUtf8 (toText doc1.id)
                        prunePath :: ByteString
                        prunePath = docPath <> "/revisions/prune"

                    forM_ ([2 .. 4] :: [Int]) $ \ n -> do
                        resU <- sendJsonRequest Http.methodPut docPath aliceWrite $ Just $ Aeson.encode $ Aeson.object
                            [ "title"  Aeson..= ("API Prune v" <> Txt.pack (show n))
                            , "body"   Aeson..= ("v" <> Txt.pack (show n) <> "\n" <> Txt.replicate 500 "b" <> "\n")
                            , "format" Aeson..= ("markdown" :: Text)
                            , "tags"   Aeson..= ([] :: [Text])
                            ]
                        WaiTest.assertStatus 200 resU

                    -- Missing CSRF -> 403
                    resNoCsrf <- sendJsonRequest Http.methodPost prunePath aliceRead (Just "{\"keep_latest\":1}")
                    WaiTest.assertStatus 403 resNoCsrf

                    -- Validation errors -> 400 with field
                    resMissing <- sendJsonRequest Http.methodPost prunePath aliceWrite (Just "{}")
                    WaiTest.assertStatus 400 resMissing
                    resBoth <- sendJsonRequest Http.methodPost prunePath aliceWrite (Just "{\"keep_latest\":1,\"before_revision\":2}")
                    WaiTest.assertStatus 400 resBoth

                    -- Cross-user isolation -> 404
                    resBob <- sendJsonRequest Http.methodPost prunePath bobWrite (Just "{\"keep_latest\":1}")
                    WaiTest.assertStatus 404 resBob

                    -- Stale base_revision -> 409 Conflict
                    resConflict <- sendJsonRequest Http.methodPost prunePath aliceWrite (Just "{\"keep_latest\":1,\"base_revision\":2}")
                    WaiTest.assertStatus 409 resConflict

                    -- Dry-run -> 200, then actual prune -> 200
                    resDry <- sendJsonRequest Http.methodPost prunePath aliceWrite (Just "{\"keep_latest\":2,\"base_revision\":4,\"dry_run\":true}")
                    WaiTest.assertStatus 200 resDry
                    dryBody <- liftDecode resDry :: WaiTest.Session PruneRevisionsResponse
                    liftEq dryBody.dryRun True
                    liftEq (nonNegativeIntValue dryBody.deletedCount) 2
                    liftEq (positiveIntValue dryBody.remainingCount) 2

                    resApply <- sendJsonRequest Http.methodPost prunePath aliceWrite (Just "{\"keep_latest\":2,\"base_revision\":4,\"dry_run\":false}")
                    WaiTest.assertStatus 200 resApply
                    applyBody <- liftDecode resApply :: WaiTest.Session PruneRevisionsResponse
                    liftEq applyBody.dryRun False
                    liftEq (nonNegativeIntValue applyBody.deletedCount) 2
                    liftEq (revisionNumberValue applyBody.oldestRemainingRevision) 3
                    liftSatisfy (nonNegativeInt64Value applyBody.freedBytes) (> 0)

                    -- Move to trash -> prune returns 409 DocumentInTrash
                    resDel <- sendJsonRequest Http.methodDelete docPath aliceWrite Nothing
                    WaiTest.assertStatus 200 resDel
                    resTrashPrune <- sendJsonRequest Http.methodPost prunePath aliceWrite (Just "{\"keep_latest\":1}")
                    WaiTest.assertStatus 409 resTrashPrune
                )
                app

sendJsonRequest ::
       Http.Method
    -> ByteString
    -> Http.RequestHeaders
    -> Maybe LazyBS.ByteString
    -> WaiTest.Session WaiTest.SResponse
sendJsonRequest method rawPath extraHeaders mBody =
    let headers :: Http.RequestHeaders
        headers = case mBody of
            Nothing -> (Http.hAccept, "application/json") : extraHeaders
            Just _  ->
                [ (Http.hContentType, "application/json")
                , (Http.hAccept, "application/json")
                ] <> extraHeaders

        bodyBytes :: LazyBS.ByteString
        bodyBytes = fromMaybe "" mBody

        req :: Wai.Request
        req =
            (WaiTest.setPath WaiTest.defaultRequest rawPath)
                { Wai.requestMethod  = method
                , Wai.requestHeaders = headers
                }
    in  WaiTest.srequest (WaiTest.SRequest req bodyBytes)

liftDecode :: Aeson.FromJSON a => WaiTest.SResponse -> WaiTest.Session a
liftDecode res =
    case Aeson.eitherDecode (WaiTest.simpleBody res) of
        Left err  -> do
            liftIO (expectationFailure ("Failed to decode JSON body: " <> err <> " (body=" <> show (WaiTest.simpleBody res) <> ")"))
            liftIO (fail "Unreachable after expectationFailure")
        Right val -> pure val

liftEq :: (Eq a, Show a) => a -> a -> WaiTest.Session ()
liftEq actual expected = liftIO (actual `shouldBe` expected)

liftSatisfy :: Show a => a -> (a -> Bool) -> WaiTest.Session ()
liftSatisfy actual predicate = liftIO (actual `shouldSatisfy` predicate)

assertFieldError :: Show a => Text -> Either ApiError a -> IO ()
assertFieldError expectedField (Left err) = do
    err.code `shouldBe` ErrValidation
    err.field `shouldBe` Just expectedField
assertFieldError expectedField (Right val) =
    expectationFailure ("Expected validation error on field " <> Txt.unpack expectedField <> ", got Right: " <> show val)

isCorruptedData :: Either StorageError a -> Bool
isCorruptedData (Left CorruptedData{}) = True
isCorruptedData _                      = False

utcAt :: Integer -> Int -> Int -> Int -> Int -> Int -> UTCTime
utcAt y m d hh mm ss =
    UTCTime (fromGregorian y m d) (secondsToDiffTime (fromIntegral (hh * 3600 + mm * 60 + ss)))

withInMemory :: (StorageHandle -> IO ()) -> IO ()
withInMemory action = do
    eRes <- withStorage inMemoryStorageConfig (fmap Right . action)
    _ <- mustRight eRes
    pure ()

withTestApp :: (Wai.Application -> IO a) -> IO a
withTestApp action =
    withTempDbPath "rev-api.sqlite3" $ \ dbPath ->
        action $ mkServerApplication (defaultServerAppOptions (defaultStorageConfig dbPath))
            { appAuth = fastAuthCfg
            }
  where
    fastAuthCfg :: AuthSessionConfig
    fastAuthCfg = defaultAuthSessionConfig { passwordHashParams = fastTestPasswordHashParams }

withTempDbPath :: String -> (OsPath -> IO a) -> IO a
withTempDbPath relFileName action = do
    tmpRoot <- DirOS.getTemporaryDirectory
    rawUuid <- UUID4.nextRandom
    -- UUID 文字列およびテスト用ファイル名から OsPath を生成するため encodeFS を使用する
    dirPart <- OS.encodeFS ("tamatsuzura-revision-test-" <> UUID.toString rawUuid)
    filePart <- OS.encodeFS relFileName
    let testDir :: OsPath
        testDir = tmpRoot OS.</> dirPart

        dbPath :: OsPath
        dbPath = testDir OS.</> filePart
    bracket
        (DirOS.createDirectoryIfMissing True testDir >> pure dbPath)
        (const (DirOS.removePathForcibly testDir))
        action

mustRight :: Show e => Either e a -> IO a
mustRight (Right val) = pure val
mustRight (Left err)  = do
    expectationFailure ("Expected Right, got Left: " <> show err)
    fail "Unreachable after expectationFailure"
