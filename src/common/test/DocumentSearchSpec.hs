{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | 文書基本値型・タグ・フォルダ・検索・テンプレート・文書間リンクの仕様テスト。
module DocumentSearchSpec
    ( spec
    ) where

import qualified Data.Aeson                  as Aeson
import qualified Data.Char                   as Char
import           Data.Either                 (isLeft)
import qualified Data.List.NonEmpty          as NE
import           Data.Text                   (Text)
import qualified Data.Text                   as Txt
import           Data.Time.Calendar          (fromGregorian)
import           Data.Time.Clock             (UTCTime(..), secondsToDiffTime)
import           TamaTsuzura.Common.Api
    ( ApiError(..)
    , ApiErrorCode(..)
    , CreateDocumentRequest(..)
    , DocumentSortOrder(..)
    , FolderFilter(..)
    , TagFilter(..)
    , TagFilterMode(..)
    , matchesTagFilter
    , mkSearchQuery
    , parseTagFilterMode
    , validationErrorToApiError
    )
import           TamaTsuzura.Common.DocLink
    ( BacklinkItem(..)
    , BacklinksResponse(..)
    , mkBacklinksResponse
    , ExtractedDocLink(..)
    , ParsedWikiLink(..)
    , extractDocumentLinksWithSnippets
    , extractInternalDocumentIdFromUrl
    , maxBacklinkSnippetChars
    , maxExtractedLinksPerDocument
    , normalizeDocLinkTitle
    , parseWikiLinkAt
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
    , mkTag
    , mkTagSet
    , mkTagSetFromTexts
    , nextRevisionNumber
    , parseDocumentFormat
    , tagSetSize
    , tagSetToList
    , toDocumentSummary
    , withDocumentSummary
    )
import           TamaTsuzura.Common.Preferences
    ( SavedSearch(..)
    , UserPreferencesPayload(..)
    , emptyUserPreferencesPayload
    , encodeUserPreferencesCanonicalText
    , maxQuickBarCommandsCount
    , maxSaveHookCommandsCount
    , maxSavedSearchesCount
    , mergeUserPreferencesPayload
    , validateUserPreferencesPayload
    )
import           TamaTsuzura.Common.Quantity (positiveIntValue)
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
    , validateUpsertTemplateRequest
    )
import           TamaTsuzura.Common.Text     (ToText(..))
import           TamaTsuzura.Common.Validation
    ( DocumentValidationError(..)
    , QueryValidationError(..)
    , TemplateValidationError(..)
    , ValidationError(..)
    , maxDocumentBodyBytes
    , maxDocumentIdLength
    , maxDocumentTitleLength
    , maxFolderDepth
    , maxFolderPathLength
    , maxTagLength
    , maxTagsPerDocument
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
import           Test.QuickCheck             (forAll, property)
import           TestHelpers
    ( sampleTime
    , sampleLaterTime
    , genValidTagList
    , genValidFolderSegments
    , isStrictlyAscending
    )

-- | 文書エンティティ・検索・テンプレート・文書間リンクの仕様スイート。
spec :: Spec
spec = do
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

    describe "TagSet direct construction" $
        it "returns emptyTagSet for empty input list" $ do
            let emptyInput :: [Tag]
                emptyInput = []
            mkTagSet emptyInput `shouldBe` Right emptyTagSet
            emptyDocumentBody `shouldBe` DocumentBody ""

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
                    { id           = sid
                    , name         = nm
                    , query        = sqNovel
                    , tagFilter    = TagFilterTags tsTag1 TagModeOr
                    , folderFilter = FolderFilterPath fpCh1 True
                    , format       = Just FormatMarkdown
                    , pinned       = True
                    , sort         = Just SortTitleAsc
                    }
            -- Normalization trims name and keeps validated SearchQuery / TagFilter / FolderFilter
            case validateUserPreferencesPayload (emptyUserPreferencesPayload { savedSearches = [mkSS "ss-1" "  お気に入り  "] }) of
                Left err -> fail ("Expected valid saved search, got: " <> show err)
                Right (norm, _, _) ->
                    case norm.savedSearches of
                        [ss] -> do
                            ss.id `shouldBe` "ss-1"
                            ss.name `shouldBe` "お気に入り"
                            fmap toText ss.query `shouldBe` Just "小説"
                            ss.tagFilter `shouldBe` TagFilterTags tsTag1 TagModeOr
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
                    ss.folderFilter `shouldBe` FolderFilterRoot
                    ss.tagFilter `shouldBe` TagFilterUntagged

            -- 3-way merge: concurrent add + delete preserves both edits
            let ssCommon = mkSS "ss-common" "共通"
                ssDelSrv = mkSS "ss-del-srv" "サーバ削除"
                ssAddSrv = mkSS "ss-add-srv" "サーバ追加"
                ssAddLoc = mkSS "ss-add-loc" "ローカル追加"
                baseP = emptyUserPreferencesPayload { savedSearches = [ssCommon, ssDelSrv] }
                srvP  = emptyUserPreferencesPayload { savedSearches = [ssCommon, ssAddSrv] }
                locP  = emptyUserPreferencesPayload { savedSearches = [ssCommon, ssDelSrv, ssAddLoc] }
                merged = mergeUserPreferencesPayload (Just baseP) srvP locP
            map (.id) merged.savedSearches `shouldBe` ["ss-common", "ss-add-loc", "ss-add-srv"]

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
                tpl = DocumentTemplate
                    { id            = tid
                    , name          = tn
                    , titleTemplate = tt
                    , bodyTemplate  = tb
                    , format        = FormatMarkdown
                    , folder        = Just fp
                    , tags          = ts
                    , createdAt     = nowUtc
                    , updatedAt     = nowUtc
                    }
                req :: UpsertTemplateRequest
                req = UpsertTemplateRequest
                    { name          = tn
                    , titleTemplate = tt
                    , bodyTemplate  = tb
                    , format        = FormatMarkdown
                    , folder        = Just fp
                    , tags          = ts
                    }
                listRes :: TemplateListResponse
                listRes = TemplateListResponse { templates = [tpl] }
            toText tn `shouldBe` "議事録テンプレート"
            tpl.id `shouldBe` tid
            tpl.name `shouldBe` tn
            tpl.titleTemplate `shouldBe` tt
            tpl.bodyTemplate `shouldBe` tb
            tpl.format `shouldBe` FormatMarkdown
            tpl.folder `shouldBe` Just fp
            tpl.tags `shouldBe` ts
            tpl.createdAt `shouldBe` nowUtc
            tpl.updatedAt `shouldBe` nowUtc
            req.name `shouldBe` tn
            validateUpsertTemplateRequest req `shouldBe` Right req
            listRes.templates `shouldBe` [tpl]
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

        it "round-trips BacklinkItem and BacklinksResponse JSON with returned_count, truncated, and snake_case updated_at" $ do
            did <- either (fail . show) pure (mkDocumentId "doc-src-1")
            ttl <- either (fail . show) pure (mkDocumentTitle "参照元文書")
            fp  <- either (fail . show) pure (mkFolderPath "novel/notes")
            let ts :: UTCTime
                ts = UTCTime (fromGregorian 2026 12 14) (secondsToDiffTime 3600)
                item :: BacklinkItem
                item = BacklinkItem did ttl (Just fp) FormatMarkdown ts "本文から[[対象]]を参照"
                resp :: BacklinksResponse
                resp = mkBacklinksResponse [item] False
                respTrunc :: BacklinksResponse
                respTrunc = mkBacklinksResponse [item] True
                encoded :: Text
                encoded = Txt.pack (show (Aeson.encode resp))
            encoded `shouldSatisfy` Txt.isInfixOf "updated_at"
            encoded `shouldSatisfy` Txt.isInfixOf "returned_count"
            encoded `shouldSatisfy` Txt.isInfixOf "truncated"
            Aeson.decode (Aeson.encode resp) `shouldBe` Just resp
            Aeson.decode (Aeson.encode respTrunc) `shouldBe` Just respTrunc
            -- Mismatched returned_count or missing truncated must be rejected
            (Aeson.decode "{\"backlinks\":[],\"returned_count\":1,\"truncated\":false}" :: Maybe BacklinksResponse)
                `shouldBe` Nothing
            (Aeson.decode "{\"backlinks\":[],\"total\":0}" :: Maybe BacklinksResponse)
                `shouldBe` Nothing

        it "QuickCheck: extractDocumentLinksWithSnippets is bounded, deterministic, and empty for PlainText" $
            property $ \ (rawStr :: String) ->
                let txt :: Text
                    txt = Txt.pack rawStr
                    mdLinks :: [(ExtractedDocLink, Text)]
                    mdLinks = extractDocumentLinksWithSnippets FormatMarkdown txt
                in  null (extractDocumentLinksWithSnippets FormatPlainText txt)
                        && length mdLinks <= maxExtractedLinksPerDocument
                        && all (\ (_, snip) -> Txt.length snip <= maxBacklinkSnippetChars) mdLinks

