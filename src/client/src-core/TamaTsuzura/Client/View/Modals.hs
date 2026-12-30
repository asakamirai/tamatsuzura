{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.View.Modals
    ( viewModals
    ) where

import           Miso                                        (View)
import qualified Miso.Html.Element                           as H
import qualified Miso.Html.Property                          as HP
import           TamaTsuzura.Client.Action                   (ClientAction)
import           TamaTsuzura.Client.I18n                     (UiMessages)
import           TamaTsuzura.Client.OfflineSync
    ( DeviceLayoutPrefs(..)
    , DisplaySettings(..)
    )
import           TamaTsuzura.Client.State
    ( ActiveEditor(..)
    , ActiveModal(..)
    , ClientState(..)
    , DeviceState(..)
    , EditorDraft(..)
    , SessionState(..)
    , WorkspaceAuthMode
    , WsEditorState(..)
    , WsTransferState(..)
    , WsUiState(..)
    , WorkspaceState(..)
    )
import           TamaTsuzura.Client.View.Common              (emptySlot)
import           TamaTsuzura.Client.View.Diff
    ( viewDiffBeforeSaveModal
    , viewPruneRevisionsModal
    )
import           TamaTsuzura.Client.View.Modals.BackupZip    (viewBackupZipModal)
import           TamaTsuzura.Client.View.Modals.Confirm      (viewConfirmDialog)
import           TamaTsuzura.Client.View.Modals.DraftCenter  (viewDraftCenterModal)
import           TamaTsuzura.Client.View.Modals.ExportPrompt
    ( viewExportModal
    , viewExtensionParamPromptModal
    )
import           TamaTsuzura.Client.View.Modals.Merge        (viewConflictMergeModal)
import           TamaTsuzura.Client.View.Modals.Palette      (viewCommandPaletteModal)
import           TamaTsuzura.Client.View.Modals.ShareTemplate
    ( viewDocumentShareModal
    , viewTemplateModal
    )
import           TamaTsuzura.Client.View.Modals.Tools        (viewMacroManagerModal)
import           TamaTsuzura.Client.View.Settings            (viewSettingsModal)

-- | 現在開いている各種確認・設定・診断・エクスポート・マージモーダル領域を描画する。
viewModals :: UiMessages -> ClientState -> View () () ClientState ClientAction
viewModals msgs state = case state.session of
    SessionBooting ->
        H.div_ [ HP.class_ "tt-modals" ]
            [ emptySlot
            , emptySlot
            ]
    SessionUnauthenticated _ mTab _ ->
        H.div_ [ HP.class_ "tt-modals" ]
            [ maybe emptySlot (viewSettingsModal msgs state) mTab
            , emptySlot
            ]
    SessionPublicShare _ _ mTab ->
        H.div_ [ HP.class_ "tt-modals" ]
            [ maybe emptySlot (viewSettingsModal msgs state) mTab
            , emptySlot
            ]
    SessionWorkspace mode ws ->
        H.div_ [ HP.class_ "tt-modals" ]
            [ activeModalView ws
            , activeConfirmView mode ws
            ]
  where
    activeModalView :: WorkspaceState -> View () () ClientState ClientAction
    activeModalView ws = case ws.ui.activeModal of
        Nothing -> emptySlot
        Just (ModalSettings tab) ->
            viewSettingsModal msgs state tab
        Just (ModalConflictMerge mergeState) ->
            viewConflictMergeModal msgs state ws mergeState
        Just ModalCommandPalette ->
            viewCommandPaletteModal msgs state ws
        Just ModalExport -> case ws.editor.activeEditor of
            Just ed ->
                viewExportModal
                    msgs
                    state
                    ed.draft.titleInput
                    ed.draft.body
                    ed.draft.format
                    state.device.displaySettings.device.markdownGfmBreaks
                    state.device.exportOptions
            Nothing -> emptySlot
        Just ModalBackupZip ->
            viewBackupZipModal msgs state ws
        Just ModalTemplate ->
            viewTemplateModal msgs state ws
        Just ModalShare ->
            viewDocumentShareModal msgs state ws.transfer.shareModal
        Just ModalDiffBeforeSave -> case ws.editor.activeEditor of
            Just ed -> viewDiffBeforeSaveModal msgs state ed.selectedDoc
            Nothing -> emptySlot
        Just ModalMacroManager ->
            viewMacroManagerModal msgs state
        Just ModalDraftCenter ->
            viewDraftCenterModal msgs state ws
        Just (ModalExtensionParamPrompt pr) ->
            viewExtensionParamPromptModal msgs state pr
        Just (ModalPruneRevisions ps) ->
            viewPruneRevisionsModal msgs state ps

    activeConfirmView :: WorkspaceAuthMode -> WorkspaceState -> View () () ClientState ClientAction
    activeConfirmView mode ws =
        maybe emptySlot (viewConfirmDialog msgs state mode ws) ws.ui.activeConfirm
