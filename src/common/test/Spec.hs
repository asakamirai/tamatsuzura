{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module Main
    ( main
    ) where

import qualified Data.Aeson                    as Aeson
import qualified Data.Char                     as Char
import           Data.Either                   (fromRight, isLeft)
import qualified Data.List.NonEmpty            as NE
import qualified Data.Map.Strict               as Map
import           Data.Maybe                    (isJust, isNothing)
import qualified Data.Set                      as Set
import           Data.Text                     (Text)
import qualified Data.Text                     as Txt
import           Data.Time.Calendar            (fromGregorian)
import           Data.Time.Clock               (UTCTime(..), secondsToDiffTime)
import           TamaTsuzura.Common.Api
    ( ApiError(..)
    , ApiErrorCode(..)
    , CreateDocumentRequest(..)
    , DeleteFolderRequest(..)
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
    , RenameFolderRequest(..)
    , RenameTagRequest(..)
    , SystemVersionInfo(..)
    , SearchQuery
    , TagCountEntry(..)
    , TagFilter(..)
    , TagFilterMode(..)
    , TagListResponse(..)
    , TagMutationResponse(..)
    , UpdateDocumentPinRequest(..)
    , UpdateDocumentRequest(..)
    , defaultCreateDocumentRequest
    , defaultDocumentListQuery
    , defaultDocumentSortOrder
    , emptyFolderListResponse
    , emptySystemVersionInfo
    , emptyTagListResponse
    , healthOk
    , isDescendantFolderPath
    , listLimitValue
    , listOffsetValue
    , matchesDocumentStatus
    , matchesTagFilter
    , mkListLimit
    , mkListOffset
    , mkSearchQuery
    , mkSimpleFolderListResponse
    , mkSimpleTagListResponse
    , parseApiErrorCode
    , parseDocumentSortOrder
    , parseDocumentStatusFilter
    , parseFolderDeleteMode
    , parseTagFilterMode
    , validateCreateDocumentRequest
    , validateDocumentBatchRequest
    , validateRenameFolderRequest
    , validateRenameTagRequest
    , validateUpdateDocumentRequest
    , validationErrorToApiError
    )
import           TamaTsuzura.Common.Auth
    ( ActiveSessionInfo(..)
    , ActiveSessionListResponse(..)
    , AuthSessionResponse(..)
    , ChangePasswordRequest(..)
    , CsrfToken
    , DeleteAccountRequest(..)
    , DisplayName
    , LoginRequest(..)
    , Password
    , RegisterRequest(..)
    , RevokeSessionsResponse(..)
    , StorageUsageResponse(..)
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
import           TamaTsuzura.Common.Display
    ( EditorContentWidth(..)
    , EditorFontFamily(..)
    , EditorFontSize(..)
    , EditorLineHeight(..)
    , PreviewWritingDirection(..)
    , ResolvedLocale(..)
    , ThemeMode(..)
    , UiLocale(..)
    , localeCode
    , parseBrowserLocale
    , resolveUiLocale
    )
import           TamaTsuzura.Common.ExtensionKey
    ( CommandId(..)
    , ExtensionCommandKey(..)
    , ExtensionId(..)
    , parseExtensionCommandKey
    )
import           TamaTsuzura.Common.Macro
    ( MacroMarkdownAction(..)
    , MacroSearchSnapshot(..)
    , MacroSlot(..)
    , MacroSlotId(..)
    , MacroStep(..)
    , MacroStore(..)
    , defaultMacroStore
    , encodeMacroStoreValue
    , maxMacroNameLength
    , parseMacroStoreValue
    , quickSlotId
    , sanitizeMacroStore
    , validateMacroStore
    )
import           TamaTsuzura.Common.Myers
    ( MyersConfig(..)
    , MyersEdit(..)
    , computeMyersDiffFallback
    , computeMyersDiffStrict
    , defaultLineMyersConfig
    , normalizeMyersBlocks
    )
import           TamaTsuzura.Common.DocLink
    ( BacklinkItem(..)
    , BacklinksResponse(..)
    , ExtractedDocLink(..)
    , ParsedWikiLink(..)
    , extractDocumentLinksWithSnippets
    , extractInternalDocumentIdFromUrl
    , maxBacklinkSnippetChars
    , maxExtractedLinksPerDocument
    , normalizeDocLinkTitle
    , parseWikiLinkAt
    )
import           TamaTsuzura.Common.Diff
    ( DiffError(..)
    , DiffHunk(..)
    , DiffLine(..)
    , DiffLineKind(..)
    , ParsedDiff(..)
    , UnifiedDiff(..)
    , applyParsedDiff
    , applyUnifiedDiff
    , applyUnifiedDiffReverse
    , countParsedDiffLines
    , countUnifiedDiffLines
    , defaultContextLines
    , emptyUnifiedDiff
    , generateDiff
    , generateDiffFromLinesWithContext
    , generateDiffWithContext
    , generateUnifiedDiff
    , generateUnifiedDiffWithContext
    , parseUnifiedDiff
    , renderUnifiedDiff
    , reverseParsedDiff
    , reverseUnifiedDiff
    , splitTextLines
    )
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentBody(..)
    , DocumentFormat(..)
    , DocumentId
    , DocumentLifecycle(..)
    , DocumentSummary(..)
    , DocumentTitle
    , FolderPath
    , RevisionNumber
    , Tag
    , TagSet
    , defaultDocumentFormat
    , documentBodyByteLength
    , emptyDocumentBody
    , emptyDocumentTitle
    , emptyTagSet
    , folderParent
    , folderSegments
    , initialRevisionNumber
    , isFolderPrefixOf
    , isSummaryTrashed
    , isTrashed
    , lifecycleFromFlags
    , memberTag
    , mkDocumentBody
    , mkDocumentId
    , mkDocumentTitle
    , mkFolderPath
    , mkRevisionNumber
    , mkTag
    , mkTagSet
    , mkTagSetFromTexts
    , nextRevisionNumber
    , parseDocumentFormat
    , revisionNumberValue
    , tagSetSize
    , tagSetToList
    , toDocumentSummary
    , withDocumentSummary
    )
import           TamaTsuzura.Common.InlineDiff
    ( ConflictInlineView(..)
    , DiffSideCell(..)
    , InlineDiffResult(..)
    , InlineSegment(..)
    , InlineSegmentKind(..)
    , SideBySideChangePair(..)
    , SideBySideDisplayRow(..)
    , SideBySideHunkView(..)
    , UnifiedHunkView(..)
    , buildSideBySideDiffView
    , buildUnifiedDiffView
    , computeConflictInline
    , computeInlineDiff
    , inlineLinePlainText
    , maxConflictInlineLines
    , maxInlineHalfDistance
    , maxInlineLineChars
    , maxInlinePairsPerDiff
    , tokenizeInline
    )
import           TamaTsuzura.Common.Merge
    ( ConflictBlock(..)
    , ConflictChoice(..)
    , ConflictMarkerLabels(..)
    , MergeOutcome(..)
    , MergeRegion(..)
    , defaultConflictMarkerLabels
    , mergeThreeWay
    , renderMergedText
    , resolveConflictBlock
    , resolveMergeOutcome
    , splitLinesPreserveNewlines
    )
import           TamaTsuzura.Common.Quantity
    ( ConflictIndex
    , NonNegativeInt
    , NonNegativeInt64
    , PositiveInt
    , PositiveInt64
    , TrashRetentionDays
    , WritingGoal
    , clampNonNegativeInt
    , clampNonNegativeInt64
    , conflictIndexValue
    , maxWritingGoalChars
    , minWritingGoalChars
    , mkConflictIndex
    , mkNonNegativeInt
    , mkNonNegativeInt64
    , mkPositiveInt
    , mkPositiveInt64
    , mkTrashRetentionDays
    , mkWritingGoal
    , nextConflictIndex
    , nonNegativeInt64Value
    , nonNegativeIntValue
    , onePositiveInt
    , positiveInt64Value
    , positiveIntValue
    , trashRetentionDaysValue
    , writingGoalValue
    , zeroConflictIndex
    , zeroNonNegativeInt
    , zeroNonNegativeInt64
    )
import           TamaTsuzura.Common.Search
    ( ParsedSearchQuery(..)
    , SearchMatchInfo(..)
    , SearchTerm
    , canUseFts5Trigram
    , computeSearchMatchInfo
    , escapeFts5Phrase
    , isSearchWhitespace
    , matchesSearchFields
    , matchesSearchSummaryFields
    , maxSearchMatchCountCap
    , maxSearchTerms
    , minFts5TrigramChars
    , mkSearchTerm
    , normalizeSearchText
    , parseSearchQueryText
    , searchTermNormalized
    , searchTermRaw
    , splitSnippetHighlights
    )
import           TamaTsuzura.Common.Preferences
    ( BatchUpsertCursorsRequest(..)
    , BatchUpsertCursorsResponse(..)
    , CursorPositionsResponse(..)
    , SavedSearch(..)
    , SyncedCursorPosition(..)
    , SyncedDisplaySettings(..)
    , UpdateUserPreferencesRequest(..)
    , UserPreferencesPayload(..)
    , UserPreferencesResponse(..)
    , defaultSyncedDisplaySettings
    , emptyUserPreferencesPayload
    , encodeUserPreferencesCanonicalText
    , maxCursorSyncBatchSize
    , maxEnabledExtensionsCount
    , maxMacroSlotsCount
    , maxQuickBarCommandsCount
    , maxSaveHookCommandsCount
    , maxSavedSearchesCount
    , maxUserPreferencesBytes
    , maxWritingGoalsCount
    , mergeSyncedDisplaySettings
    , mergeUserPreferencesPayload
    , validateBatchUpsertCursorsRequest
    , validateUpdateUserPreferencesRequest
    , validateUserPreferencesPayload
    , validateUserPreferencesPayloadV
    )
import           TamaTsuzura.Common.Revision
    ( ContentHash
    , RestoreRevisionRequest(..)
    , RevisionCompareResponse(..)
    , RevisionDetail(..)
    , RevisionId
    , RevisionListResponse(..)
    , RevisionSummary(..)
    , UpdateRevisionMetadataRequest(..)
    , defaultRestoreRevisionRequest
    , mkContentHash
    , mkOptionalRevisionNote
    , mkOptionalSnapshotLabel
    , mkRevisionId
    , mkRevisionNote
    , mkSnapshotLabel
    , revisionContentCanonicalText
    , toRevisionSummary
    )
import           TamaTsuzura.Common.Share
    ( DocumentShareInfo(..)
    , DocumentShareStatusResponse(..)
    , PublicSharedDocument(..)
    , PublicSharedDocumentResponse(..)
    , SharePasscodeUpdate(..)
    , UnlockSharedDocumentRequest(..)
    , UpsertDocumentShareRequest(..)
    , ValidatedUpsertDocumentShareRequest(..)
    , mkSharePasscode
    , mkShareToken
    , unsafeSharePasscodeText
    , validateNewSharePasscode
    , validateUpsertDocumentShareRequest
    , validatedSharePasscode
    )
import           TamaTsuzura.Common.Template
    ( DocumentTemplate(..)
    , TemplateListResponse(..)
    , UpsertTemplateRequest(..)
    , applyTemplateToCreateRequest
    , emptyTemplateBody
    , emptyTemplateTitlePattern
    , expandTemplateVariables
    , hasTitlePlaceholder
    , mkTemplateBody
    , mkTemplateId
    , mkTemplateName
    , mkTemplateTitlePattern
    )
import           TamaTsuzura.Common.Ruby
    ( BoutenConvertMode(..)
    , MatchOutcome(..)
    , RubyConvertOptions(..)
    , RubyStyle(..)
    , defaultRubyConvertOptions
    , formatBoutenToken
    , formatRubyToken
    , isRubyKanjiChar
    , matchAozoraEscapeAt
    , matchBoutenAt
    , matchBraceRubyAt
    , matchExplicitAozoraRubyAt
    , matchKanjiShorthandRubyAt
    , normalizeRubyText
    , normalizeRubyTextInUtf16Range
    , stripRubyText
    , stripRubyTextInUtf16Range
    )
import           TamaTsuzura.Common.Markdown.Frontmatter
    ( parseYamlScalar
    , renderYamlDoubleQuoted
    , splitLeadingFrontmatter
    )
import           TamaTsuzura.Common.Markdown.Inline
    ( hasUnclosedBacktick
    )
import           TamaTsuzura.Common.Text
    ( ToText(..)
    , assignUniqueSlug
    , headingAnchorPrefix
    , slugifyHeading
    , stripInlineMarkdownForSlug
    , toHeadingAnchorId
    )
import           TamaTsuzura.Common.Validation
    ( AuthValidationError(..)
    , DocumentValidationError(..)
    , PreferencesValidationError(..)
    , QueryValidationError(..)
    , RevisionValidationError(..)
    , ShareValidationError(..)
    , TemplateValidationError(..)
    , ValidationError(..)
    , contentHashHexLength
    , defaultListLimit
    , maxBatchDocumentIds
    , maxCsrfTokenLength
    , maxDisplayNameLength
    , maxDocumentBodyBytes
    , maxDocumentIdLength
    , maxDocumentTitleLength
    , maxSessionIdLength
    , maxFolderDepth
    , maxFolderPathLength
    , maxListLimit
    , maxPasswordBytes
    , maxRevisionIdLength
    , maxRevisionNoteLength
    , maxSharePasscodeBytes
    , maxShareTokenLength
    , maxSnapshotLabelLength
    , maxSearchQueryLength
    , maxTagLength
    , maxTagsPerDocument
    , maxTrashRetentionDays
    , maxUserIdLength
    , maxUsernameLength
    , minCsrfTokenLength
    , minListLimit
    , minPasswordLength
    , minRevisionNumber
    , minSharePasscodeLength
    , minShareTokenLength
    , minTrashRetentionDays
    , minUsernameLength
    , validationErrorField
    )
import           Test.Hspec                    (Expectation, Spec, describe, expectationFailure, hspec, it, shouldBe, shouldSatisfy)
import           Test.QuickCheck               (Gen, arbitrary, chooseInt, counterexample, elements, forAll, listOf, listOf1, oneof, property, sublistOf, vectorOf, withMaxSuccess)

main :: IO ()
main = hspec spec

sampleTime :: UTCTime
sampleTime = UTCTime (fromGregorian 2026 11 20) (secondsToDiffTime 18000)

sampleLaterTime :: UTCTime
sampleLaterTime = UTCTime (fromGregorian 2026 11 20) (secondsToDiffTime 21600)

genValidTagText :: Gen Text
genValidTagText = do
    len <- chooseInt (1, 16)
    chars <- vectorOf len (elements tagAlphabet)
    pure (Txt.pack chars)
  where
    tagAlphabet :: [Char]
    tagAlphabet = ['a' .. 'z'] <> ['0' .. '9'] <> ['-', '_', 'あ', '漢']

genValidTagList :: Gen [Text]
genValidTagList = do
    count <- chooseInt (0, maxTagsPerDocument)
    vectorOf count genValidTagText

genValidFolderSegments :: Gen [Text]
genValidFolderSegments = do
    depth <- chooseInt (1, maxFolderDepth)
    vectorOf depth genSegment
  where
    segAlphabet :: [Char]
    segAlphabet = ['a' .. 'z'] <> ['0' .. '9'] <> ['-', '_', '日', '記']

    genSegment :: Gen Text
    genSegment = do
        chars <- listOf1 (elements segAlphabet)
        pure (Txt.take 16 (Txt.pack chars))

genValidUsernameText :: Gen Text
genValidUsernameText = do
    hd <- elements (['a' .. 'z'] <> ['A' .. 'Z'] <> ['0' .. '9'])
    restLen <- chooseInt (minUsernameLength - 1, maxUsernameLength - 1)
    rest <- vectorOf restLen (elements (['a' .. 'z'] <> ['A' .. 'Z'] <> ['0' .. '9'] <> ['_', '-']))
    pure (Txt.pack (hd : rest))

-- | 差分アルゴリズム検証用の多様なテキスト生成器。
-- 空行・重複行・日本語マルチバイト・CRLF・@\\ No newline at end of file@ 文字列・末尾改行有無を網羅する。
genDiffText :: Gen Text
genDiffText = do
    lineList <- listOf genLine
    hasTrailingNewline <- elements [True, False]
    pure $ case lineList of
        [] -> ""
        _  ->
            let joined :: Text
                joined = Txt.intercalate "\n" lineList
            in  if hasTrailingNewline then joined <> "\n" else joined
  where
    genLine :: Gen Text
    genLine = elements
        [ ""
        , "alpha"
        , "beta"
        , "gamma"
        , "delta"
        , "日本語の行"
        , "line with \r"
        , "\\ No newline at end of file"
        , "@@ -1,2 +1,2 @@"
        , "+plus-prefixed"
        , "-minus-prefixed"
        , " space-prefixed"
        ]

isStrictlyAscending :: Ord a => [a] -> Bool
isStrictlyAscending []             = True
isStrictlyAscending [_]            = True
isStrictlyAscending (x : y : rest) = x < y && isStrictlyAscending (y : rest)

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

    describe "DocumentId validation and JSON" $ do
        it "accepts UUIDs and URL-safe ASCII identifiers up to max length" $ do
            fmap toText (mkDocumentId "550e8400-e29b-41d4-a716-446655440000")
                `shouldBe` Right "550e8400-e29b-41d4-a716-446655440000"
            let maxId :: Text
                maxId = Txt.replicate maxDocumentIdLength "a"
            fmap toText (mkDocumentId maxId) `shouldBe` Right maxId

        it "rejects empty, overly long, or non-URL-safe IDs" $ do
            mkDocumentId "" `shouldBe` Left (DocumentValError EmptyDocumentId)
            mkDocumentId (Txt.replicate (maxDocumentIdLength + 1) "a")
                `shouldBe` Left (DocumentValError (DocumentIdTooLong (maxDocumentIdLength + 1) maxDocumentIdLength))
            mkDocumentId "bad/id" `shouldBe` Left (DocumentValError (InvalidDocumentIdChar "bad/id"))
            mkDocumentId "bad id" `shouldBe` Left (DocumentValError (InvalidDocumentIdChar "bad id"))
            mkDocumentId "日本語" `shouldBe` Left (DocumentValError (InvalidDocumentIdChar "日本語"))

        it "roundtrips valid DocumentId and rejects invalid JSON" $ do
            case mkDocumentId "doc_01-abc" of
                Left err    -> expectationFailure ("Expected valid DocumentId, got: " <> show err)
                Right docId -> Aeson.decode (Aeson.encode docId) `shouldBe` Just docId
            (Aeson.decode "\"bad/id\"" :: Maybe DocumentId) `shouldBe` Nothing

    describe "DocumentTitle validation and JSON" $ do
        it "allows empty and whitespace-only titles by normalizing to emptyDocumentTitle" $ do
            mkDocumentTitle "" `shouldBe` Right emptyDocumentTitle
            mkDocumentTitle "   " `shouldBe` Right emptyDocumentTitle
            fmap toText (mkDocumentTitle "  日記メモ  ") `shouldBe` Right "日記メモ"

        it "enforces maximum length and rejects control characters" $ do
            let maxTitle :: Text
                maxTitle = Txt.replicate maxDocumentTitleLength "あ"
            fmap toText (mkDocumentTitle maxTitle) `shouldBe` Right maxTitle
            mkDocumentTitle (Txt.replicate (maxDocumentTitleLength + 1) "あ")
                `shouldBe` Left (DocumentValError (TitleTooLong (maxDocumentTitleLength + 1) maxDocumentTitleLength))
            mkDocumentTitle "line1\nline2" `shouldBe` Left (DocumentValError TitleContainsControlChar)
            mkDocumentTitle "tab\there" `shouldBe` Left (DocumentValError TitleContainsControlChar)
            mkDocumentTitle "nul\0byte" `shouldBe` Left (DocumentValError TitleContainsControlChar)

        it "roundtrips arbitrary valid titles through JSON" $
            property $ \ str ->
                let clean :: Text
                    clean = Txt.take maxDocumentTitleLength (Txt.filter (not . Char.isControl) (Txt.pack str))
                in  case mkDocumentTitle clean of
                        Left _      -> False
                        Right title -> Aeson.decode (Aeson.encode title) == Just title

        it "rejects control characters during JSON decoding" $
            (Aeson.decode "\"hello\\nworld\"" :: Maybe DocumentTitle) `shouldBe` Nothing

    describe "DocumentBody validation and UTF-8 size" $ do
        it "measures UTF-8 byte length accurately for multibyte text" $ do
            documentBodyByteLength (DocumentBody "abc") `shouldBe` 3
            documentBodyByteLength (DocumentBody "あいう") `shouldBe` 9

        it "accepts body at exact maxDocumentBodyBytes and rejects ASCII and multibyte overflows" $ do
            let exactBody :: Text
                exactBody = Txt.replicate maxDocumentBodyBytes "a"
                overAsciiBody :: Text
                overAsciiBody = exactBody <> "a"
                multibyteCount :: Int
                multibyteCount = (maxDocumentBodyBytes `div` 3) + 1
                overMultibyteBody :: Text
                overMultibyteBody = Txt.replicate multibyteCount "あ"
            fmap documentBodyByteLength (mkDocumentBody exactBody) `shouldBe` Right maxDocumentBodyBytes
            mkDocumentBody overAsciiBody
                `shouldBe` Left (DocumentValError (BodyTooLarge (maxDocumentBodyBytes + 1) maxDocumentBodyBytes))
            mkDocumentBody overMultibyteBody
                `shouldBe` Left (DocumentValError (BodyTooLarge (multibyteCount * 3) maxDocumentBodyBytes))

        it "preserves arbitrary UTF-8 string content via ToText" $
            property $ \ str ->
                let txt :: Text
                    txt = Txt.pack str
                in  toText (DocumentBody txt) == txt

    describe "DocumentFormat" $ do
        it "defaults to FormatMarkdown and roundtrips all enum values through text and JSON" $ do
            defaultDocumentFormat `shouldBe` FormatMarkdown
            let allFormats :: [DocumentFormat]
                allFormats = [minBound .. maxBound]
            map (parseDocumentFormat . toText) allFormats `shouldBe` map Right allFormats
            map (Aeson.decode . Aeson.encode) allFormats `shouldBe` map Just allFormats

        it "rejects unknown format names" $ do
            parseDocumentFormat "html" `shouldBe` Left (DocumentValError (InvalidDocumentFormat "html"))
            (Aeson.decode "\"html\"" :: Maybe DocumentFormat) `shouldBe` Nothing

    describe "Tag and TagSet" $ do
        it "validates and trims tags while rejecting empty, control chars, and overly long tags" $ do
            fmap toText (mkTag "  仕事  ") `shouldBe` Right "仕事"
            mkTag "" `shouldBe` Left (DocumentValError EmptyTag)
            mkTag "   " `shouldBe` Left (DocumentValError EmptyTag)
            mkTag "a\nb" `shouldBe` Left (DocumentValError (TagContainsControlChar "a\nb"))
            let maxTag :: Text
                maxTag = Txt.replicate maxTagLength "t"
            fmap toText (mkTag maxTag) `shouldBe` Right maxTag
            mkTag (Txt.replicate (maxTagLength + 1) "t")
                `shouldBe` Left (DocumentValError (TagTooLong (maxTagLength + 1) maxTagLength))

        it "deduplicates, sorts canonically, and enforces maxTagsPerDocument on raw input length" $ do
            case mkTagSetFromTexts ["beta", "alpha", "beta"] of
                Left err     -> expectationFailure ("Expected valid TagSet, got: " <> show err)
                Right tagSet -> do
                    map toText (tagSetToList tagSet) `shouldBe` ["alpha", "beta"]
                    tagSetSize tagSet `shouldBe` 2
                    case mkTag "alpha" of
                        Left err  -> expectationFailure ("Expected valid Tag, got: " <> show err)
                        Right tag -> memberTag tag tagSet `shouldBe` True
            let exactTagTexts :: [Text]
                exactTagTexts = map (\ n -> "tag-" <> Txt.pack (show n)) [1 .. maxTagsPerDocument]
                tooManyTagTexts :: [Text]
                tooManyTagTexts = map (\ n -> "tag-" <> Txt.pack (show n)) [1 .. maxTagsPerDocument + 1]
                tooManyDupTexts :: [Text]
                tooManyDupTexts = replicate (maxTagsPerDocument + 1) "dup"
            fmap tagSetSize (mkTagSetFromTexts exactTagTexts) `shouldBe` Right maxTagsPerDocument
            mkTagSetFromTexts tooManyTagTexts
                `shouldBe` Left (DocumentValError (TooManyTags (maxTagsPerDocument + 1) maxTagsPerDocument))
            mkTagSetFromTexts tooManyDupTexts
                `shouldBe` Left (DocumentValError (TooManyTags (maxTagsPerDocument + 1) maxTagsPerDocument))

        it "deduplicates tags during JSON decoding and rejects invalid or oversized tag arrays" $ do
            let decoded :: Maybe TagSet
                decoded = Aeson.decode "[\"b\",\"a\",\"b\"]"
            fmap (map toText . tagSetToList) decoded `shouldBe` Just ["a", "b"]
            (Aeson.decode "[\"\"]" :: Maybe TagSet) `shouldBe` Nothing
            let tooManyJson :: Maybe TagSet
                tooManyJson = Aeson.decode (Aeson.encode (replicate (maxTagsPerDocument + 1) ("dup" :: Text)))
            tooManyJson `shouldBe` Nothing

        it "satisfies deduplication, ordering, membership, and JSON roundtrip properties" $
            forAll genValidTagList $ \ rawTexts ->
                case (traverse mkTag rawTexts, mkTagSetFromTexts rawTexts) of
                    (Right tags, Right tagSet) ->
                        let sorted :: [Tag]
                            sorted = tagSetToList tagSet
                        in  isStrictlyAscending sorted
                                && tagSetSize tagSet <= length rawTexts
                                && all (`memberTag` tagSet) tags
                                && Aeson.decode (Aeson.encode tagSet) == Just tagSet
                    _ -> False

    describe "FolderPath" $ do
        it "normalizes leading/trailing slashes and computes segments, parent, and prefix" $ do
            case mkFolderPath "/work/notes/2026/" of
                Left err -> expectationFailure ("Expected valid FolderPath, got: " <> show err)
                Right fp -> do
                    toText fp `shouldBe` "work/notes/2026"
                    NE.toList (folderSegments fp) `shouldBe` ["work", "notes", "2026"]
                    fmap toText (folderParent fp) `shouldBe` Just "work/notes"
                    Aeson.decode (Aeson.encode fp) `shouldBe` Just fp

            case mkFolderPath "work" of
                Left err -> expectationFailure ("Expected valid FolderPath, got: " <> show err)
                Right fp -> folderParent fp `shouldBe` Nothing

            case (mkFolderPath "work", mkFolderPath "work/notes", mkFolderPath "workshop", mkFolderPath "a/b", mkFolderPath "a/b/c", mkFolderPath "a/bc") of
                (Right work, Right workNotes, Right workshop, Right ab, Right abc, Right abC) -> do
                    isFolderPrefixOf work work `shouldBe` True
                    isFolderPrefixOf work workNotes `shouldBe` True
                    isFolderPrefixOf work workshop `shouldBe` False
                    isFolderPrefixOf ab abc `shouldBe` True
                    isFolderPrefixOf ab abC `shouldBe` False
                _ -> expectationFailure "Expected all sample folder paths to construct successfully"

        it "rejects empty, traversal, backslash, control chars, edge whitespace, and excessive depth/length" $ do
            mkFolderPath "" `shouldBe` Left (DocumentValError EmptyFolderPath)
            mkFolderPath "/" `shouldBe` Left (DocumentValError EmptyFolderPath)
            mkFolderPath "///" `shouldBe` Left (DocumentValError EmptyFolderPath)
            mkFolderPath "work//notes" `shouldBe` Left (DocumentValError (InvalidFolderPathSegment "work//notes"))
            mkFolderPath "." `shouldBe` Left (DocumentValError (InvalidFolderPathSegment "."))
            mkFolderPath ".." `shouldBe` Left (DocumentValError (InvalidFolderPathSegment ".."))
            mkFolderPath "work/./notes" `shouldBe` Left (DocumentValError (InvalidFolderPathSegment "work/./notes"))
            mkFolderPath "work/../secret" `shouldBe` Left (DocumentValError (InvalidFolderPathSegment "work/../secret"))
            mkFolderPath "work\\notes" `shouldBe` Left (DocumentValError (InvalidFolderPathSegment "work\\notes"))
            mkFolderPath "work/\nnotes" `shouldBe` Left (DocumentValError (InvalidFolderPathSegment "work/\nnotes"))
            mkFolderPath " work/notes" `shouldBe` Left (DocumentValError (InvalidFolderPathSegment " work/notes"))
            mkFolderPath "work/notes " `shouldBe` Left (DocumentValError (InvalidFolderPathSegment "work/notes "))

            let maxDepthPath :: Text
                maxDepthPath = Txt.intercalate "/" (replicate maxFolderDepth "a")
                tooDeepPath :: Text
                tooDeepPath = Txt.intercalate "/" (replicate (maxFolderDepth + 1) "a")
            fmap toText (mkFolderPath maxDepthPath) `shouldBe` Right maxDepthPath
            mkFolderPath tooDeepPath `shouldBe` Left (DocumentValError (FolderPathTooDeep (maxFolderDepth + 1) maxFolderDepth))

            let maxLenPath :: Text
                maxLenPath = Txt.replicate maxFolderPathLength "a"
                tooLongPath :: Text
                tooLongPath = Txt.replicate (maxFolderPathLength + 1) "a"
            fmap toText (mkFolderPath maxLenPath) `shouldBe` Right maxLenPath
            mkFolderPath tooLongPath `shouldBe` Left (DocumentValError (FolderPathTooLong (maxFolderPathLength + 1) maxFolderPathLength))

        it "rejects empty string when decoding FolderPath from JSON" $
            (Aeson.decode "\"\"" :: Maybe FolderPath) `shouldBe` Nothing

        it "satisfies normalization idempotency, segment reconstruction, parent prefix, and JSON roundtrip properties" $
            forAll genValidFolderSegments $ \ segs ->
                let raw :: Text
                    raw = Txt.intercalate "/" segs
                in  case mkFolderPath raw of
                        Left _   -> False
                        Right fp ->
                            let parentValid :: Bool
                                parentValid = case folderParent fp of
                                    Nothing     -> length segs == 1
                                    Just parent -> isFolderPrefixOf parent fp && parent /= fp
                            in  mkFolderPath (toText fp) == Right fp
                                    && mkFolderPath ("/" <> toText fp <> "/") == Right fp
                                    && Txt.intercalate "/" (NE.toList (folderSegments fp)) == toText fp
                                    && parentValid
                                    && Aeson.decode (Aeson.encode fp) == Just fp

    describe "Document and DocumentSummary" $ do
        it "encodes exact OpenAPI snake_case keys and roundtrips active and trashed documents" $ do
            case (mkDocumentId "doc-1", mkDocumentTitle "朝のメモ", mkFolderPath "diary/2026", mkTagSetFromTexts ["daily", "memo"]) of
                (Right docId, Right docTitle, Right docFolder, Right docTags) -> do
                    let doc :: Document
                        doc = Document
                            { summary = DocumentSummary
                                { id        = docId
                                , title     = docTitle
                                , format    = FormatMarkdown
                                , folder    = Just docFolder
                                , tags      = docTags
                                , lifecycle = DocActive False
                                , revision  = initialRevisionNumber
                                , createdAt = sampleTime
                                , updatedAt = sampleLaterTime
                                }
                            , body = DocumentBody "# Hello\n本文です。"
                            }
                        summary :: DocumentSummary
                        summary = toDocumentSummary doc
                        pinnedDoc :: Document
                        pinnedDoc = withDocumentSummary (\ sm -> sm { lifecycle = DocActive True }) doc
                        trashedDoc :: Document
                        trashedDoc = withDocumentSummary
                            (\ sm -> sm { revision = nextRevisionNumber doc.revision, lifecycle = DocTrashed sampleLaterTime })
                            doc
                        expectedDocValue :: Aeson.Value
                        expectedDocValue = Aeson.object
                            [ "id"         Aeson..= ("doc-1" :: Text)
                            , "title"      Aeson..= ("朝のメモ" :: Text)
                            , "body"       Aeson..= ("# Hello\n本文です。" :: Text)
                            , "format"     Aeson..= ("markdown" :: Text)
                            , "folder"     Aeson..= ("diary/2026" :: Text)
                            , "tags"       Aeson..= (["daily", "memo"] :: [Text])
                            , "is_pinned"  Aeson..= False
                            , "revision"   Aeson..= (1 :: Int)
                            , "created_at" Aeson..= sampleTime
                            , "updated_at" Aeson..= sampleLaterTime
                            , "deleted_at" Aeson..= Aeson.Null
                            ]
                        expectedSummaryValue :: Aeson.Value
                        expectedSummaryValue = Aeson.object
                            [ "id"         Aeson..= ("doc-1" :: Text)
                            , "title"      Aeson..= ("朝のメモ" :: Text)
                            , "format"     Aeson..= ("markdown" :: Text)
                            , "folder"     Aeson..= ("diary/2026" :: Text)
                            , "tags"       Aeson..= (["daily", "memo"] :: [Text])
                            , "is_pinned"  Aeson..= False
                            , "revision"   Aeson..= (1 :: Int)
                            , "created_at" Aeson..= sampleTime
                            , "updated_at" Aeson..= sampleLaterTime
                            , "deleted_at" Aeson..= Aeson.Null
                            ]
                        legacyDocValueWithoutPinned :: Aeson.Value
                        legacyDocValueWithoutPinned = Aeson.object
                            [ "id"         Aeson..= ("doc-1" :: Text)
                            , "title"      Aeson..= ("朝のメモ" :: Text)
                            , "body"       Aeson..= ("# Hello\n本文です。" :: Text)
                            , "format"     Aeson..= ("markdown" :: Text)
                            , "folder"     Aeson..= ("diary/2026" :: Text)
                            , "tags"       Aeson..= (["daily", "memo"] :: [Text])
                            , "revision"   Aeson..= (1 :: Int)
                            , "created_at" Aeson..= sampleTime
                            , "updated_at" Aeson..= sampleLaterTime
                            , "deleted_at" Aeson..= Aeson.Null
                            ]
                        legacySummaryValueWithoutPinned :: Aeson.Value
                        legacySummaryValueWithoutPinned = Aeson.object
                            [ "id"         Aeson..= ("doc-1" :: Text)
                            , "title"      Aeson..= ("朝のメモ" :: Text)
                            , "format"     Aeson..= ("markdown" :: Text)
                            , "folder"     Aeson..= ("diary/2026" :: Text)
                            , "tags"       Aeson..= (["daily", "memo"] :: [Text])
                            , "revision"   Aeson..= (1 :: Int)
                            , "created_at" Aeson..= sampleTime
                            , "updated_at" Aeson..= sampleLaterTime
                            , "deleted_at" Aeson..= Aeson.Null
                            ]
                    isTrashed doc `shouldBe` False
                    isSummaryTrashed summary `shouldBe` False
                    isTrashed trashedDoc `shouldBe` True
                    isSummaryTrashed (toDocumentSummary trashedDoc) `shouldBe` True
                    (toDocumentSummary pinnedDoc).isPinned `shouldBe` True
                    Aeson.toJSON doc `shouldBe` expectedDocValue
                    Aeson.toJSON summary `shouldBe` expectedSummaryValue
                    Aeson.decode (Aeson.encode doc) `shouldBe` Just doc
                    Aeson.decode (Aeson.encode pinnedDoc) `shouldBe` Just pinnedDoc
                    Aeson.decode (Aeson.encode trashedDoc) `shouldBe` Just trashedDoc
                    Aeson.decode (Aeson.encode summary) `shouldBe` Just summary
                    Aeson.decode (Aeson.encode (toDocumentSummary pinnedDoc)) `shouldBe` Just (toDocumentSummary pinnedDoc)
                    -- Backward compatibility: pre-M51 JSON without is_pinned defaults to False
                    Aeson.decode (Aeson.encode legacyDocValueWithoutPinned) `shouldBe` Just doc
                    Aeson.decode (Aeson.encode legacySummaryValueWithoutPinned) `shouldBe` Just summary
                _ -> expectationFailure "Expected sample Document components to construct successfully"

        it "rejects Document and DocumentSummary JSON when required nullable keys are missing" $ do
            let missingKeysJson :: Aeson.Value
                missingKeysJson = Aeson.object
                    [ "id"         Aeson..= ("doc-1" :: Text)
                    , "title"      Aeson..= ("" :: Text)
                    , "body"       Aeson..= ("" :: Text)
                    , "format"     Aeson..= ("markdown" :: Text)
                    , "tags"       Aeson..= ([] :: [Text])
                    , "created_at" Aeson..= sampleTime
                    , "updated_at" Aeson..= sampleTime
                    ]
            (Aeson.decode (Aeson.encode missingKeysJson) :: Maybe Document) `shouldBe` Nothing
            (Aeson.decode (Aeson.encode missingKeysJson) :: Maybe DocumentSummary) `shouldBe` Nothing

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
                    }
            Aeson.decode (Aeson.encode emptyListRes) `shouldBe` Just emptyListRes
            -- Backward compatibility: omit empty search_matches in JSON and accept legacy JSON without search_matches
            Aeson.toJSON emptyListRes `shouldBe` Aeson.object
                [ "documents" Aeson..= ([] :: [Aeson.Value])
                , "total"     Aeson..= (0 :: Int)
                ]
            (Aeson.decode "{\"documents\":[],\"total\":0}" :: Maybe DocumentListResponse) `shouldBe` Just emptyListRes
            (Aeson.decode "{\"documents\":[],\"total\":-1}" :: Maybe DocumentListResponse) `shouldBe` Nothing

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
                    }
            Aeson.decode (Aeson.encode withMatchRes) `shouldBe` Just withMatchRes

            case (mkTag "work", mkFolderPath "projects/tamatsuzura") of
                (Right tag, Right fp) -> do
                    let tagRes :: TagListResponse
                        tagRes = TagListResponse
                            { tags      = [tag]
                            , tagCounts = [TagCountEntry { tag = tag, count = clampNonNegativeInt 4 }]
                            }
                        folderRes :: FolderListResponse
                        folderRes = FolderListResponse
                            { folders      = [fp]
                            , folderCounts = [FolderCountEntry { folder = fp, count = clampNonNegativeInt 3 }]
                            , rootCount    = clampNonNegativeInt 2
                            , totalCount   = clampNonNegativeInt 5
                            }
                    Aeson.decode (Aeson.encode tagRes) `shouldBe` Just tagRes
                    Aeson.decode (Aeson.encode emptyTagListResponse) `shouldBe` Just emptyTagListResponse
                    -- Backward compatibility: legacy JSON containing only "tags"
                    (Aeson.decode "{\"tags\":[\"work\"]}" :: Maybe TagListResponse)
                        `shouldBe` Just (mkSimpleTagListResponse [tag])
                    (Aeson.decode "{\"tags\":[],\"tag_counts\":[{\"tag\":\"work\",\"count\":-1}]}" :: Maybe TagListResponse)
                        `shouldBe` Nothing
                    Aeson.decode (Aeson.encode folderRes) `shouldBe` Just folderRes
                    Aeson.decode (Aeson.encode emptyFolderListResponse) `shouldBe` Just emptyFolderListResponse
                    -- Backward compatibility: legacy JSON containing only "folders"
                    (Aeson.decode "{\"folders\":[\"projects/tamatsuzura\"]}" :: Maybe FolderListResponse)
                        `shouldBe` Just (mkSimpleFolderListResponse [fp])
                    (Aeson.decode "{\"folders\":[],\"folder_counts\":[{\"folder\":\"work\",\"count\":-1}],\"root_count\":0,\"total_count\":0}" :: Maybe FolderListResponse)
                        `shouldBe` Nothing
                    (Aeson.decode "{\"folders\":[],\"folder_counts\":[],\"root_count\":-1,\"total_count\":0}" :: Maybe FolderListResponse)
                        `shouldBe` Nothing
                    (Aeson.decode "{\"folders\":[],\"folder_counts\":[],\"root_count\":0,\"total_count\":-1}" :: Maybe FolderListResponse)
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
                noFieldErr = ApiError
                    { code    = ErrNotFound
                    , message = "Document not found"
                    , field   = Nothing
                    }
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

    describe "TagSet direct construction" $
        it "returns emptyTagSet for empty input list" $ do
            let emptyInput :: [Tag]
                emptyInput = []
            mkTagSet emptyInput `shouldBe` Right emptyTagSet
            emptyDocumentBody `shouldBe` DocumentBody ""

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

    describe "Unified diff generation, parsing, application, and reversal" $ do
        it "returns emptyUnifiedDiff for identical texts and applies it as identity" $ do
            generateUnifiedDiff "" "" `shouldBe` emptyUnifiedDiff
            generateUnifiedDiff "hello\nworld\n" "hello\nworld\n" `shouldBe` emptyUnifiedDiff
            applyUnifiedDiff "hello\nworld\n" emptyUnifiedDiff `shouldBe` Right "hello\nworld\n"
            applyUnifiedDiffReverse "hello\nworld\n" emptyUnifiedDiff `shouldBe` Right "hello\nworld\n"

        it "handles empty-to-non-empty, non-empty-to-empty, and single-newline edge cases" $ do
            let cases :: [(Text, Text)]
                cases =
                    [ ("", "hello\n")
                    , ("hello\n", "")
                    , ("", "hello")
                    , ("hello", "")
                    , ("", "\n")
                    , ("\n", "")
                    , ("a", "a\n")
                    , ("a\n", "a")
                    , ("a\r\nb\r\n", "a\r\nc\r\n")
                    , ("日本語\nテスト\n", "日本語\n改訂テスト\n追記")
                    , ("line1\n\\ No newline at end of file\n", "line1\n\\ No newline at end of file")
                    ]
                verifyPair :: (Text, Text) -> IO ()
                verifyPair (oldTxt, newTxt) = do
                    let diff :: UnifiedDiff
                        diff = generateUnifiedDiff oldTxt newTxt
                    applyUnifiedDiff oldTxt diff `shouldBe` Right newTxt
                    applyUnifiedDiffReverse newTxt diff `shouldBe` Right oldTxt
            mapM_ verifyPair cases

        it "splits distant edits into separate hunks and merges nearby edits within 2*context lines" $ do
            let baseLines :: [Text]
                baseLines = map (\ n -> "line-" <> Txt.pack (show n)) [1 :: Int .. 20]
                oldTxt :: Text
                oldTxt = Txt.unlines baseLines
                distantNew :: Text
                distantNew = Txt.unlines $
                    ["line-1-edited"] <> drop 1 (take 19 baseLines) <> ["line-20-edited"]
                nearbyNew :: Text
                nearbyNew = Txt.unlines $
                    ["line-1-edited"] <> drop 1 (take 6 baseLines) <> ["line-7-edited"] <> drop 7 baseLines
                distantParsed :: ParsedDiff
                distantParsed = generateDiff oldTxt distantNew
                nearbyParsed :: ParsedDiff
                nearbyParsed = generateDiff oldTxt nearbyNew
            defaultContextLines `shouldBe` 3
            length distantParsed.hunks `shouldBe` 2
            length nearbyParsed.hunks `shouldBe` 1
            generateDiffWithContext (-1) oldTxt distantNew `shouldBe` generateDiffWithContext 0 oldTxt distantNew
            applyParsedDiff oldTxt distantParsed `shouldBe` Right distantNew
            applyParsedDiff oldTxt nearbyParsed `shouldBe` Right nearbyNew

        it "parses external unified diff with file headers and optional hunk heading text" $ do
            let externalDiff :: UnifiedDiff
                externalDiff = UnifiedDiff
                    "--- a/note.md\n\
                    \+++ b/note.md\n\
                    \@@ -1,3 +1,3 @@ section heading\n\
                    \ line1\n\
                    \-line2\n\
                    \+line2-updated\n\
                    \ line3\n"
            applyUnifiedDiff "line1\nline2\nline3\n" externalDiff
                `shouldBe` Right "line1\nline2-updated\nline3\n"

        it "reports structured DiffError on malformed headers, bad prefixes, count mismatch, overlap, offset mismatch, and newline violations" $ do
            parseUnifiedDiff (UnifiedDiff "not a diff header\n")
                `shouldBe` Left (UnexpectedDiffLine 1 "not a diff header")
            parseUnifiedDiff (UnifiedDiff "--- a/only-one-header\n@@ -1 +1 @@\n-a\n+b\n")
                `shouldBe` Left (UnexpectedDiffLine 1 "--- a/only-one-header")
            parseUnifiedDiff (UnifiedDiff "@@ -bad +1 @@\n")
                `shouldBe` Left (MalformedHunkHeader 1 "@@ -bad +1 @@")
            parseUnifiedDiff (UnifiedDiff "@@ -0,1 +1,1 @@\n-a\n+b\n")
                `shouldBe` Left (MalformedHunkHeader 1 "@@ -0,1 +1,1 @@")
            parseUnifiedDiff (UnifiedDiff "@@ -0,0 +0,0 @@\n")
                `shouldBe` Left (MalformedHunkHeader 1 "@@ -0,0 +0,0 @@")
            parseUnifiedDiff (UnifiedDiff "@@ -4294967297,1 +1,1 @@\n-a\n+b\n")
                `shouldBe` Left (MalformedHunkHeader 1 "@@ -4294967297,1 +1,1 @@")
            parseUnifiedDiff (UnifiedDiff "@@ -1 +1 @@\n\\ No newline at end of file\n")
                `shouldBe` Left (UnexpectedNoNewlineMarker 2)
            parseUnifiedDiff (UnifiedDiff "@@ -1 +1 @@\n-a\n\\ No newline at end of file\n\\ No newline at end of file\n+b\n")
                `shouldBe` Left (UnexpectedNoNewlineMarker 4)
            parseUnifiedDiff (UnifiedDiff "@@ -1,2 +1,1 @@\n-only-one\n")
                `shouldBe` Left (HunkLineCountMismatch 1 2 1)
            parseUnifiedDiff (UnifiedDiff "@@ -1,1 +1,2 @@\n-old\n+only-one-new\n")
                `shouldBe` Left (HunkLineCountMismatch 1 2 1)
            parseUnifiedDiff (UnifiedDiff "@@ -2,2 +2,2 @@\n a\n b\n@@ -3,1 +3,1 @@\n c\n")
                `shouldBe` Left (OverlappingHunks 2)
            parseUnifiedDiff (UnifiedDiff "@@ -1,1 +1,1 @@\n-a\n+X\n@@ -2,1 +1,1 @@\n-b\n+Y\n")
                `shouldBe` Left (OverlappingHunks 2)
            parseUnifiedDiff (UnifiedDiff "@@ -1,1 +5,1 @@\n-a\n+b\n")
                `shouldBe` Left (HunkOffsetMismatch 1 0 4)
            -- ファイル末尾以外の行に \ No newline at end of file が付いた場合は拒否する
            parseUnifiedDiff (UnifiedDiff "@@ -1,1 +1,2 @@\n-old\n+new1\n\\ No newline at end of file\n+new2\n")
                `shouldBe` Left (HunkNewlineMismatch 1 2)
            case applyUnifiedDiff "a\nb\n" (UnifiedDiff "@@ -1,1 +1,1 @@\n-a\n+X\n\\ No newline at end of file\n") of
                Left (HunkNewlineMismatch 1 2) -> pure ()
                other -> expectationFailure ("Expected HunkNewlineMismatch on trailing lines after no-newline, got: " <> show other)

            let validDiff :: UnifiedDiff
                validDiff = generateUnifiedDiff "a\nb\nc\n" "a\nB\nc\n"
            case applyUnifiedDiff "a\nX\nc\n" validDiff of
                Left (HunkContextMismatch 1 2 "b" "X") -> pure ()
                other -> expectationFailure ("Expected HunkContextMismatch, got: " <> show other)
            case applyUnifiedDiff "a\nb\nc" validDiff of
                Left (HunkNewlineMismatch 1 3) -> pure ()
                other -> expectationFailure ("Expected HunkNewlineMismatch, got: " <> show other)
            case applyUnifiedDiff "only-one\n" validDiff of
                Left HunkOutOfRange{} -> pure ()
                other -> expectationFailure ("Expected HunkOutOfRange, got: " <> show other)

        it "handles large documents with localized edits and full-replacement Myers fallback reversibly" $ do
            let largeOld :: Text
                largeOld = Txt.unlines (map (\ n -> "row-" <> Txt.pack (show n)) [1 :: Int .. 5000])
                largeNew :: Text
                largeNew = Txt.unlines
                    ( map (\ n -> "row-" <> Txt.pack (show n)) [1 :: Int .. 2500]
                        <> ["inserted-middle-row"]
                        <> map (\ n -> "row-" <> Txt.pack (show n)) [2501 :: Int .. 5000]
                    )
                diff :: UnifiedDiff
                diff = generateUnifiedDiff largeOld largeNew
            applyUnifiedDiff largeOld diff `shouldBe` Right largeNew
            applyUnifiedDiffReverse largeNew diff `shouldBe` Right largeOld

            -- 2500 行 × 2500 行の完全置換 (編集距離 5000 > maxMyersEditDistance = 4096) のフォールバック経路
            let fullOld :: Text
                fullOld = Txt.unlines (map (\ n -> "old-" <> Txt.pack (show n)) [1 :: Int .. 2500])
                fullNew :: Text
                fullNew = Txt.unlines (map (\ n -> "new-" <> Txt.pack (show n)) [1 :: Int .. 2500])
                fullDiff :: UnifiedDiff
                fullDiff = generateUnifiedDiff fullOld fullNew
            applyUnifiedDiff fullOld fullDiff `shouldBe` Right fullNew
            applyUnifiedDiffReverse fullNew fullDiff `shouldBe` Right fullOld

        it "satisfies forward/reverse roundtrip and parse/render roundtrip for arbitrary texts (QuickCheck)" $
            forAll ((,) <$> genDiffText <*> genDiffText) $ \ (oldTxt, newTxt) ->
                let parsed :: ParsedDiff
                    parsed = generateDiff oldTxt newTxt
                    rendered :: UnifiedDiff
                    rendered = renderUnifiedDiff parsed
                in  parseUnifiedDiff rendered == Right parsed
                        && applyUnifiedDiff oldTxt rendered == Right newTxt
                        && applyUnifiedDiffReverse newTxt rendered == Right oldTxt
                        && reverseParsedDiff (reverseParsedDiff parsed) == parsed
                        && case reverseUnifiedDiff rendered of
                            Left _    -> False
                            Right rev -> applyUnifiedDiff newTxt rev == Right oldTxt

        it "satisfies roundtrip across arbitrary context line counts 0..5 (QuickCheck)" $
            forAll ((,,) <$> chooseInt (0, 5) <*> genDiffText <*> genDiffText) $ \ (ctx, oldTxt, newTxt) ->
                let diff :: UnifiedDiff
                    diff = generateUnifiedDiffWithContext ctx oldTxt newTxt
                in  applyUnifiedDiff oldTxt diff == Right newTxt
                        && applyUnifiedDiffReverse newTxt diff == Right oldTxt

        it "reconstructs every step of a 3-step revision diff chain both forward and backward (QuickCheck)" $
            forAll ((,,,) <$> genDiffText <*> genDiffText <*> genDiffText <*> genDiffText) $ \ (v0, v1, v2, v3) ->
                let d1 :: UnifiedDiff
                    d1 = generateUnifiedDiff v0 v1
                    d2 :: UnifiedDiff
                    d2 = generateUnifiedDiff v1 v2
                    d3 :: UnifiedDiff
                    d3 = generateUnifiedDiff v2 v3
                    fwd :: Either DiffError Text
                    fwd = applyUnifiedDiff v0 d1 >>= (`applyUnifiedDiff` d2) >>= (`applyUnifiedDiff` d3)
                    bwd :: Either DiffError Text
                    bwd = applyUnifiedDiffReverse v3 d3 >>= (`applyUnifiedDiffReverse` d2) >>= (`applyUnifiedDiffReverse` d1)
                in  fwd == Right v3 && bwd == Right v0

        it "handles multi-MB documents, dense edits, and completely disjoint rewrites in linear space" $ do
            -- 1. Large document (~2 MiB, 25,000 lines) with scattered edits
            let mkLine :: Int -> Text
                mkLine i = "line-" <> Txt.pack (show i) <> " " <> Txt.replicate 64 "a"
                baseLines :: [Text]
                baseLines = map mkLine [1 .. 25000 :: Int]
                baseDoc :: Text
                baseDoc = Txt.unlines baseLines
                editedDoc :: Text
                editedDoc = Txt.unlines
                    [ if i == 100 || i == 12500 || i == 24900
                        then mkLine i <> " [edited]"
                        else mkLine i
                    | i <- [1 .. 25000 :: Int]
                    ]
                largeDiff :: UnifiedDiff
                largeDiff = generateUnifiedDiff baseDoc editedDoc
            applyUnifiedDiff baseDoc largeDiff `shouldBe` Right editedDoc
            applyUnifiedDiffReverse editedDoc largeDiff `shouldBe` Right baseDoc
            case parseUnifiedDiff largeDiff of
                Right parsed -> length parsed.hunks `shouldBe` 3
                Left err     -> expectationFailure ("Failed to parse large diff: " <> show err)

            -- 2. Dense edits every 2 lines (tests O(K) hunk accumulation instead of O(K^2))
            let denseOld :: Text
                denseOld = Txt.unlines ["row-" <> Txt.pack (show i) | i <- [1 .. 4000 :: Int]]
                denseNew :: Text
                denseNew = Txt.unlines
                    [ if even i then "row-mod-" <> Txt.pack (show i) else "row-" <> Txt.pack (show i)
                    | i <- [1 .. 4000 :: Int]
                    ]
                denseDiff :: UnifiedDiff
                denseDiff = generateUnifiedDiff denseOld denseNew
            applyUnifiedDiff denseOld denseDiff `shouldBe` Right denseNew
            applyUnifiedDiffReverse denseNew denseDiff `shouldBe` Right denseOld

            -- 3. Completely disjoint rewrite exceeding maxMyersHalfDistance (verifies safe fallback)
            let disjointOld :: Text
                disjointOld = Txt.unlines ["old-" <> Txt.pack (show i) | i <- [1 .. 5000 :: Int]]
                disjointNew :: Text
                disjointNew = Txt.unlines ["new-" <> Txt.pack (show i) | i <- [1 .. 5000 :: Int]]
                disjointDiff :: UnifiedDiff
                disjointDiff = generateUnifiedDiff disjointOld disjointNew
            applyUnifiedDiff disjointOld disjointDiff `shouldBe` Right disjointNew
            applyUnifiedDiffReverse disjointNew disjointDiff `shouldBe` Right disjointOld

            -- 4. Large 3-way merge on ~2 MiB document with non-overlapping edits
            let oursLarge :: Text
                oursLarge = Txt.unlines
                    [ if i == 50 then mkLine i <> " [ours]" else mkLine i
                    | i <- [1 .. 25000 :: Int]
                    ]
                theirsLarge :: Text
                theirsLarge = Txt.unlines
                    [ if i == 24950 then mkLine i <> " [theirs]" else mkLine i
                    | i <- [1 .. 25000 :: Int]
                    ]
                largeMerge :: MergeOutcome
                largeMerge = mergeThreeWay baseDoc oursLarge theirsLarge
            largeMerge.hasConflicts `shouldBe` False
            Txt.isInfixOf "[ours]" (renderMergedText defaultConflictMarkerLabels largeMerge) `shouldBe` True
            Txt.isInfixOf "[theirs]" (renderMergedText defaultConflictMarkerLabels largeMerge) `shouldBe` True

        it "handles huge context values without overflow, Unicode/emoji lines, pre-split parity, and >2*maxMyersHalfDistance fallback" $ do
            let oldText :: Text
                oldText = "a\nb\nc\nd\ne\nf\ng\nh\ni\nj\n"
                newText :: Text
                newText = "a\nB\nc\nd\ne\nf\ng\nh\nI\nj\n"
                hugeCtxParsed :: ParsedDiff
                hugeCtxParsed = generateDiffWithContext (maxBound :: Int) oldText newText
                halfOverflowParsed :: ParsedDiff
                halfOverflowParsed = generateDiffWithContext ((maxBound :: Int) `div` 2 + 1) oldText newText
                negCtxParsed :: ParsedDiff
                negCtxParsed = generateDiffWithContext (-5) oldText newText
                zeroCtxParsed :: ParsedDiff
                zeroCtxParsed = generateDiffWithContext 0 oldText newText
            length hugeCtxParsed.hunks `shouldBe` 1
            length halfOverflowParsed.hunks `shouldBe` 1
            applyParsedDiff oldText hugeCtxParsed `shouldBe` Right newText
            applyParsedDiff newText (reverseParsedDiff hugeCtxParsed) `shouldBe` Right oldText
            applyParsedDiff oldText halfOverflowParsed `shouldBe` Right newText
            negCtxParsed `shouldBe` zeroCtxParsed
            generateDiffFromLinesWithContext 3 (splitTextLines oldText) (splitTextLines newText)
                `shouldBe` generateDiffWithContext 3 oldText newText
            generateDiffFromLinesWithContext 3 (splitTextLines oldText) (splitTextLines oldText)
                `shouldBe` ParsedDiff []

            -- Exact hunk-gap boundary: gap == 2 * ctx (6) merges into 1 hunk; gap == 2 * ctx + 1 (7) splits into 2 hunks;
            -- ctx == 0 with gap == 1 splits into 2 hunks; trailing equal run > 2 * ctx before EOF emits 1 hunk
            let gap6Old :: Text
                gap6Old = "a\ne1\ne2\ne3\ne4\ne5\ne6\nb\n"
                gap6New :: Text
                gap6New = "A\ne1\ne2\ne3\ne4\ne5\ne6\nB\n"
                gap7Old :: Text
                gap7Old = "a\ne1\ne2\ne3\ne4\ne5\ne6\ne7\nb\n"
                gap7New :: Text
                gap7New = "A\ne1\ne2\ne3\ne4\ne5\ne6\ne7\nB\n"
                gap1Old :: Text
                gap1Old = "a\nmid\nb\n"
                gap1New :: Text
                gap1New = "A\nmid\nB\n"
                trailLongOld :: Text
                trailLongOld = "a\n" <> Txt.unlines ["tail-" <> Txt.pack (show i) | i <- [1 .. 20 :: Int]]
                trailLongNew :: Text
                trailLongNew = "A\n" <> Txt.unlines ["tail-" <> Txt.pack (show i) | i <- [1 .. 20 :: Int]]
                gap6Diff :: ParsedDiff
                gap6Diff = generateDiffWithContext 3 gap6Old gap6New
                gap7Diff :: ParsedDiff
                gap7Diff = generateDiffWithContext 3 gap7Old gap7New
                gap1ZeroDiff :: ParsedDiff
                gap1ZeroDiff = generateDiffWithContext 0 gap1Old gap1New
                trailLongDiff :: ParsedDiff
                trailLongDiff = generateDiffWithContext 3 trailLongOld trailLongNew
            length gap6Diff.hunks `shouldBe` 1
            length gap7Diff.hunks `shouldBe` 2
            length gap1ZeroDiff.hunks `shouldBe` 2
            length trailLongDiff.hunks `shouldBe` 1
            applyParsedDiff gap6Old gap6Diff `shouldBe` Right gap6New
            applyParsedDiff gap7Old gap7Diff `shouldBe` Right gap7New
            applyParsedDiff gap1Old gap1ZeroDiff `shouldBe` Right gap1New
            applyParsedDiff trailLongOld trailLongDiff `shouldBe` Right trailLongNew

            -- Unicode multibyte, emoji, combining marks, and no-trailing-newline roundtrip
            let uniOld :: Text
                uniOld = "見出し🌸\n日本語の本文 e\x0301\n変わらない行\n末尾改行なし📝"
                uniNew :: Text
                uniNew = "見出し🌺\n日本語の本文 e\x0301\n追加行✨\n変わらない行\n末尾改行なし📝"
                uniDiff :: UnifiedDiff
                uniDiff = generateUnifiedDiff uniOld uniNew
            applyUnifiedDiff uniOld uniDiff `shouldBe` Right uniNew
            applyUnifiedDiffReverse uniNew uniDiff `shouldBe` Right uniOld

            -- Disjoint > 2 * maxMyersHalfDistance (8192) lines triggers Myers fallback safely
            let overLimitOld :: Text
                overLimitOld = Txt.unlines ["left-only-" <> Txt.pack (show i) | i <- [1 .. 8500 :: Int]]
                overLimitNew :: Text
                overLimitNew = Txt.unlines ["right-only-" <> Txt.pack (show i) | i <- [1 .. 8500 :: Int]]
                overLimitDiff :: UnifiedDiff
                overLimitDiff = generateUnifiedDiff overLimitOld overLimitNew
            applyUnifiedDiff overLimitOld overLimitDiff `shouldBe` Right overLimitNew
            applyUnifiedDiffReverse overLimitNew overLimitDiff `shouldBe` Right overLimitOld

    describe "Revision domain types and DTOs" $ do
        it "validates RevisionId, RevisionNumber, and ContentHash boundaries and JSON" $ do
            fmap toText (mkRevisionId "rev_01-abc") `shouldBe` Right "rev_01-abc"
            let maxRevId :: Text
                maxRevId = Txt.replicate maxRevisionIdLength "r"
            fmap toText (mkRevisionId maxRevId) `shouldBe` Right maxRevId
            mkRevisionId "" `shouldBe` Left (RevisionValError EmptyRevisionId)
            mkRevisionId (Txt.replicate (maxRevisionIdLength + 1) "r")
                `shouldBe` Left (RevisionValError (RevisionIdTooLong (maxRevisionIdLength + 1) maxRevisionIdLength))
            mkRevisionId "rev/1" `shouldBe` Left (RevisionValError (InvalidRevisionIdChar "rev/1"))
            (Aeson.decode "\"rev/1\"" :: Maybe RevisionId) `shouldBe` Nothing

            revisionNumberValue initialRevisionNumber `shouldBe` minRevisionNumber
            revisionNumberValue (nextRevisionNumber initialRevisionNumber) `shouldBe` 2
            fmap revisionNumberValue (mkRevisionNumber 1) `shouldBe` Right 1
            mkRevisionNumber 0 `shouldBe` Left (RevisionValError (InvalidRevisionNumber 0))
            mkRevisionNumber (-5) `shouldBe` Left (RevisionValError (InvalidRevisionNumber (-5)))
            (Aeson.decode "0" :: Maybe RevisionNumber) `shouldBe` Nothing
            Aeson.decode (Aeson.encode initialRevisionNumber) `shouldBe` Just initialRevisionNumber

            let validHash :: Text
                validHash = Txt.replicate contentHashHexLength "a"
                upperHash :: Text
                upperHash = Txt.replicate contentHashHexLength "A"
                nonHexHash :: Text
                nonHexHash = Txt.replicate contentHashHexLength "g"
            fmap toText (mkContentHash validHash) `shouldBe` Right validHash
            mkContentHash upperHash `shouldBe` Left (RevisionValError (InvalidContentHash upperHash))
            mkContentHash nonHexHash `shouldBe` Left (RevisionValError (InvalidContentHash nonHexHash))
            mkContentHash "deadbeef" `shouldBe` Left (RevisionValError (InvalidContentHash "deadbeef"))
            (Aeson.decode "\"deadbeef\"" :: Maybe ContentHash) `shouldBe` Nothing
            (Aeson.decode (Aeson.encode upperHash) :: Maybe ContentHash) `shouldBe` Nothing
            (Aeson.decode (Aeson.encode nonHexHash) :: Maybe ContentHash) `shouldBe` Nothing

        it "encodes and decodes RevisionSummary, RevisionDetail, RevisionListResponse, and RestoreRevisionRequest matching OpenAPI" $ do
            let validHash :: Text
                validHash = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
            case (mkRevisionId "rev-2", mkRevisionId "rev-1", mkDocumentId "doc-1", mkRevisionNumber 2, mkDocumentTitle "第2版", mkContentHash validHash) of
                (Right revId, Right parentId, Right docId, Right revNum, Right revTitle, Right hashVal) -> do
                    let sampleDiff :: UnifiedDiff
                        sampleDiff = generateUnifiedDiff "old\n" "new\n"
                        detail :: RevisionDetail
                        detail = RevisionDetail
                            { summary = RevisionSummary
                                { id               = revId
                                , documentId       = docId
                                , revision         = revNum
                                , parentRevisionId = Just parentId
                                , title            = revTitle
                                , format           = FormatMarkdown
                                , contentHash      = hashVal
                                , createdAt        = sampleLaterTime
                                , note             = Nothing
                                , snapshotLabel    = Nothing
                                , addedLines       = clampNonNegativeInt 1
                                , removedLines     = clampNonNegativeInt 1
                                }
                            , body = DocumentBody "new\n"
                            , diff = sampleDiff
                            }
                        summary :: RevisionSummary
                        summary = toRevisionSummary detail
                        listRes :: RevisionListResponse
                        listRes = RevisionListResponse
                            { revisions = [summary]
                            , total     = clampNonNegativeInt 2
                            }
                        restoreReq :: RestoreRevisionRequest
                        restoreReq = RestoreRevisionRequest
                            { baseRevision = Just revNum
                            }
                    Aeson.toJSON summary `shouldBe` Aeson.object
                        [ "id"                 Aeson..= ("rev-2" :: Text)
                        , "document_id"        Aeson..= ("doc-1" :: Text)
                        , "revision"           Aeson..= (2 :: Int)
                        , "parent_revision_id" Aeson..= ("rev-1" :: Text)
                        , "title"              Aeson..= ("第2版" :: Text)
                        , "format"             Aeson..= ("markdown" :: Text)
                        , "content_hash"       Aeson..= validHash
                        , "created_at"         Aeson..= sampleLaterTime
                        , "note"               Aeson..= Aeson.Null
                        , "snapshot_label"     Aeson..= Aeson.Null
                        , "added_lines"        Aeson..= (1 :: Int)
                        , "removed_lines"      Aeson..= (1 :: Int)
                        ]
                    Aeson.toJSON detail `shouldBe` Aeson.object
                        [ "id"                 Aeson..= ("rev-2" :: Text)
                        , "document_id"        Aeson..= ("doc-1" :: Text)
                        , "revision"           Aeson..= (2 :: Int)
                        , "parent_revision_id" Aeson..= ("rev-1" :: Text)
                        , "title"              Aeson..= ("第2版" :: Text)
                        , "body"               Aeson..= ("new\n" :: Text)
                        , "format"             Aeson..= ("markdown" :: Text)
                        , "diff"               Aeson..= toText sampleDiff
                        , "content_hash"       Aeson..= validHash
                        , "created_at"         Aeson..= sampleLaterTime
                        , "note"               Aeson..= Aeson.Null
                        , "snapshot_label"     Aeson..= Aeson.Null
                        , "added_lines"        Aeson..= (1 :: Int)
                        , "removed_lines"      Aeson..= (1 :: Int)
                        ]
                    Aeson.decode (Aeson.encode summary) `shouldBe` Just summary
                    Aeson.decode (Aeson.encode detail) `shouldBe` Just detail
                    Aeson.decode (Aeson.encode listRes) `shouldBe` Just listRes
                    (Aeson.decode "{\"revisions\":[],\"total\":-1}" :: Maybe RevisionListResponse) `shouldBe` Nothing

                    Aeson.decode "{}" `shouldBe` Just defaultRestoreRevisionRequest
                    Aeson.decode "{\"base_revision\":null}" `shouldBe` Just defaultRestoreRevisionRequest
                    Aeson.encode defaultRestoreRevisionRequest `shouldBe` "{}"
                    Aeson.decode (Aeson.encode restoreReq) `shouldBe` Just restoreReq
                    (Aeson.decode "{\"base_revision\":0}" :: Maybe RestoreRevisionRequest) `shouldBe` Nothing

                    -- 初期リビジョン (parent_revision_id = null) の往復
                    let initialDetail :: RevisionDetail
                        initialDetail = RevisionDetail
                            { summary = RevisionSummary
                                { id               = parentId
                                , documentId       = docId
                                , revision         = initialRevisionNumber
                                , parentRevisionId = Nothing
                                , title            = emptyDocumentTitle
                                , format           = FormatMarkdown
                                , contentHash      = hashVal
                                , createdAt        = sampleTime
                                , note             = Nothing
                                , snapshotLabel    = Nothing
                                , addedLines       = clampNonNegativeInt 1
                                , removedLines     = zeroNonNegativeInt
                                }
                            , body = DocumentBody "old\n"
                            , diff = generateUnifiedDiff "" "old\n"
                            }
                    Aeson.decode (Aeson.encode initialDetail) `shouldBe` Just initialDetail

                    -- RevisionCompareResponse の JSON キーおよび往復
                    let cmpRes :: RevisionCompareResponse
                        cmpRes = RevisionCompareResponse
                            { documentId   = docId
                            , fromRevision = toRevisionSummary initialDetail
                            , toRevision   = summary
                            , bodyDiff     = sampleDiff
                            }

                        expectedCmpJson :: Aeson.Value
                        expectedCmpJson = Aeson.object
                            [ "document_id"    Aeson..= docId
                            , "from_revision"  Aeson..= toRevisionSummary initialDetail
                            , "to_revision"    Aeson..= summary
                            , "title_changed"  Aeson..= True
                            , "format_changed" Aeson..= False
                            , "body_diff"      Aeson..= sampleDiff
                            ]
                    Aeson.toJSON cmpRes `shouldBe` expectedCmpJson
                    Aeson.decode (Aeson.encode cmpRes) `shouldBe` Just cmpRes

                    -- 必須 nullable キー parent_revision_id が欠落した JSON は Summary / Detail 双方で拒否される
                    let missingParentKey :: Aeson.Value
                        missingParentKey = Aeson.object
                            [ "id"           Aeson..= ("rev-2" :: Text)
                            , "document_id"  Aeson..= ("doc-1" :: Text)
                            , "revision"     Aeson..= (2 :: Int)
                            , "title"        Aeson..= ("第2版" :: Text)
                            , "body"         Aeson..= ("new\n" :: Text)
                            , "format"       Aeson..= ("markdown" :: Text)
                            , "diff"         Aeson..= toText sampleDiff
                            , "content_hash" Aeson..= validHash
                            , "created_at"   Aeson..= sampleLaterTime
                            ]
                    (Aeson.decode (Aeson.encode missingParentKey) :: Maybe RevisionSummary) `shouldBe` Nothing
                    (Aeson.decode (Aeson.encode missingParentKey) :: Maybe RevisionDetail) `shouldBe` Nothing

                    -- M68 Phase 1: RevisionNote / SnapshotLabel / UpdateRevisionMetadataRequest / backward-compat JSON / negative line counts
                    fmap toText (mkRevisionNote "  第2章を加筆  ") `shouldBe` Right "第2章を加筆"
                    mkRevisionNote "   " `shouldBe` Left (RevisionValError EmptyRevisionNote)
                    mkRevisionNote "line1\nline2" `shouldBe` Left (RevisionValError RevisionNoteContainsControlChar)
                    mkRevisionNote (Txt.replicate (maxRevisionNoteLength + 1) "あ")
                        `shouldBe` Left (RevisionValError (RevisionNoteTooLong (maxRevisionNoteLength + 1) maxRevisionNoteLength))
                    mkOptionalRevisionNote "   " `shouldBe` Right Nothing
                    fmap (fmap toText) (mkOptionalRevisionNote " 初稿 ") `shouldBe` Right (Just "初稿")
                    validationErrorField (RevisionValError EmptyRevisionNote) `shouldBe` "revision_note"

                    fmap toText (mkSnapshotLabel "  v1.0 初稿完了 ") `shouldBe` Right "v1.0 初稿完了"
                    mkSnapshotLabel "" `shouldBe` Left (RevisionValError EmptySnapshotLabel)
                    mkSnapshotLabel "v1\tbeta" `shouldBe` Left (RevisionValError SnapshotLabelContainsControlChar)
                    mkSnapshotLabel (Txt.replicate (maxSnapshotLabelLength + 1) "a")
                        `shouldBe` Left (RevisionValError (SnapshotLabelTooLong (maxSnapshotLabelLength + 1) maxSnapshotLabelLength))
                    mkOptionalSnapshotLabel "" `shouldBe` Right Nothing
                    fmap (fmap toText) (mkOptionalSnapshotLabel " v1.0 ") `shouldBe` Right (Just "v1.0")
                    validationErrorField (RevisionValError EmptySnapshotLabel) `shouldBe` "snapshot_label"

                    case (mkRevisionNote "誤字修正", mkSnapshotLabel "初稿完了") of
                        (Right noteVal, Right labelVal) -> do
                            let metaReq :: UpdateRevisionMetadataRequest
                                metaReq = UpdateRevisionMetadataRequest
                                    { note          = Just noteVal
                                    , snapshotLabel = Just labelVal
                                    }
                                clearReq :: UpdateRevisionMetadataRequest
                                clearReq = UpdateRevisionMetadataRequest
                                    { note          = Nothing
                                    , snapshotLabel = Nothing
                                    }
                            Aeson.decode (Aeson.encode metaReq) `shouldBe` Just metaReq
                            Aeson.decode (Aeson.encode clearReq) `shouldBe` Just clearReq
                            Aeson.decode "{}" `shouldBe` Just clearReq
                            (Aeson.decode "{\"note\":\"\"}" :: Maybe UpdateRevisionMetadataRequest) `shouldBe` Nothing
                            (Aeson.decode "{\"snapshot_label\":\"\"}" :: Maybe UpdateRevisionMetadataRequest) `shouldBe` Nothing

                            -- Optional revision_note & snapshot_label roundtrip on CreateDocumentRequest / UpdateDocumentRequest
                            let createWithMeta :: CreateDocumentRequest
                                createWithMeta = CreateDocumentRequest
                                    { title         = defaultCreateDocumentRequest.title
                                    , body          = defaultCreateDocumentRequest.body
                                    , format        = defaultCreateDocumentRequest.format
                                    , folder        = defaultCreateDocumentRequest.folder
                                    , tags          = defaultCreateDocumentRequest.tags
                                    , isPinned      = defaultCreateDocumentRequest.isPinned
                                    , revisionNote  = Just noteVal
                                    , snapshotLabel = Just labelVal
                                    }
                            Aeson.decode (Aeson.encode createWithMeta) `shouldBe` Just createWithMeta
                            let updJson :: Maybe UpdateDocumentRequest
                                updJson = Aeson.decode (Aeson.encode (Aeson.object
                                    [ "title"          Aeson..= ("T" :: Text)
                                    , "body"           Aeson..= ("B" :: Text)
                                    , "format"         Aeson..= ("markdown" :: Text)
                                    , "tags"           Aeson..= ([] :: [Text])
                                    , "revision_note"  Aeson..= ("誤字修正" :: Text)
                                    , "snapshot_label" Aeson..= ("初稿完了" :: Text)
                                    ]))
                            case updJson of
                                Nothing -> expectationFailure "Expected UpdateDocumentRequest with revision_note/snapshot_label to decode"
                                Just uReq -> do
                                    uReq.revisionNote `shouldBe` Just noteVal
                                    uReq.snapshotLabel `shouldBe` Just labelVal
                                    Aeson.decode (Aeson.encode uReq) `shouldBe` Just uReq
                        _ -> expectationFailure "Expected sample RevisionNote and SnapshotLabel to succeed"

                    -- Legacy JSON without note/snapshot_label/added_lines/removed_lines decodes cleanly with defaults
                    let legacySummaryJson :: Aeson.Value
                        legacySummaryJson = Aeson.object
                            [ "id"                 Aeson..= ("rev-2" :: Text)
                            , "document_id"        Aeson..= ("doc-1" :: Text)
                            , "revision"           Aeson..= (2 :: Int)
                            , "parent_revision_id" Aeson..= ("rev-1" :: Text)
                            , "title"              Aeson..= ("第2版" :: Text)
                            , "format"             Aeson..= ("markdown" :: Text)
                            , "content_hash"       Aeson..= validHash
                            , "created_at"         Aeson..= sampleLaterTime
                            ]
                    case (Aeson.decode (Aeson.encode legacySummaryJson) :: Maybe RevisionSummary) of
                        Nothing -> expectationFailure "Expected legacy RevisionSummary JSON to decode"
                        Just decodedLegacy -> do
                            decodedLegacy.note `shouldBe` Nothing
                            decodedLegacy.snapshotLabel `shouldBe` Nothing
                            decodedLegacy.addedLines `shouldBe` zeroNonNegativeInt
                            decodedLegacy.removedLines `shouldBe` zeroNonNegativeInt

                    let negativeCountsJson :: Aeson.Value
                        negativeCountsJson = Aeson.object
                            [ "id"                 Aeson..= ("rev-2" :: Text)
                            , "document_id"        Aeson..= ("doc-1" :: Text)
                            , "revision"           Aeson..= (2 :: Int)
                            , "parent_revision_id" Aeson..= ("rev-1" :: Text)
                            , "title"              Aeson..= ("第2版" :: Text)
                            , "format"             Aeson..= ("markdown" :: Text)
                            , "content_hash"       Aeson..= validHash
                            , "created_at"         Aeson..= sampleLaterTime
                            , "added_lines"        Aeson..= (-1 :: Int)
                            , "removed_lines"      Aeson..= (0 :: Int)
                            ]
                    (Aeson.decode (Aeson.encode negativeCountsJson) :: Maybe RevisionSummary) `shouldBe` Nothing
                _ -> expectationFailure "Expected sample revision DTO components to construct successfully"

        it "counts added and removed lines consistently across generateDiff, renderUnifiedDiff, and reverseParsedDiff (QuickCheck)" $
            withMaxSuccess 100 $ property $
                forAll ((,) <$> genDiffText <*> genDiffText) $ \ (oldTxt, newTxt) ->
                    let parsed :: ParsedDiff
                        parsed = generateDiff oldTxt newTxt

                        (addCnt, remCnt) = countParsedDiffLines parsed

                        rendered :: UnifiedDiff
                        rendered = renderUnifiedDiff parsed

                        (revAdd, revRem) = countParsedDiffLines (reverseParsedDiff parsed)
                    in  countUnifiedDiffLines rendered == (addCnt, remCnt)
                            && addCnt >= 0
                            && remCnt >= 0
                            && (revAdd, revRem) == (remCnt, addCnt)
                            && ((oldTxt == newTxt) == (addCnt == 0 && remCnt == 0))

        it "canonicalizes (title, format, body) injectively for content hashing (QuickCheck)" $
            property $ \ t1Raw t2Raw isMd1 isMd2 b1Raw b2Raw ->
                let cleanTitle :: String -> Either ValidationError DocumentTitle
                    cleanTitle s = mkDocumentTitle (Txt.take 32 (Txt.filter (not . Char.isControl) (Txt.pack s)))
                    f1 :: DocumentFormat
                    f1 = if isMd1 then FormatMarkdown else FormatPlainText
                    f2 :: DocumentFormat
                    f2 = if isMd2 then FormatMarkdown else FormatPlainText
                    b1 :: DocumentBody
                    b1 = DocumentBody (Txt.pack b1Raw)
                    b2 :: DocumentBody
                    b2 = DocumentBody (Txt.pack b2Raw)
                in  case (cleanTitle t1Raw, cleanTitle t2Raw) of
                        (Right t1, Right t2) ->
                            (revisionContentCanonicalText t1 f1 b1 == revisionContentCanonicalText t2 f2 b2)
                                == ((t1, f1, b1) == (t2, f2, b2))
                        _ -> False

    describe "Pure 3-way merge engine (TamaTsuzura.Common.Merge)" $ do
        it "round-trips any text through splitLinesPreserveNewlines (QuickCheck)" $
            property $ \ rawStr ->
                let txt :: Text
                    txt = Txt.pack rawStr
                in  Txt.concat (splitLinesPreserveNewlines txt) == txt

        it "satisfies identity, one-sided, and convergent merge laws (QuickCheck)" $
            property $ \ baseStr sideStr ->
                let b :: Text
                    b = Txt.pack baseStr

                    s :: Text
                    s = Txt.pack sideStr

                    mId :: MergeOutcome
                    mId = mergeThreeWay b b b

                    mOurs :: MergeOutcome
                    mOurs = mergeThreeWay b s b

                    mTheirs :: MergeOutcome
                    mTheirs = mergeThreeWay b b s

                    mConv :: MergeOutcome
                    mConv = mergeThreeWay b s s
                in  not mId.hasConflicts
                        && renderMergedText defaultConflictMarkerLabels mId == b
                        && not mOurs.hasConflicts
                        && renderMergedText defaultConflictMarkerLabels mOurs == s
                        && not mTheirs.hasConflicts
                        && renderMergedText defaultConflictMarkerLabels mTheirs == s
                        && not mConv.hasConflicts
                        && renderMergedText defaultConflictMarkerLabels mConv == s

        it "auto-merges non-overlapping edits on opposite ends without conflicts" $ do
            -- Short-circuit structural invariants for empty, identical, one-sided, and convergent inputs
            mergeThreeWay "" "" "" `shouldBe` MergeOutcome { regions = [] }
            mergeThreeWay "a\nb\n" "" "" `shouldBe` MergeOutcome { regions = [] }
            mergeThreeWay "a\nb\n" "a\nb\n" "a\nb\n"
                `shouldBe` MergeOutcome { regions = [MergeClean ["a\n", "b\n"]] }
            mergeThreeWay "a\nb\n" "x\n" "a\nb\n"
                `shouldBe` MergeOutcome { regions = [MergeClean ["x\n"]] }
            mergeThreeWay "a\nb\n" "a\nb\n" "y\n"
                `shouldBe` MergeOutcome { regions = [MergeClean ["y\n"]] }
            mergeThreeWay "a\nb\n" "z" "z"
                `shouldBe` MergeOutcome { regions = [MergeClean ["z"]] }

            let base :: Text
                base = "line1\nline2\nline3\nline4\n"

                ours :: Text
                ours = "LINE1-OURS\nline2\nline3\nline4\n"

                theirs :: Text
                theirs = "line1\nline2\nline3\nLINE4-THEIRS\n"

                outcome :: MergeOutcome
                outcome = mergeThreeWay base ours theirs
            outcome.hasConflicts `shouldBe` False
            outcome.conflictCount `shouldBe` 0
            renderMergedText defaultConflictMarkerLabels outcome
                `shouldBe` "LINE1-OURS\nline2\nline3\nLINE4-THEIRS\n"

        it "detects conflicting edits and resolves via ChooseOurs, ChooseTheirs, ChooseBoth, ChooseBase, and ChooseCustom" $ do
            let base :: Text
                base = "header\noriginal\nfooter\n"

                ours :: Text
                ours = "header\nlocal-change\nfooter\n"

                theirs :: Text
                theirs = "header\nserver-change\nfooter\n"

                outcome :: MergeOutcome
                outcome = mergeThreeWay base ours theirs
            let c0 :: ConflictIndex
                c0 = zeroConflictIndex
            outcome.hasConflicts `shouldBe` True
            outcome.conflictCount `shouldBe` 1
            resolveMergeOutcome Map.empty outcome `shouldBe` Left c0
            resolveMergeOutcome (Map.singleton c0 ChooseOurs) outcome `shouldBe` Right ours
            resolveMergeOutcome (Map.singleton c0 ChooseTheirs) outcome `shouldBe` Right theirs
            resolveMergeOutcome (Map.singleton c0 ChooseBase) outcome `shouldBe` Right base
            resolveMergeOutcome (Map.singleton c0 ChooseBothOursFirst) outcome
                `shouldBe` Right "header\nlocal-change\nserver-change\nfooter\n"
            resolveMergeOutcome (Map.singleton c0 ChooseBothTheirsFirst) outcome
                `shouldBe` Right "header\nserver-change\nlocal-change\nfooter\n"
            resolveMergeOutcome (Map.singleton c0 (ChooseCustom "manual-merge\n")) outcome
                `shouldBe` Right "header\nmanual-merge\nfooter\n"
            -- ChooseCustom without trailing newline before following lines automatically inserts '\n' to prevent line-join corruption
            resolveMergeOutcome (Map.singleton c0 (ChooseCustom "manual-merge-no-nl")) outcome
                `shouldBe` Right "header\nmanual-merge-no-nl\nfooter\n"
            -- ChooseCustom empty (deletion) does not inject a spurious blank line
            resolveMergeOutcome (Map.singleton c0 (ChooseCustom "")) outcome
                `shouldBe` Right "header\nfooter\n"
            -- ChooseCustom at EOF preserves absence of trailing newline
            let eofOutcome :: MergeOutcome
                eofOutcome = mergeThreeWay "top\nbase-eof" "top\nours-eof" "top\ntheirs-eof"
            resolveMergeOutcome (Map.singleton c0 (ChooseCustom "custom-eof")) eofOutcome
                `shouldBe` Right "top\ncustom-eof"
            let rendered :: Text
                rendered = renderMergedText defaultConflictMarkerLabels outcome
            Txt.isInfixOf "<<<<<<< LOCAL\nlocal-change\n=======\nserver-change\n>>>>>>> SERVER\n" rendered
                `shouldBe` True

        it "handles empty base, no-trailing-newline conflicts, same-position pure insertions, transitive clustering, and adjacent edits" $ do
            let c0 :: ConflictIndex
                c0 = zeroConflictIndex
                c1 :: ConflictIndex
                c1 = nextConflictIndex c0
            -- 1. Empty base with divergent insertions on both sides
            let emptyDiv :: MergeOutcome
                emptyDiv = mergeThreeWay "" "local-only" "server-only"
            emptyDiv.hasConflicts `shouldBe` True
            emptyDiv.conflictCount `shouldBe` 1
            resolveMergeOutcome (Map.singleton c0 ChooseBothOursFirst) emptyDiv
                `shouldBe` Right "local-only\nserver-only"
            resolveMergeOutcome (Map.singleton c0 ChooseBothTheirsFirst) emptyDiv
                `shouldBe` Right "server-only\nlocal-only"

            -- 2. Custom marker labels and no-trailing-newline conflict rendering
            let customLabels :: ConflictMarkerLabels
                customLabels = ConflictMarkerLabels
                    { oursLabel   = "MY-DRAFT"
                    , baseLabel   = "ANCESTOR"
                    , theirsLabel = "REMOTE"
                    }
            renderMergedText customLabels emptyDiv
                `shouldBe` "<<<<<<< MY-DRAFT\nlocal-only\n=======\nserver-only\n>>>>>>> REMOTE\n"

            -- 3. Same-position pure insertion: identical converges cleanly, divergent conflicts with empty baseLines
            let sameInsertClean :: MergeOutcome
                sameInsertClean = mergeThreeWay "a\nb\n" "a\nX\nb\n" "a\nX\nb\n"
            sameInsertClean.hasConflicts `shouldBe` False
            renderMergedText defaultConflictMarkerLabels sameInsertClean `shouldBe` "a\nX\nb\n"

            let sameInsertConflict :: MergeOutcome
                sameInsertConflict = mergeThreeWay "a\nb\n" "a\nX\nb\n" "a\nY\nb\n"
            sameInsertConflict.hasConflicts `shouldBe` True
            case [ cb | MergeConflict cb <- sameInsertConflict.regions ] of
                [cb] -> do
                    cb.baseLines `shouldBe` []
                    cb.oursLines `shouldBe` ["X\n"]
                    cb.theirsLines `shouldBe` ["Y\n"]
                other -> expectationFailure ("Expected 1 pure-insert conflict block, got: " <> show other)

            -- 4. Transitive overlap clustering across two ours spans bridged by one theirs span
            let transBase :: Text
                transBase = "l0\nl1\nl2\nl3\nl4\nl5\n"

                transOurs :: Text
                transOurs = "O0\nO1\nl2\nO3\nO4\nl5\n"

                transTheirs :: Text
                transTheirs = "l0\nT1\nT2\nT3\nl4\nl5\n"

                transOutcome :: MergeOutcome
                transOutcome = mergeThreeWay transBase transOurs transTheirs
            transOutcome.conflictCount `shouldBe` 1
            resolveMergeOutcome (Map.singleton c0 ChooseOurs) transOutcome `shouldBe` Right transOurs
            resolveMergeOutcome (Map.singleton c0 ChooseTheirs) transOutcome `shouldBe` Right transTheirs

            -- 5. Adjacent non-overlapping edits [0,1) vs [1,2) merge cleanly; [0,1) vs pure insert [1,1) conflicts
            let adjClean :: MergeOutcome
                adjClean = mergeThreeWay "a\nb\nc\n" "A\nb\nc\n" "a\nB\nc\n"
            adjClean.hasConflicts `shouldBe` False
            renderMergedText defaultConflictMarkerLabels adjClean `shouldBe` "A\nB\nc\n"

            let adjInsert :: MergeOutcome
                adjInsert = mergeThreeWay "a\nb\n" "A\nb\n" "a\nINS\nb\n"
            adjInsert.hasConflicts `shouldBe` True

            -- 6. Multiple conflicts partial resolution reports first unresolved index
            let multiOutcome :: MergeOutcome
                multiOutcome = mergeThreeWay "a\nmid\nb\n" "A1\nmid\nB1\n" "A2\nmid\nB2\n"
            multiOutcome.conflictCount `shouldBe` 2
            resolveMergeOutcome (Map.singleton c0 ChooseOurs) multiOutcome `shouldBe` Left c1
            resolveMergeOutcome (Map.fromList [(c0, ChooseOurs), (c1, ChooseTheirs)]) multiOutcome
                `shouldBe` Right "A1\nmid\nB2\n"

        it "satisfies MergeOutcome structural invariants and resolution laws on multi-line inputs (QuickCheck)" $
            forAll ((,,) <$> genDiffText <*> genDiffText <*> genDiffText) $ \ (b, o, t) ->
                let outcome :: MergeOutcome
                    outcome = mergeThreeWay b o t

                    conflictIndices :: [Int]
                    conflictIndices = [ conflictIndexValue cb.conflictIndex | MergeConflict cb <- outcome.regions ]

                    hasNoEmptyOrAdjacentClean :: [MergeRegion] -> Bool
                    hasNoEmptyOrAdjacentClean []                                = True
                    hasNoEmptyOrAdjacentClean (MergeClean [] : _)               = False
                    hasNoEmptyOrAdjacentClean (MergeClean{} : MergeClean{} : _) = False
                    hasNoEmptyOrAdjacentClean (_ : rest)                        = hasNoEmptyOrAdjacentClean rest

                    allOurs :: Map.Map ConflictIndex ConflictChoice
                    allOurs = Map.fromList [ (cb.conflictIndex, ChooseOurs) | MergeConflict cb <- outcome.regions ]

                    allTheirs :: Map.Map ConflictIndex ConflictChoice
                    allTheirs = Map.fromList [ (cb.conflictIndex, ChooseTheirs) | MergeConflict cb <- outcome.regions ]

                    checkRegion :: MergeRegion -> Bool
                    checkRegion (MergeConflict cb) =
                        resolveConflictBlock ChooseOurs cb == Txt.concat cb.oursLines
                            && resolveConflictBlock ChooseTheirs cb == Txt.concat cb.theirsLines
                    checkRegion MergeClean{} = True

                    lawsHold :: Bool
                    lawsHold =
                        not (mergeThreeWay b b b).hasConflicts
                            && renderMergedText defaultConflictMarkerLabels (mergeThreeWay b b b) == b
                            && not (mergeThreeWay b o b).hasConflicts
                            && renderMergedText defaultConflictMarkerLabels (mergeThreeWay b o b) == o
                            && not (mergeThreeWay b b t).hasConflicts
                            && renderMergedText defaultConflictMarkerLabels (mergeThreeWay b b t) == t
                            && not (mergeThreeWay b o o).hasConflicts
                            && renderMergedText defaultConflictMarkerLabels (mergeThreeWay b o o) == o
                in  lawsHold
                        && outcome.hasConflicts == (outcome.conflictCount > 0)
                        && conflictIndices == [0 .. outcome.conflictCount - 1]
                        && hasNoEmptyOrAdjacentClean outcome.regions
                        && case (resolveMergeOutcome allOurs outcome, resolveMergeOutcome allTheirs outcome) of
                            (Right _, Right _) -> all checkRegion outcome.regions
                            _                  -> False

    describe "Heading slugification (TamaTsuzura.Common.Text)" $ do
        it "slugifies ASCII/Japanese headings, deduplicates colliding suffixes, and strips inline link URLs" $ do
            slugifyHeading "Hello World!" `shouldBe` "hello-world"
            slugifyHeading "第1章 導入" `shouldBe` "第1章-導入"
            slugifyHeading "   !!!   " `shouldBe` "section"
            stripInlineMarkdownForSlug "[Link](https://example.com) and `code`" `shouldBe` "Link and code"
            stripInlineMarkdownForSlug "***タイトル*** と *a **b** c* と ~~打消~~" `shouldBe` "タイトル と a b c と 打消"
            stripInlineMarkdownForSlug "*a `b*c` d* and *x\\*y*" `shouldBe` "a b*c d and x*y"
            stripInlineMarkdownForSlug "[![Logo](logo.png)](https://example.com) [Wiki](https://en.wikipedia.org/wiki/Foo_(bar))"
                `shouldBe` "Logo Wiki"
            stripInlineMarkdownForSlug "![*alt*](img.png) <mailto:user@example.com> snake_case"
                `shouldBe` "*alt* user@example.com snake_case"
            -- M21 Phase 3: invalid link destinations, nested links, unclosed ***/___, tabs, and angle autolinks
            stripInlineMarkdownForSlug "[foo](bar baz) [empty]() [[inner](https://a.example)](https://b.example)"
                `shouldBe` "[foo](bar baz) [empty]() [inner](https://a.example)"
            stripInlineMarkdownForSlug "***unclosed and ___unclosed"
                `shouldBe` "***unclosed and ___unclosed"
            stripInlineMarkdownForSlug "*\tnot emph\t* <mailto:> <https://example.com>"
                `shouldBe` "*\tnot emph\t* <mailto:> https://example.com"
            let (s1, u1) = assignUniqueSlug Set.empty "Foo"
                (s2, u2) = assignUniqueSlug u1 "Foo"
                (s3, _)  = assignUniqueSlug u2 "Foo 1"
            [s1, s2, s3] `shouldBe` ["foo", "foo-1", "foo-1-1"]

        it "satisfies non-emptiness, safe characters, and idempotency (QuickCheck)" $
            property $ \ str ->
                let slug :: Text
                    slug = slugifyHeading (Txt.pack str)
                in  not (Txt.null slug)
                        && not (Txt.any Char.isControl slug)
                        && not (Txt.any Char.isSpace slug)
                        && slugifyHeading slug == slug

        it "prefixes heading anchor IDs idempotently and handles bare autolinks, escapes, and arbitrary markdown syntax" $ do
            toHeadingAnchorId "intro" `shouldBe` headingAnchorPrefix <> "intro"
            toHeadingAnchorId (headingAnchorPrefix <> "intro") `shouldBe` headingAnchorPrefix <> "intro"
            toHeadingAnchorId (toHeadingAnchorId "第1章-導入") `shouldBe` headingAnchorPrefix <> "第1章-導入"
            stripInlineMarkdownForSlug "See https://example.com/path_(1). and \\*lit\\* and `` `code` ``"
                `shouldBe` "See https://example.com/path_(1). and *lit* and `code`"
            stripInlineMarkdownForSlug "日本語_テスト_文字列 と foo_bar_baz"
                `shouldBe` "日本語テスト文字列 と foo_bar_baz"
            stripInlineMarkdownForSlug "第一章 ｜序曲《プロローグ》 と 漢字《かんじ》 と {東京|とうきょう} と 《《強調》》"
                `shouldBe` "第一章 序曲 と 漢字 と 東京 と 強調"
            stripInlineMarkdownForSlug "漢字｜《カッコ》 と ｜《《非傍点》》 と 漢字\\《抑止》"
                `shouldBe` "漢字《カッコ》 と 《《非傍点》》 と 漢字《抑止》"

        it "handles pathological long malformed headings in linear time without losing subsequent valid syntax (M33 Phase 2)" $ do
            -- Unclosed emphasis, brackets, link parens, and repeated backticks must finish in O(N)
            let manyStars :: Text
                manyStars = Txt.replicate 8000 "*a "
                manyUnderscores :: Text
                manyUnderscores = Txt.replicate 8000 "_a "
                manyTildes :: Text
                manyTildes = Txt.replicate 8000 "~~a "
                manyBrackets :: Text
                manyBrackets = Txt.replicate 8000 "[" <> "[ok](https://example.com)"
                manyOpenParens :: Text
                manyOpenParens = Txt.replicate 4000 "[a](" <> "[ok](https://example.com)"
                manyPairedTicks :: Text
                manyPairedTicks = Txt.replicate 4000 "`a "
                manyMixed :: Text
                manyMixed = Txt.replicate 4000 "` * _ ~~ [ ![ " <> "**end**"
                nestedBalancedBrackets :: Text
                nestedBalancedBrackets = Txt.replicate 4000 "[" <> Txt.replicate 4000 "]"
                nestedInvalidDestParens :: Text
                nestedInvalidDestParens = Txt.replicate 2000 "[a](" <> "x bad" <> Txt.replicate 2000 ")"
                nestedUnclosedAngleDest :: Text
                nestedUnclosedAngleDest = Txt.replicate 2000 "[a](<" <> "no-gt" <> Txt.replicate 2000 ")"
            stripInlineMarkdownForSlug manyStars `shouldBe` manyStars
            stripInlineMarkdownForSlug manyUnderscores `shouldBe` manyUnderscores
            stripInlineMarkdownForSlug manyTildes `shouldBe` manyTildes
            stripInlineMarkdownForSlug manyBrackets `shouldBe` (Txt.replicate 8000 "[" <> "ok")
            stripInlineMarkdownForSlug manyOpenParens `shouldBe` (Txt.replicate 4000 "[a](" <> "ok")
            stripInlineMarkdownForSlug manyPairedTicks `shouldBe` Txt.replicate 2000 "a a "
            Txt.isSuffixOf "end" (stripInlineMarkdownForSlug manyMixed) `shouldBe` True
            stripInlineMarkdownForSlug nestedBalancedBrackets `shouldBe` nestedBalancedBrackets
            stripInlineMarkdownForSlug nestedInvalidDestParens `shouldBe` nestedInvalidDestParens
            stripInlineMarkdownForSlug nestedUnclosedAngleDest `shouldBe` nestedUnclosedAngleDest
            -- Escaped brackets and angle-bracket destinations with valid titles still resolve cleanly
            stripInlineMarkdownForSlug "[foo\\]bar](https://example.com) [ang](<https://example.com/a b> \"t\")"
                `shouldBe` "foo]bar ang"
            -- Early whitespace rejection must not poison subsequent valid emphasis
            stripInlineMarkdownForSlug "* not emph *real*" `shouldBe` "* not emph real"

        it "satisfies toHeadingAnchorId idempotency and stripInlineMarkdownForSlug safety (QuickCheck)" $
            forAll (listOf (elements ("abc日本語漢字々 123*_~`[]()<>\\!:/.-｜|《》{}" :: [Char]))) $ \ rawChars ->
                let rawTxt :: Text
                    rawTxt = Txt.pack rawChars
                    stripped :: Text
                    stripped = stripInlineMarkdownForSlug rawTxt
                    slug :: Text
                    slug = slugifyHeading stripped
                    anchorId :: Text
                    anchorId = toHeadingAnchorId slug
                in  Txt.isPrefixOf headingAnchorPrefix anchorId
                        && toHeadingAnchorId anchorId == anchorId
                        && not (Txt.null slug)
                        && not (Txt.any Char.isControl anchorId)
                        && not (Txt.any Char.isSpace anchorId)

    describe "Ruby and bouten pure core (TamaTsuzura.Common.Ruby)" $ do
        it "classifies BMP, supplementary CJK kanji, and idiomatic symbols accurately" $ do
            isRubyKanjiChar '漢' `shouldBe` True
            isRubyKanjiChar '々' `shouldBe` True
            isRubyKanjiChar '〆' `shouldBe` True
            isRubyKanjiChar '〇' `shouldBe` True
            isRubyKanjiChar 'ヶ' `shouldBe` True
            isRubyKanjiChar 'ヵ' `shouldBe` True
            isRubyKanjiChar '\x2000B' `shouldBe` True  -- CJK Ext B
            isRubyKanjiChar '\x2EBF0' `shouldBe` True  -- CJK Ext I
            isRubyKanjiChar '\x30000' `shouldBe` True  -- CJK Ext G
            isRubyKanjiChar 'あ' `shouldBe` False
            isRubyKanjiChar 'ア' `shouldBe` False
            isRubyKanjiChar 'A' `shouldBe` False

        it "validates low-level bouten, escape, explicit ruby, brace ruby, and kanji shorthand matchers" $ do
            matchBoutenAt "《《強調》》後" `shouldBe` MatchFound "強調" "後"
            matchBoutenAt "《《   》》" `shouldBe` MatchRejected
            matchBoutenAt "《《《強調》》》" `shouldBe` MatchRejected
            matchBoutenAt "《《未閉鎖" `shouldBe` MatchUnclosedEof

            matchAozoraEscapeAt "｜《カッコ》" `shouldBe` Just ("《", "カッコ》")
            matchAozoraEscapeAt "|《《傍点抑止》》" `shouldBe` Just ("《《", "傍点抑止》》")
            matchAozoraEscapeAt "｜《未閉鎖" `shouldBe` Just ("《", "未閉鎖")

            matchExplicitAozoraRubyAt "｜親文字《ルビ》後" `shouldBe` MatchFound ("親文字", "ルビ") "後"
            matchExplicitAozoraRubyAt "|親文字《ルビ》後" `shouldBe` MatchFound ("親文字", "ルビ") "後"
            matchExplicitAozoraRubyAt "| 《注記》" `shouldBe` MatchRejected
            matchExplicitAozoraRubyAt ("｜" <> Txt.replicate 64 "漢" <> "《" <> Txt.replicate 128 "あ" <> "》")
                `shouldBe` MatchFound (Txt.replicate 64 "漢", Txt.replicate 128 "あ") ""
            matchExplicitAozoraRubyAt ("｜" <> Txt.replicate 65 "漢" <> "《r》") `shouldBe` MatchRejected
            matchExplicitAozoraRubyAt ("｜漢《" <> Txt.replicate 129 "あ" <> "》") `shouldBe` MatchRejected

            matchBraceRubyAt "{東京|とうきょう}後" `shouldBe` MatchFound ("東京", "とうきょう") "後"
            matchBraceRubyAt "{a|b|c}" `shouldBe` MatchRejected
            matchBraceRubyAt "{ |r}" `shouldBe` MatchRejected
            matchBraceRubyAt "{b| }" `shouldBe` MatchRejected

            matchKanjiShorthandRubyAt "これは漢字" "《かんじ》です"
                `shouldBe` MatchFound ("これは", "漢字", "かんじ") "です"
            matchKanjiShorthandRubyAt "これはかな" "《ルビ》"
                `shouldBe` MatchRejected
            matchKanjiShorthandRubyAt (Txt.replicate 65 "漢") "《かん》"
                `shouldBe` MatchRejected

        it "normalizes mixed ruby/bouten styles, falls back on incompatible characters, and converts backslash escapes on request" $ do
            let sample :: Text
                sample = "｜漢字《かんじ》と|魔法《マジック》と{超電磁砲|レールガン}と昨日｜今日《きょう》と《《強調》》"
            normalizeRubyText defaultRubyConvertOptions sample
                `shouldBe` "漢字《かんじ》と魔法《マジック》と超電磁砲《レールガン》と昨日｜今日《きょう》と《《強調》》"
            normalizeRubyText (defaultRubyConvertOptions { rubyStyle = RubyAozoraExplicit }) sample
                `shouldBe` "｜漢字《かんじ》と｜魔法《マジック》と｜超電磁砲《レールガン》と昨日｜今日《きょう》と《《強調》》"
            normalizeRubyText (defaultRubyConvertOptions { rubyStyle = RubyHalfPipeAozora }) sample
                `shouldBe` "|漢字《かんじ》と|魔法《マジック》と|超電磁砲《レールガン》と昨日|今日《きょう》と《《強調》》"
            normalizeRubyText (defaultRubyConvertOptions { rubyStyle = RubyMarkdownBrace }) sample
                `shouldBe` "{漢字|かんじ}と{魔法|マジック}と{超電磁砲|レールガン}と昨日{今日|きょう}と《《強調》》"

            -- Bouten modes (including idempotent RubyAozoraAuto + BoutenToRubyDots)
            let narouOpts :: RubyConvertOptions
                narouOpts = RubyConvertOptions RubyAozoraAuto BoutenToRubyDots True
            normalizeRubyText narouOpts "前《《強調》》と漢字\\《カッコ》"
                `shouldBe` "前｜強《・》調《・》と漢字｜《カッコ》"
            normalizeRubyText narouOpts (normalizeRubyText narouOpts "前《《強調》》と漢字\\《カッコ》")
                `shouldBe` "前｜強《・》調《・》と漢字｜《カッコ》"

            normalizeRubyText (defaultRubyConvertOptions { boutenMode = BoutenToAozoraNote }) "これは《《強調》》です"
                `shouldBe` "これは強調［＃「強調」に傍点］です"
            normalizeRubyText (defaultRubyConvertOptions { boutenMode = BoutenStrip }) "これは《《強調》》です"
                `shouldBe` "これは強調です"

            -- Incompatible characters fall back safely instead of producing invalid syntax
            normalizeRubyText (defaultRubyConvertOptions { rubyStyle = RubyMarkdownBrace }) "｜a{b}《r》"
                `shouldBe` "｜a{b}《r》"
            normalizeRubyText (defaultRubyConvertOptions { rubyStyle = RubyAozoraExplicit }) "{a｜b|r}"
                `shouldBe` "{a｜b|r}"
            -- BoutenToRubyDots skips spaces and forbidden base characters for target style
            formatBoutenToken RubyMarkdownBrace BoutenToRubyDots Nothing "a b|"
                `shouldBe` "{a|・} {b|・}|"
            formatRubyToken RubyAozoraAuto (Just '昨') "今日" "きょう"
                `shouldBe` Just "｜今日《きょう》"

            -- Code fences and inline code spans are strictly protected
            let withCode :: Text
                withCode = Txt.unlines
                    [ "本文 {漢字|かんじ} と `{保護|ほご}`"
                    , "```"
                    , "{コード内|こーどない} 《《保護》》 漢字\\《保護》"
                    , "```"
                    , "後続 {東京|とうきょう}"
                    ]
            normalizeRubyText narouOpts withCode
                `shouldBe` Txt.unlines
                    [ "本文 漢字《かんじ》 と `{保護|ほご}`"
                    , "```"
                    , "{コード内|こーどない} 《《保護》》 漢字\\《保護》"
                    , "```"
                    , "後続 東京《とうきょう》"
                    ]

        it "preserves full-document context (preceding kanji, UTF-16 offsets, code fences) for selection-range transforms and stripping" $ do
            -- Selecting only "{今日|きょう}" immediately after kanji "昨日" preserves explicit "｜" under RubyAozoraAuto
            let txt1 :: Text
                txt1 = "昨日{今日|きょう}と{明日|あした}"
                (res1, mNextSel1) = normalizeRubyTextInUtf16Range defaultRubyConvertOptions (Just (2, 10)) txt1
            res1 `shouldBe` "昨日｜今日《きょう》と{明日|あした}"
            mNextSel1 `shouldBe` Just (2, 10)

            -- UTF-16 surrogate pair (emoji = 2 code units) before selection
            let txtEmoji :: Text
                txtEmoji = "📝{漢字|かんじ}"
                (resEmoji, mSelEmoji) = normalizeRubyTextInUtf16Range defaultRubyConvertOptions (Just (2, 10)) txtEmoji
            resEmoji `shouldBe` "📝漢字《かんじ》"
            mSelEmoji `shouldBe` Just (2, 9)

            -- Selection inside fenced code block stays protected
            let fenced :: Text
                fenced = "```\n{保護|ほご}\n```\n"
                (resFenced, _) = normalizeRubyTextInUtf16Range defaultRubyConvertOptions (Just (4, 11)) fenced
            resFenced `shouldBe` fenced

            -- Stripping ruby with/without bouten
            stripRubyText False "｜漢字《かんじ》と{東京|とうきょう}と《《強調》》と`{残す|のこす}`"
                `shouldBe` "漢字と東京と《《強調》》と`{残す|のこす}`"
            stripRubyText True "｜漢字《かんじ》と{東京|とうきょう}と《《強調》》"
                `shouldBe` "漢字と東京と強調"
            let (strippedSel, mStrippedRange) = stripRubyTextInUtf16Range False (Just (0, 8)) "{漢字|かんじ}{東京|とうきょう}"
            strippedSel `shouldBe` "漢字{東京|とうきょう}"
            mStrippedRange `shouldBe` Just (0, 2)

        it "preserves meaning and idempotency after open pipes, escaped backslash pairs, and over-64-char unclosed openers" $ do
            -- Preceding unclosed pipe must prevent RubyAozoraAuto from omitting explicit '｜'
            normalizeRubyText defaultRubyConvertOptions "|あ{漢字|かんじ}"
                `shouldBe` "|あ｜漢字《かんじ》"
            normalizeRubyText defaultRubyConvertOptions "|あ｜漢字《かんじ》"
                `shouldBe` "|あ｜漢字《かんじ》"
            let dotOpts :: RubyConvertOptions
                dotOpts = defaultRubyConvertOptions { boutenMode = BoutenToRubyDots }
            normalizeRubyText dotOpts "|あ《《強》》" `shouldBe` "|あ｜強《・》"
            normalizeRubyText dotOpts "《《| 漢》》" `shouldBe` "| ｜漢《・》"
            formatBoutenToken RubyAozoraAuto BoutenToRubyDots Nothing "| 漢" `shouldBe` "| ｜漢《・》"

            -- Self-contained escaped backslash pair "\\" must not suppress following ruby/bouten formatting
            normalizeRubyText dotOpts "\\\\《《あ》》" `shouldBe` "\\\\｜あ《・》"
            normalizeRubyText (dotOpts { rubyStyle = RubyAozoraExplicit }) "\\\\《《強調》》"
                `shouldBe` "\\\\｜強《・》｜調《・》"
            normalizeRubyText (defaultRubyConvertOptions { rubyStyle = RubyMarkdownBrace }) "\\\\｜漢字《かんじ》"
                `shouldBe` "\\\\{漢字|かんじ}"

            -- Over-64-char unclosed openers must not suppress subsequent valid ruby tokens
            let longPrefixPipe :: Text
                longPrefixPipe = "｜" <> Txt.replicate 70 "a" <> "{漢字|かんじ}"
                longPrefixBrace :: Text
                longPrefixBrace = "{" <> Txt.replicate 70 "a" <> "{漢字|かんじ}"
            normalizeRubyText defaultRubyConvertOptions longPrefixPipe
                `shouldBe` ("｜" <> Txt.replicate 70 "a" <> "｜漢字《かんじ》")
            normalizeRubyText defaultRubyConvertOptions longPrefixBrace
                `shouldBe` ("{" <> Txt.replicate 70 "a" <> "漢字《かんじ》")

            -- Linear-time stress check on hostile long unclosed pipe runs and dense ruby lines
            let hostilePipes :: Text
                hostilePipes = Txt.replicate 500 ("｜" <> Txt.replicate 70 "a")
                denseRuby :: Text
                denseRuby = Txt.replicate 1000 "{漢|a}"
            normalizeRubyText defaultRubyConvertOptions hostilePipes `shouldBe` hostilePipes
            normalizeRubyText defaultRubyConvertOptions denseRuby `shouldBe` Txt.replicate 1000 "漢《a》"

            -- Unclosed '{' before ruby/bouten must not collide with RubyHalfPipeAozora's ASCII '|' into a new brace ruby
            let halfPipeOpts :: RubyConvertOptions
                halfPipeOpts = RubyConvertOptions RubyHalfPipeAozora BoutenToRubyDots False
                halfPipeKeepOpts :: RubyConvertOptions
                halfPipeKeepOpts = RubyConvertOptions RubyHalfPipeAozora BoutenKeepKakuyomu False
                openBraceCollision :: Text
                openBraceCollision = "{a｜1字漢}}《}｜》"
                openBraceChained :: Text
                openBraceChained = "{a｜漢《かん》｜次}《つぎ》"
            normalizeRubyText halfPipeOpts openBraceCollision `shouldBe` openBraceCollision
            normalizeRubyText halfPipeOpts openBraceChained `shouldBe` openBraceChained
            -- BoutenToRubyDots under openBrace falls back to fullwidth '｜' to preserve emphasis without colliding with '{'
            normalizeRubyText halfPipeOpts "{a《《漢》》}" `shouldBe` "{a｜漢《・》}"
            normalizeRubyText halfPipeOpts (normalizeRubyText halfPipeOpts "{a《《漢》》}") `shouldBe` "{a｜漢《・》}"
            -- Bouten containing '{' or '}' tracks token-aware openBrace without leaking '{' from formatted ruby tokens
            normalizeRubyText halfPipeOpts "《《{》》｜漢《かん》" `shouldBe` "|{《・》|漢《かん》"
            normalizeRubyText halfPipeOpts (normalizeRubyText halfPipeOpts "《《{》》｜漢《かん》") `shouldBe` "|{《・》|漢《かん》"
            normalizeRubyText halfPipeOpts "{a《《b}c{》》｜漢《かん》" `shouldBe` "{a｜b《・》｜}《・》|c《・》|{《・》|漢《かん》"
            normalizeRubyText halfPipeOpts (normalizeRubyText halfPipeOpts "{a《《b}c{》》｜漢《かん》") `shouldBe` "{a｜b《・》｜}《・》|c《・》|{《・》|漢《かん》"
            normalizeRubyText halfPipeKeepOpts "《《{》》｜漢《かん》" `shouldBe` "《《{》》|漢《かん》"
            -- Escaped '\{' must not trigger openBrace suppression
            normalizeRubyText halfPipeOpts "\\{《《漢》》}" `shouldBe` "\\{|漢《・》}"
            normalizeRubyText halfPipeOpts "\\{｜漢《かん》}" `shouldBe` "\\{|漢《かん》}"
            -- openBrace reset paths: '}', inline code, ASCII '|', escaped '\}', and '}' across 256-char flush boundary
            normalizeRubyText halfPipeOpts "{a}｜漢《かん》" `shouldBe` "{a}|漢《かん》"
            normalizeRubyText halfPipeOpts "{a`x`｜漢《かん》" `shouldBe` "{a`x`|漢《かん》"
            normalizeRubyText halfPipeOpts "{a|b｜漢《かん》" `shouldBe` "{a|b|漢《かん》"
            normalizeRubyText halfPipeOpts "{a\\}｜漢《かん》" `shouldBe` "{a\\}|漢《かん》"
            let flushedBraceReset :: Text
                flushedBraceReset = "{" <> Txt.replicate 210 "a" <> "}" <> Txt.replicate 80 "b" <> "｜漢《かん》"
            normalizeRubyText halfPipeOpts flushedBraceReset
                `shouldBe` ("{" <> Txt.replicate 210 "a" <> "}" <> Txt.replicate 80 "b" <> "|漢《かん》")

        it "handles bouten idempotency edge cases (nested {a|b}, adjacent backticks, fence creation, and boundary tokens)" $ do
            let allOpts :: [RubyConvertOptions]
                allOpts =
                    [ RubyConvertOptions st bm convBs
                    | st     <- [minBound .. maxBound]
                    , bm     <- [minBound .. maxBound]
                    , convBs <- [False, True]
                    ]
                assertIdempotent :: Text -> IO ()
                assertIdempotent sampleTxt =
                    mapM_
                        (\ opts ->
                            let once = normalizeRubyText opts sampleTxt
                            in  normalizeRubyText opts once `shouldBe` once
                        )
                        allOpts

            -- 1. Nested brace ruby inside bouten under BoutenStrip / BoutenToAozoraNote
            normalizeRubyText (defaultRubyConvertOptions { boutenMode = BoutenStrip }) "《《{a|b}》》"
                `shouldBe` "｜a《b》"
            normalizeRubyText (defaultRubyConvertOptions { boutenMode = BoutenToAozoraNote }) "《《{a|b}》》"
                `shouldBe` "｜a《b》［＃「｜a《b》」に傍点］"
            normalizeRubyText (RubyConvertOptions RubyMarkdownBrace BoutenStrip False) "《《{a|b}》》"
                `shouldBe` "{a|b}"

            -- 2. Backtick inside bouten adjacent to inline code span must preserve code span & stay idempotent
            normalizeRubyText (defaultRubyConvertOptions { boutenMode = BoutenStrip }) "《《`》》`｜漢《かん》`"
                `shouldBe` "《《`》》`｜漢《かん》`"
            normalizeRubyText (defaultRubyConvertOptions { boutenMode = BoutenToRubyDots }) "《《`》》`｜漢《かん》`"
                `shouldBe` "《《`》》`｜漢《かん》`"
            normalizeRubyText (defaultRubyConvertOptions { boutenMode = BoutenToAozoraNote }) "《《`{a|b}》》"
                `shouldBe` "《《`{a|b}》》"

            -- 3. Bouten expansion must never synthesize a new fenced code block delimiter
            let tildeFenceHazard :: Text
                tildeFenceHazard = "《《~~~》》\n~~~\n｜漢《かん》"
            normalizeRubyText (defaultRubyConvertOptions { boutenMode = BoutenStrip }) tildeFenceHazard
                `shouldBe` tildeFenceHazard

            -- 4. Range-limited normalization tracks converged UTF-16 selection accurately
            let rangeSrc :: Text
                rangeSrc = "前《《{a|b}》》後{c|d}"
                (rangeOut, mNextRange) =
                    normalizeRubyTextInUtf16Range
                        (defaultRubyConvertOptions { boutenMode = BoutenStrip })
                        (Just (1, 10))
                        rangeSrc
            rangeOut `shouldBe` "前｜a《b》後{c|d}"
            mNextRange `shouldBe` Just (1, 6)

            -- 5. Strict idempotency across all 32 option combinations for all adversarial edge cases
            mapM_ assertIdempotent
                [ "《《{a|b}》》"
                , "《《{漢|かん}》》"
                , "《《漢《かん》》》"
                , "《《《《強調》》》》"
                , "《《`》》`｜漢《かん》`"
                , "《《`》》a`｜漢《かん》`"
                , "《《```》》\n```\n｜漢《かん》"
                , tildeFenceHazard
                , "《《|》》a《b》"
                , "《《｜a》》《b》"
                , "《《漢》》《かん》"
                , "《《{a》》|b}"
                , "{a《《|b}》》"
                , "{a《《|》》b}"
                , "《《\\》》《"
                , "《《\\》》｜漢《かん》"
                , "《《\\》》《《強調》》"
                , "\\《《《漢|a《b》"
                , "{｜漢《かん》|｜漢《かん》|}漢《かん》"
                , "|《《a》》《b》"
                , "漢《漢《かん》`》|a《b》`"
                , "|a`b`{漢|かん}"
                , "{a|漢《かん》|b}"
                , "{x{漢|かん}|y}"
                , "{a|x{漢|かん}y}"
                , "{a`b|`c|漢《かん》}"
                , "{|漢《かん》|x}"
                , "漢《かん》|\\《｜漢《かん》漢｜``{a|b}》~~~{漢|かん}》`｜漢《かん》｜漢《かん》{》```《《{｜漢《かん》```漢》》``|a《b》"
                ]

        it "normalizes bouten and explicit ruby normally after escaped \\《 without suppressing the rest of the line" $ do
            let braceOpts :: RubyConvertOptions
                braceOpts = RubyConvertOptions RubyMarkdownBrace BoutenStrip False
                dotOpts :: RubyConvertOptions
                dotOpts = RubyConvertOptions RubyAozoraExplicit BoutenToRubyDots False
            normalizeRubyText braceOpts "\\《前置《《強調》》と｜漢字《かんじ》"
                `shouldBe` "\\《前置強調と{漢字|かんじ}"
            normalizeRubyText dotOpts "\\《前置《《強調》》"
                `shouldBe` "\\《前置｜強《・》｜調《・》"
            normalizeRubyText braceOpts "| col | \\《前置｜漢字《かんじ》 |"
                `shouldBe` "| col | \\《前置{漢字|かんじ} |"
            -- Escaped \\《 immediately after | does not parse as a ruby with base \"\\\", while \\\\《 (escaped backslash) does
            matchExplicitAozoraRubyAt "|\\《かん》" `shouldBe` MatchRejected
            matchExplicitAozoraRubyAt "|\\\\《かん》" `shouldBe` MatchFound ("\\\\", "かん") ""

        it "satisfies strict idempotency for normalizeRubyText across all RubyStyle, BoutenConvertMode, and backslash-escape combinations (QuickCheck)" $
            forAll (listOf (elements ("漢字々あa 1｜|《》{}\\_`*\n" :: [Char]))) $ \ rawChars ->
                let txt :: Text
                    txt = Txt.pack rawChars
                    allOpts :: [RubyConvertOptions]
                    allOpts =
                        [ RubyConvertOptions st bm convBs
                        | st     <- [minBound .. maxBound]
                        , bm     <- [minBound .. maxBound]
                        , convBs <- [False, True]
                        ]
                in  all (\ opts -> let once = normalizeRubyText opts txt in normalizeRubyText opts once == once) allOpts

        it "satisfies strict idempotency on adversarial structured bouten/ruby/code-span/fence fragments (QuickCheck)" $
            withMaxSuccess 1000 $
                forAll
                    (listOf (elements
                        [ "《《", "》》", "{a|b}", "{漢|かん}", "｜漢《かん》", "|a《b》", "漢《かん》"
                        , "`", "``", "```", "~~~", "\\", "｜", "|", "{", "}", "《", "》", "漢", "a", " ", "\n"
                        ]))
                    $ \ frags ->
                        let txt :: Text
                            txt = Txt.concat frags
                            allOpts :: [RubyConvertOptions]
                            allOpts =
                                [ RubyConvertOptions st bm convBs
                                | st     <- [minBound .. maxBound]
                                , bm     <- [minBound .. maxBound]
                                , convBs <- [False, True]
                                ]
                            findFailure :: Maybe (RubyConvertOptions, Text, Text)
                            findFailure = foldr step Nothing allOpts
                              where
                                step :: RubyConvertOptions -> Maybe (RubyConvertOptions, Text, Text) -> Maybe (RubyConvertOptions, Text, Text)
                                step opts acc =
                                    let once :: Text
                                        once = normalizeRubyText opts txt
                                        twice :: Text
                                        twice = normalizeRubyText opts once
                                    in  if twice == once then acc else Just (opts, once, twice)
                        in  case findFailure of
                                Nothing -> property True
                                Just (opts, once, twice) ->
                                    counterexample
                                        ("opts=" <> show opts <> "\ntxt=" <> show txt <> "\nonce=" <> show once <> "\ntwice=" <> show twice)
                                        False

    describe "TamaTsuzura.Common.InlineDiff (M53 char/word inline diff & Side-by-Side)" $ do
        it "tokenizes Japanese per character, ASCII words as units, and snake_case/ruby delimiters cleanly" $ do
            tokenizeInline "" `shouldBe` []
            tokenizeInline "吾輩は猫" `shouldBe` ["吾", "輩", "は", "猫"]
            tokenizeInline "hello world_2026" `shouldBe` ["hello", " ", "world", "_", "2026"]
            tokenizeInline "｜漢字《かんじ》" `shouldBe` ["｜", "漢", "字", "《", "か", "ん", "じ", "》"]

        it "reconstructs arbitrary strings from tokenizeInline with non-empty tokens (QuickCheck)" $
            forAll (listOf (elements ("abc123_ -あ漢｜《》。\t" :: [Char]))) $ \ chars ->
                let txt :: Text
                    txt = Txt.pack chars
                    toks :: [Text]
                    toks = tokenizeInline txt
                in  Txt.concat toks == txt && not (any Txt.null toks)

        it "highlights Japanese paragraph edits, English word edits, and ruby/snake_case edits accurately" $ do
            let jpRes :: InlineDiffResult
                jpRes = computeInlineDiff
                    "吾輩は猫である。名前はまだ無い。"
                    "吾輩は黒猫である。名前はもうある。"
            jpRes.isFallback `shouldBe` False
            jpRes.oldSegments `shouldBe`
                [ InlineSegment InlineEqual "吾輩は猫である。名前は"
                , InlineSegment InlineChanged "まだ無い"
                , InlineSegment InlineEqual "。"
                ]
            jpRes.newSegments `shouldBe`
                [ InlineSegment InlineEqual "吾輩は"
                , InlineSegment InlineChanged "黒"
                , InlineSegment InlineEqual "猫である。名前は"
                , InlineSegment InlineChanged "もうある"
                , InlineSegment InlineEqual "。"
                ]

            let enRes :: InlineDiffResult
                enRes = computeInlineDiff "The quick brown fox jumps" "The quick red fox leaps"
            enRes.isFallback `shouldBe` False
            enRes.oldSegments `shouldBe`
                [ InlineSegment InlineEqual "The quick "
                , InlineSegment InlineChanged "brown"
                , InlineSegment InlineEqual " fox "
                , InlineSegment InlineChanged "jumps"
                ]
            enRes.newSegments `shouldBe`
                [ InlineSegment InlineEqual "The quick "
                , InlineSegment InlineChanged "red"
                , InlineSegment InlineEqual " fox "
                , InlineSegment InlineChanged "leaps"
                ]

            let snakeRes :: InlineDiffResult
                snakeRes = computeInlineDiff "render_old_view" "render_new_view"
            snakeRes.isFallback `shouldBe` False
            snakeRes.oldSegments `shouldBe`
                [ InlineSegment InlineEqual "render_"
                , InlineSegment InlineChanged "old"
                , InlineSegment InlineEqual "_view"
                ]
            snakeRes.newSegments `shouldBe`
                [ InlineSegment InlineEqual "render_"
                , InlineSegment InlineChanged "new"
                , InlineSegment InlineEqual "_view"
                ]

            -- Pure suffix extension on a short sentence preserves inline diff
            let extRes :: InlineDiffResult
                extRes = computeInlineDiff "段落の冒頭。" "段落の冒頭。ここに長い追記文章を入れました。さらに続けて書きます。"
            extRes.isFallback `shouldBe` False
            extRes.oldSegments `shouldBe` [InlineSegment InlineEqual "段落の冒頭。"]
            extRes.newSegments `shouldBe`
                [ InlineSegment InlineEqual "段落の冒頭。"
                , InlineSegment InlineChanged "ここに長い追記文章を入れました。さらに続けて書きます。"
                ]

        it "handles identical lines, empty lines, whitespace-only matches, low-similarity, and maxInlineLineChars fallback safely" $ do
            computeInlineDiff "" "" `shouldBe` InlineDiffDetailed [] []
            computeInlineDiff "同一行" "同一行" `shouldBe`
                InlineDiffDetailed [InlineSegment InlineEqual "同一行"] [InlineSegment InlineEqual "同一行"]

            let emptySide :: InlineDiffResult
                emptySide = computeInlineDiff "" "新規追加"
            emptySide.isFallback `shouldBe` True
            emptySide.oldSegments `shouldBe` []
            emptySide.newSegments `shouldBe` [InlineSegment InlineChanged "新規追加"]

            -- Whitespace-only coincidence falls back to line-level
            let wsOnly :: InlineDiffResult
                wsOnly = computeInlineDiff "a b" "x y"
            wsOnly.isFallback `shouldBe` True

            -- Completely unrelated long lines sharing only particles fall back cleanly
            let unrelated :: InlineDiffResult
                unrelated = computeInlineDiff
                    "これは最初のまったく無関係な文章であり一致しない要素ばかり並ぶ。"
                    "別の話題について述べる新規の記述で共通点はごく僅かに留まる。"
            unrelated.isFallback `shouldBe` True

            -- Single line exceeding maxInlineLineChars falls back immediately without OOM
            let overLongOld :: Text
                overLongOld = Txt.replicate (maxInlineLineChars + 10) "あ"
                overLongNew :: Text
                overLongNew = "い" <> Txt.replicate (maxInlineLineChars + 9) "あ"
                overRes :: InlineDiffResult
                overRes = computeInlineDiff overLongOld overLongNew
            overRes.isFallback `shouldBe` True
            Txt.concat (map (.text) overRes.oldSegments) `shouldBe` overLongOld
            Txt.concat (map (.text) overRes.newSegments) `shouldBe` overLongNew

            -- Lines within maxInlineLineChars with > 2*maxInlineHalfDistance scattered edits hit Myers cap and fall back cleanly
            let scatteredCount :: Int
                scatteredCount = maxInlineHalfDistance + 40
                scatteredOld :: Text
                scatteredOld = Txt.concat (replicate scatteredCount "共通あ")
                scatteredNew :: Text
                scatteredNew = Txt.concat (replicate scatteredCount "共通い")
                scatteredRes :: InlineDiffResult
                scatteredRes = computeInlineDiff scatteredOld scatteredNew
            Txt.length scatteredOld `shouldSatisfy` (<= maxInlineLineChars)
            scatteredRes.isFallback `shouldBe` True
            Txt.concat (map (.text) scatteredRes.oldSegments) `shouldBe` scatteredOld
            Txt.concat (map (.text) scatteredRes.newSegments) `shouldBe` scatteredNew

        it "preserves exact old/new reconstruction, equal-text equality, and coalesced segments for computeInlineDiff (QuickCheck)" $
            let genInlineLine :: Gen Text
                genInlineLine = do
                    len <- chooseInt (0, 32)
                    chars <- vectorOf len (elements ("ab12 _-あいう猫犬。" :: [Char]))
                    pure (Txt.pack chars)

                isCoalesced :: [InlineSegment] -> Bool
                isCoalesced [] = True
                isCoalesced [s] = not (Txt.null s.text)
                isCoalesced (s1 : s2 : rest) =
                    not (Txt.null s1.text)
                        && s1.kind /= s2.kind
                        && isCoalesced (s2 : rest)
            in  forAll ((,) <$> genInlineLine <*> genInlineLine) $ \ (a, b) ->
                    let res :: InlineDiffResult
                        res = computeInlineDiff a b

                        oldEq :: Text
                        oldEq = Txt.concat [s.text | s <- res.oldSegments, s.kind == InlineEqual]

                        newEq :: Text
                        newEq = Txt.concat [s.text | s <- res.newSegments, s.kind == InlineEqual]
                    in  Txt.concat (map (.text) res.oldSegments) == a
                            && Txt.concat (map (.text) res.newSegments) == b
                            && oldEq == newEq
                            && isCoalesced res.oldSegments
                            && isCoalesced res.newSegments

        it "aligns unequal change blocks smartly and computes accurate line numbers for Unified and Side-by-Side views" $ do
            let oldTxt :: Text
                oldTxt = "前置き\n吾輩は猫である。\n結び\n"
                newTxt :: Text
                newTxt = "前置き\n新規の冒頭行。\n吾輩は犬である。\n結び\n"
                parsed :: ParsedDiff
                parsed = generateDiffWithContext 1 oldTxt newTxt

                (uHunks, uTrunc) = buildUnifiedDiffView 100 parsed
                (sHunks, sTrunc) = buildSideBySideDiffView 100 parsed
            uTrunc `shouldBe` False
            sTrunc `shouldBe` False
            length uHunks `shouldBe` 1
            length sHunks `shouldBe` 1

            -- Unified rows preserve exact order and attach inline segments to the matched pair
            case uHunks of
                [uh] -> do
                    map (\ r -> (r.oldLineNo, r.newLineNo, r.kind, r.hasInline)) uh.rows `shouldBe`
                        [ (Just 1, Just 1, ContextLine, False)
                        , (Just 2, Nothing, RemovedLine, True)
                        , (Nothing, Just 2, AddedLine, False)
                        , (Nothing, Just 3, AddedLine, True)
                        , (Just 3, Just 4, ContextLine, False)
                        ]
                _ -> expectationFailure "Expected exactly 1 unified hunk"

            -- Side-by-Side inserts empty left padding opposite the newly inserted line and pairs the edited line
            case sHunks of
                [sh] -> case sh.rows of
                    [ SbsContextRow 1 1 "前置き" True
                        , SbsChangeRow (SbsAddedOnly insertedCell)
                        , SbsChangeRow (SbsModifiedPair oldCell newCell)
                        , SbsContextRow 3 4 "結び" True
                        ] -> do
                            insertedCell.lineNumber `shouldBe` 2
                            inlineLinePlainText insertedCell.content `shouldBe` "新規の冒頭行。"
                            insertedCell.hasInline `shouldBe` False
                            oldCell.lineNumber `shouldBe` 2
                            oldCell.hasInline `shouldBe` True
                            newCell.lineNumber `shouldBe` 3
                            newCell.hasInline `shouldBe` True
                    other -> expectationFailure ("Unexpected Side-by-Side rows: " <> show other)
                _ -> expectationFailure "Expected exactly 1 side-by-side hunk"

            -- Pure insertion at file start (oldCount == 0) starts new line numbering at 1
            let insParsed :: ParsedDiff
                insParsed = generateDiffWithContext 0 "" "first\nsecond\n"
                (insSbs, _) = buildSideBySideDiffView 10 insParsed
            case insSbs of
                [sh] -> case sh.rows of
                    [SbsChangeRow (SbsAddedOnly c1), SbsChangeRow (SbsAddedOnly c2)] -> do
                        c1.lineNumber `shouldBe` 1
                        c2.lineNumber `shouldBe` 2
                    other -> expectationFailure ("Unexpected insertion rows: " <> show other)
                _ -> expectationFailure "Expected 1 hunk for pure insertion"

            -- Pure deletion at file start (newCount == 0) starts old line numbering at 1
            let delParsed :: ParsedDiff
                delParsed = generateDiffWithContext 0 "gone1\ngone2\n" ""
                (delUni, _) = buildUnifiedDiffView 10 delParsed
                (delSbs, _) = buildSideBySideDiffView 10 delParsed
            case delUni of
                [uh] -> map (\ r -> (r.oldLineNo, r.newLineNo, r.kind)) uh.rows `shouldBe`
                    [ (Just 1, Nothing, RemovedLine)
                    , (Just 2, Nothing, RemovedLine)
                    ]
                _ -> expectationFailure "Expected 1 unified hunk for pure deletion"
            case delSbs of
                [sh] -> case sh.rows of
                    [SbsChangeRow (SbsRemovedOnly c1), SbsChangeRow (SbsRemovedOnly c2)] -> do
                        c1.lineNumber `shouldBe` 1
                        c2.lineNumber `shouldBe` 2
                    other -> expectationFailure ("Unexpected deletion rows: " <> show other)
                _ -> expectationFailure "Expected 1 side-by-side hunk for pure deletion"

            -- Mid-file pure insertion (oldCount == 0, oldStart > 0) and pure deletion (newCount == 0, newStart > 0)
            let midInsParsed :: ParsedDiff
                midInsParsed = generateDiffWithContext 0 "a\nb\nc\n" "a\nb\ninserted\nc\n"
                (midInsUni, _) = buildUnifiedDiffView 10 midInsParsed
            case midInsUni of
                [uh] -> map (\ r -> (r.oldLineNo, r.newLineNo, r.content)) uh.rows `shouldBe`
                    [(Nothing, Just 3, "inserted")]
                _ -> expectationFailure "Expected 1 unified hunk for mid-file insertion"

            let midDelParsed :: ParsedDiff
                midDelParsed = generateDiffWithContext 0 "a\nb\nremoved\nc\n" "a\nb\nc\n"
                (midDelUni, _) = buildUnifiedDiffView 10 midDelParsed
            case midDelUni of
                [uh] -> map (\ r -> (r.oldLineNo, r.newLineNo, r.content)) uh.rows `shouldBe`
                    [(Just 3, Nothing, "removed")]
                _ -> expectationFailure "Expected 1 unified hunk for mid-file deletion"

        it "enforces row budget truncation on pure insertions, unequal blocks, zero/negative budgets, and maxInlinePairsPerDiff cap" $ do
            let makeLines :: Text -> Int -> Text
                makeLines prefix count =
                    Txt.unlines [prefix <> " 行番号 " <> Txt.pack (show i) | i <- [1 .. count]]
                totalPairs :: Int
                totalPairs = maxInlinePairsPerDiff + 20
                bigDiff :: ParsedDiff
                bigDiff = generateDiffWithContext 0 (makeLines "旧版" totalPairs) (makeLines "新版" totalPairs)

                -- Pure insertion > maxSmartPairBlockSize truncated at budget = 10 must emit exact 10 rows
                pureInsDiff :: ParsedDiff
                pureInsDiff = generateDiffWithContext 0 "" (makeLines "追加" 25)
                (uPureIns, uPureInsTrunc) = buildUnifiedDiffView 10 pureInsDiff
                (sPureIns, sPureInsTrunc) = buildSideBySideDiffView 10 pureInsDiff
            uPureInsTrunc `shouldBe` True
            sum (map (length . (.rows)) uPureIns) `shouldBe` 10
            sPureInsTrunc `shouldBe` True
            sum (map (length . (.rows)) sPureIns) `shouldBe` 10

            -- Unequal large block (3 removed + 25 added) truncated at budget = 10 must emit exact 10 rows (3 rem + 7 add)
            let unequalDiff :: ParsedDiff
                unequalDiff = generateDiffWithContext 0 (makeLines "削除" 3) (makeLines "追加" 25)
                (uUnequal, uUnequalTrunc) = buildUnifiedDiffView 10 unequalDiff
                (sUnequal, sUnequalTrunc) = buildSideBySideDiffView 10 unequalDiff
            uUnequalTrunc `shouldBe` True
            sum (map (length . (.rows)) uUnequal) `shouldBe` 10
            sUnequalTrunc `shouldBe` True
            sum (map (length . (.rows)) sUnequal) `shouldBe` 10

            -- Zero and negative budgets emit 0 rows with truncated = True on non-empty diffs
            buildUnifiedDiffView 0 pureInsDiff `shouldBe` ([], True)
            buildUnifiedDiffView (-5) pureInsDiff `shouldBe` ([], True)
            buildSideBySideDiffView 0 pureInsDiff `shouldBe` ([], True)
            buildSideBySideDiffView (-5) pureInsDiff `shouldBe` ([], True)
            buildUnifiedDiffView 0 (ParsedDiff []) `shouldBe` ([], False)
            buildSideBySideDiffView 0 (ParsedDiff []) `shouldBe` ([], False)

            -- Row budget truncates strictly at budget
            let (uClip, uTrunc) = buildUnifiedDiffView 5 bigDiff
                (sClip, sTrunc) = buildSideBySideDiffView 5 bigDiff
            uTrunc `shouldBe` True
            sum (map (length . (.rows)) uClip) `shouldBe` 5
            sTrunc `shouldBe` True
            sum (map (length . (.rows)) sClip) `shouldBe` 5

            -- Full Side-by-Side renders all rows while capping inline evaluations at maxInlinePairsPerDiff
            let (sAll, sAllTrunc) = buildSideBySideDiffView maxBound bigDiff
                allRows :: [SideBySideDisplayRow]
                allRows = concatMap (.rows) sAll
                inlineRowsCount :: Int
                inlineRowsCount = length
                    [ ()
                    | SbsChangeRow (SbsModifiedPair l r) <- allRows
                    , l.hasInline || r.hasInline
                    ]
            sAllTrunc `shouldBe` False
            length allRows `shouldBe` totalPairs
            inlineRowsCount `shouldSatisfy` (<= maxInlinePairsPerDiff)

        it "satisfies exact row-budget truncation invariants across arbitrary budgets for Unified and Side-by-Side (QuickCheck)" $
            forAll ((,,) <$> genDiffText <*> genDiffText <*> chooseInt (-2, 40)) $ \ (oldTxt, newTxt, budget) ->
                let parsed :: ParsedDiff
                    parsed = generateDiffWithContext 1 oldTxt newTxt

                    (uHunks, uTrunc) = buildUnifiedDiffView budget parsed
                    (sHunks, sTrunc) = buildSideBySideDiffView budget parsed

                    uTotal :: Int
                    uTotal = sum (map (length . (.rows)) uHunks)

                    sTotal :: Int
                    sTotal = sum (map (length . (.rows)) sHunks)

                    checkBudget :: Int -> Bool -> Bool -> Bool -> Bool
                    checkBudget total trunc nonEmptyHunksOk hasHunks
                        | budget <= 0 = total == 0 && trunc == hasHunks
                        | trunc       = total == budget && nonEmptyHunksOk
                        | otherwise   = total <= budget && nonEmptyHunksOk
                in  checkBudget uTotal uTrunc (not (any (null . (.rows)) uHunks)) (not (null parsed.hunks))
                        && checkBudget sTotal sTrunc (not (any (null . (.rows)) sHunks)) (not (null parsed.hunks))

        it "preserves exact hunk lines and monotonic line numbers for both Unified and Side-by-Side projections (QuickCheck)" $
            forAll ((,) <$> genDiffText <*> genDiffText) $ \ (oldTxt, newTxt) ->
                let parsed :: ParsedDiff
                    parsed = generateDiffWithContext 2 oldTxt newTxt

                    (uHunks, uTrunc) = buildUnifiedDiffView maxBound parsed
                    (sHunks, sTrunc) = buildSideBySideDiffView maxBound parsed

                    checkUnifiedHunk :: UnifiedHunkView -> Bool
                    checkUnifiedHunk uh =
                        let expectedLines :: [(DiffLineKind, Text, Bool)]
                            expectedLines = map (\ dl -> (dl.kind, dl.content, dl.hasNewline)) uh.hunk.lines
                            actualLines :: [(DiffLineKind, Text, Bool)]
                            actualLines = map (\ r -> (r.kind, r.content, r.hasNewline)) uh.rows
                            segOk :: Bool
                            segOk = all (\ r -> Txt.concat (map (.text) r.segments) == r.content) uh.rows
                            oldNos :: [Int]
                            oldNos = [n | r <- uh.rows, Just n <- [r.oldLineNo]]
                            newNos :: [Int]
                            newNos = [n | r <- uh.rows, Just n <- [r.newLineNo]]
                        in  actualLines == expectedLines
                                && segOk
                                && isStrictlyAscending oldNos
                                && isStrictlyAscending newNos
                                && length oldNos == uh.hunk.oldCount
                                && length newNos == uh.hunk.newCount

                    checkSbsHunk :: SideBySideHunkView -> Bool
                    checkSbsHunk sh =
                        let expectedOld :: [(Text, Bool)]
                            expectedOld = [(dl.content, dl.hasNewline) | dl <- sh.hunk.lines, dl.kind /= AddedLine]
                            expectedNew :: [(Text, Bool)]
                            expectedNew = [(dl.content, dl.hasNewline) | dl <- sh.hunk.lines, dl.kind /= RemovedLine]

                            actualOld :: [(Text, Bool)]
                            actualOld = concatMap extractOld sh.rows
                            actualNew :: [(Text, Bool)]
                            actualNew = concatMap extractNew sh.rows

                            oldNos :: [Int]
                            oldNos = concatMap extractOldNo sh.rows
                            newNos :: [Int]
                            newNos = concatMap extractNewNo sh.rows

                            segOk :: Bool
                            segOk = all checkSbsSeg sh.rows
                        in  actualOld == expectedOld
                                && actualNew == expectedNew
                                && isStrictlyAscending oldNos
                                && isStrictlyAscending newNos
                                && segOk

                    extractOld :: SideBySideDisplayRow -> [(Text, Bool)]
                    extractOld (SbsContextRow _ _ c nl)                  = [(c, nl)]
                    extractOld (SbsChangeRow (SbsRemovedOnly cell))      = [(inlineLinePlainText cell.content, cell.hasNewline)]
                    extractOld (SbsChangeRow (SbsModifiedPair cell _))   = [(inlineLinePlainText cell.content, cell.hasNewline)]
                    extractOld (SbsChangeRow SbsAddedOnly{})             = []

                    extractNew :: SideBySideDisplayRow -> [(Text, Bool)]
                    extractNew (SbsContextRow _ _ c nl)                  = [(c, nl)]
                    extractNew (SbsChangeRow (SbsAddedOnly cell))        = [(inlineLinePlainText cell.content, cell.hasNewline)]
                    extractNew (SbsChangeRow (SbsModifiedPair _ cell))   = [(inlineLinePlainText cell.content, cell.hasNewline)]
                    extractNew (SbsChangeRow SbsRemovedOnly{})           = []

                    extractOldNo :: SideBySideDisplayRow -> [Int]
                    extractOldNo (SbsContextRow o _ _ _)                 = [o]
                    extractOldNo (SbsChangeRow (SbsRemovedOnly cell))    = [cell.lineNumber]
                    extractOldNo (SbsChangeRow (SbsModifiedPair cell _)) = [cell.lineNumber]
                    extractOldNo (SbsChangeRow SbsAddedOnly{})           = []

                    extractNewNo :: SideBySideDisplayRow -> [Int]
                    extractNewNo (SbsContextRow _ n _ _)                 = [n]
                    extractNewNo (SbsChangeRow (SbsAddedOnly cell))      = [cell.lineNumber]
                    extractNewNo (SbsChangeRow (SbsModifiedPair _ cell)) = [cell.lineNumber]
                    extractNewNo (SbsChangeRow SbsRemovedOnly{})         = []

                    checkCellSeg :: DiffSideCell -> Bool
                    checkCellSeg c = Txt.concat (map (.text) c.segments) == inlineLinePlainText c.content

                    checkSbsSeg :: SideBySideDisplayRow -> Bool
                    checkSbsSeg SbsContextRow{}                          = True
                    checkSbsSeg (SbsChangeRow (SbsRemovedOnly l))        = checkCellSeg l
                    checkSbsSeg (SbsChangeRow (SbsAddedOnly r))          = checkCellSeg r
                    checkSbsSeg (SbsChangeRow (SbsModifiedPair l r))     = checkCellSeg l && checkCellSeg r
                in  not uTrunc
                        && not sTrunc
                        && length uHunks == length parsed.hunks
                        && length sHunks == length parsed.hunks
                        && all checkUnifiedHunk uHunks
                        && all checkSbsHunk sHunks

        it "computes inline diff for 3-way merge conflict blocks with exact reconstruction and fallback limits" $ do
            let singleView :: ConflictInlineView
                singleView = computeConflictInline ["吾輩は黒猫である。\n"] ["吾輩は白猫である。\n"]
            singleView.isFallback `shouldBe` False
            singleView.oursLines `shouldBe`
                [ [ InlineSegment InlineEqual "吾輩は"
                  , InlineSegment InlineChanged "黒"
                  , InlineSegment InlineEqual "猫である。\n"
                  ]
                ]
            singleView.theirsLines `shouldBe`
                [ [ InlineSegment InlineEqual "吾輩は"
                  , InlineSegment InlineChanged "白"
                  , InlineSegment InlineEqual "猫である。\n"
                  ]
                ]

            -- Multi-line conflict with shared context line, inline-edited pair, and unpaired extra line
            let multiView :: ConflictInlineView
                multiView = computeConflictInline
                    ["共通行\n", "ローカル版テキスト\n"]
                    ["共通行\n", "新規挿入行\n", "サーバ版テキスト\n"]
            multiView.isFallback `shouldBe` False
            length multiView.oursLines `shouldBe` 2
            length multiView.theirsLines `shouldBe` 3
            Txt.concat (concatMap (map (.text)) multiView.oursLines) `shouldBe` "共通行\nローカル版テキスト\n"
            Txt.concat (concatMap (map (.text)) multiView.theirsLines) `shouldBe` "共通行\n新規挿入行\nサーバ版テキスト\n"

            -- EOF trailing-newline-only difference preserves exact newline tokens on both sides
            let eofView :: ConflictInlineView
                eofView = computeConflictInline ["abc\n"] ["abc"]
            eofView.isFallback `shouldBe` False
            eofView.oursLines `shouldBe` [[InlineSegment InlineEqual "abc\n"]]
            eofView.theirsLines `shouldBe` [[InlineSegment InlineEqual "abc"]]

            -- Empty side or > maxConflictInlineLines falls back safely
            (computeConflictInline [] ["追加\n"]).isFallback `shouldBe` True
            let tooMany :: [Text]
                tooMany = [Txt.pack (show i) <> "\n" | i <- [1 .. maxConflictInlineLines + 1]]
                manyView :: ConflictInlineView
                manyView = computeConflictInline tooMany (map ("x" <>) tooMany)
            manyView.isFallback `shouldBe` True
            Txt.concat (concatMap (map (.text)) manyView.oursLines) `shouldBe` Txt.concat tooMany

        it "reconstructs exact ours/theirs text with coalesced segments for computeConflictInline across arbitrary line lists (QuickCheck)" $
            let isCoalesced :: [InlineSegment] -> Bool
                isCoalesced [] = True
                isCoalesced [s] = not (Txt.null s.text)
                isCoalesced (s1 : s2 : rest) =
                    not (Txt.null s1.text)
                        && s1.kind /= s2.kind
                        && isCoalesced (s2 : rest)
            in  forAll ((,) <$> genDiffText <*> genDiffText) $ \ (a, b) ->
                    let oLines :: [Text]
                        oLines = splitLinesPreserveNewlines a
                        tLines :: [Text]
                        tLines = splitLinesPreserveNewlines b
                        view :: ConflictInlineView
                        view = computeConflictInline oLines tLines
                    in  length view.oursLines == length oLines
                            && length view.theirsLines == length tLines
                            && all isCoalesced view.oursLines
                            && all isCoalesced view.theirsLines
                            && Txt.concat (concatMap (map (.text)) view.oursLines) == a
                            && Txt.concat (concatMap (map (.text)) view.theirsLines) == b

    describe "M54 User Preferences & Cursor Sync (Common.Preferences)" $ do
        it "round-trips SyncedDisplaySettings, UserPreferencesResponse, and cursor DTOs through JSON and rejects invalid enums" $ do
            let disp :: SyncedDisplaySettings
                disp = defaultSyncedDisplaySettings
                    { theme                   = ThemeDark
                    , fontSize                = FontLarge
                    , fontFamily              = FontFamilySerif
                    , lineHeight              = LineHeightRelaxed
                    , contentWidth            = ContentWidthReadable
                    , showLineNumbers         = False
                    , lineWrapping            = False
                    , typewriterScroll        = True
                    , showInvisibles          = True
                    , scrollSyncEnabled       = False
                    , previewWritingDirection = WritingVertical
                    }
            Aeson.decode (Aeson.encode disp) `shouldBe` Just disp
            -- M70 Phase 2: Sepia / High-Contrast themes & XL font size round-trip and wire names
            let sepiaXl :: SyncedDisplaySettings
                sepiaXl = defaultSyncedDisplaySettings
                    { theme    = ThemeSepia
                    , fontSize = FontXLarge
                    }
                highContrast :: SyncedDisplaySettings
                highContrast = defaultSyncedDisplaySettings
                    { theme    = ThemeHighContrast
                    , fontSize = FontXLarge
                    }
            Aeson.decode (Aeson.encode sepiaXl) `shouldBe` Just sepiaXl
            Aeson.decode (Aeson.encode highContrast) `shouldBe` Just highContrast
            (Aeson.decode "{\"theme\":\"sepia\",\"font_size\":\"xlarge\"}" :: Maybe SyncedDisplaySettings)
                `shouldBe` Just sepiaXl
            (Aeson.decode "{\"theme\":\"high-contrast\",\"font_size\":\"xlarge\"}" :: Maybe SyncedDisplaySettings)
                `shouldBe` Just highContrast
            let mergedM70 :: SyncedDisplaySettings
                mergedM70 = mergeSyncedDisplaySettings
                    (Just defaultSyncedDisplaySettings)
                    (defaultSyncedDisplaySettings { fontSize = FontXLarge })
                    (defaultSyncedDisplaySettings { theme = ThemeHighContrast })
            mergedM70.theme `shouldBe` ThemeHighContrast
            mergedM70.fontSize `shouldBe` FontXLarge
            -- M70 Phase 3: UI locale round-trip, validation, and 3-way merge
            let enDisp :: SyncedDisplaySettings
                enDisp = defaultSyncedDisplaySettings { locale = LocaleEn }
                jaDisp :: SyncedDisplaySettings
                jaDisp = defaultSyncedDisplaySettings { locale = LocaleJa }
            Aeson.decode (Aeson.encode enDisp) `shouldBe` Just enDisp
            Aeson.decode (Aeson.encode jaDisp) `shouldBe` Just jaDisp
            (Aeson.decode "{\"locale\":\"en\"}" :: Maybe SyncedDisplaySettings) `shouldBe` Just enDisp
            (Aeson.decode "{\"locale\":\"fr\"}" :: Maybe SyncedDisplaySettings) `shouldBe` Nothing
            (Aeson.decode "{\"locale\":null}" :: Maybe SyncedDisplaySettings) `shouldBe` Nothing
            let mergedLoc :: SyncedDisplaySettings
                mergedLoc = mergeSyncedDisplaySettings
                    (Just defaultSyncedDisplaySettings)
                    (defaultSyncedDisplaySettings { locale = LocaleEn })
                    (defaultSyncedDisplaySettings { theme = ThemeSepia })
            mergedLoc.locale `shouldBe` LocaleEn
            mergedLoc.theme `shouldBe` ThemeSepia
            (Aeson.decode "{\"theme\":\"neon\"}" :: Maybe SyncedDisplaySettings) `shouldBe` Nothing
            (Aeson.decode "{\"font_size\":\"giant\"}" :: Maybe SyncedDisplaySettings) `shouldBe` Nothing
            (Aeson.decode "{\"preview_writing_direction\":\"diagonal\"}" :: Maybe SyncedDisplaySettings) `shouldBe` Nothing
            -- Non-nullable fields must reject explicit JSON null while accepting omitted keys
            (Aeson.decode "{\"theme\":null}" :: Maybe SyncedDisplaySettings) `shouldBe` Nothing
            (Aeson.decode "{\"show_line_numbers\":null}" :: Maybe SyncedDisplaySettings) `shouldBe` Nothing
            (Aeson.decode "{}" :: Maybe SyncedDisplaySettings) `shouldBe` Just defaultSyncedDisplaySettings
            (Aeson.decode "{\"enabled_extensions\":null}" :: Maybe UserPreferencesPayload) `shouldBe` Nothing
            (Aeson.decode "{\"extension_params\":null}" :: Maybe UserPreferencesPayload) `shouldBe` Nothing
            (Aeson.decode "{\"custom_shortcuts\":null}" :: Maybe UserPreferencesPayload) `shouldBe` Nothing
            (Aeson.decode "{\"writing_goals\":null}" :: Maybe UserPreferencesPayload) `shouldBe` Nothing
            (Aeson.decode "{\"saved_searches\":null}" :: Maybe UserPreferencesPayload) `shouldBe` Nothing
            (Aeson.decode "{\"display\":null,\"keyboard_macros\":null}" :: Maybe UserPreferencesPayload)
                `shouldBe` Just emptyUserPreferencesPayload

            Right doc1 <- pure (mkDocumentId "doc-m54-1")
            Right sqM54 <- pure (mkSearchQuery "第一章 -没")
            Right tsM54 <- pure (mkTagSetFromTexts ["novel", "active"])
            Right fpM54 <- pure (mkFolderPath "novels/arc1")
            let ts :: UTCTime
                ts = UTCTime (fromGregorian 2026 12 8) (secondsToDiffTime 3600)
                macroStoreSample :: MacroStore
                macroStoreSample = MacroStore
                    { activeSlotId       = MacroSlotId "slot-a"
                    , slots              = [MacroSlot { slotId = MacroSlotId "slot-a", name = "挨拶", steps = [] }]
                    , lastRepeatCount    = 3
                    , lastRepeatUntilEnd = False
                    }
                sampleSaved :: SavedSearch
                sampleSaved = SavedSearch
                    { ssId           = "ss-novels"
                    , ssName         = "執筆中の小説"
                    , ssQuery        = sqM54
                    , ssTagFilter    = TagFilterTags tsM54 TagModeAnd
                    , ssFolderFilter = FolderFilterPath fpM54 True
                    , ssFormat       = Just FormatMarkdown
                    , ssPinned       = True
                    , ssSort         = Just SortUpdatedDesc
                    }
                payload :: UserPreferencesPayload
                payload = UserPreferencesPayload
                    { display           = Just disp
                    , enabledExtensions = ["markdown-formatter", "ruby-tools"]
                    , extensionParams   = Map.singleton "markdown-formatter/normalize" (Map.singleton "mode" "safe")
                    , customShortcuts   = Map.fromList [("builtin:bold", Just "Mod-Shift-KeyB"), ("builtin:italic", Nothing)]
                    , keyboardMacros    = Just macroStoreSample
                    , writingGoals      = Map.singleton doc1 4000
                    , savedSearches     = [sampleSaved]
                    , quickBarCommands  = Just ["markdown-formatter/insert-toc", "ruby-tools/normalize-ruby"]
                    , saveHookCommands  = ["trim-trailing-spaces/trim", "markdown-formatter/format-markdown"]
                    }
                resp :: UserPreferencesResponse
                resp = UserPreferencesResponse
                    { version     = clampNonNegativeInt 3
                    , updatedAt   = Just ts
                    , preferences = payload
                    }
            Aeson.decode (Aeson.encode resp) `shouldBe` Just resp

            let cursor :: SyncedCursorPosition
                cursor = SyncedCursorPosition
                    { documentId   = doc1
                    , cursorOffset = 123
                    , scrollTop    = 456
                    , updatedAt    = ts
                    }
                cursorListResp :: CursorPositionsResponse
                cursorListResp = CursorPositionsResponse { cursors = [cursor] }
                batchReq :: BatchUpsertCursorsRequest
                batchReq = BatchUpsertCursorsRequest { cursors = [cursor] }
                batchResp :: BatchUpsertCursorsResponse
                batchResp = BatchUpsertCursorsResponse
                    { appliedCount = clampNonNegativeInt 1
                    , skippedCount = zeroNonNegativeInt
                    }
            Aeson.decode (Aeson.encode cursorListResp) `shouldBe` Just cursorListResp
            Aeson.decode (Aeson.encode batchReq) `shouldBe` Just batchReq
            Aeson.decode (Aeson.encode batchResp) `shouldBe` Just batchResp

        it "validates preferences bounds, macro structure, deduplicates extensions, and returns ErrPayloadTooLarge above 256 KiB" $ do
            Right doc1 <- pure (mkDocumentId "doc-goal-1")
            let raw :: UserPreferencesPayload
                raw = emptyUserPreferencesPayload
                    { enabledExtensions = ["ruby-tools", "markdown-formatter", "ruby-tools"]
                    , extensionParams   = Map.fromList
                        [ ("ext/cmd", Map.singleton "k" "v")
                        , ("ext/empty", Map.empty)
                        ]
                    , customShortcuts   = Map.singleton "builtin:bold" (Just " Mod-Shift-KeyB ")
                    , keyboardMacros    = Just MacroStore
                        { activeSlotId       = quickSlotId
                        , slots              = [MacroSlot (MacroSlotId "slot-1") "M1" []]
                        , lastRepeatCount    = 5
                        , lastRepeatUntilEnd = True
                        }
                    , writingGoals      = Map.singleton doc1 2500
                    }
            case validateUpdateUserPreferencesRequest (UpdateUserPreferencesRequest (Just 0) raw) of
                Left err -> fail ("Expected valid preferences, got: " <> show err)
                Right (normReq, _, byteLen) -> do
                    normReq.preferences.enabledExtensions `shouldBe` ["markdown-formatter", "ruby-tools"]
                    Map.member "ext/empty" normReq.preferences.extensionParams `shouldBe` False
                    Map.lookup "builtin:bold" normReq.preferences.customShortcuts `shouldBe` Just (Just "Mod-Shift-KeyB")
                    byteLen `shouldSatisfy` (> 0)
                    byteLen `shouldSatisfy` (<= maxUserPreferencesBytes)

            -- Negative base_version rejected
            case validateUpdateUserPreferencesRequest (UpdateUserPreferencesRequest (Just (-1)) emptyUserPreferencesPayload) of
                Left err -> do
                    err.code `shouldBe` ErrValidation
                    err.field `shouldBe` Just "base_version"
                Right _ -> fail "Expected negative base_version rejection"

            -- Too many extensions / macro slots / invalid goal rejected
            let tooManyExts :: UserPreferencesPayload
                tooManyExts = emptyUserPreferencesPayload
                    { enabledExtensions = [Txt.pack ("ext-" <> show i) | i <- [1 .. maxEnabledExtensionsCount + 1]]
                    }
            validateUserPreferencesPayload tooManyExts `shouldSatisfy` isLeft

            let tooManySlots :: UserPreferencesPayload
                tooManySlots = emptyUserPreferencesPayload
                    { keyboardMacros = Just defaultMacroStore
                        { slots = [MacroSlot (MacroSlotId (Txt.pack ("s" <> show i))) "" [] | i <- [1 .. maxMacroSlotsCount + 1]]
                        }
                    }
            validateUserPreferencesPayload tooManySlots `shouldSatisfy` isLeft

            -- Malformed macro JSON (non-object slot, missing slotId, wrong field types) rejected at FromJSON boundary
            (Aeson.decode "{\"keyboard_macros\":{\"slots\":[1]}}" :: Maybe UserPreferencesPayload)
                `shouldBe` Nothing
            (Aeson.decode "{\"keyboard_macros\":{\"slots\":[{\"name\":\"no-id\"}]}}" :: Maybe UserPreferencesPayload)
                `shouldBe` Nothing
            (Aeson.decode "{\"keyboard_macros\":{\"lastRepeatUntilEnd\":\"yes\"}}" :: Maybe UserPreferencesPayload)
                `shouldBe` Nothing
            (Aeson.decode "{\"keyboard_macros\":{\"activeSlotId\":123}}" :: Maybe UserPreferencesPayload)
                `shouldBe` Nothing
            -- Domain-level MacroStore validation rejects duplicate/control slotIds, invalid repeat count, >64 char slot names
            validateUserPreferencesPayload (emptyUserPreferencesPayload
                { keyboardMacros = Just defaultMacroStore
                    { slots = [MacroSlot (MacroSlotId "dup") "" [], MacroSlot (MacroSlotId "dup") "" []]
                    }
                }) `shouldSatisfy` isLeft
            validateUserPreferencesPayload (emptyUserPreferencesPayload
                { keyboardMacros = Just defaultMacroStore
                    { slots = [MacroSlot (MacroSlotId "bad\nid") "" []]
                    }
                }) `shouldSatisfy` isLeft
            validateUserPreferencesPayload (emptyUserPreferencesPayload
                { keyboardMacros = Just defaultMacroStore { lastRepeatCount = 0 }
                }) `shouldSatisfy` isLeft

            let badGoal :: UserPreferencesPayload
                badGoal = emptyUserPreferencesPayload { writingGoals = Map.singleton doc1 0 }
            validateUserPreferencesPayload badGoal `shouldSatisfy` isLeft

            -- Oversized payload (> 256 KiB) rejected with ErrPayloadTooLarge
            let oversizedMacros :: MacroStore
                oversizedMacros = MacroStore
                    { activeSlotId       = quickSlotId
                    , slots              =
                        [ MacroSlot
                            { slotId = MacroSlotId "big"
                            , name   = "Big"
                            , steps  = replicate 80 (MacroInsertText (Txt.replicate 4000 "a"))
                            }
                        ]
                    , lastRepeatCount    = 1
                    , lastRepeatUntilEnd = False
                    }
                oversized :: UserPreferencesPayload
                oversized = emptyUserPreferencesPayload { keyboardMacros = Just oversizedMacros }
            case validateUserPreferencesPayload oversized of
                Left err -> do
                    err.code `shouldBe` ErrPayloadTooLarge
                    err.field `shouldBe` Just "preferences"
                Right _  -> fail "Expected ErrPayloadTooLarge for >256 KiB preferences"

        it "validates and deduplicates batch cursor upsert requests keeping the latest timestamp" $ do
            Right doc1 <- pure (mkDocumentId "doc-cur-1")
            let t1 :: UTCTime
                t1 = UTCTime (fromGregorian 2026 12 8) (secondsToDiffTime 100)
                t2 :: UTCTime
                t2 = UTCTime (fromGregorian 2026 12 8) (secondsToDiffTime 200)
                dupReq :: BatchUpsertCursorsRequest
                dupReq = BatchUpsertCursorsRequest
                    { cursors =
                        [ SyncedCursorPosition doc1 10 20 t1
                        , SyncedCursorPosition doc1 99 88 t2
                        , SyncedCursorPosition doc1 5 5 t1
                        ]
                    }
            case validateBatchUpsertCursorsRequest dupReq of
                Left err  -> fail ("Expected valid batch, got: " <> show err)
                Right res -> res.cursors `shouldBe` [SyncedCursorPosition doc1 99 88 t2]

            -- Reject > 50 entries and negative offset/scroll
            let tooMany :: BatchUpsertCursorsRequest
                tooMany = BatchUpsertCursorsRequest
                    (replicate (maxCursorSyncBatchSize + 1) (SyncedCursorPosition doc1 0 0 t1))
            validateBatchUpsertCursorsRequest tooMany `shouldSatisfy` isLeft
            validateBatchUpsertCursorsRequest (BatchUpsertCursorsRequest [SyncedCursorPosition doc1 (-1) 0 t1])
                `shouldSatisfy` isLeft
            validateBatchUpsertCursorsRequest (BatchUpsertCursorsRequest [SyncedCursorPosition doc1 0 (-1) t1])
                `shouldSatisfy` isLeft

        it "performs lossless 3-way merge across concurrent display, nested extension params, shortcuts, goals, and real MacroStore JSON" $ do
            Right doc1 <- pure (mkDocumentId "doc-m-1")
            Right doc2 <- pure (mkDocumentId "doc-m-2")
            let slotA :: MacroSlot
                slotA = MacroSlot { slotId = MacroSlotId "slot-a", name = "共通", steps = [] }
                slotB :: MacroSlot
                slotB = MacroSlot { slotId = MacroSlotId "slot-b", name = "端末B追加", steps = [] }
                slotC :: MacroSlot
                slotC = MacroSlot { slotId = MacroSlotId "slot-c", name = "端末A追加", steps = [] }
                baseP :: UserPreferencesPayload
                baseP = UserPreferencesPayload
                    { display           = Just defaultSyncedDisplaySettings
                    , enabledExtensions = ["markdown-formatter"]
                    , extensionParams   = Map.singleton "ext/a" (Map.fromList [("k1", "1"), ("k2", "2")])
                    , customShortcuts   = Map.singleton "builtin:bold" (Just "Mod-KeyB")
                    , keyboardMacros    = Just MacroStore
                        { activeSlotId       = quickSlotId
                        , slots              = [slotA]
                        , lastRepeatCount    = 1
                        , lastRepeatUntilEnd = False
                        }
                    , writingGoals      = Map.singleton doc1 1000
                    , savedSearches     = []
                    , quickBarCommands  = Nothing
                    , saveHookCommands  = []
                    }
                serverP :: UserPreferencesPayload
                serverP = baseP
                    { display           = Just defaultSyncedDisplaySettings { fontFamily = FontFamilySerif }
                    , enabledExtensions = ["markdown-formatter", "ruby-tools"]
                    , extensionParams   = Map.singleton "ext/a" (Map.fromList [("k1", "1"), ("k2", "server-2")])
                    , customShortcuts   = Map.fromList [("builtin:bold", Just "Mod-KeyB"), ("builtin:italic", Just "Mod-Shift-KeyI")]
                    , keyboardMacros    = Just MacroStore
                        { activeSlotId       = quickSlotId
                        , slots              = [slotA, slotB]
                        , lastRepeatCount    = 7
                        , lastRepeatUntilEnd = False
                        }
                    , writingGoals      = Map.fromList [(doc1, 1000), (doc2, 2000)]
                    }
                localP :: UserPreferencesPayload
                localP = baseP
                    { display           = Just defaultSyncedDisplaySettings { theme = ThemeDark }
                    , enabledExtensions = ["markdown-formatter", "text-stats"]
                    , extensionParams   = Map.singleton "ext/a" (Map.fromList [("k1", "local-1"), ("k2", "2")])
                    , customShortcuts   = Map.fromList [("builtin:bold", Just "Mod-Shift-KeyB")]
                    , keyboardMacros    = Just MacroStore
                        { activeSlotId       = quickSlotId
                        , slots              = [slotA, slotC]
                        , lastRepeatCount    = 1
                        , lastRepeatUntilEnd = True
                        }
                    , writingGoals      = Map.singleton doc1 3000
                    }
                merged :: UserPreferencesPayload
                merged = mergeUserPreferencesPayload (Just baseP) serverP localP
            merged.display `shouldBe` Just defaultSyncedDisplaySettings
                { theme      = ThemeDark
                , fontFamily = FontFamilySerif
                }
            merged.enabledExtensions `shouldBe` ["markdown-formatter", "ruby-tools", "text-stats"]
            -- Nested extensionParams merge preserves both local k1 and server k2 edits
            merged.extensionParams `shouldBe` Map.singleton "ext/a" (Map.fromList [("k1", "local-1"), ("k2", "server-2")])
            merged.customShortcuts `shouldBe` Map.fromList
                [ ("builtin:bold", Just "Mod-Shift-KeyB")
                , ("builtin:italic", Just "Mod-Shift-KeyI")
                ]
            merged.writingGoals `shouldBe` Map.fromList [(doc1, 3000), (doc2, 2000)]
            -- MacroStore preserves all 3 slots, "quick" activeSlotId (even though absent from slots), server lastRepeatCount=7, and local lastRepeatUntilEnd=True
            merged.keyboardMacros `shouldBe` Just MacroStore
                { activeSlotId       = quickSlotId
                , slots              = [slotA, slotB, slotC]
                , lastRepeatCount    = 7
                , lastRepeatUntilEnd = True
                }

        it "satisfies 3-way merge idempotency, single-side preservation, and cap invariants over arbitrary payloads (QuickCheck)" $
            let genDisp :: Gen SyncedDisplaySettings
                genDisp = SyncedDisplaySettings
                    <$> elements [minBound .. maxBound]
                    <*> elements [minBound .. maxBound]
                    <*> elements [minBound .. maxBound]
                    <*> elements [minBound .. maxBound]
                    <*> elements [minBound .. maxBound]
                    <*> arbitrary
                    <*> arbitrary
                    <*> arbitrary
                    <*> arbitrary
                    <*> arbitrary
                    <*> elements [minBound .. maxBound]
                    <*> elements [minBound .. maxBound]

                genExts :: Gen [Text]
                genExts = Set.toAscList . Set.fromList <$> listOf (elements ["markdown-formatter", "ruby-tools", "text-stats", "ext-x"])

                genParams :: Gen (Map.Map Text (Map.Map Text Text))
                genParams = do
                    pairs <- listOf $ do
                        cmd <- elements ["ext/a", "ext/b"]
                        inner <- Map.fromList <$> listOf1 ((,) <$> elements ["k1", "k2", "k3"] <*> elements ["v1", "v2", "v3"])
                        pure (cmd, inner)
                    pure (Map.fromList pairs)

                genShorts :: Gen (Map.Map Text (Maybe Text))
                genShorts = Map.fromList <$> listOf
                    ((,) <$> elements ["builtin:bold", "builtin:italic", "ext:ruby-tools/strip"]
                         <*> elements [Nothing, Just "Mod-Shift-KeyB", Just "Mod-Alt-KeyR"])

                genMacros :: Gen (Maybe MacroStore)
                genMacros = do
                    slotIds <- Set.toAscList . Set.fromList <$> listOf (elements (["slot-1", "slot-2", "slot-3"] :: [Text]))
                    let slotVals :: [MacroSlot]
                        slotVals = [MacroSlot (MacroSlotId sid) sid [] | sid <- slotIds]
                    activeSid <- elements ("quick" : slotIds)
                    repCnt <- elements [1 :: Int, 3, 10]
                    untilEnd <- arbitrary :: Gen Bool
                    pure $ Just MacroStore
                        { activeSlotId       = MacroSlotId activeSid
                        , slots              = slotVals
                        , lastRepeatCount    = repCnt
                        , lastRepeatUntilEnd = untilEnd
                        }

                genGoals :: Gen (Map.Map DocumentId Int)
                genGoals = do
                    let docIds :: [DocumentId]
                        docIds = [did | rawId <- ["doc-q1", "doc-q2", "doc-q3"], Right did <- [mkDocumentId rawId]]
                    Map.fromList <$> listOf ((,) <$> elements docIds <*> elements [500, 1000, 4000])

                genSavedSearches :: Gen [SavedSearch]
                genSavedSearches = do
                    let queries :: [Maybe SearchQuery]
                        queries = Nothing : [sq | rawQ <- ["小説", "alpha -beta"], Right sq <- [mkSearchQuery rawQ]]
                    sids <- Set.toAscList . Set.fromList <$> listOf (elements (["ss-1", "ss-2", "ss-3"] :: [Text]))
                    mapM (\ sid -> do
                        nm <- elements ["執筆中", "メモ", "ピン留め"]
                        q  <- elements queries
                        pin <- arbitrary
                        pure SavedSearch
                            { ssId           = sid
                            , ssName         = nm
                            , ssQuery        = q
                            , ssTagFilter    = TagFilterAll
                            , ssFolderFilter = FolderFilterAll
                            , ssFormat       = Nothing
                            , ssPinned       = pin
                            , ssSort         = Nothing
                            }) sids

                genQuickBar :: Gen (Maybe [Text])
                genQuickBar = oneof
                    [ pure Nothing
                    , Just <$> sublistOf ["a/1", "b/2", "c/3"]
                    ]

                genSaveHooks :: Gen [Text]
                genSaveHooks = sublistOf ["trim-trailing-spaces/trim", "markdown-formatter/format-markdown", "markdown-table-tools/align-tables"]

                genPayload :: Gen UserPreferencesPayload
                genPayload = UserPreferencesPayload . Just
                    <$> genDisp
                    <*> genExts
                    <*> genParams
                    <*> genShorts
                    <*> genMacros
                    <*> genGoals
                    <*> genSavedSearches
                    <*> genQuickBar
                    <*> genSaveHooks
            in  forAll ((,,) <$> genPayload <*> genPayload <*> genPayload) $ \ (b, s, l) ->
                    let mSame = mergeUserPreferencesPayload (Just b) b b
                        mSrv  = mergeUserPreferencesPayload (Just b) s b
                        mLoc  = mergeUserPreferencesPayload (Just b) b l
                        mBoth = mergeUserPreferencesPayload (Just b) s l
                    in  mSame == b
                            && mSrv == s
                            && mLoc == l
                            && length mBoth.enabledExtensions <= maxEnabledExtensionsCount
                            && Map.size mBoth.writingGoals <= maxWritingGoalsCount
                            && length mBoth.savedSearches <= maxSavedSearchesCount
                            && maybe True (\ xs -> length xs <= maxQuickBarCommandsCount) mBoth.quickBarCommands
                            && length mBoth.saveHookCommands <= maxSaveHookCommandsCount
                            && maybe True (\ (bd, sd, ld) -> mergeSyncedDisplaySettings (Just bd) sd bd == sd && mergeSyncedDisplaySettings (Just bd) bd ld == ld)
                                ((,,) <$> b.display <*> s.display <*> l.display)

    describe "M65 Phase 1: Search query parsing, FTS5 helpers, and TagFilter" $ do
        it "normalizes ASCII A-Z only and preserves non-ASCII characters" $
            normalizeSearchText "AbC-123 第Ａ章 Éclair ＰＤＦ" `shouldBe` "abc-123 第Ａ章 Éclair ＰＤＦ"

        it "satisfies idempotence and length preservation in normalizeSearchText (QuickCheck)" $
            property $ \ (rawStr :: String) ->
                let txt :: Text
                    txt = Txt.pack rawStr
                    norm :: Text
                    norm = normalizeSearchText txt
                in  normalizeSearchText norm == norm
                        && Txt.length norm == Txt.length txt
                        && not (Txt.any Char.isAsciiUpper norm)

        it "parses multi-term AND, fullwidth spaces, exclusions, quoted phrases, and standalone hyphens" $ do
            isSearchWhitespace ' ' `shouldBe` True
            isSearchWhitespace '\x3000' `shouldBe` True
            isSearchWhitespace 'a' `shouldBe` False

            let termPairs :: [SearchTerm] -> [(Text, Text)]
                termPairs = map (\ t -> (searchTermRaw t, searchTermNormalized t))
                parsedMulti :: ParsedSearchQuery
                parsedMulti = parseSearchQueryText "  小説　設定 -下書き \"第 1 章\" -\"没 ネタ\" - \"\" "
            termPairs parsedMulti.includeTerms `shouldBe`
                [ ("小説", "小説")
                , ("設定", "設定")
                , ("第 1 章", "第 1 章")
                , ("-", "-")
                ]
            termPairs parsedMulti.excludeTerms `shouldBe`
                [ ("下書き", "下書き")
                , ("没 ネタ", "没 ネタ")
                ]

            -- Deduplicates by ASCII-normalized form and caps total terms at maxSearchTerms
            let dupParsed :: ParsedSearchQuery
                dupParsed = parseSearchQueryText "Alpha alpha -Beta -BETA"
            termPairs dupParsed.includeTerms `shouldBe` [("Alpha", "alpha")]
            termPairs dupParsed.excludeTerms `shouldBe` [("Beta", "beta")]

            let manyQuery :: Text
                manyQuery = Txt.unwords [ "term" <> Txt.pack (show i) | i <- [1 .. 30 :: Int] ]
                capped :: ParsedSearchQuery
                capped = parseSearchQueryText manyQuery
            length capped.includeTerms `shouldBe` maxSearchTerms
            capped.excludeTerms `shouldBe` []

            -- Unclosed quotes (include and exclude) are treated as phrase up to end of string
            let unclosedInc :: ParsedSearchQuery
                unclosedInc = parseSearchQueryText "\"hello world"
                unclosedExc :: ParsedSearchQuery
                unclosedExc = parseSearchQueryText "-\"skip me"
            termPairs unclosedInc.includeTerms `shouldBe` [("hello world", "hello world")]
            unclosedInc.excludeTerms `shouldBe` []
            unclosedExc.includeTerms `shouldBe` []
            termPairs unclosedExc.excludeTerms `shouldBe` [("skip me", "skip me")]

        it "escapes FTS5 phrases and checks Unicode code-point trigram threshold" $ do
            escapeFts5Phrase "plain" `shouldBe` "\"plain\""
            escapeFts5Phrase "say \"hi\"" `shouldBe` "\"say \"\"hi\"\"\""
            minFts5TrigramChars `shouldBe` 3
            fmap canUseFts5Trigram (mkSearchTerm "ab") `shouldBe` Just False
            fmap canUseFts5Trigram (mkSearchTerm "abc") `shouldBe` Just True
            fmap canUseFts5Trigram (mkSearchTerm "小説") `shouldBe` Just False
            fmap canUseFts5Trigram (mkSearchTerm "小説家") `shouldBe` Just True
            fmap canUseFts5Trigram (mkSearchTerm "😀😀") `shouldBe` Just False
            fmap canUseFts5Trigram (mkSearchTerm "😀😀😀") `shouldBe` Just True

        it "evaluates matchesSearchFields and matchesSearchSummaryFields across all 4 fields" $ do
            fpNovel <- either (fail . show) pure (mkFolderPath "novel/arc")
            fpDraft <- either (fail . show) pure (mkFolderPath "draft/arc")
            tsSetting <- either (fail . show) pure (mkTagSetFromTexts ["設定資料"])
            tsDraft <- either (fail . show) pure (mkTagSetFromTexts ["設定資料", "Draft"])
            tsOnlyDraft <- either (fail . show) pure (mkTagSetFromTexts ["Draft"])
            let q :: ParsedSearchQuery
                q = parseSearchQueryText "alpha 設定 -draft"
            matchesSearchFields q "Alpha Note" "本文テキスト" (Just fpNovel) tsSetting `shouldBe` True
            matchesSearchFields q "Alpha Note" "本文に draft が含まれる" (Just fpNovel) tsSetting `shouldBe` False
            matchesSearchFields q "Alpha Note" "本文テキスト" (Just fpDraft) tsSetting `shouldBe` False
            matchesSearchFields q "Alpha Note" "本文テキスト" (Just fpNovel) tsDraft `shouldBe` False
            matchesSearchFields q "Alpha Note" "本文テキスト" Nothing emptyTagSet `shouldBe` False
            matchesSearchSummaryFields q "Alpha Note" (Just fpNovel) tsSetting `shouldBe` True
            matchesSearchSummaryFields q "Alpha Note" (Just fpNovel) tsOnlyDraft `shouldBe` False

        it "parses TagFilterMode and evaluates matchesTagFilter for all/untagged/AND/OR" $ do
            parseTagFilterMode "and" `shouldBe` Right TagModeAnd
            parseTagFilterMode "or" `shouldBe` Right TagModeOr
            parseTagFilterMode "xor" `shouldBe` Left (QueryValError (InvalidTagFilterMode "xor"))

            tagSetEmpty <- either (fail . show) pure (mkTagSetFromTexts [])
            tagSetA     <- either (fail . show) pure (mkTagSetFromTexts ["alpha"])
            tagSetAB    <- either (fail . show) pure (mkTagSetFromTexts ["alpha", "beta"])
            tagSetBC    <- either (fail . show) pure (mkTagSetFromTexts ["beta", "gamma"])

            matchesTagFilter TagFilterAll tagSetEmpty `shouldBe` True
            matchesTagFilter TagFilterAll tagSetA `shouldBe` True
            matchesTagFilter TagFilterUntagged tagSetEmpty `shouldBe` True
            matchesTagFilter TagFilterUntagged tagSetA `shouldBe` False
            matchesTagFilter (TagFilterTags tagSetAB TagModeAnd) tagSetAB `shouldBe` True
            matchesTagFilter (TagFilterTags tagSetAB TagModeAnd) tagSetA `shouldBe` False
            matchesTagFilter (TagFilterTags tagSetAB TagModeOr) tagSetBC `shouldBe` True
            matchesTagFilter (TagFilterTags tagSetAB TagModeOr) tagSetEmpty `shouldBe` False

        it "never exceeds maxSearchTerms on arbitrary search inputs (QuickCheck)" $
            property $ \ (rawStr :: String) ->
                let parsed :: ParsedSearchQuery
                    parsed = parseSearchQueryText (Txt.pack rawStr)
                in  length parsed.includeTerms + length parsed.excludeTerms <= maxSearchTerms

    describe "M65 Phase 2: Search snippets, highlight segmentation, and SavedSearch validation/merge" $ do
        it "computes SearchMatchInfo with 1-based firstHitLine, ellipsis context, ASCII case preservation, meta-only fallback, and 999 cap" $ do
            fp <- either (fail . show) pure (mkFolderPath "novel/arc1")
            ts <- either (fail . show) pure (mkTagSetFromTexts ["AlphaTag"])

            -- Pure exclusion / empty query yields Nothing
            computeSearchMatchInfo (parseSearchQueryText "") "Title" "Body" Nothing emptyTagSet `shouldBe` Nothing
            computeSearchMatchInfo (parseSearchQueryText "-draft") "Title" "Body" Nothing emptyTagSet `shouldBe` Nothing

            -- Body hit on line 3 with CRLF normalization and original ASCII casing preserved in snippet
            let longPrefix :: Text
                longPrefix = Txt.replicate 55 "あ"
                longSuffix :: Text
                longSuffix = Txt.replicate 95 "い"
                bodyTxt :: Text
                bodyTxt = "line1\r\nline2\r\n" <> longPrefix <> "AlphaWord" <> longSuffix <> "\nAlphaWord again"
                q :: ParsedSearchQuery
                q = parseSearchQueryText "alphaword"
            case computeSearchMatchInfo q "My AlphaWord Note" bodyTxt (Just fp) ts of
                Nothing -> expectationFailure "Expected SearchMatchInfo"
                Just info -> do
                    fmap positiveIntValue info.firstHitLine `shouldBe` Just 3
                    positiveIntValue info.matchCount `shouldBe` 3 -- 1 in title + 2 in body
                    info.snippet `shouldSatisfy` Txt.isPrefixOf "…"
                    info.snippet `shouldSatisfy` Txt.isSuffixOf "…"
                    info.snippet `shouldSatisfy` Txt.isInfixOf "AlphaWord"

            -- Metadata-only match has firstHitLine = Nothing and empty snippet
            case computeSearchMatchInfo (parseSearchQueryText "alphatag") "Title" "no hit in body" (Just fp) ts of
                Nothing -> expectationFailure "Expected metadata-only SearchMatchInfo"
                Just info -> do
                    info.firstHitLine `shouldBe` Nothing
                    info.snippet `shouldBe` ""
                    positiveIntValue info.matchCount `shouldBe` 1

            -- Match count caps at maxSearchMatchCountCap (999)
            let manyBody :: Text
                manyBody = Txt.unwords (replicate 1200 "hit")
            case computeSearchMatchInfo (parseSearchQueryText "hit") "t" manyBody Nothing emptyTagSet of
                Nothing   -> expectationFailure "Expected capped SearchMatchInfo"
                Just info -> positiveIntValue info.matchCount `shouldBe` maxSearchMatchCountCap

        it "segments highlight spans without losing or reordering text" $ do
            let q :: ParsedSearchQuery
                q = parseSearchQueryText "alpha 小説"
            splitSnippetHighlights q "Hello ALPHA and 小説世界!"
                `shouldBe`
                    [ (False, "Hello ")
                    , (True,  "ALPHA")
                    , (False, " and ")
                    , (True,  "小説")
                    , (False, "世界!")
                    ]
            splitSnippetHighlights (parseSearchQueryText "-onlyexclude") "plain text"
                `shouldBe` [(False, "plain text")]

        it "preserves original text across splitSnippetHighlights segments (QuickCheck)" $
            property $ \ (qRaw :: String) (tRaw :: String) ->
                let qParsed :: ParsedSearchQuery
                    qParsed = parseSearchQueryText (Txt.pack qRaw)
                    txt :: Text
                    txt = Txt.pack tRaw
                    segs :: [(Bool, Text)]
                    segs = splitSnippetHighlights qParsed txt
                in  Txt.concat (map snd segs) == txt
                        && not (any (Txt.null . snd) segs)

        it "validates, normalizes, and 3-way merges SavedSearch entries in UserPreferencesPayload" $ do
            Right sqNovel <- pure (mkSearchQuery "  小説  ")
            Right tsTag1  <- pure (mkTagSetFromTexts ["tag1", "tag1"])
            Right fpCh1   <- pure (mkFolderPath "novel/ch1")
            let mkSS :: Text -> Text -> SavedSearch
                mkSS sid nm = SavedSearch
                    { ssId           = sid
                    , ssName         = nm
                    , ssQuery        = sqNovel
                    , ssTagFilter    = TagFilterTags tsTag1 TagModeOr
                    , ssFolderFilter = FolderFilterPath fpCh1 True
                    , ssFormat       = Just FormatMarkdown
                    , ssPinned       = True
                    , ssSort         = Just SortTitleAsc
                    }
            -- Normalization trims name and keeps validated SearchQuery / TagFilter / FolderFilter
            case validateUserPreferencesPayload (emptyUserPreferencesPayload { savedSearches = [mkSS "ss-1" "  お気に入り  "] }) of
                Left err -> fail ("Expected valid saved search, got: " <> show err)
                Right (norm, _, _) ->
                    case norm.savedSearches of
                        [ss] -> do
                            ss.ssId `shouldBe` "ss-1"
                            ss.ssName `shouldBe` "お気に入り"
                            fmap toText ss.ssQuery `shouldBe` Just "小説"
                            ss.ssTagFilter `shouldBe` TagFilterTags tsTag1 TagModeOr
                        other -> expectationFailure ("Expected 1 saved search, got: " <> show other)

            -- Reject whitespace in ID, empty name, duplicate IDs, > maxSavedSearchesCount;
            -- JSON boundary rejects invalid folder paths and normalizes contradictory unfoldered/untagged JSON wire flags
            validateUserPreferencesPayload (emptyUserPreferencesPayload { savedSearches = [mkSS " ss-1 " "A"] })
                `shouldSatisfy` isLeft
            validateUserPreferencesPayload (emptyUserPreferencesPayload { savedSearches = [mkSS "ss-1" "   "] })
                `shouldSatisfy` isLeft
            validateUserPreferencesPayload (emptyUserPreferencesPayload { savedSearches = [mkSS "ss-dup" "A", mkSS "ss-dup" "B"] })
                `shouldSatisfy` isLeft
            validateUserPreferencesPayload (emptyUserPreferencesPayload { savedSearches = [mkSS (Txt.pack ("ss-" <> show i)) (Txt.pack ("N" <> show i)) | i <- [1 .. maxSavedSearchesCount + 1]] })
                `shouldSatisfy` isLeft
            (Aeson.decode "{\"id\":\"ss-bad\",\"name\":\"Bad\",\"folder\":\"../escape\"}" :: Maybe SavedSearch)
                `shouldBe` Nothing
            case (Aeson.decode "{\"id\":\"ss-norm\",\"name\":\"Norm\",\"tags\":[\"tag1\"],\"untagged\":true,\"folder\":\"novel/ch1\",\"unfoldered\":true}" :: Maybe SavedSearch) of
                Nothing -> expectationFailure "Expected contradictory untagged/unfoldered SavedSearch JSON to normalize"
                Just ss -> do
                    ss.ssFolderFilter `shouldBe` FolderFilterRoot
                    ss.ssTagFilter `shouldBe` TagFilterUntagged

            -- 3-way merge: concurrent add + delete preserves both edits
            let ssCommon = mkSS "ss-common" "共通"
                ssDelSrv = mkSS "ss-del-srv" "サーバ削除"
                ssAddSrv = mkSS "ss-add-srv" "サーバ追加"
                ssAddLoc = mkSS "ss-add-loc" "ローカル追加"
                baseP = emptyUserPreferencesPayload { savedSearches = [ssCommon, ssDelSrv] }
                srvP  = emptyUserPreferencesPayload { savedSearches = [ssCommon, ssAddSrv] }
                locP  = emptyUserPreferencesPayload { savedSearches = [ssCommon, ssDelSrv, ssAddLoc] }
                merged = mergeUserPreferencesPayload (Just baseP) srvP locP
            map (.ssId) merged.savedSearches `shouldBe` ["ss-common", "ss-add-loc", "ss-add-srv"]

        it "validates, omits when Nothing, and 3-way merges quick_bar_commands (M69 Phase 1)" $ do
            -- Omitted when Nothing for JSON backward compatibility
            Txt.isInfixOf "quick_bar_commands" (encodeUserPreferencesCanonicalText emptyUserPreferencesPayload) `shouldBe` False
            -- Valid deduplicated order-preserving normalization
            case validateUserPreferencesPayload (emptyUserPreferencesPayload { quickBarCommands = Just ["markdown-formatter/insert-toc", "ruby-tools/strip-ruby", "markdown-formatter/insert-toc"] }) of
                Left err -> fail ("Expected valid quick_bar_commands, got: " <> show err)
                Right (norm, _, _) ->
                    norm.quickBarCommands `shouldBe` Just ["markdown-formatter/insert-toc", "ruby-tools/strip-ruby"]
            -- Empty list Just [] is distinct from Nothing (explicitly empty quick bar)
            case validateUserPreferencesPayload (emptyUserPreferencesPayload { quickBarCommands = Just [] }) of
                Left err -> fail ("Expected valid empty quick_bar_commands, got: " <> show err)
                Right (norm, jsonTxt, _) -> do
                    norm.quickBarCommands `shouldBe` Just []
                    Txt.isInfixOf "\"quick_bar_commands\":[]" jsonTxt `shouldBe` True
            -- Reject malformed entries, control chars, > maxQuickBarCommandsCount
            validateUserPreferencesPayload (emptyUserPreferencesPayload { quickBarCommands = Just ["missing-slash"] }) `shouldSatisfy` isLeft
            validateUserPreferencesPayload (emptyUserPreferencesPayload { quickBarCommands = Just ["ext / cmd"] }) `shouldSatisfy` isLeft
            validateUserPreferencesPayload (emptyUserPreferencesPayload { quickBarCommands = Just ["a/b/c"] }) `shouldSatisfy` isLeft
            validateUserPreferencesPayload (emptyUserPreferencesPayload { quickBarCommands = Just ["ext/\ncmd"] }) `shouldSatisfy` isLeft
            validateUserPreferencesPayload (emptyUserPreferencesPayload { quickBarCommands = Just [Txt.pack ("ext/cmd-" <> show i) | i <- [1 .. maxQuickBarCommandsCount + 1]] }) `shouldSatisfy` isLeft
            -- 3-way merge: concurrent pin additions preserve local order and keep server addition
            let baseQ = emptyUserPreferencesPayload { quickBarCommands = Just ["a/1"] }
                srvQ  = emptyUserPreferencesPayload { quickBarCommands = Just ["a/1", "s/2"] }
                locQ  = emptyUserPreferencesPayload { quickBarCommands = Just ["l/3", "a/1"] }
                mBoth = mergeUserPreferencesPayload (Just baseQ) srvQ locQ
            mBoth.quickBarCommands `shouldBe` Just ["l/3", "a/1", "s/2"]
            -- Local explicit reset to Nothing beats unchanged server, and untouched local adopts server pins
            (mergeUserPreferencesPayload (Just baseQ) baseQ emptyUserPreferencesPayload).quickBarCommands `shouldBe` Nothing
            (mergeUserPreferencesPayload (Just emptyUserPreferencesPayload) srvQ emptyUserPreferencesPayload).quickBarCommands `shouldBe` Just ["a/1", "s/2"]

        it "validates, omits when empty, and 3-way merges save_hook_commands (M69 Phase 2)" $ do
            Txt.isInfixOf "save_hook_commands" (encodeUserPreferencesCanonicalText emptyUserPreferencesPayload) `shouldBe` False
            case validateUserPreferencesPayload (emptyUserPreferencesPayload { saveHookCommands = ["trim-trailing-spaces/trim", "markdown-formatter/format-markdown", "trim-trailing-spaces/trim"] }) of
                Left err -> fail ("Expected valid save_hook_commands, got: " <> show err)
                Right (norm, jsonTxt, _) -> do
                    norm.saveHookCommands `shouldBe` ["trim-trailing-spaces/trim", "markdown-formatter/format-markdown"]
                    Txt.isInfixOf "\"save_hook_commands\":" jsonTxt `shouldBe` True
            validateUserPreferencesPayload (emptyUserPreferencesPayload { saveHookCommands = ["invalid-no-slash"] }) `shouldSatisfy` isLeft
            validateUserPreferencesPayload (emptyUserPreferencesPayload { saveHookCommands = [Txt.pack ("ext/cmd-" <> show i) | i <- [1 .. maxSaveHookCommandsCount + 1]] }) `shouldSatisfy` isLeft
            let baseH = emptyUserPreferencesPayload { saveHookCommands = ["trim-trailing-spaces/trim"] }
                srvH  = emptyUserPreferencesPayload { saveHookCommands = ["trim-trailing-spaces/trim", "markdown-table-tools/align-tables"] }
                locH  = emptyUserPreferencesPayload { saveHookCommands = ["markdown-formatter/format-markdown", "trim-trailing-spaces/trim"] }
                mergedH = mergeUserPreferencesPayload (Just baseH) srvH locH
            mergedH.saveHookCommands `shouldBe` ["markdown-formatter/format-markdown", "trim-trailing-spaces/trim", "markdown-table-tools/align-tables"]

    describe "M66 Phase 3: Document templates & variable expansion" $ do
        it "validates template fields, JSON DTOs, and maps TemplateBodyTooLarge to ErrPayloadTooLarge" $ do
            mkTemplateId "" `shouldBe` Left (TemplateValError EmptyTemplateId)
            mkTemplateId "bad/id" `shouldSatisfy` isLeft
            mkTemplateName "   " `shouldBe` Left (TemplateValError EmptyTemplateName)
            mkTemplateName "line\nbreak" `shouldBe` Left (TemplateValError TemplateNameContainsControlChar)
            mkTemplateTitlePattern "ok\tno" `shouldBe` Left (TemplateValError TemplateTitleContainsControlChar)
            let bigBody :: Text
                bigBody = Txt.replicate (65 * 1024) "a"
            case mkTemplateBody bigBody of
                Left err@(TemplateValError TemplateBodyTooLarge{}) -> do
                    validationErrorField err `shouldBe` "body_template"
                    (validationErrorToApiError err).code `shouldBe` ErrPayloadTooLarge
                other -> expectationFailure ("expected TemplateBodyTooLarge, got: " <> show other)

            tid <- either (fail . show) pure (mkTemplateId "tpl-1")
            tn  <- either (fail . show) pure (mkTemplateName "  議事録テンプレート  ")
            tt  <- either (fail . show) pure (mkTemplateTitlePattern "{{date}} {{title}}")
            tb  <- either (fail . show) pure (mkTemplateBody "# {{title}}\n日時: {{datetime}}")
            fp  <- either (fail . show) pure (mkFolderPath "仕事/会議")
            ts  <- either (fail . show) pure (mkTagSetFromTexts ["議事録"])
            let nowUtc :: UTCTime
                nowUtc = UTCTime (fromGregorian 2026 12 13) (secondsToDiffTime (15 * 3600 + 30 * 60))
                tpl :: DocumentTemplate
                tpl = DocumentTemplate tid tn tt tb FormatMarkdown (Just fp) ts nowUtc nowUtc
                req :: UpsertTemplateRequest
                req = UpsertTemplateRequest tn tt tb FormatMarkdown (Just fp) ts
                listRes :: TemplateListResponse
                listRes = TemplateListResponse [tpl]
            toText tn `shouldBe` "議事録テンプレート"
            Aeson.decode (Aeson.encode tpl) `shouldBe` Just tpl
            Aeson.decode (Aeson.encode req) `shouldBe` Just req
            Aeson.decode (Aeson.encode listRes) `shouldBe` Just listRes

        it "expands {{date}}, {{datetime}}, {{time}}, {{year}}, {{month}}, {{day}}, {{title}} in single pass with timezone awareness" $ do
            -- 2026-12-13 15:30 UTC == 2026-12-14 00:30 JST (+540)
            let utcMoment :: UTCTime
                utcMoment = UTCTime (fromGregorian 2026 12 13) (secondsToDiffTime (15 * 3600 + 30 * 60))
            expandTemplateVariables 540 utcMoment "企画会議" "{{date}} / {{datetime}} / {{time}} / {{year}}-{{month}}-{{day}} / {{ title }} / {{unknown}}"
                `shouldBe` "2026-12-14 / 2026-12-14 00:30 / 00:30 / 2026-12-14 / 企画会議 / {{unknown}}"
            -- Non-recursive single-pass: {{title}} containing {{date}} must NOT be expanded a second time
            expandTemplateVariables 540 utcMoment "{{date}} literal" "Title={{title}}, Date={{date}}"
                `shouldBe` "Title={{date}} literal, Date=2026-12-14"
            -- Unclosed brace before valid placeholder still expands valid placeholder
            expandTemplateVariables 0 utcMoment "X" "{{unclosed {{date}} end"
                `shouldBe` "{{unclosed 2026-12-13 end"
            hasTitlePlaceholder "memo {{ TITLE }}" `shouldBe` True
            hasTitlePlaceholder "memo {{date}}" `shouldBe` False

        it "applies templates to CreateDocumentRequest with title override, fallback folder/tags, and safe clamping" $ do
            let utcMoment :: UTCTime
                utcMoment = UTCTime (fromGregorian 2026 12 13) (secondsToDiffTime (10 * 3600 + 5 * 60))
            tid <- either (fail . show) pure (mkTemplateId "tpl-2")
            tn  <- either (fail . show) pure (mkTemplateName "日報")
            tt  <- either (fail . show) pure (mkTemplateTitlePattern "{{date}} 日報")
            tb  <- either (fail . show) pure (mkTemplateBody "# {{title}}\n時刻: {{datetime}}")
            fpFallback <- either (fail . show) pure (mkFolderPath "日誌")
            tagsFallback <- either (fail . show) pure (mkTagSetFromTexts ["daily"])
            let tpl :: DocumentTemplate
                tpl = DocumentTemplate tid tn tt tb FormatMarkdown Nothing emptyTagSet utcMoment utcMoment
            -- Blank user title: uses expanded pattern and feeds resolved title into body {{title}}
            reqBlank <- either (fail . show) pure (applyTemplateToCreateRequest 0 utcMoment "" (Just fpFallback) tagsFallback tpl)
            toText reqBlank.title `shouldBe` "2026-12-13 日報"
            toText reqBlank.body `shouldBe` "# 2026-12-13 日報\n時刻: 2026-12-13 10:05"
            reqBlank.folder `shouldBe` Just fpFallback
            reqBlank.tags `shouldBe` tagsFallback

            -- Explicit user title when title_template has no {{title}}: respects user title
            reqCustom <- either (fail . show) pure (applyTemplateToCreateRequest 0 utcMoment "特別日報" Nothing emptyTagSet tpl)
            toText reqCustom.title `shouldBe` "特別日報"
            toText reqCustom.body `shouldBe` "# 特別日報\n時刻: 2026-12-13 10:05"

            -- Empty title pattern + empty body defaults cleanly
            let tplEmpty :: DocumentTemplate
                tplEmpty = DocumentTemplate tid tn emptyTemplateTitlePattern emptyTemplateBody FormatPlainText Nothing emptyTagSet utcMoment utcMoment
            reqEmpty <- either (fail . show) pure (applyTemplateToCreateRequest 0 utcMoment "メモ" Nothing emptyTagSet tplEmpty)
            toText reqEmpty.title `shouldBe` "メモ"
            reqEmpty.format `shouldBe` FormatPlainText

        it "QuickCheck: expandTemplateVariables never crashes or loops on arbitrary brace inputs" $
            property $ \ (tzOff :: Int) (rawStr :: String) ->
                let utcMoment :: UTCTime
                    utcMoment = UTCTime (fromGregorian 2026 12 13) (secondsToDiffTime 0)
                    txt :: Text
                    txt = Txt.pack rawStr
                    out :: Text
                    out = expandTemplateVariables tzOff utcMoment "{{title}}" txt
                in  Txt.length out >= 0

    describe "M67 Phase 3: TamaTsuzura.Common.DocLink (wiki-links, internal URLs, link extraction)" $ do
        it "normalizes document link titles matching SQLite lower(trim(title)) semantics" $ do
            normalizeDocLinkTitle "  Hello World  " `shouldBe` "hello world"
            normalizeDocLinkTitle "  設定資料 Alpha  " `shouldBe` "設定資料 alpha"
            normalizeDocLinkTitle "   " `shouldBe` ""

        it "parses [[Title]], [[Title|Label]], [[Title#Heading]], and [[Title#Heading|Label]] while rejecting [[_TOC_]] and invalid forms" $ do
            parseWikiLinkAt "[[世界観設定]]の続き"
                `shouldBe` Just (ParsedWikiLink "世界観設定" Nothing Nothing, "の続き")
            parseWikiLinkAt "[[世界観設定|世界観]]!"
                `shouldBe` Just (ParsedWikiLink "世界観設定" Nothing (Just "世界観"), "!")
            parseWikiLinkAt "[[世界観設定#年表]]"
                `shouldBe` Just (ParsedWikiLink "世界観設定" (Just "年表") Nothing, "")
            parseWikiLinkAt "[[世界観設定#年表|歴史年表]]です"
                `shouldBe` Just (ParsedWikiLink "世界観設定" (Just "年表") (Just "歴史年表"), "です")
            parseWikiLinkAt "[[_TOC_]]" `shouldBe` Nothing
            parseWikiLinkAt "[[_toc_]]" `shouldBe` Nothing
            parseWikiLinkAt "[[]]" `shouldBe` Nothing
            parseWikiLinkAt "[[   ]]" `shouldBe` Nothing
            parseWikiLinkAt "[[unclosed" `shouldBe` Nothing
            parseWikiLinkAt "[[a\nb]]" `shouldBe` Nothing
            parseWikiLinkAt "[[a[b]]]" `shouldBe` Nothing
            parseWikiLinkAt ("[[" <> Txt.replicate (maxDocumentTitleLength + 1) "あ" <> "]]") `shouldBe` Nothing

        it "extracts internal /documents/<id> URLs safely across base paths while rejecting external and protocol-relative URLs" $ do
            doc1 <- either (fail . show) pure (mkDocumentId "doc-alpha-1")
            extractInternalDocumentIdFromUrl "" "/documents/doc-alpha-1" `shouldBe` Just doc1
            extractInternalDocumentIdFromUrl "/editor" "/editor/documents/doc-alpha-1" `shouldBe` Just doc1
            extractInternalDocumentIdFromUrl "" "/documents/doc-alpha-1?view=preview#sec-1" `shouldBe` Just doc1
            extractInternalDocumentIdFromUrl "" "//evil.example/documents/doc-alpha-1" `shouldBe` Nothing
            extractInternalDocumentIdFromUrl "" "https://example.com/documents/doc-alpha-1" `shouldBe` Nothing
            extractInternalDocumentIdFromUrl "" "javascript:/documents/doc-alpha-1" `shouldBe` Nothing
            extractInternalDocumentIdFromUrl "" "/notes/doc-alpha-1" `shouldBe` Nothing

        it "extracts links with snippets while skipping YAML frontmatter, code blocks, inline code, HTML comments, images, and PlainText" $ do
            docInline <- either (fail . show) pure (mkDocumentId "doc-inline-1")
            docRef <- either (fail . show) pure (mkDocumentId "doc-ref-2")
            let md :: Text
                md = Txt.unlines
                    [ "---"
                    , "title: Frontmatter [[IgnoredFM]]"
                    , "---"
                    , "本文から[[世界観設定]]および[詳細](/documents/doc-inline-1 \"desc\")を参照。"
                    , "重複[[世界観設定|別名]]は無視し、コード `[[CodeWiki]]` と ![img](/documents/doc-img-9) も無視。"
                    , "<!-- [[CommentWiki]] [c](/documents/doc-comment-8) -->"
                    , "```markdown"
                    , "[[FenceWiki]]"
                    , "[fence](/documents/doc-fence-7)"
                    , "```"
                    , "[reflink]: /documents/doc-ref-2"
                    ]
                extracted :: [(ExtractedDocLink, Text)]
                extracted = extractDocumentLinksWithSnippets FormatMarkdown md
            map fst extracted `shouldBe`
                [ LinkByTitle "世界観設定"
                , LinkByDocId docInline
                , LinkByDocId docRef
                ]
            all (\ (_, snip) -> not (Txt.null snip) && Txt.length snip <= maxBacklinkSnippetChars) extracted `shouldBe` True
            extractDocumentLinksWithSnippets FormatPlainText md `shouldBe` []

            -- Review-fix edge cases: chained comments after -->, unclosed <!-- preserves trailing links, invalid link title rejected
            let edgeMd :: Text
                edgeMd = Txt.unlines
                    [ "<!-- first comment"
                    , "--> <!-- [[HiddenChained]] --> [[AfterChained]]"
                    , "[bad](/documents/doc-bad-title invalid-title)"
                    , "[ok](/documents/doc-inline-1 'Valid Title')"
                    , "<!-- unclosed comment without closing tag"
                    , "[[StillVisibleAfterUnclosed]]"
                    ]
                edgeExtracted :: [(ExtractedDocLink, Text)]
                edgeExtracted = extractDocumentLinksWithSnippets FormatMarkdown edgeMd
            map fst edgeExtracted `shouldBe`
                [ LinkByTitle "AfterChained"
                , LinkByDocId docInline
                , LinkByTitle "StillVisibleAfterUnclosed"
                ]

        it "round-trips BacklinkItem and BacklinksResponse JSON with snake_case updated_at" $ do
            did <- either (fail . show) pure (mkDocumentId "doc-src-1")
            ttl <- either (fail . show) pure (mkDocumentTitle "参照元文書")
            fp  <- either (fail . show) pure (mkFolderPath "novel/notes")
            let ts :: UTCTime
                ts = UTCTime (fromGregorian 2026 12 14) (secondsToDiffTime 3600)
                item :: BacklinkItem
                item = BacklinkItem did ttl (Just fp) FormatMarkdown ts "本文から[[対象]]を参照"
                resp :: BacklinksResponse
                resp = BacklinksResponse [item] (clampNonNegativeInt 1)
                encoded :: Text
                encoded = Txt.pack (show (Aeson.encode resp))
            encoded `shouldSatisfy` Txt.isInfixOf "updated_at"
            Aeson.decode (Aeson.encode resp) `shouldBe` Just resp

        it "QuickCheck: extractDocumentLinksWithSnippets is bounded, deterministic, and empty for PlainText" $
            property $ \ (rawStr :: String) ->
                let txt :: Text
                    txt = Txt.pack rawStr
                    mdLinks :: [(ExtractedDocLink, Text)]
                    mdLinks = extractDocumentLinksWithSnippets FormatMarkdown txt
                in  null (extractDocumentLinksWithSnippets FormatPlainText txt)
                        && length mdLinks <= maxExtractedLinksPerDocument
                        && all (\ (_, snip) -> Txt.length snip <= maxBacklinkSnippetChars) mdLinks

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

    describe "M71 Phase 3 ShareToken, SharePasscode, and public sharing DTOs" $ do
        it "validates ShareToken boundaries and maps validationErrorField to token" $ do
            mkShareToken "" `shouldBe` Left (ShareValError EmptyShareToken)
            mkShareToken (Txt.replicate (minShareTokenLength - 1) "a")
                `shouldBe` Left (ShareValError (ShareTokenTooShort (minShareTokenLength - 1) minShareTokenLength))
            mkShareToken (Txt.replicate (maxShareTokenLength + 1) "a")
                `shouldBe` Left (ShareValError (ShareTokenTooLong (maxShareTokenLength + 1) maxShareTokenLength))
            let badTok :: Text
                badTok = Txt.replicate 32 "a" <> "/bad"
            mkShareToken badTok `shouldBe` Left (ShareValError (InvalidShareTokenChar badTok))
            validationErrorField (ShareValError EmptyShareToken) `shouldBe` "token"
            validationErrorField (ShareValError (ShareTokenTooShort 10 32)) `shouldBe` "token"
            validationErrorField (ShareValError (ShareTokenTooLong 129 128)) `shouldBe` "token"
            validationErrorField (ShareValError (InvalidShareTokenChar badTok)) `shouldBe` "token"
            tok <- either (fail . show) pure (mkShareToken "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-abcd")
            toText tok `shouldBe` "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-abcd"
            Aeson.decode (Aeson.encode tok) `shouldBe` Just tok

        it "validates SharePasscode boundaries, redacts Show, and enforces validateUpsertDocumentShareRequest" $ do
            mkSharePasscode "" `shouldBe` Left (ShareValError EmptySharePasscode)
            mkSharePasscode "ab\0cd" `shouldBe` Left (ShareValError SharePasscodeContainsNullChar)
            let overLongPc :: Text
                overLongPc = Txt.replicate (maxSharePasscodeBytes + 1) "p"
            mkSharePasscode overLongPc `shouldBe` Left (ShareValError (SharePasscodeTooLong (maxSharePasscodeBytes + 1) maxSharePasscodeBytes))
            shortPc <- either (fail . show) pure (mkSharePasscode "abc")
            validateNewSharePasscode shortPc `shouldBe` Left (ShareValError (SharePasscodeTooShort 3 minSharePasscodeLength))
            okPc <- either (fail . show) pure (mkSharePasscode "pass-2026")
            fmap validatedSharePasscode (validateNewSharePasscode okPc) `shouldBe` Right okPc
            unsafeSharePasscodeText okPc `shouldBe` "pass-2026"
            show okPc `shouldBe` "<redacted>"
            validationErrorField (ShareValError EmptySharePasscode) `shouldBe` "passcode"
            validationErrorField (ShareValError (SharePasscodeTooShort 3 4)) `shouldBe` "passcode"
            validationErrorField (ShareValError (SharePasscodeTooLong 129 128)) `shouldBe` "passcode"
            validationErrorField (ShareValError SharePasscodeContainsNullChar) `shouldBe` "passcode"
            validationErrorField (ShareValError ShareExpiryInPast) `shouldBe` "expires_at"

            let now :: UTCTime
                now = UTCTime (fromGregorian 2026 12 14) (secondsToDiffTime 1000)
                past :: UTCTime
                past = UTCTime (fromGregorian 2026 12 14) (secondsToDiffTime 999)
                future :: UTCTime
                future = UTCTime (fromGregorian 2026 12 14) (secondsToDiffTime 5000)
                reqPast :: UpsertDocumentShareRequest
                reqPast = UpsertDocumentShareRequest
                    { expiresAt      = Just past
                    , passcodeUpdate = KeepPasscode
                    , rotateToken    = False
                    }
                reqShortPc :: UpsertDocumentShareRequest
                reqShortPc = UpsertDocumentShareRequest
                    { expiresAt      = Just future
                    , passcodeUpdate = SetPasscode shortPc
                    , rotateToken    = False
                    }
                reqValid :: UpsertDocumentShareRequest
                reqValid = UpsertDocumentShareRequest
                    { expiresAt      = Just future
                    , passcodeUpdate = SetPasscode okPc
                    , rotateToken    = True
                    }
            validateUpsertDocumentShareRequest now reqPast `shouldBe` Left (ShareValError ShareExpiryInPast)
            validateUpsertDocumentShareRequest now reqShortPc
                `shouldBe` Left (ShareValError (SharePasscodeTooShort 3 minSharePasscodeLength))
            case validateUpsertDocumentShareRequest now reqValid of
                Left err -> fail ("Expected valid share upsert request, got: " <> show err)
                Right validated -> do
                    validated.expiresAt `shouldBe` Just future
                    fmap validatedSharePasscode validated.passcodeUpdate `shouldBe` SetPasscode okPc
                    validated.rotateToken `shouldBe` True
            Aeson.decode (Aeson.encode reqValid) `shouldBe` Just reqValid
            Txt.pack (show reqValid) `shouldSatisfy` (not . Txt.isInfixOf "pass-2026")

        it "round-trips DocumentShareStatusResponse, PublicSharedDocumentResponse, and UnlockSharedDocumentRequest" $ do
            tok <- either (fail . show) pure (mkShareToken "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-abcd")
            pc  <- either (fail . show) pure (mkSharePasscode "secret-pass")
            ttl <- either (fail . show) pure (mkDocumentTitle "公開文書")
            bd  <- either (fail . show) pure (mkDocumentBody "本文です")
            let t0 :: UTCTime
                t0 = UTCTime (fromGregorian 2026 12 14) (secondsToDiffTime 100)
                t1 :: UTCTime
                t1 = UTCTime (fromGregorian 2026 12 15) (secondsToDiffTime 100)
                info :: DocumentShareInfo
                info = DocumentShareInfo
                    { token       = tok
                    , expiresAt   = Just t1
                    , hasPasscode = True
                    , isExpired   = False
                    , createdAt   = t0
                    , updatedAt   = t0
                    }
                statusResp :: DocumentShareStatusResponse
                statusResp = ShareActive info
                pubDoc :: PublicSharedDocument
                pubDoc = PublicSharedDocument
                    { title     = ttl
                    , body      = bd
                    , format    = FormatMarkdown
                    , updatedAt = t0
                    , expiresAt = Just t1
                    }
                pubResp :: PublicSharedDocumentResponse
                pubResp = ShareUnlocked pubDoc
                unlockReq :: UnlockSharedDocumentRequest
                unlockReq = UnlockSharedDocumentRequest { passcode = pc }
            Aeson.decode (Aeson.encode statusResp) `shouldBe` Just statusResp
            Aeson.decode (Aeson.encode pubResp) `shouldBe` Just pubResp
            Aeson.decode (Aeson.encode unlockReq) `shouldBe` Just unlockReq
            Txt.pack (show unlockReq) `shouldSatisfy` (not . Txt.isInfixOf "secret-pass")
            Txt.pack (show unlockReq) `shouldSatisfy` Txt.isInfixOf "<redacted>"

    describe "M75 Phase 2 Common.Markdown.* and O(N) scan invariants" $ do
        it "handles escaped backtick run splitting accurately in Common.Ruby without O(N^2) regression" $ do
            -- \`` splits a run of 2 backticks into an escaped ` followed by a live single ` that pairs with the closing `
            stripRubyText True "\\``漢字《かんじ》`" `shouldBe` "\\``漢字《かんじ》`"
            -- \` consumes the only opening backtick, so the trailing ` is unclosed and ruby is stripped
            stripRubyText True "\\`漢字《かんじ》`" `shouldBe` "\\`漢字`"
            -- Backticks inside ruby readings must not desynchronize subsequent inline code spans
            stripRubyText True "｜親《`》`漢字《かんじ》`" `shouldBe` "親`漢字《かんじ》`"
            -- Pathological unclosed backtick runs remain linear
            let manyUnclosed :: Text
                manyUnclosed = Txt.concat [Txt.replicate k "`" <> "x" | k <- [1 .. 60]] <> "漢字《かんじ》"
            stripRubyText True manyUnclosed `shouldSatisfy` Txt.isSuffixOf "漢字"
            hasUnclosedBacktick manyUnclosed `shouldBe` True
            hasUnclosedBacktick (Txt.replicate 2000 "`a` ") `shouldBe` False

        it "does not misclassify horizontal rules as YAML frontmatter in Common.DocLink and round-trips YAML scalars" $ do
            let hrDoc :: Text
                hrDoc = Txt.unlines
                    [ "---"
                    , "[[FirstLink]]"
                    , "---"
                    , "[[SecondLink]]"
                    ]
            map fst (extractDocumentLinksWithSnippets FormatMarkdown hrDoc)
                `shouldBe` [LinkByTitle "FirstLink", LinkByTitle "SecondLink"]
            splitLeadingFrontmatter ["---", "[[FirstLink]]", "---"] `shouldBe` Nothing
            splitLeadingFrontmatter ["---", "title: Sample", "---", "body"]
                `shouldBe` Just (["---", "title: Sample", "---"], ["body"])
            -- YAML 1.2 double-quoted scalar round-trip including quotes, newlines, and line separators
            let tricky :: Text
                tricky = "a \"quoted\" \\line\n\t\x2028\x2029end"
            parseYamlScalar (renderYamlDoubleQuoted tricky) `shouldBe` Just (Just tricky)
            -- Pathological unclosed backticks in DocLink
            let unclosedDoc :: Text
                unclosedDoc = Txt.replicate 3000 "`a " <> "[[TargetDoc]]"
            map fst (extractDocumentLinksWithSnippets FormatMarkdown unclosedDoc)
                `shouldBe` [LinkByTitle "TargetDoc"]

        it "computes bounded search match info with accurate earliest line and snippet when cap is reached" $ do
            let prefix :: Text
                prefix = "intro line\nneedleEarly here\n"
                manyHits :: Text
                manyHits = Txt.replicate 1200 "alpha "
                trailing :: Text
                trailing = Txt.replicate 20000 "z"
                body :: Text
                body = prefix <> manyHits <> trailing
                pq :: ParsedSearchQuery
                pq = parseSearchQueryText "alpha needleEarly"
            case computeSearchMatchInfo pq "タイトル" body Nothing emptyTagSet of
                Nothing -> fail "Expected SearchMatchInfo"
                Just info -> do
                    positiveIntValue info.matchCount `shouldBe` maxSearchMatchCountCap
                    fmap positiveIntValue info.firstHitLine `shouldBe` Just 2
                    info.snippet `shouldSatisfy` Txt.isInfixOf "needleEarly"
                    info.snippet `shouldSatisfy` Txt.isSuffixOf "…"
            matchesSearchFields (parseSearchQueryText "work") "無題" "本文" (either (const Nothing) Just (mkFolderPath "work/notes")) emptyTagSet
                `shouldBe` True

    describe "M76 Phase 1: Common.Myers, Common.Display/Macro/ExtensionKey, and RF-API-07 JSON consistency" $ do
        it "satisfies Myers diff round-trip invariants for both fallback and strict modes (QuickCheck)" $
            let applyEdit :: MyersEdit Char -> [Char]
                applyEdit (MyersEqual x)  = [x]
                applyEdit (MyersRemove _) = []
                applyEdit (MyersAdd x)    = [x]

                recoverEdit :: MyersEdit Char -> [Char]
                recoverEdit (MyersEqual x)  = [x]
                recoverEdit (MyersRemove x) = [x]
                recoverEdit (MyersAdd _)    = []

                applyEdits :: [MyersEdit Char] -> [Char]
                applyEdits = concatMap applyEdit

                recoverSource :: [MyersEdit Char] -> [Char]
                recoverSource = concatMap recoverEdit

                genSmall :: Gen [Char]
                genSmall = listOf (elements ['a', 'b', 'c', 'd'])
            in  forAll ((,) <$> genSmall <*> genSmall) $ \ (xs, ys) ->
                    let fallbackEdits :: [MyersEdit Char]
                        fallbackEdits = normalizeMyersBlocks (computeMyersDiffFallback defaultLineMyersConfig xs ys)
                        strictEdits :: Maybe [MyersEdit Char]
                        strictEdits = computeMyersDiffStrict defaultLineMyersConfig xs ys
                    in  recoverSource fallbackEdits == xs
                            && applyEdits fallbackEdits == ys
                            && case strictEdits of
                                Nothing -> False
                                Just se -> recoverSource se == xs && applyEdits se == ys

        it "respects MyersConfig budget overflow in strict vs fallback modes and zero-copy splitLinesPreserveNewlines" $ do
            let tinyCfg :: MyersConfig
                tinyCfg = MyersConfig { maxHalfDistance = 1, maxWorkSteps = 4 }
                xs :: [Int]
                xs = [1 .. 10]
                ys :: [Int]
                ys = [11 .. 20]
            computeMyersDiffStrict tinyCfg xs ys `shouldBe` Nothing
            let fb :: [MyersEdit Int]
                fb = computeMyersDiffFallback tinyCfg xs ys
            [x | MyersRemove x <- fb] `shouldBe` xs
            [y | MyersAdd y <- fb] `shouldBe` ys
            -- Zero-copy UTF-8 splitLinesPreserveNewlines round-trips ASCII, Japanese, emoji, CRLF, and no trailing newline
            let samples :: [Text]
                samples =
                    [ ""
                    , "\n"
                    , "single line"
                    , "日本語\n絵文字😀🎉\r\n最終行"
                    , "\n\n中間\n"
                    ]
            mapM_ (\ s -> Txt.concat (splitLinesPreserveNewlines s) `shouldBe` s) samples

        it "enforces unified 64-char macro slot name limit on validation while decoding legacy >64-char DB JSON cleanly" $ do
            let legacyLongName :: Text
                legacyLongName = Txt.replicate (maxMacroNameLength + 20) "あ"
                legacyStore :: MacroStore
                legacyStore = defaultMacroStore
                    { slots = [MacroSlot (MacroSlotId "legacy-1") legacyLongName [MacroInsertText "hello"]]
                    }
            -- FromJSON decodes legacy 84-char slot name cleanly (no GET crash on existing DB rows)
            Aeson.decode (Aeson.encode legacyStore) `shouldBe` Just legacyStore
            -- PUT validation enforces unified 64-char limit (maxMacroNameLength)
            validateMacroStore legacyStore `shouldSatisfy` isLeft
            case validateUserPreferencesPayload (emptyUserPreferencesPayload { keyboardMacros = Just legacyStore }) of
                Left err -> do
                    err.code `shouldBe` ErrValidation
                    err.field `shouldBe` Just "keyboard_macros"
                Right _ -> expectationFailure "Expected >64-char macro slot name to fail validation"
            -- Sanitize / defensive parseMacroStoreValue clamps raw >64-char legacy JSON to 64 chars
            let rawLegacyJson :: Aeson.Value
                rawLegacyJson = Aeson.toJSON legacyStore
                clamped :: MacroStore
                clamped = parseMacroStoreValue (Just rawLegacyJson)
            map (Txt.length . (.name)) clamped.slots `shouldBe` [maxMacroNameLength]
            sanitizeMacroStore legacyStore `shouldBe` clamped
            encodeMacroStoreValue legacyStore `shouldBe` Aeson.toJSON clamped
            -- FromJSON MacroSlot skips unknown future step types alongside valid steps,
            -- and FromJSON MacroStore treats explicit activeSlotId: null as quickSlotId
            let futureJson :: Aeson.Value
                futureJson = Aeson.object
                    [ "activeSlotId" Aeson..= Aeson.Null
                    , "slots"        Aeson..=
                        [ Aeson.object
                            [ "slotId" Aeson..= ("slot-future" :: Text)
                            , "name"   Aeson..= ("Future" :: Text)
                            , "steps"  Aeson..=
                                [ Aeson.object ["type" Aeson..= ("insertText" :: Text), "text" Aeson..= ("ok" :: Text)]
                                , Aeson.object ["type" Aeson..= ("futureUnknownStep" :: Text), "payload" Aeson..= (42 :: Int)]
                                ]
                            ]
                        ]
                    ]
            Aeson.decode (Aeson.encode futureJson) `shouldBe` Just MacroStore
                { activeSlotId       = quickSlotId
                , slots              = [MacroSlot (MacroSlotId "slot-future") "Future" [MacroInsertText "ok"]]
                , lastRepeatCount    = 1
                , lastRepeatUntilEnd = False
                }
            -- FromJSON MacroStep extensionCmd rejects control characters (even leading/trailing) and internal whitespace
            (Aeson.decode "{\"type\":\"extensionCmd\",\"extensionId\":\"\\nruby-tools\\t\",\"commandId\":\"strip-ruby\"}" :: Maybe MacroStep)
                `shouldBe` Nothing
            (Aeson.decode "{\"type\":\"extensionCmd\",\"extensionId\":\"ruby tools\",\"commandId\":\"strip-ruby\"}" :: Maybe MacroStep)
                `shouldBe` Nothing
            (Aeson.decode "{\"type\":\"extensionCmd\",\"extensionId\":\"ruby-tools\",\"commandId\":\"strip/ruby\"}" :: Maybe MacroStep)
                `shouldBe` Nothing
            -- All MacroStep & MacroMarkdownAction variants round-trip through ToJSON/toEncoding/FromJSON
            let richSteps :: [MacroStep]
                richSteps =
                    [ MacroInsertText "テキスト"
                    , MacroEditorCmd "deleteCharBackward"
                    , MacroSearchMove True (Just (MacroSearchSnapshot "探す" True False False))
                    , MacroSearchMove False Nothing
                    , MacroSearchReplace (MacroSearchSnapshot "探す" False True False) "置換" False
                    , MacroMarkdownCmd (MacroInlineFormat "bold")
                    , MacroMarkdownCmd (MacroHeading 2)
                    , MacroMarkdownCmd (MacroListFormat "bullet")
                    , MacroMarkdownCmd MacroToggleBlockquote
                    , MacroMarkdownCmd MacroToggleTaskDone
                    , MacroMarkdownCmd MacroInsertLink
                    , MacroMarkdownCmd (MacroInsertRuby "｜" "《" "》")
                    , MacroMarkdownCmd (MacroInsertSnippet "「" "」" False)
                    , MacroMarkdownCmd (MacroWrapSelection "(" ")")
                    , MacroExtensionCmd (ExtensionId "ruby-tools") (CommandId "strip-ruby") (Just (Map.singleton "mode" "all"))
                    , MacroExtensionCmd (ExtensionId "ruby-tools") (CommandId "strip-ruby") Nothing
                    ]
                richStore :: MacroStore
                richStore = MacroStore (MacroSlotId "rich") [MacroSlot (MacroSlotId "rich") "リッチ" richSteps] 4 True
            Aeson.decode (Aeson.encode richStore) `shouldBe` Just richStore
            Aeson.decode (Aeson.encode richStore) `shouldBe` Just (Aeson.toJSON richStore)

        it "unifies ExtensionCommandKey validation across extension_params, quick_bar_commands, and save_hook_commands" $ do
            parseExtensionCommandKey "ruby-tools/strip-ruby"
                `shouldBe` Right (ExtensionCommandKey (ExtensionId "ruby-tools") (CommandId "strip-ruby"))
            parseExtensionCommandKey "missing-slash" `shouldSatisfy` isLeft
            parseExtensionCommandKey "a/b/c" `shouldSatisfy` isLeft
            parseExtensionCommandKey "ext / cmd" `shouldSatisfy` isLeft
            parseExtensionCommandKey "ext/\ncmd" `shouldSatisfy` isLeft
            -- extension_params and enabled_extensions now enforce the same ExtensionKey validation
            validateUserPreferencesPayload (emptyUserPreferencesPayload
                { enabledExtensions = ["bad/ext"] })
                `shouldSatisfy` isLeft
            validateUserPreferencesPayload (emptyUserPreferencesPayload
                { enabledExtensions = ["bad ext"] })
                `shouldSatisfy` isLeft
            validateUserPreferencesPayload (emptyUserPreferencesPayload
                { extensionParams = Map.singleton "missing-slash" (Map.singleton "k" "v") })
                `shouldSatisfy` isLeft
            validateUserPreferencesPayload (emptyUserPreferencesPayload
                { extensionParams = Map.singleton "a/b/c" (Map.singleton "k" "v") })
                `shouldSatisfy` isLeft
            -- Display locale helpers work in Common.Display
            resolveUiLocale LocaleAuto ResolvedLocaleEn `shouldBe` ResolvedLocaleEn
            resolveUiLocale LocaleEn ResolvedLocaleJa `shouldBe` ResolvedLocaleEn
            parseBrowserLocale "en-US" `shouldBe` ResolvedLocaleEn
            parseBrowserLocale "ja-JP" `shouldBe` ResolvedLocaleJa
            localeCode ResolvedLocaleEn `shouldBe` "en"

        it "guarantees toEncoding == toJSON structural equivalence, DocumentId JSON keys, SearchQuery FromJSON, and non-null defaults (RF-API-07)" $ do
            let checkEncodingEq :: Aeson.ToJSON a => a -> Expectation
                checkEncodingEq x = Aeson.decode (Aeson.encode x) `shouldBe` Just (Aeson.toJSON x)

            Right docId <- pure (mkDocumentId "doc-api07-1")
            Right docTitle <- pure (mkDocumentTitle "テスト文書")
            Right docBody <- pure (mkDocumentBody "本文")
            Right fp <- pure (mkFolderPath "works/arc1")
            Right ts <- pure (mkTagSetFromTexts ["tag-a", "tag-b"])
            Right uid <- pure (mkUserId "user-api07")
            Right uname <- pure (mkUsername "alice")
            Right dname <- pure (mkDisplayName "Alice")
            Right csrf <- pure (mkCsrfToken (Txt.replicate 32 "c"))
            Right revId <- pure (mkRevisionId "rev-1")
            Right cHash <- pure (mkContentHash (Txt.replicate 64 "a"))
            Right sq <- pure (mkSearchQuery "検索語")
            Right tok <- pure (mkShareToken "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-abcd")
            Right pc <- pure (mkSharePasscode "secret-pass")
            Right tplId <- pure (mkTemplateId "tpl-1")
            Right tplName <- pure (mkTemplateName "小説テンプレート")
            Right tplPat <- pure (mkTemplateTitlePattern "第{n}話")
            Right tplBody <- pure (mkTemplateBody "本文ひな形")
            Right qMaxDocs <- pure (mkPositiveInt 100)
            Right qMaxStorage <- pure (mkPositiveInt64 10000)
            Right qMaxRevs <- pure (mkPositiveInt 50)
            Right qRet30 <- pure (mkTrashRetentionDays 30)
            let now :: UTCTime
                now = UTCTime (fromGregorian 2026 12 16) (secondsToDiffTime 0)
                doc :: Document
                doc = Document
                    { summary = DocumentSummary
                        { id        = docId
                        , title     = docTitle
                        , format    = FormatMarkdown
                        , tags      = ts
                        , folder    = Just fp
                        , lifecycle = DocActive True
                        , revision  = initialRevisionNumber
                        , createdAt = now
                        , updatedAt = now
                        }
                    , body = docBody
                    }
                savedSearch :: SavedSearch
                savedSearch = SavedSearch
                    { ssId           = "ss-1"
                    , ssName         = "保存"
                    , ssQuery        = sq
                    , ssTagFilter    = TagFilterTags ts TagModeAnd
                    , ssFolderFilter = FolderFilterPath fp True
                    , ssFormat       = Just FormatMarkdown
                    , ssPinned       = True
                    , ssSort         = Just SortUpdatedDesc
                    }
                prefsPayload :: UserPreferencesPayload
                prefsPayload = UserPreferencesPayload
                    { display           = Just defaultSyncedDisplaySettings
                    , enabledExtensions = ["ruby-tools"]
                    , extensionParams   = Map.singleton "ruby-tools/strip" (Map.singleton "k" "v")
                    , customShortcuts   = Map.singleton "builtin:bold" (Just "Mod-KeyB")
                    , keyboardMacros    = Just defaultMacroStore
                    , writingGoals      = Map.singleton docId 2000
                    , savedSearches     = [savedSearch]
                    , quickBarCommands  = Just ["ruby-tools/strip"]
                    , saveHookCommands  = ["trim-trailing-spaces/trim"]
                    }
                profile :: UserProfile
                profile = UserProfile uid uname (Just dname) now
                revSummary :: RevisionSummary
                revSummary = RevisionSummary revId docId initialRevisionNumber Nothing docTitle FormatMarkdown cHash now Nothing Nothing (clampNonNegativeInt 2) (clampNonNegativeInt 1)
                revDetail :: RevisionDetail
                revDetail = RevisionDetail revSummary docBody (UnifiedDiff "")
                shareInfo :: DocumentShareInfo
                shareInfo = DocumentShareInfo tok (Just now) True False now now
                tpl :: DocumentTemplate
                tpl = DocumentTemplate tplId tplName tplPat tplBody FormatMarkdown (Just fp) ts now now

            checkEncodingEq doc
            checkEncodingEq (toDocumentSummary doc)
            checkEncodingEq (DocumentListResponse [toDocumentSummary doc] (clampNonNegativeInt 1) (Map.singleton docId (SearchMatchInfo "hit" onePositiveInt (Just onePositiveInt))))
            checkEncodingEq (DocumentListResponse [] zeroNonNegativeInt Map.empty)
            checkEncodingEq (SearchMatchInfo "hit" onePositiveInt Nothing)
            checkEncodingEq (ApiError ErrValidation "invalid" (Just "title"))
            checkEncodingEq (ApiError ErrNotFound "not found" Nothing)
            checkEncodingEq healthOk
            checkEncodingEq emptySystemVersionInfo
            checkEncodingEq (mkSimpleTagListResponse (tagSetToList ts))
            checkEncodingEq (mkSimpleFolderListResponse [fp])
            checkEncodingEq defaultCreateDocumentRequest
            checkEncodingEq (UpdateDocumentRequest docTitle docBody FormatMarkdown (Just fp) ts (Just True) (Just initialRevisionNumber) (Just now) Nothing Nothing)
            checkEncodingEq (UpdateDocumentRequest docTitle docBody FormatMarkdown Nothing emptyTagSet Nothing Nothing Nothing Nothing Nothing)
            checkEncodingEq (DocumentBatchRequest [docId] (BatchSetPinned True))
            checkEncodingEq (DocumentBatchRequest [docId] (BatchAddTags ts))
            checkEncodingEq (DocumentBatchRequest [docId] (BatchSetFolder (Just fp)))
            checkEncodingEq (DocumentBatchResponse [docId] [])
            checkEncodingEq profile
            checkEncodingEq (AuthSessionResponse profile csrf (Just now))
            checkEncodingEq (AuthSessionResponse profile csrf Nothing)
            checkEncodingEq
                (StorageUsageResponse
                    (clampNonNegativeInt 10)
                    (clampNonNegativeInt 2)
                    qMaxDocs
                    (clampNonNegativeInt64 500)
                    (clampNonNegativeInt64 100)
                    (clampNonNegativeInt64 50)
                    (clampNonNegativeInt64 650)
                    qMaxStorage
                    qMaxRevs
                    (Just qRet30))
            checkEncodingEq (UnifiedDiff "diff")
            checkEncodingEq (BacklinksResponse [BacklinkItem docId docTitle (Just fp) FormatMarkdown now "snip"] (clampNonNegativeInt 1))
            checkEncodingEq (RevisionListResponse [revSummary] (clampNonNegativeInt 1))
            checkEncodingEq revDetail
            checkEncodingEq (RevisionCompareResponse docId revSummary revSummary (UnifiedDiff ""))
            checkEncodingEq defaultRestoreRevisionRequest
            checkEncodingEq (ShareActive shareInfo)
            checkEncodingEq ShareNotShared
            checkEncodingEq (UpsertDocumentShareRequest (Just now) (SetPasscode pc) True)
            checkEncodingEq (UpsertDocumentShareRequest Nothing ClearPasscode False)
            checkEncodingEq (ShareUnlocked (PublicSharedDocument docTitle docBody FormatMarkdown now (Just now)))
            checkEncodingEq (ShareLocked (Just now))
            checkEncodingEq (UnlockSharedDocumentRequest pc)
            checkEncodingEq (TemplateListResponse [tpl])
            checkEncodingEq (UpsertTemplateRequest tplName tplPat tplBody FormatMarkdown (Just fp) ts)
            checkEncodingEq (UserPreferencesResponse (clampNonNegativeInt 1) (Just now) prefsPayload)
            checkEncodingEq (UserPreferencesResponse zeroNonNegativeInt Nothing emptyUserPreferencesPayload)
            checkEncodingEq (UpdateUserPreferencesRequest (Just 1) prefsPayload)
            checkEncodingEq (CursorPositionsResponse [SyncedCursorPosition docId 10 20 now])
            checkEncodingEq (BatchUpsertCursorsResponse (clampNonNegativeInt 1) zeroNonNegativeInt)

            -- DocumentId ToJSONKey/FromJSONKey round-trip and invalid key rejection
            let goalMap :: Map.Map DocumentId Int
                goalMap = Map.singleton docId 1234
            Aeson.decode (Aeson.encode goalMap) `shouldBe` Just goalMap
            (Aeson.decode "{\"bad id with spaces\":100}" :: Maybe (Map.Map DocumentId Int)) `shouldBe` Nothing

            -- FromJSON SearchQuery validates, trims, and rejects empty/control/overlong strings
            (Aeson.decode (Aeson.encode ("  検索クエリ  " :: Text)) :: Maybe SearchQuery) `shouldBe` fromRight Nothing (mkSearchQuery "検索クエリ")
            (Aeson.decode "\"   \"" :: Maybe SearchQuery) `shouldBe` Nothing
            (Aeson.decode "\"bad\\nquery\"" :: Maybe SearchQuery) `shouldBe` Nothing
            (Aeson.decode (Aeson.encode (Txt.replicate 201 "a")) :: Maybe SearchQuery) `shouldBe` Nothing

            -- Unified .:! policy: positive baseline (omitted key defaults) vs explicit JSON null rejection
            (Aeson.decode "{\"status\":\"ok\",\"version\":\"0.1.0\"}" :: Maybe HealthStatus) `shouldSatisfy` isJust
            (Aeson.decode "{\"status\":\"ok\",\"version\":\"0.1.0\",\"registration_enabled\":null}" :: Maybe HealthStatus) `shouldBe` Nothing

            (Aeson.decode "{\"tags\":[]}" :: Maybe TagListResponse) `shouldSatisfy` isJust
            (Aeson.decode "{\"tags\":[],\"tag_counts\":null}" :: Maybe TagListResponse) `shouldBe` Nothing

            (Aeson.decode "{\"folders\":[]}" :: Maybe FolderListResponse) `shouldSatisfy` isJust
            (Aeson.decode "{\"folders\":[],\"folder_counts\":null}" :: Maybe FolderListResponse) `shouldBe` Nothing

            (Aeson.decode "{}" :: Maybe UpsertDocumentShareRequest) `shouldSatisfy` isJust
            (Aeson.decode "{\"clear_passcode\":null}" :: Maybe UpsertDocumentShareRequest) `shouldBe` Nothing
            (Aeson.decode "{\"rotate_token\":null}" :: Maybe UpsertDocumentShareRequest) `shouldBe` Nothing

            (Aeson.decode "{\"id\":\"doc-1\",\"title\":\"T\",\"body\":\"B\",\"format\":\"markdown\",\"tags\":[],\"folder\":null,\"revision\":1,\"created_at\":\"2026-12-16T00:00:00Z\",\"updated_at\":\"2026-12-16T00:00:00Z\",\"deleted_at\":null}" :: Maybe Document)
                `shouldSatisfy` isJust
            (Aeson.decode "{\"id\":\"doc-1\",\"title\":\"T\",\"body\":\"B\",\"format\":\"markdown\",\"tags\":[],\"folder\":null,\"is_pinned\":null,\"revision\":1,\"created_at\":\"2026-12-16T00:00:00Z\",\"updated_at\":\"2026-12-16T00:00:00Z\",\"deleted_at\":null}" :: Maybe Document)
                `shouldBe` Nothing

            (Aeson.decode "{\"id\":\"doc-1\",\"title\":\"T\",\"format\":\"markdown\",\"tags\":[],\"folder\":null,\"revision\":1,\"created_at\":\"2026-12-16T00:00:00Z\",\"updated_at\":\"2026-12-16T00:00:00Z\",\"deleted_at\":null}" :: Maybe DocumentSummary)
                `shouldSatisfy` isJust
            (Aeson.decode "{\"id\":\"doc-1\",\"title\":\"T\",\"format\":\"markdown\",\"tags\":[],\"folder\":null,\"is_pinned\":null,\"revision\":1,\"created_at\":\"2026-12-16T00:00:00Z\",\"updated_at\":\"2026-12-16T00:00:00Z\",\"deleted_at\":null}" :: Maybe DocumentSummary)
                `shouldBe` Nothing

            (Aeson.decode "{\"match_count\":1}" :: Maybe SearchMatchInfo) `shouldSatisfy` isJust
            (Aeson.decode "{\"snippet\":null,\"match_count\":1}" :: Maybe SearchMatchInfo) `shouldBe` Nothing

            (Aeson.decode "{\"id\":\"doc-1\",\"title\":\"T\",\"folder\":null,\"format\":\"markdown\",\"updated_at\":\"2026-12-16T00:00:00Z\"}" :: Maybe BacklinkItem)
                `shouldSatisfy` isJust
            (Aeson.decode "{\"id\":\"doc-1\",\"title\":\"T\",\"folder\":null,\"format\":\"markdown\",\"updated_at\":\"2026-12-16T00:00:00Z\",\"snippet\":null}" :: Maybe BacklinkItem)
                `shouldBe` Nothing

            let validHash :: Text
                validHash = Txt.replicate 64 "a"
                revSumBase :: Aeson.Value
                revSumBase = Aeson.object
                    [ "id"                 Aeson..= ("rev-1" :: Text)
                    , "document_id"        Aeson..= ("doc-1" :: Text)
                    , "revision"           Aeson..= (1 :: Int)
                    , "parent_revision_id" Aeson..= Aeson.Null
                    , "title"              Aeson..= ("T" :: Text)
                    , "format"             Aeson..= ("markdown" :: Text)
                    , "content_hash"       Aeson..= validHash
                    , "created_at"         Aeson..= now
                    ]
                revSumNullAdded :: Aeson.Value
                revSumNullAdded = Aeson.object
                    [ "id"                 Aeson..= ("rev-1" :: Text)
                    , "document_id"        Aeson..= ("doc-1" :: Text)
                    , "revision"           Aeson..= (1 :: Int)
                    , "parent_revision_id" Aeson..= Aeson.Null
                    , "title"              Aeson..= ("T" :: Text)
                    , "format"             Aeson..= ("markdown" :: Text)
                    , "content_hash"       Aeson..= validHash
                    , "created_at"         Aeson..= now
                    , "added_lines"        Aeson..= Aeson.Null
                    ]
            (Aeson.decode (Aeson.encode revSumBase) :: Maybe RevisionSummary) `shouldSatisfy` isJust
            (Aeson.decode (Aeson.encode revSumNullAdded) :: Maybe RevisionSummary) `shouldBe` Nothing

            let revDetBase :: Aeson.Value
                revDetBase = Aeson.object
                    [ "id"                 Aeson..= ("rev-1" :: Text)
                    , "document_id"        Aeson..= ("doc-1" :: Text)
                    , "revision"           Aeson..= (1 :: Int)
                    , "parent_revision_id" Aeson..= Aeson.Null
                    , "title"              Aeson..= ("T" :: Text)
                    , "body"               Aeson..= ("B" :: Text)
                    , "format"             Aeson..= ("markdown" :: Text)
                    , "diff"               Aeson..= ("" :: Text)
                    , "content_hash"       Aeson..= validHash
                    , "created_at"         Aeson..= now
                    ]
                revDetNullRemoved :: Aeson.Value
                revDetNullRemoved = Aeson.object
                    [ "id"                 Aeson..= ("rev-1" :: Text)
                    , "document_id"        Aeson..= ("doc-1" :: Text)
                    , "revision"           Aeson..= (1 :: Int)
                    , "parent_revision_id" Aeson..= Aeson.Null
                    , "title"              Aeson..= ("T" :: Text)
                    , "body"               Aeson..= ("B" :: Text)
                    , "format"             Aeson..= ("markdown" :: Text)
                    , "diff"               Aeson..= ("" :: Text)
                    , "content_hash"       Aeson..= validHash
                    , "created_at"         Aeson..= now
                    , "removed_lines"      Aeson..= Aeson.Null
                    ]
            (Aeson.decode (Aeson.encode revDetBase) :: Maybe RevisionDetail) `shouldSatisfy` isJust
            (Aeson.decode (Aeson.encode revDetNullRemoved) :: Maybe RevisionDetail) `shouldBe` Nothing

            (Aeson.decode "{\"id\":\"tpl-1\",\"name\":\"N\",\"created_at\":\"2026-12-16T00:00:00Z\",\"updated_at\":\"2026-12-16T00:00:00Z\"}" :: Maybe DocumentTemplate)
                `shouldSatisfy` isJust
            (Aeson.decode "{\"id\":\"tpl-1\",\"name\":\"N\",\"format\":null,\"created_at\":\"2026-12-16T00:00:00Z\",\"updated_at\":\"2026-12-16T00:00:00Z\"}" :: Maybe DocumentTemplate)
                `shouldBe` Nothing

            (Aeson.decode "{\"name\":\"N\"}" :: Maybe UpsertTemplateRequest) `shouldSatisfy` isJust
            (Aeson.decode "{\"name\":\"N\",\"tags\":null}" :: Maybe UpsertTemplateRequest) `shouldBe` Nothing

            (Aeson.decode "{}" :: Maybe TemplateListResponse) `shouldSatisfy` isJust
            (Aeson.decode "{\"templates\":null}" :: Maybe TemplateListResponse) `shouldBe` Nothing

    describe "M76 Phase 2A (RF-CMN-05): Bounded numerics, sum-type invariants, and structured ValidationError" $ do
        it "validates Common.Quantity bounds and rejects out-of-range JSON values" $ do
            mkNonNegativeInt (-1) `shouldSatisfy` isLeft
            fmap nonNegativeIntValue (mkNonNegativeInt 0) `shouldBe` Right 0
            fmap nonNegativeIntValue (mkNonNegativeInt 42) `shouldBe` Right 42
            nonNegativeIntValue (clampNonNegativeInt (-10)) `shouldBe` 0
            (Aeson.decode "-1" :: Maybe NonNegativeInt) `shouldBe` Nothing
            fmap nonNegativeIntValue (Aeson.decode "0" :: Maybe NonNegativeInt) `shouldBe` Just 0

            mkNonNegativeInt64 (-1) `shouldSatisfy` isLeft
            fmap nonNegativeInt64Value (mkNonNegativeInt64 0) `shouldBe` Right 0
            nonNegativeInt64Value (clampNonNegativeInt64 (-99)) `shouldBe` 0
            nonNegativeInt64Value zeroNonNegativeInt64 `shouldBe` 0
            (Aeson.decode "-1" :: Maybe NonNegativeInt64) `shouldBe` Nothing

            mkPositiveInt 0 `shouldSatisfy` isLeft
            mkPositiveInt (-3) `shouldSatisfy` isLeft
            fmap positiveIntValue (mkPositiveInt 1) `shouldBe` Right 1
            (Aeson.decode "0" :: Maybe PositiveInt) `shouldBe` Nothing
            fmap positiveIntValue (Aeson.decode "7" :: Maybe PositiveInt) `shouldBe` Just 7

            mkPositiveInt64 0 `shouldSatisfy` isLeft
            fmap positiveInt64Value (mkPositiveInt64 100) `shouldBe` Right 100
            (Aeson.decode "0" :: Maybe PositiveInt64) `shouldBe` Nothing

            mkTrashRetentionDays 0 `shouldBe` Left (AuthValError (TrashRetentionDaysOutOfRange 0 minTrashRetentionDays maxTrashRetentionDays))
            mkTrashRetentionDays (maxTrashRetentionDays + 1) `shouldSatisfy` isLeft
            fmap trashRetentionDaysValue (mkTrashRetentionDays 30) `shouldBe` Right 30
            (Aeson.decode "0" :: Maybe TrashRetentionDays) `shouldBe` Nothing
            (Aeson.decode "3651" :: Maybe TrashRetentionDays) `shouldBe` Nothing
            fmap trashRetentionDaysValue (Aeson.decode "30" :: Maybe TrashRetentionDays) `shouldBe` Just 30

            mkWritingGoal (minWritingGoalChars - 1) `shouldSatisfy` isLeft
            mkWritingGoal (maxWritingGoalChars + 1) `shouldSatisfy` isLeft
            fmap writingGoalValue (mkWritingGoal 4000) `shouldBe` Right 4000
            (Aeson.decode "0" :: Maybe WritingGoal) `shouldBe` Nothing

            mkConflictIndex (-1) `shouldSatisfy` isLeft
            conflictIndexValue zeroConflictIndex `shouldBe` 0
            conflictIndexValue (nextConflictIndex zeroConflictIndex) `shouldBe` 1
            fmap conflictIndexValue (mkConflictIndex 5) `shouldBe` Right 5
            (Aeson.decode "-1" :: Maybe ConflictIndex) `shouldBe` Nothing

        it "rejects contradictory DocumentLifecycle (pinned + trashed), Share, Batch, and RevisionCompare JSON" $ do
            let now :: UTCTime
                now = UTCTime (fromGregorian 2026 12 16) (secondsToDiffTime 0)
            lifecycleFromFlags True Nothing `shouldBe` Right (DocActive True)
            lifecycleFromFlags False (Just now) `shouldBe` Right (DocTrashed now)
            lifecycleFromFlags True (Just now) `shouldSatisfy` isLeft

            -- Document / DocumentSummary reject is_pinned: true with non-null deleted_at
            (Aeson.decode "{\"id\":\"doc-1\",\"title\":\"T\",\"body\":\"B\",\"format\":\"markdown\",\"tags\":[],\"folder\":null,\"is_pinned\":true,\"revision\":1,\"created_at\":\"2026-12-16T00:00:00Z\",\"updated_at\":\"2026-12-16T00:00:00Z\",\"deleted_at\":\"2026-12-16T00:00:00Z\"}" :: Maybe Document)
                `shouldBe` Nothing
            (Aeson.decode "{\"id\":\"doc-1\",\"title\":\"T\",\"format\":\"markdown\",\"tags\":[],\"folder\":null,\"is_pinned\":true,\"revision\":1,\"created_at\":\"2026-12-16T00:00:00Z\",\"updated_at\":\"2026-12-16T00:00:00Z\",\"deleted_at\":\"2026-12-16T00:00:00Z\"}" :: Maybe DocumentSummary)
                `shouldBe` Nothing

            -- DocumentShareStatusResponse rejects contradictory shared / share / is_expired combinations
            (Aeson.decode "{\"shared\":true,\"share\":null}" :: Maybe DocumentShareStatusResponse) `shouldBe` Nothing
            (Aeson.decode "{\"shared\":true,\"share\":{\"token\":\"ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-abcd\",\"expires_at\":\"2026-12-15T00:00:00Z\",\"has_passcode\":false,\"is_expired\":true,\"created_at\":\"2026-12-14T00:00:00Z\",\"updated_at\":\"2026-12-14T00:00:00Z\"}}" :: Maybe DocumentShareStatusResponse)
                `shouldBe` Nothing
            (Aeson.decode "{\"shared\":false,\"share\":{\"token\":\"ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-abcd\",\"expires_at\":null,\"has_passcode\":false,\"is_expired\":false,\"created_at\":\"2026-12-14T00:00:00Z\",\"updated_at\":\"2026-12-14T00:00:00Z\"}}" :: Maybe DocumentShareStatusResponse)
                `shouldBe` Nothing
            (Aeson.decode "{\"shared\":false,\"share\":{\"token\":\"ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-abcd\",\"expires_at\":\"2026-12-15T00:00:00Z\",\"has_passcode\":false,\"is_expired\":true,\"created_at\":\"2026-12-14T00:00:00Z\",\"updated_at\":\"2026-12-14T00:00:00Z\"}}" :: Maybe DocumentShareStatusResponse)
                `shouldSatisfy` isJust

            -- UpsertDocumentShareRequest rejects passcode + clear_passcode: true
            (Aeson.decode "{\"passcode\":\"secret12\",\"clear_passcode\":true}" :: Maybe UpsertDocumentShareRequest)
                `shouldBe` Nothing

            -- PublicSharedDocumentResponse rejects contradictory passcode_required / document / expires_at combinations
            (Aeson.decode "{\"passcode_required\":false,\"expires_at\":null,\"document\":null}" :: Maybe PublicSharedDocumentResponse)
                `shouldBe` Nothing
            (Aeson.decode "{\"passcode_required\":true,\"expires_at\":null,\"document\":{\"title\":\"T\",\"body\":\"B\",\"format\":\"markdown\",\"updated_at\":\"2026-12-16T00:00:00Z\",\"expires_at\":null}}" :: Maybe PublicSharedDocumentResponse)
                `shouldBe` Nothing
            (Aeson.decode "{\"passcode_required\":false,\"expires_at\":\"2026-12-20T00:00:00Z\",\"document\":{\"title\":\"T\",\"body\":\"B\",\"format\":\"markdown\",\"updated_at\":\"2026-12-16T00:00:00Z\",\"expires_at\":null}}" :: Maybe PublicSharedDocumentResponse)
                `shouldBe` Nothing
            (Aeson.decode "{\"passcode_required\":false,\"expires_at\":null,\"document\":{\"title\":\"T\",\"body\":\"B\",\"format\":\"markdown\",\"updated_at\":\"2026-12-16T00:00:00Z\",\"expires_at\":\"2026-12-20T00:00:00Z\"}}" :: Maybe PublicSharedDocumentResponse)
                `shouldBe` Nothing
            (Aeson.decode "{\"passcode_required\":false,\"expires_at\":\"2026-12-20T00:00:00Z\",\"document\":{\"title\":\"T\",\"body\":\"B\",\"format\":\"markdown\",\"updated_at\":\"2026-12-16T00:00:00Z\",\"expires_at\":\"2026-12-20T00:00:00Z\"}}" :: Maybe PublicSharedDocumentResponse)
                `shouldSatisfy` isJust
            (Aeson.decode "{\"passcode_required\":false,\"document\":{\"title\":\"T\",\"body\":\"B\",\"format\":\"markdown\",\"updated_at\":\"2026-12-16T00:00:00Z\",\"expires_at\":null}}" :: Maybe PublicSharedDocumentResponse)
                `shouldSatisfy` isJust

            -- DocumentBatchResponse rejects mismatched affected_count
            (Aeson.decode "{\"affected_count\":2,\"affected_ids\":[\"doc-1\"],\"skipped_ids\":[]}" :: Maybe DocumentBatchResponse)
                `shouldBe` Nothing
            (Aeson.decode "{\"affected_count\":1,\"affected_ids\":[\"doc-1\"],\"skipped_ids\":[]}" :: Maybe DocumentBatchResponse)
                `shouldSatisfy` isJust

            -- RevisionCompareResponse rejects mismatched title_changed / format_changed (and accepts matching control)
            let validHash :: Text
                validHash = Txt.replicate 64 "a"
                mkRevObj :: Text -> Text -> Text -> Aeson.Value
                mkRevObj rid ttl fmt = Aeson.object
                    [ "id"                 Aeson..= rid
                    , "document_id"        Aeson..= ("doc-1" :: Text)
                    , "revision"           Aeson..= (1 :: Int)
                    , "parent_revision_id" Aeson..= Aeson.Null
                    , "title"              Aeson..= ttl
                    , "format"             Aeson..= fmt
                    , "content_hash"       Aeson..= validHash
                    , "created_at"         Aeson..= now
                    ]
                mkCompareObj :: Text -> Text -> Text -> Text -> Bool -> Bool -> Aeson.Value
                mkCompareObj t1 f1 t2 f2 titleChg fmtChg = Aeson.object
                    [ "document_id"    Aeson..= ("doc-1" :: Text)
                    , "from_revision"  Aeson..= mkRevObj "rev-1" t1 f1
                    , "to_revision"    Aeson..= mkRevObj "rev-2" t2 f2
                    , "title_changed"  Aeson..= titleChg
                    , "format_changed" Aeson..= fmtChg
                    , "body_diff"      Aeson..= ("" :: Text)
                    ]
                goodCompare :: Aeson.Value
                goodCompare = mkCompareObj "Old" "markdown" "New" "markdown" True False
                badTitleCompare :: Aeson.Value
                badTitleCompare = mkCompareObj "Old" "markdown" "New" "markdown" False False
                badFormatCompare :: Aeson.Value
                badFormatCompare = mkCompareObj "Same" "markdown" "Same" "plain_text" False False
            (Aeson.decode (Aeson.encode goodCompare) :: Maybe RevisionCompareResponse) `shouldSatisfy` isJust
            (Aeson.decode (Aeson.encode badTitleCompare) :: Maybe RevisionCompareResponse) `shouldBe` Nothing
            (Aeson.decode (Aeson.encode badFormatCompare) :: Maybe RevisionCompareResponse) `shouldBe` Nothing

        it "enforces SearchTerm non-empty smart constructor and structured PreferencesValError mapping" $ do
            mkSearchTerm "" `shouldBe` Nothing
            case mkSearchTerm "  Alpha設定  " of
                Nothing -> expectationFailure "Expected valid SearchTerm"
                Just term -> do
                    searchTermRaw term `shouldBe` "  Alpha設定  "
                    searchTermNormalized term `shouldBe` "  alpha設定  "

            -- validateUserPreferencesPayloadV returns structured PreferencesValError mapped identically to ApiError
            let tooManyExts :: UserPreferencesPayload
                tooManyExts = emptyUserPreferencesPayload
                    { enabledExtensions = [Txt.pack ("ext-" <> show i) | i <- [1 .. maxEnabledExtensionsCount + 1]]
                    }
            case validateUserPreferencesPayloadV tooManyExts of
                Left err@(PreferencesValError (PreferencesFieldInvalid fld _)) -> do
                    fld `shouldBe` "enabled_extensions"
                    validationErrorField err `shouldBe` "enabled_extensions"
                    (validationErrorToApiError err).code `shouldBe` ErrValidation
                    (validationErrorToApiError err).field `shouldBe` Just "enabled_extensions"
                other -> expectationFailure ("Expected PreferencesFieldInvalid, got: " <> show other)

            let overErr :: ValidationError
                overErr = PreferencesValError (PreferencesPayloadTooLarge 300000 maxUserPreferencesBytes)
            (validationErrorToApiError overErr).code `shouldBe` ErrPayloadTooLarge
            (validationErrorToApiError overErr).field `shouldBe` Just "preferences"
