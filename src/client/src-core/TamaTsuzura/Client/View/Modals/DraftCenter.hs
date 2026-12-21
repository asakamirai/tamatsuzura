{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.View.Modals.DraftCenter
    ( viewDraftCenterModal
    ) where

import qualified Data.Map.Strict                  as Map
import           Data.Maybe                       (isJust, isNothing)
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
    ( ClientAction(..)
    , DraftCenterMergeAction(..)
    )
import           TamaTsuzura.Client.DraftStorage  (StoredDraft(..))
import           TamaTsuzura.Client.I18n
    ( DiffUiMessages(..)
    , UiMessages(..)
    )
import           TamaTsuzura.Client.OfflineSync
    ( NetworkStatus(..)
    , PendingSyncSave(..)
    , SyncConflict(..)
    , isMergeableConflict
    )
import           TamaTsuzura.Client.State
    ( ClientState(..)
    , DeviceState(..)
    , DraftCenterState(..)
    , WsDraftState(..)
    , WsEditorState(..)
    , WsListState(..)
    , WsSyncState(..)
    , WorkspaceState(..)
    , conflictMergeMaybe
    , currentAuthSession
    )
import           TamaTsuzura.Client.State.Helpers
    ( collectDraftCenterStoredDrafts
    , countDraftCenterItems
    )
import           TamaTsuzura.Client.View.Common
    ( disabledAttr
    , displayTitle
    , formatLocalTimestamp
    , modalShell
    )
import           TamaTsuzura.Common.Document      (DocumentId)
import           TamaTsuzura.Common.Text          (ToText(..))

-- | 全フォルダ・ページ横断ドラフトセンターモーダル (M68 Phase 2)。
-- 未保存ローカルドラフト・孤立ドラフト・未同期保存キュー・同期競合を一元管理する。
viewDraftCenterModal ::
       UiMessages
    -> ClientState
    -> WorkspaceState
    -> View () () ClientState ClientAction
viewDraftCenterModal msgs state ws =
    let dUi :: DiffUiMessages
        dUi = msgs.diffUi

        storedItems :: [(DocumentId, StoredDraft, Bool)]
        storedItems = collectDraftCenterStoredDrafts state

        orphans :: [StoredDraft]
        orphans = Map.elems ws.drafts.orphanedDrafts

        pendingItems :: [PendingSyncSave]
        pendingItems = Map.elems ws.sync.pendingSaves

        conflicts :: [SyncConflict]
        conflicts = Map.elems ws.sync.syncConflicts

        totalCount :: Int
        totalCount = countDraftCenterItems state

        isOffline :: Bool
        isOffline = state.device.networkStatus == NetworkOffline || isNothing (currentAuthSession state)

        isSaving :: Bool
        isSaving = isJust ws.editor.activeSave

        isDocCreateBusy :: Bool
        isDocCreateBusy = ws.list.isCreatingDocument || ws.list.isImportingDocument

        renderStat :: Text -> Int -> Text -> View () () ClientState ClientAction
        renderStat lbl cnt cls =
            H.div_ [ HP.class_ (ms cls) ]
                [ H.span_ [ HP.class_ "tt-draft-center-stat-label" ] [ text (ms lbl) ]
                , H.strong_ [ HP.class_ "tt-draft-center-stat-value" ] [ text (ms (Txt.pack (show cnt))) ]
                ]

        renderStoredDraftRow :: (DocumentId, StoredDraft, Bool) -> View () () ClientState ClientAction
        renderStoredDraftRow (docId, sd, isCurrent) =
            let titleTxt :: Text
                titleTxt =
                    if Txt.null (Txt.strip sd.titleInput)
                        then msgs.untitledDocument
                        else sd.titleInput

                folderTxt :: Text
                folderTxt = Txt.strip sd.folderInput
            in  H.li_ [ HP.class_ "tt-draft-center-row" ]
                    [ H.div_ [ HP.class_ "tt-draft-center-row-info" ]
                        [ H.div_ [ HP.class_ "tt-draft-center-row-title-wrap" ]
                            ( [ H.span_ [ HP.class_ "tt-draft-center-row-title" ] [ text (ms titleTxt) ] ]
                                <> [ H.span_ [ HP.class_ "tt-draft-center-badge tt-draft-center-badge-current" ] [ text (ms dUi.draftCenterCurrentBadge) ]
                                   | isCurrent
                                   ]
                                <> [ H.span_ [ HP.class_ "tt-draft-center-badge" ] [ text (ms folderTxt) ]
                                   | not (Txt.null folderTxt)
                                   ]
                            )
                        , H.span_ [ HP.class_ "tt-draft-center-row-meta" ]
                            [ text (ms (formatLocalTimestamp state.device.tzOffsetMinutes sd.savedAt)) ]
                        ]
                    , H.div_ [ HP.class_ "tt-draft-center-row-actions" ]
                        [ H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-draft-center-open-btn"
                            , HE.onClick (DraftCenterMergeAct (DraftCenterOpenDocument docId))
                            ]
                            [ text (ms dUi.draftCenterActionOpen) ]
                        , H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-draft-center-discard-btn"
                              , HE.onClick (DraftCenterMergeAct (DraftCenterDiscardDraft docId))
                              ] <> disabledAttr isSaving
                            )
                            [ text (ms dUi.draftCenterActionDiscard) ]
                        ]
                    ]

        renderPendingRow :: PendingSyncSave -> View () () ClientState ClientAction
        renderPendingRow ps =
            H.li_ [ HP.class_ "tt-draft-center-row" ]
                [ H.div_ [ HP.class_ "tt-draft-center-row-info" ]
                    [ H.div_ [ HP.class_ "tt-draft-center-row-title-wrap" ]
                        ( [ H.span_ [ HP.class_ "tt-draft-center-row-title" ] [ text (ms (displayTitle msgs ps.title)) ] ]
                            <> [ H.span_ [ HP.class_ "tt-draft-center-badge tt-draft-center-badge-local" ] [ text (ms dUi.draftCenterLocalCreateBadge) ]
                               | ps.isLocalCreate
                               ]
                            <> [ H.span_ [ HP.class_ "tt-draft-center-badge" ] [ text (ms (toText fp)) ]
                               | Just fp <- [ps.folder]
                               ]
                        )
                    , H.span_ [ HP.class_ "tt-draft-center-row-meta" ]
                        [ text (ms (formatLocalTimestamp state.device.tzOffsetMinutes ps.queuedAt)) ]
                    ]
                , H.div_ [ HP.class_ "tt-draft-center-row-actions" ]
                    [ H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-draft-center-open-btn"
                        , HE.onClick (DraftCenterMergeAct (DraftCenterOpenDocument ps.docId))
                        ]
                        [ text (ms dUi.draftCenterActionOpen) ]
                    ]
                ]

        renderConflictRow :: SyncConflict -> View () () ClientState ClientAction
        renderConflictRow conflict =
            H.li_ [ HP.class_ "tt-draft-center-row tt-draft-center-row-warn" ]
                [ H.div_ [ HP.class_ "tt-draft-center-row-info" ]
                    [ H.div_ [ HP.class_ "tt-draft-center-row-title-wrap" ]
                        [ H.span_ [ HP.class_ "tt-draft-center-row-title" ] [ text (ms (displayTitle msgs conflict.localSave.title)) ] ]
                    , H.span_ [ HP.class_ "tt-draft-center-row-meta" ]
                        [ text (ms (conflict.reason <> " (base r" <> toText conflict.localSave.baseRevision <> ")")) ]
                    ]
                , H.div_ [ HP.class_ "tt-draft-center-row-actions" ]
                    ( [ H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-primary tt-btn-xs tt-draft-center-merge-btn"
                              , HE.onClick (DraftCenterMergeAct (DraftCenterOpenMerge conflict.docId))
                              ] <> disabledAttr (isOffline || isJust (conflictMergeMaybe state))
                            )
                            [ text (ms msgs.actionOpenConflictMerge) ]
                      | isMergeableConflict conflict
                      ]
                        <> [ H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                                  , HE.onClick (DraftCenterMergeAct (DraftCenterRecoverConflictAsNew conflict.docId))
                                  ] <> disabledAttr (isOffline || isDocCreateBusy)
                                )
                                [ text (ms msgs.actionRecoverConflictAsNew) ]
                           , H.button_
                                [ HP.type_ "button"
                                , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                                , HE.onClick (DraftCenterMergeAct (DraftCenterDiscardConflict conflict.docId))
                                ]
                                [ text (ms msgs.actionDismissConflict) ]
                           ]
                    )
                ]

        renderOrphanRow :: StoredDraft -> View () () ClientState ClientAction
        renderOrphanRow sd =
            let titleTxt :: Text
                titleTxt =
                    if Txt.null (Txt.strip sd.titleInput)
                        then msgs.untitledDocument
                        else sd.titleInput
            in  H.li_ [ HP.class_ "tt-draft-center-row tt-draft-center-row-warn" ]
                    [ H.div_ [ HP.class_ "tt-draft-center-row-info" ]
                        [ H.span_ [ HP.class_ "tt-draft-center-row-title" ] [ text (ms titleTxt) ]
                        , H.span_ [ HP.class_ "tt-draft-center-row-meta" ]
                            [ text (ms (formatLocalTimestamp state.device.tzOffsetMinutes sd.savedAt)) ]
                        ]
                    , H.div_ [ HP.class_ "tt-draft-center-row-actions" ]
                        [ H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-primary tt-btn-xs"
                              , HE.onClick (DraftCenterMergeAct (DraftCenterRecoverOrphan sd.docId))
                              ] <> disabledAttr (isOffline || isDocCreateBusy)
                            )
                            [ text (ms msgs.actionRecoverOrphanDraft) ]
                        , H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                            , HE.onClick (DraftCenterMergeAct (DraftCenterDiscardOrphan sd.docId))
                            ]
                            [ text (ms msgs.actionDiscardDraft) ]
                        ]
                    ]

        discardAllControls :: View () () ClientState ClientAction
        discardAllControls
            | ws.drafts.draftCenter.confirmDiscardAllDrafts =
                H.div_ [ HP.class_ "tt-draft-center-section-actions" ]
                    [ H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-danger tt-btn-xs tt-draft-center-confirm-discard-all-btn"
                          , HE.onClick (DraftCenterMergeAct DraftCenterConfirmDiscardAllDrafts)
                          ] <> disabledAttr isSaving
                        )
                        [ text (ms dUi.draftCenterConfirmDiscardAll) ]
                    , H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                        , HE.onClick (DraftCenterMergeAct DraftCenterCancelDiscardAllDrafts)
                        ]
                        [ text (ms msgs.actionCancel) ]
                    ]
            | otherwise =
                H.div_ [ HP.class_ "tt-draft-center-section-actions" ]
                    [ H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-danger tt-btn-xs tt-draft-center-discard-all-btn"
                          , HE.onClick (DraftCenterMergeAct DraftCenterRequestDiscardAllDrafts)
                          ] <> disabledAttr (isSaving || null storedItems)
                        )
                        [ text (ms dUi.draftCenterActionDiscardAll) ]
                    ]
    in  modalShell "" dUi.draftCenterTitle (Just (DraftCenterMergeAct CloseDraftCenter)) "tt-draft-center-modal"
            [ H.div_ [ HP.class_ "tt-modal-header-row" ]
                [ H.h2_ [ HP.class_ "tt-modal-title" ] [ text (ms dUi.draftCenterTitle) ]
                , H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                    , textProp "data-modal-close" "true"
                    , HE.onClick (DraftCenterMergeAct CloseDraftCenter)
                    ]
                    [ text (ms msgs.actionDismissError) ]
                ]
            , H.p_ [ HP.class_ "tt-modal-body" ] [ text (ms dUi.draftCenterLead) ]
            , H.div_ [ HP.class_ "tt-draft-center-stats" ]
                [ renderStat dUi.draftCenterStatDrafts    (length storedItems)  "tt-draft-center-stat"
                , renderStat dUi.draftCenterStatPending   (length pendingItems) (if null pendingItems then "tt-draft-center-stat" else "tt-draft-center-stat tt-draft-center-stat-primary")
                , renderStat dUi.draftCenterStatConflicts (length conflicts)    (if null conflicts then "tt-draft-center-stat" else "tt-draft-center-stat tt-draft-center-stat-warn")
                , renderStat dUi.draftCenterStatOrphans   (length orphans)      (if null orphans then "tt-draft-center-stat" else "tt-draft-center-stat tt-draft-center-stat-warn")
                ]
            , if totalCount == 0
                then H.p_ [ HP.class_ "tt-empty tt-draft-center-empty" ] [ text (ms dUi.draftCenterEmpty) ]
                else H.div_ [ HP.class_ "tt-draft-center-sections" ]
                    [ if null conflicts
                        then H.span_ [ HP.class_ "tt-slot-empty" ] []
                        else H.section_ [ HP.class_ "tt-draft-center-section" ]
                            [ H.div_ [ HP.class_ "tt-draft-center-section-head" ]
                                [ H.h3_ [ HP.class_ "tt-draft-center-section-title" ] [ text (ms dUi.draftCenterSecConflicts) ] ]
                            , H.ul_ [ HP.class_ "tt-draft-center-list" ] (map renderConflictRow conflicts)
                            ]
                    , if null pendingItems
                        then H.span_ [ HP.class_ "tt-slot-empty" ] []
                        else H.section_ [ HP.class_ "tt-draft-center-section" ]
                            [ H.div_ [ HP.class_ "tt-draft-center-section-head" ]
                                [ H.h3_ [ HP.class_ "tt-draft-center-section-title" ] [ text (ms dUi.draftCenterSecPending) ]
                                , H.button_
                                    ( [ HP.type_ "button"
                                      , HP.class_ "tt-btn tt-btn-primary tt-btn-xs tt-draft-center-sync-btn"
                                      , HE.onClick (DraftCenterMergeAct DraftCenterSyncNow)
                                      ] <> disabledAttr (isOffline || isSaving || isJust ws.sync.syncingDocId)
                                    )
                                    [ text (ms dUi.draftCenterActionSyncAll) ]
                                ]
                            , H.ul_ [ HP.class_ "tt-draft-center-list" ] (map renderPendingRow pendingItems)
                            ]
                    , if null storedItems
                        then H.span_ [ HP.class_ "tt-slot-empty" ] []
                        else H.section_ [ HP.class_ "tt-draft-center-section" ]
                            [ H.div_ [ HP.class_ "tt-draft-center-section-head" ]
                                [ H.h3_ [ HP.class_ "tt-draft-center-section-title" ] [ text (ms dUi.draftCenterSecDrafts) ]
                                , discardAllControls
                                ]
                            , H.ul_ [ HP.class_ "tt-draft-center-list" ] (map renderStoredDraftRow storedItems)
                            ]
                    , if null orphans
                        then H.span_ [ HP.class_ "tt-slot-empty" ] []
                        else H.section_ [ HP.class_ "tt-draft-center-section" ]
                            [ H.div_ [ HP.class_ "tt-draft-center-section-head" ]
                                [ H.h3_ [ HP.class_ "tt-draft-center-section-title" ] [ text (ms dUi.draftCenterSecOrphans) ] ]
                            , H.ul_ [ HP.class_ "tt-draft-center-list" ] (map renderOrphanRow orphans)
                            ]
                    ]
            , H.div_ [ HP.class_ "tt-modal-actions" ]
                [ H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-secondary"
                    , textProp "data-modal-close" "true"
                    , HE.onClick (DraftCenterMergeAct CloseDraftCenter)
                    ]
                    [ text (ms msgs.shortcutsModalClose) ]
                ]
            ]
