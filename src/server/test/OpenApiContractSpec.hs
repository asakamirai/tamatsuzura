{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | Servant 型定義 ('TamaTsuzuraApi')・'resolveApiRoutePolicy'・共通 DTO と
-- @docs/api/openapi.yaml@ の機械的契約一致を検証するテストスイート (M77 RF-API-03)。
-- 外部 YAML パッケージを追加せず、OpenAPI 3.0 仕様ファイルのインデント構造を
-- 純粋 Haskell で走査することでホスト・Docker・CI すべてで決定的に実行する。
module OpenApiContractSpec
    ( openApiContractSpec
    ) where

import           Control.Monad                   (forM_, unless)
import           Data.Aeson                      (ToJSON, Value(..))
import qualified Data.Aeson                      as Aeson
import qualified Data.Aeson.Key                  as Key
import qualified Data.Aeson.KeyMap               as KeyMap
import           Data.Char                       (isDigit)
import           Data.Map.Strict                 (Map)
import qualified Data.Map.Strict                 as Map
import           Data.Maybe                      (fromMaybe)
import           Data.Set                        (Set)
import qualified Data.Set                        as Set
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import qualified Data.Text.Encoding              as TxtEnc
import qualified Data.Text.IO                    as TxtIO
import           Data.Time.Calendar              (fromGregorian)
import           Data.Time.Clock                 (UTCTime(..), secondsToDiffTime)
import qualified System.Directory.OsPath         as DirOS
import           System.OsPath                   (OsPath)
import qualified System.OsPath                   as OS
import           TamaTsuzura.Common.Api
    ( ApiErrorCode(..)
    , ApiErrorReason(..)
    , BatchFetchDocumentsRequest(..)
    , BatchFetchDocumentsResponse(..)
    , BootstrapSection(..)
    , DeleteTagRequest(..)
    , DocumentBatchResponse(..)
    , DocumentListResponse(..)
    , DocumentSortOrder(..)
    , DocumentStatusFilter(..)
    , FolderCountEntry(..)
    , FolderDeleteMode(..)
    , FolderListResponse(..)
    , TagCountEntry(..)
    , TagFilterMode(..)
    , TagListResponse(..)
    , WorkspaceBootstrapResponse(..)
    , emptyFolderListResponse
    , emptySystemVersionInfo
    , emptyTagListResponse
    , healthOk
    , mkApiError
    , mkApiErrorWithReason
    , mkListCursor
    )
import           TamaTsuzura.Common.Auth
    ( ActiveSessionInfo(..)
    , ActiveSessionListResponse(..)
    , AuthSessionResponse(..)
    , DocumentStorageUsageItem(..)
    , DocumentStorageUsageListResponse(..)
    , RevokeSessionsResponse(..)
    , StorageUsageResponse(..)
    , TrashRetentionResponse(..)
    , UserProfile(..)
    , mkCsrfToken
    , mkDisplayName
    , mkSessionId
    , mkUserId
    , mkUsername
    )
import           TamaTsuzura.Common.Diff         (emptyUnifiedDiff)
import           TamaTsuzura.Common.DocLink      (BacklinkItem(..), BacklinksResponse, mkBacklinksResponse)
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentBody(..)
    , DocumentFormat(..)
    , DocumentLifecycle(..)
    , DocumentSummary(..)
    , emptyTagSet
    , initialRevisionNumber
    , mkDocumentId
    , mkDocumentTitle
    , mkFolderPath
    , mkTag
    , toDocumentSummary
    )
import           TamaTsuzura.Common.Preferences
    ( BatchUpsertCursorsResponse(..)
    , CursorPositionsResponse(..)
    , UserPreferencesResponse(..)
    , emptyUserPreferencesPayload
    )
import           TamaTsuzura.Common.Quantity
    ( clampNonNegativeInt
    , mkPositiveInt64
    , mkTrashRetentionDays
    , onePositiveInt
    , zeroNonNegativeInt
    , zeroNonNegativeInt64
    )
import           TamaTsuzura.Common.Revision
    ( PruneRevisionsRequest(..)
    , PruneRevisionsResponse(..)
    , PruneRevisionsTarget(..)
    , RevisionCompareResponse(..)
    , RevisionDetail(..)
    , RevisionListResponse(..)
    , RevisionSummary(..)
    , mkContentHash
    , mkRevisionId
    )
import           TamaTsuzura.Common.Share
    ( DocumentShareInfo(..)
    , DocumentShareStatusResponse(..)
    , PublicSharedDocument(..)
    , PublicSharedDocumentResponse(..)
    , mkShareToken
    )
import           TamaTsuzura.Common.Template
    ( DocumentTemplate(..)
    , TemplateListResponse(..)
    , mkTemplateBody
    , mkTemplateId
    , mkTemplateName
    , mkTemplateTitlePattern
    )
import           TamaTsuzura.Common.Text         (ToText(..))
import           TamaTsuzura.Server.Api
    ( ApiRoutePolicy(..)
    , ApiRouteSpec(..)
    , RouteAuthMode(..)
    , RouteBodyLimitClass(..)
    , collectApiRoutes
    , resolveApiRoutePolicy
    , tamaTsuzuraApiProxy
    , transitionalLegacyApiProxy
    )
import           Test.Hspec                      (Spec, describe, expectationFailure, it, shouldBe)

-- | 抽出された OpenAPI 1 オペレーションの契約情報。
data OpenApiOperation = OpenApiOperation
    { opQueryParams  :: !(Set Text)
    , opStatusCodes  :: !(Set Text)
    , opHasSession   :: !Bool
    , opHasCsrf      :: !Bool
    , opHasIfNone    :: !Bool
    } deriving (Eq, Show)

emptyOpenApiOp :: OpenApiOperation
emptyOpenApiOp = OpenApiOperation
    { opQueryParams = Set.empty
    , opStatusCodes = Set.empty
    , opHasSession  = False
    , opHasCsrf     = False
    , opHasIfNone   = False
    }

-- | 抽出された OpenAPI スキーマ定義 (@components.schemas.<Name>@)。
data OpenApiSchema = OpenApiSchema
    { schemaRequired   :: !(Set Text)
    , schemaProperties :: !(Set Text)
    , schemaEnum       :: !(Maybe [Text])
    } deriving (Eq, Show)

emptyOpenApiSchema :: OpenApiSchema
emptyOpenApiSchema = OpenApiSchema
    { schemaRequired   = Set.empty
    , schemaProperties = Set.empty
    , schemaEnum       = Nothing
    }

-- | @docs/api/openapi.yaml@ から解析したパス・スキーマ契約モデル。
data OpenApiContract = OpenApiContract
    { operations :: !(Map (Text, Text) OpenApiOperation)
    , schemas    :: !(Map Text OpenApiSchema)
    } deriving (Eq, Show)

openApiContractSpec :: Spec
openApiContractSpec = describe "M77 Phase 3 (RF-API-03): Servant <-> OpenAPI 3.0 contract verification" $ do
    it "matches every Servant route, method, auth mode, ETag/304, status code, query parameter, and route policy 1:1 with docs/api/openapi.yaml" $ do
        doc <- loadOpenApiContract
        let servantSpecs :: [ApiRouteSpec]
            servantSpecs = collectApiRoutes tamaTsuzuraApiProxy

            servantKeys :: Set (Text, Text)
            servantKeys = Set.fromList (map routeKeyOf servantSpecs)

            openApiKeys :: Set (Text, Text)
            openApiKeys = Map.keysSet doc.operations

        -- 1. Exact 1:1 route + method parity (neither undocumented routes nor phantom OpenAPI routes)
        let missingInOpenApi :: Set (Text, Text)
            missingInOpenApi = Set.difference servantKeys openApiKeys

            extraInOpenApi :: Set (Text, Text)
            extraInOpenApi = Set.difference openApiKeys servantKeys

        missingInOpenApi `shouldBe` Set.empty
        extraInOpenApi `shouldBe` Set.empty

        -- 2. Per-route deep contract checks
        forM_ servantSpecs $ \ rSpec -> do
            let key :: (Text, Text)
                key = routeKeyOf rSpec
            case Map.lookup key doc.operations of
                Nothing ->
                    expectationFailure ("Missing OpenAPI operation for " <> show key)
                Just op -> do
                    -- 2a. Route policy consistency (resolveApiRoutePolicy covers every Servant route with matching auth mode)
                    let sampleSegs :: [Text]
                        sampleSegs = map replaceCaptureWithSample rSpec.routePathSegments
                        pol :: ApiRoutePolicy
                        pol = resolveApiRoutePolicy (TxtEnc.encodeUtf8 rSpec.routeMethod) sampleSegs
                    (key, pol.authMode) `shouldBe` (key, rSpec.routeAuthMode)

                    -- 2b. Security declaration matches Servant auth combinator
                    let expectedSec :: (Bool, Bool)
                        expectedSec = case rSpec.routeAuthMode of
                            RouteAuthNone        -> (False, False)
                            RouteAuthSession     -> (True, False)
                            RouteAuthSessionCsrf -> (True, True)
                    (key, (op.opHasSession, op.opHasCsrf)) `shouldBe` (key, expectedSec)

                    -- 2c. Every declared success code (including UVerb 201 + 200 on POST /api/documents) and universal 500 error code must be declared
                    (key, null rSpec.routeSuccessCodes) `shouldBe` (key, False)
                    forM_ rSpec.routeSuccessCodes $ \ codeInt -> do
                        let successCodeTxt :: Text
                            successCodeTxt = Txt.pack (show codeInt)
                        (key, codeInt, Set.member successCodeTxt op.opStatusCodes) `shouldBe` (key, codeInt, True)
                    (key, Set.member "500" op.opStatusCodes) `shouldBe` (key, True)

                    -- 2d. ETag / If-None-Match / 304 parity
                    (key, Set.member "304" op.opStatusCodes) `shouldBe` (key, rSpec.routeHasETag)
                    (key, op.opHasIfNone) `shouldBe` (key, rSpec.routeHasETag)

                    -- 2e. Query parameters parity
                    (key, Set.fromList rSpec.routeQueryParams) `shouldBe` (key, op.opQueryParams)

        -- 3. Verify POST /api/documents exposes both 201 and 200 via UVerb
        let postDocsRoutes :: [ApiRouteSpec]
            postDocsRoutes = filter (\ r -> routeKeyOf r == ("POST", "/api/documents")) servantSpecs
        map (.routeSuccessCodes) postDocsRoutes `shouldBe` [[201, 200]]

    it "covers every transitional legacy alias route in resolveApiRoutePolicy with matching auth, body-limit, and session policies (M80 RF-API-05)" $ do
        let legacySpecs :: [ApiRouteSpec]
            legacySpecs = collectApiRoutes transitionalLegacyApiProxy
        length legacySpecs `shouldBe` 13
        forM_ legacySpecs $ \ rSpec -> do
            let key :: (Text, Text)
                key = routeKeyOf rSpec
                sampleSegs :: [Text]
                sampleSegs = map replaceCaptureWithSample rSpec.routePathSegments
                pol :: ApiRoutePolicy
                pol = resolveApiRoutePolicy (TxtEnc.encodeUtf8 rSpec.routeMethod) sampleSegs
            (key, pol.authMode) `shouldBe` (key, rSpec.routeAuthMode)

        -- Canonical /api/me/* and transitional /api/auth/* parity on body limits and session-revoking flags
        (resolveApiRoutePolicy "PUT" ["api", "me", "preferences"]).bodyLimitClass `shouldBe` BodyLimitPreferences
        (resolveApiRoutePolicy "PUT" ["api", "auth", "preferences"]).bodyLimitClass `shouldBe` BodyLimitPreferences
        (resolveApiRoutePolicy "PUT" ["api", "me", "cursors"]).bodyLimitClass `shouldBe` BodyLimitCursor
        (resolveApiRoutePolicy "PUT" ["api", "auth", "preferences", "cursors"]).bodyLimitClass `shouldBe` BodyLimitCursor
        let meDeletePol :: ApiRoutePolicy
            meDeletePol = resolveApiRoutePolicy "POST" ["api", "me", "delete"]
            legacyDeletePol :: ApiRoutePolicy
            legacyDeletePol = resolveApiRoutePolicy "DELETE" ["api", "auth", "account"]
        (meDeletePol.slidingExtension, meDeletePol.emitAuthUserIdHeader) `shouldBe` (False, False)
        (legacyDeletePol.slidingExtension, legacyDeletePol.emitAuthUserIdHeader) `shouldBe` (False, False)
        (resolveApiRoutePolicy "PUT" ["api", "me", "password"]).slidingExtension `shouldBe` False
        (resolveApiRoutePolicy "PUT" ["api", "auth", "password"]).slidingExtension `shouldBe` False

    it "keeps all Haskell enum ADTs in exact parity with OpenAPI component enums" $ do
        doc <- loadOpenApiContract
        assertEnumMatches doc "ApiErrorCode" (map toText ([minBound .. maxBound] :: [ApiErrorCode]))
        assertEnumMatches doc "ApiErrorReason" (map toText ([minBound .. maxBound] :: [ApiErrorReason]))
        assertEnumMatches doc "DocumentFormat" (map toText ([minBound .. maxBound] :: [DocumentFormat]))
        assertEnumMatches doc "DocumentStatusFilter" (map toText ([minBound .. maxBound] :: [DocumentStatusFilter]))
        assertEnumMatches doc "DocumentSortOrder" (map toText ([minBound .. maxBound] :: [DocumentSortOrder]))
        assertEnumMatches doc "TagFilterMode" (map toText ([minBound .. maxBound] :: [TagFilterMode]))
        assertEnumMatches doc "FolderDeleteMode" (map toText ([minBound .. maxBound] :: [FolderDeleteMode]))
        assertEnumMatches doc "BootstrapSection" (map toText ([minBound .. maxBound] :: [BootstrapSection]))

    it "ensures serialized JSON of core DTOs satisfies OpenAPI required and declared property sets" $ do
        doc <- loadOpenApiContract
        let sampleTime :: UTCTime
            sampleTime = UTCTime (fromGregorian 2026 12 20) (secondsToDiffTime 0)

        uid     <- either (fail . show) pure (mkUserId "user-contract-1")
        uname   <- either (fail . show) pure (mkUsername "alice_contract")
        dname   <- either (fail . show) pure (mkDisplayName "アリス")
        csrf    <- either (fail . show) pure (mkCsrfToken (Txt.replicate 64 "b"))
        sid     <- either (fail . show) pure (mkSessionId "sess-contract-1")
        docId   <- either (fail . show) pure (mkDocumentId "doc-contract-1")
        title   <- either (fail . show) pure (mkDocumentTitle "契約テスト")
        folder  <- either (fail . show) pure (mkFolderPath "novel/arc1")
        tagVal  <- either (fail . show) pure (mkTag "契約タグ")
        retDays <- either (fail . show) pure (mkTrashRetentionDays 30)
        tplId   <- either (fail . show) pure (mkTemplateId "tpl-contract-1")
        tplName <- either (fail . show) pure (mkTemplateName "テンプレ")
        tplPat  <- either (fail . show) pure (mkTemplateTitlePattern "{{date}}")
        tplBody <- either (fail . show) pure (mkTemplateBody "本文")
        sToken  <- either (fail . show) pure (mkShareToken "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-ab")
        revId   <- either (fail . show) pure (mkRevisionId "rev-contract-1")
        cHash   <- either (fail . show) pure (mkContentHash (Txt.replicate 64 "a"))
        sampleCursor <- either (fail . show) pure (mkListCursor "eyJ2IjoxfQ")
        maxBytes64 <- either (fail . Txt.unpack) pure (mkPositiveInt64 1024)

        let profile :: UserProfile
            profile = UserProfile
                { id          = uid
                , username    = uname
                , displayName = Just dname
                , createdAt   = sampleTime
                }

            sessionResp :: AuthSessionResponse
            sessionResp = AuthSessionResponse
                { user             = profile
                , csrfToken        = csrf
                , sessionExpiresAt = Just sampleTime
                }

            sessionInfo :: ActiveSessionInfo
            sessionInfo = ActiveSessionInfo
                { sessionId        = sid
                , createdAt        = sampleTime
                , lastAccessedAt   = sampleTime
                , expiresAt        = sampleTime
                , userAgentSummary = Just "Chrome"
                , createdIp        = Just "127.0.0.1"
                , lastSeenIp       = Just "127.0.0.1"
                , isCurrent        = True
                }

            usageResp :: StorageUsageResponse
            usageResp = StorageUsageResponse
                { activeDocuments             = zeroNonNegativeInt
                , trashedDocuments            = zeroNonNegativeInt
                , maxDocumentsPerUser         = onePositiveInt
                , activeBytes                 = zeroNonNegativeInt64
                , trashedBytes                = zeroNonNegativeInt64
                , preferencesBytes            = zeroNonNegativeInt64
                , totalBytes                  = zeroNonNegativeInt64
                , maxTotalStorageBytesPerUser = maxBytes64
                , maxRevisionsPerDocument     = onePositiveInt
                , trashRetentionDays          = Nothing
                }

            sampleDoc :: Document
            sampleDoc = Document
                { summary = DocumentSummary
                    { id        = docId
                    , title     = title
                    , format    = FormatMarkdown
                    , folder    = Just folder
                    , tags      = emptyTagSet
                    , lifecycle = DocActive False
                    , revision  = initialRevisionNumber
                    , createdAt = sampleTime
                    , updatedAt = sampleTime
                    }
                , body = DocumentBody "hello"
                }

            sampleSummary :: DocumentSummary
            sampleSummary = toDocumentSummary sampleDoc

            sampleTpl :: DocumentTemplate
            sampleTpl = DocumentTemplate
                { id            = tplId
                , name          = tplName
                , titleTemplate = tplPat
                , bodyTemplate  = tplBody
                , format        = FormatMarkdown
                , folder        = Just folder
                , tags          = emptyTagSet
                , createdAt     = sampleTime
                , updatedAt     = sampleTime
                }

            revSummary :: RevisionSummary
            revSummary = RevisionSummary
                { id               = revId
                , documentId       = docId
                , revision         = initialRevisionNumber
                , parentRevisionId = Nothing
                , title            = title
                , format           = FormatMarkdown
                , contentHash      = cHash
                , createdAt        = sampleTime
                , note             = Nothing
                , snapshotLabel    = Nothing
                , addedLines       = zeroNonNegativeInt
                , removedLines     = zeroNonNegativeInt
                }

            revDetail :: RevisionDetail
            revDetail = RevisionDetail
                { summary = revSummary
                , body    = DocumentBody "hello"
                , diff    = emptyUnifiedDiff
                }

            shareInfo :: DocumentShareInfo
            shareInfo = DocumentShareInfo
                { token       = sToken
                , hasPasscode = False
                , expiresAt   = Nothing
                , isExpired   = False
                , createdAt   = sampleTime
                , updatedAt   = sampleTime
                }

            pubDoc :: PublicSharedDocument
            pubDoc = PublicSharedDocument
                { title     = title
                , body      = DocumentBody "hello"
                , format    = FormatMarkdown
                , updatedAt = sampleTime
                , expiresAt = Nothing
                }

            bootstrapResp :: WorkspaceBootstrapResponse
            bootstrapResp = WorkspaceBootstrapResponse
                { documents    = Just (DocumentListResponse [sampleSummary] (clampNonNegativeInt 1) Map.empty Nothing)
                , tags         = Just emptyTagListResponse
                , folders      = Just emptyFolderListResponse
                , templates    = Just (TemplateListResponse [sampleTpl])
                , preferences  = Just (UserPreferencesResponse zeroNonNegativeInt Nothing emptyUserPreferencesPayload)
                , cursors      = Just (CursorPositionsResponse [])
                , storageUsage = Just usageResp
                }

        assertJsonMatchesSchema doc "HealthStatus" healthOk
        assertJsonMatchesSchema doc "SystemVersionInfo" emptySystemVersionInfo
        assertJsonMatchesSchema doc "ApiError" (mkApiError ErrValidation "bad" (Just "title"))
        assertJsonMatchesSchema doc "ApiError" (mkApiErrorWithReason ErrConflict ReasonDocumentInTrash "in trash" (Just "deleted_at"))
        assertJsonMatchesSchema doc "UserProfile" profile
        assertJsonMatchesSchema doc "AuthSessionResponse" sessionResp
        assertJsonMatchesSchema doc "ActiveSessionInfo" sessionInfo
        assertJsonMatchesSchema doc "ActiveSessionListResponse" (ActiveSessionListResponse [sessionInfo])
        assertJsonMatchesSchema doc "RevokeSessionsResponse" (RevokeSessionsResponse zeroNonNegativeInt)
        assertJsonMatchesSchema doc "StorageUsageResponse" usageResp
        let sampleDocUsageItem :: DocumentStorageUsageItem
            sampleDocUsageItem = DocumentStorageUsageItem
                { id           = docId
                , title        = title
                , format       = FormatMarkdown
                , folder       = Just folder
                , deletedAt    = Nothing
                , revision     = initialRevisionNumber
                , updatedAt    = sampleTime
                , storageBytes = zeroNonNegativeInt64
                , currentBytes = zeroNonNegativeInt64
                , historyBytes = zeroNonNegativeInt64
                }
        assertJsonMatchesSchema doc "DocumentStorageUsageItem" sampleDocUsageItem
        assertJsonMatchesSchema doc "DocumentStorageUsageListResponse"
            DocumentStorageUsageListResponse
                { documents         = [sampleDocUsageItem]
                , total             = clampNonNegativeInt 1
                , totalStorageBytes = zeroNonNegativeInt64
                }
        assertJsonMatchesSchema doc "TrashRetentionResponse"
            TrashRetentionResponse
                { trashRetentionDays = Just retDays
                , purgedCount        = clampNonNegativeInt 2
                }
        assertJsonMatchesSchema doc "TrashRetentionResponse"
            TrashRetentionResponse
                { trashRetentionDays = Nothing
                , purgedCount        = zeroNonNegativeInt
                }
        assertJsonMatchesSchema doc "DeleteTagRequest" DeleteTagRequest { tag = tagVal }
        assertJsonMatchesSchema doc "DocumentSummary" sampleSummary
        assertJsonMatchesSchema doc "Document" sampleDoc
        assertJsonMatchesSchema doc "DocumentListResponse" (DocumentListResponse [sampleSummary] (clampNonNegativeInt 1) Map.empty Nothing)
        assertJsonMatchesSchema doc "DocumentListResponse" (DocumentListResponse [sampleSummary] (clampNonNegativeInt 1) Map.empty (Just sampleCursor))
        assertJsonMatchesSchema doc "DocumentBatchResponse" (DocumentBatchResponse [docId] [])
        let nonEmptyTags :: TagListResponse
            nonEmptyTags = TagListResponse
                { tagCounts = [TagCountEntry { tag = tagVal, count = clampNonNegativeInt 3 }]
                }
            nonEmptyFolders :: FolderListResponse
            nonEmptyFolders = FolderListResponse
                { folderCounts = [FolderCountEntry { folder = folder, count = clampNonNegativeInt 2 }]
                , rootCount    = clampNonNegativeInt 1
                , totalCount   = clampNonNegativeInt 3
                }
        assertJsonMatchesSchema doc "TagListResponse" emptyTagListResponse
        assertJsonMatchesSchema doc "TagListResponse" nonEmptyTags
        assertJsonMatchesSchema doc "FolderListResponse" emptyFolderListResponse
        assertJsonMatchesSchema doc "FolderListResponse" nonEmptyFolders
        case Aeson.toJSON nonEmptyTags of
            Object km -> Set.fromList (map Key.toText (KeyMap.keys km)) `shouldBe` Set.singleton "tag_counts"
            other     -> expectationFailure ("Expected TagListResponse JSON object, got: " <> show other)
        case Aeson.toJSON nonEmptyFolders of
            Object km -> Set.fromList (map Key.toText (KeyMap.keys km)) `shouldBe` Set.fromList ["folder_counts", "root_count", "total_count"]
            other     -> expectationFailure ("Expected FolderListResponse JSON object, got: " <> show other)
        assertJsonMatchesSchema doc "DocumentTemplate" sampleTpl
        assertJsonMatchesSchema doc "TemplateListResponse" (TemplateListResponse [sampleTpl])
        assertJsonMatchesSchema doc "UserPreferencesResponse" (UserPreferencesResponse zeroNonNegativeInt Nothing emptyUserPreferencesPayload)
        assertJsonMatchesSchema doc "CursorPositionsResponse" (CursorPositionsResponse [])
        assertJsonMatchesSchema doc "BatchUpsertCursorsResponse" (BatchUpsertCursorsResponse zeroNonNegativeInt zeroNonNegativeInt)
        let sampleBacklinks :: BacklinksResponse
            sampleBacklinks = mkBacklinksResponse [BacklinkItem docId title (Just folder) FormatMarkdown sampleTime "excerpt"] False
        assertJsonMatchesSchema doc "BacklinksResponse" sampleBacklinks
        assertJsonMatchesSchema doc "BacklinksResponse" (mkBacklinksResponse [] True)
        case Aeson.toJSON sampleBacklinks of
            Object km -> Set.fromList (map Key.toText (KeyMap.keys km)) `shouldBe` Set.fromList ["backlinks", "returned_count", "truncated"]
            other     -> expectationFailure ("Expected BacklinksResponse JSON object, got: " <> show other)
        assertJsonMatchesSchema doc "RevisionSummary" revSummary
        assertJsonMatchesSchema doc "RevisionDetail" revDetail
        assertJsonMatchesSchema doc "RevisionListResponse" (RevisionListResponse [revSummary] (clampNonNegativeInt 1) Nothing)
        assertJsonMatchesSchema doc "RevisionListResponse" (RevisionListResponse [revSummary] (clampNonNegativeInt 1) (Just sampleCursor))
        assertJsonMatchesSchema doc "RevisionCompareResponse" (RevisionCompareResponse docId revSummary revSummary emptyUnifiedDiff)
        assertJsonMatchesSchema doc "PruneRevisionsRequest"
            PruneRevisionsRequest
                { target       = PruneKeepLatest onePositiveInt
                , baseRevision = Just initialRevisionNumber
                , dryRun       = True
                }
        assertJsonMatchesSchema doc "PruneRevisionsRequest"
            PruneRevisionsRequest
                { target       = PruneBeforeRevision initialRevisionNumber
                , baseRevision = Nothing
                , dryRun       = False
                }
        assertJsonMatchesSchema doc "PruneRevisionsResponse"
            PruneRevisionsResponse
                { documentId                = docId
                , deletedCount              = clampNonNegativeInt 4
                , remainingCount            = onePositiveInt
                , freedBytes                = zeroNonNegativeInt64
                , deletedNamedSnapshotCount = zeroNonNegativeInt
                , oldestRemainingRevision   = initialRevisionNumber
                , currentRevision           = initialRevisionNumber
                , storageBytes              = zeroNonNegativeInt64
                , dryRun                    = False
                }
        assertJsonMatchesSchema doc "DocumentShareInfo" shareInfo
        assertJsonMatchesSchema doc "DocumentShareStatusResponse" ShareNotShared
        assertJsonMatchesSchema doc "DocumentShareStatusResponse" (ShareActive shareInfo)
        assertJsonMatchesSchema doc "PublicSharedDocument" pubDoc
        assertJsonMatchesSchema doc "PublicSharedDocumentResponse" (ShareLocked Nothing)
        assertJsonMatchesSchema doc "PublicSharedDocumentResponse" (ShareUnlocked pubDoc)
        assertJsonMatchesSchema doc "WorkspaceBootstrapResponse" bootstrapResp
        assertJsonMatchesSchema doc "BatchFetchDocumentsRequest" (BatchFetchDocumentsRequest [docId])
        assertJsonMatchesSchema doc "BatchFetchDocumentsResponse" (BatchFetchDocumentsResponse [sampleDoc] [] [])

-- ---------------------------------------------------------------------------
-- 検証ヘルパ
-- ---------------------------------------------------------------------------

routeKeyOf :: ApiRouteSpec -> (Text, Text)
routeKeyOf rSpec =
    ( rSpec.routeMethod
    , "/" <> Txt.intercalate "/" (map normalizeCaptureSegment rSpec.routePathSegments)
    )

normalizeCaptureSegment :: Text -> Text
normalizeCaptureSegment seg
    | "{" `Txt.isPrefixOf` seg && "}" `Txt.isSuffixOf` seg = "{}"
    | otherwise                                            = seg

replaceCaptureWithSample :: Text -> Text
replaceCaptureWithSample seg
    | "{" `Txt.isPrefixOf` seg && "}" `Txt.isSuffixOf` seg = "1"
    | otherwise                                            = seg

assertEnumMatches :: OpenApiContract -> Text -> [Text] -> IO ()
assertEnumMatches doc schemaName expectedValues =
    case Map.lookup schemaName doc.schemas of
        Nothing ->
            expectationFailure ("Missing OpenAPI schema: " <> Txt.unpack schemaName)
        Just schema -> case schema.schemaEnum of
            Nothing ->
                expectationFailure ("OpenAPI schema " <> Txt.unpack schemaName <> " has no enum list")
            Just actualValues ->
                (schemaName, Set.fromList actualValues) `shouldBe` (schemaName, Set.fromList expectedValues)

assertJsonMatchesSchema :: ToJSON a => OpenApiContract -> Text -> a -> IO ()
assertJsonMatchesSchema doc schemaName sample =
    case Map.lookup schemaName doc.schemas of
        Nothing ->
            expectationFailure ("Missing OpenAPI schema: " <> Txt.unpack schemaName)
        Just schema -> case Aeson.toJSON sample of
            Object km -> do
                let actualKeys :: Set Text
                    actualKeys = Set.fromList (map Key.toText (KeyMap.keys km))

                    missingRequired :: Set Text
                    missingRequired = Set.difference schema.schemaRequired actualKeys

                    undeclaredKeys :: Set Text
                    undeclaredKeys = Set.difference actualKeys schema.schemaProperties
                unless (Set.null missingRequired) $
                    expectationFailure
                        (Txt.unpack schemaName <> ": missing OpenAPI required fields: " <> show (Set.toList missingRequired))
                unless (Set.null undeclaredKeys) $
                    expectationFailure
                        (Txt.unpack schemaName <> ": JSON emitted undeclared OpenAPI properties: " <> show (Set.toList undeclaredKeys))
            other ->
                expectationFailure (Txt.unpack schemaName <> ": expected JSON object, got " <> show other)

-- ---------------------------------------------------------------------------
-- docs/api/openapi.yaml 読込・純粋 Haskell パーサ (外部 YAML 依存ゼロ)
-- ---------------------------------------------------------------------------

loadOpenApiContract :: IO OpenApiContract
loadOpenApiContract = do
    mPath <- findOpenApiFile
    case mPath of
        Nothing -> fail "Could not locate docs/api/openapi.yaml from current working directory"
        Just osPath -> do
            -- Data.Text.IO.readFile には OsPath 版がないため I/O 境界でのみ FilePath へ変換する
            fp <- OS.decodeFS osPath
            parseOpenApiYaml <$> TxtIO.readFile fp

findOpenApiFile :: IO (Maybe OsPath)
findOpenApiFile = do
    candidates <- traverse OS.encodeFS
        [ "docs/api/openapi.yaml"
        , "../../docs/api/openapi.yaml"
        , "../docs/api/openapi.yaml"
        ]
    go candidates
  where
    go :: [OsPath] -> IO (Maybe OsPath)
    go [] = pure Nothing
    go (p : ps) = do
        ok <- DirOS.doesFileExist p
        if ok then pure (Just p) else go ps

-- | @docs/api/openapi.yaml@ の規則的な 2 スペースインデント構造を解析する軽量パーサ。
parseOpenApiYaml :: Text -> OpenApiContract
parseOpenApiYaml raw =
    let rawLines :: [Text]
        rawLines = Txt.lines raw

        (ops, schs) = parseLines TopNone rawLines Map.empty Map.empty
    in  OpenApiContract
            { operations = ops
            , schemas    = schs
            }

data ParseContext
    = TopNone
    | InPaths !PathCtx
    | InSchemas !SchemaCtx

data PathCtx = PathCtx
    { curPath         :: !(Maybe Text)
    , curMethod       :: !(Maybe Text)
    , curSubSection   :: !OpSubSection
    , pendingParam    :: !(Maybe Text)
    }

data OpSubSection
    = OpSubOther
    | OpSubParams
    | OpSubSecurity
    | OpSubResponses

data SchemaCtx = SchemaCtx
    { curSchema        :: !(Maybe Text)
    , schemaSubSection :: !SchemaSubSection
    }

data SchemaSubSection
    = SchSubOther
    | SchSubRequired
    | SchSubProperties
    | SchSubEnum

parseLines ::
       ParseContext
    -> [Text]
    -> Map (Text, Text) OpenApiOperation
    -> Map Text OpenApiSchema
    -> (Map (Text, Text) OpenApiOperation, Map Text OpenApiSchema)
parseLines _ [] ops schs = (ops, schs)
parseLines ctx (line : rest) ops schs
    | Txt.null (Txt.strip line) || "#" `Txt.isPrefixOf` Txt.stripStart line =
        parseLines ctx rest ops schs
    | indent == 0 =
        let nextCtx :: ParseContext
            nextCtx
                | stripped == "paths:" =
                    InPaths PathCtx
                        { curPath       = Nothing
                        , curMethod     = Nothing
                        , curSubSection = OpSubOther
                        , pendingParam  = Nothing
                        }
                | otherwise = TopNone
        in  parseLines nextCtx rest ops schs
    | indent == 2 && stripped == "schemas:" =
        parseLines (InSchemas SchemaCtx { curSchema = Nothing, schemaSubSection = SchSubOther }) rest ops schs
    | otherwise = case ctx of
        TopNone ->
            parseLines TopNone rest ops schs
        InPaths pCtx ->
            stepPaths pCtx indent stripped rest ops schs
        InSchemas sCtx ->
            stepSchemas sCtx indent stripped rest ops schs
  where
    indent :: Int
    indent = Txt.length (Txt.takeWhile (== ' ') line)

    stripped :: Text
    stripped = Txt.strip line

stepPaths ::
       PathCtx
    -> Int
    -> Text
    -> [Text]
    -> Map (Text, Text) OpenApiOperation
    -> Map Text OpenApiSchema
    -> (Map (Text, Text) OpenApiOperation, Map Text OpenApiSchema)
stepPaths pCtx indent stripped rest ops schs
    | indent == 2, Just pathRaw <- Txt.stripSuffix ":" stripped, let pathKey = unquoteYamlScalar pathRaw, "/" `Txt.isPrefixOf` pathKey =
        let normPath :: Text
            normPath = normalizeOpenApiPath pathKey
            nextCtx :: PathCtx
            nextCtx = PathCtx
                { curPath       = Just normPath
                , curMethod     = Nothing
                , curSubSection = OpSubOther
                , pendingParam  = Nothing
                }
        in  parseLines (InPaths nextCtx) rest ops schs
    | indent == 4, Just pathTxt <- pCtx.curPath, Just methRaw <- Txt.stripSuffix ":" stripped, isHttpMethodKey methRaw =
        let methUpper :: Text
            methUpper = Txt.toUpper methRaw
            key :: (Text, Text)
            key = (methUpper, pathTxt)
            nextCtx :: PathCtx
            nextCtx = pCtx
                { curMethod     = Just methUpper
                , curSubSection = OpSubOther
                , pendingParam  = Nothing
                }
            ops' :: Map (Text, Text) OpenApiOperation
            ops' = Map.insertWith (\ _ old -> old) key emptyOpenApiOp ops
        in  parseLines (InPaths nextCtx) rest ops' schs
    | indent == 6, Just _ <- pCtx.curMethod =
        let subSec :: OpSubSection
            subSec = case stripped of
                "parameters:" -> OpSubParams
                "security:"   -> OpSubSecurity
                "responses:"  -> OpSubResponses
                _             -> OpSubOther
        in  parseLines (InPaths pCtx { curSubSection = subSec, pendingParam = Nothing }) rest ops schs
    | Just pathTxt <- pCtx.curPath, Just methTxt <- pCtx.curMethod =
        let key :: (Text, Text)
            key = (methTxt, pathTxt)
        in  case pCtx.curSubSection of
                OpSubParams ->
                    handleOpParamLine key pCtx indent stripped rest ops schs
                OpSubSecurity ->
                    let ops' :: Map (Text, Text) OpenApiOperation
                        ops'
                            | "SessionCookie:" `Txt.isInfixOf` stripped =
                                Map.adjust (\ op -> op { opHasSession = True }) key ops
                            | "CsrfHeader:" `Txt.isInfixOf` stripped =
                                Map.adjust (\ op -> op { opHasCsrf = True }) key ops
                            | otherwise = ops
                    in  parseLines (InPaths pCtx) rest ops' schs
                OpSubResponses ->
                    let ops' :: Map (Text, Text) OpenApiOperation
                        ops'
                            | indent == 8, Just codeTxt <- parseResponseCodeKey stripped =
                                Map.adjust (\ op -> op { opStatusCodes = Set.insert codeTxt op.opStatusCodes }) key ops
                            | otherwise = ops
                    in  parseLines (InPaths pCtx) rest ops' schs
                OpSubOther ->
                    parseLines (InPaths pCtx) rest ops schs
    | otherwise =
        parseLines (InPaths pCtx) rest ops schs

handleOpParamLine ::
       (Text, Text)
    -> PathCtx
    -> Int
    -> Text
    -> [Text]
    -> Map (Text, Text) OpenApiOperation
    -> Map Text OpenApiSchema
    -> (Map (Text, Text) OpenApiOperation, Map Text OpenApiSchema)
handleOpParamLine key pCtx indent stripped rest ops schs
    | indent == 8, Just refVal <- Txt.stripPrefix "- $ref:" stripped =
        let ops' :: Map (Text, Text) OpenApiOperation
            ops'
                | "IfNoneMatchHeader" `Txt.isInfixOf` refVal =
                    Map.adjust (\ op -> op { opHasIfNone = True }) key ops
                | otherwise = ops
        in  parseLines (InPaths pCtx { pendingParam = Nothing }) rest ops' schs
    | indent == 8, Just nameVal <- Txt.stripPrefix "- name:" stripped =
        parseLines (InPaths pCtx { pendingParam = Just (unquoteYamlScalar nameVal) }) rest ops schs
    | indent == 10, Just inVal <- Txt.stripPrefix "in:" stripped =
        let location :: Text
            location = unquoteYamlScalar inVal
            ops' :: Map (Text, Text) OpenApiOperation
            ops' = case (location, pCtx.pendingParam) of
                ("query", Just qName) ->
                    Map.adjust (\ op -> op { opQueryParams = Set.insert qName op.opQueryParams }) key ops
                ("header", Just hName) | Txt.toLower hName == "if-none-match" ->
                    Map.adjust (\ op -> op { opHasIfNone = True }) key ops
                _ -> ops
        in  parseLines (InPaths pCtx) rest ops' schs
    | otherwise =
        parseLines (InPaths pCtx) rest ops schs

stepSchemas ::
       SchemaCtx
    -> Int
    -> Text
    -> [Text]
    -> Map (Text, Text) OpenApiOperation
    -> Map Text OpenApiSchema
    -> (Map (Text, Text) OpenApiOperation, Map Text OpenApiSchema)
stepSchemas sCtx indent stripped rest ops schs
    | indent == 2 =
        parseLines TopNone rest ops schs
    | indent == 4, Just schemaName <- Txt.stripSuffix ":" stripped =
        let nextCtx :: SchemaCtx
            nextCtx = SchemaCtx { curSchema = Just schemaName, schemaSubSection = SchSubOther }
            schs' :: Map Text OpenApiSchema
            schs' = Map.insertWith (\ _ old -> old) schemaName emptyOpenApiSchema schs
        in  parseLines (InSchemas nextCtx) rest ops schs'
    | indent == 6, Just _ <- sCtx.curSchema =
        let subSec :: SchemaSubSection
            subSec = case stripped of
                "required:"   -> SchSubRequired
                "properties:" -> SchSubProperties
                "enum:"       -> SchSubEnum
                _             -> SchSubOther
        in  parseLines (InSchemas sCtx { schemaSubSection = subSec }) rest ops schs
    | indent == 8, Just schemaName <- sCtx.curSchema =
        case sCtx.schemaSubSection of
            SchSubRequired ->
                case Txt.stripPrefix "- " stripped of
                    Just item ->
                        let reqKey :: Text
                            reqKey = unquoteYamlScalar item
                            schs' :: Map Text OpenApiSchema
                            schs' = Map.adjust
                                (\ sc -> sc { schemaRequired = Set.insert reqKey sc.schemaRequired })
                                schemaName
                                schs
                        in  parseLines (InSchemas sCtx) rest ops schs'
                    Nothing ->
                        parseLines (InSchemas sCtx) rest ops schs
            SchSubProperties ->
                case Txt.stripSuffix ":" stripped of
                    Just propKey ->
                        let propName :: Text
                            propName = unquoteYamlScalar propKey
                            schs' :: Map Text OpenApiSchema
                            schs' = Map.adjust
                                (\ sc -> sc { schemaProperties = Set.insert propName sc.schemaProperties })
                                schemaName
                                schs
                        in  parseLines (InSchemas sCtx) rest ops schs'
                    Nothing ->
                        parseLines (InSchemas sCtx) rest ops schs
            SchSubEnum ->
                case Txt.stripPrefix "- " stripped of
                    Just item ->
                        let enumVal :: Text
                            enumVal = unquoteYamlScalar item
                            schs' :: Map Text OpenApiSchema
                            schs' = Map.adjust
                                (\ sc -> sc { schemaEnum = Just (fromMaybe [] sc.schemaEnum <> [enumVal]) })
                                schemaName
                                schs
                        in  parseLines (InSchemas sCtx) rest ops schs'
                    Nothing ->
                        parseLines (InSchemas sCtx) rest ops schs
            SchSubOther ->
                parseLines (InSchemas sCtx) rest ops schs
    | otherwise =
        parseLines (InSchemas sCtx) rest ops schs

normalizeOpenApiPath :: Text -> Text
normalizeOpenApiPath raw =
    let segs :: [Text]
        segs = filter (not . Txt.null) (Txt.splitOn "/" raw)
    in  "/" <> Txt.intercalate "/" (map normalizeCaptureSegment segs)

isHttpMethodKey :: Text -> Bool
isHttpMethodKey "get"    = True
isHttpMethodKey "post"   = True
isHttpMethodKey "put"    = True
isHttpMethodKey "patch"  = True
isHttpMethodKey "delete" = True
isHttpMethodKey _        = False

parseResponseCodeKey :: Text -> Maybe Text
parseResponseCodeKey raw = do
    keyRaw <- Txt.stripSuffix ":" raw
    let code :: Text
        code = unquoteYamlScalar keyRaw
    if Txt.length code == 3 && Txt.all isDigit code
        then Just code
        else Nothing

unquoteYamlScalar :: Text -> Text
unquoteYamlScalar raw =
    let t :: Text
        t = Txt.strip raw
    in  case (Txt.uncons t, Txt.unsnoc t) of
            (Just ('\'', _), Just (_, '\'')) | Txt.length t >= 2 ->
                Txt.drop 1 (Txt.dropEnd 1 t)
            (Just ('"', _), Just (_, '"')) | Txt.length t >= 2 ->
                Txt.drop 1 (Txt.dropEnd 1 t)
            _ -> t
