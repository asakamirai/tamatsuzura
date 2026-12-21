{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | エクスポート・インポート・JSON/ZIP バックアップ復元・Frontmatter・D&D 複数取り込みテスト。
module BackupTransferSpec
    ( spec
    ) where

import qualified Data.Aeson                      as Aeson
import           Data.ByteString                 (ByteString)
import qualified Data.ByteString                 as BS
import qualified Data.ByteString.Lazy            as LazyBS
import qualified Data.Char                       as Char
import           Data.IORef                      (modifyIORef', newIORef, readIORef, writeIORef)
import qualified Data.Map.Strict                 as Map
import           Data.Maybe                      (fromMaybe, isJust)
import qualified Data.Set                        as Set
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import qualified Data.Text.Encoding              as TxtEnc
import           Miso.Html.Render                (toHtmlWith)
import           TamaTsuzura.Client.Api          (HttpMethod(..), HttpRequest(..), HttpResponse(..), mkHttpResponse)
import           TamaTsuzura.Client.App
    ( BackupRestoreReport(..)
    , BackupZipModalState(..)
    , BulkExportState(..)
    , BulkTrashState(..)
    , MultiImportState(..)
    , ClientAction(..)
    , ClientEnv(..)
    , ClientState(..)
    , FilterState(..)
    , PendingNavigation(..)
    , defaultFilterState
    , statusNoticeMessage
    , draftFromDocument
    , shouldGuardUnload
    , BackupZipAction(..)
    , ImportSessionTag
    , JsHandle(..)
    , ZipReaderTag
    , ZipStreamTag
    , mkJsHandle
    , mkReqSeq
    , DocumentsAction(..)
    , PaletteAction(..)
    )
import           TamaTsuzura.Client.BackupZip
    ( BackupDocumentEntry(..)
    , BackupEntryError(..)
    , BackupEntryIssue(..)
    , BackupParseError(..)
    , BackupRestoreConflictPolicy(..)
    , BackupRestorePlan(..)
    , ParsedBackupBundle(..)
    , ParsedFrontmatter(..)
    , ParsedZipArchive(..)
    , ZipEntrySpec(..)
    , ZipExportScope(..)
    , ZipImportPlan(..)
    , ZipScanEntry(..)
    , ZipScanIssue(..)
    , backupEntryToCreateRequest
    , buildCreateRequestFromZipEntry
    , buildParsedZipArchive
    , buildZipEntryPath
    , buildZipExportFileName
    , clampFolderPathSafe
    , clampTagsSafe
    , clampTitleSafe
    , collectZipDirectoryPaths
    , maxBackupDocumentCount
    , maxBackupFileBytes
    , parseBackupBundleJson
    , parseYamlFrontmatter
    , planBackupRestore
    , planZipImport
    , prepareZipEntry
    , renderDocumentWithFrontmatter
    , renderYamlDoubleQuoted
    , sanitizeZipSegment
    , splitYamlFrontmatter
    )
import           TamaTsuzura.Client.FileTransfer
    ( BackupOrZipPickResult(..)
    , ExportSpec(..)
    , FileDropEvent(..)
    , FileImportError(..)
    , FilePickResult(..)
    , FileTransferClient(..)
    , ImportedFile(..)
    , ZipEntryReadResult(..)
    , buildBulkExportSpec
    , buildExportFileName
    , buildExportSpec
    , decodeBackupOrZipPickResultJson
    , decodeExportResultJson
    , decodeFileDropEventJson
    , decodeFilePickResultJson
    , decodeZipEntryReadResultJson
    , deriveTitleFromFileName
    , exportMimeType
    , filePickToBackupOrZipPick
    , inferDocumentFormatFromFileName
    , prepareImportedDocumentRequest
    , prepareImportedDocumentRequestWithFrontmatter
    , sanitizeExportBaseName
    , stripUtf8Bom
    )
import           TamaTsuzura.Client.FolderTree   (FolderSelection(..))
import           TamaTsuzura.Client.I18n
    ( BackupZipUiMessages(..)
    , EditorToolsUiMessages(..)
    , UiMessages(..)
    , formatBackupEntryIssue
    , formatBackupParseError
    , formatFileImportError
    , jaMessages
    )
import           TamaTsuzura.Client.OfflineSync
    ( BaseMetadataSnapshot(..)
    , CachedDocument(..)
    , CachedDocumentSummary(..)
    , NetworkStatus(..)
    , OfflineStore(..)
    , PendingSyncSave(..)
    , TabSyncEvent(..)
    , mkLocalDocumentId
    , noopOfflineStore
    )
import           TamaTsuzura.Client.QuickPalette (AppCommandId(..))
import           TamaTsuzura.Client.View         (viewClient)
import           TamaTsuzura.Common.Api
    ( ApiErrorCode(..)
    , mkApiError
    , BatchFetchDocumentsRequest(..)
    , BatchFetchDocumentsResponse(..)
    , CreateDocumentRequest(..)
    , DocumentListResponse(..)
    , UpdateDocumentRequest(..)
    , emptyFolderListResponse
    , emptyTagListResponse
    , mkDocumentListResponse
    , mkListCursor
    )
import           TamaTsuzura.Common.Auth         (AuthSessionResponse(..), UserId, UserProfile(..))
import           TamaTsuzura.Common.Diff         (emptyUnifiedDiff)
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentBody(..)
    , DocumentFormat(..)
    , DocumentId
    , DocumentLifecycle(..)
    , DocumentSummary(..)
    , DocumentTitle
    , FolderPath
    , emptyDocumentBody
    , emptyDocumentTitle
    , emptyTagSet
    , initialRevisionNumber
    , mkDocumentId
    , mkDocumentTitle
    , mkFolderPath
    , mkTag
    , mkTagSetFromTexts
    , nextRevisionNumber
    , tagSetToList
    , toDocumentSummary
    , withDocumentSummary
    )
import           TamaTsuzura.Common.Quantity     (clampNonNegativeInt, zeroNonNegativeInt)
import           TamaTsuzura.Common.Revision
    ( RevisionDetail(..)
    , RevisionListResponse(..)
    , RevisionSummary(..)
    , mkContentHash
    , mkRevisionId
    )
import           TamaTsuzura.Common.Text         (ToText(..))
import           TamaTsuzura.Common.Validation   (DocumentValidationError(..), ValidationError(..), maxDocumentBodyBytes)
import           Test.Hspec
    ( Spec
    , describe
    , expectationFailure
    , it
    , shouldBe
    , shouldReturn
    , shouldSatisfy
    )
import           Test.QuickCheck
    ( elements
    , forAll
    , listOf
    , property
    , resize
    )
import           TestHelpers
    ( encodeStrict
    , ActiveEditor(..)
    , ActiveModal(..)
    , DeviceState(..)
    , WsCacheState(..)
    , WsListState(..)
    , WsSyncState(..)
    , WsTransferState(..)
    , WsUiState(..)
    , WorkspaceState(..)
    , expectWorkspace
    , isBackupModalOpen
    , lruCacheSingleton
    , lruSize
    , mapActiveEditor
    , mkOfflineStateFor
    , pendingNavigationMaybe
    , withDev
    , withEditorDoc
    , withEditorDocAndDraft
    , withWs
    , sampleUtcTime
    , sampleLaterUtcTime
    , mkSampleDocument
    , expectRight
    , withDocBody
    , expectPureTagSet
    , withDraftBody
    , mkFullMockClientEnv
    , runUpdateStep
    , runActionQueue
    , mkSampleUserId
    , mkSampleAuthSession
    , mkAuthenticatedState
    )

-- | エクスポート・インポート・JSON/ZIP バックアップ復元・Frontmatter・D&D 複数取り込みテスト。
spec :: Spec
spec = do
    describe "TamaTsuzura.Client.FileTransfer pure export/import logic" $ do
        it "sanitizes export file names, avoids duplicate extensions, and sets UTF-8 MIME types" $ do
            sanitizeExportBaseName "  議事録 2026/11:20?  " `shouldBe` "議事録 2026_11_20"
            sanitizeExportBaseName "   ...   " `shouldBe` "untitled"
            sanitizeExportBaseName "a\nb\tc" `shouldBe` "a_b_c"
            buildExportFileName "議事録" FormatMarkdown `shouldBe` "議事録.md"
            buildExportFileName "README.md" FormatMarkdown `shouldBe` "README.md"
            buildExportFileName "notes.MARKDOWN" FormatMarkdown `shouldBe` "notes.MARKDOWN"
            buildExportFileName "メモ" FormatPlainText `shouldBe` "メモ.txt"
            buildExportFileName "memo.txt" FormatPlainText `shouldBe` "memo.txt"
            exportMimeType FormatMarkdown `shouldBe` "text/markdown;charset=utf-8"
            exportMimeType FormatPlainText `shouldBe` "text/plain;charset=utf-8"
            let exportSpec :: ExportSpec
                exportSpec = buildExportSpec "" (DocumentBody "hello") FormatMarkdown
            exportSpec `shouldBe` ExportSpec "untitled.md" "text/markdown;charset=utf-8" "hello"

        it "never emits forbidden OS filename characters or control chars from sanitizeExportBaseName (QuickCheck)" $
            property $ \ (rawStr :: String) ->
                let sanitized :: Text
                    sanitized = sanitizeExportBaseName (Txt.pack rawStr)
                in  not (Txt.null sanitized)
                        && not (Txt.any (`elem` ['/', '\\', ':', '*', '?', '"', '<', '>', '|']) sanitized)
                        && not (Txt.any (\ ch -> ch < ' ' || ch == '\DEL') sanitized)

        it "infers format, derives title, strips UTF-8 BOM, and validates imported documents" $ do
            inferDocumentFormatFromFileName "README.md" `shouldBe` FormatMarkdown
            inferDocumentFormatFromFileName "notes.MARKDOWN" `shouldBe` FormatMarkdown
            inferDocumentFormatFromFileName "memo.txt" `shouldBe` FormatPlainText
            inferDocumentFormatFromFileName "plain-no-ext" `shouldBe` FormatPlainText

            deriveTitleFromFileName "dir/sub/設計メモ.md" `shouldBe` "設計メモ"
            deriveTitleFromFileName "C:\\notes\\todo.TXT" `shouldBe` "todo"
            deriveTitleFromFileName "  trailing.md  " `shouldBe` "trailing"
            deriveTitleFromFileName "bad\ntitle.md" `shouldBe` "bad title"
            Txt.length (deriveTitleFromFileName (Txt.replicate 300 "あ" <> ".md")) `shouldBe` 255
            stripUtf8Bom "\xFEFF# 見出し" `shouldBe` "# 見出し"
            stripUtf8Bom "# 見出し" `shouldBe` "# 見出し"

            folderVal <- expectRight (mkFolderPath "work/imports")
            tagVal <- expectRight (mkTag "取込")
            let imported :: ImportedFile
                imported = ImportedFile
                    { fileName = "週次メモ.md"
                    , content  = "\xFEFF# 週次\n本文"
                    }
            req <- expectRight (prepareImportedDocumentRequest imported (Just folderVal) (expectPureTagSet tagVal))
            toText req.title `shouldBe` "週次メモ"
            req.format `shouldBe` FormatMarkdown
            req.body `shouldBe` DocumentBody "# 週次\n本文"
            req.folder `shouldBe` Just folderVal

            let hugeImported :: ImportedFile
                hugeImported = ImportedFile
                    { fileName = "huge.txt"
                    , content  = Txt.replicate (maxDocumentBodyBytes + 1) "x"
                    }
            case prepareImportedDocumentRequest hugeImported Nothing emptyTagSet of
                Left (ImportValidationFailed (DocumentValError BodyTooLarge{})) -> pure ()
                other -> expectationFailure ("Expected BodyTooLarge, got: " <> show other)

        it "decodes export and file-pick JSFFI JSON results and formats Japanese import errors" $ do
            decodeExportResultJson "{\"ok\":true}" `shouldBe` Right ()
            decodeExportResultJson "{\"ok\":false,\"error\":\"blocked\"}" `shouldBe` Left "blocked"
            decodeFilePickResultJson "{\"status\":\"cancelled\"}" `shouldBe` FilePickCancelled
            decodeFilePickResultJson "{\"status\":\"selected\",\"fileName\":\"a.md\",\"content\":\"hi\"}"
                `shouldBe` FilePickSelected (ImportedFile "a.md" "hi")
            decodeFilePickResultJson "{\"status\":\"error\",\"code\":\"too_large\",\"actualBytes\":6000000,\"maxBytes\":5242880}"
                `shouldBe` FilePickError (ImportFileTooLarge 6000000 5242880)
            decodeFilePickResultJson "{\"status\":\"error\",\"code\":\"invalid_utf8\",\"message\":\"bad\"}"
                `shouldBe` FilePickError (ImportInvalidUtf8 "bad")
            formatFileImportError jaMessages (ImportInvalidUtf8 "bad") `shouldBe` jaMessages.errImportInvalidUtf8
            formatFileImportError jaMessages (ImportFileTooLarge 10 5) `shouldBe` jaMessages.errPayloadTooLarge


    describe "M52 Phase 1: Backup Restore Parser, ZIP Path Sanitizer & YAML Frontmatter" $ do
        it "roundtrips buildBulkExportSpec through parseBackupBundleJson preserving folder, tags, format, body, and is_pinned" $ do
            fpNovel <- expectRight (mkFolderPath "小説/第一章")
            tagsA <- expectRight (mkTagSetFromTexts ["長編", "下書き"])
            titleA <- expectRight (mkDocumentTitle "プロローグ")
            titleB <- expectRight (mkDocumentTitle "設定メモ")
            docBaseA <- mkSampleDocument "doc-m52-a" "プロローグ"
            docBaseB <- mkSampleDocument "doc-m52-b" "設定メモ"
            let docA :: Document
                docA = withDocumentSummary
                    (\ sm -> sm
                        { title     = titleA
                        , format    = FormatMarkdown
                        , folder    = Just fpNovel
                        , tags      = tagsA
                        , lifecycle = DocActive True
                        })
                    (withDocBody (DocumentBody "# 第一章\n|漢字《かんじ》と《《傍点》》。\n") docBaseA)
                docB :: Document
                docB = withDocumentSummary
                    (\ sm -> sm
                        { title     = titleB
                        , format    = FormatPlainText
                        , folder    = Nothing
                        , tags      = emptyTagSet
                        , lifecycle = DocActive False
                        })
                    (withDocBody (DocumentBody "プレーン本文\n2行目") docBaseB)
                exported :: ExportSpec
                exported = buildBulkExportSpec sampleUtcTime [docA, docB]
            bundle <- expectRight (parseBackupBundleJson ("\xFEFF" <> exported.content))
            bundle.version `shouldBe` 1
            bundle.exportedAt `shouldBe` Just sampleUtcTime
            bundle.totalCount `shouldBe` 2
            bundle.entryIssues `shouldBe` []
            length bundle.validEntries `shouldBe` 2
            let reqs :: [CreateDocumentRequest]
                reqs = map backupEntryToCreateRequest bundle.validEntries
            reqs `shouldBe`
                [ CreateDocumentRequest
                    { title    = docA.title
                    , body     = docA.body
                    , format   = FormatMarkdown
                    , folder   = Just fpNovel
                    , tags     = tagsA
                    , isPinned = True
                    , revisionNote = Nothing
                    , snapshotLabel = Nothing
                    }
                , CreateDocumentRequest
                    { title    = docB.title
                    , body     = docB.body
                    , format   = FormatPlainText
                    , folder   = Nothing
                    , tags     = emptyTagSet
                    , isPinned = False
                    , revisionNote = Nothing
                    , snapshotLabel = Nothing
                    }
                ]

        it "accepts pre-M51 backup JSON omitting is_pinned and collects per-entry validation issues without discarding valid entries" $ do
            let tooManyTagsJson :: Text
                tooManyTagsJson = "[" <> Txt.intercalate "," (map (\ i -> "\"t" <> Txt.pack (show i) <> "\"") [1 :: Int .. 51]) <> "]"
                rawJson :: Text
                rawJson = Txt.concat
                    [ "{\"version\":1,\"documents\":["
                    , "{\"id\":\"legacy-1\",\"title\":\"旧バックアップ\",\"body\":\"本文\",\"format\":\"markdown\",\"folder\":\"work\",\"tags\":[\"memo\"]},"
                    , "\"not-an-object\","
                    , "{\"title\":\"制御\\n文字\",\"body\":\"x\",\"format\":\"markdown\"},"
                    , "{\"title\":\"未知形式\",\"body\":\"x\",\"format\":\"rst\"},"
                    , "{\"title\":\"不正フォルダ\",\"body\":\"x\",\"format\":\"markdown\",\"folder\":\"../escape\"},"
                    , "{\"title\":\"ピン型不正\",\"body\":\"x\",\"format\":\"markdown\",\"is_pinned\":\"yes\"},"
                    , "{\"body\":\"no-title\",\"format\":\"markdown\"},"
                    , "{\"title\":\"本文欠落\",\"format\":\"markdown\"},"
                    , "{\"title\":\"形式欠落\",\"body\":\"x\"},"
                    , "{\"title\":\"空フォルダ\",\"body\":\"x\",\"format\":\"markdown\",\"folder\":\"\"},"
                    , "{\"title\":\"タグ超過\",\"body\":\"x\",\"format\":\"markdown\",\"tags\":" <> tooManyTagsJson <> "},"
                    , "{\"title\":\"タグ型不正\",\"body\":\"x\",\"format\":\"markdown\",\"tags\":[123]},"
                    , "{\"title\":\"タグ配列外\",\"body\":\"x\",\"format\":\"markdown\",\"tags\":\"not-array\"},"
                    , "{\"title\":\"NULL許容\",\"body\":\"ok\",\"format\":\"plain_text\",\"folder\":null,\"tags\":null,\"is_pinned\":null}"
                    , "]}"
                    ]
            bundle <- expectRight (parseBackupBundleJson rawJson)
            bundle.totalCount `shouldBe` 14
            length bundle.validEntries `shouldBe` 2
            map (.isPinned) bundle.validEntries `shouldBe` [False, False]
            map (.entryIndex) bundle.entryIssues `shouldBe` [2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13]
            case bundle.entryIssues of
                [i2, i3, i4, i5, i6, i7, i8, i9, i10, i11, i12, i13] -> do
                    i2.reason `shouldBe` BackupEntryNotObject
                    i3.reason `shouldBe` BackupEntryValidationFailed (DocumentValError TitleContainsControlChar)
                    i4.reason `shouldBe` BackupEntryValidationFailed (DocumentValError (InvalidDocumentFormat "rst"))
                    i5.reason `shouldBe` BackupEntryValidationFailed (DocumentValError (InvalidFolderPathSegment "../escape"))
                    i6.reason `shouldBe` BackupEntryInvalidField "is_pinned" "expected boolean"
                    i7.reason `shouldBe` BackupEntryMissingField "title"
                    i8.reason `shouldBe` BackupEntryMissingField "body"
                    i9.reason `shouldBe` BackupEntryMissingField "format"
                    i10.reason `shouldBe` BackupEntryValidationFailed (DocumentValError EmptyFolderPath)
                    i11.reason `shouldBe` BackupEntryValidationFailed (DocumentValError (TooManyTags 51 50))
                    i12.reason `shouldBe` BackupEntryInvalidField "tags" "every tag must be a string"
                    i13.reason `shouldBe` BackupEntryInvalidField "tags" "expected array of strings"
                other -> expectationFailure ("Unexpected entry issues: " <> show other)

        it "clamps oversized actualBytes in decodeFilePickResultJson safely without Int overflow" $ do
            let hugeFileJson :: Text
                hugeFileJson = "{\"status\":\"error\",\"code\":\"too_large\",\"actualBytes\":99999999999999999999999,\"maxBytes\":52428800}"
            decodeFilePickResultJson hugeFileJson
                `shouldBe` FilePickError (ImportFileTooLarge (maxBound :: Int) 52428800)

        it "rejects malformed backup JSON, missing/unsupported versions, empty arrays, oversized body, and count limits" $ do
            case parseBackupBundleJson "{invalid" of
                Left (BackupMalformedJson _) -> pure ()
                other                        -> expectationFailure ("Expected BackupMalformedJson, got: " <> show other)
            parseBackupBundleJson "{\"documents\":[]}" `shouldBe` Left BackupMissingVersion
            parseBackupBundleJson "{\"version\":99,\"documents\":[]}" `shouldBe` Left (BackupUnsupportedVersion 99)
            parseBackupBundleJson "{\"version\":1}" `shouldBe` Left BackupMissingDocuments
            parseBackupBundleJson "{\"version\":1,\"documents\":[]}" `shouldBe` Left BackupEmptyDocuments
            maxBackupFileBytes `shouldBe` (50 * 1024 * 1024)

            let manyDocsJson :: Text
                manyDocsJson =
                    "{\"version\":1,\"documents\":["
                        <> Txt.intercalate "," (replicate (maxBackupDocumentCount + 1) "{}")
                        <> "]}"
            parseBackupBundleJson manyDocsJson `shouldBe`
                Left (BackupTooManyDocuments (maxBackupDocumentCount + 1) maxBackupDocumentCount)

            -- Oversized single body (> 5 MiB) is caught per-entry without crashing
            let hugeBody :: Text
                hugeBody = Txt.replicate (maxDocumentBodyBytes + 1) "a"
                hugeEntryJson :: Text
                hugeEntryJson = "{\"version\":1,\"documents\":[{\"title\":\"huge\",\"body\":\"" <> hugeBody <> "\",\"format\":\"plain_text\"}]}"
            hugeBundle <- expectRight (parseBackupBundleJson hugeEntryJson)
            hugeBundle.validEntries `shouldBe` []
            case hugeBundle.entryIssues of
                [issue] -> issue.reason `shouldBe` BackupEntryValidationFailed (DocumentValError (BodyTooLarge (maxDocumentBodyBytes + 1) maxDocumentBodyBytes))
                other   -> expectationFailure ("Expected single BodyTooLarge issue, got: " <> show other)

        it "plans backup restore with CreateAll vs SkipDuplicate ignoring trashed existing documents" $ do
            fpWork <- expectRight (mkFolderPath "work")
            docA <- mkSampleDocument "doc-ex-a" "既存文書"
            docTrashed <- mkSampleDocument "doc-ex-tr" "ゴミ箱文書"
            let baseActive :: DocumentSummary
                baseActive = toDocumentSummary docA
                sumActive :: DocumentSummary
                sumActive = baseActive { folder = Just fpWork, lifecycle = baseActive.lifecycle }
                baseTrashed :: DocumentSummary
                baseTrashed = toDocumentSummary docTrashed
                sumTrashed :: DocumentSummary
                sumTrashed = baseTrashed { lifecycle = DocTrashed sampleLaterUtcTime }
                rawJson :: Text
                rawJson = Txt.concat
                    [ "{\"version\":1,\"documents\":["
                    , "{\"title\":\"既存文書\",\"body\":\"新本文\",\"format\":\"markdown\",\"folder\":\"work\"},"
                    , "{\"title\":\"既存文書\",\"body\":\"別形式\",\"format\":\"plain_text\",\"folder\":\"work\"},"
                    , "{\"title\":\"ゴミ箱文書\",\"body\":\"復活\",\"format\":\"markdown\",\"folder\":null},"
                    , "{\"title\":\"\",\"body\":\"無題メモ1\",\"format\":\"markdown\",\"folder\":null},"
                    , "{\"title\":\"\",\"body\":\"無題メモ2\",\"format\":\"markdown\",\"folder\":null}"
                    , "]}"
                    ]
            bundle <- expectRight (parseBackupBundleJson rawJson)
            let planAll :: BackupRestorePlan
                planAll = planBackupRestore BackupConflictCreateAll [sumActive, sumTrashed] bundle
            length planAll.entriesToImport `shouldBe` 5
            planAll.skippedCount `shouldBe` 0

            let planSkip :: BackupRestorePlan
                planSkip = planBackupRestore BackupConflictSkipDuplicate [sumActive, sumTrashed] bundle
            planSkip.skippedCount `shouldBe` 1
            map (\ e -> (toText e.title, e.format, toText e.body)) planSkip.entriesToImport
                `shouldBe`
                    [ ("既存文書", FormatPlainText, "別形式")
                    , ("ゴミ箱文書", FormatMarkdown, "復活")
                    , ("", FormatMarkdown, "無題メモ1")
                    , ("", FormatMarkdown, "無題メモ2")
                    ]

        it "sanitizes ZIP paths, deduplicates case-insensitively, avoids folder/file collisions, and renders valid YAML Frontmatter" $ do
            buildZipExportFileName sampleUtcTime `shouldBe` "tamatsuzura-archive-2026-11-20.zip"
            sanitizeZipSegment "../escape:name?*" `shouldBe` "escape_name"
            sanitizeZipSegment "CON" `shouldBe` "_CON"
            sanitizeZipSegment "nul.md" `shouldBe` "_nul.md"
            sanitizeZipSegment "   ...   " `shouldBe` "untitled"

            fpDirCollide <- expectRight (mkFolderPath "notes.md")
            fpSub <- expectRight (mkFolderPath "小説/第一章")
            tNotes <- expectRight (mkDocumentTitle "notes")
            tChapter <- expectRight (mkDocumentTitle "Chapter.md")
            tChapterUpper <- expectRight (mkDocumentTitle "CHAPTER")
            let seeded :: Set.Set Text
                seeded = collectZipDirectoryPaths [Just fpDirCollide, Just fpSub, Nothing]
                (p1, s1) = buildZipEntryPath seeded Nothing tNotes FormatMarkdown
                (p2, s2) = buildZipEntryPath s1 (Just fpSub) tChapter FormatMarkdown
                (p3, _s3) = buildZipEntryPath s2 (Just fpSub) tChapterUpper FormatMarkdown
            p1 `shouldBe` "notes-2.md"
            p2 `shouldBe` "小説/第一章/Chapter.md"
            p3 `shouldBe` "小説/第一章/CHAPTER-2.md"

            docBase <- mkSampleDocument "doc-fm" "タイトル: \"引用\" と #ハッシュ"
            tagsFm <- expectRight (mkTagSetFromTexts ["true", "日本語:タグ"])
            let docFm :: Document
                docFm = withDocumentSummary
                    (\ sm -> sm
                        { folder    = Just fpSub
                        , tags      = tagsFm
                        , lifecycle = DocActive True
                        })
                    (withDocBody (DocumentBody "本文1行目\n本文2行目") docBase)
                (entrySpec, _) = prepareZipEntry seeded docFm
            entrySpec.modifiedAt `shouldBe` docFm.updatedAt
            entrySpec.content `shouldBe` Txt.intercalate "\n"
                [ "---"
                , "title: \"タイトル: \\\"引用\\\" と #ハッシュ\""
                , "format: \"markdown\""
                , "folder: \"小説/第一章\""
                , "tags:"
                , "  - \"true\""
                , "  - \"日本語:タグ\""
                , "is_pinned: true"
                , "created_at: \"2026-11-20T09:30:00Z\""
                , "updated_at: \"2026-11-20T09:30:00Z\""
                , "---"
                , ""
                , "本文1行目"
                , "本文2行目"
                ]

            let emptyDoc :: Document
                emptyDoc = withDocumentSummary
                    (\ sm -> sm
                        { folder    = Nothing
                        , tags      = emptyTagSet
                        , lifecycle = DocActive False
                        })
                    (withDocBody emptyDocumentBody docBase)
            Txt.isSuffixOf "---\n" (renderDocumentWithFrontmatter emptyDoc) `shouldBe` True
            Txt.isInfixOf "folder: null\ntags: []\nis_pinned: false\n" (renderDocumentWithFrontmatter emptyDoc) `shouldBe` True

        it "satisfies QuickCheck safety invariant for sanitizeZipSegment" $
            property $ \ (rawStr :: String) ->
                let seg :: Text
                    seg = sanitizeZipSegment (Txt.pack rawStr)
                    forbiddenChars :: String
                    forbiddenChars = "/\\:*?\"<>|"
                    firstOk :: Bool
                    firstOk = case Txt.uncons seg of
                        Just (ch, _) -> not (Char.isSpace ch) && ch /= '.'
                        Nothing      -> False
                    lastOk :: Bool
                    lastOk = case Txt.unsnoc seg of
                        Just (_, ch) -> not (Char.isSpace ch) && ch /= '.'
                        Nothing      -> False
                in  firstOk
                        && lastOk
                        && seg /= "."
                        && seg /= ".."
                        && not (Txt.any Char.isControl seg)
                        && not (Txt.any (`elem` forbiddenChars) seg)
                        && BS.length (TxtEnc.encodeUtf8 seg) <= 245

        it "satisfies QuickCheck safety invariant for renderYamlDoubleQuoted" $
            property $ \ (rawStr :: String) ->
                let q :: Text
                    q = renderYamlDoubleQuoted (Txt.pack rawStr)
                in  Txt.isPrefixOf "\"" q
                        && Txt.isSuffixOf "\"" q
                        && not (Txt.any Char.isControl q)
                        && not (Txt.any (\ ch -> ch == '\x2028' || ch == '\x2029' || ch == '\xFFFE' || ch == '\xFFFF') q)

        it "satisfies QuickCheck case-insensitive path uniqueness and folder-vs-file disjointness for buildZipEntryPath" $
            property $ \ (rawItems :: [(Maybe String, String, Bool)]) ->
                let items :: [(Maybe FolderPath, DocumentTitle, DocumentFormat)]
                    items =
                        [ (mFp, t, if isMd then FormatMarkdown else FormatPlainText)
                        | (mRawFolder, rawTitle, isMd) <- take 25 rawItems
                        , let mFp = mRawFolder >>= (either (const Nothing) Just . mkFolderPath . Txt.pack)
                        , Right t <- [mkDocumentTitle (Txt.filter (not . Char.isControl) (Txt.take 30 (Txt.pack rawTitle)))]
                        ]
                    dirSeed :: Set.Set Text
                    dirSeed = collectZipDirectoryPaths (map (\ (f, _, _) -> f) items)
                    stepAcc :: ([Text], Set.Set Text) -> (Maybe FolderPath, DocumentTitle, DocumentFormat) -> ([Text], Set.Set Text)
                    stepAcc (accPaths, used) (mFp, t, fmt) =
                        let (p, nextUsed) = buildZipEntryPath used mFp t fmt
                        in  (p : accPaths, nextUsed)
                    (revPaths, _) = foldl' stepAcc ([], dirSeed) items
                    lowerPaths :: [Text]
                    lowerPaths = map Txt.toLower revPaths
                in  Set.size (Set.fromList lowerPaths) == length lowerPaths
                        && all (\ p -> not (Txt.isPrefixOf "/" p) && not (Txt.isInfixOf "\\" p) && not (Set.member (Txt.toLower p) dirSeed)) revPaths


    describe "M52 Phase 2: Backup Restore Modal, Folder-Hierarchy ZIP Export MVU & Offline/Quota Handling" $ do
        it "orchestrates online/offline ZIP export (AllActive & CurrentFilter + cancel), online/offline JSON backup restore (conflict skip, quota stop, cancel), palette command, and modal view HTML" $ do
            authBase <- mkAuthenticatedState
            uid <- mkSampleUserId "user-alice"
            fpWork <- expectRight (mkFolderPath "仕事/企画")
            fpDiary <- expectRight (mkFolderPath "日記")
            tagDraft <- expectRight (mkTagSetFromTexts ["下書き", "長編"])
            docBase1 <- mkSampleDocument "doc-z1" "企画書"
            docBase2 <- mkSampleDocument "doc-z2" "日記メモ"
            localId1 <- expectRight (mkLocalDocumentId sampleUtcTime 55)
            titleLocal <- expectRight (mkDocumentTitle "オフライン草案")
            let doc1 :: Document
                doc1 = withDocumentSummary
                    (\ sm -> sm
                        { format    = FormatMarkdown
                        , folder    = Just fpWork
                        , tags      = tagDraft
                        , lifecycle = DocActive True
                        })
                    (withDocBody (DocumentBody "# 企画書\n本文A") docBase1)
                doc2 :: Document
                doc2 = withDocumentSummary
                    (\ sm -> sm
                        { format    = FormatPlainText
                        , folder    = Just fpDiary
                        , tags      = emptyTagSet
                        , lifecycle = DocActive False
                        })
                    (withDocBody (DocumentBody "日記テキスト") docBase2)
                pendingLocal :: PendingSyncSave
                pendingLocal = PendingSyncSave
                    { docId         = localId1
                    , ownerId       = uid
                    , title         = titleLocal
                    , body          = DocumentBody "ローカル未同期本文"
                    , format        = FormatMarkdown
                    , folder        = Just fpWork
                    , tags          = emptyTagSet
                    , isPinned      = Just False
                    , baseRevision  = initialRevisionNumber
                    , baseUpdatedAt = Just sampleLaterUtcTime
                    , baseMetadata  = Just (BaseMetadataSnapshot (Just fpWork) emptyTagSet (Just False))
                    , isLocalCreate = True
                    , queuedAt      = sampleLaterUtcTime
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }

            -- 1. Online ZIP export (AllActive + CurrentFilter + Cancel)
            zipEntriesRef <- newIORef ([] :: [ZipEntrySpec])
            zipFinishedRef <- newIORef (0 :: Int)
            zipAbortedRef <- newIORef ([] :: [JsHandle ZipStreamTag])
            createCallCountRef <- newIORef (0 :: Int)
            createdReqsRef <- newIORef ([] :: [CreateDocumentRequest])
            quotaModeRef <- newIORef False

            let apiHandler :: HttpRequest -> IO (Either Text HttpResponse)
                apiHandler req = case (req.method, req.url) of
                    (MethodGet, url)
                        | Txt.isInfixOf "/api/documents/doc-z1" url ->
                            pure (Right (mkHttpResponse 200 (encodeStrict doc1)))
                        | Txt.isInfixOf "/api/documents/doc-z2" url ->
                            pure (Right (mkHttpResponse 200 (encodeStrict doc2)))
                        | Txt.isInfixOf "/api/documents" url ->
                            let docsList :: [DocumentSummary]
                                docsList
                                    | Txt.isInfixOf "folder=" url = [toDocumentSummary doc1]
                                    | otherwise                   = [toDocumentSummary doc1, toDocumentSummary doc2]
                            in  pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse docsList (length docsList)))))
                        | Txt.isInfixOf "/api/tags" url ->
                            pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                        | Txt.isInfixOf "/api/folders" url ->
                            pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                        | otherwise ->
                            pure (Left ("unexpected GET: " <> url))
                    (MethodPost, url)
                        | Txt.isSuffixOf "/api/documents/batch-fetch" url ->
                            case req.body >>= Aeson.decodeStrict' of
                                Just (bfReq :: BatchFetchDocumentsRequest) ->
                                    let allDocs :: [Document]
                                        allDocs = [doc1, doc2]
                                        matched :: [Document]
                                        matched = [ d | reqId <- bfReq.documentIds, d <- allDocs, d.id == reqId ]
                                    in  pure (Right (mkHttpResponse 200 (encodeStrict (BatchFetchDocumentsResponse matched [] []))))
                                Nothing -> pure (Left "malformed batch-fetch body")
                        | Txt.isInfixOf "/api/documents" url -> do
                            cnt <- readIORef createCallCountRef
                            writeIORef createCallCountRef (cnt + 1)
                            quotaOn <- readIORef quotaModeRef
                            if quotaOn && cnt >= 1
                                then pure (Right (mkHttpResponse 403 (encodeStrict (mkApiError ErrForbidden "User document quota reached" Nothing))))
                                else case req.body >>= Aeson.decodeStrict' of
                                    Nothing -> pure (Left "malformed create request body")
                                    Just (cReq :: CreateDocumentRequest) -> do
                                        modifyIORef' createdReqsRef (<> [cReq])
                                        newId <- expectRight (mkDocumentId ("restored-" <> Txt.pack (show (cnt + 1))))
                                        let createdDoc :: Document
                                            createdDoc = Document
                                                { summary = DocumentSummary
                                                    { id        = newId
                                                    , title     = cReq.title
                                                    , format    = cReq.format
                                                    , folder    = cReq.folder
                                                    , tags      = cReq.tags
                                                    , lifecycle = DocActive cReq.isPinned
                                                    , revision  = initialRevisionNumber
                                                    , createdAt = sampleLaterUtcTime
                                                    , updatedAt = sampleLaterUtcTime
                                                    }
                                                , body = cReq.body
                                                }
                                        pure (Right (mkHttpResponse 201 (encodeStrict createdDoc)))
                        | otherwise ->
                            pure (Left ("unexpected POST: " <> url))
                    _ -> pure (Left ("unexpected method: " <> req.url))

            (baseEnv, _reqRef, _cmdRef, _draftsRef, _delRef, _expRef) <-
                mkFullMockClientEnv apiHandler (pure (Right [])) (pure FilePickCancelled)

            let backupJsonText :: Text
                backupJsonText = (buildBulkExportSpec sampleUtcTime [doc1, doc2]).content

                backupPickRefIO :: FilePickResult -> FileTransferClient
                backupPickRefIO pickRes = baseEnv.fileTransfer
                    { pickBackupOrZipFile  = pure (filePickToBackupOrZipPick pickRes)
                    , beginZipExport       = \ _ -> pure (Right (mkJsHandle 77))
                    , appendZipExportEntry = \ _ zipEntry -> do
                        modifyIORef' zipEntriesRef (<> [zipEntry])
                        pure (Right ())
                    , finishZipExport      = \ _ -> do
                        modifyIORef' zipFinishedRef (+ 1)
                        pure (Right ())
                    , abortZipExport       = \ h -> modifyIORef' zipAbortedRef (<> [h])
                    }

                env :: ClientEnv
                env = baseEnv { fileTransfer = backupPickRefIO (FilePickSelected (ImportedFile "backup.json" backupJsonText)) }

            -- Open via Command Palette (AppCmdOpenBackupZipModal)
            (stModalOpen, _) <- runActionQueue env [PaletteAct (ExecutePaletteAppCommand AppCmdOpenBackupZipModal)]
                (withWs (\ ws -> ws { sync = ws.sync { pendingSaves = Map.singleton localId1 pendingLocal } }) authBase)
            isBackupModalOpen stModalOpen `shouldBe` True

            -- Online ZIP export: AllActive includes server doc1, doc2 + local pendingSave
            (stZipDone, _) <- runActionQueue env [BackupZipAct RequestZipExport] stModalOpen
            wsZipDone <- expectWorkspace stZipDone
            wsZipDone.transfer.backupZip.isZipExporting `shouldBe` False
            zipEntries1 <- readIORef zipEntriesRef
            map (.entryPath) zipEntries1 `shouldBe` ["仕事/企画/企画書.md", "日記/日記メモ.txt", "仕事/企画/オフライン草案.md"]
            zipFin1 <- readIORef zipFinishedRef
            zipFin1 `shouldBe` 1
            statusNoticeMessage stZipDone `shouldBe` Just (jaMessages.backupZipUi.noticeZipExportDonePrefix <> "3" <> jaMessages.backupZipUi.noticeZipExportDoneSuffix)

            -- Online ZIP export: CurrentFilter exports only folder-matched docs
            writeIORef zipEntriesRef []
            let stFiltered :: ClientState
                stFiltered = withWs
                    (\ ws -> ws { list = ws.list { filterState = defaultFilterState { folderSelection = FolderSelectPath fpWork } } })
                    stZipDone
            (stZipFiltered, _) <- runActionQueue env [BackupZipAct (SetZipExportScope ZipScopeCurrentFilter), BackupZipAct RequestZipExport] stFiltered
            wsZipFiltered <- expectWorkspace stZipFiltered
            wsZipFiltered.transfer.backupZip.isZipExporting `shouldBe` False
            zipEntries2 <- readIORef zipEntriesRef
            map (.entryPath) zipEntries2 `shouldBe` ["仕事/企画/企画書.md", "仕事/企画/オフライン草案.md"]

            -- CancelZipExport aborts active handle and ignores stale callbacks
            let stZipBusy :: ClientState
                stZipBusy = withWs
                    (\ ws -> ws
                        { transfer = ws.transfer
                            { backupZip = ws.transfer.backupZip
                            { isZipExporting    = True
                            , zipExportSeq      = mkReqSeq 5
                            , zipExportProgress = Just (1, 3)
                            , zipExportHandle   = Just (mkJsHandle 99)
                            }
                            }
                        })
                    stModalOpen
            -- CloseBackupZipModal is ignored while exporting
            (stStillOpen, _) <- runUpdateStep env (BackupZipAct CloseBackupZipModal) stZipBusy
            isBackupModalOpen stStillOpen `shouldBe` True
            (stZipCancelled, _) <- runActionQueue env [BackupZipAct CancelZipExport] stZipBusy
            wsZipCancelled <- expectWorkspace stZipCancelled
            wsZipCancelled.transfer.backupZip.isZipExporting `shouldBe` False
            abortedHandles <- readIORef zipAbortedRef
            abortedHandles `shouldBe` [mkJsHandle 99]
            statusNoticeMessage stZipCancelled `shouldBe` Just jaMessages.backupZipUi.noticeZipExportCancelled

            -- 2. Online JSON Backup Restore: invalid JSON rejected cleanly without API calls
            let envBadJson :: ClientEnv
                envBadJson = baseEnv { fileTransfer = backupPickRefIO (FilePickSelected (ImportedFile "broken.json" "{not-json")) }
            (stBadJson, _) <- runActionQueue envBadJson [BackupZipAct RequestPickBackupJsonFile] stModalOpen
            wsBadJson <- expectWorkspace stBadJson
            wsBadJson.transfer.backupZip.parsedBundle `shouldBe` Nothing
            wsBadJson.transfer.backupZip.parseError `shouldBe` Just jaMessages.backupZipUi.errBackupMalformedJson

            -- 3. Online JSON Backup Restore: valid file + SkipDuplicate skips existing doc1 & doc2 -> 0 to create; CreateAll imports both preserving is_pinned
            (stPicked, _) <- runActionQueue env [BackupZipAct RequestPickBackupJsonFile] stModalOpen
            wsPicked <- expectWorkspace stPicked
            wsPicked.transfer.backupZip.isLoadingExisting `shouldBe` False
            fmap (.totalCount) wsPicked.transfer.backupZip.parsedBundle `shouldBe` Just 2
            (stPolicySkip, _) <- runUpdateStep env (BackupZipAct (SetBackupRestoreConflictPolicy BackupConflictSkipDuplicate)) stPicked
            wsPolicySkip <- expectWorkspace stPolicySkip
            wsPolicySkip.transfer.backupZip.conflictPolicy `shouldBe` BackupConflictSkipDuplicate

            -- Switch back to CreateAll and run restore
            (stRestored, _) <- runActionQueue env [BackupZipAct (SetBackupRestoreConflictPolicy BackupConflictCreateAll), BackupZipAct StartBackupRestore] stPolicySkip
            wsRestored <- expectWorkspace stRestored
            wsRestored.transfer.backupZip.isRestoring `shouldBe` False
            createdReqs <- readIORef createdReqsRef
            length createdReqs `shouldBe` 2
            map (\ r -> (toText r.title, r.isPinned, r.folder, r.format)) createdReqs
                `shouldBe` [("企画書", True, Just fpWork, FormatMarkdown), ("日記メモ", False, Just fpDiary, FormatPlainText)]
            wsRestored.transfer.backupZip.restoreReport `shouldBe` Just BackupRestoreReport
                { createdCount   = 2
                , skippedCount   = 0
                , failedCount    = 0
                , remainingCount = 0
                , stoppedByQuota = False
                , wasCancelled   = False
                , stoppedOffline = False
                , firstError     = Nothing
                }

            -- 4. Online JSON Backup Restore: quota error (403) stops immediately after 1st creation and skips remaining entries
            writeIORef createCallCountRef 0
            writeIORef createdReqsRef []
            writeIORef quotaModeRef True
            let threeDocJson :: Text
                threeDocJson = (buildBulkExportSpec sampleUtcTime [doc1, doc2, doc1]).content
                envQuota :: ClientEnv
                envQuota = baseEnv { fileTransfer = backupPickRefIO (FilePickSelected (ImportedFile "quota.json" threeDocJson)) }
            (stQuotaPicked, _) <- runActionQueue envQuota [BackupZipAct RequestPickBackupJsonFile] stModalOpen
            (stQuotaStopped, _) <- runActionQueue envQuota [BackupZipAct StartBackupRestore] stQuotaPicked
            wsQuotaStopped <- expectWorkspace stQuotaStopped
            wsQuotaStopped.transfer.backupZip.isRestoring `shouldBe` False
            quotaCalls <- readIORef createCallCountRef
            quotaCalls `shouldBe` 2 -- 1st succeeded, 2nd hit 403, 3rd was NEVER sent
            case wsQuotaStopped.transfer.backupZip.restoreReport of
                Just rep -> do
                    rep.createdCount `shouldBe` 1
                    rep.failedCount `shouldBe` 1
                    rep.remainingCount `shouldBe` 1
                    rep.stoppedByQuota `shouldBe` True
                Nothing -> expectationFailure "Expected quota partial-success report"

            -- 5. Offline ZIP export & Offline JSON backup restore (preserves isPinned = True & creates local-* in pendingSaves)
            savedCachedRef <- newIORef ([] :: [CachedDocument])
            savedPendingRef <- newIORef ([] :: [PendingSyncSave])
            broadcastsRef <- newIORef ([] :: [TabSyncEvent])
            writeIORef zipEntriesRef []
            let offlineStoreMock :: OfflineStore
                offlineStoreMock = noopOfflineStore
                    { listCachedDocumentSummaries = \ _ -> pure (Right [CachedDocumentSummary uid (toDocumentSummary doc1) sampleUtcTime])
                    , getCachedDocument           = \ _ did ->
                        if did == doc1.id then pure (Right (Just (CachedDocument uid doc1 sampleUtcTime))) else pure (Right Nothing)
                    , putCachedDocument           = \ cd -> modifyIORef' savedCachedRef (<> [cd]) >> pure (Right ())
                    , putPendingSave              = \ ps -> modifyIORef' savedPendingRef (<> [ps]) >> pure (Right ())
                    , broadcastTabEvent           = \ ev -> modifyIORef' broadcastsRef (<> [ev])
                    }
                envOffline :: ClientEnv
                envOffline = env { offlineStore = offlineStoreMock }
                stOfflineOpen :: ClientState
                stOfflineOpen = withDev (\ d -> d { networkStatus = NetworkOffline })
                    $ withWs (\ ws -> ws
                        { cache = ws.cache { cachedDocLru = lruCacheSingleton doc1.id (CachedDocument uid doc1 sampleUtcTime) }
                        , sync  = ws.sync { pendingSaves = Map.singleton localId1 pendingLocal }
                        })
                        stModalOpen
            (stOffZip, _) <- runActionQueue envOffline [BackupZipAct RequestZipExport] stOfflineOpen
            wsOffZip <- expectWorkspace stOffZip
            wsOffZip.transfer.backupZip.isZipExporting `shouldBe` False
            offZipEntries <- readIORef zipEntriesRef
            length offZipEntries `shouldBe` 2

            (stOffPicked, _) <- runActionQueue envOffline [BackupZipAct RequestPickBackupJsonFile] stOfflineOpen
            (stOffRestored, _) <- runActionQueue envOffline [BackupZipAct StartBackupRestore] stOffPicked
            wsOffRestored <- expectWorkspace stOffRestored
            wsOffRestored.transfer.backupZip.isRestoring `shouldBe` False
            offPending <- readIORef savedPendingRef
            length offPending `shouldBe` 2
            any (\ ps -> ps.isLocalCreate && ps.isPinned == Just True && ps.folder == Just fpWork) offPending `shouldBe` True
            offBroadcasts <- readIORef broadcastsRef
            elem (TabPendingUpdated uid) offBroadcasts `shouldBe` True

            -- 6. View HTML rendering verifies sidebar uses unified Track 2 バックアップ・取込 and modal renders JSON backup + ZIP + restore preview/report
            let sidebarAndModalHtml :: Text
                sidebarAndModalHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stQuotaStopped (viewClient jaMessages stQuotaStopped)))
            sidebarAndModalHtml `shouldSatisfy` Txt.isInfixOf jaMessages.editorToolsUi.actionBackupImportUnified
            sidebarAndModalHtml `shouldSatisfy` Txt.isInfixOf jaMessages.backupZipUi.actionStartJsonBackup
            sidebarAndModalHtml `shouldSatisfy` Txt.isInfixOf jaMessages.backupZipUi.modalTitle
            sidebarAndModalHtml `shouldSatisfy` Txt.isInfixOf jaMessages.backupZipUi.restoreReportQuotaStopped
            sidebarAndModalHtml `shouldSatisfy` Txt.isInfixOf "tt-backup-zip-modal"

        it "enforces mutual exclusion, shouldGuardUnload, SkipDuplicate execution, modal reopen refresh, HTTP 413/network stop, post-cancel reconciliation, offline rollback, cache-hit pin sync, and I18n formatters" $ do
            authBase <- mkAuthenticatedState
            uid <- mkSampleUserId "user-alice"
            otherUid <- mkSampleUserId "user-bob"
            fpWork <- expectRight (mkFolderPath "仕事")
            doc1 <- mkSampleDocument "doc-e1" "既存タイトル"
            doc2 <- mkSampleDocument "doc-e2" "新規タイトル"
            docBodyOnly <- mkSampleDocument "doc-body-only" "タイトル不一致"
            let doc1Work :: Document
                doc1Work = withDocumentSummary
                    (\ sm -> sm { format = FormatMarkdown, folder = Just fpWork, tags = emptyTagSet, lifecycle = DocActive False })
                    (withDocBody (DocumentBody "本文1") doc1)
                doc2New :: Document
                doc2New = withDocumentSummary
                    (\ sm -> sm { format = FormatMarkdown, folder = Just fpWork, tags = emptyTagSet, lifecycle = DocActive True })
                    (withDocBody (DocumentBody "本文2") doc2)
                docBodyOnlyFull :: Document
                docBodyOnlyFull = withDocumentSummary
                    (\ sm -> sm { format = FormatMarkdown, folder = Just fpWork, tags = emptyTagSet, lifecycle = DocActive False })
                    (withDocBody (DocumentBody "ここだけに特別キーワードが入る") docBodyOnly)

            listCallsRef <- newIORef (0 :: Int)
            postModeRef <- newIORef ("ok" :: Text)
            postedTitlesRef <- newIORef ([] :: [Text])
            zipEntriesRef <- newIORef ([] :: [ZipEntrySpec])
            zipAbortedRef <- newIORef ([] :: [JsHandle ZipStreamTag])

            let serverHandler :: HttpRequest -> IO (Either Text HttpResponse)
                serverHandler req = case (req.method, req.url) of
                    (MethodGet, url)
                        | Txt.isInfixOf "/api/documents/doc-e1" url ->
                            pure (Right (mkHttpResponse 200 (encodeStrict doc1Work)))
                        | Txt.isInfixOf "/api/documents" url -> do
                            modifyIORef' listCallsRef (+ 1)
                            let baseSum1 :: DocumentSummary
                                baseSum1 = toDocumentSummary doc1Work
                                sum1Pinned :: DocumentSummary
                                sum1Pinned = baseSum1 { lifecycle = DocActive True }
                            pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [sum1Pinned] 1))))
                        | Txt.isInfixOf "/api/tags" url ->
                            pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                        | Txt.isInfixOf "/api/folders" url ->
                            pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                        | otherwise ->
                            pure (Left ("unexpected GET: " <> url))
                    (MethodPost, url)
                        | Txt.isSuffixOf "/api/documents/batch-fetch" url ->
                            case req.body >>= Aeson.decodeStrict' of
                                Just (bfReq :: BatchFetchDocumentsRequest) ->
                                    let matched :: [Document]
                                        matched = [ doc1Work | reqId <- bfReq.documentIds, reqId == doc1Work.id ]
                                    in  pure (Right (mkHttpResponse 200 (encodeStrict (BatchFetchDocumentsResponse matched [] []))))
                                Nothing -> pure (Left "bad batch-fetch body")
                        | Txt.isInfixOf "/api/documents" url -> do
                            mode <- readIORef postModeRef
                            case mode of
                                "quota413" ->
                                    pure (Right (mkHttpResponse 413 (encodeStrict (mkApiError ErrPayloadTooLarge "Document count limit (500) reached" Nothing))))
                                "neterr" ->
                                    pure (Left "network disconnected")
                                _ -> case req.body >>= Aeson.decodeStrict' of
                                    Nothing -> pure (Left "bad create body")
                                    Just (cReq :: CreateDocumentRequest) -> do
                                        modifyIORef' postedTitlesRef (<> [toText cReq.title])
                                        newId <- expectRight (mkDocumentId "restored-skip-1")
                                        let created :: Document
                                            created = Document
                                                { summary = DocumentSummary
                                                    { id        = newId
                                                    , title     = cReq.title
                                                    , format    = cReq.format
                                                    , folder    = cReq.folder
                                                    , tags      = cReq.tags
                                                    , lifecycle = DocActive cReq.isPinned
                                                    , revision  = initialRevisionNumber
                                                    , createdAt = sampleLaterUtcTime
                                                    , updatedAt = sampleLaterUtcTime
                                                    }
                                                , body = cReq.body
                                                }
                                        pure (Right (mkHttpResponse 201 (encodeStrict created)))
                        | otherwise -> pure (Left ("unexpected POST: " <> url))
                    _ -> pure (Left ("unexpected: " <> req.url))

            (baseEnv, _reqRef, _cmdRef, _draftsRef, _delRef, _expRef) <-
                mkFullMockClientEnv serverHandler (pure (Right [])) (pure FilePickCancelled)

            let twoDocJson :: Text
                twoDocJson = (buildBulkExportSpec sampleUtcTime [doc1Work, doc2New]).content
                envWithPick :: FilePickResult -> ClientEnv
                envWithPick pRes = baseEnv
                    { fileTransfer = baseEnv.fileTransfer
                        { pickBackupOrZipFile  = pure (filePickToBackupOrZipPick pRes)
                        , beginZipExport       = \ _ -> pure (Right (mkJsHandle 55))
                        , appendZipExportEntry = \ _ ze -> modifyIORef' zipEntriesRef (<> [ze]) >> pure (Right ())
                        , finishZipExport      = \ _ -> pure (Right ())
                        , abortZipExport       = \ h -> modifyIORef' zipAbortedRef (<> [h])
                        }
                    }
                env :: ClientEnv
                env = envWithPick (FilePickSelected (ImportedFile "two.json" twoDocJson))

            -- 1. SkipDuplicate execution: doc1Work skipped (existing), doc2New created
            (stOpen, _) <- runActionQueue env [BackupZipAct OpenBackupZipModal, BackupZipAct RequestPickBackupJsonFile] authBase
            listCalls1 <- readIORef listCallsRef
            listCalls1 `shouldBe` 1
            (stSkipRun, _) <- runActionQueue env [BackupZipAct (SetBackupRestoreConflictPolicy BackupConflictSkipDuplicate), BackupZipAct StartBackupRestore] stOpen
            wsSkipRun <- expectWorkspace stSkipRun
            posted1 <- readIORef postedTitlesRef
            posted1 `shouldBe` ["新規タイトル"]
            wsSkipRun.transfer.backupZip.restoreReport `shouldBe` Just BackupRestoreReport
                { createdCount   = 1
                , skippedCount   = 1
                , failedCount    = 0
                , remainingCount = 0
                , stoppedByQuota = False
                , wasCancelled   = False
                , stoppedOffline = False
                , firstError     = Nothing
                }

            -- Second SkipDuplicate run with both now in existingSummaries -> 0 to create, no POST sent
            writeIORef postedTitlesRef []
            (stSkipZero, _) <- runActionQueue env [BackupZipAct StartBackupRestore] stSkipRun
            wsSkipZero <- expectWorkspace stSkipZero
            posted2 <- readIORef postedTitlesRef
            posted2 `shouldBe` []
            wsSkipZero.transfer.backupZip.isRestoring `shouldBe` False

            -- 2. Re-opening modal with a parsedBundle refreshes existingSummaries
            listCallsBeforeReopen <- readIORef listCallsRef
            (stReopened, _) <- runActionQueue env [BackupZipAct CloseBackupZipModal, BackupZipAct OpenBackupZipModal] stSkipZero
            listCallsAfterReopen <- readIORef listCallsRef
            listCallsAfterReopen `shouldBe` (listCallsBeforeReopen + 1)
            isBackupModalOpen stReopened `shouldBe` True

            -- 3. Picking an errored file clears stale selectedFileName
            let envErrPick :: ClientEnv
                envErrPick = envWithPick (FilePickError (ImportInvalidUtf8 "bad utf8"))
            (stErrCleared, _) <- runActionQueue envErrPick [BackupZipAct RequestPickBackupJsonFile] stReopened
            wsErrCleared <- expectWorkspace stErrCleared
            wsErrCleared.transfer.backupZip.selectedFileName `shouldBe` Nothing
            wsErrCleared.transfer.backupZip.parsedBundle `shouldBe` Nothing

            -- 4. HTTP 413 (UserQuotaExceeded) stops immediately and preserves server quota message (not misleading 5 MiB string)
            writeIORef postModeRef "quota413"
            (st413, _) <- runActionQueue env [BackupZipAct (SetBackupRestoreConflictPolicy BackupConflictCreateAll), BackupZipAct StartBackupRestore] stOpen
            ws413 <- expectWorkspace st413
            case ws413.transfer.backupZip.restoreReport of
                Just rep -> do
                    rep.stoppedByQuota `shouldBe` True
                    rep.createdCount `shouldBe` 0
                    rep.failedCount `shouldBe` 1
                    rep.remainingCount `shouldBe` 1
                    rep.firstError `shouldBe` Just "Document count limit (500) reached"
                Nothing -> expectationFailure "Expected 413 quota report"

            -- 5. ClientNetworkError stops restore with stoppedOffline = True
            writeIORef postModeRef "neterr"
            (stNetStop, _) <- runActionQueue env [BackupZipAct (SetBackupRestoreConflictPolicy BackupConflictCreateAll), BackupZipAct StartBackupRestore] stOpen
            wsNetStop <- expectWorkspace stNetStop
            case wsNetStop.transfer.backupZip.restoreReport of
                Just rep -> do
                    rep.stoppedOffline `shouldBe` True
                    rep.failedCount `shouldBe` 1
                    rep.remainingCount `shouldBe` 1
                Nothing -> expectationFailure "Expected network stop report"

            -- 6. shouldGuardUnload + mutual exclusion while isRestoring or isZipExporting
            let stRestoring :: ClientState
                stRestoring = withWs
                    (\ ws -> ws
                        { transfer = ws.transfer
                            { backupZip = ws.transfer.backupZip
                            { isRestoring       = True
                            , restoreSeq        = mkReqSeq 10
                            , restoreProgress   = Just (0, 2)
                            , restoreLiveCounts = (0, 0, 1)
                            , restoreFirstError = Just "earlier non-fatal error"
                            }
                            }
                        })
                    stOpen
            shouldGuardUnload stRestoring `shouldBe` True
            (stNoZipDuringRestore, _) <- runUpdateStep env (BackupZipAct RequestZipExport) stRestoring
            wsNoZipDuringRestore <- expectWorkspace stNoZipDuringRestore
            wsNoZipDuringRestore.transfer.backupZip.isZipExporting `shouldBe` False

            let stZipping :: ClientState
                stZipping = withWs (\ ws -> ws { transfer = ws.transfer { backupZip = ws.transfer.backupZip { isZipExporting = True, zipExportSeq = mkReqSeq 4 } } }) stOpen
            (stNoRestoreDuringZip, _) <- runUpdateStep env (BackupZipAct StartBackupRestore) stZipping
            wsNoRestoreDuringZip <- expectWorkspace stNoRestoreDuringZip
            wsNoRestoreDuringZip.transfer.backupZip.isRestoring `shouldBe` False

            -- 7. Online CancelBackupRestore preserves restoreFirstError and reconciles a post-cancel in-flight creation
            writeIORef postModeRef "ok"
            (stCancelled, _) <- runActionQueue env [BackupZipAct CancelBackupRestore] stRestoring
            wsCancelled <- expectWorkspace stCancelled
            case wsCancelled.transfer.backupZip.restoreReport of
                Just rep -> do
                    rep.wasCancelled `shouldBe` True
                    rep.firstError `shouldBe` Just "earlier non-fatal error"
                    rep.createdCount `shouldBe` 0
                    rep.remainingCount `shouldBe` 1
                Nothing -> expectationFailure "Expected cancelled report"
            (stReconciled, _) <- runActionQueue env
                [BackupZipAct (RestoreItemCompleted stCancelled.device.authSessionSeq (mkReqSeq 10) (Right doc2New))]
                stCancelled
            wsReconciled <- expectWorkspace stReconciled
            case wsReconciled.transfer.backupZip.restoreReport of
                Just rep -> do
                    rep.createdCount `shouldBe` 1
                    rep.remainingCount `shouldBe` 0
                Nothing -> expectationFailure "Expected reconciled cancel report"
            any (\ sm -> sm.id == doc2New.id) (fromMaybe [] wsReconciled.transfer.backupZip.existingSummaries) `shouldBe` True

            -- 8. Online ZIP export cache-hit overlays updated summary.isPinned and rejects foreign ownerId
            writeIORef zipEntriesRef []
            let stWithStalePinCache :: ClientState
                stWithStalePinCache = withWs
                    (\ ws -> ws { cache = ws.cache { cachedDocLru = lruCacheSingleton doc1Work.id (CachedDocument uid doc1Work sampleUtcTime) } })
                    stOpen
            (stPinZipDone, _) <- runActionQueue env [BackupZipAct RequestZipExport] stWithStalePinCache
            wsPinZipDone <- expectWorkspace stPinZipDone
            wsPinZipDone.transfer.backupZip.isZipExporting `shouldBe` False
            pinEntries <- readIORef zipEntriesRef
            case pinEntries of
                [singleEntry] -> singleEntry.content `shouldSatisfy` Txt.isInfixOf "is_pinned: true\n"
                other         -> expectationFailure ("Expected 1 ZIP entry, got: " <> show (length other))

            -- Foreign cached doc is not used as cache hit (falls back to GET)
            writeIORef zipEntriesRef []
            let stForeignCache :: ClientState
                stForeignCache = withWs
                    (\ ws -> ws { cache = ws.cache { cachedDocLru = lruCacheSingleton doc1Work.id (CachedDocument otherUid (withDocBody (DocumentBody "SECRET_BOB_BODY") doc1Work) sampleUtcTime) } })
                    stOpen
            (_stForeignZip, _) <- runActionQueue env [BackupZipAct RequestZipExport] stForeignCache
            foreignEntries <- readIORef zipEntriesRef
            case foreignEntries of
                [singleEntry] -> singleEntry.content `shouldSatisfy` (not . Txt.isInfixOf "SECRET_BOB_BODY")
                other         -> expectationFailure ("Expected 1 ZIP entry, got: " <> show (length other))

            -- Stale zipExportSeq aborts JS handle
            writeIORef zipAbortedRef []
            (_stStaleAborted, _) <- runUpdateStep env
                (BackupZipAct (ZipExportStreamStarted stOpen.device.authSessionSeq (mkReqSeq 999) (Right (mkJsHandle 88))))
                stOpen
            abortedAfterStale <- readIORef zipAbortedRef
            abortedAfterStale `shouldBe` [mkJsHandle 88]

            -- 9. Offline ZIP export with ZipScopeCurrentFilter uses searchCachedDocumentIds for body-only matches beyond in-memory LRU
            writeIORef zipEntriesRef []
            deletedCachedRef <- newIORef ([] :: [(UserId, DocumentId)])
            let offlineMock :: OfflineStore
                offlineMock = noopOfflineStore
                    { listCachedDocumentSummaries = \ _ -> pure (Right [CachedDocumentSummary uid (toDocumentSummary docBodyOnlyFull) sampleUtcTime])
                    , searchCachedDocumentIds     = \ _ q ->
                        if q == "特別キーワード" then pure (Right [docBodyOnlyFull.id]) else pure (Right [])
                    , getCachedDocument           = \ _ did ->
                        if did == docBodyOnlyFull.id then pure (Right (Just (CachedDocument uid docBodyOnlyFull sampleUtcTime))) else pure (Right Nothing)
                    , putCachedDocument           = \ _ -> pure (Right ())
                    , putPendingSave              = \ _ -> pure (Left "IndexedDB quota exceeded")
                    , deleteCachedDocument        = \ u did -> modifyIORef' deletedCachedRef (<> [(u, did)])
                    }
                envOffBody :: ClientEnv
                envOffBody = env { offlineStore = offlineMock }
                stOffSearch :: ClientState
                stOffSearch = withDev (\ d -> d { networkStatus = NetworkOffline })
                    $ withWs (\ ws -> ws { list = ws.list { filterState = defaultFilterState { searchInput = "特別キーワード", folderSelection = FolderSelectPath fpWork } } })
                        stOpen
            (stOffBodyZip, _) <- runActionQueue envOffBody [BackupZipAct (SetZipExportScope ZipScopeCurrentFilter), BackupZipAct RequestZipExport] stOffSearch
            wsOffBodyZip <- expectWorkspace stOffBodyZip
            wsOffBodyZip.transfer.backupZip.isZipExporting `shouldBe` False
            offBodyEntries <- readIORef zipEntriesRef
            map (.entryPath) offBodyEntries `shouldBe` ["仕事/タイトル不一致.md"]

            -- 10. Offline backup restore rolls back putCachedDocument via deleteCachedDocument when putPendingSave fails
            (stOffRollback, _) <- runActionQueue envOffBody [BackupZipAct (SetBackupRestoreConflictPolicy BackupConflictCreateAll), BackupZipAct StartBackupRestore] stOffSearch
            wsOffRollback <- expectWorkspace stOffRollback
            wsOffRollback.transfer.backupZip.isRestoring `shouldBe` False
            rolledBack <- readIORef deletedCachedRef
            length rolledBack `shouldBe` 1
            case wsOffRollback.transfer.backupZip.restoreReport of
                Just rep -> do
                    rep.createdCount `shouldBe` 0
                    rep.failedCount `shouldBe` 1
                    rep.remainingCount `shouldBe` 1
                    rep.firstError `shouldBe` Just "IndexedDB quota exceeded"
                Nothing -> expectationFailure "Expected offline rollback report"

            -- 11. I18n formatBackupParseError and formatBackupEntryIssue cover every constructor cleanly
            let bUi :: BackupZipUiMessages
                bUi = jaMessages.backupZipUi
            formatBackupParseError bUi (BackupFileTooLarge 60 50) `shouldBe` bUi.errBackupFileTooLarge
            formatBackupParseError bUi (BackupMalformedJson "bad") `shouldBe` bUi.errBackupMalformedJson
            formatBackupParseError bUi BackupMissingVersion `shouldBe` bUi.errBackupMissingVersion
            formatBackupParseError bUi (BackupUnsupportedVersion 3) `shouldSatisfy` Txt.isInfixOf "3"
            formatBackupParseError bUi BackupMissingDocuments `shouldBe` bUi.errBackupMissingDocuments
            formatBackupParseError bUi BackupEmptyDocuments `shouldBe` bUi.errBackupEmptyDocuments
            formatBackupParseError bUi (BackupTooManyDocuments 2001 2000) `shouldSatisfy` Txt.isInfixOf "2000"
            formatBackupEntryIssue jaMessages (BackupEntryIssue 1 Nothing BackupEntryNotObject) `shouldSatisfy` Txt.isInfixOf "#1:"
            formatBackupEntryIssue jaMessages (BackupEntryIssue 2 (Just "題名") (BackupEntryMissingField "body")) `shouldSatisfy` Txt.isInfixOf "body"
            formatBackupEntryIssue jaMessages (BackupEntryIssue 3 Nothing (BackupEntryInvalidField "tags" "bad")) `shouldSatisfy` Txt.isInfixOf "tags"
            formatBackupEntryIssue jaMessages (BackupEntryIssue 4 Nothing (BackupEntryValidationFailed (DocumentValError TitleContainsControlChar))) `shouldSatisfy` Txt.isInfixOf "#4:"


    describe "M66 Phase 2: YAML Frontmatter, ZIP Import, D&D & Sequential Multi-File Import" $ do
        it "round-trips renderDocumentWithFrontmatter <-> parseYamlFrontmatter across edge cases" $ do
            docId1 <- expectRight (mkDocumentId "doc-fm-1")
            title1 <- expectRight (mkDocumentTitle "第一章 \"旅立ち\" \\ 改訂:v2")
            fp1    <- expectRight (mkFolderPath "小説/本編")
            tags1  <- expectRight (mkTagSetFromTexts ["草案", "ファンタジー", "tag:colon"])
            let doc1 :: Document
                doc1 = Document
                    { summary = DocumentSummary
                        { id        = docId1
                        , title     = title1
                        , format    = FormatMarkdown
                        , folder    = Just fp1
                        , tags      = tags1
                        , lifecycle = DocActive True
                        , revision  = initialRevisionNumber
                        , createdAt = sampleUtcTime
                        , updatedAt = sampleLaterUtcTime
                        }
                    , body = DocumentBody "\n先頭空行付き本文\n---\n水平線あり"
                    }
                rendered1 :: Text
                rendered1 = renderDocumentWithFrontmatter doc1
            case parseYamlFrontmatter rendered1 of
                Nothing -> expectationFailure "expected valid parsed Frontmatter"
                Just (fm, bodyOut) -> do
                    fm.fmTitle `shouldBe` Just (toText title1)
                    fm.fmFormat `shouldBe` Just FormatMarkdown
                    fm.fmFolder `shouldBe` Just (Just "小説/本編")
                    fm.fmTags `shouldBe` Just (map toText (tagSetToList tags1))
                    fm.fmIsPinned `shouldBe` Just True
                    bodyOut `shouldBe` "\n先頭空行付き本文\n---\n水平線あり"

            -- Empty title, empty body, null folder, empty tags, plain_text
            docId2 <- expectRight (mkDocumentId "doc-fm-2")
            let doc2 :: Document
                doc2 = Document
                    { summary = DocumentSummary
                        { id        = docId2
                        , title     = emptyDocumentTitle
                        , format    = FormatPlainText
                        , folder    = Nothing
                        , tags      = emptyTagSet
                        , lifecycle = DocActive False
                        , revision  = initialRevisionNumber
                        , createdAt = sampleUtcTime
                        , updatedAt = sampleUtcTime
                        }
                    , body = DocumentBody ""
                    }
            case parseYamlFrontmatter (renderDocumentWithFrontmatter doc2) of
                Nothing -> expectationFailure "expected valid parsed empty-doc Frontmatter"
                Just (fm2, body2) -> do
                    fm2.fmTitle `shouldBe` Just ""
                    fm2.fmFormat `shouldBe` Just FormatPlainText
                    fm2.fmFolder `shouldBe` Just Nothing
                    fm2.fmTags `shouldBe` Just []
                    fm2.fmIsPinned `shouldBe` Just False
                    body2 `shouldBe` ""

            -- Inline flow tags, single quotes, unknown keys, comments, and non-Frontmatter horizontal rules
            let extFm :: Text
                extFm = Txt.unlines
                    [ "---"
                    , "# comment"
                    , "title: 'Obsidian ''Note'''"
                    , "tags: [alpha, \"beta, gamma\", 'delta']"
                    , "pinned: yes"
                    , "custom_block:"
                    , "  nested: ignored"
                    , "---"
                    , "Body line"
                    ]
            case parseYamlFrontmatter extFm of
                Nothing -> expectationFailure "expected external Frontmatter parse"
                Just (fmExt, bodyExt) -> do
                    fmExt.fmTitle `shouldBe` Just "Obsidian 'Note'"
                    fmExt.fmTags `shouldBe` Just ["alpha", "beta, gamma", "delta"]
                    fmExt.fmIsPinned `shouldBe` Just True
                    bodyExt `shouldBe` "Body line\n"

            -- Inline flow tags with trailing comments must strip comments outside quotes (M66 review regression)
            let commentTagsFm :: Text
                commentTagsFm = Txt.unlines
                    [ "---"
                    , "title: \"Comment Test\""
                    , "tags: [] # empty tags comment"
                    , "---"
                    , "Body"
                    ]
            case parseYamlFrontmatter commentTagsFm of
                Nothing -> expectationFailure "expected parse for tags: [] # comment"
                Just (fmC1, _) -> fmC1.fmTags `shouldBe` Just []

            let commentFlowFm :: Text
                commentFlowFm = Txt.unlines
                    [ "---"
                    , "title: \"Flow Comment\""
                    , "tags: [alpha, \"beta # hash\", 'gamma''s'] # trailing note"
                    , "---"
                    , "Body"
                    ]
            case parseYamlFrontmatter commentFlowFm of
                Nothing -> expectationFailure "expected parse for flow tags with comment"
                Just (fmC2, _) -> fmC2.fmTags `shouldBe` Just ["alpha", "beta # hash", "gamma's"]

            -- Markdown horizontal rule with prose between --- must NOT be stripped as Frontmatter
            let hrDoc :: Text
                hrDoc = "---\nこれは水平線で囲まれたただの本文です。\n---\n続き"
            splitYamlFrontmatter hrDoc `shouldSatisfy` isJust
            parseYamlFrontmatter hrDoc `shouldBe` Nothing

        it "QuickCheck: renderDocumentWithFrontmatter round-trips arbitrary titles, folders, tags, pins, and bodies" $
            property $
                forAll (resize 30 (listOf (elements ['a', 'Z', '0', 'あ', '"', '\\', ':', '#', '\'', ' ', '-']))) $ \ rawTitleChars ->
                forAll (resize 40 (listOf (elements ['a', 'あ', '\n', '-', ':', '"', '\\', ' ', '#']))) $ \ rawBodyChars (pinned :: Bool) (isPlain :: Bool) -> do
                    let rawTitle :: Text
                        rawTitle = Txt.strip (Txt.pack rawTitleChars)
                        rawBody :: Text
                        rawBody = Txt.pack rawBodyChars
                        fmt :: DocumentFormat
                        fmt = if isPlain then FormatPlainText else FormatMarkdown
                    docId <- expectRight (mkDocumentId "doc-qc-fm")
                    docTitle <- expectRight (mkDocumentTitle rawTitle)
                    fp <- expectRight (mkFolderPath "親/子")
                    tSet <- expectRight (mkTagSetFromTexts ["tag1", "日本語"])
                    let doc :: Document
                        doc = Document
                            { summary = DocumentSummary
                                { id        = docId
                                , title     = docTitle
                                , format    = fmt
                                , folder    = if pinned then Just fp else Nothing
                                , tags      = if isPlain then emptyTagSet else tSet
                                , lifecycle = DocActive pinned
                                , revision  = initialRevisionNumber
                                , createdAt = sampleUtcTime
                                , updatedAt = sampleUtcTime
                                }
                            , body = DocumentBody rawBody
                            }
                    case parseYamlFrontmatter (renderDocumentWithFrontmatter doc) of
                        Nothing -> expectationFailure "round-trip parse failed"
                        Just (fm, bodyOut) -> do
                            fm.fmTitle `shouldBe` Just rawTitle
                            fm.fmFormat `shouldBe` Just fmt
                            fm.fmIsPinned `shouldBe` Just pinned
                            bodyOut `shouldBe` rawBody

        it "clamps overlong / unsafe titles, folder paths, and tags safely" $ do
            let longTitle :: Text
                longTitle = Txt.replicate 300 "あ" <> "\n\t"
            Txt.length (toText (clampTitleSafe longTitle)) `shouldBe` 255

            let deepFolder :: Text
                deepFolder = Txt.intercalate "/" (map (\ n -> "seg" <> Txt.pack (show (n :: Int))) [1 .. 15])
            case clampFolderPathSafe deepFolder of
                Nothing -> expectationFailure "expected clamped folder"
                Just fp -> length (Txt.splitOn "/" (toText fp)) `shouldBe` 10

            clampFolderPathSafe "../../\\.." `shouldBe` Nothing

            let manyTags :: [Text]
                manyTags = map (\ n -> "t" <> Txt.pack (show (n :: Int))) [1 .. 80] <> ["t1", "   ", Txt.replicate 100 "x"]
            length (tagSetToList (clampTagsSafe manyTags)) `shouldBe` 50

        it "decodes JSFFI backup/ZIP pick, ZIP entry read, session pick, and D&D event JSON payloads" $ do
            decodeFilePickResultJson "{\"status\":\"session\",\"handle\":9,\"fileNames\":[\"a.md\",\"b.txt\"]}"
                `shouldBe` FilePickSession (mkJsHandle 9) ["a.md", "b.txt"]
            decodeZipEntryReadResultJson "{\"ok\":true,\"entryPath\":\"a/b.md\",\"content\":\"hi\"}"
                `shouldBe` ZipEntryReadOk "a/b.md" "hi"
            decodeZipEntryReadResultJson "{\"ok\":false,\"code\":\"corrupt_entry\",\"message\":\"bad crc\"}"
                `shouldBe` ZipEntryReadError "corrupt_entry" "bad crc"
            decodeBackupOrZipPickResultJson "{\"kind\":\"zip_error\",\"fileName\":\"evil.zip\",\"code\":\"zip_bomb\",\"message\":\"ratio\"}"
                `shouldBe` BackupPickZipError "evil.zip" (BackupZipBomb "ratio")
            decodeBackupOrZipPickResultJson "{\"kind\":\"zip_error\",\"fileName\":\"sec.zip\",\"code\":\"zip_encrypted\",\"message\":\"enc\"}"
                `shouldBe` BackupPickZipError "sec.zip" BackupZipEncrypted
            decodeBackupOrZipPickResultJson "{\"kind\":\"zip_error\",\"fileName\":\"slip.zip\",\"code\":\"zip_path_traversal\",\"message\":\"../x\"}"
                `shouldBe` BackupPickZipError "slip.zip" (BackupZipPathTraversal "../x")
            decodeFileDropEventJson "{\"eventKind\":\"unsupported\",\"fileNames\":[\"img.png\"]}"
                `shouldBe` Right (FileDropUnsupported ["img.png"])
            decodeFileDropEventJson "{\"eventKind\":\"mixed_backup_drop\",\"fileNames\":[\"a.zip\",\"b.md\"]}"
                `shouldBe` Right (FileDropMixedBackup ["a.zip", "b.md"])

        it "supports opt-in .md Frontmatter restoration without altering default behavior" $ do
            fpDefault <- expectRight (mkFolderPath "現在フォルダ")
            tagDefault <- expectRight (mkTagSetFromTexts ["既定タグ"])
            let mdFile :: ImportedFile
                mdFile = ImportedFile
                    { fileName = "note.md"
                    , content  = "---\ntitle: \"Frontmatter題名\"\nfolder: \"小説/設定\"\ntags:\n  - \"設定\"\nis_pinned: true\n---\n\n本文のみ"
                    }
            -- Opt-out (default): keeps Frontmatter in body and uses filename + sidebar folder/tags
            reqOff <- expectRight (prepareImportedDocumentRequest mdFile (Just fpDefault) tagDefault)
            toText reqOff.title `shouldBe` "note"
            reqOff.folder `shouldBe` Just fpDefault
            reqOff.tags `shouldBe` tagDefault
            reqOff.isPinned `shouldBe` False
            toText reqOff.body `shouldSatisfy` Txt.isPrefixOf "---\ntitle:"

            -- Opt-in: restores metadata and strips Frontmatter from body
            reqOn <- expectRight (prepareImportedDocumentRequestWithFrontmatter True mdFile (Just fpDefault) tagDefault)
            toText reqOn.title `shouldBe` "Frontmatter題名"
            fmap toText reqOn.folder `shouldBe` Just "小説/設定"
            map toText (tagSetToList reqOn.tags) `shouldBe` ["設定"]
            reqOn.isPinned `shouldBe` True
            toText reqOn.body `shouldBe` "本文のみ"

        it "plans and executes ZIP restore online (SkipDuplicate, quota early-stop, cancel, handle abort) and offline" $ do
            authBase <- mkAuthenticatedState
            docExist <- mkSampleDocument "doc-zip-exist" "既存メモ"
            fpWork <- expectRight (mkFolderPath "仕事")
            let docExistInWork :: Document
                docExistInWork = withDocumentSummary
                    (\ sm -> sm
                        { format    = FormatMarkdown
                        , folder    = Just fpWork
                        , tags      = emptyTagSet
                        , lifecycle = DocActive False
                        , revision  = initialRevisionNumber
                        , createdAt = sampleUtcTime
                        , updatedAt = sampleUtcTime
                        })
                    docExist
                scanEntries :: [ZipScanEntry]
                scanEntries =
                    [ ZipScanEntry 1 "仕事/既存メモ.md" Nothing 10 Nothing
                    , ZipScanEntry 2 "小説/第1章.md" (Just "---\ntitle: \"序章\"\nfolder: \"小説/本編\"\ntags:\n  - \"草案\"\nis_pinned: true\n---\n") 120 Nothing
                    , ZipScanEntry 3 "plain.txt" Nothing 20 Nothing
                    ]
                scanIssues :: [ZipScanIssue]
                scanIssues =
                    [ ZipScanIssue 4 "cover.png" "unsupported_file_type" "Only .md/.txt"
                    ]
                parsedZip :: ParsedZipArchive
                parsedZip = buildParsedZipArchive (mkJsHandle 42) 4 scanEntries scanIssues
                zipPlanSkip :: ZipImportPlan
                zipPlanSkip = planZipImport BackupConflictSkipDuplicate [toDocumentSummary docExistInWork] parsedZip
            zipPlanSkip.zipSkippedCount `shouldBe` 1
            length zipPlanSkip.zipEntriesToImport `shouldBe` 2
            length zipPlanSkip.zipInvalidEntries `shouldBe` 1

            -- Build CreateDocumentRequest from ZIP entry and verify Frontmatter stripping
            case zipPlanSkip.zipEntriesToImport of
                (candFirst : _) -> do
                    req <- expectRight (buildCreateRequestFromZipEntry candFirst "---\ntitle: \"序章\"\nfolder: \"小説/本編\"\ntags:\n  - \"草案\"\nis_pinned: true\n---\n\n本文スタート")
                    toText req.title `shouldBe` "序章"
                    fmap toText req.folder `shouldBe` Just "小説/本編"
                    req.isPinned `shouldBe` True
                    toText req.body `shouldBe` "本文スタート"
                [] -> expectationFailure "expected candidates"

            -- MVU flow: Pick ZIP -> SkipDuplicate -> Restore online -> quota 413 early stop on 2nd doc -> Clear aborts handle
            postedReqsRef <- newIORef ([] :: [CreateDocumentRequest])
            abortedZipRef <- newIORef ([] :: [JsHandle ZipReaderTag])
            failQuotaRef  <- newIORef False
            let apiHandler :: HttpRequest -> IO (Either Text HttpResponse)
                apiHandler req = case (req.method, req.url) of
                    (MethodGet, url)
                        | url == "/api/documents" || "/api/documents?" `Txt.isPrefixOf` url ->
                            pure (Right (mkHttpResponse 200 (encodeStrict (DocumentListResponse [toDocumentSummary docExistInWork] (clampNonNegativeInt 1) Map.empty Nothing))))
                        | "/api/tags" `Txt.isPrefixOf` url ->
                            pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                        | "/api/folders" `Txt.isPrefixOf` url ->
                            pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                    (MethodPost, "/api/documents") ->
                        case req.body >>= (Aeson.decodeStrict' :: ByteString -> Maybe CreateDocumentRequest) of
                            Nothing -> pure (Right (mkHttpResponse 400 "{}"))
                            Just cr -> do
                                hitQuota <- readIORef failQuotaRef
                                if hitQuota
                                    then pure (Right (mkHttpResponse 413 (encodeStrict (mkApiError ErrPayloadTooLarge "Storage quota exceeded" Nothing))))
                                    else do
                                        modifyIORef' postedReqsRef (<> [cr])
                                        writeIORef failQuotaRef True
                                        newDocId <- expectRight (mkDocumentId "doc-zip-created-1")
                                        let createdDoc :: Document
                                            createdDoc = Document
                                                { summary = DocumentSummary
                                                    { id        = newDocId
                                                    , title     = cr.title
                                                    , format    = cr.format
                                                    , folder    = cr.folder
                                                    , tags      = cr.tags
                                                    , lifecycle = DocActive cr.isPinned
                                                    , revision  = initialRevisionNumber
                                                    , createdAt = sampleLaterUtcTime
                                                    , updatedAt = sampleLaterUtcTime
                                                    }
                                                , body = cr.body
                                                }
                                        pure (Right (mkHttpResponse 201 (encodeStrict createdDoc)))
                    _ -> pure (Left ("unexpected req: " <> req.url))

            (baseEnv, _, _, _, _, _) <- mkFullMockClientEnv apiHandler (pure (Right [])) (pure FilePickCancelled)
            let env :: ClientEnv
                env = baseEnv
                    { fileTransfer = baseEnv.fileTransfer
                        { pickBackupOrZipFile = pure (BackupPickZip "archive.zip" (mkJsHandle 42) 4 scanEntries scanIssues)
                        , readZipImportEntry  = \ h idx -> pure $ case (h.unWrap, idx) of
                            (42, 2) -> ZipEntryReadOk "小説/第1章.md" "---\ntitle: \"序章\"\nfolder: \"小説/本編\"\ntags:\n  - \"草案\"\nis_pinned: true\n---\n\n本文スタート"
                            (42, 3) -> ZipEntryReadOk "plain.txt" "プレーン本文"
                            _       -> ZipEntryReadError "not_found" "missing"
                        , abortZipImport      = \ h -> modifyIORef' abortedZipRef (<> [h])
                        }
                    }

            (stPicked, _) <- runActionQueue env [BackupZipAct OpenBackupZipModal, BackupZipAct RequestPickBackupJsonFile] authBase
            wsPicked <- expectWorkspace stPicked
            wsPicked.transfer.backupZip.parsedZipArchive `shouldSatisfy` isJust
            let modalHtml :: Text
                modalHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stPicked (viewClient jaMessages stPicked)))
            modalHtml `shouldSatisfy` Txt.isInfixOf "archive.zip"
            modalHtml `shouldSatisfy` Txt.isInfixOf "cover.png"

            (stRestored, _) <- runActionQueue env [BackupZipAct (SetBackupRestoreConflictPolicy BackupConflictSkipDuplicate), BackupZipAct StartBackupRestore] stPicked
            wsRestored <- expectWorkspace stRestored
            case wsRestored.transfer.backupZip.restoreReport of
                Nothing -> expectationFailure "expected ZIP restore report"
                Just rep -> do
                    rep.createdCount `shouldBe` 1
                    rep.skippedCount `shouldBe` 1
                    rep.failedCount `shouldBe` 1
                    rep.stoppedByQuota `shouldBe` True
            posted <- readIORef postedReqsRef
            length posted `shouldBe` 1

            (stCleared, _) <- runActionQueue env [BackupZipAct ClearBackupRestoreFile] stRestored
            wsCleared <- expectWorkspace stCleared
            wsCleared.transfer.backupZip.parsedZipArchive `shouldBe` Nothing
            abortedZip <- readIORef abortedZipRef
            abortedZip `shouldBe` [mkJsHandle 42]

            -- Offline ZIP restore persists local documents + pending saves via RestoreOfflineItemSaved
            let stOfflineZip :: ClientState
                stOfflineZip = withDev (\ d -> d { networkStatus = NetworkOffline })
                    $ withWs (\ ws -> ws
                        { ui       = ws.ui { activeModal = Just ModalBackupZip }
                        , transfer = ws.transfer
                            { backupZip = ws.transfer.backupZip
                            { selectedFileName = Just "offline.zip"
                            , parsedZipArchive = Just (buildParsedZipArchive (mkJsHandle 42) 2 [ZipScanEntry 2 "小説/第1章.md" (Just "---\ntitle: \"序章\"\nfolder: \"小説/本編\"\ntags:\n  - \"草案\"\nis_pinned: true\n---\n") 120 Nothing] [])
                            }
                            }
                        })
                        authBase
            (stOfflineDone, _) <- runActionQueue env [BackupZipAct StartBackupRestore] stOfflineZip
            wsOfflineDone <- expectWorkspace stOfflineDone
            case wsOfflineDone.transfer.backupZip.restoreReport of
                Nothing -> expectationFailure "expected offline ZIP restore report"
                Just rep -> do
                    rep.createdCount `shouldBe` 1
                    rep.failedCount `shouldBe` 0
            Map.size wsOfflineDone.sync.pendingSaves `shouldBe` 1
            lruSize wsOfflineDone.cache.cachedDocLru `shouldBe` 1

            -- Mutual exclusion: backup drop & StartBackupRestore are blocked while isImportingDocument == True
            writeIORef abortedZipRef []
            let stImportingNow :: ClientState
                stImportingNow = withWs (\ ws -> ws { list = ws.list { isImportingDocument = True } }) authBase
            (stBlockedDrop, _) <- runActionQueue env
                [ BackupZipAct (FileDropped (FileDropBackupOrZip (BackupPickZip "blocked.zip" (mkJsHandle 99) 1 scanEntries []))) ]
                stImportingNow
            isBackupModalOpen stBlockedDrop `shouldBe` False
            abortedBlocked <- readIORef abortedZipRef
            abortedBlocked `shouldBe` [mkJsHandle 99]

        it "executes sequential multi-file import with progress, cancel, quota early-stop, Frontmatter opt-in, and D&D dirty guard" $ do
            authBase <- mkAuthenticatedState
            existingDoc <- mkSampleDocument "doc-dirty-orig" "編集中メモ"
            createdCountRef <- newIORef (0 :: Int)
            abortedSessRef  <- newIORef ([] :: [JsHandle ImportSessionTag])
            quotaOnSecondRef <- newIORef False
            postedReqsRef <- newIORef ([] :: [CreateDocumentRequest])

            let apiHandler :: HttpRequest -> IO (Either Text HttpResponse)
                apiHandler req = case (req.method, req.url) of
                    (MethodGet, url)
                        | url == "/api/documents" || "/api/documents?" `Txt.isPrefixOf` url ->
                            pure (Right (mkHttpResponse 200 (encodeStrict (DocumentListResponse [] zeroNonNegativeInt Map.empty Nothing))))
                        | "/api/tags" `Txt.isPrefixOf` url ->
                            pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                        | "/api/folders" `Txt.isPrefixOf` url ->
                            pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                    (MethodPut, url)
                        | "/api/documents/" `Txt.isPrefixOf` url ->
                            case req.body >>= (Aeson.decodeStrict' :: ByteString -> Maybe UpdateDocumentRequest) of
                                Nothing -> pure (Right (mkHttpResponse 400 "{}"))
                                Just ur ->
                                    let savedDoc :: Document
                                        savedDoc = withDocumentSummary
                                            (\ sm -> sm
                                                { title     = ur.title
                                                , format    = ur.format
                                                , folder    = ur.folder
                                                , tags      = ur.tags
                                                , lifecycle = DocActive existingDoc.isPinned
                                                , revision  = nextRevisionNumber existingDoc.revision
                                                , updatedAt = sampleLaterUtcTime
                                                })
                                            (withDocBody ur.body existingDoc)
                                    in  pure (Right (mkHttpResponse 200 (encodeStrict savedDoc)))
                    (MethodPost, "/api/documents") ->
                        case req.body >>= (Aeson.decodeStrict' :: ByteString -> Maybe CreateDocumentRequest) of
                            Nothing -> pure (Right (mkHttpResponse 400 "{}"))
                            Just cr -> do
                                cnt <- readIORef createdCountRef
                                hitQuota <- readIORef quotaOnSecondRef
                                if hitQuota && cnt >= 1
                                    then pure (Right (mkHttpResponse 403 (encodeStrict (mkApiError ErrForbidden "Document quota reached" Nothing))))
                                    else do
                                        let nextN :: Int
                                            nextN = cnt + 1
                                        writeIORef createdCountRef nextN
                                        modifyIORef' postedReqsRef (<> [cr])
                                        did <- expectRight (mkDocumentId ("doc-seq-" <> Txt.pack (show nextN)))
                                        let created :: Document
                                            created = Document
                                                { summary = DocumentSummary
                                                    { id        = did
                                                    , title     = cr.title
                                                    , format    = cr.format
                                                    , folder    = cr.folder
                                                    , tags      = cr.tags
                                                    , lifecycle = DocActive cr.isPinned
                                                    , revision  = initialRevisionNumber
                                                    , createdAt = sampleLaterUtcTime
                                                    , updatedAt = sampleLaterUtcTime
                                                    }
                                                , body = cr.body
                                                }
                                        pure (Right (mkHttpResponse 201 (encodeStrict created)))
                    _ -> pure (Left ("unexpected req: " <> req.url))

            (baseEnv, _, _, _, _, _) <- mkFullMockClientEnv apiHandler (pure (Right [])) (pure FilePickCancelled)
            let env :: ClientEnv
                env = baseEnv
                    { fileTransfer = baseEnv.fileTransfer
                        { readImportSessionFile = \ h idx -> pure $ case (h.unWrap, idx) of
                            (7, 0) -> FilePickSelected (ImportedFile "first.md" "---\ntitle: \"一作目\"\nis_pinned: true\n---\n\n本文1")
                            (7, 1) -> FilePickSelected (ImportedFile "second.txt" "本文2")
                            (7, 2) -> FilePickSelected (ImportedFile "third.md" "本文3")
                            _      -> FilePickError (ImportReadFailed "unexpected")
                        , abortImportSession    = \ h -> modifyIORef' abortedSessRef (<> [h])
                        }
                    }

            -- 1. Toggle Frontmatter ON, drop dirty-guarded session -> Cancel aborts session handle
            let stDirty :: ClientState
                stDirty = mapActiveEditor (\ ed -> ed { bodyDirty = True })
                    $ withEditorDocAndDraft existingDoc (withDraftBody (DocumentBody "unsaved edit") (draftFromDocument existingDoc)) authBase
            (stWithFm, _) <- runActionQueue env [BackupZipAct ToggleImportParseFrontmatter] stDirty
            wsWithFm <- expectWorkspace stWithFm
            wsWithFm.transfer.importParseFrontmatter `shouldBe` True
            (stPendingDrop, _) <- runActionQueue env [BackupZipAct (FileDropped (FileDropTextPick (FilePickSession (mkJsHandle 7) ["first.md", "second.txt", "third.md"]) ["skip.png"]))] stWithFm
            pendingNavigationMaybe stPendingDrop `shouldBe` Just (NavDropImport (FilePickSession (mkJsHandle 7) ["first.md", "second.txt", "third.md"]) ["skip.png"])
            (stCancelledDrop, _) <- runActionQueue env [DocumentsAct CancelPendingNavigation] stPendingDrop
            pendingNavigationMaybe stCancelledDrop `shouldBe` Nothing
            aborted1 <- readIORef abortedSessRef
            aborted1 `shouldBe` [mkJsHandle 7]

            -- 1b. ConfirmSaveAndNavigate with NavDropImport (FilePickSession) online must NOT abort handle before executing import!
            writeIORef abortedSessRef []
            writeIORef createdCountRef 0
            writeIORef postedReqsRef []
            writeIORef quotaOnSecondRef False
            let envSaveDrop :: ClientEnv
                envSaveDrop = env
                    { fileTransfer = env.fileTransfer
                        { readImportSessionFile = \ h idx -> do
                            abortedSoFar <- readIORef abortedSessRef
                            if h `elem` abortedSoFar
                                then pure (FilePickError (ImportReadFailed "session already aborted!"))
                                else pure $ case (h.unWrap, idx) of
                                    (17, 0) -> FilePickSelected (ImportedFile "saved-first.md" "Saved Drop 1")
                                    (17, 1) -> FilePickSelected (ImportedFile "saved-second.txt" "Saved Drop 2")
                                    _       -> FilePickError (ImportReadFailed "unexpected")
                        }
                    }
            (stAfterSaveAndDrop, _) <- runActionQueue envSaveDrop
                [ BackupZipAct (FileDropped (FileDropTextPick (FilePickSession (mkJsHandle 17) ["saved-first.md", "saved-second.txt"]) []))
                , DocumentsAct ConfirmSaveAndNavigate
                ]
                stDirty
            wsAfterSaveAndDrop <- expectWorkspace stAfterSaveAndDrop
            wsAfterSaveAndDrop.list.isImportingDocument `shouldBe` False
            stAfterSaveAndDrop.device.lastError `shouldBe` Nothing
            postedAfterSaveDrop <- readIORef postedReqsRef
            length postedAfterSaveDrop `shouldBe` 2
            abortedAfterSaveDrop <- readIORef abortedSessRef
            abortedAfterSaveDrop `shouldBe` [mkJsHandle 17]

            -- 1c. ConfirmDiscardNavigation with NavDropImport runs drop import cleanly
            writeIORef abortedSessRef []
            writeIORef createdCountRef 0
            writeIORef postedReqsRef []
            (stAfterDiscardDrop, _) <- runActionQueue envSaveDrop
                [ BackupZipAct (FileDropped (FileDropTextPick (FilePickSession (mkJsHandle 17) ["saved-first.md", "saved-second.txt"]) []))
                , DocumentsAct ConfirmDiscardNavigation
                ]
                stDirty
            wsAfterDiscardDrop <- expectWorkspace stAfterDiscardDrop
            wsAfterDiscardDrop.list.isImportingDocument `shouldBe` False
            stAfterDiscardDrop.device.lastError `shouldBe` Nothing
            postedAfterDiscard <- readIORef postedReqsRef
            length postedAfterDiscard `shouldBe` 2

            -- 1d. Offline sequential multi-file import persists local docs via MultiImportOfflineItemSaved
            writeIORef abortedSessRef []
            let stOfflineAuth :: ClientState
                stOfflineAuth = withDev (\ d -> d { networkStatus = NetworkOffline }) authBase
            (stOfflineMulti, _) <- runActionQueue envSaveDrop
                [ BackupZipAct (FileDropped (FileDropTextPick (FilePickSession (mkJsHandle 17) ["saved-first.md", "saved-second.txt"]) [])) ]
                stOfflineAuth
            wsOfflineMulti <- expectWorkspace stOfflineMulti
            wsOfflineMulti.list.isImportingDocument `shouldBe` False
            stOfflineMulti.device.lastError `shouldBe` Nothing
            Map.size wsOfflineMulti.sync.pendingSaves `shouldBe` 2
            abortedOfflineMulti <- readIORef abortedSessRef
            abortedOfflineMulti `shouldBe` [mkJsHandle 17]

            -- 2. Clean workspace + quota early-stop on 2nd file: 1st doc created with Frontmatter restored, 3rd file never read, handle aborted
            writeIORef abortedSessRef []
            writeIORef createdCountRef 0
            writeIORef postedReqsRef []
            writeIORef quotaOnSecondRef True
            (stQuotaStopped, _) <- runActionQueue env
                [ BackupZipAct ToggleImportParseFrontmatter
                , BackupZipAct (FileDropped (FileDropTextPick (FilePickSession (mkJsHandle 7) ["first.md", "second.txt", "third.md"]) []))
                ]
                authBase
            wsQuotaStopped <- expectWorkspace stQuotaStopped
            wsQuotaStopped.list.isImportingDocument `shouldBe` False
            stQuotaStopped.device.lastError `shouldBe` Just jaMessages.backupZipUi.noticeMultiImportQuotaStopped
            reqs <- readIORef postedReqsRef
            length reqs `shouldBe` 1
            case reqs of
                (r1 : _) -> do
                    toText r1.title `shouldBe` "一作目"
                    r1.isPinned `shouldBe` True
                    toText r1.body `shouldBe` "本文1"
                [] -> expectationFailure "expected first doc created"
            aborted2 <- readIORef abortedSessRef
            aborted2 `shouldBe` [mkJsHandle 7]

            -- 3. Unsupported & mixed backup drops report clear errors
            (stUnsup, _) <- runActionQueue env [BackupZipAct (FileDropped (FileDropUnsupported ["photo.png"]))] authBase
            stUnsup.device.lastError `shouldSatisfy` maybe False (Txt.isInfixOf "photo.png")
            (stMixed, _) <- runActionQueue env [BackupZipAct (FileDropped (FileDropMixedBackup ["a.zip", "b.md"]))] authBase
            stMixed.device.lastError `shouldBe` Just jaMessages.backupZipUi.errDropMixedBackup

            -- 4. Mid-flight CancelMultiImport stops cleanly and aborts handle
            writeIORef abortedSessRef []
            let stMidImport :: ClientState
                stMidImport = withWs
                    (\ ws -> ws
                        { list     = ws.list { isImportingDocument = True }
                        , transfer = ws.transfer
                            { multiImport = MultiImportState
                            { multiImportSeq        = mkReqSeq 3
                            , multiImportHandle     = Just (mkJsHandle 88)
                            , multiImportProgress   = Just (1, 5)
                            , multiImportLiveCounts = (1, 0)
                            , multiImportLastDoc    = Just existingDoc
                            , multiImportErrorsRev  = []
                            }
                            }
                        })
                    authBase
            (stAfterCancelMulti, _) <- runActionQueue env [BackupZipAct CancelMultiImport] stMidImport
            wsAfterCancelMulti <- expectWorkspace stAfterCancelMulti
            wsAfterCancelMulti.list.isImportingDocument `shouldBe` False
            wsAfterCancelMulti.transfer.multiImport.multiImportHandle `shouldBe` Nothing
            aborted3 <- readIORef abortedSessRef
            aborted3 `shouldBe` [mkJsHandle 88]

    describe "M77 Phase 3 (RF-API-04): batch-fetch chunking, truncated_ids requeue, missing_ids skip, and 404 fallback" $ do
        it "requeues truncated_ids, skips missing_ids, and falls back to single GET on 404 during ZIP export" $ do
            authBase <- mkAuthenticatedState
            docA <- mkSampleDocument "doc-bf-a" "文書A"
            docB <- mkSampleDocument "doc-bf-b" "文書B"
            docC <- mkSampleDocument "doc-bf-c" "文書C"

            zipEntriesRef <- newIORef ([] :: [ZipEntrySpec])
            batchCallCountRef <- newIORef (0 :: Int)
            fallbackModeRef <- newIORef False

            let apiHandler :: HttpRequest -> IO (Either Text HttpResponse)
                apiHandler req = case (req.method, req.url) of
                    (MethodGet, url)
                        | Txt.isInfixOf "/api/documents/doc-bf-a" url -> pure (Right (mkHttpResponse 200 (encodeStrict docA)))
                        | Txt.isInfixOf "/api/documents/doc-bf-b" url -> pure (Right (mkHttpResponse 200 (encodeStrict docB)))
                        | Txt.isInfixOf "/api/documents/doc-bf-c" url -> pure (Right (mkHttpResponse 200 (encodeStrict docC)))
                        | Txt.isInfixOf "/api/documents" url ->
                            pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [toDocumentSummary docA, toDocumentSummary docB, toDocumentSummary docC] 3))))
                        | otherwise ->
                            pure (Right (mkHttpResponse 200 "{}"))
                    (MethodPost, url) | Txt.isSuffixOf "/api/documents/batch-fetch" url -> do
                        cnt <- readIORef batchCallCountRef
                        writeIORef batchCallCountRef (cnt + 1)
                        is404 <- readIORef fallbackModeRef
                        if is404
                            then pure (Right (mkHttpResponse 404 (encodeStrict (mkApiError ErrNotFound "not found" Nothing))))
                            else
                                -- First batch returns docA, reports docB missing, and defers docC in truncated_ids
                                if cnt == 0
                                    then pure (Right (mkHttpResponse 200 (encodeStrict (BatchFetchDocumentsResponse [docA] [docB.id] [docC.id]))))
                                    else pure (Right (mkHttpResponse 200 (encodeStrict (BatchFetchDocumentsResponse [docC] [] []))))
                    _ ->
                        pure (Right (mkHttpResponse 200 "{}"))

            (baseEnv, _, _, _, _, _) <- mkFullMockClientEnv apiHandler (pure (Right [])) (pure FilePickCancelled)
            let env :: ClientEnv
                env = baseEnv
                    { fileTransfer = baseEnv.fileTransfer
                        { beginZipExport       = \ _ -> pure (Right (mkJsHandle 55))
                        , appendZipExportEntry = \ _ entry -> modifyIORef' zipEntriesRef (<> [entry]) >> pure (Right ())
                        , finishZipExport      = \ _ -> pure (Right ())
                        , abortZipExport       = \ _ -> pure ()
                        }
                    }

            -- 1. Batch-fetch returns docA + truncates docC + skips missing docB -> follow-up batch fetches docC
            (stDone, _) <- runActionQueue env [BackupZipAct RequestZipExport] authBase
            wsDone <- expectWorkspace stDone
            wsDone.transfer.backupZip.isZipExporting `shouldBe` False
            wsDone.transfer.backupZip.zipExportError `shouldBe` Nothing
            readIORef batchCallCountRef `shouldReturn` 2
            entries1 <- readIORef zipEntriesRef
            length entries1 `shouldBe` 2

            -- 2. Legacy 404 on batch-fetch seamlessly falls back to single GET /api/documents/{id} without retrying batch-fetch per doc
            writeIORef zipEntriesRef []
            writeIORef batchCallCountRef 0
            writeIORef fallbackModeRef True
            (stFallback, _) <- runActionQueue env [BackupZipAct RequestZipExport] authBase
            wsFallback <- expectWorkspace stFallback
            wsFallback.transfer.backupZip.isZipExporting `shouldBe` False
            wsFallback.transfer.backupZip.zipExportError `shouldBe` Nothing
            readIORef batchCallCountRef `shouldReturn` 1
            entries2 <- readIORef zipEntriesRef
            length entries2 `shouldBe` 3

    describe "M79 Phase 1 (RF-CLH-05 / RF-CLH-09): ActiveBatchJob lifecycle and ModeOffline export completion" $ do
        it "completes offline bulk JSON and ZIP exports under ModeOffline via guardProfileAuthResponse and clears activeBatchJob" $ do
            docA <- mkSampleDocument "doc-off-exp-a" "Offline Export A"
            session <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
            let offlineBase :: ClientState
                offlineBase = withEditorDoc docA
                    $ withDev (\ d -> d { networkStatus = NetworkOffline })
                    $ withWs (\ ws -> ws { list = ws.list { documentSummaries = [toDocumentSummary docA] } })
                        (mkOfflineStateFor session.user)
                cachedDocA :: CachedDocument
                cachedDocA = CachedDocument session.user.id docA sampleUtcTime
                cachedSumA :: CachedDocumentSummary
                cachedSumA = CachedDocumentSummary session.user.id (toDocumentSummary docA) sampleUtcTime

            bulkAppendedRef <- newIORef (0 :: Int)
            zipAppendedRef <- newIORef (0 :: Int)
            (baseEnv, _, _, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 500 "{}")))
                (pure (Right []))
                (pure FilePickCancelled)
            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = baseEnv.offlineStore
                        { listCachedDocumentSummaries = \ _ -> pure (Right [cachedSumA])
                        , listCachedDocuments         = \ _ -> pure (Right [cachedDocA])
                        , getCachedDocument           = \ _ did -> pure (Right (if did == docA.id then Just cachedDocA else Nothing))
                        }
                    , fileTransfer = baseEnv.fileTransfer
                        { beginBulkExport                  = \ _ -> pure (Right (mkJsHandle 71))
                        , beginBulkExportWithOptions       = \ _ _ _ -> pure (Right (mkJsHandle 71))
                        , appendBulkExportDoc              = \ _ _ -> modifyIORef' bulkAppendedRef (+ 1) >> pure (Right ())
                        , appendBulkExportDocWithRevisions = \ _ _ _ -> modifyIORef' bulkAppendedRef (+ 1) >> pure (Right ())
                        , finishBulkExport                 = \ _ _ -> pure (Right ())
                        , abortBulkExport                  = \ _ -> pure ()
                        , beginZipExport                   = \ _ -> pure (Right (mkJsHandle 72))
                        , appendZipExportEntry             = \ _ _ -> modifyIORef' zipAppendedRef (+ 1) >> pure (Right ())
                        , finishZipExport                  = \ _ -> pure (Right ())
                        , abortZipExport                   = \ _ -> pure ()
                        }
                    }

            -- 1. Offline bulk JSON export finishes under ModeOffline and clears activeBatchJob
            (stAfterBulk, _) <- runActionQueue env [BackupZipAct RequestBulkExport] offlineBase
            wsAfterBulk <- expectWorkspace stAfterBulk
            wsAfterBulk.transfer.bulkExport.isBulkExporting `shouldBe` False
            stAfterBulk.device.lastError `shouldBe` Nothing
            wsAfterBulk.transfer.activeBatchJob `shouldBe` Nothing
            readIORef bulkAppendedRef `shouldReturn` 1

            -- 2. Offline ZIP export finishes under ModeOffline and clears activeBatchJob
            (stAfterZip, _) <- runActionQueue env [BackupZipAct RequestZipExport] offlineBase
            wsAfterZip <- expectWorkspace stAfterZip
            wsAfterZip.transfer.backupZip.isZipExporting `shouldBe` False
            wsAfterZip.transfer.backupZip.zipExportError `shouldBe` Nothing
            wsAfterZip.transfer.activeBatchJob `shouldBe` Nothing
            readIORef zipAppendedRef `shouldReturn` 1

        it "enforces mutual exclusion across shared activeBatchJob without clobbering in-flight jobs or leaking handles" $ do
            authBase <- mkAuthenticatedState
            abortedImportRef <- newIORef ([] :: [JsHandle ImportSessionTag])
            (baseEnv, _, _, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
                (pure (Right []))
                (pure FilePickCancelled)
            let env :: ClientEnv
                env = baseEnv
                    { fileTransfer = baseEnv.fileTransfer
                        { abortImportSession = \ h -> modifyIORef' abortedImportRef (<> [h])
                        }
                    }
                inFlightZipState :: ClientState
                inFlightZipState = withWs
                    (\ ws -> ws
                        { transfer = ws.transfer
                            { backupZip = ws.transfer.backupZip
                            { isZipExporting = True
                            , zipExportSeq   = mkReqSeq 9
                            }
                            }
                        })
                    authBase
            -- Attempting to start bulk JSON export, trash empty, or multi-file import session while ZIP export is active is rejected
            (stAfterBulkAttempt, _) <- runUpdateStep env (BackupZipAct RequestBulkExport) inFlightZipState
            wsAfterBulkAttempt <- expectWorkspace stAfterBulkAttempt
            wsAfterBulkAttempt.transfer.bulkExport.isBulkExporting `shouldBe` False
            wsAfterBulkAttempt.transfer.backupZip.isZipExporting `shouldBe` True

            (stAfterTrashAttempt, _) <- runUpdateStep env (DocumentsAct ConfirmEmptyTrash) inFlightZipState
            wsAfterTrashAttempt <- expectWorkspace stAfterTrashAttempt
            wsAfterTrashAttempt.transfer.bulkTrash.isBulkTrashMutating `shouldBe` False
            wsAfterTrashAttempt.transfer.backupZip.isZipExporting `shouldBe` True

            (stAfterSessionAttempt, _) <- runUpdateStep env (BackupZipAct (ImportFilePicked (FilePickSession (mkJsHandle 99) ["a.md"]))) inFlightZipState
            wsAfterSessionAttempt <- expectWorkspace stAfterSessionAttempt
            wsAfterSessionAttempt.list.isImportingDocument `shouldBe` False
            wsAfterSessionAttempt.transfer.backupZip.isZipExporting `shouldBe` True
            readIORef abortedImportRef `shouldReturn` [mkJsHandle 99]

            -- Single-file / multi-file FilePickSelected & DropImportConfirmed also obey hasActiveBatchJob and clear pendingImportDiscardDocId
            docDummy <- mkSampleDocument "doc-discard-guard" "Discard Guard"
            let sampleImported :: ImportedFile
                sampleImported = ImportedFile { fileName = "note.md", content = "# hello" }
                inFlightWithDiscard :: ClientState
                inFlightWithDiscard = withWs (\ ws -> ws { ui = ws.ui { pendingImportDiscardDocId = Just docDummy.id } }) inFlightZipState
            (stAfterSingleAttempt, _) <- runUpdateStep env (BackupZipAct (ImportFilePicked (FilePickSelected sampleImported))) inFlightWithDiscard
            wsAfterSingleAttempt <- expectWorkspace stAfterSingleAttempt
            wsAfterSingleAttempt.list.isImportingDocument `shouldBe` False
            wsAfterSingleAttempt.transfer.backupZip.isZipExporting `shouldBe` True
            wsAfterSingleAttempt.ui.pendingImportDiscardDocId `shouldBe` Nothing
            (stAfterMultiDropAttempt, _) <- runUpdateStep env (BackupZipAct (DropImportConfirmed (FilePickSelectedMany [sampleImported] []) [])) inFlightWithDiscard
            wsAfterMultiDropAttempt <- expectWorkspace stAfterMultiDropAttempt
            wsAfterMultiDropAttempt.list.isImportingDocument `shouldBe` False
            wsAfterMultiDropAttempt.transfer.backupZip.isZipExporting `shouldBe` True
            wsAfterMultiDropAttempt.ui.pendingImportDiscardDocId `shouldBe` Nothing

        it "paginates multi-page next_cursor (without offset=) across all 4 BackupExport paginators (bulk JSON docs/revisions, ZIP docs, and restore existing scan)" $ do
            authBase <- mkAuthenticatedState
            doc1 <- mkSampleDocument "doc-mp-1" "Multi Page 1"
            doc2 <- mkSampleDocument "doc-mp-2" "Multi Page 2"
            curDoc2 <- expectRight (mkListCursor "cur_mp_doc_p2")
            curRev2 <- expectRight (mkListCursor "cur_mp_rev_p2")
            revId1 <- expectRight (mkRevisionId "rev-mp-1")
            revId2 <- expectRight (mkRevisionId "rev-mp-2")
            revHash <- expectRight (mkContentHash (Txt.replicate 64 "a"))
            let rev2Num = nextRevisionNumber initialRevisionNumber
                revSum1 :: RevisionSummary
                revSum1 = RevisionSummary
                    { id               = revId1
                    , documentId       = doc1.id
                    , revision         = initialRevisionNumber
                    , parentRevisionId = Nothing
                    , title            = doc1.title
                    , format           = FormatMarkdown
                    , contentHash      = revHash
                    , createdAt        = sampleUtcTime
                    , note             = Nothing
                    , snapshotLabel    = Nothing
                    , addedLines       = zeroNonNegativeInt
                    , removedLines     = zeroNonNegativeInt
                    }
                revSum2 :: RevisionSummary
                revSum2 = revSum1
                    { id               = revId2
                    , revision         = rev2Num
                    , parentRevisionId = Just revId1
                    , createdAt        = sampleLaterUtcTime
                    }
                revDet1 :: RevisionDetail
                revDet1 = RevisionDetail { summary = revSum1, body = DocumentBody "v1", diff = emptyUnifiedDiff }
                revDet2 :: RevisionDetail
                revDet2 = RevisionDetail { summary = revSum2, body = DocumentBody "v2", diff = emptyUnifiedDiff }
                docPage1 :: DocumentListResponse
                docPage1 = DocumentListResponse
                    { documents     = [toDocumentSummary doc1]
                    , total         = clampNonNegativeInt 2
                    , searchMatches = Map.empty
                    , nextCursor    = Just curDoc2
                    }
                docPage2 :: DocumentListResponse
                docPage2 = DocumentListResponse
                    { documents     = [toDocumentSummary doc2]
                    , total         = clampNonNegativeInt 2
                    , searchMatches = Map.empty
                    , nextCursor    = Nothing
                    }
                revPage1 :: RevisionListResponse
                revPage1 = RevisionListResponse
                    { revisions  = [revSum2]
                    , total      = clampNonNegativeInt 2
                    , nextCursor = Just curRev2
                    }
                revPage2 :: RevisionListResponse
                revPage2 = RevisionListResponse
                    { revisions  = [revSum1]
                    , total      = clampNonNegativeInt 2
                    , nextCursor = Nothing
                    }
            seenUrlsRef <- newIORef ([] :: [Text])
            bulkAppendedRef <- newIORef ([] :: [(DocumentId, Maybe Int)])
            zipAppendedRef <- newIORef ([] :: [Text])
            let apiHandler :: HttpRequest -> IO (Either Text HttpResponse)
                apiHandler req = do
                    modifyIORef' seenUrlsRef (\ xs -> xs <> [req.url])
                    case req.method of
                        MethodGet
                            | "/api/documents?" `Txt.isPrefixOf` req.url ->
                                if "cursor=cur_mp_doc_p2" `Txt.isInfixOf` req.url
                                    then pure (Right (mkHttpResponse 200 (encodeStrict docPage2)))
                                    else pure (Right (mkHttpResponse 200 (encodeStrict docPage1)))
                            | "/api/documents/doc-mp-1/revisions?" `Txt.isPrefixOf` req.url ->
                                if "cursor=cur_mp_rev_p2" `Txt.isInfixOf` req.url
                                    then pure (Right (mkHttpResponse 200 (encodeStrict revPage2)))
                                    else pure (Right (mkHttpResponse 200 (encodeStrict revPage1)))
                            | "/api/documents/doc-mp-2/revisions?" `Txt.isPrefixOf` req.url ->
                                pure (Right (mkHttpResponse 200 (encodeStrict (RevisionListResponse [] zeroNonNegativeInt Nothing))))
                            | req.url == "/api/documents/doc-mp-1/revisions/1" ->
                                pure (Right (mkHttpResponse 200 (encodeStrict revDet1)))
                            | req.url == "/api/documents/doc-mp-1/revisions/2" ->
                                pure (Right (mkHttpResponse 200 (encodeStrict revDet2)))
                            | req.url == "/api/documents/doc-mp-1" ->
                                pure (Right (mkHttpResponse 200 (encodeStrict doc1)))
                            | req.url == "/api/documents/doc-mp-2" ->
                                pure (Right (mkHttpResponse 200 (encodeStrict doc2)))
                            | otherwise ->
                                pure (Left ("unexpected GET: " <> req.url))
                        MethodPost
                            | req.url == "/api/documents/batch-fetch" ->
                                pure (Right (mkHttpResponse 200 (encodeStrict (BatchFetchDocumentsResponse [doc1, doc2] [] []))))
                        _ -> pure (Left ("unexpected request: " <> req.url))
            (baseEnv, _, _, _, _, _) <- mkFullMockClientEnv apiHandler (pure (Right [])) (pure FilePickCancelled)
            let env :: ClientEnv
                env = baseEnv
                    { fileTransfer = baseEnv.fileTransfer
                        { beginBulkExport                  = \ _ -> pure (Right (mkJsHandle 81))
                        , beginBulkExportWithOptions       = \ _ _ _ -> pure (Right (mkJsHandle 81))
                        , appendBulkExportDoc              = \ _ d -> modifyIORef' bulkAppendedRef (\ xs -> xs <> [(d.id, Nothing)]) >> pure (Right ())
                        , appendBulkExportDocWithRevisions = \ _ d mRevs -> modifyIORef' bulkAppendedRef (\ xs -> xs <> [(d.id, fmap length mRevs)]) >> pure (Right ())
                        , finishBulkExport                 = \ _ _ -> pure (Right ())
                        , abortBulkExport                  = \ _ -> pure ()
                        , beginZipExport                   = \ _ -> pure (Right (mkJsHandle 82))
                        , appendZipExportEntry             = \ _ entry -> modifyIORef' zipAppendedRef (\ xs -> xs <> [entry.entryPath]) >> pure (Right ())
                        , finishZipExport                  = \ _ -> pure (Right ())
                        , abortZipExport                   = \ _ -> pure ()
                        }
                    }

            -- 1. OpenBackupZipModal with a loaded bundle -> BackupRestoreExistingPageLoaded (2 pages via cursor, no offset)
            parsedSampleBundle <- expectRight (parseBackupBundleJson (buildBulkExportSpec sampleUtcTime [doc1]).content)
            let stWithBundle :: ClientState
                stWithBundle = withWs
                    (\ ws -> ws { transfer = ws.transfer { backupZip = ws.transfer.backupZip { parsedBundle = Just parsedSampleBundle } } })
                    authBase
            (stModal, _) <- runActionQueue env [BackupZipAct OpenBackupZipModal] stWithBundle
            wsModal <- expectWorkspace stModal
            fmap (map (.id)) wsModal.transfer.backupZip.existingSummaries `shouldBe` Just [doc1.id, doc2.id]
            restoreUrls <- readIORef seenUrlsRef
            restoreUrls `shouldBe`
                [ "/api/documents?limit=100"
                , "/api/documents?limit=100&cursor=cur_mp_doc_p2"
                ]
            any (Txt.isInfixOf "offset=") restoreUrls `shouldBe` False

            -- 2. RequestBulkExport with backupIncludeRevisions=True -> BulkExportPageLoaded (2 doc pages) + BulkExportDocRevisionsLoaded (2 rev pages)
            writeIORef seenUrlsRef []
            (stBulkDone, _) <- runActionQueue env [BackupZipAct ToggleBackupIncludeRevisions, BackupZipAct RequestBulkExport] stModal
            wsBulkDone <- expectWorkspace stBulkDone
            wsBulkDone.transfer.bulkExport.isBulkExporting `shouldBe` False
            stBulkDone.device.lastError `shouldBe` Nothing
            bulkUrls <- readIORef seenUrlsRef
            filter ("/api/documents?" `Txt.isPrefixOf`) bulkUrls `shouldBe`
                [ "/api/documents?limit=100"
                , "/api/documents?limit=100&cursor=cur_mp_doc_p2"
                ]
            filter ("/api/documents/doc-mp-1/revisions?" `Txt.isPrefixOf`) bulkUrls `shouldBe`
                [ "/api/documents/doc-mp-1/revisions?limit=100"
                , "/api/documents/doc-mp-1/revisions?limit=100&cursor=cur_mp_rev_p2"
                ]
            any (Txt.isInfixOf "offset=") bulkUrls `shouldBe` False
            readIORef bulkAppendedRef `shouldReturn` [(doc1.id, Just 2), (doc2.id, Just 0)]

            -- 3. RequestZipExport -> ZipExportPageLoaded (2 doc pages via cursor, no offset)
            writeIORef seenUrlsRef []
            (stZipDone, _) <- runActionQueue env [BackupZipAct RequestZipExport] stModal
            wsZipDone <- expectWorkspace stZipDone
            wsZipDone.transfer.backupZip.isZipExporting `shouldBe` False
            wsZipDone.transfer.backupZip.zipExportError `shouldBe` Nothing
            zipUrls <- readIORef seenUrlsRef
            filter ("/api/documents?" `Txt.isPrefixOf`) zipUrls `shouldBe`
                [ "/api/documents?limit=100"
                , "/api/documents?limit=100&cursor=cur_mp_doc_p2"
                ]
            any (Txt.isInfixOf "offset=") zipUrls `shouldBe` False
            readIORef zipAppendedRef `shouldReturn` ["Multi Page 1.md", "Multi Page 2.md"]

