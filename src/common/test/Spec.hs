{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module Main
    ( main
    ) where

import qualified Data.Aeson                    as Aeson
import qualified Data.Char                     as Char
import           Data.Either                   (isLeft)
import qualified Data.List.NonEmpty            as NE
import qualified Data.Map.Strict               as Map
import           Data.Maybe                    (isNothing)
import qualified Data.Set                      as Set
import           Data.Text                     (Text)
import qualified Data.Text                     as Txt
import           Data.Time.Calendar            (fromGregorian)
import           Data.Time.Clock               (UTCTime(..), secondsToDiffTime)
import           TamaTsuzura.Common.Api
    ( ApiError(..)
    , ApiErrorCode(..)
    , CreateDocumentRequest(..)
    , DocumentListQuery(..)
    , DocumentListResponse(..)
    , DocumentSortOrder(..)
    , DocumentStatusFilter(..)
    , FolderCountEntry(..)
    , FolderFilter(..)
    , FolderListResponse(..)
    , HealthStatus(..)
    , SystemVersionInfo(..)
    , TagListResponse(..)
    , UpdateDocumentPinRequest(..)
    , UpdateDocumentRequest(..)
    , defaultCreateDocumentRequest
    , defaultDocumentListQuery
    , defaultDocumentSortOrder
    , emptyFolderListResponse
    , emptySystemVersionInfo
    , healthOk
    , listLimitValue
    , listOffsetValue
    , matchesDocumentStatus
    , mkListLimit
    , mkListOffset
    , mkSearchQuery
    , mkSimpleFolderListResponse
    , parseApiErrorCode
    , parseDocumentSortOrder
    , parseDocumentStatusFilter
    , validateCreateDocumentRequest
    , validateUpdateDocumentRequest
    , validationErrorToApiError
    )
import           TamaTsuzura.Common.Auth
    ( AuthSessionResponse(..)
    , ChangePasswordRequest(..)
    , CsrfToken
    , DisplayName
    , LoginRequest(..)
    , Password
    , RegisterRequest(..)
    , RevokeSessionsResponse(..)
    , UpdateProfileRequest(..)
    , UserId
    , UserProfile(..)
    , Username
    , mkCsrfToken
    , mkDisplayName
    , mkPassword
    , mkUserId
    , mkUsername
    , passwordByteLength
    , passwordCharLength
    , unsafePasswordText
    , validateChangePasswordRequest
    , validateNewPassword
    , validateRegisterRequest
    )
import           TamaTsuzura.Common.Diff
    ( DiffError(..)
    , ParsedDiff(..)
    , UnifiedDiff(..)
    , applyParsedDiff
    , applyUnifiedDiff
    , applyUnifiedDiffReverse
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
import           TamaTsuzura.Common.Revision
    ( ContentHash
    , RestoreRevisionRequest(..)
    , RevisionCompareResponse(..)
    , RevisionDetail(..)
    , RevisionId
    , RevisionListResponse(..)
    , RevisionSummary(..)
    , defaultRestoreRevisionRequest
    , mkContentHash
    , mkRevisionId
    , revisionContentCanonicalText
    , toRevisionSummary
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
import           TamaTsuzura.Common.Text
    ( ToText(..)
    , assignUniqueSlug
    , headingAnchorPrefix
    , slugifyHeading
    , stripInlineMarkdownForSlug
    , toHeadingAnchorId
    )
import           TamaTsuzura.Common.Validation
    ( ValidationError(..)
    , contentHashHexLength
    , defaultListLimit
    , maxCsrfTokenLength
    , maxDisplayNameLength
    , maxDocumentBodyBytes
    , maxDocumentIdLength
    , maxDocumentTitleLength
    , maxFolderDepth
    , maxFolderPathLength
    , maxListLimit
    , maxPasswordBytes
    , maxRevisionIdLength
    , maxSearchQueryLength
    , maxTagLength
    , maxTagsPerDocument
    , maxUserIdLength
    , maxUsernameLength
    , minCsrfTokenLength
    , minListLimit
    , minPasswordLength
    , minRevisionNumber
    , minUsernameLength
    , validationErrorField
    )
import           Test.Hspec                    (Spec, describe, expectationFailure, hspec, it, shouldBe, shouldSatisfy)
import           Test.QuickCheck               (Gen, chooseInt, elements, forAll, listOf, listOf1, property, vectorOf)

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
            validateChangePasswordRequest goodReq `shouldBe` Right goodReq
            Aeson.decode (Aeson.encode goodReq) `shouldBe` Just goodReq

            let revResp :: RevokeSessionsResponse
                revResp = RevokeSessionsResponse { revokedCount = 3 }
                zeroRevResp :: RevokeSessionsResponse
                zeroRevResp = RevokeSessionsResponse { revokedCount = 0 }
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
            mkDocumentId "" `shouldBe` Left EmptyDocumentId
            mkDocumentId (Txt.replicate (maxDocumentIdLength + 1) "a")
                `shouldBe` Left (DocumentIdTooLong (maxDocumentIdLength + 1) maxDocumentIdLength)
            mkDocumentId "bad/id" `shouldBe` Left (InvalidDocumentIdChar "bad/id")
            mkDocumentId "bad id" `shouldBe` Left (InvalidDocumentIdChar "bad id")
            mkDocumentId "日本語" `shouldBe` Left (InvalidDocumentIdChar "日本語")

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
                `shouldBe` Left (TitleTooLong (maxDocumentTitleLength + 1) maxDocumentTitleLength)
            mkDocumentTitle "line1\nline2" `shouldBe` Left TitleContainsControlChar
            mkDocumentTitle "tab\there" `shouldBe` Left TitleContainsControlChar
            mkDocumentTitle "nul\0byte" `shouldBe` Left TitleContainsControlChar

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
                `shouldBe` Left (BodyTooLarge (maxDocumentBodyBytes + 1) maxDocumentBodyBytes)
            mkDocumentBody overMultibyteBody
                `shouldBe` Left (BodyTooLarge (multibyteCount * 3) maxDocumentBodyBytes)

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
            parseDocumentFormat "html" `shouldBe` Left (InvalidDocumentFormat "html")
            (Aeson.decode "\"html\"" :: Maybe DocumentFormat) `shouldBe` Nothing

    describe "Tag and TagSet" $ do
        it "validates and trims tags while rejecting empty, control chars, and overly long tags" $ do
            fmap toText (mkTag "  仕事  ") `shouldBe` Right "仕事"
            mkTag "" `shouldBe` Left EmptyTag
            mkTag "   " `shouldBe` Left EmptyTag
            mkTag "a\nb" `shouldBe` Left (TagContainsControlChar "a\nb")
            let maxTag :: Text
                maxTag = Txt.replicate maxTagLength "t"
            fmap toText (mkTag maxTag) `shouldBe` Right maxTag
            mkTag (Txt.replicate (maxTagLength + 1) "t")
                `shouldBe` Left (TagTooLong (maxTagLength + 1) maxTagLength)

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
                `shouldBe` Left (TooManyTags (maxTagsPerDocument + 1) maxTagsPerDocument)
            mkTagSetFromTexts tooManyDupTexts
                `shouldBe` Left (TooManyTags (maxTagsPerDocument + 1) maxTagsPerDocument)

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
            mkFolderPath "" `shouldBe` Left EmptyFolderPath
            mkFolderPath "/" `shouldBe` Left EmptyFolderPath
            mkFolderPath "///" `shouldBe` Left EmptyFolderPath
            mkFolderPath "work//notes" `shouldBe` Left (InvalidFolderPathSegment "work//notes")
            mkFolderPath "." `shouldBe` Left (InvalidFolderPathSegment ".")
            mkFolderPath ".." `shouldBe` Left (InvalidFolderPathSegment "..")
            mkFolderPath "work/./notes" `shouldBe` Left (InvalidFolderPathSegment "work/./notes")
            mkFolderPath "work/../secret" `shouldBe` Left (InvalidFolderPathSegment "work/../secret")
            mkFolderPath "work\\notes" `shouldBe` Left (InvalidFolderPathSegment "work\\notes")
            mkFolderPath "work/\nnotes" `shouldBe` Left (InvalidFolderPathSegment "work/\nnotes")
            mkFolderPath " work/notes" `shouldBe` Left (InvalidFolderPathSegment " work/notes")
            mkFolderPath "work/notes " `shouldBe` Left (InvalidFolderPathSegment "work/notes ")

            let maxDepthPath :: Text
                maxDepthPath = Txt.intercalate "/" (replicate maxFolderDepth "a")
                tooDeepPath :: Text
                tooDeepPath = Txt.intercalate "/" (replicate (maxFolderDepth + 1) "a")
            fmap toText (mkFolderPath maxDepthPath) `shouldBe` Right maxDepthPath
            mkFolderPath tooDeepPath `shouldBe` Left (FolderPathTooDeep (maxFolderDepth + 1) maxFolderDepth)

            let maxLenPath :: Text
                maxLenPath = Txt.replicate maxFolderPathLength "a"
                tooLongPath :: Text
                tooLongPath = Txt.replicate (maxFolderPathLength + 1) "a"
            fmap toText (mkFolderPath maxLenPath) `shouldBe` Right maxLenPath
            mkFolderPath tooLongPath `shouldBe` Left (FolderPathTooLong (maxFolderPathLength + 1) maxFolderPathLength)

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
                            { id        = docId
                            , title     = docTitle
                            , body      = DocumentBody "# Hello\n本文です。"
                            , format    = FormatMarkdown
                            , folder    = Just docFolder
                            , tags      = docTags
                            , isPinned  = False
                            , revision  = initialRevisionNumber
                            , createdAt = sampleTime
                            , updatedAt = sampleLaterTime
                            , deletedAt = Nothing
                            }
                        summary :: DocumentSummary
                        summary = toDocumentSummary doc
                        pinnedDoc :: Document
                        pinnedDoc = Document
                            { id        = doc.id
                            , title     = doc.title
                            , body      = doc.body
                            , format    = doc.format
                            , folder    = doc.folder
                            , tags      = doc.tags
                            , isPinned  = True
                            , revision  = doc.revision
                            , createdAt = doc.createdAt
                            , updatedAt = doc.updatedAt
                            , deletedAt = doc.deletedAt
                            }
                        trashedDoc :: Document
                        trashedDoc = Document
                            { id        = doc.id
                            , title     = doc.title
                            , body      = doc.body
                            , format    = doc.format
                            , folder    = doc.folder
                            , tags      = doc.tags
                            , isPinned  = False
                            , revision  = nextRevisionNumber doc.revision
                            , createdAt = doc.createdAt
                            , updatedAt = doc.updatedAt
                            , deletedAt = Just sampleLaterTime
                            }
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
            defaultDocumentListQuery.tag `shouldBe` Nothing
            defaultDocumentListQuery.folderFilter `shouldBe` FolderFilterAll
            defaultDocumentListQuery.search `shouldBe` Nothing
            defaultDocumentListQuery.sort `shouldBe` defaultDocumentSortOrder
            listLimitValue defaultDocumentListQuery.limit `shouldBe` defaultListLimit
            listOffsetValue defaultDocumentListQuery.offset `shouldBe` 0

        it "round-trips all DocumentSortOrder values via parseDocumentSortOrder and JSON" $ do
            let allSorts :: [DocumentSortOrder]
                allSorts = [minBound .. maxBound]
            mapM_ (\ s -> parseDocumentSortOrder (toText s) `shouldBe` Right s) allSorts
            mapM_ (\ s -> Aeson.decode (Aeson.encode s) `shouldBe` Just s) allSorts
            parseDocumentSortOrder "unknown_sort" `shouldBe` Left (InvalidDocumentSortOrder "unknown_sort")

        it "parses and matches DocumentStatusFilter values" $ do
            let allFilters :: [DocumentStatusFilter]
                allFilters = [minBound .. maxBound]
            map (parseDocumentStatusFilter . toText) allFilters `shouldBe` map Right allFilters
            map (Aeson.decode . Aeson.encode) allFilters `shouldBe` map Just allFilters
            parseDocumentStatusFilter "deleted" `shouldBe` Left (InvalidDocumentStatusFilter "deleted")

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
            mkSearchQuery "bad\nquery" `shouldBe` Left SearchQueryContainsControlChar
            mkSearchQuery (Txt.replicate (maxSearchQueryLength + 1) "q")
                `shouldBe` Left (SearchQueryTooLong (maxSearchQueryLength + 1) maxSearchQueryLength)

            fmap listLimitValue (mkListLimit minListLimit) `shouldBe` Right minListLimit
            fmap listLimitValue (mkListLimit maxListLimit) `shouldBe` Right maxListLimit
            mkListLimit 0 `shouldBe` Left (ListLimitOutOfRange 0 minListLimit maxListLimit)
            mkListLimit (maxListLimit + 1)
                `shouldBe` Left (ListLimitOutOfRange (maxListLimit + 1) minListLimit maxListLimit)

            fmap listOffsetValue (mkListOffset 0) `shouldBe` Right 0
            fmap listOffsetValue (mkListOffset 100) `shouldBe` Right 100
            mkListOffset (-1) `shouldBe` Left (NegativeListOffset (-1))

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
                    { title    = emptyDocumentTitle
                    , body     = emptyDocumentBody
                    , format   = FormatMarkdown
                    , folder   = Nothing
                    , tags     = emptyTagSet
                    , isPinned = True
                    }
            Aeson.decode "{\"is_pinned\":true}" `shouldBe` Just pinnedCreateReq
            validateCreateDocumentRequest defaultCreateDocumentRequest
                `shouldBe` Right defaultCreateDocumentRequest
            let oversizedReq :: CreateDocumentRequest
                oversizedReq = CreateDocumentRequest
                    { title    = emptyDocumentTitle
                    , body     = DocumentBody (Txt.replicate (maxDocumentBodyBytes + 1) "x")
                    , format   = FormatMarkdown
                    , folder   = Nothing
                    , tags     = emptyTagSet
                    , isPinned = False
                    }
            validateCreateDocumentRequest oversizedReq
                `shouldBe` Left (BodyTooLarge (maxDocumentBodyBytes + 1) maxDocumentBodyBytes)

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
                    { documents = []
                    , total     = 0
                    }
            Aeson.decode (Aeson.encode emptyListRes) `shouldBe` Just emptyListRes
            (Aeson.decode "{\"documents\":[],\"total\":-1}" :: Maybe DocumentListResponse) `shouldBe` Nothing

            case (mkTag "work", mkFolderPath "projects/tamatsuzura") of
                (Right tag, Right fp) -> do
                    let tagRes :: TagListResponse
                        tagRes = TagListResponse { tags = [tag] }
                        folderRes :: FolderListResponse
                        folderRes = FolderListResponse
                            { folders      = [fp]
                            , folderCounts = [FolderCountEntry { folder = fp, count = 3 }]
                            , rootCount    = 2
                            , totalCount   = 5
                            }
                    Aeson.decode (Aeson.encode tagRes) `shouldBe` Just tagRes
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
                fieldErr = validationErrorToApiError TitleContainsControlChar
                tooLargeErr :: ApiError
                tooLargeErr = validationErrorToApiError (BodyTooLarge (maxDocumentBodyBytes + 1) maxDocumentBodyBytes)

            Aeson.toJSON noFieldErr `shouldBe` Aeson.object
                [ "error"   Aeson..= ("not_found" :: Text)
                , "message" Aeson..= ("Document not found" :: Text)
                ]
            Aeson.toJSON fieldErr `shouldBe` Aeson.object
                [ "error"   Aeson..= ("validation_error" :: Text)
                , "message" Aeson..= toText TitleContainsControlChar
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
                    [ (EmptyDocumentId,                         "id")
                    , (DocumentIdTooLong 65 64,                 "id")
                    , (InvalidDocumentIdChar "bad/id",          "id")
                    , (TitleTooLong 256 255,                    "title")
                    , (TitleContainsControlChar,                "title")
                    , (BodyTooLarge 10 5,                       "body")
                    , (InvalidDocumentFormat "html",            "format")
                    , (EmptyTag,                                "tags")
                    , (TagTooLong 65 64,                        "tags")
                    , (TagContainsControlChar "a\nb",           "tags")
                    , (TooManyTags 51 50,                       "tags")
                    , (EmptyFolderPath,                         "folder")
                    , (FolderPathTooLong 256 255,               "folder")
                    , (FolderPathTooDeep 11 10,                 "folder")
                    , (InvalidFolderPathSegment "..",           "folder")
                    , (InvalidDocumentStatusFilter "bad",       "status")
                    , (InvalidDocumentSortOrder "bad",          "sort")
                    , (SearchQueryTooLong 201 200,              "q")
                    , (SearchQueryContainsControlChar,          "q")
                    , (ListLimitOutOfRange 0 1 200,             "limit")
                    , (NegativeListOffset (-1),                 "offset")
                    , (EmptyUserId,                             "user_id")
                    , (UserIdTooLong 65 64,                     "user_id")
                    , (InvalidUserIdChar "bad/uid",             "user_id")
                    , (UsernameTooShort 2 3,                    "username")
                    , (UsernameTooLong 33 32,                   "username")
                    , (InvalidUsernameFormat "-bad",            "username")
                    , (EmptyDisplayName,                        "display_name")
                    , (DisplayNameTooLong 65 64,                "display_name")
                    , (DisplayNameContainsControlChar,          "display_name")
                    , (EmptyPassword,                           "password")
                    , (PasswordTooShort 4 8,                    "password")
                    , (PasswordTooLong 129 128,                 "password")
                    , (PasswordContainsNullChar,                "password")
                    , (InvalidCsrfToken,                        "csrf_token")
                    , (EmptyRevisionId,                         "revision_id")
                    , (RevisionIdTooLong 65 64,                 "revision_id")
                    , (InvalidRevisionIdChar "bad/rev",         "revision_id")
                    , (InvalidRevisionNumber 0,                 "revision")
                    , (InvalidContentHash "short",              "content_hash")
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
            mkUserId "" `shouldBe` Left EmptyUserId
            mkUserId (Txt.replicate (maxUserIdLength + 1) "u")
                `shouldBe` Left (UserIdTooLong (maxUserIdLength + 1) maxUserIdLength)
            mkUserId "user/1" `shouldBe` Left (InvalidUserIdChar "user/1")
            (Aeson.decode "\"user/1\"" :: Maybe UserId) `shouldBe` Nothing

        it "normalizes Username to lowercase ASCII and validates format boundaries" $ do
            fmap toText (mkUsername "  Alice_01-dev  ") `shouldBe` Right "alice_01-dev"
            mkUsername "ab" `shouldBe` Left (UsernameTooShort 2 minUsernameLength)
            mkUsername (Txt.replicate (maxUsernameLength + 1) "a")
                `shouldBe` Left (UsernameTooLong (maxUsernameLength + 1) maxUsernameLength)
            mkUsername "_alice" `shouldBe` Left (InvalidUsernameFormat "_alice")
            mkUsername "-alice" `shouldBe` Left (InvalidUsernameFormat "-alice")
            mkUsername "alice.dev" `shouldBe` Left (InvalidUsernameFormat "alice.dev")
            mkUsername "ありす" `shouldBe` Left (InvalidUsernameFormat "ありす")
            mkUsername "alice\n01" `shouldBe` Left (InvalidUsernameFormat "alice\n01")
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
            mkDisplayName "" `shouldBe` Left EmptyDisplayName
            mkDisplayName "   " `shouldBe` Left EmptyDisplayName
            mkDisplayName "line1\nline2" `shouldBe` Left DisplayNameContainsControlChar
            let maxName :: Text
                maxName = Txt.replicate maxDisplayNameLength "あ"
            fmap toText (mkDisplayName maxName) `shouldBe` Right maxName
            mkDisplayName (Txt.replicate (maxDisplayNameLength + 1) "あ")
                `shouldBe` Left (DisplayNameTooLong (maxDisplayNameLength + 1) maxDisplayNameLength)
            (Aeson.decode "\"\"" :: Maybe DisplayName) `shouldBe` Nothing

        it "validates Password, redacts Show output, preserves whitespace, and enforces signup min length" $ do
            mkPassword "" `shouldBe` Left EmptyPassword
            mkPassword "abc\0defg" `shouldBe` Left PasswordContainsNullChar
            mkPassword (Txt.replicate (maxPasswordBytes + 1) "a")
                `shouldBe` Left (PasswordTooLong (maxPasswordBytes + 1) maxPasswordBytes)
            let multibyteOver :: Text
                multibyteOver = Txt.replicate ((maxPasswordBytes `div` 3) + 1) "あ"
            mkPassword multibyteOver
                `shouldBe` Left (PasswordTooLong (((maxPasswordBytes `div` 3) + 1) * 3) maxPasswordBytes)

            -- ログイン用に 8 文字未満も mkPassword 自体は通しつつ、validateNewPassword で拒否する
            case mkPassword " short " of
                Left err -> expectationFailure ("Expected short password to construct for login, got: " <> show err)
                Right pw -> do
                    unsafePasswordText pw `shouldBe` " short "
                    passwordCharLength pw `shouldBe` 7
                    passwordByteLength pw `shouldBe` 7
                    show pw `shouldBe` "<redacted>"
                    validateNewPassword pw `shouldBe` Left (PasswordTooShort 7 minPasswordLength)

            case mkPassword "correct-horse-battery" of
                Left err -> expectationFailure ("Expected valid password, got: " <> show err)
                Right pw -> do
                    validateNewPassword pw `shouldBe` Right pw
                    show pw `shouldBe` "<redacted>"
                    Aeson.decode (Aeson.encode pw) `shouldBe` Just pw
            -- 正当境界値: ちょうど 8 文字およびちょうど 128 UTF-8 バイト
            case mkPassword (Txt.replicate minPasswordLength "p") of
                Left err -> expectationFailure ("Expected 8-char password to succeed, got: " <> show err)
                Right pw -> validateNewPassword pw `shouldBe` Right pw
            case mkPassword (Txt.replicate maxPasswordBytes "a") of
                Left err -> expectationFailure ("Expected 128-byte password to succeed, got: " <> show err)
                Right pw -> do
                    passwordByteLength pw `shouldBe` maxPasswordBytes
                    validateNewPassword pw `shouldBe` Right pw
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
            mkCsrfToken (Txt.replicate (minCsrfTokenLength - 1) "A") `shouldBe` Left InvalidCsrfToken
            mkCsrfToken (Txt.replicate (maxCsrfTokenLength + 1) "A") `shouldBe` Left InvalidCsrfToken
            mkCsrfToken (Txt.replicate minCsrfTokenLength "!") `shouldBe` Left InvalidCsrfToken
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
                    validateRegisterRequest regReq `shouldBe` Right regReq
                    validateRegisterRequest shortRegReq `shouldBe` Left (PasswordTooShort 7 minPasswordLength)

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
            mkRevisionId "" `shouldBe` Left EmptyRevisionId
            mkRevisionId (Txt.replicate (maxRevisionIdLength + 1) "r")
                `shouldBe` Left (RevisionIdTooLong (maxRevisionIdLength + 1) maxRevisionIdLength)
            mkRevisionId "rev/1" `shouldBe` Left (InvalidRevisionIdChar "rev/1")
            (Aeson.decode "\"rev/1\"" :: Maybe RevisionId) `shouldBe` Nothing

            revisionNumberValue initialRevisionNumber `shouldBe` minRevisionNumber
            revisionNumberValue (nextRevisionNumber initialRevisionNumber) `shouldBe` 2
            fmap revisionNumberValue (mkRevisionNumber 1) `shouldBe` Right 1
            mkRevisionNumber 0 `shouldBe` Left (InvalidRevisionNumber 0)
            mkRevisionNumber (-5) `shouldBe` Left (InvalidRevisionNumber (-5))
            (Aeson.decode "0" :: Maybe RevisionNumber) `shouldBe` Nothing
            Aeson.decode (Aeson.encode initialRevisionNumber) `shouldBe` Just initialRevisionNumber

            let validHash :: Text
                validHash = Txt.replicate contentHashHexLength "a"
                upperHash :: Text
                upperHash = Txt.replicate contentHashHexLength "A"
                nonHexHash :: Text
                nonHexHash = Txt.replicate contentHashHexLength "g"
            fmap toText (mkContentHash validHash) `shouldBe` Right validHash
            mkContentHash upperHash `shouldBe` Left (InvalidContentHash upperHash)
            mkContentHash nonHexHash `shouldBe` Left (InvalidContentHash nonHexHash)
            mkContentHash "deadbeef" `shouldBe` Left (InvalidContentHash "deadbeef")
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
                            { id               = revId
                            , documentId       = docId
                            , revision         = revNum
                            , parentRevisionId = Just parentId
                            , title            = revTitle
                            , body             = DocumentBody "new\n"
                            , format           = FormatMarkdown
                            , diff             = sampleDiff
                            , contentHash      = hashVal
                            , createdAt        = sampleLaterTime
                            }
                        summary :: RevisionSummary
                        summary = toRevisionSummary detail
                        listRes :: RevisionListResponse
                        listRes = RevisionListResponse
                            { revisions = [summary]
                            , total     = 2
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
                            { id               = parentId
                            , documentId       = docId
                            , revision         = initialRevisionNumber
                            , parentRevisionId = Nothing
                            , title            = emptyDocumentTitle
                            , body             = DocumentBody "old\n"
                            , format           = FormatMarkdown
                            , diff             = generateUnifiedDiff "" "old\n"
                            , contentHash      = hashVal
                            , createdAt        = sampleTime
                            }
                    Aeson.decode (Aeson.encode initialDetail) `shouldBe` Just initialDetail

                    -- RevisionCompareResponse の JSON キーおよび往復
                    let cmpRes :: RevisionCompareResponse
                        cmpRes = RevisionCompareResponse
                            { documentId    = docId
                            , fromRevision  = toRevisionSummary initialDetail
                            , toRevision    = summary
                            , titleChanged  = True
                            , formatChanged = False
                            , bodyDiff      = sampleDiff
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
                _ -> expectationFailure "Expected sample revision DTO components to construct successfully"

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
            mergeThreeWay "" "" "" `shouldBe` MergeOutcome { regions = [], conflictCount = 0, hasConflicts = False }
            mergeThreeWay "a\nb\n" "" "" `shouldBe` MergeOutcome { regions = [], conflictCount = 0, hasConflicts = False }
            mergeThreeWay "a\nb\n" "a\nb\n" "a\nb\n"
                `shouldBe` MergeOutcome { regions = [MergeClean ["a\n", "b\n"]], conflictCount = 0, hasConflicts = False }
            mergeThreeWay "a\nb\n" "x\n" "a\nb\n"
                `shouldBe` MergeOutcome { regions = [MergeClean ["x\n"]], conflictCount = 0, hasConflicts = False }
            mergeThreeWay "a\nb\n" "a\nb\n" "y\n"
                `shouldBe` MergeOutcome { regions = [MergeClean ["y\n"]], conflictCount = 0, hasConflicts = False }
            mergeThreeWay "a\nb\n" "z" "z"
                `shouldBe` MergeOutcome { regions = [MergeClean ["z"]], conflictCount = 0, hasConflicts = False }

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
            outcome.hasConflicts `shouldBe` True
            outcome.conflictCount `shouldBe` 1
            resolveMergeOutcome Map.empty outcome `shouldBe` Left 0
            resolveMergeOutcome (Map.singleton 0 ChooseOurs) outcome `shouldBe` Right ours
            resolveMergeOutcome (Map.singleton 0 ChooseTheirs) outcome `shouldBe` Right theirs
            resolveMergeOutcome (Map.singleton 0 ChooseBase) outcome `shouldBe` Right base
            resolveMergeOutcome (Map.singleton 0 ChooseBothOursFirst) outcome
                `shouldBe` Right "header\nlocal-change\nserver-change\nfooter\n"
            resolveMergeOutcome (Map.singleton 0 ChooseBothTheirsFirst) outcome
                `shouldBe` Right "header\nserver-change\nlocal-change\nfooter\n"
            resolveMergeOutcome (Map.singleton 0 (ChooseCustom "manual-merge\n")) outcome
                `shouldBe` Right "header\nmanual-merge\nfooter\n"
            -- ChooseCustom without trailing newline before following lines automatically inserts '\n' to prevent line-join corruption
            resolveMergeOutcome (Map.singleton 0 (ChooseCustom "manual-merge-no-nl")) outcome
                `shouldBe` Right "header\nmanual-merge-no-nl\nfooter\n"
            -- ChooseCustom empty (deletion) does not inject a spurious blank line
            resolveMergeOutcome (Map.singleton 0 (ChooseCustom "")) outcome
                `shouldBe` Right "header\nfooter\n"
            -- ChooseCustom at EOF preserves absence of trailing newline
            let eofOutcome :: MergeOutcome
                eofOutcome = mergeThreeWay "top\nbase-eof" "top\nours-eof" "top\ntheirs-eof"
            resolveMergeOutcome (Map.singleton 0 (ChooseCustom "custom-eof")) eofOutcome
                `shouldBe` Right "top\ncustom-eof"
            let rendered :: Text
                rendered = renderMergedText defaultConflictMarkerLabels outcome
            Txt.isInfixOf "<<<<<<< LOCAL\nlocal-change\n=======\nserver-change\n>>>>>>> SERVER\n" rendered
                `shouldBe` True

        it "handles empty base, no-trailing-newline conflicts, same-position pure insertions, transitive clustering, and adjacent edits" $ do
            -- 1. Empty base with divergent insertions on both sides
            let emptyDiv :: MergeOutcome
                emptyDiv = mergeThreeWay "" "local-only" "server-only"
            emptyDiv.hasConflicts `shouldBe` True
            emptyDiv.conflictCount `shouldBe` 1
            resolveMergeOutcome (Map.singleton 0 ChooseBothOursFirst) emptyDiv
                `shouldBe` Right "local-only\nserver-only"
            resolveMergeOutcome (Map.singleton 0 ChooseBothTheirsFirst) emptyDiv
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
            resolveMergeOutcome (Map.singleton 0 ChooseOurs) transOutcome `shouldBe` Right transOurs
            resolveMergeOutcome (Map.singleton 0 ChooseTheirs) transOutcome `shouldBe` Right transTheirs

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
            resolveMergeOutcome (Map.singleton 0 ChooseOurs) multiOutcome `shouldBe` Left 1
            resolveMergeOutcome (Map.fromList [(0, ChooseOurs), (1, ChooseTheirs)]) multiOutcome
                `shouldBe` Right "A1\nmid\nB2\n"

        it "satisfies MergeOutcome structural invariants and resolution laws on multi-line inputs (QuickCheck)" $
            forAll ((,,) <$> genDiffText <*> genDiffText <*> genDiffText) $ \ (b, o, t) ->
                let outcome :: MergeOutcome
                    outcome = mergeThreeWay b o t

                    conflictIndices :: [Int]
                    conflictIndices = [ cb.conflictIndex | MergeConflict cb <- outcome.regions ]

                    hasNoEmptyOrAdjacentClean :: [MergeRegion] -> Bool
                    hasNoEmptyOrAdjacentClean []                                = True
                    hasNoEmptyOrAdjacentClean (MergeClean [] : _)               = False
                    hasNoEmptyOrAdjacentClean (MergeClean{} : MergeClean{} : _) = False
                    hasNoEmptyOrAdjacentClean (_ : rest)                        = hasNoEmptyOrAdjacentClean rest

                    allOurs :: Map.Map Int ConflictChoice
                    allOurs = Map.fromList [ (i, ChooseOurs) | i <- [0 .. outcome.conflictCount - 1] ]

                    allTheirs :: Map.Map Int ConflictChoice
                    allTheirs = Map.fromList [ (i, ChooseTheirs) | i <- [0 .. outcome.conflictCount - 1] ]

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
