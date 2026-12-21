{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | ユーザー設定・カーソル同期・Myers エンジン・表示/マクロ/拡張キー・境界数値・共通ユーティリティの仕様テスト。
module PreferencesMacroSpec
    ( spec
    ) where

import qualified Data.Aeson                 as Aeson
import           Data.Either                (fromRight, isLeft)
import qualified Data.Map.Strict            as Map
import           Data.Maybe                 (isJust)
import qualified Data.Set                   as Set
import           Data.Text                  (Text)
import qualified Data.Text                  as Txt
import           Data.Time.Calendar         (fromGregorian)
import           Data.Time.Clock            (UTCTime(..), secondsToDiffTime)
import           TamaTsuzura.Common.Api
    ( ApiError(..)
    , ApiErrorCode(..)
    , ApiErrorReason(..)
    , BatchFetchDocumentsRequest(..)
    , BatchFetchDocumentsResponse(..)
    , DocumentBatchAction(..)
    , DocumentBatchRequest(..)
    , DocumentBatchResponse(..)
    , DocumentListResponse(..)
    , DocumentSortOrder(..)
    , FolderFilter(..)
    , FolderListResponse(..)
    , HealthStatus(..)
    , SearchQuery
    , TagFilter(..)
    , TagFilterMode(..)
    , TagListResponse(..)
    , UpdateDocumentRequest(..)
    , defaultCreateDocumentRequest
    , emptySystemVersionInfo
    , healthOk
    , isDescendantFolderPath
    , mkApiError
    , mkApiErrorWithReason
    , mkSearchQuery
    , mkListCursor
    , mkSimpleFolderListResponse
    , mkSimpleTagListResponse
    , validationErrorToApiError
    )
import           TamaTsuzura.Common.Auth
    ( AuthSessionResponse(..)
    , StorageUsageResponse(..)
    , UserProfile(..)
    , mkCsrfToken
    , mkDisplayName
    , mkUserId
    , mkUsername
    )
import           TamaTsuzura.Common.Diff    (UnifiedDiff(..))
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
import           TamaTsuzura.Common.DocLink (BacklinkItem(..), BacklinksResponse(..))
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentFormat(..)
    , DocumentId
    , DocumentLifecycle(..)
    , DocumentSummary(..)
    , emptyTagSet
    , initialRevisionNumber
    , isFolderPrefixOf
    , lifecycleFromFlags
    , mkDocumentBody
    , mkDocumentId
    , mkDocumentTitle
    , mkFolderPath
    , mkTagSetFromTexts
    , tagSetToList
    , toDocumentSummary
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
import           TamaTsuzura.Common.Merge   (splitLinesPreserveNewlines)
import           TamaTsuzura.Common.Myers
    ( MyersConfig(..)
    , MyersEdit(..)
    , computeMyersDiffFallback
    , computeMyersDiffStrict
    , defaultLineMyersConfig
    , normalizeMyersBlocks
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
import           TamaTsuzura.Common.Revision
    ( RevisionCompareResponse(..)
    , RevisionDetail(..)
    , RevisionListResponse(..)
    , RevisionSummary(..)
    , defaultRestoreRevisionRequest
    , mkContentHash
    , mkRevisionId
    )
import           TamaTsuzura.Common.Search
    ( SearchMatchInfo(..)
    , mkSearchTerm
    , searchTermNormalized
    , searchTermRaw
    )
import           TamaTsuzura.Common.Share
    ( DocumentShareInfo(..)
    , DocumentShareStatusResponse(..)
    , PublicSharedDocument(..)
    , PublicSharedDocumentResponse(..)
    , SharePasscodeUpdate(..)
    , UnlockSharedDocumentRequest(..)
    , UpsertDocumentShareRequest(..)
    , mkSharePasscode
    , mkShareToken
    )
import           TamaTsuzura.Common.Template
    ( DocumentTemplate(..)
    , TemplateListResponse(..)
    , UpsertTemplateRequest(..)
    , mkTemplateBody
    , mkTemplateId
    , mkTemplateName
    , mkTemplateTitlePattern
    )
import           TamaTsuzura.Common.ToText  (ToText(..))
import           TamaTsuzura.Common.Util
    ( dedupByPreserveOrder
    , dedupPreserveOrder
    , isUrlSafeAsciiChar
    , showInt
    )
import           TamaTsuzura.Common.Validation
    ( AuthValidationError(..)
    , PreferencesValidationError(..)
    , ValidationError(..)
    , maxTrashRetentionDays
    , minTrashRetentionDays
    , validationErrorField
    )
import           Test.Hspec
    ( Expectation
    , Spec
    , describe
    , expectationFailure
    , it
    , shouldBe
    , shouldSatisfy
    )
import           Test.QuickCheck
    ( Gen
    , arbitrary
    , elements
    , forAll
    , listOf
    , listOf1
    , oneof
    , sublistOf
    )

-- | ユーザー設定・マクロ・Myers・JSON 整合・境界数値・共通ユーティリティの仕様スイート。
spec :: Spec
spec = do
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
                    { id           = "ss-novels"
                    , name         = "執筆中の小説"
                    , query        = sqM54
                    , tagFilter    = TagFilterTags tsM54 TagModeAnd
                    , folderFilter = FolderFilterPath fpM54 True
                    , format       = Just FormatMarkdown
                    , pinned       = True
                    , sort         = Just SortUpdatedDesc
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
                Left vErr -> do
                    let err = validationErrorToApiError vErr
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
                Left vErr -> do
                    let err = validationErrorToApiError vErr
                    err.code `shouldBe` ErrPayloadTooLarge
                    err.reason `shouldBe` Just ReasonPayloadTooLarge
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
                            { id           = sid
                            , name         = nm
                            , query        = q
                            , tagFilter    = TagFilterAll
                            , folderFilter = FolderFilterAll
                            , format       = Nothing
                            , pinned       = pin
                            , sort         = Nothing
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
                Left vErr -> do
                    let err = validationErrorToApiError vErr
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
                    { id           = "ss-1"
                    , name         = "保存"
                    , query        = sq
                    , tagFilter    = TagFilterTags ts TagModeAnd
                    , folderFilter = FolderFilterPath fp True
                    , format       = Just FormatMarkdown
                    , pinned       = True
                    , sort         = Just SortUpdatedDesc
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

            Right sampleCur <- pure (mkListCursor "eyJ2IjoxLCJrIjoiZG9jIn0")
            checkEncodingEq doc
            checkEncodingEq (toDocumentSummary doc)
            checkEncodingEq (DocumentListResponse [toDocumentSummary doc] (clampNonNegativeInt 1) (Map.singleton docId (SearchMatchInfo "hit" onePositiveInt (Just onePositiveInt))) (Just sampleCur))
            checkEncodingEq (DocumentListResponse [] zeroNonNegativeInt Map.empty Nothing)
            checkEncodingEq (SearchMatchInfo "hit" onePositiveInt Nothing)
            checkEncodingEq (mkApiError ErrValidation "invalid" (Just "title"))
            checkEncodingEq (mkApiError ErrNotFound "not found" Nothing)
            checkEncodingEq (mkApiErrorWithReason ErrConflict ReasonDocumentInTrash "in trash" (Just "deleted_at"))
            checkEncodingEq (BatchFetchDocumentsRequest [docId])
            checkEncodingEq (BatchFetchDocumentsResponse [doc] [] [])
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
            checkEncodingEq (BacklinksResponse [BacklinkItem docId docTitle (Just fp) FormatMarkdown now "snip"] (clampNonNegativeInt 1) False)
            checkEncodingEq (BacklinksResponse [BacklinkItem docId docTitle (Just fp) FormatMarkdown now "snip"] (clampNonNegativeInt 1) True)
            checkEncodingEq (RevisionListResponse [revSummary] (clampNonNegativeInt 1) Nothing)
            checkEncodingEq (RevisionListResponse [revSummary] (clampNonNegativeInt 1) (Just sampleCur))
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

            -- validateUserPreferencesPayload returns structured PreferencesValError mapped identically to ApiError
            let tooManyExts :: UserPreferencesPayload
                tooManyExts = emptyUserPreferencesPayload
                    { enabledExtensions = [Txt.pack ("ext-" <> show i) | i <- [1 .. maxEnabledExtensionsCount + 1]]
                    }
            case validateUserPreferencesPayload tooManyExts of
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

    describe "M76 Phase 3 (RF-CMN-07): Common.Util helpers and folder descendant predicate" $ do
        it "formats integers, validates URL-safe ASCII characters, and deduplicates preserving first-occurrence order" $ do
            showInt 0 `shouldBe` "0"
            showInt (-42) `shouldBe` "-42"
            showInt 12345 `shouldBe` "12345"

            all isUrlSafeAsciiChar (['a' .. 'z'] <> ['A' .. 'Z'] <> ['0' .. '9'] <> ['-', '_']) `shouldBe` True
            any isUrlSafeAsciiChar ['/', ' ', '.', 'あ', '\0'] `shouldBe` False

            dedupPreserveOrder (["b", "a", "b", "c", "a"] :: [Text]) `shouldBe` ["b", "a", "c"]
            dedupPreserveOrder ([] :: [Int]) `shouldBe` []
            dedupByPreserveOrder fst [(1 :: Int, "first" :: Text), (2, "two"), (1, "dup"), (3, "three"), (2, "dup2")]
                `shouldBe` [(1, "first"), (2, "two"), (3, "three")]

        it "checks strict descendant folder paths consistently across Common.Document and Common.Api re-export" $ do
            case (mkFolderPath "novel", mkFolderPath "novel/arc1", mkFolderPath "novel2") of
                (Right parent, Right child, Right sibling) -> do
                    isDescendantFolderPath parent child `shouldBe` True
                    isDescendantFolderPath parent parent `shouldBe` False
                    isDescendantFolderPath parent sibling `shouldBe` False
                    isFolderPrefixOf parent parent `shouldBe` True
                    isFolderPrefixOf parent child `shouldBe` True
                    isFolderPrefixOf parent sibling `shouldBe` False
                other -> expectationFailure ("Expected valid folder paths, got: " <> show other)

    describe "M80 Phase 3 (RF-XCT-01): Display enum Show/ToText parity" $ do
        it "delegates Show to ToText for all 8 Display enums" $ do
            let checkShowMatchesToText :: (Show a, ToText a) => [a] -> Expectation
                checkShowMatchesToText =
                    mapM_ (\ v -> show v `shouldBe` Txt.unpack (toText v))
            checkShowMatchesToText ([minBound .. maxBound] :: [ThemeMode])
            checkShowMatchesToText ([minBound .. maxBound] :: [EditorFontSize])
            checkShowMatchesToText ([minBound .. maxBound] :: [EditorFontFamily])
            checkShowMatchesToText ([minBound .. maxBound] :: [EditorLineHeight])
            checkShowMatchesToText ([minBound .. maxBound] :: [EditorContentWidth])
            checkShowMatchesToText ([minBound .. maxBound] :: [PreviewWritingDirection])
            checkShowMatchesToText ([minBound .. maxBound] :: [UiLocale])
            checkShowMatchesToText ([minBound .. maxBound] :: [ResolvedLocale])
            show ThemeHighContrast `shouldBe` "high-contrast"
            show FontXLarge `shouldBe` "xlarge"
            show ResolvedLocaleJa `shouldBe` "ja"
