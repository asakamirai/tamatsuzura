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
    )
import           TamaTsuzura.Client.Ids
    ( DocsListTag
    , ReqSeq
    , RevisionCompareTag
    , RevisionDetailTag
    , RevisionListTag
    , SessionSeq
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
    , UserId
    )
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentBody(..)
    , DocumentFormat(..)
    , DocumentId
    , DocumentLifecycle(..)
    , DocumentSummary(..)
    , RevisionNumber
    , Tag
    , isTrashed
    , toDocumentSummary
    , withDocumentSummary
    )
import           TamaTsuzura.Common.Quantity     (nonNegativeIntValue)
import           TamaTsuzura.Common.Markdown.Syntax
    ( splitAtUtf16Advance
    , utf16Length
    )
import           TamaTsuzura.Common.Revision
    ( RevisionCompareResponse(..)
    , RevisionDetail(..)
    , RevisionListResponse(..)
    , RevisionSummary(..)
    )
import           TamaTsuzura.Common.Search       (SearchMatchInfo)
import           TamaTsuzura.Common.ToText       (ToText(..))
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
    , LocalizedText
    , PatchField(..)
    , TextSelection(..)
    , findExtensionCommand
    , hasMetadataPatchChanges
    , isMarkdownOnlyScope
    , profileProducesDiagnostics
    , profileSupportsSaveHook
    , runExtensionCommand
    )

import           TamaTsuzura.Client.State
    ( NoticePersistence(..)
    , ConnectionStatus(..)
    , AuthFormMode(..)
    , AuthFormState(..)
    , emptyAuthFormState
    , WorkspaceAuthMode(..)
    , DeviceState(..)
    , WorkspaceState(..)
    , SessionState(..)
    , authModeSession
    , authModeUserId
    , workspaceMaybe
    , modifyDevice
    , modifyWorkspace
    , modifyWorkspaceWithDevice
    , MobilePane(..)
    , EditorViewMode(..)
    , SettingsTab(..)
    , InspectorTab(..)
    , FilterState(..)
    , filterStateToOfflineFilter
    , ActiveSaveOp(..)
    , ConfirmDialog(..)
    , clearConfirmIf
    , isConfirmRestoreRevision
    , ActiveModal(..)
    , isExtParamPromptModal
    , closeModalIf
    , closeDiffBeforeSaveModal
    , LruCache(..)
    , lruAdjust
    , lruToList
    , lruUnionMissing
    , ActiveEditor(..)
    , mkActiveEditor
    , selectedDocId
    , activeDraftOrEmpty
    , activeEditorStatsOrEmpty
    , mapActiveEditor
    , EditorDraft(..)
    , DraftReconcileResult(..)
    , SearchPanelState(..)
    , emptySearchPanelState
    , RevisionDetailTab(..)
    , RevisionHistoryState(..)
    , resetRevisionHistory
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
    , mkCleanActiveEditor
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
    -> SessionSeq
    -> Either ApiClientError AuthSessionResponse
    -> ClientState
    -> ClientState
applyAuthSessionChecked msgs seqNo result state
    | seqNo /= state.device.authSessionSeq = state
    | otherwise = case result of
        Right session ->
            modifyDevice (\ d -> d { connectionStatus = ConnOnline, networkStatus = NetworkOnline })
                (resetWorkspaceForAuthenticated session Nothing state)
        Left err
            | isUnauthorizedError err ->
                modifyDevice (\ d -> d { connectionStatus = ConnOnline, networkStatus = NetworkOnline })
                    (resetWorkspaceForUnauthenticated emptyAuthFormState Nothing Nothing state)
            | otherwise ->
                resetWorkspaceForUnauthenticated
                    emptyAuthFormState
                    (Just (formatApiClientError msgs err))
                    Nothing
                    state

-- | ログインまたは新規登録 API 応答を状態へ純粋に反映する。
applyAuthSubmitted ::
       UiMessages
    -> SessionSeq
    -> AuthFormMode
    -> Either ApiClientError AuthSessionResponse
    -> ClientState
    -> ClientState
applyAuthSubmitted msgs seqNo submittedMode result state
    | seqNo /= state.device.authSessionSeq = state
    | otherwise = case result of
        Right session ->
            let noticeText :: Text
                noticeText = case submittedMode of
                    AuthModeLogin    -> msgs.noticeLoggedIn
                    AuthModeRegister -> msgs.noticeRegistered
            in  modifyDevice (\ d -> d { connectionStatus = ConnOnline, networkStatus = NetworkOnline })
                    (resetWorkspaceForAuthenticated session (Just (NoticeAutoDismiss, noticeText)) state)
        Left err ->
            let errText :: Text
                errText = case submittedMode of
                    AuthModeLogin    -> formatLoginApiError msgs err
                    AuthModeRegister -> formatRegisterApiError msgs err
            in  case state.session of
                    SessionUnauthenticated form mTab menuOpen ->
                        let forceLogin :: Bool
                            forceLogin = not state.device.registrationEnabled && form.mode == AuthModeRegister

                            nextForm :: AuthFormState
                            nextForm = form
                                { mode                 = if forceLogin then AuthModeLogin else form.mode
                                , passwordConfirmInput = if forceLogin then "" else form.passwordConfirmInput
                                , showPassword         = False
                                , showPasswordConfirm  = False
                                , isSubmitting         = False
                                , formError            = Just errText
                                }
                        in  state { session = SessionUnauthenticated nextForm mTab menuOpen }
                    _ ->
                        let nextForm :: AuthFormState
                            nextForm = emptyAuthFormState
                                { mode      = submittedMode
                                , formError = Just errText
                                }
                        in  state { session = SessionUnauthenticated nextForm Nothing False }

-- | 認証済みセッションの失効 (HTTP 401) を状態へ純粋に反映する。
-- すでに未認証状態へ遷移済みの場合はログインフォームの入力内容を保護するため何もしない。
applySessionExpired :: UiMessages -> ClientState -> ClientState
applySessionExpired msgs state = case state.session of
    SessionWorkspace{} ->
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
    , summary             :: !(Maybe LocalizedText)
      -- ^ コマンドが返した任意の多言語実行サマリ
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
    -> Either ExtensionError (ClientState, Maybe LocalizedText, Maybe TextSelection)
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
            let curDraft :: EditorDraft
                curDraft = activeDraftOrEmpty state

                curStats :: EditorStats
                curStats = activeEditorStatsOrEmpty state

                currentSel :: TextSelection
                currentSel = TextSelection
                    { anchor  = curStats.selectionStart
                    , headPos = curStats.selectionEnd
                    }

                cmdParams :: Map Text Text
                cmdParams = fromMaybe
                    (maybe Map.empty (\ ws -> Map.findWithDefault Map.empty (targetExtId, targetCmdId) ws.extRuntime.extensionParams) (workspaceMaybe state))
                    mOverrideParams

                isDiagCmd :: Bool
                isDiagCmd = maybe False (profileProducesDiagnostics . (.executionProfile)) (findExtensionCommand ext targetCmdId)

                ctx :: ExtensionContext
                ctx = ExtensionContext
                    { body      = curDraft.body
                    , format    = curDraft.format
                    , selection = Just currentSel
                    , params    = cmdParams
                    , docMeta   = Just (buildExtensionDocumentMeta curDraft)
                    , locale    = resolveStateLocale state
                    }
            in  case runExtensionCommand ext targetCmdId ctx of
                    Left err -> Left err
                    Right res ->
                        let bodyUnchanged :: Bool
                            bodyUnchanged = res.nextBody == curDraft.body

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
                                        template = if bodyUnchanged then curStats else baseStats
                                    in  template
                                            { selectionStart     = anchorU16
                                            , selectionEnd       = headU16
                                            , selectedCodePoints = countCodePointsInUtf16Range nextBodyText anchorU16 headU16
                                            }
                                Nothing
                                    | bodyUnchanged -> curStats
                                    | otherwise ->
                                        let anchorU16 :: Int
                                            anchorU16 = max 0 (min maxUtf16 curStats.selectionStart)
                                            headU16 :: Int
                                            headU16 = max 0 (min maxUtf16 curStats.selectionEnd)
                                        in  baseStats
                                                { selectionStart     = anchorU16
                                                , selectionEnd       = headU16
                                                , selectedCodePoints = countCodePointsInUtf16Range nextBodyText anchorU16 headU16
                                                }

                            draftWithBody :: EditorDraft
                            draftWithBody = setDraftBody res.nextBody curDraft

                            (draftFinal, metaDidChange) = case res.metaPatch of
                                Just patch | hasMetadataPatchChanges patch ->
                                    let patched :: EditorDraft
                                        patched = EditorDraft
                                            { titleInput  = case patch.patchTitle of
                                                KeepField  -> draftWithBody.titleInput
                                                SetField t -> t
                                            , body        = draftWithBody.body
                                            , format      = draftWithBody.format
                                            , folderInput = case patch.patchFolder of
                                                KeepField          -> draftWithBody.folderInput
                                                SetField Nothing   -> ""
                                                SetField (Just f)  -> f
                                            , tagsInput   = case patch.patchTags of
                                                KeepField   -> draftWithBody.tagsInput
                                                SetField ts -> Txt.intercalate ", " (filter (not . Txt.null) (map Txt.strip ts))
                                            }
                                    in  (patched, patched /= draftWithBody)
                                _ -> (draftWithBody, False)

                            shouldSyncEditor :: Bool
                            shouldSyncEditor = not bodyUnchanged || isJust res.nextSelection

                            syncDirty :: ClientState -> ClientState
                            syncDirty = if metaDidChange then syncAllDirtyFlags else syncBodyDirtyFlag

                            nextSt :: ClientState
                            nextSt = syncDirty
                                $ mapActiveEditor (\ ed -> ed { draft = draftFinal, editorStats = nextStats })
                                $ modifyDevice (\ d -> d { editorSyncVersion = if shouldSyncEditor then d.editorSyncVersion + 1 else d.editorSyncVersion }) state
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
runSaveHooksBeforeSave exts initState = case workspaceMaybe initState of
    Nothing     -> (initState, 0)
    Just initWs -> foldl' stepHook (initState, 0) initWs.extRuntime.saveHookCommands
  where
    stepHook :: (ClientState, Int) -> (ExtensionId, CommandId) -> (ClientState, Int)
    stepHook (st, !changedCount) (extId, cmdId) = case workspaceMaybe st of
        Nothing -> (st, changedCount)
        Just ws
            | not (Set.member extId ws.extRuntime.enabledExtensions) -> (st, changedCount)
            | otherwise -> case ws.activeEditor of
                Nothing -> (st, changedCount)
                Just ed -> case find (\ ext -> ext.metadata.extensionId == extId) exts of
                    Nothing -> (st, changedCount)
                    Just ext -> case findExtensionCommand ext cmdId of
                        Nothing -> (st, changedCount)
                        Just cmd
                            | not (profileSupportsSaveHook cmd.executionProfile) -> (st, changedCount)
                            | isMarkdownOnlyScope cmd.formatScope && ed.draft.format /= FormatMarkdown -> (st, changedCount)
                            | otherwise ->
                                let ctx :: ExtensionContext
                                    ctx = ExtensionContext
                                        { body      = ed.draft.body
                                        , format    = ed.draft.format
                                        , selection = Nothing
                                        , params    = Map.findWithDefault Map.empty (extId, cmdId) ws.extRuntime.extensionParams
                                        , docMeta   = Just (buildExtensionDocumentMeta ed.draft)
                                        , locale    = resolveStateLocale st
                                        }
                                in  case runExtensionCommand ext cmdId ctx of
                                        Right res | res.nextBody /= ed.draft.body ->
                                            let nextBodyText :: Text
                                                nextBodyText = toText res.nextBody
                                                nextSt :: ClientState
                                                nextSt = syncBodyDirtyFlag
                                                    $ mapActiveEditor
                                                        (\ curEd -> curEd
                                                            { draft       = setDraftBody res.nextBody curEd.draft
                                                            , editorStats = computeTextStats nextBodyText
                                                            }
                                                        )
                                                    $ modifyDevice (\ d -> d { editorSyncVersion = d.editorSyncVersion + 1 }) st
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
        repU16 = utf16Length replacement
    in  (prefix <> replacement <> suffix, actualStart, actualStart + repU16)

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
runExtensionCommandForMacroReplay msgs exts rid targetExtId targetCmdId mStepParams currentBody anc hd state =
    case workspaceMaybe state of
        Nothing ->
            MacroReplayExtResult
                { replayId  = rid
                , ok        = False
                , nextBody  = Nothing
                , selection = Nothing
                , errDetail = Just msgs.errExtensionNotEnabled
                }
        Just ws
            | not (Set.member targetExtId ws.extRuntime.enabledExtensions) ->
                MacroReplayExtResult
                    { replayId  = rid
                    , ok        = False
                    , nextBody  = Nothing
                    , selection = Nothing
                    , errDetail = Just msgs.errExtensionNotEnabled
                    }
            | otherwise -> case find (\ ext -> ext.metadata.extensionId == targetExtId) exts of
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
                        baseParams = Map.findWithDefault Map.empty (targetExtId, targetCmdId) ws.extRuntime.extensionParams
                        effectiveParams :: Map Text Text
                        effectiveParams = fromMaybe baseParams mStepParams
                        curDraft :: EditorDraft
                        curDraft = activeDraftOrEmpty state
                        ctx :: ExtensionContext
                        ctx = ExtensionContext
                            { body      = DocumentBody currentBody
                            , format    = curDraft.format
                            , selection = Just TextSelection { anchor = max 0 anc, headPos = max 0 hd }
                            , params    = effectiveParams
                            , docMeta   = Just (buildExtensionDocumentMeta curDraft)
                            , locale    = msgs.uiLocale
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
    let nextSession :: SessionState
        nextSession = case state.session of
            SessionUnauthenticated form mTab menuOpen
                | not form.isSubmitting
                    && not health.registrationEnabled
                    && form.mode == AuthModeRegister ->
                    SessionUnauthenticated
                        form
                            { mode                 = AuthModeLogin
                            , passwordConfirmInput = ""
                            , showPassword         = False
                            , showPasswordConfirm  = False
                            , formError            = Nothing
                            }
                        mTab
                        menuOpen
            other -> other
    in  ClientState
            { device = state.device
                { connectionStatus    = ConnOnline
                , networkStatus       = NetworkOnline
                , registrationEnabled = health.registrationEnabled
                }
            , session = nextSession
            }
applyHealthResult msgs (Left err) state =
    let formatted :: Text
        formatted = formatApiClientError msgs err

        suppressErrorBanner :: Bool
        suppressErrorBanner = case state.session of
            SessionWorkspace ModeOffline{} _     -> True
            SessionWorkspace ModeSwrPending{} _  -> True
            SessionUnauthenticated{} | isJust state.device.lastError -> True
            _                                    -> state.device.networkStatus == NetworkOffline && isNetworkError err
    in  modifyDevice
            (\ d -> d
                { connectionStatus = ConnError formatted
                , lastError        = if suppressErrorBanner then d.lastError else Just formatted
                }
            )
            state

-- | 文書一覧応答をクライアント状態へ純粋に反映する。
-- リクエスト世代番号が最新と一致しない古い応答は無視し、素早いタブ/フィルタ切替での上書きを防ぐ。
applyDocumentsResult ::
       UiMessages
    -> ReqSeq DocsListTag
    -> Either ApiClientError DocumentListResponse
    -> ClientState
    -> ClientState
applyDocumentsResult msgs reqSeq result state = case state.session of
    SessionWorkspace mode ws
        | reqSeq /= ws.listRequestSeq -> state
        | otherwise -> case result of
            Right res ->
                let dev :: DeviceState
                    dev = state.device

                    uid :: UserId
                    uid = authModeUserId mode

                    nextError :: Maybe Text
                    nextError = case dev.connectionStatus of
                        ConnError{}                                 -> dev.lastError
                        _ | isStickyRouteError msgs dev.lastError   -> dev.lastError
                        _                                           -> Nothing

                    -- オンライン復帰直後や同期スキップ/待機中に未同期の local-* 文書が一覧から消えないよう、
                    -- 稼働中タブ表示時は現在のフィルタ条件に一致する未同期 local-* サマリを合成維持する。
                    (localPendingSummaries, localPendingMatches) = case ws.filterState.status of
                        StatusTrashed -> ([], Map.empty)
                        _ ->
                            let localPendingIds :: Set DocumentId
                                localPendingIds = Set.filter isLocalDocumentId (Map.keysSet ws.pendingSaves)

                                localCachedDocs :: [CachedDocument]
                                localCachedDocs =
                                    [ cd
                                    | (docId, cd) <- lruToList ws.cachedDocLru
                                    , Set.member docId localPendingIds
                                    ]

                                offlineFlt :: OfflineDocumentFilter
                                offlineFlt = filterStateToOfflineFilter ws.filterState

                                localBodyMatched :: [DocumentSummary]
                                localBodyMatched = filterCachedDocumentsByFilter
                                    uid
                                    offlineFlt
                                    localCachedDocs

                                localSummaryOnly :: [CachedDocumentSummary]
                                localSummaryOnly =
                                    [ cs
                                    | (docId, cs) <- Map.toList (Map.difference ws.cachedDocSummaries ws.cachedDocLru.entries)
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

                    mergedSummaries :: [DocumentSummary]
                    mergedSummaries =
                        if null localPendingSummaries
                            then res.documents
                            else sortDocumentSummaries ws.filterState.sortOrder (localPendingSummaries <> res.documents)

                    mergedMatches :: Map DocumentId SearchMatchInfo
                    mergedMatches = Map.union res.searchMatches localPendingMatches
                in  ClientState
                        { device = dev
                            { networkStatus = NetworkOnline
                            , lastError     = nextError
                            }
                        , session = SessionWorkspace mode ws
                            { documentSummaries      = mergedSummaries
                            , savedSearch            = ws.savedSearch { listSearchMatches = mergedMatches }
                            , totalDocuments         = nonNegativeIntValue res.total + length localPendingSummaries
                            , serverListOffset       = length res.documents
                            , isLoadingDocuments     = False
                            , isLoadingMoreDocuments = False
                            , isServingOfflineCache  = False
                            }
                        }
            Left err
                | isNetworkError err ->
                    let dev :: DeviceState
                        dev = state.device

                        uid :: UserId
                        uid = authModeUserId mode

                        cachedSummaries :: [DocumentSummary]
                        cachedSummaries = filterOfflineSummariesForState uid state

                        cachedMatches :: Map DocumentId SearchMatchInfo
                        cachedMatches = computeOfflineSearchMatchesForState uid state

                        cachedTagCounts :: Map Tag Int
                        cachedTagCounts = collectCachedTagCountsByStatus uid ws.filterState.status ws.cachedDocSummaries

                        cachedTags :: [Tag]
                        cachedTags = collectCachedTagsByStatus uid ws.filterState.status ws.cachedDocSummaries

                        cachedFolderRes :: FolderListResponse
                        cachedFolderRes = collectFolderListFromSummaries uid ws.filterState.status ws.cachedDocSummaries

                        nextError :: Maybe Text
                        nextError = case dev.connectionStatus of
                            ConnError{} -> dev.lastError
                            _
                                | dev.networkStatus == NetworkOffline -> Nothing
                                | otherwise                           -> Just (formatApiClientError msgs err)
                    in  ClientState
                            { device = dev { lastError = nextError }
                            , session = SessionWorkspace mode ws
                                { documentSummaries      = cachedSummaries
                                , savedSearch            = ws.savedSearch { listSearchMatches = cachedMatches }
                                , totalDocuments         = length cachedSummaries
                                , serverListOffset       = 0
                                , availableTags          = cachedTags
                                , availableTagCounts     = cachedTagCounts
                                , availableFolders       = if null ws.availableFolders then cachedFolderRes.folders else ws.availableFolders
                                , folderCountsResponse   = if nonNegativeIntValue ws.folderCountsResponse.totalCount == 0 && nonNegativeIntValue cachedFolderRes.totalCount > 0 then cachedFolderRes else ws.folderCountsResponse
                                , isLoadingDocuments     = False
                                , isLoadingMoreDocuments = False
                                , isServingOfflineCache  = True
                                }
                            }
                | otherwise ->
                    ClientState
                        { device = state.device { lastError = Just (formatApiClientError msgs err) }
                        , session = SessionWorkspace mode ws
                            { isLoadingDocuments     = False
                            , isLoadingMoreDocuments = False
                            }
                        }
    _ -> state

-- | 文書一覧の次ページ追加取得応答 (@MoreDocumentsLoaded@) を純粋に反映する。
-- 重複 ID を除外しつつ既存一覧の末尾へ追記し、総件数を最新値へ更新する。
applyMoreDocumentsResult ::
       UiMessages
    -> ReqSeq DocsListTag
    -> Int
    -> Either ApiClientError DocumentListResponse
    -> ClientState
    -> ClientState
applyMoreDocumentsResult msgs reqSeq sentOffset result state = case state.session of
    SessionWorkspace mode ws
        | reqSeq /= ws.listRequestSeq -> state
        | otherwise -> case result of
            Right res ->
                let dev :: DeviceState
                    dev = state.device

                    existingIds :: Set DocumentId
                    existingIds = Set.fromList (map (.id) ws.documentSummaries)

                    appended :: [DocumentSummary]
                    appended = filter (\ item -> not (Set.member item.id existingIds)) res.documents

                    nextError :: Maybe Text
                    nextError = case dev.connectionStatus of
                        ConnError{} -> dev.lastError
                        _           -> Nothing

                    localCount :: Int
                    localCount = length (filter (isLocalDocumentId . (.id)) ws.documentSummaries)

                    nextServerOffset :: Int
                    nextServerOffset =
                        if null res.documents
                            then nonNegativeIntValue res.total
                            else sentOffset + length res.documents
                in  ClientState
                        { device = dev
                            { networkStatus = NetworkOnline
                            , lastError     = nextError
                            }
                        , session = SessionWorkspace mode ws
                            { documentSummaries      = sortDocumentSummaries ws.filterState.sortOrder (ws.documentSummaries <> appended)
                            , savedSearch            = ws.savedSearch { listSearchMatches = Map.union res.searchMatches ws.savedSearch.listSearchMatches }
                            , totalDocuments         = nonNegativeIntValue res.total + localCount
                            , serverListOffset       = nextServerOffset
                            , isLoadingMoreDocuments = False
                            , isServingOfflineCache  = False
                            }
                        }
            Left err ->
                ClientState
                    { device  = state.device { lastError = Just (formatApiClientError msgs err) }
                    , session = SessionWorkspace mode ws { isLoadingMoreDocuments = False }
                    }
    _ -> state

-- | タグ一覧応答を反映する。失敗時は一覧表示を阻害しないよう既存タグ・件数を維持する。
applyTagsResult :: Either ApiClientError TagListResponse -> ClientState -> ClientState
applyTagsResult (Right res) = modifyWorkspace $ \ ws -> ws
    { availableTags      = res.tags
    , availableTagCounts = Map.fromList [ (entry.tag, nonNegativeIntValue entry.count) | entry <- res.tagCounts ]
    }
applyTagsResult (Left _) = id

-- | フォルダ一覧応答を反映する。失敗時は一覧表示を阻害しないよう既存フォルダおよび件数を維持する。
applyFoldersResult :: Either ApiClientError FolderListResponse -> ClientState -> ClientState
applyFoldersResult (Right res) = modifyWorkspace $ \ ws -> ws
    { availableFolders     = res.folders
    , folderCountsResponse = res
    }
applyFoldersResult (Left _) = id

-- | IndexedDB ドラフト一覧読み込み結果をクライアント状態へ純粋に反映する。
-- マルチユーザー分離を保証するため、現在認証済みユーザーと 'ownerId' が
-- 一致するドラフトのみを採用し、他ユーザーおよび所有者未記録のレガシードラフトは無視する。
applyDraftsLoaded :: UiMessages -> Either Text [StoredDraft] -> ClientState -> ClientState
applyDraftsLoaded _ (Left errMsg) state =
    modifyWorkspace (\ ws -> ws { draftSyncState = DraftSyncFailed errMsg }) state
applyDraftsLoaded msgs (Right drafts) state = case state.session of
    SessionWorkspace mode ws ->
        let uid :: UserId
            uid = authModeUserId mode

            ownedDrafts :: [StoredDraft]
            ownedDrafts = filterDraftsForOwner uid drafts

            loadedMap :: Map DocumentId StoredDraft
            loadedMap = Map.fromList [ (sd.docId, sd) | sd <- ownedDrafts ]

            mergedMap :: Map DocumentId StoredDraft
            mergedMap = Map.union ws.storedDrafts loadedMap

            baseState :: ClientState
            baseState = state { session = SessionWorkspace mode ws { storedDrafts = mergedMap } }
        in  case ws.activeEditor of
                Just ed | not (isCurrentDocumentDirty state || isDraftDirty ed.selectedDoc ed.draft) ->
                    let doc :: Document
                        doc = ed.selectedDoc
                    in  case reconcileDocumentWithDraft doc (Map.lookup doc.id mergedMap) of
                            NoLocalDraft -> baseState
                            RedundantLocalDraft ->
                                modifyWorkspace (\ w -> w { storedDrafts = Map.delete doc.id mergedMap }) baseState
                            RestoreLocalDraft sd ->
                                setAutoDismissNotice msgs.noticeDraftRestored
                                    $ syncAllDirtyFlags
                                    $ modifyWorkspaceWithDevice
                                        (\ d w ->
                                            ( d { editorSyncVersion = d.editorSyncVersion + 1 }
                                            , w
                                                { activeEditor = fmap
                                                    (\ curEd -> curEd
                                                        { draft       = editorDraftFromStored sd
                                                        , editorStats = computeTextStats (toText sd.body)
                                                        }
                                                    )
                                                    w.activeEditor
                                                , editorViewMode          = normalizeViewMode sd.format w.editorViewMode
                                                , splitFallbackSuppressed = w.splitFallbackSuppressed
                                                , draftSyncState          = DraftSyncSaved sd.savedAt
                                                , restoredDraftDocId      = Just doc.id
                                                , staleDraftPrompt        = Nothing
                                                }
                                            )
                                        )
                                        baseState
                            PromptStaleLocalDraft sd ->
                                modifyWorkspace (\ w -> w { staleDraftPrompt = Just sd }) baseState
                _ -> baseState
    _ -> state

-- | IndexedDB ブリッジからの非同期退避イベントをクライアント状態へ反映する。
applyDraftStorageEvent :: DraftStorageEvent -> ClientState -> ClientState
applyDraftStorageEvent evt state = case state.session of
    SessionWorkspace mode ws -> case evt of
        DraftEvtSaved docId ts ->
            let nextStored :: Map DocumentId StoredDraft
                nextStored = Map.adjust (\ sd -> sd { savedAt = ts }) docId ws.storedDrafts

                isSelectedDirty :: Bool
                isSelectedDirty =
                    selectedDocId state == Just docId
                        && isCurrentDocumentDirty state
                        && ws.draftSyncState /= DraftSyncIdle
            in  state
                    { session = SessionWorkspace mode ws
                        { storedDrafts   = nextStored
                        , draftSyncState = if isSelectedDirty then DraftSyncSaved ts else ws.draftSyncState
                        }
                    }
        DraftEvtSaveFailed mDocId errMsg ->
            let matchesSelected :: Bool
                matchesSelected = case mDocId of
                    Nothing    -> isJust ws.activeEditor
                    Just docId -> selectedDocId state == Just docId
            in  if matchesSelected
                    then state { session = SessionWorkspace mode ws { draftSyncState = DraftSyncFailed errMsg } }
                    else state
    _ -> state

-- | IndexedDB のオフラインキャッシュ・未同期保存キュー・競合退避レコードの読み込み結果を状態へ純粋に反映する。
-- マルチユーザー分離を保証するため、現在認証済みユーザーと 'ownerId' が一致するレコードのみを採用する。
applyOfflineStoreLoaded ::
       Either Text [CachedDocument]
    -> Either Text [PendingSyncSave]
    -> Either Text [SyncConflict]
    -> ClientState
    -> ClientState
applyOfflineStoreLoaded eCached ePending eConflicts state = case state.session of
    SessionWorkspace mode ws ->
        let uid :: UserId
            uid = authModeUserId mode

            loadedCached :: Map DocumentId CachedDocument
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
            nextSummaries = Map.union ws.cachedDocSummaries (Map.map toCachedDocumentSummary loadedCached)

            useCachedFacets :: Bool
            useCachedFacets =
                ws.isServingOfflineCache
                    || state.device.networkStatus == NetworkOffline
                    || isNothing (authModeSession mode)

            cachedTagCounts :: Map Tag Int
            cachedTagCounts = collectCachedTagCountsByStatus uid ws.filterState.status nextSummaries

            cachedTags :: [Tag]
            cachedTags = collectCachedTagsByStatus uid ws.filterState.status nextSummaries

            cachedFolderRes :: FolderListResponse
            cachedFolderRes = collectFolderListFromSummaries uid ws.filterState.status nextSummaries
        in  state
                { session = SessionWorkspace mode ws
                    { cachedDocLru         = lruUnionMissing ws.cachedDocLru loadedCached
                    , cachedDocSummaries   = nextSummaries
                    , availableTags        = if useCachedFacets || null ws.availableTags then cachedTags else ws.availableTags
                    , availableTagCounts   = if useCachedFacets || Map.null ws.availableTagCounts then cachedTagCounts else ws.availableTagCounts
                    , availableFolders     = if useCachedFacets || null ws.availableFolders then cachedFolderRes.folders else ws.availableFolders
                    , folderCountsResponse = if useCachedFacets || nonNegativeIntValue ws.folderCountsResponse.totalCount == 0 then cachedFolderRes else ws.folderCountsResponse
                    , pendingSaves         = mergeLoadedPendingSaves ws.pendingSaves loadedPending
                    , syncConflicts        = Map.union ws.syncConflicts loadedConflicts
                    }
                }
    _ -> state

-- | 起動時の軽量キャッシュメタデータ・未同期保存キュー・競合退避レコードの読み込み結果を状態へ反映する。
-- 本文をメモリに展開しないため、32-bit Wasm 環境でも多数の大規模文書を安全に起動できる。
applyOfflineSummariesLoaded ::
       Either Text [CachedDocumentSummary]
    -> Either Text [PendingSyncSave]
    -> Either Text [SyncConflict]
    -> ClientState
    -> ClientState
applyOfflineSummariesLoaded eSummaries ePending eConflicts state = case state.session of
    SessionWorkspace mode ws ->
        let uid :: UserId
            uid = authModeUserId mode

            loadedSummaries :: Map DocumentId CachedDocumentSummary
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
            nextSummaries = Map.union ws.cachedDocSummaries loadedSummaries

            useCachedFacets :: Bool
            useCachedFacets =
                ws.isServingOfflineCache
                    || state.device.networkStatus == NetworkOffline
                    || isNothing (authModeSession mode)

            cachedTagCounts :: Map Tag Int
            cachedTagCounts = collectCachedTagCountsByStatus uid ws.filterState.status nextSummaries

            cachedTags :: [Tag]
            cachedTags = collectCachedTagsByStatus uid ws.filterState.status nextSummaries

            cachedFolderRes :: FolderListResponse
            cachedFolderRes = collectFolderListFromSummaries uid ws.filterState.status nextSummaries
        in  state
                { session = SessionWorkspace mode ws
                    { cachedDocSummaries   = nextSummaries
                    , availableTags        = if useCachedFacets || null ws.availableTags then cachedTags else ws.availableTags
                    , availableTagCounts   = if useCachedFacets || Map.null ws.availableTagCounts then cachedTagCounts else ws.availableTagCounts
                    , availableFolders     = if useCachedFacets || null ws.availableFolders then cachedFolderRes.folders else ws.availableFolders
                    , folderCountsResponse = if useCachedFacets || nonNegativeIntValue ws.folderCountsResponse.totalCount == 0 then cachedFolderRes else ws.folderCountsResponse
                    , pendingSaves         = mergeLoadedPendingSaves ws.pendingSaves loadedPending
                    , syncConflicts        = Map.union ws.syncConflicts loadedConflicts
                    }
                }
    _ -> state

-- | ブラウザのオンライン / オフライン状態変化を状態へ純粋に反映する。
applyNetworkStatusChanged :: NetworkStatus -> ClientState -> ClientState
applyNetworkStatusChanged nextStatus = modifyDevice (\ d -> d { networkStatus = nextStatus })

-- | 単一文書取得応答を反映する。より新しい選択要求が発生済みの古い応答は無視する。
-- ローカル IndexedDB に未保存ドラフトが存在する場合は 'reconcileDocumentWithDraft' に従って復元または警告提示する。
applyDocumentLoaded ::
       UiMessages
    -> DocumentId
    -> Either ApiClientError Document
    -> ClientState
    -> ClientState
applyDocumentLoaded msgs reqId result state = case state.session of
    SessionWorkspace mode ws
        | ws.openingDocumentId /= Just reqId -> state
        | otherwise ->
            let dev :: DeviceState
                dev = state.device
            in  case result of
                    Right doc ->
                        let nextRecent :: [DocumentId]
                            nextRecent =
                                if isTrashed doc
                                    then removeMruItem doc.id ws.quickPalette.recentDocIds
                                    else recordMruItem maxRecentDocuments doc.id ws.quickPalette.recentDocIds

                            isNarrow :: Bool
                            isNarrow = dev.isNarrowViewport || dev.isCompactViewport

                            resolveForFormat :: DocumentFormat -> (EditorViewMode, Bool, SearchPanelState)
                            resolveForFormat fmt =
                                let (vMode, splitSuppressed) =
                                        resolveDocumentViewMode dev.displaySettings isNarrow ws.docViewModes doc.id fmt
                                    nextSearch :: SearchPanelState
                                    nextSearch =
                                        if vMode == ModePreview
                                            then ws.searchPanel { showReplace = False }
                                            else ws.searchPanel
                                in  (vMode, splitSuppressed, nextSearch)

                            baseOpened ::
                                   DocumentFormat
                                -> ActiveEditor
                                -> Map DocumentId StoredDraft
                                -> DraftSyncState
                                -> Maybe DocumentId
                                -> Maybe StoredDraft
                                -> ClientState
                            baseOpened fmt nextEd nextDrafts nextSync nextRestored nextStale =
                                let (nextMode, nextSplitSuppressed, nextSearch) = resolveForFormat fmt
                                in  ClientState
                                        { device = dev
                                            { routing = dev.routing
                                                { openingHistoryMode  = Nothing
                                                , openingFromDeepLink = False
                                                }
                                            , editorSyncVersion = dev.editorSyncVersion + 1
                                            , lastError         = Nothing
                                            }
                                        , session = SessionWorkspace mode ws
                                            { openingDocumentId       = Nothing
                                            , autoOpeningDraftId      = Nothing
                                            , activeEditor            = Just nextEd
                                            , quickPalette            = ws.quickPalette
                                                { recentDocIds        = nextRecent
                                                , commandPaletteQuery = ""
                                                , paletteActiveIndex  = 0
                                                }
                                            , storedDrafts            = nextDrafts
                                            , draftSyncState          = nextSync
                                            , restoredDraftDocId      = nextRestored
                                            , staleDraftPrompt        = nextStale
                                            , editorViewMode          = nextMode
                                            , splitFallbackSuppressed = nextSplitSuppressed
                                            , searchPanel             = nextSearch
                                            , revisionHistory         = resetRevisionHistory ws.revisionHistory
                                            , inspectorTab            = if ws.inspectorTab == Just InspectorDiagnostics then Nothing else ws.inspectorTab
                                            , extRuntime              = ws.extRuntime
                                                { lintDiagnostics = []
                                                , lastLintCommand = Nothing
                                                }
                                            , mobilePane              = PaneEditor
                                            }
                                        }
                                        & closeDiffBeforeSaveModal
                                        & closeModalIf (\ m -> m == ModalCommandPalette || m == ModalExport || m == ModalSettings SettingsTabExtensions || isExtParamPromptModal m)
                        in  syncPreviewSearchStatus Nothing $ invalidateOutlineCache $ case reconcileDocumentWithDraft doc (Map.lookup doc.id ws.storedDrafts) of
                                RestoreLocalDraft sd ->
                                    setAutoDismissNotice msgs.noticeDraftRestored
                                        $ syncAllDirtyFlags
                                        $ baseOpened
                                            sd.format
                                            (mkActiveEditor doc (editorDraftFromStored sd) (computeTextStats (toText sd.body)))
                                            ws.storedDrafts
                                            (DraftSyncSaved sd.savedAt)
                                            (Just doc.id)
                                            Nothing
                                PromptStaleLocalDraft sd ->
                                    clearAutoDismissNotice $ baseOpened
                                        doc.format
                                        (mkCleanActiveEditor doc)
                                        ws.storedDrafts
                                        DraftSyncIdle
                                        Nothing
                                        (Just sd)
                                RedundantLocalDraft ->
                                    clearAutoDismissNotice $ baseOpened
                                        doc.format
                                        (mkCleanActiveEditor doc)
                                        (Map.delete doc.id ws.storedDrafts)
                                        DraftSyncIdle
                                        Nothing
                                        Nothing
                                NoLocalDraft ->
                                    clearAutoDismissNotice $ baseOpened
                                        doc.format
                                        (mkCleanActiveEditor doc)
                                        ws.storedDrafts
                                        DraftSyncIdle
                                        Nothing
                                        Nothing
                    Left err ->
                        let wasAutoOpen :: Bool
                            wasAutoOpen = ws.autoOpeningDraftId == Just reqId

                            wasDeepLink :: Bool
                            wasDeepLink = dev.routing.openingFromDeepLink

                            mOrphan :: Maybe StoredDraft
                            mOrphan =
                                if isNotFoundError err
                                    then Map.lookup reqId ws.storedDrafts
                                    else Nothing

                            errMessage :: Text
                            errMessage
                                | wasDeepLink && isNotFoundError err = msgs.errDeepLinkUnavailable
                                | otherwise                          = formatApiClientError msgs err

                            nextRouting :: RoutingState
                            nextRouting = dev.routing
                                { openingHistoryMode  = Nothing
                                , openingFromDeepLink = False
                                }
                        in  case mOrphan of
                                Just sd -> ClientState
                                    { device = dev
                                        { routing   = nextRouting
                                        , lastError = if wasAutoOpen then Nothing else Just errMessage
                                        }
                                    , session = SessionWorkspace mode ws
                                        { openingDocumentId  = Nothing
                                        , autoOpeningDraftId = Nothing
                                        , savedSearch        = ws.savedSearch { pendingSearchJump = Nothing }
                                        , mobilePane         = PaneList
                                        , orphanedDrafts     = Map.insert reqId sd ws.orphanedDrafts
                                        }
                                    }
                                Nothing -> ClientState
                                    { device = dev
                                        { routing   = nextRouting
                                        , lastError = Just errMessage
                                        }
                                    , session = SessionWorkspace mode ws
                                        { openingDocumentId  = Nothing
                                        , autoOpeningDraftId = Nothing
                                        , savedSearch        = ws.savedSearch { pendingSearchJump = Nothing }
                                        , mobilePane         = if wasAutoOpen || wasDeepLink then PaneList else ws.mobilePane
                                        }
                                    }
    _ -> state

-- | 文書新規作成応答をクライアント状態へ純粋に反映する。
applyDocumentCreated ::
       UiMessages
    -> Either ApiClientError Document
    -> ClientState
    -> ClientState
applyDocumentCreated _ (Right doc) state = case state.session of
    SessionWorkspace mode ws ->
        let summary :: DocumentSummary
            summary = toDocumentSummary doc

            remaining :: [DocumentSummary]
            remaining = filter (\ item -> item.id /= doc.id) ws.documentSummaries

            isNewDoc :: Bool
            isNewDoc = length remaining == length ws.documentSummaries

            nextTotal :: Int
            nextTotal =
                if isNewDoc
                    then ws.totalDocuments + 1
                    else ws.totalDocuments

            localCount :: Int
            localCount = length (filter (isLocalDocumentId . (.id)) ws.documentSummaries)

            prevServerTotal :: Int
            prevServerTotal = max 0 (ws.totalDocuments - localCount)

            -- 未読ページが残っている状態で非 UpdatedDesc/CreatedDesc ソート時に新規作成すると、
            -- 新規文書はサーバ側の未読ページ末尾側に位置し得るため serverListOffset を進めない
            -- (進めると 1 件スキップして取りこぼす)。全件読込済みか先頭挿入ソート時のみ +1 する。
            nextServerOffset :: Int
            nextServerOffset =
                if isNewDoc
                    && not (isLocalDocumentId doc.id)
                    && (ws.serverListOffset >= prevServerTotal
                        || ws.filterState.sortOrder == SortUpdatedDesc
                        || ws.filterState.sortOrder == SortCreatedDesc)
                    then ws.serverListOffset + 1
                    else ws.serverListOffset
        in  invalidateOutlineCache ClientState
                { device = state.device
                    { editorSyncVersion = state.device.editorSyncVersion + 1
                    , lastError         = Nothing
                    , statusNotice      = Nothing
                    }
                , session = SessionWorkspace mode ws
                    { documentSummaries       = sortDocumentSummaries ws.filterState.sortOrder (summary : remaining)
                    , totalDocuments          = nextTotal
                    , serverListOffset        = nextServerOffset
                    , isCreatingDocument      = False
                    , openingDocumentId       = Nothing
                    , autoOpeningDraftId      = Nothing
                    , activeEditor            = Just (mkCleanActiveEditor doc)
                    , quickPalette            = ws.quickPalette
                        { recentDocIds        = recordMruItem maxRecentDocuments doc.id ws.quickPalette.recentDocIds
                        , commandPaletteQuery = ""
                        }
                    , draftSyncState          = DraftSyncIdle
                    , restoredDraftDocId      = Nothing
                    , staleDraftPrompt        = Nothing
                    , editorViewMode          = ModeEdit
                    , splitFallbackSuppressed = False
                    , revisionHistory         = resetRevisionHistory ws.revisionHistory
                    , inspectorTab            = if ws.inspectorTab == Just InspectorDiagnostics then Nothing else ws.inspectorTab
                    , extRuntime              = ws.extRuntime
                        { lintDiagnostics = []
                        , lastLintCommand = Nothing
                        }
                    , mobilePane              = PaneEditor
                    }
                }
                & closeDiffBeforeSaveModal
                & closeModalIf (\ m -> m == ModalCommandPalette || m == ModalExport || m == ModalSettings SettingsTabExtensions || isExtParamPromptModal m)
    _ -> state
applyDocumentCreated msgs (Left err) state =
    modifyWorkspaceWithDevice
        (\ d ws ->
            ( d { lastError = Just (formatApiClientError msgs err) }
            , ws
                { isCreatingDocument           = False
                , pendingListReloadAfterCreate = False
                }
            )
        )
        state

-- | 文書保存 (@PUT /api/documents/{id}@) の応答をクライアント状態へ反映する。
-- 保存通信中にユーザーが追記したフィールドは 'mergeDraftAfterSave' で保持し、
-- ゴミ箱タブ表示中の一覧へ稼働中文書が誤混入することも防ぐ。
applyDocumentSaved ::
       UiMessages
    -> DocumentId
    -> Either ApiClientError Document
    -> ClientState
    -> ClientState
applyDocumentSaved msgs savedId result state = case state.session of
    SessionWorkspace mode ws -> case ws.activeSave of
        Just saveOp
            | saveOp.docId == savedId -> case result of
                Right doc ->
                    let sentDraft :: EditorDraft
                        sentDraft = saveOp.sentDraft

                        summary :: DocumentSummary
                        summary = toDocumentSummary doc

                        nextSummaries :: [DocumentSummary]
                        nextSummaries = case ws.filterState.status of
                            StatusTrashed -> ws.documentSummaries
                            _             ->
                                if any (\ item -> item.id == savedId || item.id == doc.id) ws.documentSummaries
                                    then sortDocumentSummaries ws.filterState.sortOrder (summary : filter (\ item -> item.id /= savedId && item.id /= doc.id) ws.documentSummaries)
                                    else ws.documentSummaries

                        isSameSelected :: Bool
                        isSameSelected =
                            selectedDocId state == Just savedId
                                || selectedDocId state == Just doc.id

                        nextDraft :: EditorDraft
                        nextDraft =
                            if isSameSelected
                                then mergeDraftAfterSave sentDraft (draftFromDocument doc) (activeDraftOrEmpty state)
                                else activeDraftOrEmpty state

                        stillDirty :: Bool
                        stillDirty = isSameSelected && isDraftDirty doc nextDraft

                        idChanged :: Bool
                        idChanged = savedId /= doc.id

                        nextStoredDrafts :: Map DocumentId StoredDraft
                        nextStoredDrafts =
                            let baseWithoutOld :: Map DocumentId StoredDraft
                                baseWithoutOld = Map.delete savedId ws.storedDrafts
                            in  if isSameSelected
                                    then
                                        if stillDirty
                                            then baseWithoutOld
                                            else Map.delete doc.id baseWithoutOld
                                    else case (idChanged, Map.lookup savedId ws.storedDrafts) of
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
                            | not isSameSelected = ws.draftSyncState
                            | stillDirty         = DraftSyncPending
                            | otherwise          = DraftSyncIdle

                        nextRestoredDocId :: Maybe DocumentId
                        nextRestoredDocId
                            | not isSameSelected = ws.restoredDraftDocId
                            | stillDirty         =
                                if idChanged && ws.restoredDraftDocId == Just savedId
                                    then Just doc.id
                                    else ws.restoredDraftDocId
                            | otherwise          = Nothing

                        nextStalePrompt :: Maybe StoredDraft
                        nextStalePrompt =
                            if isSameSelected then Nothing else ws.staleDraftPrompt
                    in  (if isSameSelected then syncDirtyFlagsKeepPending else id) ClientState
                            { device = state.device
                                { connectionStatus = ConnOnline
                                , networkStatus    = NetworkOnline
                                , lastError        = Nothing
                                }
                            , session = SessionWorkspace mode ws
                                { activeSave         = Nothing
                                , documentSummaries  = nextSummaries
                                , activeEditor       = if isSameSelected
                                    then fmap (\ ed -> ed { selectedDoc = doc, draft = nextDraft }) ws.activeEditor
                                    else ws.activeEditor
                                , storedDrafts       = nextStoredDrafts
                                , draftSyncState     = nextDraftSyncState
                                , restoredDraftDocId = nextRestoredDocId
                                , staleDraftPrompt   = nextStalePrompt
                                }
                            }
                            & (if isSameSelected then closeDiffBeforeSaveModal else id)
                            & setAutoDismissNotice msgs.noticeSaved
                Left err ->
                    ClientState
                        { device  = state.device { lastError = Just (formatApiClientError msgs err) }
                        , session = SessionWorkspace mode ws { activeSave = Nothing }
                        }
        _ -> state
    _ -> state

-- | ピン留め状態のみを置き換えた新しい 'Document' を返す (ゴミ箱内文書は変更しない)。
setDocPinned :: Bool -> Document -> Document
setDocPinned nextPinned = withDocumentSummary (setSummaryPinned nextPinned)

-- | ピン留め状態のみを置き換えた新しい 'DocumentSummary' を返す (ゴミ箱内文書は変更しない)。
setSummaryPinned :: Bool -> DocumentSummary -> DocumentSummary
setSummaryPinned nextPinned summary = case summary.lifecycle of
    DocActive _  -> summary { lifecycle = DocActive nextPinned }
    DocTrashed _ -> summary

-- | 指定文書のピン留め状態を一覧・選択文書・キャッシュへ一貫反映し、現在のソート順（ピン優先）で再整列する。
-- 編集中ドラフトやダーティ状態は一切変更しない。
applyPinFlagToState :: DocumentId -> Bool -> ClientState -> ClientState
applyPinFlagToState targetId nextPinned = modifyWorkspace $ \ ws ->
    let nextSummaries :: [DocumentSummary]
        nextSummaries =
            if any (\ item -> item.id == targetId) ws.documentSummaries
                then sortDocumentSummaries ws.filterState.sortOrder
                    (map (\ item -> if item.id == targetId then setSummaryPinned nextPinned item else item) ws.documentSummaries)
                else ws.documentSummaries

        nextEditor :: Maybe ActiveEditor
        nextEditor = case ws.activeEditor of
            Just ed | ed.selectedDoc.id == targetId ->
                Just ed { selectedDoc = setDocPinned nextPinned ed.selectedDoc }
            other -> other

        nextCachedDocs :: LruCache DocumentId CachedDocument
        nextCachedDocs = lruAdjust (\ cd -> cd { document = setDocPinned nextPinned cd.document }) targetId ws.cachedDocLru

        nextCachedSummaries :: Map DocumentId CachedDocumentSummary
        nextCachedSummaries = Map.adjust (\ cs -> CachedDocumentSummary cs.ownerId (setSummaryPinned nextPinned cs.summary) cs.cachedAt) targetId ws.cachedDocSummaries
    in  ws
            { documentSummaries  = nextSummaries
            , activeEditor       = nextEditor
            , cachedDocLru       = nextCachedDocs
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
            updatePending :: Map DocumentId PendingSyncSave -> Map DocumentId PendingSyncSave
            updatePending = Map.adjust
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

            updated :: ClientState
            updated = modifyWorkspaceWithDevice
                (\ d ws ->
                    ( d
                        { connectionStatus = ConnOnline
                        , networkStatus    = NetworkOnline
                        , lastError        = Nothing
                        }
                    , ws
                        { pinningDocIds = Set.delete targetId ws.pinningDocIds
                        , pendingSaves  = updatePending ws.pendingSaves
                        }
                    )
                )
                (applyPinFlagToState targetId nextPin state)
        in  setAutoDismissNotice noticeMsg updated
    Left err ->
        modifyWorkspaceWithDevice
            (\ d ws ->
                ( d { lastError = Just (formatApiClientError msgs err) }
                , ws { pinningDocIds = Set.delete targetId ws.pinningDocIds }
                )
            )
            state

-- | 論理削除 (ゴミ箱移動) の応答をクライアント状態へ反映する。
applyDocumentSoftDeleted ::
       UiMessages
    -> DocumentId
    -> Either ApiClientError Document
    -> ClientState
    -> ClientState
applyDocumentSoftDeleted msgs targetId result state = case state.session of
    SessionWorkspace mode ws -> case result of
        Right doc ->
            let remaining :: [DocumentSummary]
                remaining = filter (\ item -> item.id /= targetId) ws.documentSummaries

                nextSummaries :: [DocumentSummary]
                nextSummaries = case ws.filterState.status of
                    StatusActive  -> remaining
                    StatusTrashed -> sortDocumentSummaries ws.filterState.sortOrder (toDocumentSummary doc : remaining)
                    StatusAll     -> sortDocumentSummaries ws.filterState.sortOrder (toDocumentSummary doc : remaining)

                removedCount :: Int
                removedCount = length ws.documentSummaries - length remaining

                nextTotal :: Int
                nextTotal = case ws.filterState.status of
                    StatusActive -> max 0 (ws.totalDocuments - removedCount)
                    _            -> ws.totalDocuments

                nextServerOffset :: Int
                nextServerOffset = case ws.filterState.status of
                    StatusActive | not (isLocalDocumentId targetId) ->
                        max 0 (ws.serverListOffset - removedCount)
                    _ -> ws.serverListOffset

                wasSelected :: Bool
                wasSelected = selectedDocId state == Just targetId
            in  ClientState
                    { device  = state.device { lastError = Nothing }
                    , session = SessionWorkspace mode ws
                        { mutatingDocumentId = Nothing
                        , documentSummaries  = nextSummaries
                        , totalDocuments     = nextTotal
                        , serverListOffset   = nextServerOffset
                        , activeEditor       = if wasSelected then Nothing else ws.activeEditor
                        , storedDrafts       = Map.delete targetId ws.storedDrafts
                        , quickPalette       = ws.quickPalette { recentDocIds = removeMruItem targetId ws.quickPalette.recentDocIds }
                        , draftSyncState     = if wasSelected then DraftSyncIdle else ws.draftSyncState
                        , restoredDraftDocId = if wasSelected then Nothing else ws.restoredDraftDocId
                        , staleDraftPrompt   = if wasSelected then Nothing else ws.staleDraftPrompt
                        , revisionHistory    = if wasSelected then resetRevisionHistory ws.revisionHistory else ws.revisionHistory
                        , searchPanel        = if wasSelected then emptySearchPanelState else ws.searchPanel
                        , inspectorTab       = if wasSelected then Nothing else ws.inspectorTab
                        , extRuntime         = ws.extRuntime
                            { lintDiagnostics = if wasSelected then [] else ws.extRuntime.lintDiagnostics
                            }
                        , mobilePane         = if wasSelected then PaneList else ws.mobilePane
                        }
                    }
                    & (if wasSelected then closeDiffBeforeSaveModal . closeModalIf (\ m -> m == ModalSettings SettingsTabExtensions || m == ModalExport || isExtParamPromptModal m) else id)
                    & setAutoDismissNotice msgs.noticeMovedToTrash
        Left err ->
            ClientState
                { device  = state.device { lastError = Just (formatApiClientError msgs err) }
                , session = SessionWorkspace mode ws { mutatingDocumentId = Nothing }
                }
    _ -> state

-- | ゴミ箱からの復元応答をクライアント状態へ反映する。
applyDocumentRestored ::
       UiMessages
    -> DocumentId
    -> Either ApiClientError Document
    -> ClientState
    -> ClientState
applyDocumentRestored msgs targetId result state = case state.session of
    SessionWorkspace mode ws -> case result of
        Right doc ->
            let remaining :: [DocumentSummary]
                remaining = filter (\ item -> item.id /= targetId) ws.documentSummaries

                nextSummaries :: [DocumentSummary]
                nextSummaries = case ws.filterState.status of
                    StatusTrashed -> remaining
                    StatusActive  -> sortDocumentSummaries ws.filterState.sortOrder (toDocumentSummary doc : remaining)
                    StatusAll     -> sortDocumentSummaries ws.filterState.sortOrder (toDocumentSummary doc : remaining)

                removedCount :: Int
                removedCount = length ws.documentSummaries - length remaining

                nextTotal :: Int
                nextTotal = case ws.filterState.status of
                    StatusTrashed -> max 0 (ws.totalDocuments - removedCount)
                    _             -> ws.totalDocuments

                nextServerOffset :: Int
                nextServerOffset = case ws.filterState.status of
                    StatusTrashed | not (isLocalDocumentId targetId) ->
                        max 0 (ws.serverListOffset - removedCount)
                    _ -> ws.serverListOffset

                wasSelected :: Bool
                wasSelected = selectedDocId state == Just targetId
            in  (if wasSelected then clearDirtyFlags else id) ClientState
                    { device = state.device
                        { editorSyncVersion = if wasSelected then state.device.editorSyncVersion + 1 else state.device.editorSyncVersion
                        , lastError         = Nothing
                        }
                    , session = SessionWorkspace mode ws
                        { mutatingDocumentId = Nothing
                        , documentSummaries  = nextSummaries
                        , totalDocuments     = nextTotal
                        , serverListOffset   = nextServerOffset
                        , activeEditor       = if wasSelected
                            then fmap (\ ed -> ed { selectedDoc = doc, draft = draftFromDocument doc }) ws.activeEditor
                            else ws.activeEditor
                        }
                    }
                    & setAutoDismissNotice msgs.noticeRestored
        Left err ->
            ClientState
                { device  = state.device { lastError = Just (formatApiClientError msgs err) }
                , session = SessionWorkspace mode ws { mutatingDocumentId = Nothing }
                }
    _ -> state

-- | 完全削除応答をクライアント状態へ反映する。
applyDocumentPermanentlyDeleted ::
       UiMessages
    -> DocumentId
    -> Either ApiClientError ()
    -> ClientState
    -> ClientState
applyDocumentPermanentlyDeleted msgs targetId result state = case state.session of
    SessionWorkspace mode ws -> case result of
        Right () ->
            let remaining :: [DocumentSummary]
                remaining = filter (\ item -> item.id /= targetId) ws.documentSummaries

                removedCount :: Int
                removedCount = length ws.documentSummaries - length remaining

                nextServerOffset :: Int
                nextServerOffset =
                    if isLocalDocumentId targetId
                        then ws.serverListOffset
                        else max 0 (ws.serverListOffset - removedCount)

                wasSelected :: Bool
                wasSelected = selectedDocId state == Just targetId
            in  clearConfirmIf (\ d -> d == DlgPermanentDelete targetId) ClientState
                    { device  = state.device { lastError = Nothing }
                    , session = SessionWorkspace mode ws
                        { mutatingDocumentId = Nothing
                        , documentSummaries  = remaining
                        , totalDocuments     = max 0 (ws.totalDocuments - removedCount)
                        , serverListOffset   = nextServerOffset
                        , activeEditor       = if wasSelected then Nothing else ws.activeEditor
                        , storedDrafts       = Map.delete targetId ws.storedDrafts
                        , quickPalette       = ws.quickPalette { recentDocIds = removeMruItem targetId ws.quickPalette.recentDocIds }
                        , draftSyncState     = if wasSelected then DraftSyncIdle else ws.draftSyncState
                        , restoredDraftDocId = if wasSelected then Nothing else ws.restoredDraftDocId
                        , staleDraftPrompt   = if wasSelected then Nothing else ws.staleDraftPrompt
                        , revisionHistory    = if wasSelected then resetRevisionHistory ws.revisionHistory else ws.revisionHistory
                        , searchPanel        = if wasSelected then emptySearchPanelState else ws.searchPanel
                        , inspectorTab       = if wasSelected then Nothing else ws.inspectorTab
                        , mobilePane         = if wasSelected then PaneList else ws.mobilePane
                        }
                    }
                    & (if wasSelected then closeDiffBeforeSaveModal . closeModalIf (\ m -> m == ModalSettings SettingsTabExtensions || m == ModalExport || isExtParamPromptModal m) else id)
                    & setAutoDismissNotice msgs.noticePermanentlyDeleted
        Left err ->
            clearConfirmIf (\ d -> d == DlgPermanentDelete targetId) ClientState
                { device  = state.device { lastError = Just (formatApiClientError msgs err) }
                , session = SessionWorkspace mode ws { mutatingDocumentId = Nothing }
                }
    _ -> state

-- | リビジョン履歴一覧 (@GET /api/documents/{id}/revisions@) の応答をクライアント状態へ反映する。
-- パネルが閉じられている場合・対象文書が変わっていた場合・一覧世代番号が一致しない陳腐応答は無視する。
applyRevisionListLoaded ::
       UiMessages
    -> ReqSeq RevisionListTag
    -> DocumentId
    -> Bool
    -> Either ApiClientError RevisionListResponse
    -> ClientState
    -> ClientState
applyRevisionListLoaded msgs reqSeq docId isAppend result state = case state.session of
    SessionWorkspace mode ws
        | not ws.revisionHistory.isHistoryOpen        -> state
        | reqSeq /= ws.revisionHistory.listRequestSeq -> state
        | ws.revisionHistory.documentId /= Just docId -> state
        | selectedDocId state /= Just docId           -> state
        | otherwise -> case result of
            Right res ->
                let rh :: RevisionHistoryState
                    rh = ws.revisionHistory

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
                in  ClientState
                        { device  = state.device { lastError = Nothing }
                        , session = SessionWorkspace mode ws
                            { revisionHistory = rh
                                { isLoadingList    = False
                                , isLoadingMore    = False
                                , revisions        = mergedRevisions
                                , totalRevisions   = nonNegativeIntValue res.total
                                , selectedRevision = nextSelected
                                , revisionDetail   = nextDetail
                                }
                            }
                        }
            Left err ->
                ClientState
                    { device  = state.device { lastError = Just (formatApiClientError msgs err) }
                    , session = SessionWorkspace mode ws
                        { revisionHistory = ws.revisionHistory
                            { isLoadingList = False
                            , isLoadingMore = False
                            }
                        }
                    }
    _ -> state

-- | 特定リビジョン詳細 (@GET /api/documents/{id}/revisions/{revision}@) の応答を状態へ反映する。
-- パネルが閉じられている場合・詳細世代番号・対象文書 ID・選択中リビジョン番号が一致しない陳腐応答は無視する。
applyRevisionDetailLoaded ::
       UiMessages
    -> ReqSeq RevisionDetailTag
    -> DocumentId
    -> RevisionNumber
    -> Either ApiClientError RevisionDetail
    -> ClientState
    -> ClientState
applyRevisionDetailLoaded msgs reqSeq docId revNo result state = case state.session of
    SessionWorkspace mode ws
        | not ws.revisionHistory.isHistoryOpen              -> state
        | reqSeq /= ws.revisionHistory.detailRequestSeq     -> state
        | ws.revisionHistory.documentId /= Just docId       -> state
        | ws.revisionHistory.selectedRevision /= Just revNo -> state
        | otherwise -> case result of
            Right detail ->
                let rh :: RevisionHistoryState
                    rh = ws.revisionHistory

                    (draftParsed, draftAdd, draftRem) =
                        if rh.activeTab == RevTabDraftDiff
                            then computeRevisionDraftDiff rh.draftDiffContext detail.body (activeDraftOrEmpty state)
                            else (rh.draftDiffParsed, rh.draftDiffAdded, rh.draftDiffRemoved)
                in  ClientState
                        { device  = state.device { lastError = Nothing }
                        , session = SessionWorkspace mode ws
                            { revisionHistory = rh
                                { isLoadingDetail  = False
                                , revisionDetail   = Just detail
                                , draftDiffParsed  = draftParsed
                                , draftDiffAdded   = draftAdd
                                , draftDiffRemoved = draftRem
                                , bodyDisplayLimit = defaultRevBodyDisplayLimit
                                , diffLineLimit    = defaultDiffLineLimit
                                }
                            }
                        }
            Left err ->
                ClientState
                    { device  = state.device { lastError = Just (formatApiClientError msgs err) }
                    , session = SessionWorkspace mode ws
                        { revisionHistory = ws.revisionHistory
                            { isLoadingDetail = False
                            , revisionDetail  = Nothing
                            }
                        }
                    }
    _ -> state

-- | 既存リビジョンメタデータ更新 (@PUT /api/documents/{id}/revisions/{revision}/metadata@) の応答を状態へ反映する (M68 Phase 1)。
applyRevisionMetaSaved ::
       UiMessages
    -> DocumentId
    -> RevisionNumber
    -> Either ApiClientError RevisionSummary
    -> ClientState
    -> ClientState
applyRevisionMetaSaved msgs docId revNo result state = case state.session of
    SessionWorkspace mode ws
        | not ws.revisionHistory.isHistoryOpen        -> state
        | ws.revisionHistory.documentId /= Just docId -> state
        | otherwise -> case result of
            Right updatedSummary ->
                let rh :: RevisionHistoryState
                    rh = ws.revisionHistory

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
                                    { summary = detail.summary
                                        { note          = updatedSummary.note
                                        , snapshotLabel = updatedSummary.snapshotLabel
                                        }
                                    , body    = detail.body
                                    , diff    = detail.diff
                                    }
                        other -> other
                in  setAutoDismissNotice msgs.diffUi.noticeRevisionMetaSaved ClientState
                        { device  = state.device { lastError = Nothing }
                        , session = SessionWorkspace mode ws
                            { revisionHistory = rh
                                { revisions      = nextRevisions
                                , totalRevisions = nextTotal
                                , revisionDetail = nextDetail
                                , editingMetaRev = Nothing
                                , editMetaError  = Nothing
                                , isSavingMeta   = False
                                }
                            }
                        }
            Left err ->
                let errMsg :: Text
                    errMsg = formatApiClientError msgs err
                in  ClientState
                        { device  = state.device { lastError = Just errMsg }
                        , session = SessionWorkspace mode ws
                            { revisionHistory = ws.revisionHistory
                                { isSavingMeta  = False
                                , editMetaError = Just errMsg
                                }
                            }
                        }
    _ -> state

-- | 任意 2 リビジョン比較 (@GET /api/documents/{id}/revisions/compare@) の応答を状態へ純粋に反映する。
-- パネルが閉じられている場合・比較世代番号・対象文書 ID が一致しない陳腐応答は無視する。
applyRevisionCompareLoaded ::
       UiMessages
    -> ReqSeq RevisionCompareTag
    -> DocumentId
    -> Either ApiClientError RevisionCompareResponse
    -> ClientState
    -> ClientState
applyRevisionCompareLoaded msgs reqSeq docId result state = case state.session of
    SessionWorkspace mode ws
        | not ws.revisionHistory.isHistoryOpen           -> state
        | reqSeq /= ws.revisionHistory.compareRequestSeq -> state
        | ws.revisionHistory.documentId /= Just docId    -> state
        | otherwise -> case result of
            Right cmpRes ->
                ClientState
                    { device  = state.device { lastError = Nothing }
                    , session = SessionWorkspace mode ws
                        { revisionHistory = ws.revisionHistory
                            { isLoadingCompare = False
                            , compareResult    = Just cmpRes
                            , diffLineLimit    = defaultDiffLineLimit
                            }
                        }
                    }
            Left err ->
                ClientState
                    { device  = state.device { lastError = Just (formatApiClientError msgs err) }
                    , session = SessionWorkspace mode ws
                        { revisionHistory = ws.revisionHistory
                            { isLoadingCompare = False
                            , compareResult    = Nothing
                            }
                        }
                    }
    _ -> state

-- | 過去リビジョン復元 (@POST /api/documents/{id}/revisions/{revision}/restore@) の応答を状態へ反映する。
-- 進行中の復元対象文書 ID ('restoringRevisionDoc') と一致しない陳腐応答は無視する。
-- 成功時は本文・タイトル・形式を復元済み最新文書へ同期し、未保存ローカルドラフトを破棄する。
applyRevisionRestored ::
       UiMessages
    -> DocumentId
    -> Either ApiClientError Document
    -> ClientState
    -> ClientState
applyRevisionRestored msgs targetId result state = case state.session of
    SessionWorkspace mode ws
        | ws.restoringRevisionDoc /= Just targetId -> state
        | otherwise -> case result of
            Right doc ->
                let summary :: DocumentSummary
                    summary = toDocumentSummary doc

                    nextSummaries :: [DocumentSummary]
                    nextSummaries = case ws.filterState.status of
                        StatusTrashed -> ws.documentSummaries
                        _             ->
                            if any (\ item -> item.id == doc.id) ws.documentSummaries
                                then sortDocumentSummaries ws.filterState.sortOrder (summary : filter (\ item -> item.id /= doc.id) ws.documentSummaries)
                                else ws.documentSummaries

                    isSameSelected :: Bool
                    isSameSelected = selectedDocId state == Just targetId

                    nextRevisionHistory :: RevisionHistoryState
                    nextRevisionHistory = ws.revisionHistory
                        { selectedRevision = if isSameSelected then Just doc.revision else ws.revisionHistory.selectedRevision
                        , revisionDetail   = if isSameSelected then Nothing else ws.revisionHistory.revisionDetail
                        , editingMetaRev   = Nothing
                        , editNoteInput    = ""
                        , editLabelInput   = ""
                        , editMetaError    = Nothing
                        , isSavingMeta     = False
                        }
                in  clearConfirmIf isConfirmRestoreRevision ClientState
                        { device = state.device
                            { editorSyncVersion = if isSameSelected then state.device.editorSyncVersion + 1 else state.device.editorSyncVersion
                            , lastError         = Nothing
                            }
                        , session = SessionWorkspace mode ws
                            { restoringRevisionDoc     = Nothing
                            , documentSummaries        = nextSummaries
                            , activeEditor             = if isSameSelected then Just (mkCleanActiveEditor doc) else ws.activeEditor
                            , storedDrafts             = Map.delete targetId ws.storedDrafts
                            , pendingSaves             = Map.delete targetId ws.pendingSaves
                            , syncConflicts            = Map.delete targetId ws.syncConflicts
                            , syncSkippedDocIds        = Set.delete targetId ws.syncSkippedDocIds
                            , failedOfflineWriteDocIds = Set.delete targetId ws.failedOfflineWriteDocIds
                            , pendingSaveRollbacks     = Map.delete targetId ws.pendingSaveRollbacks
                            , conflictWriteRollbacks   = Map.delete targetId ws.conflictWriteRollbacks
                            , draftSyncState           = if isSameSelected then DraftSyncIdle else ws.draftSyncState
                            , restoredDraftDocId       = if isSameSelected then Nothing else ws.restoredDraftDocId
                            , staleDraftPrompt         = if isSameSelected then Nothing else ws.staleDraftPrompt
                            , editorViewMode           = if isSameSelected then normalizeViewMode doc.format ws.editorViewMode else ws.editorViewMode
                            , splitFallbackSuppressed  = ws.splitFallbackSuppressed
                            , revisionHistory          = nextRevisionHistory
                            , extRuntime               = ws.extRuntime
                                { lintDiagnostics = if isSameSelected then [] else ws.extRuntime.lintDiagnostics
                                }
                            }
                        }
                        & (if isSameSelected then closeModalIf isExtParamPromptModal else id)
                        & setAutoDismissNotice msgs.noticeRevisionRestored
            Left err ->
                clearConfirmIf isConfirmRestoreRevision ClientState
                    { device  = state.device { lastError = Just (formatApiClientError msgs err) }
                    , session = SessionWorkspace mode ws { restoringRevisionDoc = Nothing }
                    }
    _ -> state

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
            Just ver -> ver == state.device.editorSyncVersion
    in  docMatches && verMatches

-- | CodeMirror 6 から受信したイベントを状態へ純粋に反映する (保存ショートカット実行は MVU 側で処理)。
applyEditorEvent :: EditorEvent -> ClientState -> ClientState
applyEditorEvent evt state = case evt of
    EvtBodyDirty stats mDocId mSyncVer ->
        case workspaceMaybe state >>= (.activeEditor) of
            Just ed
                | not (isTrashed ed.selectedDoc) && matchesEditorOrigin ed.selectedDoc state mDocId mSyncVer ->
                    clearAutoDismissNotice $ mapActiveEditor
                        (\ curEd -> curEd
                            { hasPendingEditorBody = True
                            , editorStats          = stats
                            }
                        )
                        state
            _ ->
                state
    EvtBodyChanged nextBodyText stats mDocId mSyncVer ->
        case workspaceMaybe state >>= (.activeEditor) of
            Just ed
                | not (isTrashed ed.selectedDoc) && matchesEditorOrigin ed.selectedDoc state mDocId mSyncVer ->
                    let nextBody :: DocumentBody
                        nextBody = DocumentBody nextBodyText
                        bodyChanged :: Bool
                        bodyChanged = nextBody /= ed.draft.body
                    in  clearAutoDismissNotice
                            $ syncBodyDirtyFlag
                            $ modifyWorkspace
                                (\ ws -> ws
                                    { activeEditor = fmap
                                        (\ curEd -> curEd
                                            { draft       = setDraftBody nextBody curEd.draft
                                            , editorStats = stats
                                            }
                                        )
                                        ws.activeEditor
                                    , extRuntime = ws.extRuntime
                                        { lintDiagnostics = if bodyChanged then [] else ws.extRuntime.lintDiagnostics
                                        }
                                    }
                                )
                                state
            _ ->
                state
    EvtCursorMoved stats ->
        mapActiveEditor (\ ed -> ed { editorStats = stats }) state
    EvtCursorPositionChanged{} ->
        state
    EvtOpenSearch showRep mInitQuery ->
        syncPreviewSearchStatus Nothing $ modifyWorkspace
            (\ ws ->
                let isEditable :: Bool
                    isEditable = maybe False (\ ed -> not (isTrashed ed.selectedDoc)) ws.activeEditor && ws.editorViewMode /= ModePreview
                    nextQuery :: Text
                    nextQuery = case mInitQuery of
                        Just q | not (Txt.null q) -> q
                        _                         -> ws.searchPanel.query
                in  ws
                        { searchPanel = ws.searchPanel
                            { isOpen      = True
                            , showReplace = isEditable && (showRep || ws.searchPanel.showReplace)
                            , query       = nextQuery
                            }
                        }
            )
            state
    EvtCloseSearch ->
        modifyWorkspace (\ ws -> ws { searchPanel = ws.searchPanel { isOpen = False } }) state
    EvtPreviewFindStep{} ->
        state
    EvtSearchStatus status ->
        modifyWorkspace (\ ws -> ws { searchPanel = setSearchStatus status ws.searchPanel }) state
    EvtHistoryState undoable redoable ->
        mapActiveEditor (\ ed -> ed { canUndo = undoable, canRedo = redoable }) state
    EvtPaletteKeyNav{} ->
        state
    EvtSplitRatioChanged{} ->
        state
    EvtRunExtensionShortcut{} ->
        state
    EvtShortcutKeyRecorded{} ->
        state
    EvtShortcutRecordCancelled ->
        state
    EvtShortcutRecordUnsupported{} ->
        state
    EvtMacroPlaySlotShortcut{} ->
        state
    EvtBuiltinShortcut{} ->
        state
    EvtHardwareKeyboardDetected ->
        modifyDevice (\ d -> d { hasExternalKeyboard = True }) state
    EvtMacroRecordingStateChanged{} ->
        state
    EvtMacroRecorded{} ->
        state
    EvtMacroReplayNeedExtension{} ->
        state
    EvtMacroReplayFinished{} ->
        state
    EvtEscapePressed{} ->
        state
    EvtMergeShortcut{} ->
        state

