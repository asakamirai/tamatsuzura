{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE StandaloneDeriving    #-}

module TamaTsuzura.Client.Logic
    ( applyAuthSessionChecked
    , applyAuthSubmitted
    , applySessionExpired
    , ExtensionApplyResult(..)
    , applyExtensionCommand
    , applyExtensionCommandFull
    , runSaveHooksBeforeSave
    , applyDiagnosticQuickFixToBody
    , applyAllDiagnosticQuickFixesToBody
    , runExtensionCommandForMacroReplay
    , formatMacroReplayFinishNotice
    , applyHealthResult
    , applyDocumentsResult
    , applyMoreDocumentsResult
    , applyTagsResult
    , applyFoldersResult
    , applyDraftsLoaded
    , applyDraftStorageEvent
    , applyOfflineStoreLoaded
    , applyOfflineSummariesLoaded
    , applyNetworkStatusChanged
    , applyDocumentLoaded
    , applyDocumentCreated
    , applyDocumentSaved
    , setDocPinned
    , applyPinFlagToState
    , applyDocumentPinned
    , applyDocumentSoftDeleted
    , applyDocumentRestored
    , applyDocumentPermanentlyDeleted
    , applyRevisionListLoaded
    , applyRevisionDetailLoaded
    , applyRevisionMetaSaved
    , applyRevisionCompareLoaded
    , applyRevisionRestored
    , applyEditorEvent
    ) where

import qualified Data.Char                       as Char
import           Data.Function                   ((&))
import           Data.List                       (find, sortOn)
import           Data.Map.Strict                 (Map)
import qualified Data.Map.Strict                 as Map
import           Data.Maybe                      (fromMaybe, isJust, isNothing)
import           Data.Set                        (Set)
import qualified Data.Set                        as Set
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           TamaTsuzura.Client.Api
    ( ApiClientError(..)
    , isUnauthorizedError
    )
import           TamaTsuzura.Client.DraftStorage
    ( DraftStorageEvent(..)
    , DraftSyncState(..)
    , StoredDraft(..)
    )
import           TamaTsuzura.Client.EditorBridge
    ( EditorEvent(..)
    , EditorStats(..)
    , computeTextStats
    , countCodePointsInUtf16Range
    , emptyEditorStats
    )
import           TamaTsuzura.Client.FolderTree
    ( collectFolderListFromSummaries
    )
import           TamaTsuzura.Client.I18n
    ( DiffUiMessages(..)
    , MacroUiMessages(..)
    , OrganizeUiMessages(..)
    , UiMessages(..)
    , formatApiClientError
    , formatExtensionError
    , formatLoginApiError
    , formatMacroReplayNotice
    , formatRegisterApiError
    , localeCode
    )
import           TamaTsuzura.Client.Macro
    ( MacroReplayExtResult(..)
    , MacroReplayFinishedPayload(..)
    , MacroStopReason(..)
    )
import           TamaTsuzura.Client.OfflineSync
    ( BaseMetadataSnapshot(..)
    , CachedDocument(..)
    , CachedDocumentSummary(..)
    , NetworkStatus(..)
    , OfflineDocumentFilter(..)
    , PendingSyncSave(..)
    , SyncConflict(..)
    , collectCachedTagCountsByStatus
    , collectCachedTagsByStatus
    , computeOfflineSearchMatches
    , filterCachedDocumentsByFilter
    , filterCachedSummariesByFilter
    , isLocalDocumentId
    , isNetworkError
    , isNotFoundError
    , mergeLoadedPendingSaves
    , sortDocumentSummaries
    , toCachedDocumentSummary
    )
import           TamaTsuzura.Client.QuickPalette
    ( maxRecentDocuments
    , recordMruItem
    , removeMruItem
    )
import           TamaTsuzura.Common.Api
    ( DocumentListResponse(..)
    , DocumentSortOrder(..)
    , DocumentStatusFilter(..)
    , FolderListResponse(..)
    , HealthStatus(..)
    , TagCountEntry(..)
    , TagListResponse(..)
    )
import           TamaTsuzura.Common.Auth
    ( AuthSessionResponse(..)
    )
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentBody(..)
    , DocumentFormat(..)
    , DocumentId
    , DocumentSummary(..)
    , RevisionNumber
    , Tag
    , isTrashed
    , toDocumentSummary
    )
import           TamaTsuzura.Common.Revision
    ( RevisionCompareResponse(..)
    , RevisionDetail(..)
    , RevisionListResponse(..)
    , RevisionSummary(..)
    )
import           TamaTsuzura.Common.Search       (SearchMatchInfo)
import           TamaTsuzura.Common.Text         (ToText(..))
import           TamaTsuzura.ExtensionApi
    ( CommandId
    , DiagnosticQuickFix(..)
    , DiagnosticRange(..)
    , Extension(..)
    , ExtensionCommand(..)
    , ExtensionContext(..)
    , ExtensionDiagnostic(..)
    , ExtensionDocumentMeta(..)
    , ExtensionError(..)
    , ExtensionId
    , ExtensionMetadata(..)
    , ExtensionMetadataPatch(..)
    , ExtensionResult(..)
    , TextSelection(..)
    , findExtensionCommand
    , hasMetadataPatchChanges
    , runExtensionCommand
    )

import           TamaTsuzura.Client.State
    ( NoticePersistence(..)
    , ConnectionStatus(..)
    , AuthFormMode(..)
    , AuthFormState(..)
    , emptyAuthFormState
    , AuthState(..)
    , currentAuthSession
    , currentUserProfile
    , currentUserId
    , MobilePane(..)
    , EditorViewMode(..)
    , FilterState(..)
    , filterStateToOfflineFilter
    , EditorDraft(..)
    , emptyEditorDraft
    , DraftReconcileResult(..)
    , SearchPanelState(..)
    , RevisionDetailTab(..)
    , RevisionHistoryState(..)
    , resetRevisionHistory
    , closeDiffBeforeSaveState
    , defaultRevBodyDisplayLimit
    , defaultDiffLineLimit
    , ClientState(..)
    , RoutingState(..)
    , SavedSearchState(..)
    , QuickPaletteState(..)
    , ExtensionRuntimeState(..)
    )
import           TamaTsuzura.Client.State.Helpers
    ( resetWorkspaceForUnauthenticated
    , draftFromDocument
    , editorDraftFromStored
    , reconcileDocumentWithDraft
    , resetWorkspaceForAuthenticated
    , resolveStateLocale
    , filterDraftsForOwner
    , mergeDraftAfterSave
    , isDraftDirty
    , filterOfflineSummariesForState
    , computeOfflineSearchMatchesForState
    , isCurrentDocumentDirty
    , syncDirtyFlagsKeepPending
    , syncAllDirtyFlags
    , syncBodyDirtyFlag
    , clearDirtyFlags
    , setAutoDismissNotice
    , clearAutoDismissNotice
    , computeRevisionDraftDiff
    , invalidateOutlineCache
    , setDraftBody
    , setSearchStatus
    , normalizeViewMode
    , resolveDocumentViewMode
    , syncPreviewSearchStatus
    , isStickyRouteError
    )

-- | 起動時・再読込時の @GET /api/auth/me@ 応答を状態へ純粋に反映する。
-- 通常の未ログイン状態 (HTTP 401) ではエラーバナーを出さずにログイン画面へ遷移する。
applyAuthSessionChecked ::
       UiMessages
    -> Int
    -> Either ApiClientError AuthSessionResponse
    -> ClientState
    -> ClientState
applyAuthSessionChecked msgs seqNo result state
    | seqNo /= state.authSessionSeq = state
    | otherwise = case result of
        Right session ->
            (resetWorkspaceForAuthenticated session Nothing state)
                { connectionStatus = ConnOnline
                , networkStatus    = NetworkOnline
                }
        Left err
            | isUnauthorizedError err ->
                (resetWorkspaceForUnauthenticated emptyAuthFormState Nothing Nothing state)
                    { connectionStatus = ConnOnline
                    , networkStatus    = NetworkOnline
                    }
            | otherwise ->
                resetWorkspaceForUnauthenticated
                    emptyAuthFormState
                    (Just (formatApiClientError msgs err))
                    Nothing
                    state

-- | ログインまたは新規登録 API 応答を状態へ純粋に反映する。
applyAuthSubmitted ::
       UiMessages
    -> Int
    -> AuthFormMode
    -> Either ApiClientError AuthSessionResponse
    -> ClientState
    -> ClientState
applyAuthSubmitted msgs seqNo submittedMode result state
    | seqNo /= state.authSessionSeq = state
    | otherwise = case result of
        Right session ->
            let noticeText :: Text
                noticeText = case submittedMode of
                    AuthModeLogin    -> msgs.noticeLoggedIn
                    AuthModeRegister -> msgs.noticeRegistered
            in  (resetWorkspaceForAuthenticated session (Just (NoticeAutoDismiss, noticeText)) state)
                    { connectionStatus = ConnOnline
                    , networkStatus    = NetworkOnline
                    }
        Left err ->
            let errText :: Text
                errText = case submittedMode of
                    AuthModeLogin    -> formatLoginApiError msgs err
                    AuthModeRegister -> formatRegisterApiError msgs err

                nextForm :: AuthFormState
                nextForm = case state.authState of
                    AuthUnauthenticated form ->
                        let forceLogin :: Bool
                            forceLogin = not state.registrationEnabled && form.mode == AuthModeRegister
                        in  form
                                { mode                 = if forceLogin then AuthModeLogin else form.mode
                                , passwordConfirmInput = if forceLogin then "" else form.passwordConfirmInput
                                , showPassword         = False
                                , showPasswordConfirm  = False
                                , isSubmitting         = False
                                , formError            = Just errText
                                }
                    _ -> emptyAuthFormState
                        { mode      = submittedMode
                        , formError = Just errText
                        }
            in  state
                    { authState = AuthUnauthenticated nextForm
                    }

-- | 認証済みセッションの失効 (HTTP 401) を状態へ純粋に反映する。
-- すでに未認証状態へ遷移済みの場合はログインフォームの入力内容を保護するため何もしない。
applySessionExpired :: UiMessages -> ClientState -> ClientState
applySessionExpired msgs state = case state.authState of
    AuthAuthenticated{} ->
        resetWorkspaceForUnauthenticated
            emptyAuthFormState
            (Just msgs.errSessionExpired)
            Nothing
            state
    AuthOfflineCached{} ->
        resetWorkspaceForUnauthenticated
            emptyAuthFormState
            (Just msgs.errSessionExpired)
            Nothing
            state
    _ -> state

-- | 拡張コマンド適用結果の詳細ペイロード (M69 Phase 2)。
data ExtensionApplyResult = ExtensionApplyResult
    { nextState           :: !ClientState
      -- ^ 本文・メタデータ・選択範囲・ダーティフラグを更新した次状態
    , summary             :: !(Maybe Text)
      -- ^ コマンドが返した任意の実行サマリ
    , nextSelection       :: !(Maybe TextSelection)
      -- ^ コマンドが返した任意の適用後選択範囲
    , metaChanged         :: !Bool
      -- ^ 'ExtensionMetadataPatch' によりタイトル・フォルダ・タグのいずれかが更新されたか
    , diagnostics         :: ![ExtensionDiagnostic]
      -- ^ コマンドが返した校正・診断結果一覧
    , producesDiagnostics :: !Bool
      -- ^ 対象コマンドが診断コマンド ('ExtensionCommand.producesDiagnostics') か
    } deriving (Eq)

#ifndef WASM
deriving instance Show ExtensionApplyResult
#endif

-- | 現在のエディタドラフトから拡張へ渡す文書メタデータスナップショットを生成する。
buildExtensionDocumentMeta :: EditorDraft -> ExtensionDocumentMeta
buildExtensionDocumentMeta dr =
    let cleanFolder :: Maybe Text
        cleanFolder =
            let f :: Text
                f = Txt.strip dr.folderInput
            in  if Txt.null f then Nothing else Just f
        rawTags :: [Text]
        rawTags = filter (not . Txt.null) (map Txt.strip (Txt.split (\ c -> c == ',' || c == '、') dr.tagsInput))
    in  ExtensionDocumentMeta
            { title  = dr.titleInput
            , folder = cleanFolder
            , tags   = rawTags
            }

-- | 拡張レジストリ内の該当コマンドを検索し、フォーマット制約を検証した上で現在の本文へ純粋に適用する。
-- 有効化状態 ('enabledExtensions') および選択文書・ゴミ箱・通信中ガードの判定は
-- 'updateClient' の 'RunExtensionCommand' 側で実施する。
-- コマンド不在・フォーマット不一致・コマンド固有失敗は 'Left' で返し、
-- 正常時は更新後 'ClientState'・任意の実行サマリ文言・任意の適用後選択範囲を返す。
applyExtensionCommand ::
       [Extension]
    -> ExtensionId
    -> CommandId
    -> ClientState
    -> Either ExtensionError (ClientState, Maybe Text, Maybe TextSelection)
applyExtensionCommand exts targetExtId targetCmdId state =
    case applyExtensionCommandFull exts targetExtId targetCmdId Nothing state of
        Left err  -> Left err
        Right res -> Right (res.nextState, res.summary, res.nextSelection)

-- | 拡張コマンド v2 フル適用（メタデータ参照／更新・診断結果・任意パラメータ上書きに対応）。
applyExtensionCommandFull ::
       [Extension]
    -> ExtensionId
    -> CommandId
    -> Maybe (Map Text Text)
    -> ClientState
    -> Either ExtensionError ExtensionApplyResult
applyExtensionCommandFull exts targetExtId targetCmdId mOverrideParams state =
    case find (\ ext -> ext.metadata.extensionId == targetExtId) exts of
        Nothing ->
            Left (ExtensionCommandNotFound targetExtId targetCmdId)
        Just ext ->
            let currentSel :: TextSelection
                currentSel = TextSelection
                    { anchor  = state.editorStats.selectionStart
                    , headPos = state.editorStats.selectionEnd
                    }

                cmdParams :: Map Text Text
                cmdParams = fromMaybe (Map.findWithDefault Map.empty (targetExtId, targetCmdId) state.extRuntime.extensionParams) mOverrideParams

                isDiagCmd :: Bool
                isDiagCmd = maybe False (.producesDiagnostics) (findExtensionCommand ext targetCmdId)

                ctx :: ExtensionContext
                ctx = ExtensionContext
                    { body      = state.draft.body
                    , format    = state.draft.format
                    , selection = Just currentSel
                    , params    = cmdParams
                    , docMeta   = Just (buildExtensionDocumentMeta state.draft)
                    , locale    = localeCode (resolveStateLocale state)
                    }
            in  case runExtensionCommand ext targetCmdId ctx of
                    Left err -> Left err
                    Right res ->
                        let bodyUnchanged :: Bool
                            bodyUnchanged = res.nextBody == state.draft.body

                            nextBodyText :: Text
                            nextBodyText = toText res.nextBody

                            baseStats :: EditorStats
                            baseStats = computeTextStats nextBodyText

                            -- CodeMirror 6 および拡張 API の選択範囲は UTF-16 コード単位であり、
                            -- computeTextStats が LF 正規化後の UTF-16 長を charCount に算出しているため再利用する。
                            maxUtf16 :: Int
                            maxUtf16 = baseStats.charCount

                            nextStats :: EditorStats
                            nextStats = case res.nextSelection of
                                Just sel ->
                                    let anchorU16 :: Int
                                        anchorU16 = max 0 (min maxUtf16 sel.anchor)
                                        headU16 :: Int
                                        headU16 = max 0 (min maxUtf16 sel.headPos)
                                        template :: EditorStats
                                        template = if bodyUnchanged then state.editorStats else baseStats
                                    in  template
                                            { selectionStart     = anchorU16
                                            , selectionEnd       = headU16
                                            , selectedCodePoints = countCodePointsInUtf16Range nextBodyText anchorU16 headU16
                                            }
                                Nothing
                                    | bodyUnchanged -> state.editorStats
                                    | otherwise ->
                                        let anchorU16 :: Int
                                            anchorU16 = max 0 (min maxUtf16 state.editorStats.selectionStart)
                                            headU16 :: Int
                                            headU16 = max 0 (min maxUtf16 state.editorStats.selectionEnd)
                                        in  baseStats
                                                { selectionStart     = anchorU16
                                                , selectionEnd       = headU16
                                                , selectedCodePoints = countCodePointsInUtf16Range nextBodyText anchorU16 headU16
                                                }

                            draftWithBody :: EditorDraft
                            draftWithBody = setDraftBody res.nextBody state.draft

                            (draftFinal, metaDidChange) = case res.metaPatch of
                                Just patch | hasMetadataPatchChanges patch ->
                                    let patched :: EditorDraft
                                        patched = EditorDraft
                                            { titleInput  = fromMaybe draftWithBody.titleInput patch.patchTitle
                                            , body        = draftWithBody.body
                                            , format      = draftWithBody.format
                                            , folderInput = case patch.patchFolder of
                                                Nothing       -> draftWithBody.folderInput
                                                Just Nothing  -> ""
                                                Just (Just f) -> f
                                            , tagsInput   = case patch.patchTags of
                                                Nothing -> draftWithBody.tagsInput
                                                Just ts -> Txt.intercalate ", " (filter (not . Txt.null) (map Txt.strip ts))
                                            }
                                    in  (patched, patched /= draftWithBody)
                                _ -> (draftWithBody, False)

                            shouldSyncEditor :: Bool
                            shouldSyncEditor = not bodyUnchanged || isJust res.nextSelection

                            syncDirty :: ClientState -> ClientState
                            syncDirty = if metaDidChange then syncAllDirtyFlags else syncBodyDirtyFlag

                            nextSt :: ClientState
                            nextSt = syncDirty state
                                { draft             = draftFinal
                                , editorSyncVersion = if shouldSyncEditor then state.editorSyncVersion + 1 else state.editorSyncVersion
                                , editorStats       = nextStats
                                }
                        in  Right ExtensionApplyResult
                                { nextState           = nextSt
                                , summary             = res.summary
                                , nextSelection       = res.nextSelection
                                , metaChanged         = metaDidChange
                                , diagnostics         = res.diagnostics
                                , producesDiagnostics = isDiagCmd
                                }

-- | ユーザーがオプトイン登録した保存前自動整形 (Format on Save) フックを登録順に安全実行する (M69 Phase 2)。
-- 有効化済みかつ 'supportsSaveHook == True' で文書フォーマットが適合するコマンドのみを全文対象 ('selection = Nothing') で適用し、
-- エラー時は保存自体を阻害せずスキップする。変更が発生したコマンド件数を併せて返す。
runSaveHooksBeforeSave :: [Extension] -> ClientState -> (ClientState, Int)
runSaveHooksBeforeSave exts initState =
    foldl' stepHook (initState, 0) initState.extRuntime.saveHookCommands
  where
    stepHook :: (ClientState, Int) -> (ExtensionId, CommandId) -> (ClientState, Int)
    stepHook (st, !changedCount) (extId, cmdId)
        | not (Set.member extId st.extRuntime.enabledExtensions) = (st, changedCount)
        | otherwise = case find (\ ext -> ext.metadata.extensionId == extId) exts of
            Nothing -> (st, changedCount)
            Just ext -> case findExtensionCommand ext cmdId of
                Nothing -> (st, changedCount)
                Just cmd
                    | not cmd.supportsSaveHook -> (st, changedCount)
                    | cmd.markdownOnly && st.draft.format /= FormatMarkdown -> (st, changedCount)
                    | otherwise ->
                        let ctx :: ExtensionContext
                            ctx = ExtensionContext
                                { body      = st.draft.body
                                , format    = st.draft.format
                                , selection = Nothing
                                , params    = Map.findWithDefault Map.empty (extId, cmdId) st.extRuntime.extensionParams
                                , docMeta   = Just (buildExtensionDocumentMeta st.draft)
                                , locale    = localeCode (resolveStateLocale st)
                                }
                        in  case runExtensionCommand ext cmdId ctx of
                                Right res | res.nextBody /= st.draft.body ->
                                    let nextBodyText :: Text
                                        nextBodyText = toText res.nextBody
                                        nextSt :: ClientState
                                        nextSt = syncBodyDirtyFlag st
                                            { draft             = setDraftBody res.nextBody st.draft
                                            , editorSyncVersion = st.editorSyncVersion + 1
                                            , editorStats       = computeTextStats nextBodyText
                                            }
                                    in  (nextSt, changedCount + 1)
                                _ -> (st, changedCount)

-- | 診断一覧の指定インデックスにある Quick Fix を本文へ適用し、更新後本文と置換後選択範囲を返す (M69 Phase 2)。
applyDiagnosticQuickFixToBody ::
       Int
    -> [ExtensionDiagnostic]
    -> DocumentBody
    -> Maybe (DocumentBody, TextSelection)
applyDiagnosticQuickFixToBody idx diags body
    | idx < 0 = Nothing
    | otherwise = case drop idx diags of
        (diag : _) -> case diag.quickFix of
            Nothing -> Nothing
            Just qf ->
                let normalized :: Text
                    normalized = Txt.replace "\r" "\n" (Txt.replace "\r\n" "\n" (toText body))
                    (nextText, selStart, selEnd) = replaceUtf16Range normalized diag.range.startUtf16 diag.range.endUtf16 qf.replacement
                in  Just (DocumentBody nextText, TextSelection selStart selEnd)
        [] -> Nothing

-- | 診断一覧に含まれる重複しない Quick Fix を昇順 1 パス (@O(N)@) で一括適用する (M69 Phase 2)。
-- 1 件以上適用された場合のみ @(更新後本文, 適用件数)@ を返す。
applyAllDiagnosticQuickFixesToBody ::
       [ExtensionDiagnostic]
    -> DocumentBody
    -> Maybe (DocumentBody, Int)
applyAllDiagnosticQuickFixesToBody diags body =
    let fixable :: [(Int, Int, Text)]
        fixable =
            [ (d.range.startUtf16, d.range.endUtf16, qf.replacement)
            | d <- diags
            , d.range.startUtf16 >= 0
            , d.range.endUtf16 >= d.range.startUtf16
            , Just qf <- [d.quickFix]
            ]

        -- 昇順に整列して重複範囲を除外したのち、単一線形パスで置換する
        nonOverlapping :: [(Int, Int, Text)]
        nonOverlapping = dropOverlaps 0 (sortOn (\ (s, e, _) -> (s, e)) fixable)
    in  if null nonOverlapping
            then Nothing
            else
                let normalized :: Text
                    normalized = Txt.replace "\r" "\n" (Txt.replace "\r\n" "\n" (toText body))
                    finalText :: Text
                    finalText = applyAscending 0 normalized nonOverlapping []
                in  Just (DocumentBody finalText, length nonOverlapping)
  where
    dropOverlaps :: Int -> [(Int, Int, Text)] -> [(Int, Int, Text)]
    dropOverlaps _ [] = []
    dropOverlaps !minNext ((s, e, rep) : rest)
        | s < minNext = dropOverlaps minNext rest
        | otherwise   = (s, e, rep) : dropOverlaps e rest

    applyAscending :: Int -> Text -> [(Int, Int, Text)] -> [Text] -> Text
    applyAscending !_ remaining [] acc =
        Txt.concat (reverse (remaining : acc))
    applyAscending !cursor remaining ((s, e, rep) : rest) acc =
        let (beforeFix, afterStart, beforeU16) = splitAtUtf16Advance (max 0 (s - cursor)) remaining
            afterStartCursor :: Int
            afterStartCursor = cursor + beforeU16
            (_, afterFix, skippedU16) = splitAtUtf16Advance (max 0 (e - afterStartCursor)) afterStart
        in  applyAscending (afterStartCursor + skippedU16) afterFix rest (rep : beforeFix : acc)

replaceUtf16Range :: Text -> Int -> Int -> Text -> (Text, Int, Int)
replaceUtf16Range txt rawStart rawEnd replacement =
    let startU16 :: Int
        startU16 = max 0 rawStart
        endU16 :: Int
        endU16 = max startU16 rawEnd
        (prefix, afterStart, actualStart) = splitAtUtf16Advance startU16 txt
        (_, suffix, _) = splitAtUtf16Advance (max 0 (endU16 - actualStart)) afterStart
        repU16 :: Int
        repU16 = utf16LenText replacement
    in  (prefix <> replacement <> suffix, actualStart, actualStart + repU16)
  where
    utf16LenText :: Text -> Int
    utf16LenText = Txt.foldl' (\ acc ch -> acc + if Char.ord ch > 0xFFFF then 2 else 1) 0

splitAtUtf16Advance :: Int -> Text -> (Text, Text, Int)
splitAtUtf16Advance targetU16 input
    | targetU16 <= 0 = ("", input, 0)
    | otherwise      = go 0 0 input
  where
    go :: Int -> Int -> Text -> (Text, Text, Int)
    go !u16 !cp remT
        | u16 >= targetU16 =
            let (pref, suff) = Txt.splitAt cp input
            in  (pref, suff, u16)
        | otherwise = case Txt.uncons remT of
            Nothing -> (input, "", u16)
            Just (ch, more) ->
                let w :: Int
                    w = if Char.ord ch > 0xFFFF then 2 else 1
                in  go (u16 + w) (cp + 1) more

-- | 協調マクロリプレイ中の 1 拡張ステップを純粋に実行し、JS 側へ返す結果ペイロードを生成する。
-- 有効化状態・コマンド存在・フォーマット制約 (@markdownOnly@)・コマンドパラメータ（記録時スナップショット優先）を検証する。
runExtensionCommandForMacroReplay ::
       UiMessages
    -> [Extension]
    -> Int
    -> ExtensionId
    -> CommandId
    -> Maybe (Map Text Text)
    -> Text
    -> Int
    -> Int
    -> ClientState
    -> MacroReplayExtResult
runExtensionCommandForMacroReplay msgs exts rid targetExtId targetCmdId mStepParams currentBody anc hd state
    | not (Set.member targetExtId state.extRuntime.enabledExtensions) =
        MacroReplayExtResult
            { replayId  = rid
            , ok        = False
            , nextBody  = Nothing
            , selection = Nothing
            , errDetail = Just msgs.errExtensionNotEnabled
            }
    | otherwise = case find (\ ext -> ext.metadata.extensionId == targetExtId) exts of
        Nothing ->
            MacroReplayExtResult
                { replayId  = rid
                , ok        = False
                , nextBody  = Nothing
                , selection = Nothing
                , errDetail = Just (formatExtensionError msgs (ExtensionCommandNotFound targetExtId targetCmdId))
                }
        Just ext ->
            let baseParams :: Map Text Text
                baseParams = Map.findWithDefault Map.empty (targetExtId, targetCmdId) state.extRuntime.extensionParams
                effectiveParams :: Map Text Text
                effectiveParams = fromMaybe baseParams mStepParams
                ctx :: ExtensionContext
                ctx = ExtensionContext
                    { body      = DocumentBody currentBody
                    , format    = state.draft.format
                    , selection = Just TextSelection { anchor = max 0 anc, headPos = max 0 hd }
                    , params    = effectiveParams
                    , docMeta   = Just (buildExtensionDocumentMeta state.draft)
                    , locale    = localeCode msgs.uiLocale
                    }
            in  case runExtensionCommand ext targetCmdId ctx of
                    Left err ->
                        MacroReplayExtResult
                            { replayId  = rid
                            , ok        = False
                            , nextBody  = Nothing
                            , selection = Nothing
                            , errDetail = Just (formatExtensionError msgs err)
                            }
                    Right res ->
                        MacroReplayExtResult
                            { replayId  = rid
                            , ok        = True
                            , nextBody  = Just (toText res.nextBody)
                            , selection = fmap (\ sel -> (sel.anchor, sel.headPos)) res.nextSelection
                            , errDetail = Nothing
                            }

-- | マクロ再生完了・安全停止ペイロードからユーザー通知の持続種別と文言を生成する。
-- キャンセル時は 'Nothing' (無通知) を返す。
formatMacroReplayFinishNotice ::
       UiMessages
    -> MacroReplayFinishedPayload
    -> Maybe (NoticePersistence, Text)
formatMacroReplayFinishNotice msgs payload =
    let ui :: MacroUiMessages
        ui = msgs.macroUi
        iters :: Int
        iters = payload.completedIterations
    in  case payload.stopReason of
            MacroStopCompleted ->
                Just (NoticeAutoDismiss, formatMacroReplayNotice msgs "completed" iters "")
            MacroStopReachedEnd ->
                Just (NoticeAutoDismiss, formatMacroReplayNotice msgs "reached_end" iters "")
            MacroStopStalled ->
                Just (NoticeSticky, formatMacroReplayNotice msgs "stalled" iters "")
            MacroStopSearchWrapped ->
                Just (NoticeAutoDismiss, formatMacroReplayNotice msgs "search_wrapped" iters "")
            MacroStopMaxIterations ->
                Just (NoticeSticky, formatMacroReplayNotice msgs "max_iterations" iters "")
            MacroStopSizeLimit ->
                Just (NoticeSticky, formatMacroReplayNotice msgs "size_limit" iters "")
            MacroStopExtensionError detail ->
                Just (NoticeSticky, formatMacroReplayNotice msgs "extension_error" iters detail)
            MacroStopEmpty ->
                Just (NoticeAutoDismiss, ui.noticeReplayEmpty)
            MacroStopReadOnly ->
                Just (NoticeAutoDismiss, ui.noticeCannotRecordReadOnly)
            MacroStopCancelled ->
                Nothing

-- | ヘルスチェック応答をクライアント状態へ純粋に反映する。
applyHealthResult ::
       UiMessages
    -> Either ApiClientError HealthStatus
    -> ClientState
    -> ClientState
applyHealthResult _ (Right health) state =
    let nextAuthState :: AuthState
        nextAuthState = case state.authState of
            AuthUnauthenticated form
                | not form.isSubmitting
                    && not health.registrationEnabled
                    && form.mode == AuthModeRegister ->
                    AuthUnauthenticated form
                        { mode                 = AuthModeLogin
                        , passwordConfirmInput = ""
                        , showPassword         = False
                        , showPasswordConfirm  = False
                        , formError            = Nothing
                        }
            other -> other
    in  state
            { connectionStatus    = ConnOnline
            , networkStatus       = NetworkOnline
            , registrationEnabled = health.registrationEnabled
            , authState           = nextAuthState
            }
applyHealthResult msgs (Left err) state =
    let formatted :: Text
        formatted = formatApiClientError msgs err

        suppressErrorBanner :: Bool
        suppressErrorBanner = case state.authState of
            AuthOfflineCached{} -> True
            AuthUnauthenticated{} | isJust state.lastError -> True
            _                   -> state.networkStatus == NetworkOffline && isNetworkError err
    in  state
            { connectionStatus = ConnError formatted
            , lastError        = if suppressErrorBanner then state.lastError else Just formatted
            }

-- | 文書一覧応答をクライアント状態へ純粋に反映する。
-- リクエスト世代番号が最新と一致しない古い応答は無視し、素早いタブ/フィルタ切替での上書きを防ぐ。
applyDocumentsResult ::
       UiMessages
    -> Int
    -> Either ApiClientError DocumentListResponse
    -> ClientState
    -> ClientState
applyDocumentsResult msgs reqSeq result state
    | reqSeq /= state.listRequestSeq = state
    | otherwise = case result of
        Right res ->
            let nextError :: Maybe Text
                nextError = case state.connectionStatus of
                    ConnError{}                                    -> state.lastError
                    _ | isStickyRouteError msgs state.lastError    -> state.lastError
                    _                                              -> Nothing

                -- オンライン復帰直後や同期スキップ/待機中に未同期の local-* 文書が一覧から消えないよう、
                -- 稼働中タブ表示時は現在のフィルタ条件に一致する未同期 local-* サマリを合成維持する。
                (localPendingSummaries, localPendingMatches) = case (state.filterState.status, currentUserId state) of
                    (StatusTrashed, _) -> ([], Map.empty)
                    (_, Just uid) ->
                        let localPendingIds :: Set DocumentId
                            localPendingIds = Set.filter isLocalDocumentId (Map.keysSet state.pendingSaves)

                            localCachedDocs :: [CachedDocument]
                            localCachedDocs =
                                [ cd
                                | (docId, cd) <- Map.toList state.cachedDocuments
                                , Set.member docId localPendingIds
                                ]

                            offlineFlt :: OfflineDocumentFilter
                            offlineFlt = filterStateToOfflineFilter state.filterState

                            localBodyMatched :: [DocumentSummary]
                            localBodyMatched = filterCachedDocumentsByFilter
                                uid
                                offlineFlt
                                localCachedDocs

                            localSummaryOnly :: [CachedDocumentSummary]
                            localSummaryOnly =
                                [ cs
                                | (docId, cs) <- Map.toList (Map.difference state.cachedDocSummaries state.cachedDocuments)
                                , Set.member docId localPendingIds
                                ]

                            localMetaMatched :: [DocumentSummary]
                            localMetaMatched = filterCachedSummariesByFilter
                                uid
                                offlineFlt
                                localSummaryOnly

                            serverIds :: Set DocumentId
                            serverIds = Set.fromList (map (.id) res.documents)

                            mergedLocal :: Map DocumentId DocumentSummary
                            mergedLocal = Map.fromList
                                [ (s.id, s)
                                | s <- localMetaMatched <> localBodyMatched
                                , not (Set.member s.id serverIds)
                                ]

                            localMatches :: Map DocumentId SearchMatchInfo
                            localMatches = Map.filterWithKey
                                (\ did _ -> not (Set.member did serverIds))
                                (computeOfflineSearchMatches uid offlineFlt localCachedDocs)
                        in  (Map.elems mergedLocal, localMatches)
                    _ -> ([], Map.empty)

                mergedSummaries :: [DocumentSummary]
                mergedSummaries =
                    if null localPendingSummaries
                        then res.documents
                        else sortDocumentSummaries state.filterState.sortOrder (localPendingSummaries <> res.documents)

                mergedMatches :: Map DocumentId SearchMatchInfo
                mergedMatches = Map.union res.searchMatches localPendingMatches
            in  state
                    { documentSummaries      = mergedSummaries
                    , savedSearch = state.savedSearch { listSearchMatches      = mergedMatches }
                    , totalDocuments         = res.total + length localPendingSummaries
                    , serverListOffset       = length res.documents
                    , isLoadingDocuments     = False
                    , isLoadingMoreDocuments = False
                    , isServingOfflineCache  = False
                    , networkStatus          = NetworkOnline
                    , lastError              = nextError
                    }
        Left err
            | isNetworkError err, Just uid <- currentUserId state ->
                let cachedSummaries :: [DocumentSummary]
                    cachedSummaries = filterOfflineSummariesForState uid state

                    cachedMatches :: Map DocumentId SearchMatchInfo
                    cachedMatches = computeOfflineSearchMatchesForState uid state

                    cachedTagCounts :: Map Tag Int
                    cachedTagCounts = collectCachedTagCountsByStatus uid state.filterState.status state.cachedDocSummaries

                    cachedTags :: [Tag]
                    cachedTags = collectCachedTagsByStatus uid state.filterState.status state.cachedDocSummaries
                    cachedFolderRes :: FolderListResponse
                    cachedFolderRes = collectFolderListFromSummaries uid state.filterState.status state.cachedDocSummaries

                    nextError :: Maybe Text
                    nextError = case state.connectionStatus of
                        ConnError{} -> state.lastError
                        _
                            | state.networkStatus == NetworkOffline -> Nothing
                            | otherwise                             -> Just (formatApiClientError msgs err)
                in  state
                        { documentSummaries      = cachedSummaries
                        , savedSearch = state.savedSearch { listSearchMatches      = cachedMatches }
                        , totalDocuments         = length cachedSummaries
                        , serverListOffset       = 0
                        , availableTags          = cachedTags
                        , availableTagCounts     = cachedTagCounts
                        , availableFolders       = if null state.availableFolders then cachedFolderRes.folders else state.availableFolders
                        , folderCountsResponse   = if state.folderCountsResponse.totalCount == 0 && cachedFolderRes.totalCount > 0 then cachedFolderRes else state.folderCountsResponse
                        , isLoadingDocuments     = False
                        , isLoadingMoreDocuments = False
                        , isServingOfflineCache  = True
                        , lastError              = nextError
                        }
            | otherwise ->
                state
                    { isLoadingDocuments     = False
                    , isLoadingMoreDocuments = False
                    , lastError              = Just (formatApiClientError msgs err)
                    }

-- | 文書一覧の次ページ追加取得応答 (@MoreDocumentsLoaded@) を純粋に反映する。
-- 重複 ID を除外しつつ既存一覧の末尾へ追記し、総件数を最新値へ更新する。
applyMoreDocumentsResult ::
       UiMessages
    -> Int
    -> Int
    -> Either ApiClientError DocumentListResponse
    -> ClientState
    -> ClientState
applyMoreDocumentsResult msgs reqSeq sentOffset result state
    | reqSeq /= state.listRequestSeq = state
    | otherwise = case result of
        Right res ->
            let existingIds :: Set DocumentId
                existingIds = Set.fromList (map (.id) state.documentSummaries)

                appended :: [DocumentSummary]
                appended = filter (\ item -> not (Set.member item.id existingIds)) res.documents

                nextError :: Maybe Text
                nextError = case state.connectionStatus of
                    ConnError{} -> state.lastError
                    _           -> Nothing
                localCount :: Int
                localCount = length (filter (isLocalDocumentId . (.id)) state.documentSummaries)

                nextServerOffset :: Int
                nextServerOffset =
                    if null res.documents
                        then res.total
                        else sentOffset + length res.documents
            in  state
                    { documentSummaries      = sortDocumentSummaries state.filterState.sortOrder (state.documentSummaries <> appended)
                    , savedSearch = state.savedSearch { listSearchMatches      = Map.union res.searchMatches state.savedSearch.listSearchMatches }
                    , totalDocuments         = res.total + localCount
                    , serverListOffset       = nextServerOffset
                    , isLoadingMoreDocuments = False
                    , isServingOfflineCache  = False
                    , networkStatus          = NetworkOnline
                    , lastError              = nextError
                    }
        Left err ->
            state
                { isLoadingMoreDocuments = False
                , lastError              = Just (formatApiClientError msgs err)
                }

-- | タグ一覧応答を反映する。失敗時は一覧表示を阻害しないよう既存タグ・件数を維持する。
applyTagsResult :: Either ApiClientError TagListResponse -> ClientState -> ClientState
applyTagsResult (Right res) state =
    state
        { availableTags      = res.tags
        , availableTagCounts = Map.fromList [ (entry.tag, entry.count) | entry <- res.tagCounts ]
        }
applyTagsResult (Left _) state = state

-- | フォルダ一覧応答を反映する。失敗時は一覧表示を阻害しないよう既存フォルダおよび件数を維持する。
applyFoldersResult :: Either ApiClientError FolderListResponse -> ClientState -> ClientState
applyFoldersResult (Right res) state = state
    { availableFolders     = res.folders
    , folderCountsResponse = res
    }
applyFoldersResult (Left _) state = state

-- | IndexedDB ドラフト一覧読み込み結果をクライアント状態へ純粋に反映する。
-- マルチユーザー分離を保証するため、現在認証済みユーザー ('currentUserId') と 'ownerId' が
-- 一致するドラフトのみを採用し、他ユーザーおよび所有者未記録のレガシードラフトは無視する。
applyDraftsLoaded :: UiMessages -> Either Text [StoredDraft] -> ClientState -> ClientState
applyDraftsLoaded _ (Left errMsg) state =
    state { draftSyncState = DraftSyncFailed errMsg }
applyDraftsLoaded msgs (Right drafts) state = case currentUserId state of
    Nothing -> state
    Just uid ->
        let ownedDrafts :: [StoredDraft]
            ownedDrafts = filterDraftsForOwner uid drafts

            loadedMap :: Map DocumentId StoredDraft
            loadedMap = Map.fromList [ (sd.docId, sd) | sd <- ownedDrafts ]

            mergedMap :: Map DocumentId StoredDraft
            mergedMap = Map.union state.storedDrafts loadedMap

            baseState :: ClientState
            baseState = state { storedDrafts = mergedMap }
        in  case state.selectedDocument of
                Just doc | not (isCurrentDocumentDirty state || isDraftDirty doc state.draft) ->
                    case reconcileDocumentWithDraft doc (Map.lookup doc.id mergedMap) of
                        NoLocalDraft -> baseState
                        RedundantLocalDraft ->
                            baseState { storedDrafts = Map.delete doc.id mergedMap }
                        RestoreLocalDraft sd ->
                            setAutoDismissNotice msgs.noticeDraftRestored $ syncAllDirtyFlags baseState
                                { draft              = editorDraftFromStored sd
                                , editorSyncVersion  = baseState.editorSyncVersion + 1
                                , editorStats        = computeTextStats (toText sd.body)
                                , editorViewMode          = normalizeViewMode sd.format baseState.editorViewMode
                                , splitFallbackSuppressed = baseState.splitFallbackSuppressed
                                , draftSyncState          = DraftSyncSaved sd.savedAt
                                , restoredDraftDocId = Just doc.id
                                , staleDraftPrompt   = Nothing
                                }
                        PromptStaleLocalDraft sd ->
                            baseState { staleDraftPrompt = Just sd }
                _ -> baseState

-- | IndexedDB ブリッジからの非同期退避イベントをクライアント状態へ反映する。
applyDraftStorageEvent :: DraftStorageEvent -> ClientState -> ClientState
applyDraftStorageEvent evt state = case currentUserProfile state of
    Just _ -> case evt of
        DraftEvtSaved docId ts ->
            let nextStored :: Map DocumentId StoredDraft
                nextStored = Map.adjust (\ sd -> sd { savedAt = ts }) docId state.storedDrafts

                isSelectedDirty :: Bool
                isSelectedDirty =
                    fmap (.id) state.selectedDocument == Just docId
                        && isCurrentDocumentDirty state
                        && state.draftSyncState /= DraftSyncIdle
            in  state
                    { storedDrafts   = nextStored
                    , draftSyncState = if isSelectedDirty then DraftSyncSaved ts else state.draftSyncState
                    }
        DraftEvtSaveFailed mDocId errMsg ->
            let matchesSelected :: Bool
                matchesSelected = case mDocId of
                    Nothing    -> isJust state.selectedDocument
                    Just docId -> fmap (.id) state.selectedDocument == Just docId
            in  if matchesSelected
                    then state { draftSyncState = DraftSyncFailed errMsg }
                    else state
    Nothing -> state

-- | IndexedDB のオフラインキャッシュ・未同期保存キュー・競合退避レコードの読み込み結果を状態へ純粋に反映する。
-- マルチユーザー分離を保証するため、現在認証済みユーザー ('currentUserId') と 'ownerId' が一致するレコードのみを採用する。
applyOfflineStoreLoaded ::
       Either Text [CachedDocument]
    -> Either Text [PendingSyncSave]
    -> Either Text [SyncConflict]
    -> ClientState
    -> ClientState
applyOfflineStoreLoaded eCached ePending eConflicts state = case currentUserId state of
    Nothing  -> state
    Just uid ->
        let loadedCached :: Map DocumentId CachedDocument
            loadedCached = case eCached of
                Left _   -> Map.empty
                Right xs -> Map.fromList [ (cd.document.id, cd) | cd <- xs, cd.ownerId == uid ]

            loadedPending :: Map DocumentId PendingSyncSave
            loadedPending = case ePending of
                Left _   -> Map.empty
                Right xs -> Map.fromList [ (ps.docId, ps) | ps <- xs, ps.ownerId == uid ]

            loadedConflicts :: Map DocumentId SyncConflict
            loadedConflicts = case eConflicts of
                Left _   -> Map.empty
                Right xs -> Map.fromList [ (sc.docId, sc) | sc <- xs, sc.ownerId == uid ]

            nextSummaries :: Map DocumentId CachedDocumentSummary
            nextSummaries = Map.union state.cachedDocSummaries (Map.map toCachedDocumentSummary loadedCached)

            useCachedFacets :: Bool
            useCachedFacets =
                state.isServingOfflineCache
                    || state.networkStatus == NetworkOffline
                    || isNothing (currentAuthSession state)

            cachedTagCounts :: Map Tag Int
            cachedTagCounts = collectCachedTagCountsByStatus uid state.filterState.status nextSummaries

            cachedTags :: [Tag]
            cachedTags = collectCachedTagsByStatus uid state.filterState.status nextSummaries
            cachedFolderRes :: FolderListResponse
            cachedFolderRes = collectFolderListFromSummaries uid state.filterState.status nextSummaries
        in  state
                { cachedDocuments      = Map.union state.cachedDocuments loadedCached
                , cachedDocSummaries   = nextSummaries
                , availableTags        = if useCachedFacets || null state.availableTags then cachedTags else state.availableTags
                , availableTagCounts   = if useCachedFacets || Map.null state.availableTagCounts then cachedTagCounts else state.availableTagCounts
                , availableFolders     = if useCachedFacets || null state.availableFolders then cachedFolderRes.folders else state.availableFolders
                , folderCountsResponse = if useCachedFacets || state.folderCountsResponse.totalCount == 0 then cachedFolderRes else state.folderCountsResponse
                , pendingSaves         = mergeLoadedPendingSaves state.pendingSaves loadedPending
                , syncConflicts        = Map.union state.syncConflicts loadedConflicts
                }

-- | 起動時の軽量キャッシュメタデータ・未同期保存キュー・競合退避レコードの読み込み結果を状態へ反映する。
-- 本文をメモリに展開しないため、32-bit Wasm 環境でも多数の大規模文書を安全に起動できる。
applyOfflineSummariesLoaded ::
       Either Text [CachedDocumentSummary]
    -> Either Text [PendingSyncSave]
    -> Either Text [SyncConflict]
    -> ClientState
    -> ClientState
applyOfflineSummariesLoaded eSummaries ePending eConflicts state = case currentUserId state of
    Nothing  -> state
    Just uid ->
        let loadedSummaries :: Map DocumentId CachedDocumentSummary
            loadedSummaries = case eSummaries of
                Left _   -> Map.empty
                Right xs -> Map.fromList [ (cs.summary.id, cs) | cs <- xs, cs.ownerId == uid ]

            loadedPending :: Map DocumentId PendingSyncSave
            loadedPending = case ePending of
                Left _   -> Map.empty
                Right xs -> Map.fromList [ (ps.docId, ps) | ps <- xs, ps.ownerId == uid ]

            loadedConflicts :: Map DocumentId SyncConflict
            loadedConflicts = case eConflicts of
                Left _   -> Map.empty
                Right xs -> Map.fromList [ (sc.docId, sc) | sc <- xs, sc.ownerId == uid ]

            nextSummaries :: Map DocumentId CachedDocumentSummary
            nextSummaries = Map.union state.cachedDocSummaries loadedSummaries

            useCachedFacets :: Bool
            useCachedFacets =
                state.isServingOfflineCache
                    || state.networkStatus == NetworkOffline
                    || isNothing (currentAuthSession state)

            cachedTagCounts :: Map Tag Int
            cachedTagCounts = collectCachedTagCountsByStatus uid state.filterState.status nextSummaries

            cachedTags :: [Tag]
            cachedTags = collectCachedTagsByStatus uid state.filterState.status nextSummaries
            cachedFolderRes :: FolderListResponse
            cachedFolderRes = collectFolderListFromSummaries uid state.filterState.status nextSummaries
        in  state
                { cachedDocSummaries   = nextSummaries
                , availableTags        = if useCachedFacets || null state.availableTags then cachedTags else state.availableTags
                , availableTagCounts   = if useCachedFacets || Map.null state.availableTagCounts then cachedTagCounts else state.availableTagCounts
                , availableFolders     = if useCachedFacets || null state.availableFolders then cachedFolderRes.folders else state.availableFolders
                , folderCountsResponse = if useCachedFacets || state.folderCountsResponse.totalCount == 0 then cachedFolderRes else state.folderCountsResponse
                , pendingSaves         = mergeLoadedPendingSaves state.pendingSaves loadedPending
                , syncConflicts        = Map.union state.syncConflicts loadedConflicts
                }

-- | ブラウザのオンライン / オフライン状態変化を状態へ純粋に反映する。
applyNetworkStatusChanged :: NetworkStatus -> ClientState -> ClientState
applyNetworkStatusChanged nextStatus state = state
    { networkStatus = nextStatus
    }

-- | 単一文書取得応答を反映する。より新しい選択要求が発生済みの古い応答は無視する。
-- ローカル IndexedDB に未保存ドラフトが存在する場合は 'reconcileDocumentWithDraft' に従って復元または警告提示する。
applyDocumentLoaded ::
       UiMessages
    -> DocumentId
    -> Either ApiClientError Document
    -> ClientState
    -> ClientState
applyDocumentLoaded msgs reqId result state
    | state.openingDocumentId /= Just reqId = state
    | otherwise = case result of
        Right doc ->
            let nextRecent :: [DocumentId]
                nextRecent =
                    if isTrashed doc
                        then removeMruItem doc.id state.quickPalette.recentDocIds
                        else recordMruItem maxRecentDocuments doc.id state.quickPalette.recentDocIds

                isNarrow :: Bool
                isNarrow = state.isNarrowViewport || state.isCompactViewport

                resolveForFormat :: DocumentFormat -> (EditorViewMode, Bool, SearchPanelState)
                resolveForFormat fmt =
                    let (mode, splitSuppressed) =
                            resolveDocumentViewMode state.displaySettings isNarrow state.docViewModes doc.id fmt
                        nextSearch :: SearchPanelState
                        nextSearch =
                            if mode == ModePreview
                                then state.searchPanel { showReplace = False }
                                else state.searchPanel
                    in  (mode, splitSuppressed, nextSearch)
            in  syncPreviewSearchStatus Nothing $ invalidateOutlineCache $ case reconcileDocumentWithDraft doc (Map.lookup doc.id state.storedDrafts) of
                RestoreLocalDraft sd ->
                    let (nextMode, nextSplitSuppressed, nextSearch) = resolveForFormat sd.format
                    in  setAutoDismissNotice msgs.noticeDraftRestored $ syncAllDirtyFlags state
                        { openingDocumentId       = Nothing
                        , autoOpeningDraftId      = Nothing
                        , routing = state.routing
                            { openingHistoryMode      = Nothing
                            , openingFromDeepLink     = False
                            }
                        , selectedDocument        = Just doc
                        , quickPalette = state.quickPalette
                            { recentDocIds            = nextRecent
                            , commandPaletteOpen      = False
                            , commandPaletteQuery     = ""
                            , paletteActiveIndex      = 0
                            }
                        , draft                   = editorDraftFromStored sd
                        , draftSyncState          = DraftSyncSaved sd.savedAt
                        , restoredDraftDocId      = Just doc.id
                        , staleDraftPrompt        = Nothing
                        , editorSyncVersion       = state.editorSyncVersion + 1
                        , editorStats             = computeTextStats (toText sd.body)
                        , editorViewMode          = nextMode
                        , splitFallbackSuppressed = nextSplitSuppressed
                        , searchPanel             = nextSearch
                        , canUndo                 = False
                        , canRedo                 = False
                        , revisionHistory         = resetRevisionHistory state.revisionHistory
                        , extRuntime = state.extRuntime
                            { extensionsPanelOpen     = False
                            , lintDiagnostics         = []
                            , lintPanelOpen           = False
                            , lastLintCommand         = Nothing
                            , extParamPrompt          = Nothing
                            }
                        , exportModalOpen         = False
                        , diffBeforeSave          = closeDiffBeforeSaveState state.diffBeforeSave
                        , mobilePane              = PaneEditor
                        , lastError               = Nothing
                        }
                PromptStaleLocalDraft sd ->
                    let (nextMode, nextSplitSuppressed, nextSearch) = resolveForFormat doc.format
                    in  clearAutoDismissNotice $ clearDirtyFlags state
                        { openingDocumentId       = Nothing
                        , autoOpeningDraftId      = Nothing
                        , routing = state.routing
                            { openingHistoryMode      = Nothing
                            , openingFromDeepLink     = False
                            }
                        , selectedDocument        = Just doc
                        , quickPalette = state.quickPalette
                            { recentDocIds            = nextRecent
                            , commandPaletteOpen      = False
                            , commandPaletteQuery     = ""
                            , paletteActiveIndex      = 0
                            }
                        , draft                   = draftFromDocument doc
                        , draftSyncState          = DraftSyncIdle
                        , restoredDraftDocId      = Nothing
                        , staleDraftPrompt        = Just sd
                        , editorSyncVersion       = state.editorSyncVersion + 1
                        , editorStats             = computeTextStats (toText doc.body)
                        , editorViewMode          = nextMode
                        , splitFallbackSuppressed = nextSplitSuppressed
                        , searchPanel             = nextSearch
                        , canUndo                 = False
                        , canRedo                 = False
                        , revisionHistory         = resetRevisionHistory state.revisionHistory
                        , extRuntime = state.extRuntime
                            { extensionsPanelOpen     = False
                            , lintDiagnostics         = []
                            , lintPanelOpen           = False
                            , lastLintCommand         = Nothing
                            , extParamPrompt          = Nothing
                            }
                        , exportModalOpen         = False
                        , diffBeforeSave          = closeDiffBeforeSaveState state.diffBeforeSave
                        , mobilePane              = PaneEditor
                        , lastError               = Nothing
                        }
                RedundantLocalDraft ->
                    let (nextMode, nextSplitSuppressed, nextSearch) = resolveForFormat doc.format
                    in  clearAutoDismissNotice $ clearDirtyFlags state
                        { openingDocumentId       = Nothing
                        , autoOpeningDraftId      = Nothing
                        , routing = state.routing
                            { openingHistoryMode      = Nothing
                            , openingFromDeepLink     = False
                            }
                        , selectedDocument        = Just doc
                        , quickPalette = state.quickPalette
                            { recentDocIds            = nextRecent
                            , commandPaletteOpen      = False
                            , commandPaletteQuery     = ""
                            , paletteActiveIndex      = 0
                            }
                        , draft                   = draftFromDocument doc
                        , storedDrafts            = Map.delete doc.id state.storedDrafts
                        , draftSyncState          = DraftSyncIdle
                        , restoredDraftDocId      = Nothing
                        , staleDraftPrompt        = Nothing
                        , editorSyncVersion       = state.editorSyncVersion + 1
                        , editorStats             = computeTextStats (toText doc.body)
                        , editorViewMode          = nextMode
                        , splitFallbackSuppressed = nextSplitSuppressed
                        , searchPanel             = nextSearch
                        , canUndo                 = False
                        , canRedo                 = False
                        , revisionHistory         = resetRevisionHistory state.revisionHistory
                        , extRuntime = state.extRuntime
                            { extensionsPanelOpen     = False
                            , lintDiagnostics         = []
                            , lintPanelOpen           = False
                            , lastLintCommand         = Nothing
                            , extParamPrompt          = Nothing
                            }
                        , exportModalOpen         = False
                        , diffBeforeSave          = closeDiffBeforeSaveState state.diffBeforeSave
                        , mobilePane              = PaneEditor
                        , lastError               = Nothing
                        }
                NoLocalDraft ->
                    let (nextMode, nextSplitSuppressed, nextSearch) = resolveForFormat doc.format
                    in  clearAutoDismissNotice $ clearDirtyFlags state
                        { openingDocumentId       = Nothing
                        , autoOpeningDraftId      = Nothing
                        , routing = state.routing
                            { openingHistoryMode      = Nothing
                            , openingFromDeepLink     = False
                            }
                        , selectedDocument        = Just doc
                        , quickPalette = state.quickPalette
                            { recentDocIds            = nextRecent
                            , commandPaletteOpen      = False
                            , commandPaletteQuery     = ""
                            , paletteActiveIndex      = 0
                            }
                        , draft                   = draftFromDocument doc
                        , draftSyncState          = DraftSyncIdle
                        , restoredDraftDocId      = Nothing
                        , staleDraftPrompt        = Nothing
                        , editorSyncVersion       = state.editorSyncVersion + 1
                        , editorStats             = computeTextStats (toText doc.body)
                        , editorViewMode          = nextMode
                        , splitFallbackSuppressed = nextSplitSuppressed
                        , searchPanel             = nextSearch
                        , canUndo                 = False
                        , canRedo                 = False
                        , revisionHistory         = resetRevisionHistory state.revisionHistory
                        , extRuntime = state.extRuntime
                            { extensionsPanelOpen     = False
                            , lintDiagnostics         = []
                            , lintPanelOpen           = False
                            , lastLintCommand         = Nothing
                            , extParamPrompt          = Nothing
                            }
                        , exportModalOpen         = False
                        , diffBeforeSave          = closeDiffBeforeSaveState state.diffBeforeSave
                        , mobilePane              = PaneEditor
                        , lastError               = Nothing
                        }
        Left err ->
            let wasAutoOpen :: Bool
                wasAutoOpen = state.autoOpeningDraftId == Just reqId

                wasDeepLink :: Bool
                wasDeepLink = state.routing.openingFromDeepLink

                mOrphan :: Maybe StoredDraft
                mOrphan =
                    if isNotFoundError err
                        then Map.lookup reqId state.storedDrafts
                        else Nothing

                errMessage :: Text
                errMessage
                    | wasDeepLink && isNotFoundError err = msgs.errDeepLinkUnavailable
                    | otherwise                          = formatApiClientError msgs err
            in  case mOrphan of
                    Just sd -> state
                        { openingDocumentId   = Nothing
                        , autoOpeningDraftId  = Nothing
                        , routing = state.routing
                            { openingHistoryMode  = Nothing
                            , openingFromDeepLink = False
                            }
                        , savedSearch = state.savedSearch { pendingSearchJump   = Nothing }
                        , mobilePane          = PaneList
                        , orphanedDrafts      = Map.insert reqId sd state.orphanedDrafts
                        , lastError           = if wasAutoOpen then Nothing else Just errMessage
                        }
                    Nothing -> state
                        { openingDocumentId   = Nothing
                        , autoOpeningDraftId  = Nothing
                        , routing = state.routing
                            { openingHistoryMode  = Nothing
                            , openingFromDeepLink = False
                            }
                        , savedSearch = state.savedSearch { pendingSearchJump   = Nothing }
                        , mobilePane          = if wasAutoOpen || wasDeepLink then PaneList else state.mobilePane
                        , lastError           = Just errMessage
                        }

-- | 文書新規作成応答をクライアント状態へ純粋に反映する。
applyDocumentCreated ::
       UiMessages
    -> Either ApiClientError Document
    -> ClientState
    -> ClientState
applyDocumentCreated _ (Right doc) state =
    let summary :: DocumentSummary
        summary = toDocumentSummary doc

        remaining :: [DocumentSummary]
        remaining = filter (\ item -> item.id /= doc.id) state.documentSummaries

        isNewDoc :: Bool
        isNewDoc = length remaining == length state.documentSummaries

        nextTotal :: Int
        nextTotal =
            if isNewDoc
                then state.totalDocuments + 1
                else state.totalDocuments

        localCount :: Int
        localCount = length (filter (isLocalDocumentId . (.id)) state.documentSummaries)

        prevServerTotal :: Int
        prevServerTotal = max 0 (state.totalDocuments - localCount)

        -- 未読ページが残っている状態で非 UpdatedDesc/CreatedDesc ソート時に新規作成すると、
        -- 新規文書はサーバ側の未読ページ末尾側に位置し得るため serverListOffset を進めない
        -- (進めると 1 件スキップして取りこぼす)。全件読込済みか先頭挿入ソート時のみ +1 する。
        nextServerOffset :: Int
        nextServerOffset =
            if isNewDoc
                && not (isLocalDocumentId doc.id)
                && (state.serverListOffset >= prevServerTotal
                    || state.filterState.sortOrder == SortUpdatedDesc
                    || state.filterState.sortOrder == SortCreatedDesc)
                then state.serverListOffset + 1
                else state.serverListOffset
    in  invalidateOutlineCache $ clearDirtyFlags state
            { documentSummaries       = sortDocumentSummaries state.filterState.sortOrder (summary : remaining)
            , totalDocuments          = nextTotal
            , serverListOffset        = nextServerOffset
            , isCreatingDocument      = False
            , openingDocumentId       = Nothing
            , autoOpeningDraftId      = Nothing
            , selectedDocument        = Just doc
            , quickPalette = state.quickPalette
                { recentDocIds            = recordMruItem maxRecentDocuments doc.id state.quickPalette.recentDocIds
                , commandPaletteOpen      = False
                , commandPaletteQuery     = ""
                }
            , draft                   = draftFromDocument doc
            , draftSyncState          = DraftSyncIdle
            , restoredDraftDocId      = Nothing
            , staleDraftPrompt        = Nothing
            , editorSyncVersion       = state.editorSyncVersion + 1
            , editorStats             = computeTextStats (toText doc.body)
            , editorViewMode          = ModeEdit
            , splitFallbackSuppressed = False
            , canUndo                 = False
            , canRedo                 = False
            , revisionHistory         = resetRevisionHistory state.revisionHistory
            , extRuntime = state.extRuntime
                { extensionsPanelOpen     = False
                , lintDiagnostics         = []
                , lintPanelOpen           = False
                , lastLintCommand         = Nothing
                , extParamPrompt          = Nothing
                }
            , exportModalOpen         = False
            , diffBeforeSave          = closeDiffBeforeSaveState state.diffBeforeSave
            , mobilePane              = PaneEditor
            , lastError               = Nothing
            , statusNotice            = Nothing
            }
applyDocumentCreated msgs (Left err) state =
    state
        { isCreatingDocument           = False
        , pendingListReloadAfterCreate = False
        , lastError                    = Just (formatApiClientError msgs err)
        }

-- | 文書保存 (@PUT /api/documents/{id}@) の応答をクライアント状態へ反映する。
-- 保存通信中にユーザーが追記したフィールドは 'mergeDraftAfterSave' で保持し、
-- ゴミ箱タブ表示中の一覧へ稼働中文書が誤混入することも防ぐ。
applyDocumentSaved ::
       UiMessages
    -> DocumentId
    -> Either ApiClientError Document
    -> ClientState
    -> ClientState
applyDocumentSaved msgs savedId result state = case state.savingDocument of
    Just (inFlightId, sentDraft)
        | inFlightId == savedId -> case result of
            Right doc ->
                let summary :: DocumentSummary
                    summary = toDocumentSummary doc

                    nextSummaries :: [DocumentSummary]
                    nextSummaries = case state.filterState.status of
                        StatusTrashed -> state.documentSummaries
                        _             ->
                            if any (\ item -> item.id == savedId || item.id == doc.id) state.documentSummaries
                                then sortDocumentSummaries state.filterState.sortOrder (summary : filter (\ item -> item.id /= savedId && item.id /= doc.id) state.documentSummaries)
                                else state.documentSummaries

                    isSameSelected :: Bool
                    isSameSelected =
                        fmap (.id) state.selectedDocument == Just savedId
                            || fmap (.id) state.selectedDocument == Just doc.id

                    nextDraft :: EditorDraft
                    nextDraft =
                        if isSameSelected
                            then mergeDraftAfterSave sentDraft (draftFromDocument doc) state.draft
                            else state.draft

                    stillDirty :: Bool
                    stillDirty = isSameSelected && isDraftDirty doc nextDraft

                    idChanged :: Bool
                    idChanged = savedId /= doc.id

                    nextStoredDrafts :: Map DocumentId StoredDraft
                    nextStoredDrafts =
                        let baseWithoutOld :: Map DocumentId StoredDraft
                            baseWithoutOld = Map.delete savedId state.storedDrafts
                        in  if isSameSelected
                                then
                                    if stillDirty
                                        then baseWithoutOld
                                        else Map.delete doc.id baseWithoutOld
                                else case (idChanged, Map.lookup savedId state.storedDrafts) of
                                    (True, Just oldDraft) ->
                                        let migrated :: StoredDraft
                                            migrated = StoredDraft
                                                { docId         = doc.id
                                                , ownerId       = oldDraft.ownerId
                                                , titleInput    = oldDraft.titleInput
                                                , body          = oldDraft.body
                                                , format        = oldDraft.format
                                                , folderInput   = oldDraft.folderInput
                                                , tagsInput     = oldDraft.tagsInput
                                                , baseUpdatedAt = doc.updatedAt
                                                , savedAt       = oldDraft.savedAt
                                                }
                                        in  Map.insert doc.id migrated baseWithoutOld
                                    _ -> Map.delete doc.id baseWithoutOld

                    nextDraftSyncState :: DraftSyncState
                    nextDraftSyncState
                        | not isSameSelected = state.draftSyncState
                        | stillDirty         = DraftSyncPending
                        | otherwise          = DraftSyncIdle

                    nextRestoredDocId :: Maybe DocumentId
                    nextRestoredDocId
                        | not isSameSelected = state.restoredDraftDocId
                        | stillDirty         =
                            if idChanged && state.restoredDraftDocId == Just savedId
                                then Just doc.id
                                else state.restoredDraftDocId
                        | otherwise          = Nothing

                    nextStalePrompt :: Maybe StoredDraft
                    nextStalePrompt =
                        if isSameSelected then Nothing else state.staleDraftPrompt
                in  (if isSameSelected then syncDirtyFlagsKeepPending else id) state
                        { savingDocument      = Nothing
                        , savingBaseDocument  = Nothing
                        , savingRevisionNote  = Nothing
                        , savingSnapshotLabel = Nothing
                        , documentSummaries   = nextSummaries
                        , selectedDocument   = if isSameSelected then Just doc else state.selectedDocument
                        , draft              = nextDraft
                        , storedDrafts       = nextStoredDrafts
                        , draftSyncState     = nextDraftSyncState
                        , restoredDraftDocId = nextRestoredDocId
                        , staleDraftPrompt   = nextStalePrompt
                        , diffBeforeSave     =
                            if isSameSelected
                                then closeDiffBeforeSaveState state.diffBeforeSave
                                else state.diffBeforeSave
                        , connectionStatus   = ConnOnline
                        , networkStatus      = NetworkOnline
                        , lastError          = Nothing
                        }
                        & setAutoDismissNotice msgs.noticeSaved
            Left err ->
                state
                    { savingDocument      = Nothing
                    , savingBaseDocument  = Nothing
                    , savingRevisionNote  = Nothing
                    , savingSnapshotLabel = Nothing
                    , lastError           = Just (formatApiClientError msgs err)
                    }
    _ -> state

-- | ピン留め状態のみを置き換えた新しい 'Document' を返す。
setDocPinned :: Bool -> Document -> Document
setDocPinned nextPinned doc = Document
    { id        = doc.id
    , title     = doc.title
    , body      = doc.body
    , format    = doc.format
    , folder    = doc.folder
    , tags      = doc.tags
    , isPinned  = nextPinned
    , revision  = doc.revision
    , createdAt = doc.createdAt
    , updatedAt = doc.updatedAt
    , deletedAt = doc.deletedAt
    }

-- | ピン留め状態のみを置き換えた新しい 'DocumentSummary' を返す。
setSummaryPinned :: Bool -> DocumentSummary -> DocumentSummary
setSummaryPinned nextPinned summary = DocumentSummary
    { id        = summary.id
    , title     = summary.title
    , format    = summary.format
    , folder    = summary.folder
    , tags      = summary.tags
    , isPinned  = nextPinned
    , revision  = summary.revision
    , createdAt = summary.createdAt
    , updatedAt = summary.updatedAt
    , deletedAt = summary.deletedAt
    }

-- | 指定文書のピン留め状態を一覧・選択文書・キャッシュへ一貫反映し、現在のソート順（ピン優先）で再整列する。
-- 編集中ドラフトやダーティ状態は一切変更しない。
applyPinFlagToState :: DocumentId -> Bool -> ClientState -> ClientState
applyPinFlagToState targetId nextPinned state =
    let nextSummaries :: [DocumentSummary]
        nextSummaries =
            if any (\ item -> item.id == targetId) state.documentSummaries
                then sortDocumentSummaries state.filterState.sortOrder
                    (map (\ item -> if item.id == targetId then setSummaryPinned nextPinned item else item) state.documentSummaries)
                else state.documentSummaries

        nextSelected :: Maybe Document
        nextSelected = case state.selectedDocument of
            Just sel | sel.id == targetId -> Just (setDocPinned nextPinned sel)
            other                         -> other

        nextCachedDocs :: Map DocumentId CachedDocument
        nextCachedDocs = Map.adjust (\ cd -> cd { document = setDocPinned nextPinned cd.document }) targetId state.cachedDocuments

        nextCachedSummaries :: Map DocumentId CachedDocumentSummary
        nextCachedSummaries = Map.adjust (\ cs -> CachedDocumentSummary cs.ownerId (setSummaryPinned nextPinned cs.summary) cs.cachedAt) targetId state.cachedDocSummaries
    in  state
            { documentSummaries  = nextSummaries
            , selectedDocument   = nextSelected
            , cachedDocuments    = nextCachedDocs
            , cachedDocSummaries = nextCachedSummaries
            }

-- | 軽量ピン留め切替 (@PUT /api/documents/{id}/pin@) の応答をクライアント状態へ反映する。
-- 編集中のドラフトやリビジョン番号・@updated_at@ を壊さず一覧をピン留め優先で即座に再整列する。
applyDocumentPinned ::
       UiMessages
    -> DocumentId
    -> Either ApiClientError DocumentSummary
    -> ClientState
    -> ClientState
applyDocumentPinned msgs targetId result state = case result of
    Right updatedSummary ->
        let nextPin :: Bool
            nextPin = updatedSummary.isPinned

            noticeMsg :: Text
            noticeMsg =
                if nextPin
                    then msgs.organizeUi.noticeDocumentPinned
                    else msgs.organizeUi.noticeDocumentUnpinned

            -- サーバ側ピン留めが確定したため、同文書の未同期編集キューに残っていた旧ピン指定をクリアして巻き戻りを防ぐ
            nextPending :: Map DocumentId PendingSyncSave
            nextPending = Map.adjust
                (\ ps -> PendingSyncSave
                    { docId         = ps.docId
                    , ownerId       = ps.ownerId
                    , title         = ps.title
                    , body          = ps.body
                    , format        = ps.format
                    , folder        = ps.folder
                    , tags          = ps.tags
                    , isPinned      = Nothing
                    , baseRevision  = ps.baseRevision
                    , baseUpdatedAt = ps.baseUpdatedAt
                    , baseMetadata  = fmap (\ bm -> BaseMetadataSnapshot bm.folder bm.tags (Just nextPin)) ps.baseMetadata
                    , isLocalCreate = ps.isLocalCreate
                    , queuedAt      = ps.queuedAt
                    , revisionNote  = ps.revisionNote
                    , snapshotLabel = ps.snapshotLabel
                    }
                )
                targetId
                state.pendingSaves

            updated :: ClientState
            updated = (applyPinFlagToState targetId nextPin state)
                { pinningDocIds    = Set.delete targetId state.pinningDocIds
                , pendingSaves     = nextPending
                , connectionStatus = ConnOnline
                , networkStatus    = NetworkOnline
                , lastError        = Nothing
                }
        in  setAutoDismissNotice noticeMsg updated
    Left err ->
        state
            { pinningDocIds = Set.delete targetId state.pinningDocIds
            , lastError     = Just (formatApiClientError msgs err)
            }

-- | 論理削除 (ゴミ箱移動) の応答をクライアント状態へ反映する。
applyDocumentSoftDeleted ::
       UiMessages
    -> DocumentId
    -> Either ApiClientError Document
    -> ClientState
    -> ClientState
applyDocumentSoftDeleted msgs targetId result state = case result of
    Right doc ->
        let remaining :: [DocumentSummary]
            remaining = filter (\ item -> item.id /= targetId) state.documentSummaries

            nextSummaries :: [DocumentSummary]
            nextSummaries = case state.filterState.status of
                StatusActive  -> remaining
                StatusTrashed -> sortDocumentSummaries state.filterState.sortOrder (toDocumentSummary doc : remaining)
                StatusAll     -> sortDocumentSummaries state.filterState.sortOrder (toDocumentSummary doc : remaining)

            removedCount :: Int
            removedCount = length state.documentSummaries - length remaining

            nextTotal :: Int
            nextTotal = case state.filterState.status of
                StatusActive -> max 0 (state.totalDocuments - removedCount)
                _            -> state.totalDocuments

            nextServerOffset :: Int
            nextServerOffset = case state.filterState.status of
                StatusActive | not (isLocalDocumentId targetId) ->
                    max 0 (state.serverListOffset - removedCount)
                _ -> state.serverListOffset

            wasSelected :: Bool
            wasSelected = fmap (.id) state.selectedDocument == Just targetId
        in  (if wasSelected then clearDirtyFlags else id) state
                { mutatingDocumentId = Nothing
                , documentSummaries  = nextSummaries
                , totalDocuments     = nextTotal
                , serverListOffset   = nextServerOffset
                , selectedDocument   = if wasSelected then Nothing else state.selectedDocument
                , draft              = if wasSelected then emptyEditorDraft else state.draft
                , storedDrafts       = Map.delete targetId state.storedDrafts
                , quickPalette = state.quickPalette { recentDocIds       = removeMruItem targetId state.quickPalette.recentDocIds }
                , draftSyncState     = if wasSelected then DraftSyncIdle else state.draftSyncState
                , restoredDraftDocId = if wasSelected then Nothing else state.restoredDraftDocId
                , staleDraftPrompt   = if wasSelected then Nothing else state.staleDraftPrompt
                , editorStats        = if wasSelected then emptyEditorStats else state.editorStats
                , canUndo             = not wasSelected && state.canUndo
                , canRedo             = not wasSelected && state.canRedo
                , revisionHistory     = if wasSelected then resetRevisionHistory state.revisionHistory else state.revisionHistory
                , extRuntime = state.extRuntime
                    { extensionsPanelOpen = not wasSelected && state.extRuntime.extensionsPanelOpen
                    , lintDiagnostics     = if wasSelected then [] else state.extRuntime.lintDiagnostics
                    , lintPanelOpen       = not wasSelected && state.extRuntime.lintPanelOpen
                    , extParamPrompt      = if wasSelected then Nothing else state.extRuntime.extParamPrompt
                    }
                , diffBeforeSave      = if wasSelected then closeDiffBeforeSaveState state.diffBeforeSave else state.diffBeforeSave
                , mobilePane          = if wasSelected then PaneList else state.mobilePane
                , lastError          = Nothing
                }
                & setAutoDismissNotice msgs.noticeMovedToTrash
    Left err ->
        state
            { mutatingDocumentId = Nothing
            , lastError          = Just (formatApiClientError msgs err)
            }

-- | ゴミ箱からの復元応答をクライアント状態へ反映する。
applyDocumentRestored ::
       UiMessages
    -> DocumentId
    -> Either ApiClientError Document
    -> ClientState
    -> ClientState
applyDocumentRestored msgs targetId result state = case result of
    Right doc ->
        let remaining :: [DocumentSummary]
            remaining = filter (\ item -> item.id /= targetId) state.documentSummaries

            nextSummaries :: [DocumentSummary]
            nextSummaries = case state.filterState.status of
                StatusTrashed -> remaining
                StatusActive  -> sortDocumentSummaries state.filterState.sortOrder (toDocumentSummary doc : remaining)
                StatusAll     -> sortDocumentSummaries state.filterState.sortOrder (toDocumentSummary doc : remaining)

            removedCount :: Int
            removedCount = length state.documentSummaries - length remaining

            nextTotal :: Int
            nextTotal = case state.filterState.status of
                StatusTrashed -> max 0 (state.totalDocuments - removedCount)
                _             -> state.totalDocuments

            nextServerOffset :: Int
            nextServerOffset = case state.filterState.status of
                StatusTrashed | not (isLocalDocumentId targetId) ->
                    max 0 (state.serverListOffset - removedCount)
                _ -> state.serverListOffset

            wasSelected :: Bool
            wasSelected = fmap (.id) state.selectedDocument == Just targetId
        in  (if wasSelected then clearDirtyFlags else id) state
                { mutatingDocumentId = Nothing
                , documentSummaries  = nextSummaries
                , totalDocuments     = nextTotal
                , serverListOffset   = nextServerOffset
                , selectedDocument   = if wasSelected then Just doc else state.selectedDocument
                , draft              = if wasSelected then draftFromDocument doc else state.draft
                , editorSyncVersion  = if wasSelected then state.editorSyncVersion + 1 else state.editorSyncVersion
                , lastError          = Nothing
                }
                & setAutoDismissNotice msgs.noticeRestored
    Left err ->
        state
            { mutatingDocumentId = Nothing
            , lastError          = Just (formatApiClientError msgs err)
            }

-- | 完全削除応答をクライアント状態へ反映する。
applyDocumentPermanentlyDeleted ::
       UiMessages
    -> DocumentId
    -> Either ApiClientError ()
    -> ClientState
    -> ClientState
applyDocumentPermanentlyDeleted msgs targetId result state = case result of
    Right () ->
        let remaining :: [DocumentSummary]
            remaining = filter (\ item -> item.id /= targetId) state.documentSummaries

            removedCount :: Int
            removedCount = length state.documentSummaries - length remaining

            nextServerOffset :: Int
            nextServerOffset =
                if isLocalDocumentId targetId
                    then state.serverListOffset
                    else max 0 (state.serverListOffset - removedCount)

            wasSelected :: Bool
            wasSelected = fmap (.id) state.selectedDocument == Just targetId
        in  (if wasSelected then clearDirtyFlags else id) state
                { mutatingDocumentId     = Nothing
                , confirmPermanentDelete = Nothing
                , documentSummaries      = remaining
                , totalDocuments         = max 0 (state.totalDocuments - removedCount)
                , serverListOffset       = nextServerOffset
                , selectedDocument       = if wasSelected then Nothing else state.selectedDocument
                , draft                  = if wasSelected then emptyEditorDraft else state.draft
                , storedDrafts           = Map.delete targetId state.storedDrafts
                , quickPalette = state.quickPalette { recentDocIds           = removeMruItem targetId state.quickPalette.recentDocIds }
                , draftSyncState         = if wasSelected then DraftSyncIdle else state.draftSyncState
                , restoredDraftDocId     = if wasSelected then Nothing else state.restoredDraftDocId
                , staleDraftPrompt       = if wasSelected then Nothing else state.staleDraftPrompt
                , editorStats            = if wasSelected then emptyEditorStats else state.editorStats
                , canUndo                = not wasSelected && state.canUndo
                , canRedo                = not wasSelected && state.canRedo
                , revisionHistory        = if wasSelected then resetRevisionHistory state.revisionHistory else state.revisionHistory
                , extRuntime = state.extRuntime { extensionsPanelOpen    = not wasSelected && state.extRuntime.extensionsPanelOpen }
                , mobilePane             = if wasSelected then PaneList else state.mobilePane
                , lastError              = Nothing
                }
                & setAutoDismissNotice msgs.noticePermanentlyDeleted
    Left err ->
        state
            { mutatingDocumentId     = Nothing
            , confirmPermanentDelete = Nothing
            , lastError              = Just (formatApiClientError msgs err)
            }

-- | リビジョン履歴一覧 (@GET /api/documents/{id}/revisions@) の応答をクライアント状態へ反映する。
-- パネルが閉じられている場合・対象文書が変わっていた場合・一覧世代番号が一致しない陳腐応答は無視する。
applyRevisionListLoaded ::
       UiMessages
    -> Int
    -> DocumentId
    -> Bool
    -> Either ApiClientError RevisionListResponse
    -> ClientState
    -> ClientState
applyRevisionListLoaded msgs reqSeq docId isAppend result state
    | not state.revisionHistory.isHistoryOpen         = state
    | reqSeq /= state.revisionHistory.listRequestSeq  = state
    | state.revisionHistory.documentId /= Just docId  = state
    | fmap (.id) state.selectedDocument /= Just docId = state
    | otherwise = case result of
        Right res ->
            let rh :: RevisionHistoryState
                rh = state.revisionHistory

                mergedRevisions :: [RevisionSummary]
                mergedRevisions
                    | isAppend =
                        let existingNums :: [RevisionNumber]
                            existingNums = map (.revision) rh.revisions
                        in  rh.revisions <> filter (\ item -> item.revision `notElem` existingNums) res.revisions
                    | otherwise = res.revisions

                stillHasSelected :: Bool
                stillHasSelected = case rh.selectedRevision of
                    Nothing  -> False
                    Just rev -> any (\ item -> item.revision == rev) mergedRevisions

                nextSelected :: Maybe RevisionNumber
                nextSelected
                    | stillHasSelected = rh.selectedRevision
                    | otherwise        = case mergedRevisions of
                        firstRev : _ -> Just firstRev.revision
                        []           -> Nothing

                nextDetail :: Maybe RevisionDetail
                nextDetail = case (nextSelected, rh.revisionDetail) of
                    (Just sel, Just detail)
                        | detail.documentId == docId && detail.revision == sel -> Just detail
                    _ -> Nothing
            in  state
                    { revisionHistory = rh
                        { isLoadingList    = False
                        , isLoadingMore    = False
                        , revisions        = mergedRevisions
                        , totalRevisions   = res.total
                        , selectedRevision = nextSelected
                        , revisionDetail   = nextDetail
                        }
                    , lastError = Nothing
                    }
        Left err ->
            state
                { revisionHistory = state.revisionHistory
                    { isLoadingList = False
                    , isLoadingMore = False
                    }
                , lastError = Just (formatApiClientError msgs err)
                }

-- | 特定リビジョン詳細 (@GET /api/documents/{id}/revisions/{revision}@) の応答を状態へ反映する。
-- パネルが閉じられている場合・詳細世代番号・対象文書 ID・選択中リビジョン番号が一致しない陳腐応答は無視する。
applyRevisionDetailLoaded ::
       UiMessages
    -> Int
    -> DocumentId
    -> RevisionNumber
    -> Either ApiClientError RevisionDetail
    -> ClientState
    -> ClientState
applyRevisionDetailLoaded msgs reqSeq docId revNo result state
    | not state.revisionHistory.isHistoryOpen              = state
    | reqSeq /= state.revisionHistory.detailRequestSeq     = state
    | state.revisionHistory.documentId /= Just docId       = state
    | state.revisionHistory.selectedRevision /= Just revNo = state
    | otherwise = case result of
        Right detail ->
            let rh :: RevisionHistoryState
                rh = state.revisionHistory

                (draftParsed, draftAdd, draftRem) =
                    if rh.activeTab == RevTabDraftDiff
                        then computeRevisionDraftDiff rh.draftDiffContext detail.body state.draft
                        else (rh.draftDiffParsed, rh.draftDiffAdded, rh.draftDiffRemoved)
            in  state
                    { revisionHistory = rh
                        { isLoadingDetail  = False
                        , revisionDetail   = Just detail
                        , draftDiffParsed  = draftParsed
                        , draftDiffAdded   = draftAdd
                        , draftDiffRemoved = draftRem
                        , bodyDisplayLimit = defaultRevBodyDisplayLimit
                        , diffLineLimit    = defaultDiffLineLimit
                        }
                    , lastError = Nothing
                    }
        Left err ->
            state
                { revisionHistory = state.revisionHistory
                    { isLoadingDetail = False
                    , revisionDetail  = Nothing
                    }
                , lastError = Just (formatApiClientError msgs err)
                }

-- | 既存リビジョンメタデータ更新 (@PUT /api/documents/{id}/revisions/{revision}/metadata@) の応答を状態へ反映する (M68 Phase 1)。
applyRevisionMetaSaved ::
       UiMessages
    -> DocumentId
    -> RevisionNumber
    -> Either ApiClientError RevisionSummary
    -> ClientState
    -> ClientState
applyRevisionMetaSaved msgs docId revNo result state
    | not state.revisionHistory.isHistoryOpen        = state
    | state.revisionHistory.documentId /= Just docId = state
    | otherwise = case result of
        Right updatedSummary ->
            let rh :: RevisionHistoryState
                rh = state.revisionHistory

                replaceOrFilter :: RevisionSummary -> [RevisionSummary]
                replaceOrFilter item
                    | item.revision /= revNo = [item]
                    | rh.namedOnly && isNothing updatedSummary.snapshotLabel = []
                    | otherwise = [updatedSummary]

                nextRevisions :: [RevisionSummary]
                nextRevisions = concatMap replaceOrFilter rh.revisions

                removedFromNamed :: Bool
                removedFromNamed =
                    rh.namedOnly
                        && isNothing updatedSummary.snapshotLabel
                        && any (\ item -> item.revision == revNo) rh.revisions

                nextTotal :: Int
                nextTotal
                    | removedFromNamed = max 0 (rh.totalRevisions - 1)
                    | otherwise        = rh.totalRevisions

                nextDetail :: Maybe RevisionDetail
                nextDetail = case rh.revisionDetail of
                    Just detail
                        | detail.documentId == docId && detail.revision == revNo ->
                            Just RevisionDetail
                                { id               = detail.id
                                , documentId       = detail.documentId
                                , revision         = detail.revision
                                , parentRevisionId = detail.parentRevisionId
                                , title            = detail.title
                                , body             = detail.body
                                , format           = detail.format
                                , diff             = detail.diff
                                , contentHash      = detail.contentHash
                                , createdAt        = detail.createdAt
                                , note             = updatedSummary.note
                                , snapshotLabel    = updatedSummary.snapshotLabel
                                , addedLines       = detail.addedLines
                                , removedLines     = detail.removedLines
                                }
                    other -> other
            in  setAutoDismissNotice msgs.diffUi.noticeRevisionMetaSaved state
                    { revisionHistory = rh
                        { revisions      = nextRevisions
                        , totalRevisions = nextTotal
                        , revisionDetail = nextDetail
                        , editingMetaRev = Nothing
                        , editMetaError  = Nothing
                        , isSavingMeta   = False
                        }
                    , lastError = Nothing
                    }
        Left err ->
            let errMsg :: Text
                errMsg = formatApiClientError msgs err
            in  state
                    { revisionHistory = state.revisionHistory
                        { isSavingMeta  = False
                        , editMetaError = Just errMsg
                        }
                    , lastError = Just errMsg
                    }

-- | 任意 2 リビジョン比較 (@GET /api/documents/{id}/revisions/compare@) の応答を状態へ純粋に反映する。
-- パネルが閉じられている場合・比較世代番号・対象文書 ID が一致しない陳腐応答は無視する。
applyRevisionCompareLoaded ::
       UiMessages
    -> Int
    -> DocumentId
    -> Either ApiClientError RevisionCompareResponse
    -> ClientState
    -> ClientState
applyRevisionCompareLoaded msgs reqSeq docId result state
    | not state.revisionHistory.isHistoryOpen           = state
    | reqSeq /= state.revisionHistory.compareRequestSeq = state
    | state.revisionHistory.documentId /= Just docId    = state
    | otherwise = case result of
        Right cmpRes ->
            state
                { revisionHistory = state.revisionHistory
                    { isLoadingCompare = False
                    , compareResult    = Just cmpRes
                    , diffLineLimit    = defaultDiffLineLimit
                    }
                , lastError = Nothing
                }
        Left err ->
            state
                { revisionHistory = state.revisionHistory
                    { isLoadingCompare = False
                    , compareResult    = Nothing
                    }
                , lastError = Just (formatApiClientError msgs err)
                }

-- | 過去リビジョン復元 (@POST /api/documents/{id}/revisions/{revision}/restore@) の応答を状態へ反映する。
-- 進行中の復元対象文書 ID ('restoringRevisionDoc') と一致しない陳腐応答は無視する。
-- 成功時は本文・タイトル・形式を復元済み最新文書へ同期し、未保存ローカルドラフトを破棄する。
applyRevisionRestored ::
       UiMessages
    -> DocumentId
    -> Either ApiClientError Document
    -> ClientState
    -> ClientState
applyRevisionRestored msgs targetId result state
    | state.restoringRevisionDoc /= Just targetId = state
    | otherwise = case result of
        Right doc ->
            let summary :: DocumentSummary
                summary = toDocumentSummary doc

                nextSummaries :: [DocumentSummary]
                nextSummaries = case state.filterState.status of
                    StatusTrashed -> state.documentSummaries
                    _             ->
                        if any (\ item -> item.id == doc.id) state.documentSummaries
                            then sortDocumentSummaries state.filterState.sortOrder (summary : filter (\ item -> item.id /= doc.id) state.documentSummaries)
                            else state.documentSummaries

                isSameSelected :: Bool
                isSameSelected = fmap (.id) state.selectedDocument == Just targetId

                restoredDraft :: EditorDraft
                restoredDraft = draftFromDocument doc

                nextRevisionHistory :: RevisionHistoryState
                nextRevisionHistory = state.revisionHistory
                    { confirmRestoreRev = Nothing
                    , selectedRevision  = if isSameSelected then Just doc.revision else state.revisionHistory.selectedRevision
                    , revisionDetail    = if isSameSelected then Nothing else state.revisionHistory.revisionDetail
                    , editingMetaRev    = Nothing
                    , editNoteInput     = ""
                    , editLabelInput    = ""
                    , editMetaError     = Nothing
                    , isSavingMeta      = False
                    }
            in  (if isSameSelected then clearDirtyFlags else id) state
                    { restoringRevisionDoc = Nothing
                    , documentSummaries    = nextSummaries
                    , selectedDocument     = if isSameSelected then Just doc else state.selectedDocument
                    , draft                = if isSameSelected then restoredDraft else state.draft
                    , storedDrafts             = Map.delete targetId state.storedDrafts
                    , pendingSaves             = Map.delete targetId state.pendingSaves
                    , syncConflicts            = Map.delete targetId state.syncConflicts
                    , syncSkippedDocIds        = Set.delete targetId state.syncSkippedDocIds
                    , failedOfflineWriteDocIds = Set.delete targetId state.failedOfflineWriteDocIds
                    , pendingSaveRollbacks     = Map.delete targetId state.pendingSaveRollbacks
                    , conflictWriteRollbacks   = Map.delete targetId state.conflictWriteRollbacks
                    , draftSyncState       = if isSameSelected then DraftSyncIdle else state.draftSyncState
                    , restoredDraftDocId   = if isSameSelected then Nothing else state.restoredDraftDocId
                    , staleDraftPrompt     = if isSameSelected then Nothing else state.staleDraftPrompt
                    , editorSyncVersion    = if isSameSelected then state.editorSyncVersion + 1 else state.editorSyncVersion
                    , editorStats          = if isSameSelected then computeTextStats (toText doc.body) else state.editorStats
                    , editorViewMode          = if isSameSelected then normalizeViewMode doc.format state.editorViewMode else state.editorViewMode
                    , splitFallbackSuppressed = state.splitFallbackSuppressed
                    , canUndo                 = not isSameSelected && state.canUndo
                    , canRedo              = not isSameSelected && state.canRedo
                    , revisionHistory      = nextRevisionHistory
                    , extRuntime = state.extRuntime
                        { lintDiagnostics      = if isSameSelected then [] else state.extRuntime.lintDiagnostics
                        , extParamPrompt       = if isSameSelected then Nothing else state.extRuntime.extParamPrompt
                        }
                    , lastError            = Nothing
                    }
                    & setAutoDismissNotice msgs.noticeRevisionRestored
        Left err ->
            state
                { restoringRevisionDoc = Nothing
                , revisionHistory      = state.revisionHistory { confirmRestoreRev = Nothing }
                , lastError            = Just (formatApiClientError msgs err)
                }

-- | エディタから届いた本文イベントの送信元 (@docId@, @syncVersion@) が現在の選択文書と整合するか検証する。
-- @Nothing@ のフィールドは検証を省略し、指定がある場合のみ厳密一致を要求する。
matchesEditorOrigin :: Document -> ClientState -> Maybe Text -> Maybe Int -> Bool
matchesEditorOrigin doc state mDocId mSyncVer =
    let docMatches :: Bool
        docMatches = case mDocId of
            Nothing  -> True
            Just did -> did == toText doc.id

        verMatches :: Bool
        verMatches = case mSyncVer of
            Nothing  -> True
            Just ver -> ver == state.editorSyncVersion
    in  docMatches && verMatches

-- | CodeMirror 6 から受信したイベントを状態へ純粋に反映する (保存ショートカット実行は MVU 側で処理)。
applyEditorEvent :: EditorEvent -> ClientState -> ClientState
applyEditorEvent evt state = case evt of
    EvtBodyDirty stats mDocId mSyncVer ->
        case state.selectedDocument of
            Just doc
                | not (isTrashed doc) && matchesEditorOrigin doc state mDocId mSyncVer ->
                    clearAutoDismissNotice state
                        { hasPendingEditorBody = True
                        , editorStats          = stats
                        }
            _ ->
                state
    EvtBodyChanged nextBodyText stats mDocId mSyncVer ->
        case state.selectedDocument of
            Just doc
                | not (isTrashed doc) && matchesEditorOrigin doc state mDocId mSyncVer ->
                    let nextBody :: DocumentBody
                        nextBody = DocumentBody nextBodyText
                        bodyChanged :: Bool
                        bodyChanged = nextBody /= state.draft.body
                    in  clearAutoDismissNotice $ syncBodyDirtyFlag state
                            { draft           = setDraftBody nextBody state.draft
                            , editorStats     = stats
                            , extRuntime = state.extRuntime { lintDiagnostics = if bodyChanged then [] else state.extRuntime.lintDiagnostics }
                            }
            _ ->
                state
    EvtCursorMoved stats ->
        state { editorStats = stats }
    EvtCursorPositionChanged{} ->
        state
    EvtSaveShortcut ->
        state
    EvtOpenSearch showRep mInitQuery ->
        let isEditable :: Bool
            isEditable = maybe False (not . isTrashed) state.selectedDocument && state.editorViewMode /= ModePreview
            nextQuery :: Text
            nextQuery = case mInitQuery of
                Just q | not (Txt.null q) -> q
                _                         -> state.searchPanel.query
        in  syncPreviewSearchStatus Nothing state
                { searchPanel = state.searchPanel
                    { isOpen      = True
                    , showReplace = isEditable && (showRep || state.searchPanel.showReplace)
                    , query       = nextQuery
                    }
                }
    EvtCloseSearch ->
        state
            { searchPanel = state.searchPanel { isOpen = False }
            }
    EvtPreviewFindStep{} ->
        state
    EvtSearchStatus status ->
        state
            { searchPanel = setSearchStatus status state.searchPanel
            }
    EvtHistoryState undoable redoable ->
        state
            { canUndo = undoable
            , canRedo = redoable
            }
    EvtOpenCommandPalette ->
        state
    EvtOpenQuickSwitcher ->
        state
    EvtPaletteKeyNav{} ->
        state
    EvtTogglePreview ->
        state
    EvtToggleOutline ->
        state
    EvtToggleZenMode ->
        state
    EvtSplitRatioChanged{} ->
        state
    EvtOpenShortcutsHelp ->
        state
    EvtRunExtensionShortcut{} ->
        state
    EvtShortcutKeyRecorded{} ->
        state
    EvtShortcutRecordCancelled ->
        state
    EvtShortcutRecordUnsupported{} ->
        state
    EvtMacroToggleRecordShortcut ->
        state
    EvtMacroPlayOnceShortcut ->
        state
    EvtMacroPlayRepeatShortcut ->
        state
    EvtMacroOpenManagerShortcut ->
        state
    EvtMacroPlaySlotShortcut{} ->
        state
    EvtBuiltinShortcut{} ->
        state
    EvtHardwareKeyboardDetected ->
        state { hasExternalKeyboard = True }
    EvtMacroRecordingStateChanged{} ->
        state
    EvtMacroRecorded{} ->
        state
    EvtMacroReplayNeedExtension{} ->
        state
    EvtMacroReplayFinished{} ->
        state

