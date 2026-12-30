{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | リビジョン履歴および公開共有リンクドメイン型・DTO の仕様テスト。
module RevisionShareSpec
    ( spec
    ) where

import qualified Data.Aeson                  as Aeson
import qualified Data.Char                   as Char
import           Data.Text                   (Text)
import qualified Data.Text                   as Txt
import           Data.Time.Calendar          (fromGregorian)
import           Data.Time.Clock             (UTCTime(..), secondsToDiffTime)
import           TamaTsuzura.Common.Api
    ( CreateDocumentRequest(..)
    , UpdateDocumentRequest(..)
    , defaultCreateDocumentRequest
    , mkListCursor
    )
import           TamaTsuzura.Common.Api.Raw
    ( RawPruneRevisionsRequest(..)
    , validateRawPruneRevisionsRequest
    )
import           TamaTsuzura.Common.Diff
    ( ParsedDiff(..)
    , UnifiedDiff(..)
    , countParsedDiffLines
    , countUnifiedDiffLines
    , generateDiff
    , generateUnifiedDiff
    , renderUnifiedDiff
    , reverseParsedDiff
    )
import           TamaTsuzura.Common.Document
    ( DocumentBody(..)
    , DocumentFormat(..)
    , DocumentTitle
    , RevisionNumber
    , emptyDocumentTitle
    , initialRevisionNumber
    , mkDocumentBody
    , mkDocumentId
    , mkDocumentTitle
    , mkRevisionNumber
    , nextRevisionNumber
    , revisionNumberValue
    )
import           TamaTsuzura.Common.Quantity
    ( clampNonNegativeInt
    , clampNonNegativeInt64
    , onePositiveInt
    , zeroNonNegativeInt
    )
import           TamaTsuzura.Common.Revision
    ( ContentHash
    , PruneRevisionsRequest(..)
    , PruneRevisionsResponse(..)
    , PruneRevisionsTarget(..)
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
    , mkPruneKeepLatest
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
import           TamaTsuzura.Common.Text     (ToText(..))
import           TamaTsuzura.Common.Validation
    ( RevisionValidationError(..)
    , ShareValidationError(..)
    , ValidationError(..)
    , contentHashHexLength
    , maxPruneKeepLatest
    , maxRevisionIdLength
    , maxRevisionNoteLength
    , maxSharePasscodeBytes
    , maxShareTokenLength
    , maxSnapshotLabelLength
    , minPruneKeepLatest
    , minRevisionNumber
    , minSharePasscodeLength
    , minShareTokenLength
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
import           Test.QuickCheck
    ( forAll
    , property
    , withMaxSuccess
    )
import           TestHelpers
    ( sampleTime
    , sampleLaterTime
    , genDiffText
    )

-- | リビジョン履歴および公開共有リンクの仕様スイート。
spec :: Spec
spec = do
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
                            { revisions  = [summary]
                            , total      = clampNonNegativeInt 2
                            , nextCursor = Nothing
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
                    Right sampleRevCur <- pure (mkListCursor "eyJ2IjoxLCJrIjoicmV2In0")
                    let listResWithCursor :: RevisionListResponse
                        listResWithCursor = listRes { nextCursor = Just sampleRevCur }
                    Aeson.decode (Aeson.encode listResWithCursor) `shouldBe` Just listResWithCursor
                    (Aeson.decode "{\"revisions\":[],\"total\":0,\"next_cursor\":null}" :: Maybe RevisionListResponse)
                        `shouldBe` Just (RevisionListResponse [] zeroNonNegativeInt Nothing)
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

        it "round-trips M93 PruneRevisionsRequest / PruneRevisionsResponse JSON and validates RawPruneRevisionsRequest" $ do
            docId <- either (fail . show) pure (mkDocumentId "doc-prune-1")
            k5 <- either (fail . show) pure (mkPruneKeepLatest 5)
            r3 <- either (fail . show) pure (mkRevisionNumber 3)
            r10 <- either (fail . show) pure (mkRevisionNumber 10)
            let reqKeep :: PruneRevisionsRequest
                reqKeep = PruneRevisionsRequest
                    { target       = PruneKeepLatest k5
                    , baseRevision = Just r10
                    , dryRun       = True
                    }
                reqBefore :: PruneRevisionsRequest
                reqBefore = PruneRevisionsRequest
                    { target       = PruneBeforeRevision r3
                    , baseRevision = Nothing
                    , dryRun       = False
                    }
                resp :: PruneRevisionsResponse
                resp = PruneRevisionsResponse
                    { documentId                = docId
                    , deletedCount              = clampNonNegativeInt 7
                    , remainingCount            = k5
                    , freedBytes                = clampNonNegativeInt64 4096
                    , deletedNamedSnapshotCount = clampNonNegativeInt 2
                    , oldestRemainingRevision   = r3
                    , currentRevision           = r10
                    , storageBytes              = clampNonNegativeInt64 1024
                    , dryRun                    = False
                    }
            Aeson.decode (Aeson.encode reqKeep) `shouldBe` Just reqKeep
            Aeson.decode (Aeson.encode reqBefore) `shouldBe` Just reqBefore
            Aeson.decode (Aeson.encode resp) `shouldBe` Just resp
            Aeson.decode (Aeson.encode (Aeson.toJSON reqKeep)) `shouldBe` Just reqKeep
            Aeson.decode (Aeson.encode (Aeson.toJSON resp)) `shouldBe` Just resp

            -- Reject conflicting or missing targets in direct FromJSON and Raw validator
            (Aeson.decode "{\"keep_latest\":1,\"before_revision\":2}" :: Maybe PruneRevisionsRequest) `shouldBe` Nothing
            (Aeson.decode "{}" :: Maybe PruneRevisionsRequest) `shouldBe` Nothing
            (Aeson.decode "{\"keep_latest\":0}" :: Maybe PruneRevisionsRequest) `shouldBe` Nothing
            mkPruneKeepLatest (minPruneKeepLatest - 1)
                `shouldBe` Left (RevisionValError (InvalidPruneKeepLatest 0 minPruneKeepLatest maxPruneKeepLatest))
            mkPruneKeepLatest (maxPruneKeepLatest + 1)
                `shouldBe` Left (RevisionValError (InvalidPruneKeepLatest (maxPruneKeepLatest + 1) minPruneKeepLatest maxPruneKeepLatest))
            validationErrorField (RevisionValError PruneRevisionsMissingTarget) `shouldBe` "keep_latest"
            validationErrorField (RevisionValError PruneRevisionsConflictingTarget) `shouldBe` "keep_latest"

            validateRawPruneRevisionsRequest (RawPruneRevisionsRequest (Just 5) Nothing (Just 10) True)
                `shouldBe` Right reqKeep
            validateRawPruneRevisionsRequest (RawPruneRevisionsRequest Nothing (Just 3) Nothing False)
                `shouldBe` Right reqBefore
            case validateRawPruneRevisionsRequest (RawPruneRevisionsRequest Nothing Nothing Nothing False) of
                Left _  -> pure ()
                Right _ -> expectationFailure "Expected missing target to fail validation"
            case validateRawPruneRevisionsRequest (RawPruneRevisionsRequest (Just 1) (Just 2) Nothing False) of
                Left _  -> pure ()
                Right _ -> expectationFailure "Expected conflicting targets to fail validation"
            case validateRawPruneRevisionsRequest (RawPruneRevisionsRequest (Just 0) Nothing Nothing False) of
                Left _  -> pure ()
                Right _ -> expectationFailure "Expected keep_latest=0 to fail validation"

            -- Also verify onePositiveInt works cleanly
            let respMin :: PruneRevisionsResponse
                respMin = resp { remainingCount = onePositiveInt }
            Aeson.decode (Aeson.encode respMin) `shouldBe` Just respMin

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

