{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.View.Modals.Confirm
    ( viewConfirmDialog
    , viewUnsavedNavModal
    , viewConfirmModal
    ) where

import qualified Data.Map.Strict                  as Map
import           Data.Maybe                       (isNothing)
import qualified Data.Set                         as Set
import           Data.Text                        (Text)
import qualified Data.Text                        as Txt
import           Miso
    ( View
    , text
    , textProp
    )
import qualified Miso.Html.Element                as H
import qualified Miso.Html.Event                  as HE
import qualified Miso.Html.Property               as HP
import           Miso.String                      (ms)
import           TamaTsuzura.Client.Action
    ( BulkOrganizeAction(..)
    , ClientAction(..)
    , DocumentsAction(..)
    , RevisionDiffAction(..)
    )
import           TamaTsuzura.Client.I18n
    ( OrganizeUiMessages(..)
    , UiMessages(..)
    )
import           TamaTsuzura.Client.OfflineSync
    ( NetworkStatus(..)
    , isLocalDocumentId
    )
import           TamaTsuzura.Client.State
    ( BulkOrganizeState(..)
    , ClientState(..)
    , ConfirmDialog(..)
    , DeviceState(..)
    , PendingNavigation(..)
    , WorkspaceAuthMode
    , WorkspaceLoadState(..)
    , WsAccountState(..)
    , WsDraftState(..)
    , WsListState(..)
    , WsOrganizeState(..)
    , WsSyncState(..)
    , WorkspaceState(..)
    , authModeSession
    )
import           TamaTsuzura.Client.State.Helpers
    ( hasActiveFilters
    , isCurrentDocumentDirty
    )
import           TamaTsuzura.Client.View.Common   (modalShell)

-- | 現在開いている確認ダイアログ（削除・ゴミ箱空化・復元・未保存遷移・ログアウト確認）を描画する。
viewConfirmDialog ::
       UiMessages
    -> ClientState
    -> WorkspaceAuthMode
    -> WorkspaceState
    -> ConfirmDialog
    -> View () () ClientState ClientAction
viewConfirmDialog msgs state mode ws dlg = case dlg of
    DlgSoftDelete docId ->
        if isLocalDocumentId docId
            then viewConfirmModal
                msgs.confirmLocalDeleteTitle
                msgs.confirmLocalDeleteBody
                msgs.actionConfirmLocalDelete
                msgs.actionCancel
                (DocumentsAct (ConfirmSoftDeleteDocument docId))
                (DocumentsAct CancelSoftDeleteDocument)
                "tt-btn tt-btn-danger"
            else viewConfirmModal
                msgs.confirmSoftDeleteTitle
                msgs.confirmSoftDeleteBody
                msgs.actionConfirmSoftDelete
                msgs.actionCancel
                (DocumentsAct (ConfirmSoftDeleteDocument docId))
                (DocumentsAct CancelSoftDeleteDocument)
                "tt-btn tt-btn-danger"
    DlgPermanentDelete docId ->
        if isLocalDocumentId docId
            then viewConfirmModal
                msgs.confirmLocalDeleteTitle
                msgs.confirmLocalDeleteBody
                msgs.actionConfirmLocalDelete
                msgs.actionCancel
                (DocumentsAct (ConfirmPermanentDelete docId))
                (DocumentsAct CancelPermanentDelete)
                "tt-btn tt-btn-danger"
            else viewConfirmModal
                msgs.confirmPermanentDelTitle
                msgs.confirmPermanentDelBody
                msgs.actionConfirmPermanentDel
                msgs.actionCancel
                (DocumentsAct (ConfirmPermanentDelete docId))
                (DocumentsAct CancelPermanentDelete)
                "tt-btn tt-btn-danger"
    DlgEmptyTrash ->
        let hasTrashFilter :: Bool
            hasTrashFilter = hasActiveFilters ws.list.filterState
        in  viewConfirmModal
                (if hasTrashFilter then msgs.confirmEmptyFilteredTrashTitle else msgs.confirmEmptyTrashTitle)
                (if hasTrashFilter then msgs.confirmEmptyFilteredTrashBody else msgs.confirmEmptyTrashBody)
                (if hasTrashFilter then msgs.actionConfirmEmptyFilteredTrash else msgs.actionConfirmEmptyTrash)
                msgs.actionCancel
                (DocumentsAct ConfirmEmptyTrash)
                (DocumentsAct CancelEmptyTrash)
                "tt-btn tt-btn-danger"
    DlgBulkPermanentDelete ->
        let cnt :: Int
            cnt = Set.size ws.organize.bulkOrganize.selectedDocIds
        in  viewConfirmModal
                msgs.organizeUi.confirmBulkPermanentDelTitle
                (msgs.organizeUi.confirmBulkPermanentDelPrefix <> Txt.pack (show cnt) <> msgs.organizeUi.confirmBulkPermanentDelSuffix)
                msgs.actionConfirmPermanentDel
                msgs.actionCancel
                (BulkOrganizeAct BulkConfirmPermanentDelete)
                (BulkOrganizeAct BulkCancelPermanentDelete)
                "tt-btn tt-btn-danger"
    DlgRestoreRevision revNo ->
        viewConfirmModal
            msgs.confirmRestoreRevTitle
            msgs.confirmRestoreRevBody
            msgs.actionConfirmRestoreRev
            msgs.actionCancel
            (RevisionDiffAct (ConfirmRestoreRevision revNo))
            (RevisionDiffAct CancelRestoreRevision)
            "tt-btn tt-btn-primary"
    DlgPendingNav NavLogout ->
        let hasPendingOrConflicts :: Bool
            hasPendingOrConflicts =
                not (Map.null ws.sync.pendingSaves)
                    || not (Map.null ws.sync.syncConflicts)

            hasStoredOrOrphanedDrafts :: Bool
            hasStoredOrOrphanedDrafts =
                not (Map.null ws.drafts.storedDrafts)
                    || not (Map.null ws.drafts.orphanedDrafts)

            hasUnverifiedProtected :: Bool
            hasUnverifiedProtected = ws.account.workspaceLoad.logoutProtectedWarning

            isDirty :: Bool
            isDirty = isCurrentDocumentDirty state

            isOfflineLogout :: Bool
            isOfflineLogout =
                state.device.networkStatus == NetworkOffline
                    || isNothing (authModeSession mode)
        in  if isOfflineLogout
                then viewConfirmModal
                    msgs.confirmOfflineLogoutTitle
                    (if isDirty || hasPendingOrConflicts || hasStoredOrOrphanedDrafts || hasUnverifiedProtected
                        then msgs.confirmOfflineLogoutUnsyncedBody
                        else msgs.confirmOfflineLogoutBody)
                    msgs.actionOfflineLocalLogout
                    msgs.actionCancel
                    (DocumentsAct ConfirmDiscardNavigation)
                    (DocumentsAct CancelPendingNavigation)
                    "tt-btn tt-btn-danger"
                else if isDirty
                    then viewUnsavedNavModal
                        msgs.confirmUnsavedTitle
                        (if hasPendingOrConflicts || hasUnverifiedProtected then msgs.confirmUnsavedLogoutPendingBody else msgs.confirmUnsavedLogoutBody)
                        msgs.actionSaveAndLogout
                        msgs.actionDiscardAndLogout
                        msgs.actionCancel
                    else if hasPendingOrConflicts || hasStoredOrOrphanedDrafts || hasUnverifiedProtected
                        then viewConfirmModal
                            msgs.confirmLogoutPendingTitle
                            msgs.confirmLogoutPendingOnlyBody
                            msgs.actionLogoutAnyway
                            msgs.actionCancel
                            (DocumentsAct ConfirmDiscardNavigation)
                            (DocumentsAct CancelPendingNavigation)
                            "tt-btn tt-btn-danger"
                        else viewConfirmModal
                            msgs.confirmLogoutPendingTitle
                            msgs.confirmLogoutCleanBody
                            msgs.actionLogout
                            msgs.actionCancel
                            (DocumentsAct ConfirmDiscardNavigation)
                            (DocumentsAct CancelPendingNavigation)
                            "tt-btn tt-btn-primary"
    DlgPendingNav _ ->
        viewUnsavedNavModal
            msgs.confirmUnsavedTitle
            msgs.confirmUnsavedBody
            msgs.actionSaveAndContinue
            msgs.actionDiscardAndContinue
            msgs.actionCancel

-- | 未保存変更がある状態での遷移確認モーダル（キャンセル・破棄・保存して続行の 3 択）を描画する。
viewUnsavedNavModal ::
       Text
    -> Text
    -> Text
    -> Text
    -> Text
    -> View () () ClientState ClientAction
viewUnsavedNavModal titleText bodyText saveLabel discardLabel cancelLabel =
    modalShell "" titleText (Just (DocumentsAct CancelPendingNavigation)) ""
        [ H.h2_ [ HP.class_ "tt-modal-title" ] [ text (ms titleText) ]
        , H.p_ [ HP.class_ "tt-modal-body" ] [ text (ms bodyText) ]
        , H.div_ [ HP.class_ "tt-modal-actions" ]
            [ H.button_
                [ HP.type_ "button"
                , HP.class_ "tt-btn tt-btn-secondary"
                , textProp "data-modal-close" "true"
                , HE.onClick (DocumentsAct CancelPendingNavigation)
                ]
                [ text (ms cancelLabel) ]
            , H.button_
                [ HP.type_ "button"
                , HP.class_ "tt-btn tt-btn-danger"
                , HE.onClick (DocumentsAct ConfirmDiscardNavigation)
                ]
                [ text (ms discardLabel) ]
            , H.button_
                [ HP.type_ "button"
                , HP.class_ "tt-btn tt-btn-primary"
                , HE.onClick (DocumentsAct ConfirmSaveAndNavigate)
                ]
                [ text (ms saveLabel) ]
            ]
        ]

-- | 汎用 2 択確認モーダル（キャンセル・実行）を描画する。
viewConfirmModal ::
       Text
    -> Text
    -> Text
    -> Text
    -> ClientAction
    -> ClientAction
    -> Text
    -> View () () ClientState ClientAction
viewConfirmModal titleText bodyText confirmLabel cancelLabel onConfirm onCancel confirmClass =
    modalShell "" titleText (Just onCancel) ""
        [ H.h2_ [ HP.class_ "tt-modal-title" ] [ text (ms titleText) ]
        , H.p_ [ HP.class_ "tt-modal-body" ] [ text (ms bodyText) ]
        , H.div_ [ HP.class_ "tt-modal-actions" ]
            [ H.button_
                [ HP.type_ "button"
                , HP.class_ "tt-btn tt-btn-secondary"
                , textProp "data-modal-close" "true"
                , HE.onClick onCancel
                ]
                [ text (ms cancelLabel) ]
            , H.button_
                [ HP.type_ "button"
                , HP.class_ (ms confirmClass)
                , HE.onClick onConfirm
                ]
                [ text (ms confirmLabel) ]
            ]
        ]
