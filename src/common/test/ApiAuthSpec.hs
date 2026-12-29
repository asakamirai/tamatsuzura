{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | ヘルスチェック・バージョン情報・一覧クエリ・認証・アカウント管理・使用量・セッション DTO の仕様テスト。
module ApiAuthSpec
    ( spec
    ) where

import qualified Data.Aeson                as Aeson
import           Data.Char                 (isAscii, isAlphaNum)
import           Data.Either               (isLeft, isRight)
import qualified Data.Map.Strict           as Map
import           Data.Maybe                (isNothing)
import qualified Data.Set                  as Set
import           Data.Text                 (Text)
import qualified Data.Text                 as Txt
import qualified Data.Text.Encoding        as TxtEnc
import           Data.Time.Calendar        (fromGregorian)
import           Data.Time.Clock           (UTCTime(..), secondsToDiffTime)
import           TamaTsuzura.Common.Api
    ( ApiError(..)
    , ApiErrorCode(..)
    , ApiErrorReason(..)
    , BatchFetchDocumentsRequest(..)
    , BootstrapSection(..)
    , CreateDocumentRequest(..)
    , DeleteFolderRequest(..)
    , DeleteTagRequest(..)
    , DocumentBatchAction(..)
    , DocumentBatchRequest(..)
    , DocumentBatchResponse(..)
    , DocumentListQuery(..)
    , DocumentListResponse(..)
    , DocumentSortOrder(..)
    , DocumentStatusFilter(..)
    , FolderCountEntry(..)
    , FolderDeleteMode(..)
    , FolderFilter(..)
    , FolderListResponse(..)
    , FolderMutationResponse(..)
    , HealthStatus(..)
    , ListCursor
    , RenameFolderRequest(..)
    , RenameTagRequest(..)
    , SystemVersionInfo(..)
    , TagCountEntry(..)
    , TagFilter(..)
    , TagListResponse(..)
    , TagMutationResponse(..)
    , UpdateDocumentPinRequest(..)
    , UpdateDocumentRequest(..)
    , WorkspaceBootstrapResponse(..)
    , allBootstrapSections
    , defaultCreateDocumentRequest
    , defaultDocumentListQuery
    , defaultDocumentSortOrder
    , emptyFolderListResponse
    , emptySystemVersionInfo
    , emptyTagListResponse
    , emptyWorkspaceBootstrapResponse
    , fieldValidationFailureToApiError
    , healthOk
    , isDescendantFolderPath
    , listCursorValue
    , listLimitValue
    , listOffsetValue
    , matchesDocumentStatus
    , mkApiError
    , mkApiErrorWithReason
    , mkListCursor
    , mkListLimit
    , mkListOffset
    , mkSearchQuery
    , mkSimpleFolderListResponse
    , mkSimpleTagListResponse
    , parseApiErrorCode
    , parseApiErrorReason
    , parseBootstrapIncludeParam
    , parseDocumentSortOrder
    , parseDocumentStatusFilter
    , parseFolderDeleteMode
    , validateBatchFetchDocumentsRequest
    , validateCreateDocumentRequest
    , validateDocumentBatchRequest
    , validateRenameFolderRequest
    , validateRenameTagRequest
    , validateUpdateDocumentRequest
    , validationErrorToApiError
    )
import           TamaTsuzura.Common.Api.Raw
    ( RawBatchFetchDocumentsRequest
    , RawCreateDocumentRequest
    , RawDeleteTagRequest
    , RawDocumentBatchRequest
    , RawRegisterRequest
    , RawSavedSearch(..)
    , RawUpdateDocumentRequest
    , RawUpdateUserPreferencesRequest(..)
    , RawUpsertDocumentShareRequest
    , RawUpsertTemplateRequest(..)
    , RawUserPreferencesPayload(..)
    , validateRawBatchFetchDocumentsRequest
    , validateRawCreateDocumentRequest
    , validateRawDeleteTagRequest
    , validateRawDocumentBatchRequest
    , validateRawRegisterRequest
    , validateRawUpdateDocumentRequest
    , validateRawUpdateUserPreferencesRequest
    , validateRawUpsertDocumentShareRequest
    , validateRawUpsertTemplateRequest
    )
import           TamaTsuzura.Common.Auth
    ( ActiveSessionInfo(..)
    , ActiveSessionListResponse(..)
    , AuthSessionResponse(..)
    , ChangePasswordRequest(..)
    , CsrfToken
    , DeleteAccountRequest(..)
    , DisplayName
    , DocumentStorageUsageItem(..)
    , DocumentStorageUsageListResponse(..)
    , LoginRequest(..)
    , Password
    , RegisterRequest(..)
    , RevokeSessionsResponse(..)
    , StorageUsageResponse(..)
    , TrashRetentionResponse(..)
    , UpdateProfileRequest(..)
    , UpdateTrashRetentionRequest(..)
    , UserId
    , UserProfile(..)
    , Username
    , ValidatedChangePasswordRequest(..)
    , ValidatedRegisterRequest(..)
    , mkCsrfToken
    , mkDisplayName
    , mkPassword
    , mkSessionId
    , mkUserId
    , mkUsername
    , passwordByteLength
    , passwordCharLength
    , unsafePasswordText
    , validateChangePasswordRequest
    , validateNewPassword
    , validateRegisterRequest
    , validateTrashRetentionDays
    , validateUpdateTrashRetentionRequest
    , validatedNewPassword
    )
import           TamaTsuzura.Common.Document
    ( DocumentBody(..)
    , DocumentFormat(..)
    , TagSet
    , emptyDocumentBody
    , emptyDocumentTitle
    , emptyTagSet
    , initialRevisionNumber
    , mkDocumentId
    , mkDocumentTitle
    , mkFolderPath
    , mkTag
    , mkTagSet
    , revisionNumberValue
    )
import           TamaTsuzura.Common.Preferences
    ( SavedSearch(..)
    , UpdateUserPreferencesRequest(..)
    , UserPreferencesPayload(..)
    )
import           TamaTsuzura.Common.Quantity
    ( clampNonNegativeInt
    , clampNonNegativeInt64
    , mkPositiveInt
    , mkPositiveInt64
    , mkTrashRetentionDays
    , trashRetentionDaysValue
    , zeroNonNegativeInt
    , zeroNonNegativeInt64
    )
import           TamaTsuzura.Common.Search   (SearchMatchInfo(..))
import           TamaTsuzura.Common.Template (UpsertTemplateRequest(..))
import           TamaTsuzura.Common.Text     (ToText(..))
import           TamaTsuzura.Common.Validation
    ( AuthValidationError(..)
    , DocumentValidationError(..)
    , PreferencesValidationError(..)
    , QueryValidationError(..)
    , RevisionValidationError(..)
    , ValidationError(..)
    , defaultListLimit
    , maxBatchDocumentIds
    , maxCsrfTokenLength
    , maxListCursorLength
    , maxDisplayNameLength
    , maxDocumentBodyBytes
    , maxSessionIdLength
    , maxListLimit
    , maxPasswordBytes
    , maxSearchQueryLength
    , maxTrashRetentionDays
    , maxUserIdLength
    , maxUsernameLength
    , minCsrfTokenLength
    , minListLimit
    , minPasswordLength
    , minTrashRetentionDays
    , minUsernameLength
    , validationErrorField
    )
import           Test.Hspec
    ( Spec
    , describe
    , expectationFailure
    , it
    , shouldBe
    , shouldSatisfy
    )
import           Test.QuickCheck           (forAll, property)
import           TestHelpers
    ( sampleTime
    , sampleLaterTime
    , genValidUsernameText
    )

-- | API クエリ・エラー・認証・アカウント・使用量・セッションの仕様スイート。
spec :: Spec
spec = do
    describe "HealthStatus JSON serialization" $ do
        it "roundtrips healthOk and closed registration status through JSON" $ do
            (Aeson.decode (Aeson.encode healthOk) :: Maybe HealthStatus) `shouldBe` Just healthOk
            let closedHealth :: HealthStatus
                closedHealth = HealthStatus { status = "ok", registrationEnabled = False }
            (Aeson.decode (Aeson.encode closedHealth) :: Maybe HealthStatus) `shouldBe` Just closedHealth

        it "encodes status and registration_enabled fields matching OpenAPI schema" $ do
            Aeson.decode (Aeson.encode healthOk)
                `shouldBe` Just (Aeson.object ["status" Aeson..= ("ok" :: Text), "registration_enabled" Aeson..= True])
            (Aeson.decode "{\"status\":\"ok\"}" :: Maybe HealthStatus)
                `shouldBe` Just healthOk
            (Aeson.decode "{\"status\":\"ok\",\"registration_enabled\":false}" :: Maybe HealthStatus)
                `shouldBe` Just HealthStatus { status = "ok", registrationEnabled = False }

    describe "SystemVersionInfo JSON serialization" $ do
        it "roundtrips populated and empty SystemVersionInfo through JSON" $ do
            let populated :: SystemVersionInfo
                populated = SystemVersionInfo
                    { commit     = Just "942e559"
                    , commitDate = Just "2026-12-04T12:15:56+09:00"
                    , builtAt    = Just "2026-12-04T03:20:00Z"
                    , deployedAt = Just "2026-12-04T03:25:00Z"
                    }
            (Aeson.decode (Aeson.encode populated) :: Maybe SystemVersionInfo) `shouldBe` Just populated
            (Aeson.decode (Aeson.encode emptySystemVersionInfo) :: Maybe SystemVersionInfo) `shouldBe` Just emptySystemVersionInfo

        it "matches OpenAPI snake_case fields and tolerates omitted or null fields" $ do
            (Aeson.decode "{}" :: Maybe SystemVersionInfo) `shouldBe` Just emptySystemVersionInfo
            (Aeson.decode "{\"commit\":null,\"commit_date\":null,\"built_at\":null,\"deployed_at\":null}" :: Maybe SystemVersionInfo)
                `shouldBe` Just emptySystemVersionInfo
            let partial :: SystemVersionInfo
                partial = emptySystemVersionInfo { commit = Just "abc1234-dirty", deployedAt = Just "2026-12-04T03:25:00Z" }
            Aeson.decode (Aeson.encode partial)
                `shouldBe` Just
                    ( Aeson.object
                        [ "commit"      Aeson..= ("abc1234-dirty" :: Text)
                        , "commit_date" Aeson..= (Nothing :: Maybe Text)
                        , "built_at"    Aeson..= (Nothing :: Maybe Text)
                        , "deployed_at" Aeson..= ("2026-12-04T03:25:00Z" :: Text)
                        ]
                    )

    describe "Account management DTOs (UpdateProfileRequest, ChangePasswordRequest, RevokeSessionsResponse)" $ do
        it "roundtrips UpdateProfileRequest, ChangePasswordRequest, and RevokeSessionsResponse through JSON and validates new password" $ do
            disp <- either (fail . show) pure (mkDisplayName "アリス")
            let updSet :: UpdateProfileRequest
                updSet = UpdateProfileRequest { displayName = Just disp }
                updClr :: UpdateProfileRequest
                updClr = UpdateProfileRequest { displayName = Nothing }
            Aeson.decode (Aeson.encode updSet) `shouldBe` Just updSet
            Aeson.decode (Aeson.encode updClr) `shouldBe` Just updClr
            (Aeson.decode "{}" :: Maybe UpdateProfileRequest) `shouldBe` Just updClr

            curPw <- either (fail . show) pure (mkPassword "old-pass")
            shortPw <- either (fail . show) pure (mkPassword "short77")
            goodPw <- either (fail . show) pure (mkPassword "new-secret-123")
            let badReq :: ChangePasswordRequest
                badReq = ChangePasswordRequest { currentPassword = curPw, newPassword = shortPw }
                goodReq :: ChangePasswordRequest
                goodReq = ChangePasswordRequest { currentPassword = curPw, newPassword = goodPw }
            validateChangePasswordRequest badReq `shouldSatisfy` isLeft
            fmap (\ v -> validatedNewPassword v.newPassword) (validateChangePasswordRequest goodReq) `shouldBe` Right goodPw
            Aeson.decode (Aeson.encode goodReq) `shouldBe` Just goodReq

            let revResp :: RevokeSessionsResponse
                revResp = RevokeSessionsResponse { revokedCount = clampNonNegativeInt 3 }
                zeroRevResp :: RevokeSessionsResponse
                zeroRevResp = RevokeSessionsResponse { revokedCount = zeroNonNegativeInt }
            Aeson.decode (Aeson.encode revResp) `shouldBe` Just revResp
            Aeson.decode (Aeson.encode zeroRevResp) `shouldBe` Just zeroRevResp
            (Aeson.decode "{\"revoked_count\":-1}" :: Maybe RevokeSessionsResponse) `shouldBe` Nothing
            parseApiErrorCode (toText ErrRateLimited) `shouldBe` Right ErrRateLimited
            (Aeson.decode "\"rate_limited\"" :: Maybe ApiErrorCode) `shouldBe` Just ErrRateLimited

    describe "API Query Types and DTOs" $ do
        it "provides expected defaultDocumentListQuery values" $ do
            defaultDocumentListQuery.status `shouldBe` StatusActive
            defaultDocumentListQuery.tagFilter `shouldBe` TagFilterAll
            defaultDocumentListQuery.folderFilter `shouldBe` FolderFilterAll
            defaultDocumentListQuery.formatFilter `shouldBe` Nothing
            defaultDocumentListQuery.pinnedOnly `shouldBe` False
            defaultDocumentListQuery.search `shouldBe` Nothing
            defaultDocumentListQuery.sort `shouldBe` defaultDocumentSortOrder
            listLimitValue defaultDocumentListQuery.limit `shouldBe` defaultListLimit
            listOffsetValue defaultDocumentListQuery.offset `shouldBe` 0

        it "round-trips all DocumentSortOrder values via parseDocumentSortOrder and JSON" $ do
            let allSorts :: [DocumentSortOrder]
                allSorts = [minBound .. maxBound]
            mapM_ (\ s -> parseDocumentSortOrder (toText s) `shouldBe` Right s) allSorts
            mapM_ (\ s -> Aeson.decode (Aeson.encode s) `shouldBe` Just s) allSorts
            parseDocumentSortOrder "deleted_desc" `shouldBe` Right SortDeletedDesc
            parseDocumentSortOrder "deleted_asc" `shouldBe` Right SortDeletedAsc
            parseDocumentSortOrder "unknown_sort" `shouldBe` Left (QueryValError (InvalidDocumentSortOrder "unknown_sort"))

        it "parses and matches DocumentStatusFilter values" $ do
            let allFilters :: [DocumentStatusFilter]
                allFilters = [minBound .. maxBound]
            map (parseDocumentStatusFilter . toText) allFilters `shouldBe` map Right allFilters
            map (Aeson.decode . Aeson.encode) allFilters `shouldBe` map Just allFilters
            parseDocumentStatusFilter "deleted" `shouldBe` Left (QueryValError (InvalidDocumentStatusFilter "deleted"))

            matchesDocumentStatus StatusActive Nothing `shouldBe` True
            matchesDocumentStatus StatusActive (Just sampleTime) `shouldBe` False
            matchesDocumentStatus StatusTrashed Nothing `shouldBe` False
            matchesDocumentStatus StatusTrashed (Just sampleTime) `shouldBe` True
            matchesDocumentStatus StatusAll Nothing `shouldBe` True
            matchesDocumentStatus StatusAll (Just sampleTime) `shouldBe` True

        it "validates SearchQuery, ListLimit, and ListOffset boundaries" $ do
            mkSearchQuery "" `shouldBe` Right Nothing
            mkSearchQuery "   " `shouldBe` Right Nothing
            fmap (fmap toText) (mkSearchQuery "  Haskell  ") `shouldBe` Right (Just "Haskell")
            let maxQuery :: Text
                maxQuery = Txt.replicate maxSearchQueryLength "q"
            fmap (fmap toText) (mkSearchQuery maxQuery) `shouldBe` Right (Just maxQuery)
            mkSearchQuery "bad\nquery" `shouldBe` Left (QueryValError SearchQueryContainsControlChar)
            mkSearchQuery (Txt.replicate (maxSearchQueryLength + 1) "q")
                `shouldBe` Left (QueryValError (SearchQueryTooLong (maxSearchQueryLength + 1) maxSearchQueryLength))

            fmap listLimitValue (mkListLimit minListLimit) `shouldBe` Right minListLimit
            fmap listLimitValue (mkListLimit maxListLimit) `shouldBe` Right maxListLimit
            mkListLimit 0 `shouldBe` Left (QueryValError (ListLimitOutOfRange 0 minListLimit maxListLimit))
            mkListLimit (maxListLimit + 1)
                `shouldBe` Left (QueryValError (ListLimitOutOfRange (maxListLimit + 1) minListLimit maxListLimit))

            fmap listOffsetValue (mkListOffset 0) `shouldBe` Right 0
            fmap listOffsetValue (mkListOffset 100) `shouldBe` Right 100
            mkListOffset (-1) `shouldBe` Left (QueryValError (NegativeListOffset (-1)))

        it "decodes empty object into defaultCreateDocumentRequest, rejects null on non-nullable fields, and validates body size" $ do
            Aeson.decode "{}" `shouldBe` Just defaultCreateDocumentRequest
            Aeson.decode "{\"folder\":null}" `shouldBe` Just defaultCreateDocumentRequest
            (Aeson.decode "{\"title\":null}" :: Maybe CreateDocumentRequest) `shouldBe` Nothing
            (Aeson.decode "{\"body\":null}" :: Maybe CreateDocumentRequest) `shouldBe` Nothing
            (Aeson.decode "{\"format\":null}" :: Maybe CreateDocumentRequest) `shouldBe` Nothing
            (Aeson.decode "{\"tags\":null}" :: Maybe CreateDocumentRequest) `shouldBe` Nothing
            (Aeson.decode "{\"is_pinned\":null}" :: Maybe CreateDocumentRequest) `shouldBe` Nothing
            let pinnedCreateReq :: CreateDocumentRequest
                pinnedCreateReq = CreateDocumentRequest
                    { title         = emptyDocumentTitle
                    , body          = emptyDocumentBody
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , isPinned      = True
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
            Aeson.decode "{\"is_pinned\":true}" `shouldBe` Just pinnedCreateReq
            validateCreateDocumentRequest defaultCreateDocumentRequest
                `shouldBe` Right defaultCreateDocumentRequest
            let oversizedReq :: CreateDocumentRequest
                oversizedReq = CreateDocumentRequest
                    { title         = emptyDocumentTitle
                    , body          = DocumentBody (Txt.replicate (maxDocumentBodyBytes + 1) "x")
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , isPinned      = False
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
            validateCreateDocumentRequest oversizedReq
                `shouldBe` Left (DocumentValError (BodyTooLarge (maxDocumentBodyBytes + 1) maxDocumentBodyBytes))

        it "requires explicit fields on UpdateDocumentRequest and allows optional folder and base_revision" $ do
            let validJson :: Maybe UpdateDocumentRequest
                validJson = Aeson.decode "{\"title\":\"\",\"body\":\"updated\",\"format\":\"plain_text\",\"tags\":[\"work\"]}"
                nullBaseRevJson :: Maybe UpdateDocumentRequest
                nullBaseRevJson = Aeson.decode "{\"title\":\"\",\"body\":\"updated\",\"format\":\"plain_text\",\"tags\":[\"work\"],\"base_revision\":null}"
                withBaseRevJson :: Maybe UpdateDocumentRequest
                withBaseRevJson = Aeson.decode "{\"title\":\"\",\"body\":\"updated\",\"format\":\"plain_text\",\"tags\":[\"work\"],\"base_revision\":3}"
            case validJson of
                Nothing  -> expectationFailure "Expected valid UpdateDocumentRequest JSON to decode"
                Just req -> do
                    req.folder `shouldSatisfy` isNothing
                    req.baseRevision `shouldSatisfy` isNothing
                    req.baseUpdatedAt `shouldSatisfy` isNothing
                    validateUpdateDocumentRequest req `shouldBe` Right req
                    Aeson.decode (Aeson.encode req) `shouldBe` Just req
                    Aeson.toJSON req `shouldBe` Aeson.object
                        [ "title"  Aeson..= ("" :: Text)
                        , "body"   Aeson..= ("updated" :: Text)
                        , "format" Aeson..= ("plain_text" :: Text)
                        , "folder" Aeson..= Aeson.Null
                        , "tags"   Aeson..= (["work"] :: [Text])
                        ]
            nullBaseRevJson `shouldBe` validJson
            case withBaseRevJson of
                Nothing  -> expectationFailure "Expected UpdateDocumentRequest with base_revision to decode"
                Just req -> do
                    fmap revisionNumberValue req.baseRevision `shouldBe` Just 3
                    Aeson.decode (Aeson.encode req) `shouldBe` Just req
            (Aeson.decode "{\"title\":\"\",\"body\":\"updated\",\"format\":\"plain_text\",\"tags\":[],\"base_revision\":0}" :: Maybe UpdateDocumentRequest)
                `shouldBe` Nothing
            (Aeson.decode "{\"title\":\"only-title\"}" :: Maybe UpdateDocumentRequest) `shouldBe` Nothing

            -- base_updated_at roundtrip (with and without base_revision), null omission, and invalid timestamp rejection
            let withBaseUpdatedOnlyJson :: Maybe UpdateDocumentRequest
                withBaseUpdatedOnlyJson = Aeson.decode (Aeson.encode (Aeson.object
                    [ "title"           Aeson..= ("" :: Text)
                    , "body"            Aeson..= ("updated" :: Text)
                    , "format"          Aeson..= ("plain_text" :: Text)
                    , "tags"            Aeson..= (["work"] :: [Text])
                    , "base_updated_at" Aeson..= sampleLaterTime
                    ]))
                withBaseUpdatedJson :: Maybe UpdateDocumentRequest
                withBaseUpdatedJson = Aeson.decode (Aeson.encode (Aeson.object
                    [ "title"           Aeson..= ("" :: Text)
                    , "body"            Aeson..= ("updated" :: Text)
                    , "format"          Aeson..= ("plain_text" :: Text)
                    , "tags"            Aeson..= (["work"] :: [Text])
                    , "base_revision"   Aeson..= (3 :: Int)
                    , "base_updated_at" Aeson..= sampleLaterTime
                    ]))
                nullBaseUpdatedJson :: Maybe UpdateDocumentRequest
                nullBaseUpdatedJson = Aeson.decode
                    "{\"title\":\"\",\"body\":\"updated\",\"format\":\"plain_text\",\"tags\":[\"work\"],\"base_updated_at\":null}"
            case withBaseUpdatedOnlyJson of
                Nothing  -> expectationFailure "Expected metadata-only UpdateDocumentRequest with base_updated_at to decode"
                Just req -> do
                    req.baseRevision `shouldSatisfy` isNothing
                    req.baseUpdatedAt `shouldBe` Just sampleLaterTime
                    Aeson.decode (Aeson.encode req) `shouldBe` Just req
            case withBaseUpdatedJson of
                Nothing  -> expectationFailure "Expected UpdateDocumentRequest with base_updated_at to decode"
                Just req -> do
                    req.baseUpdatedAt `shouldBe` Just sampleLaterTime
                    fmap revisionNumberValue req.baseRevision `shouldBe` Just 3
                    Aeson.decode (Aeson.encode req) `shouldBe` Just req
            nullBaseUpdatedJson `shouldBe` validJson
            (Aeson.decode "{\"title\":\"\",\"body\":\"updated\",\"format\":\"plain_text\",\"tags\":[],\"base_updated_at\":\"not-a-timestamp\"}" :: Maybe UpdateDocumentRequest)
                `shouldBe` Nothing
            -- M51: optional is_pinned on UpdateDocumentRequest & UpdateDocumentPinRequest DTO
            let withPinnedTrue :: Maybe UpdateDocumentRequest
                withPinnedTrue = Aeson.decode
                    "{\"title\":\"\",\"body\":\"updated\",\"format\":\"plain_text\",\"tags\":[\"work\"],\"is_pinned\":true}"
                withPinnedNull :: Maybe UpdateDocumentRequest
                withPinnedNull = Aeson.decode
                    "{\"title\":\"\",\"body\":\"updated\",\"format\":\"plain_text\",\"tags\":[\"work\"],\"is_pinned\":null}"
            case withPinnedTrue of
                Nothing  -> expectationFailure "Expected UpdateDocumentRequest with is_pinned=true to decode"
                Just req -> do
                    req.isPinned `shouldBe` Just True
                    Aeson.decode (Aeson.encode req) `shouldBe` Just req
            withPinnedNull `shouldBe` validJson

            let pinTrue :: UpdateDocumentPinRequest
                pinTrue = UpdateDocumentPinRequest { isPinned = True }
                pinFalse :: UpdateDocumentPinRequest
                pinFalse = UpdateDocumentPinRequest { isPinned = False }
            Aeson.toJSON pinTrue `shouldBe` Aeson.object ["is_pinned" Aeson..= True]
            Aeson.decode (Aeson.encode pinTrue) `shouldBe` Just pinTrue
            Aeson.decode (Aeson.encode pinFalse) `shouldBe` Just pinFalse
            (Aeson.decode "{}" :: Maybe UpdateDocumentPinRequest) `shouldBe` Nothing

        it "roundtrips DocumentListResponse, TagListResponse, and FolderListResponse (with counts and legacy fallback) and rejects negative counts" $ do
            let emptyListRes :: DocumentListResponse
                emptyListRes = DocumentListResponse
                    { documents     = []
                    , total         = zeroNonNegativeInt
                    , searchMatches = Map.empty
                    , nextCursor    = Nothing
                    }
            Aeson.decode (Aeson.encode emptyListRes) `shouldBe` Just emptyListRes
            -- Backward compatibility: omit empty search_matches / next_cursor in JSON and accept legacy JSON
            Aeson.toJSON emptyListRes `shouldBe` Aeson.object
                [ "documents" Aeson..= ([] :: [Aeson.Value])
                , "total"     Aeson..= (0 :: Int)
                ]
            (Aeson.decode "{\"documents\":[],\"total\":0}" :: Maybe DocumentListResponse) `shouldBe` Just emptyListRes
            (Aeson.decode "{\"documents\":[],\"total\":0,\"next_cursor\":null}" :: Maybe DocumentListResponse) `shouldBe` Just emptyListRes
            (Aeson.decode "{\"documents\":[],\"total\":-1}" :: Maybe DocumentListResponse) `shouldBe` Nothing
            (Aeson.decode "{\"documents\":[],\"total\":0,\"next_cursor\":\"bad cursor!\"}" :: Maybe DocumentListResponse) `shouldBe` Nothing

            -- ListCursor validation & next_cursor JSON roundtrip (M80 RF-API-06)
            mkListCursor "" `shouldSatisfy` isLeft
            mkListCursor "bad/cursor" `shouldSatisfy` isLeft
            mkListCursor (Txt.replicate maxListCursorLength "a") `shouldSatisfy` isRight
            mkListCursor (Txt.replicate (maxListCursorLength + 1) "a") `shouldSatisfy` isLeft
            Right (sampleCur :: ListCursor) <- pure (mkListCursor "eyJ2IjoxLCJrIjoiZG9jIn0")
            listCursorValue sampleCur `shouldBe` "eyJ2IjoxLCJrIjoiZG9jIn0"
            validationErrorField (QueryValError (InvalidListCursor "bad")) `shouldBe` "cursor"
            validationErrorField (QueryValError CursorAndOffsetConflict) `shouldBe` "cursor"
            let withCursorRes :: DocumentListResponse
                withCursorRes = emptyListRes { nextCursor = Just sampleCur }
            Aeson.decode (Aeson.encode withCursorRes) `shouldBe` Just withCursorRes

            Right matchDocId <- pure (mkDocumentId "doc-match-1")
            Right pos3 <- pure (mkPositiveInt 3)
            Right pos4 <- pure (mkPositiveInt 4)
            let withMatchRes :: DocumentListResponse
                withMatchRes = DocumentListResponse
                    { documents     = []
                    , total         = zeroNonNegativeInt
                    , searchMatches = Map.singleton matchDocId SearchMatchInfo
                        { snippet      = "…これは検索テスト本文です…"
                        , matchCount   = pos3
                        , firstHitLine = Just pos4
                        }
                    , nextCursor    = Nothing
                    }
            Aeson.decode (Aeson.encode withMatchRes) `shouldBe` Just withMatchRes

            case (mkTag "work", mkFolderPath "projects/tamatsuzura") of
                (Right tag, Right fp) -> do
                    let tagRes :: TagListResponse
                        tagRes = TagListResponse
                            { tagCounts = [TagCountEntry { tag = tag, count = clampNonNegativeInt 4 }]
                            }
                        folderRes :: FolderListResponse
                        folderRes = FolderListResponse
                            { folderCounts = [FolderCountEntry { folder = fp, count = clampNonNegativeInt 3 }]
                            , rootCount    = clampNonNegativeInt 2
                            , totalCount   = clampNonNegativeInt 5
                            }
                    tagRes.tags `shouldBe` [tag]
                    folderRes.folders `shouldBe` [fp]
                    -- Canonical M80 RF-API-05 JSON omits redundant "tags"/"folders" arrays
                    Aeson.toJSON tagRes `shouldBe` Aeson.object
                        [ "tag_counts" Aeson..= [TagCountEntry { tag = tag, count = clampNonNegativeInt 4 }]
                        ]
                    Aeson.toJSON folderRes `shouldBe` Aeson.object
                        [ "folder_counts" Aeson..= [FolderCountEntry { folder = fp, count = clampNonNegativeInt 3 }]
                        , "root_count"    Aeson..= (2 :: Int)
                        , "total_count"   Aeson..= (5 :: Int)
                        ]
                    Aeson.decode (Aeson.encode tagRes) `shouldBe` Just tagRes
                    Aeson.decode (Aeson.encode emptyTagListResponse) `shouldBe` Just emptyTagListResponse
                    -- Backward compatibility: legacy JSON containing only "tags"
                    (Aeson.decode "{\"tags\":[\"work\"]}" :: Maybe TagListResponse)
                        `shouldBe` Just (mkSimpleTagListResponse [tag])
                    (Aeson.decode "{\"tag_counts\":[{\"tag\":\"work\",\"count\":-1}]}" :: Maybe TagListResponse)
                        `shouldBe` Nothing
                    (Aeson.decode "{\"tag_counts\":null}" :: Maybe TagListResponse)
                        `shouldBe` Nothing
                    (Aeson.decode "{\"tag_counts\":null,\"tags\":[\"work\"]}" :: Maybe TagListResponse)
                        `shouldBe` Nothing
                    Aeson.decode (Aeson.encode folderRes) `shouldBe` Just folderRes
                    Aeson.decode (Aeson.encode emptyFolderListResponse) `shouldBe` Just emptyFolderListResponse
                    -- Backward compatibility: legacy JSON containing only "folders"
                    (Aeson.decode "{\"folders\":[\"projects/tamatsuzura\"]}" :: Maybe FolderListResponse)
                        `shouldBe` Just (mkSimpleFolderListResponse [fp])
                    (Aeson.decode "{\"folder_counts\":null}" :: Maybe FolderListResponse)
                        `shouldBe` Nothing
                    (Aeson.decode "{\"folder_counts\":[],\"root_count\":null,\"total_count\":0}" :: Maybe FolderListResponse)
                        `shouldBe` Nothing
                    (Aeson.decode "{\"folder_counts\":[{\"folder\":\"work\",\"count\":-1}],\"root_count\":0,\"total_count\":0}" :: Maybe FolderListResponse)
                        `shouldBe` Nothing
                    (Aeson.decode "{\"folder_counts\":[],\"root_count\":-1,\"total_count\":0}" :: Maybe FolderListResponse)
                        `shouldBe` Nothing
                    (Aeson.decode "{\"folder_counts\":[],\"root_count\":0,\"total_count\":-1}" :: Maybe FolderListResponse)
                        `shouldBe` Nothing
                _ -> expectationFailure "Expected sample tag and folder path to construct successfully"

        it "validates and roundtrips M66 Phase 1 batch document, folder rename/delete, and tag rename/delete DTOs" $ do
            Right doc1 <- pure (mkDocumentId "doc-batch-1")
            Right doc2 <- pure (mkDocumentId "doc-batch-2")
            Right fpA <- pure (mkFolderPath "novel/vol1")
            Right fpB <- pure (mkFolderPath "novel/vol2")
            Right fpDesc <- pure (mkFolderPath "novel/vol1/ch1")
            Right t1 <- pure (mkTag "draft")
            Right t2 <- pure (mkTag "final")
            Right ts <- pure (mkTagSet [t1])

            let allBatchReqs :: [DocumentBatchRequest]
                allBatchReqs =
                    [ DocumentBatchRequest [doc1, doc2] (BatchSetFolder (Just fpA))
                    , DocumentBatchRequest [doc1]       (BatchSetFolder Nothing)
                    , DocumentBatchRequest [doc1]       (BatchAddTags ts)
                    , DocumentBatchRequest [doc1]       (BatchRemoveTags ts)
                    , DocumentBatchRequest [doc1]       (BatchSetPinned True)
                    , DocumentBatchRequest [doc1]       BatchSoftDelete
                    , DocumentBatchRequest [doc1]       BatchRestore
                    , DocumentBatchRequest [doc1]       BatchPermanentDelete
                    ]
            map (Aeson.decode . Aeson.encode) allBatchReqs `shouldBe` map Just allBatchReqs

            -- Batch validation: dedup, empty, >maxBatchDocumentIds, empty tags
            validateDocumentBatchRequest (DocumentBatchRequest [doc1, doc2, doc1] BatchSoftDelete)
                `shouldBe` Right (DocumentBatchRequest [doc1, doc2] BatchSoftDelete)
            validateDocumentBatchRequest (DocumentBatchRequest [] BatchSoftDelete)
                `shouldBe` Left (QueryValError EmptyBatchDocuments)
            validateDocumentBatchRequest (DocumentBatchRequest (replicate (maxBatchDocumentIds + 1) doc1) BatchSoftDelete)
                `shouldBe` Left (QueryValError (TooManyBatchDocuments (maxBatchDocumentIds + 1) maxBatchDocumentIds))
            validateDocumentBatchRequest (DocumentBatchRequest [doc1] (BatchAddTags emptyTagSet))
                `shouldBe` Left (QueryValError EmptyBatchTags)
            validateDocumentBatchRequest (DocumentBatchRequest [doc1] (BatchRemoveTags emptyTagSet))
                `shouldBe` Left (QueryValError EmptyBatchTags)

            let batchRes :: DocumentBatchResponse
                batchRes = DocumentBatchResponse [doc1] [doc2]
            batchRes.affectedCount `shouldBe` 1
            Aeson.decode (Aeson.encode batchRes) `shouldBe` Just batchRes
            (Aeson.decode "{\"affected_count\":-1,\"affected_ids\":[],\"skipped_ids\":[]}" :: Maybe DocumentBatchResponse)
                `shouldBe` Nothing
            (Aeson.decode "{\"affected_count\":2,\"affected_ids\":[\"doc-batch-1\"],\"skipped_ids\":[]}" :: Maybe DocumentBatchResponse)
                `shouldBe` Nothing

            -- Folder rename/delete & tag rename/delete roundtrip + validation
            let renF :: RenameFolderRequest
                renF = RenameFolderRequest fpA fpB
            Aeson.decode (Aeson.encode renF) `shouldBe` Just renF
            validateRenameFolderRequest renF `shouldBe` Right renF
            validateRenameFolderRequest (RenameFolderRequest fpA fpA) `shouldBe` Left (QueryValError (FolderRenameSamePath "novel/vol1"))
            validateRenameFolderRequest (RenameFolderRequest fpA fpDesc)
                `shouldBe` Left (QueryValError (FolderRenameIntoDescendant "novel/vol1" "novel/vol1/ch1"))
            isDescendantFolderPath fpA fpDesc `shouldBe` True
            isDescendantFolderPath fpA fpB `shouldBe` False

            let delF1 :: DeleteFolderRequest
                delF1 = DeleteFolderRequest fpA FolderDeleteMoveToRoot
                delF2 :: DeleteFolderRequest
                delF2 = DeleteFolderRequest fpA FolderDeleteTrashDocuments
            Aeson.decode (Aeson.encode delF1) `shouldBe` Just delF1
            Aeson.decode (Aeson.encode delF2) `shouldBe` Just delF2
            parseFolderDeleteMode "invalid" `shouldSatisfy` isLeft
            Aeson.decode (Aeson.encode (FolderMutationResponse (clampNonNegativeInt 3))) `shouldBe` Just (FolderMutationResponse (clampNonNegativeInt 3))

            let renT :: RenameTagRequest
                renT = RenameTagRequest t1 t2
            Aeson.decode (Aeson.encode renT) `shouldBe` Just renT
            validateRenameTagRequest renT `shouldBe` Right renT
            validateRenameTagRequest (RenameTagRequest t1 t1) `shouldBe` Left (QueryValError (TagRenameSameName "draft"))
            Aeson.decode (Aeson.encode (TagMutationResponse (clampNonNegativeInt 2))) `shouldBe` Just (TagMutationResponse (clampNonNegativeInt 2))

        it "encodes ApiError JSON keys accurately, omits field when Nothing, and maps ValidationError variants" $ do
            let allCodes :: [ApiErrorCode]
                allCodes = [minBound .. maxBound]
            map (parseApiErrorCode . toText) allCodes `shouldBe` map Right allCodes
            map (Aeson.decode . Aeson.encode) allCodes `shouldBe` map Just allCodes
            parseApiErrorCode "unknown" `shouldSatisfy` isLeft

            let noFieldErr :: ApiError
                noFieldErr = mkApiError ErrNotFound "Document not found" Nothing
                fieldErr :: ApiError
                fieldErr = validationErrorToApiError (DocumentValError TitleContainsControlChar)
                tooLargeErr :: ApiError
                tooLargeErr = validationErrorToApiError (DocumentValError (BodyTooLarge (maxDocumentBodyBytes + 1) maxDocumentBodyBytes))

            Aeson.toJSON noFieldErr `shouldBe` Aeson.object
                [ "error"   Aeson..= ("not_found" :: Text)
                , "message" Aeson..= ("Document not found" :: Text)
                ]
            Aeson.toJSON fieldErr `shouldBe` Aeson.object
                [ "error"   Aeson..= ("validation_error" :: Text)
                , "message" Aeson..= toText (DocumentValError TitleContainsControlChar)
                , "field"   Aeson..= ("title" :: Text)
                ]
            Aeson.decode (Aeson.encode noFieldErr) `shouldBe` Just noFieldErr
            Aeson.decode (Aeson.encode fieldErr) `shouldBe` Just fieldErr
            fieldErr.code `shouldBe` ErrValidation
            fieldErr.field `shouldBe` Just "title"
            tooLargeErr.code `shouldBe` ErrPayloadTooLarge
            tooLargeErr.field `shouldBe` Just "body"

        it "maps every ValidationError variant to its canonical API field name" $ do
            let cases :: [(ValidationError, Text)]
                cases =
                    [ (DocumentValError EmptyDocumentId,                         "id")
                    , (DocumentValError (DocumentIdTooLong 65 64),               "id")
                    , (DocumentValError (InvalidDocumentIdChar "bad/id"),        "id")
                    , (DocumentValError (TitleTooLong 256 255),                  "title")
                    , (DocumentValError TitleContainsControlChar,                "title")
                    , (DocumentValError (BodyTooLarge 10 5),                     "body")
                    , (DocumentValError (InvalidDocumentFormat "html"),          "format")
                    , (DocumentValError EmptyTag,                                "tags")
                    , (DocumentValError (TagTooLong 65 64),                      "tags")
                    , (DocumentValError (TagContainsControlChar "a\nb"),         "tags")
                    , (DocumentValError (TooManyTags 51 50),                     "tags")
                    , (DocumentValError EmptyFolderPath,                         "folder")
                    , (DocumentValError (FolderPathTooLong 256 255),             "folder")
                    , (DocumentValError (FolderPathTooDeep 11 10),               "folder")
                    , (DocumentValError (InvalidFolderPathSegment ".."),         "folder")
                    , (QueryValError (InvalidDocumentStatusFilter "bad"),        "status")
                    , (QueryValError (InvalidDocumentSortOrder "bad"),           "sort")
                    , (QueryValError (InvalidTagFilterMode "xor"),               "tag_mode")
                    , (QueryValError (SearchQueryTooLong 201 200),               "q")
                    , (QueryValError SearchQueryContainsControlChar,             "q")
                    , (QueryValError (ListLimitOutOfRange 0 1 200),              "limit")
                    , (QueryValError (NegativeListOffset (-1)),                  "offset")
                    , (AuthValError EmptyUserId,                                 "user_id")
                    , (AuthValError (UserIdTooLong 65 64),                       "user_id")
                    , (AuthValError (InvalidUserIdChar "bad/uid"),               "user_id")
                    , (AuthValError (UsernameTooShort 2 3),                      "username")
                    , (AuthValError (UsernameTooLong 33 32),                     "username")
                    , (AuthValError (InvalidUsernameFormat "-bad"),              "username")
                    , (AuthValError EmptyDisplayName,                            "display_name")
                    , (AuthValError (DisplayNameTooLong 65 64),                  "display_name")
                    , (AuthValError DisplayNameContainsControlChar,              "display_name")
                    , (AuthValError EmptyPassword,                               "password")
                    , (AuthValError (PasswordTooShort 4 8),                      "password")
                    , (AuthValError (PasswordTooLong 129 128),                   "password")
                    , (AuthValError PasswordContainsNullChar,                    "password")
                    , (AuthValError InvalidCsrfToken,                            "csrf_token")
                    , (RevisionValError EmptyRevisionId,                         "revision_id")
                    , (RevisionValError (RevisionIdTooLong 65 64),               "revision_id")
                    , (RevisionValError (InvalidRevisionIdChar "bad/rev"),       "revision_id")
                    , (RevisionValError (InvalidRevisionNumber 0),               "revision")
                    , (RevisionValError (InvalidContentHash "short"),            "content_hash")
                    , (PreferencesValError (PreferencesPayloadTooLarge 300 256), "preferences")
                    , (PreferencesValError (PreferencesFieldInvalid "writing_goals" "bad"), "writing_goals")
                    ]
            map (validationErrorField . fst) cases `shouldBe` map snd cases

    describe "Authentication domain types and DTOs" $ do
        it "validates UserId boundaries and JSON roundtrip" $ do
            fmap toText (mkUserId "8f14e45f-ea9a-4f3b-8a6d-123456789abc")
                `shouldBe` Right "8f14e45f-ea9a-4f3b-8a6d-123456789abc"
            let maxUid :: Text
                maxUid = Txt.replicate maxUserIdLength "u"
            fmap toText (mkUserId maxUid) `shouldBe` Right maxUid
            mkUserId "" `shouldBe` Left (AuthValError EmptyUserId)
            mkUserId (Txt.replicate (maxUserIdLength + 1) "u")
                `shouldBe` Left (AuthValError (UserIdTooLong (maxUserIdLength + 1) maxUserIdLength))
            mkUserId "user/1" `shouldBe` Left (AuthValError (InvalidUserIdChar "user/1"))
            (Aeson.decode "\"user/1\"" :: Maybe UserId) `shouldBe` Nothing

        it "normalizes Username to lowercase ASCII and validates format boundaries" $ do
            fmap toText (mkUsername "  Alice_01-dev  ") `shouldBe` Right "alice_01-dev"
            mkUsername "ab" `shouldBe` Left (AuthValError (UsernameTooShort 2 minUsernameLength))
            mkUsername (Txt.replicate (maxUsernameLength + 1) "a")
                `shouldBe` Left (AuthValError (UsernameTooLong (maxUsernameLength + 1) maxUsernameLength))
            mkUsername "_alice" `shouldBe` Left (AuthValError (InvalidUsernameFormat "_alice"))
            mkUsername "-alice" `shouldBe` Left (AuthValError (InvalidUsernameFormat "-alice"))
            mkUsername "alice.dev" `shouldBe` Left (AuthValError (InvalidUsernameFormat "alice.dev"))
            mkUsername "ありす" `shouldBe` Left (AuthValError (InvalidUsernameFormat "ありす"))
            mkUsername "alice\n01" `shouldBe` Left (AuthValError (InvalidUsernameFormat "alice\n01"))
            (Aeson.decode "\"_invalid\"" :: Maybe Username) `shouldBe` Nothing

        it "satisfies Username normalization idempotency and JSON roundtrip property" $
            forAll genValidUsernameText $ \ rawName ->
                case mkUsername rawName of
                    Left _      -> False
                    Right uname ->
                        mkUsername (toText uname) == Right uname
                            && mkUsername (" " <> rawName <> " ") == Right uname
                            && Aeson.decode (Aeson.encode uname) == Just uname

        it "validates optional DisplayName with trimming, control-char rejection, and length limits" $ do
            fmap toText (mkDisplayName "  アリス  ") `shouldBe` Right "アリス"
            mkDisplayName "" `shouldBe` Left (AuthValError EmptyDisplayName)
            mkDisplayName "   " `shouldBe` Left (AuthValError EmptyDisplayName)
            mkDisplayName "line1\nline2" `shouldBe` Left (AuthValError DisplayNameContainsControlChar)
            let maxName :: Text
                maxName = Txt.replicate maxDisplayNameLength "あ"
            fmap toText (mkDisplayName maxName) `shouldBe` Right maxName
            mkDisplayName (Txt.replicate (maxDisplayNameLength + 1) "あ")
                `shouldBe` Left (AuthValError (DisplayNameTooLong (maxDisplayNameLength + 1) maxDisplayNameLength))
            (Aeson.decode "\"\"" :: Maybe DisplayName) `shouldBe` Nothing

        it "validates Password, redacts Show output, preserves whitespace, and enforces signup min length" $ do
            mkPassword "" `shouldBe` Left (AuthValError EmptyPassword)
            mkPassword "abc\0defg" `shouldBe` Left (AuthValError PasswordContainsNullChar)
            mkPassword (Txt.replicate (maxPasswordBytes + 1) "a")
                `shouldBe` Left (AuthValError (PasswordTooLong (maxPasswordBytes + 1) maxPasswordBytes))
            let multibyteOver :: Text
                multibyteOver = Txt.replicate ((maxPasswordBytes `div` 3) + 1) "あ"
            mkPassword multibyteOver
                `shouldBe` Left (AuthValError (PasswordTooLong (((maxPasswordBytes `div` 3) + 1) * 3) maxPasswordBytes))

            -- ログイン用に 8 文字未満も mkPassword 自体は通しつつ、validateNewPassword で拒否する
            case mkPassword " short " of
                Left err -> expectationFailure ("Expected short password to construct for login, got: " <> show err)
                Right pw -> do
                    unsafePasswordText pw `shouldBe` " short "
                    passwordCharLength pw `shouldBe` 7
                    passwordByteLength pw `shouldBe` 7
                    show pw `shouldBe` "<redacted>"
                    validateNewPassword pw `shouldBe` Left (AuthValError (PasswordTooShort 7 minPasswordLength))

            case mkPassword "correct-horse-battery" of
                Left err -> expectationFailure ("Expected valid password, got: " <> show err)
                Right pw -> do
                    fmap validatedNewPassword (validateNewPassword pw) `shouldBe` Right pw
                    show pw `shouldBe` "<redacted>"
                    Aeson.decode (Aeson.encode pw) `shouldBe` Just pw
            -- 正当境界値: ちょうど 8 文字およびちょうど 128 UTF-8 バイト
            case mkPassword (Txt.replicate minPasswordLength "p") of
                Left err -> expectationFailure ("Expected 8-char password to succeed, got: " <> show err)
                Right pw -> fmap validatedNewPassword (validateNewPassword pw) `shouldBe` Right pw
            case mkPassword (Txt.replicate maxPasswordBytes "a") of
                Left err -> expectationFailure ("Expected 128-byte password to succeed, got: " <> show err)
                Right pw -> do
                    passwordByteLength pw `shouldBe` maxPasswordBytes
                    fmap validatedNewPassword (validateNewPassword pw) `shouldBe` Right pw
            (Aeson.decode "\"\"" :: Maybe Password) `shouldBe` Nothing
            (Aeson.decode "\"abc\\u0000def\"" :: Maybe Password) `shouldBe` Nothing

        it "validates CsrfToken boundaries, URL-safe alphabet, and redacts Show" $ do
            let minToken :: Text
                minToken = Txt.replicate minCsrfTokenLength "A"
                maxToken :: Text
                maxToken = Txt.replicate maxCsrfTokenLength "z"
            fmap toText (mkCsrfToken minToken) `shouldBe` Right minToken
            fmap toText (mkCsrfToken maxToken) `shouldBe` Right maxToken
            case (mkCsrfToken minToken, mkCsrfToken (Txt.replicate minCsrfTokenLength "B")) of
                (Right tokA, Right tokB) -> do
                    show tokA `shouldBe` "<CsrfToken>"
                    (tokA == tokA) `shouldBe` True
                    (tokA == tokB) `shouldBe` False
                _ -> expectationFailure "Expected valid CsrfToken samples"
            mkCsrfToken (Txt.replicate (minCsrfTokenLength - 1) "A") `shouldBe` Left (AuthValError InvalidCsrfToken)
            mkCsrfToken (Txt.replicate (maxCsrfTokenLength + 1) "A") `shouldBe` Left (AuthValError InvalidCsrfToken)
            mkCsrfToken (Txt.replicate minCsrfTokenLength "!") `shouldBe` Left (AuthValError InvalidCsrfToken)
            (Aeson.decode "\"too-short\"" :: Maybe CsrfToken) `shouldBe` Nothing

        it "encodes and decodes UserProfile, RegisterRequest, LoginRequest, and AuthSessionResponse matching OpenAPI" $ do
            case (mkUserId "user-1", mkUsername "Alice_01", mkDisplayName "アリス", mkPassword "password123", mkPassword "short77", mkCsrfToken (Txt.replicate 43 "a")) of
                (Right uid, Right uname, Right dname, Right pw, Right shortPw, Right csrf) -> do
                    let profile :: UserProfile
                        profile = UserProfile
                            { id          = uid
                            , username    = uname
                            , displayName = Just dname
                            , createdAt   = sampleTime
                            }
                        profileNoDisplay :: UserProfile
                        profileNoDisplay = UserProfile
                            { id          = uid
                            , username    = uname
                            , displayName = Nothing
                            , createdAt   = sampleTime
                            }
                        sessionRes :: AuthSessionResponse
                        sessionRes = AuthSessionResponse
                            { user             = profile
                            , csrfToken        = csrf
                            , sessionExpiresAt = Nothing
                            }
                        sessionResWithExp :: AuthSessionResponse
                        sessionResWithExp = AuthSessionResponse
                            { user             = profile
                            , csrfToken        = csrf
                            , sessionExpiresAt = Just sampleTime
                            }
                        regReq :: RegisterRequest
                        regReq = RegisterRequest
                            { username    = uname
                            , displayName = Just dname
                            , password    = pw
                            }
                        shortRegReq :: RegisterRequest
                        shortRegReq = RegisterRequest
                            { username    = uname
                            , displayName = Nothing
                            , password    = shortPw
                            }
                        loginReq :: LoginRequest
                        loginReq = LoginRequest
                            { username = uname
                            , password = pw
                            }
                    Aeson.toJSON profile `shouldBe` Aeson.object
                        [ "id"           Aeson..= ("user-1" :: Text)
                        , "username"     Aeson..= ("alice_01" :: Text)
                        , "display_name" Aeson..= ("アリス" :: Text)
                        , "created_at"   Aeson..= sampleTime
                        ]
                    Aeson.toJSON profileNoDisplay `shouldBe` Aeson.object
                        [ "id"           Aeson..= ("user-1" :: Text)
                        , "username"     Aeson..= ("alice_01" :: Text)
                        , "display_name" Aeson..= Aeson.Null
                        , "created_at"   Aeson..= sampleTime
                        ]
                    Aeson.toJSON sessionRes `shouldBe` Aeson.object
                        [ "user"       Aeson..= profile
                        , "csrf_token" Aeson..= toText csrf
                        ]
                    Aeson.toJSON sessionResWithExp `shouldBe` Aeson.object
                        [ "user"               Aeson..= profile
                        , "csrf_token"         Aeson..= toText csrf
                        , "session_expires_at" Aeson..= sampleTime
                        ]
                    Aeson.decode (Aeson.encode profile) `shouldBe` Just profile
                    Aeson.decode (Aeson.encode profileNoDisplay) `shouldBe` Just profileNoDisplay
                    Aeson.decode (Aeson.encode sessionRes) `shouldBe` Just sessionRes
                    Aeson.decode (Aeson.encode sessionResWithExp) `shouldBe` Just sessionResWithExp
                    -- TagSet FromJSON は maxTagsPerDocument (50) 超過配列を要素デコード前に即座に拒否する
                    let oversizedTagsJson :: Aeson.Value
                        oversizedTagsJson = Aeson.toJSON (replicate 51 (123 :: Int))
                    (Aeson.fromJSON oversizedTagsJson :: Aeson.Result TagSet) `shouldBe` Aeson.Error "Tag count 51 exceeds maximum 50"
                    -- session_expires_at が明示的 null の場合も Nothing として後方互換デコードできる
                    let nullExpSessionJson :: Aeson.Value
                        nullExpSessionJson = Aeson.object
                            [ "user"               Aeson..= profile
                            , "csrf_token"         Aeson..= toText csrf
                            , "session_expires_at" Aeson..= Aeson.Null
                            ]
                    (Aeson.decode (Aeson.encode nullExpSessionJson) :: Maybe AuthSessionResponse)
                        `shouldBe` Just sessionRes
                    Aeson.decode (Aeson.encode regReq) `shouldBe` Just regReq
                    Aeson.decode (Aeson.encode loginReq) `shouldBe` Just loginReq
                    fmap (\ v -> (v.username, v.displayName, validatedNewPassword v.password)) (validateRegisterRequest regReq)
                        `shouldBe` Right (regReq.username, regReq.displayName, regReq.password)
                    validateRegisterRequest shortRegReq `shouldBe` Left (AuthValError (PasswordTooShort 7 minPasswordLength))

                    -- UserProfile の必須 nullable キー display_name が欠落した JSON は拒否される
                    let missingDisplayKey :: Aeson.Value
                        missingDisplayKey = Aeson.object
                            [ "id"         Aeson..= ("user-1" :: Text)
                            , "username"   Aeson..= ("alice_01" :: Text)
                            , "created_at" Aeson..= sampleTime
                            ]
                    (Aeson.decode (Aeson.encode missingDisplayKey) :: Maybe UserProfile) `shouldBe` Nothing

                    -- display_name 省略・null は Nothing として解釈される
                    let omittedDisplay :: Maybe RegisterRequest
                        omittedDisplay = Aeson.decode "{\"username\":\"Alice_01\",\"password\":\"password123\"}"
                        nullDisplay :: Maybe RegisterRequest
                        nullDisplay = Aeson.decode "{\"username\":\"Alice_01\",\"display_name\":null,\"password\":\"password123\"}"
                    fmap (\ r -> r.displayName) omittedDisplay `shouldBe` Just Nothing
                    fmap (\ r -> r.displayName) nullDisplay `shouldBe` Just Nothing

                    -- Show 出力に平文パスワードおよび生 CSRF トークンが含まれない
                    Txt.isInfixOf "password123" (Txt.pack (show regReq)) `shouldBe` False
                    Txt.isInfixOf "password123" (Txt.pack (show loginReq)) `shouldBe` False
                    Txt.isInfixOf (toText csrf) (Txt.pack (show sessionRes)) `shouldBe` False
                _ -> expectationFailure "Expected sample auth DTO components to construct successfully"

    describe "M71 Phase 1 StorageUsageResponse and trash retention DTOs" $ do
        it "validates trash retention boundaries and maps error field" $ do
            fmap (fmap trashRetentionDaysValue) (validateTrashRetentionDays Nothing) `shouldBe` Right Nothing
            fmap (fmap trashRetentionDaysValue) (validateTrashRetentionDays (Just minTrashRetentionDays)) `shouldBe` Right (Just 1)
            fmap (fmap trashRetentionDaysValue) (validateTrashRetentionDays (Just 30)) `shouldBe` Right (Just 30)
            fmap (fmap trashRetentionDaysValue) (validateTrashRetentionDays (Just maxTrashRetentionDays)) `shouldBe` Right (Just 3650)
            validateTrashRetentionDays (Just 0)
                `shouldBe` Left (AuthValError (TrashRetentionDaysOutOfRange 0 minTrashRetentionDays maxTrashRetentionDays))
            validateTrashRetentionDays (Just (maxTrashRetentionDays + 1))
                `shouldBe` Left (AuthValError (TrashRetentionDaysOutOfRange 3651 minTrashRetentionDays maxTrashRetentionDays))
            validationErrorField (AuthValError (TrashRetentionDaysOutOfRange 0 1 3650)) `shouldBe` "trash_retention_days"
            fmap (fmap trashRetentionDaysValue) (validateUpdateTrashRetentionRequest (UpdateTrashRetentionRequest (Just 90)))
                `shouldBe` Right (Just 90)
            validateUpdateTrashRetentionRequest (UpdateTrashRetentionRequest (Just (-1))) `shouldSatisfy` isLeft

        it "round-trips StorageUsageResponse and UpdateTrashRetentionRequest JSON and rejects malformed payloads" $ do
            Right maxDocs <- pure (mkPositiveInt 2000)
            Right maxStorage <- pure (mkPositiveInt64 104857600)
            Right maxRevs <- pure (mkPositiveInt 1000)
            Right ret30 <- pure (mkTrashRetentionDays 30)
            let usage :: StorageUsageResponse
                usage = StorageUsageResponse
                    { activeDocuments             = clampNonNegativeInt 12
                    , trashedDocuments            = clampNonNegativeInt 3
                    , maxDocumentsPerUser         = maxDocs
                    , activeBytes                 = clampNonNegativeInt64 102400
                    , trashedBytes                = clampNonNegativeInt64 8192
                    , preferencesBytes            = clampNonNegativeInt64 512
                    , totalBytes                  = clampNonNegativeInt64 111104
                    , maxTotalStorageBytesPerUser = maxStorage
                    , maxRevisionsPerDocument     = maxRevs
                    , trashRetentionDays          = Just ret30
                    }
            Aeson.decode (Aeson.encode usage) `shouldBe` Just usage
            let usageOff :: StorageUsageResponse
                usageOff = StorageUsageResponse
                    { activeDocuments             = usage.activeDocuments
                    , trashedDocuments            = usage.trashedDocuments
                    , maxDocumentsPerUser         = usage.maxDocumentsPerUser
                    , activeBytes                 = usage.activeBytes
                    , trashedBytes                = usage.trashedBytes
                    , preferencesBytes            = usage.preferencesBytes
                    , totalBytes                  = usage.totalBytes
                    , maxTotalStorageBytesPerUser = usage.maxTotalStorageBytesPerUser
                    , maxRevisionsPerDocument     = usage.maxRevisionsPerDocument
                    , trashRetentionDays          = Nothing
                    }
            Aeson.decode (Aeson.encode usageOff) `shouldBe` Just usageOff
            -- Rejects negative bytes, zero quotas, and out-of-range trash_retention_days
            (Aeson.decode "{\"active_documents\":-1,\"trashed_documents\":3,\"max_documents_per_user\":2000,\"active_bytes\":102400,\"trashed_bytes\":8192,\"preferences_bytes\":512,\"total_bytes\":111104,\"max_total_storage_bytes_per_user\":104857600,\"max_revisions_per_document\":1000,\"trash_retention_days\":30}" :: Maybe StorageUsageResponse)
                `shouldBe` Nothing
            (Aeson.decode "{\"active_documents\":12,\"trashed_documents\":3,\"max_documents_per_user\":0,\"active_bytes\":102400,\"trashed_bytes\":8192,\"preferences_bytes\":512,\"total_bytes\":111104,\"max_total_storage_bytes_per_user\":104857600,\"max_revisions_per_document\":1000,\"trash_retention_days\":30}" :: Maybe StorageUsageResponse)
                `shouldBe` Nothing
            (Aeson.decode "{\"active_documents\":12,\"trashed_documents\":3,\"max_documents_per_user\":2000,\"active_bytes\":102400,\"trashed_bytes\":8192,\"preferences_bytes\":512,\"total_bytes\":111104,\"max_total_storage_bytes_per_user\":104857600,\"max_revisions_per_document\":0,\"trash_retention_days\":30}" :: Maybe StorageUsageResponse)
                `shouldBe` Nothing
            (Aeson.decode "{\"active_documents\":12,\"trashed_documents\":3,\"max_documents_per_user\":2000,\"active_bytes\":102400,\"trashed_bytes\":8192,\"preferences_bytes\":512,\"total_bytes\":111104,\"max_total_storage_bytes_per_user\":104857600,\"max_revisions_per_document\":1000,\"trash_retention_days\":0}" :: Maybe StorageUsageResponse)
                `shouldBe` Nothing
            -- UpdateTrashRetentionRequest requires explicit trash_retention_days key (null allowed, missing rejected)
            let reqOn :: UpdateTrashRetentionRequest
                reqOn = UpdateTrashRetentionRequest (Just 7)
                reqOff :: UpdateTrashRetentionRequest
                reqOff = UpdateTrashRetentionRequest Nothing
            Aeson.decode (Aeson.encode reqOn) `shouldBe` Just reqOn
            Aeson.decode (Aeson.encode reqOff) `shouldBe` Just reqOff
            (Aeson.decode "{}" :: Maybe UpdateTrashRetentionRequest) `shouldBe` Nothing

            -- TrashRetentionResponse (M80 RF-API-05) roundtrip and strict JSON keys
            retDays7 <- either (fail . show) pure (validateTrashRetentionDays (Just 7))
            let retResOn :: TrashRetentionResponse
                retResOn = TrashRetentionResponse { trashRetentionDays = retDays7, purgedCount = clampNonNegativeInt 2 }
                retResOff :: TrashRetentionResponse
                retResOff = TrashRetentionResponse { trashRetentionDays = Nothing, purgedCount = zeroNonNegativeInt }
            Aeson.decode (Aeson.encode retResOn) `shouldBe` Just retResOn
            Aeson.decode (Aeson.encode retResOff) `shouldBe` Just retResOff
            (Aeson.decode "{}" :: Maybe TrashRetentionResponse) `shouldBe` Nothing
            (Aeson.decode "{\"trash_retention_days\":null,\"purged_count\":-1}" :: Maybe TrashRetentionResponse)
                `shouldBe` Nothing
            (Aeson.decode "{\"trash_retention_days\":0,\"purged_count\":0}" :: Maybe TrashRetentionResponse)
                `shouldBe` Nothing

            -- DocumentStorageUsageItem & DocumentStorageUsageListResponse (M92)
            Right sampleDocId <- pure (mkDocumentId "doc-usage-1")
            Right sampleTitle <- pure (mkDocumentTitle "Large Draft")
            Right sampleFolder <- pure (mkFolderPath "novels/ch1")
            let usageSampleTime :: UTCTime
                usageSampleTime = UTCTime (fromGregorian 2026 12 30) (secondsToDiffTime 3600)
                usageItem :: DocumentStorageUsageItem
                usageItem = DocumentStorageUsageItem
                    { id           = sampleDocId
                    , title        = sampleTitle
                    , format       = FormatMarkdown
                    , folder       = Just sampleFolder
                    , deletedAt    = Nothing
                    , revision     = initialRevisionNumber
                    , updatedAt    = usageSampleTime
                    , storageBytes = clampNonNegativeInt64 65536
                    , currentBytes = clampNonNegativeInt64 1024
                    , historyBytes = clampNonNegativeInt64 64512
                    }
                usageList :: DocumentStorageUsageListResponse
                usageList = DocumentStorageUsageListResponse
                    { documents         = [usageItem]
                    , total             = clampNonNegativeInt 1
                    , totalStorageBytes = clampNonNegativeInt64 65536
                    }
                trashedRootItem :: DocumentStorageUsageItem
                trashedRootItem = DocumentStorageUsageItem
                    { id           = sampleDocId
                    , title        = emptyDocumentTitle
                    , format       = FormatPlainText
                    , folder       = Nothing
                    , deletedAt    = Just usageSampleTime
                    , revision     = initialRevisionNumber
                    , updatedAt    = usageSampleTime
                    , storageBytes = clampNonNegativeInt64 128
                    , currentBytes = clampNonNegativeInt64 128
                    , historyBytes = zeroNonNegativeInt64
                    }
            Aeson.decode (Aeson.encode usageItem) `shouldBe` Just usageItem
            Aeson.decode (Aeson.encode (Aeson.toJSON usageItem)) `shouldBe` Just usageItem
            Aeson.decode (Aeson.encode trashedRootItem) `shouldBe` Just trashedRootItem
            Aeson.decode (Aeson.encode usageList) `shouldBe` Just usageList
            Aeson.decode (Aeson.encode (Aeson.toJSON usageList)) `shouldBe` Just usageList
            (Aeson.decode "{\"id\":\"doc-1\",\"title\":\"T\",\"format\":\"markdown\",\"folder\":null,\"deleted_at\":null,\"revision\":1,\"updated_at\":\"2026-12-30T01:00:00Z\",\"storage_bytes\":-1,\"current_bytes\":0,\"history_bytes\":0}" :: Maybe DocumentStorageUsageItem)
                `shouldBe` Nothing
            (Aeson.decode "{\"id\":\"doc-1\",\"title\":\"T\",\"format\":\"markdown\",\"folder\":null,\"deleted_at\":null,\"revision\":1,\"updated_at\":\"2026-12-30T01:00:00Z\",\"storage_bytes\":10,\"current_bytes\":-1,\"history_bytes\":0}" :: Maybe DocumentStorageUsageItem)
                `shouldBe` Nothing
            (Aeson.decode "{\"id\":\"doc-1\",\"title\":\"T\",\"format\":\"markdown\",\"folder\":null,\"deleted_at\":null,\"revision\":1,\"updated_at\":\"2026-12-30T01:00:00Z\",\"storage_bytes\":10,\"current_bytes\":0,\"history_bytes\":-1}" :: Maybe DocumentStorageUsageItem)
                `shouldBe` Nothing
            (Aeson.decode "{\"documents\":[],\"total\":-1,\"total_storage_bytes\":0}" :: Maybe DocumentStorageUsageListResponse)
                `shouldBe` Nothing
            (Aeson.decode "{\"documents\":[],\"total\":0,\"total_storage_bytes\":-1}" :: Maybe DocumentStorageUsageListResponse)
                `shouldBe` Nothing

            -- DeleteTagRequest & RawDeleteTagRequest (M80 RF-API-05)
            Right delTag <- pure (mkTag "with/slash,and,comma")
            let delTagReq :: DeleteTagRequest
                delTagReq = DeleteTagRequest { tag = delTag }
            Aeson.decode (Aeson.encode delTagReq) `shouldBe` Just delTagReq
            rawDelTag <- either fail pure (Aeson.eitherDecode "{\"tag\":\"with/slash,and,comma\"}" :: Either String RawDeleteTagRequest)
            validateRawDeleteTagRequest rawDelTag `shouldBe` Right delTagReq
            rawBadDelTag <- either fail pure (Aeson.eitherDecode "{\"tag\":\"\"}" :: Either String RawDeleteTagRequest)
            case validateRawDeleteTagRequest rawBadDelTag of
                Left f  -> (fieldValidationFailureToApiError f).field `shouldBe` Just "tag"
                Right _ -> expectationFailure "Expected empty tag validation failure"

    describe "M71 Phase 2 SessionId, ActiveSessionInfo, and DeleteAccountRequest DTOs" $ do
        it "validates SessionId boundaries and maps validationErrorField to session_id" $ do
            mkSessionId "" `shouldBe` Left (AuthValError EmptySessionId)
            mkSessionId (Txt.replicate (maxSessionIdLength + 1) "a")
                `shouldBe` Left (AuthValError (SessionIdTooLong (maxSessionIdLength + 1) maxSessionIdLength))
            mkSessionId "bad/id" `shouldBe` Left (AuthValError (InvalidSessionIdChar "bad/id"))
            mkSessionId "bad id" `shouldBe` Left (AuthValError (InvalidSessionIdChar "bad id"))
            validationErrorField (AuthValError EmptySessionId) `shouldBe` "session_id"
            validationErrorField (AuthValError (SessionIdTooLong 65 64)) `shouldBe` "session_id"
            validationErrorField (AuthValError (InvalidSessionIdChar "bad/id")) `shouldBe` "session_id"
            sid <- either (fail . show) pure (mkSessionId "8f14e45f-ea9a-4a51-9a8d-7d972c3c0e11")
            toText sid `shouldBe` "8f14e45f-ea9a-4a51-9a8d-7d972c3c0e11"
            Aeson.decode (Aeson.encode sid) `shouldBe` Just sid

        it "round-trips ActiveSessionListResponse and redacts DeleteAccountRequest password in Show" $ do
            sid <- either (fail . show) pure (mkSessionId "sess_01-AB")
            pw  <- either (fail . show) pure (mkPassword "super-secret-delete-pw")
            let ts0 :: UTCTime
                ts0 = UTCTime (fromGregorian 2026 12 14) (secondsToDiffTime 100)
                ts1 :: UTCTime
                ts1 = UTCTime (fromGregorian 2026 12 14) (secondsToDiffTime 500)
                ts2 :: UTCTime
                ts2 = UTCTime (fromGregorian 2026 12 21) (secondsToDiffTime 500)
                info :: ActiveSessionInfo
                info = ActiveSessionInfo
                    { sessionId        = sid
                    , createdAt        = ts0
                    , lastAccessedAt   = ts1
                    , expiresAt        = ts2
                    , userAgentSummary = Just "Chrome on macOS"
                    , createdIp        = Just "203.0.113.10"
                    , lastSeenIp       = Just "203.0.113.11"
                    , isCurrent        = True
                    }
                listResp :: ActiveSessionListResponse
                listResp = ActiveSessionListResponse { sessions = [info] }
                delReq :: DeleteAccountRequest
                delReq = DeleteAccountRequest { currentPassword = pw }
            Aeson.decode (Aeson.encode listResp) `shouldBe` Just listResp
            Aeson.decode (Aeson.encode delReq) `shouldBe` Just delReq
            Txt.pack (show delReq) `shouldSatisfy` (not . Txt.isInfixOf "super-secret-delete-pw")
            Txt.pack (show delReq) `shouldSatisfy` Txt.isInfixOf "<redacted>"

    describe "M77 Phase 3 (RF-API-01/02/04): ApiErrorReason, Raw 2-stage DTOs, WorkspaceBootstrap & BatchFetch" $ do
        it "roundtrips every ApiErrorReason and keeps ApiError FromJSON forward-compatible with unknown reasons" $ do
            let allReasons :: [ApiErrorReason]
                allReasons = [minBound .. maxBound]
            length allReasons `shouldBe` 21
            mapM_
                (\ r -> do
                    parseApiErrorReason (toText r) `shouldBe` Right r
                    Aeson.decode (Aeson.encode r) `shouldBe` Just r
                )
                allReasons
            parseApiErrorReason "unknown_future_reason" `shouldSatisfy` isLeft
            let errWithReason :: ApiError
                errWithReason = mkApiErrorWithReason ErrConflict ReasonDocumentInTrash "in trash" (Just "deleted_at")
            Aeson.decode (Aeson.encode errWithReason) `shouldBe` Just errWithReason
            let errNoReason :: ApiError
                errNoReason = mkApiError ErrNotFound "not found" Nothing
            Aeson.toJSON errNoReason `shouldBe` Aeson.object
                [ "error"   Aeson..= ("not_found" :: Text)
                , "message" Aeson..= ("not found" :: Text)
                ]
            -- Forward compatibility: unknown future reason degrades cleanly to Nothing
            let futureJson = "{\"error\":\"conflict\",\"reason\":\"future_new_reason\",\"message\":\"future\",\"field\":\"x\"}"
            Aeson.decode futureJson `shouldBe` Just ApiError
                { code    = ErrConflict
                , reason  = Nothing
                , message = "future"
                , field   = Just "x"
                }

        it "reports exact ApiError.field via 2-stage Raw*Request validation across domain errors" $ do
            -- Invalid format in RawCreateDocumentRequest -> field = "format"
            rawCreateBadFmt <- either fail pure (Aeson.eitherDecode "{\"title\":\"ok\",\"body\":\"\",\"format\":\"rtf\",\"tags\":[]}" :: Either String RawCreateDocumentRequest)
            case validateRawCreateDocumentRequest rawCreateBadFmt of
                Left f  -> (fieldValidationFailureToApiError f).field `shouldBe` Just "format"
                Right _ -> expectationFailure "Expected format validation failure"
            -- Invalid base_revision (0) in RawUpdateDocumentRequest -> field = "base_revision"
            rawUpdBadRev <- either fail pure (Aeson.eitherDecode "{\"title\":\"ok\",\"body\":\"\",\"format\":\"markdown\",\"tags\":[],\"base_revision\":0}" :: Either String RawUpdateDocumentRequest)
            case validateRawUpdateDocumentRequest rawUpdBadRev of
                Left f  -> (fieldValidationFailureToApiError f).field `shouldBe` Just "base_revision"
                Right _ -> expectationFailure "Expected base_revision validation failure"
            -- Invalid username in RawRegisterRequest -> field = "username"
            rawRegBadUser <- either fail pure (Aeson.eitherDecode "{\"username\":\"a\",\"password\":\"valid-password-123\"}" :: Either String RawRegisterRequest)
            case validateRawRegisterRequest rawRegBadUser of
                Left f  -> (fieldValidationFailureToApiError f).field `shouldBe` Just "username"
                Right _ -> expectationFailure "Expected username validation failure"
            -- Conflicting passcode + clear_passcode in RawUpsertDocumentShareRequest -> field = "passcode"
            let sampleNow :: UTCTime
                sampleNow = UTCTime (fromGregorian 2026 12 20) (secondsToDiffTime 0)
            rawShareConflict <- either fail pure (Aeson.eitherDecode "{\"passcode\":\"secret123\",\"clear_passcode\":true}" :: Either String RawUpsertDocumentShareRequest)
            case validateRawUpsertDocumentShareRequest sampleNow rawShareConflict of
                Left f  -> (fieldValidationFailureToApiError f).field `shouldBe` Just "clear_passcode"
                Right _ -> expectationFailure "Expected passcode clear conflict"
            -- Invalid batch action in RawDocumentBatchRequest -> field = "action"
            rawBatchBadAct <- either fail pure (Aeson.eitherDecode "{\"document_ids\":[\"doc-1\"],\"action\":\"explode\"}" :: Either String RawDocumentBatchRequest)
            case validateRawDocumentBatchRequest rawBatchBadAct of
                Left f  -> (fieldValidationFailureToApiError f).field `shouldBe` Just "action"
                Right _ -> expectationFailure "Expected action validation failure"
            -- Empty document_ids in RawBatchFetchDocumentsRequest -> field = "document_ids"
            rawFetchEmpty <- either fail pure (Aeson.eitherDecode "{\"document_ids\":[]}" :: Either String RawBatchFetchDocumentsRequest)
            case validateRawBatchFetchDocumentsRequest rawFetchEmpty of
                Left f  -> (fieldValidationFailureToApiError f).field `shouldBe` Just "document_ids"
                Right _ -> expectationFailure "Expected empty document_ids validation failure"
            -- RawUpsertTemplateRequest & RawSavedSearch use unprefixed record fields while preserving JSON wire keys
            rawTpl <- either fail pure (Aeson.eitherDecodeStrict (TxtEnc.encodeUtf8 "{\"name\":\"日報\",\"title_template\":\"{{date}}\",\"body_template\":\"本文\",\"format\":\"markdown\",\"folder\":\"daily\",\"tags\":[\"log\"]}") :: Either String RawUpsertTemplateRequest)
            rawTpl.name `shouldBe` "日報"
            rawTpl.titleTemplate `shouldBe` "{{date}}"
            rawTpl.bodyTemplate `shouldBe` "本文"
            rawTpl.format `shouldBe` "markdown"
            rawTpl.folder `shouldBe` Just "daily"
            rawTpl.tags `shouldBe` ["log"]
            case validateRawUpsertTemplateRequest rawTpl of
                Left f   -> expectationFailure ("Expected valid RawUpsertTemplateRequest, got: " <> show f)
                Right ok -> toText ok.name `shouldBe` "日報"
            rawPrefs <- either fail pure (Aeson.eitherDecodeStrict (TxtEnc.encodeUtf8 "{\"preferences\":{\"saved_searches\":[{\"id\":\"ss-1\",\"name\":\"検索\",\"query\":\"小説\",\"tags\":[\"t1\"],\"tag_mode\":\"or\",\"untagged\":false,\"folder\":\"novel\",\"unfoldered\":false,\"include_subfolders\":true,\"format\":\"markdown\",\"pinned\":true,\"sort\":\"title_asc\"}]}}") :: Either String RawUpdateUserPreferencesRequest)
            case rawPrefs.preferences.savedSearches of
                [rawSs] -> do
                    rawSs.id `shouldBe` "ss-1"
                    rawSs.name `shouldBe` "検索"
                    rawSs.query `shouldBe` "小説"
                    rawSs.tags `shouldBe` ["t1"]
                    rawSs.tagMode `shouldBe` "or"
                    rawSs.untagged `shouldBe` False
                    rawSs.folder `shouldBe` Just "novel"
                    rawSs.unfoldered `shouldBe` False
                    rawSs.includeSub `shouldBe` True
                    rawSs.format `shouldBe` Just "markdown"
                    rawSs.pinned `shouldBe` True
                    rawSs.sort `shouldBe` Just "title_asc"
                other -> expectationFailure ("Expected 1 RawSavedSearch, got: " <> show other)
            case validateRawUpdateUserPreferencesRequest rawPrefs of
                Left f -> expectationFailure ("Expected valid RawUpdateUserPreferencesRequest, got: " <> show f)
                Right (updReq, _, _) ->
                    case updReq.preferences.savedSearches of
                        [ss] -> do
                            ss.id `shouldBe` "ss-1"
                            ss.name `shouldBe` "検索"
                        other -> expectationFailure ("Expected 1 validated SavedSearch, got: " <> show other)

        it "parses BootstrapSection include lists, roundtrips WorkspaceBootstrapResponse, and validates BatchFetchDocumentsRequest" $ do
            parseBootstrapIncludeParam "documents,tags,folders"
                `shouldBe` Right (Set.fromList [BootstrapDocuments, BootstrapTags, BootstrapFolders])
            parseBootstrapIncludeParam "" `shouldSatisfy` isLeft
            parseBootstrapIncludeParam "documents,bogus" `shouldSatisfy` isLeft
            Set.size allBootstrapSections `shouldBe` 7
            let partialResp :: WorkspaceBootstrapResponse
                partialResp = emptyWorkspaceBootstrapResponse
                    { tags    = Just emptyTagListResponse
                    , folders = Just emptyFolderListResponse
                    }
            Aeson.decode (Aeson.encode partialResp) `shouldBe` Just partialResp
            Aeson.toJSON emptyWorkspaceBootstrapResponse `shouldBe` Aeson.object []

            Right d1 <- pure (mkDocumentId "doc-bf-1")
            Right d2 <- pure (mkDocumentId "doc-bf-2")
            validateBatchFetchDocumentsRequest (BatchFetchDocumentsRequest [d1, d2, d1])
                `shouldBe` Right (BatchFetchDocumentsRequest [d1, d2])
            validateBatchFetchDocumentsRequest (BatchFetchDocumentsRequest []) `shouldSatisfy` isLeft
            tooManyIds <- either (fail . show) pure $
                traverse (\ i -> mkDocumentId ("doc-bf-" <> Txt.pack (show i))) ([1 .. 51] :: [Int])
            validateBatchFetchDocumentsRequest (BatchFetchDocumentsRequest tooManyIds) `shouldSatisfy` isLeft

        it "QuickCheck: mkListCursor accepts iff non-empty, bounded, and URL-safe ASCII" $
            property $ \ (rawStr :: String) ->
                let txt :: Text
                    txt = Txt.pack rawStr
                    isUrlSafe :: Char -> Bool
                    isUrlSafe ch = (isAscii ch && isAlphaNum ch) || ch == '-' || ch == '_'
                    expectedOk :: Bool
                    expectedOk =
                        not (Txt.null txt)
                            && Txt.length txt <= maxListCursorLength
                            && Txt.all isUrlSafe txt
                in  case mkListCursor txt of
                        Right cur -> expectedOk && listCursorValue cur == txt
                        Left _    -> not expectedOk

