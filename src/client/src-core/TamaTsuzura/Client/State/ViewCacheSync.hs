{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | 執筆統計・アウトライン・プレビュー AST・プレビュー内検索・差分描画・エクスポート・
-- バックアップ計画・3-way マージプレビュー・公開共有・一覧タイムスタンプの各 View キャッシュ同期と
-- 参照解決を担う純粋ヘルパ群 (M79 RF-CLH-06 / RF-CLH-07)。
module TamaTsuzura.Client.State.ViewCacheSync
    ( -- * 執筆統計・アウトライン・プレビュー AST およびプレビュー内検索キャッシュ
      syncWritingStatsCache
    , invalidateOutlineCache
    , syncPreviewCache
    , syncPreviewSearchStatus
    , stepPreviewSearchMatch
      -- * 差分描画キー構築・差分レンダリングキャッシュ
    , diffContextCode
    , mkRevDetailDiffKey
    , mkRevCompareDiffKey
    , mkRevDraftDiffKey
    , mkSaveDiffKey
    , mkMergePreviewDiffKey
    , computeUnifiedDiffRendered
    , computeParsedDiffRendered
    , syncDiffRenderCache
    , resolveDiffRenderedContent
      -- * エクスポート・バックアップ計画・マージ・公開共有・一覧タイムスタンプキャッシュ
    , syncExportModalCache
    , resolveExportModalResult
    , syncBackupPlanCache
    , resolveBackupPlanStats
    , syncMergePreviewCache
    , resolveMergePreviewDiff
    , syncPublicShareCache
    , resolvePublicShareRender
    , syncDocTimestampsCache
    , resolveDocRowTimestamp
    ) where

import           Data.Map.Strict                     (Map)
import qualified Data.Map.Strict                     as Map
import           Data.Maybe                          (fromMaybe, isJust, isNothing)
import           Data.Text                           (Text)
import qualified Data.Text                           as Txt
import           Data.Time.Clock                     (UTCTime)
import           TamaTsuzura.Client.BackupZip
    ( BackupDocumentEntry(..)
    , BackupEntryIssue
    , BackupRestorePlan(..)
    , ParsedBackupBundle(..)
    , ParsedZipArchive(..)
    , ZipImportPlan(..)
    , planBackupRestore
    , planZipImport
    )
import           TamaTsuzura.Client.CodeHighlight    (CodeTokenKind)
import           TamaTsuzura.Client.EditorBridge
    ( computeOutlineSectionCharCounts
    , computeWritingStatsWithOptions
    , defaultReadingSpeedCpm
    , emptyWritingStats
    , sanitizeReadingSpeedCpm
    )
import           TamaTsuzura.Client.FileTransfer
    ( ExportConversionOptions(..)
    , ExportSiteWarningKind
    , ExportSpec(..)
    , buildConvertedExportSpecWithGfmBreaks
    , collectExportSiteWarnings
    )
import           TamaTsuzura.Client.I18n
    ( OrganizeUiMessages(..)
    , UiMessages(..)
    )
import           TamaTsuzura.Client.Markdown
    ( LocatedMarkdownBlock
    , OutlineHeading(..)
    , PreviewSearchResult(..)
    , PreviewSearchSpec(..)
    , evaluatePreviewSearch
    , extractOutlineHeadings
    , extractOutlineHeadingsFast
    , firstPreviewMatchForLine
    , parseMarkdownLocated
    , parsePlainTextLocated
    , pretokenizeCodeBlocks
    )
import           TamaTsuzura.Client.OfflineSync
    ( DeviceLayoutPrefs(..)
    , DisplaySettings(..)
    )
import           TamaTsuzura.Client.State
    ( ActiveEditor(..)
    , ActiveMenu(..)
    , ActiveModal(..)
    , BackupPlanCache(..)
    , BackupPlanSourceKey(..)
    , BackupZipModalState(..)
    , ClientState(..)
    , ConflictMergeState(..)
    , DeviceState(..)
    , DiffBeforeSaveContext(..)
    , DiffBeforeSaveState(..)
    , DiffRenderCache(..)
    , DiffRenderKey(..)
    , DiffRenderSlot(..)
    , DiffRenderedContent(..)
    , DocTimestampsCache(..)
    , EditorDraft(..)
    , EditorViewMode(..)
    , ExportModalCache(..)
    , MergePreviewBaseline(..)
    , MergePreviewCache(..)
    , MergeSession(..)
    , MergeViewTab(..)
    , OutlineEntry(..)
    , OutlineState(..)
    , PreviewCacheState(..)
    , PublicShareRenderCache(..)
    , PublicShareViewState(..)
    , RevisionDetailTab(..)
    , RevisionHistoryState(..)
    , SearchPanelState(..)
    , SessionState(..)
    , ViewCacheState(..)
    , WsAccountState(..)
    , WsEditorState(..)
    , WsListState(..)
    , WsToolsState(..)
    , WsTransferState(..)
    , WsUiState(..)
    , WorkspaceState(..)
    , WritingStatsState(..)
    , defaultRevBodyDisplayLimit
    , emptyRevisionHistoryState
    , emptyViewCacheState
    , formatLocalTimestamp
    , initialDiffBeforeSaveState
    , modifyWorkspace
    , publicShareDocumentMaybe
    , selectedDocId
    , selectedDocumentMaybe
    , withWorkspaceOr
    , workspaceMaybe
    )
import           TamaTsuzura.Client.State.DocHelpers (buildMergePreviewDiff)
import           TamaTsuzura.Client.State.UiHelpers  (effectiveDiffDisplayMode)
import           TamaTsuzura.Common.Diff
    ( ParsedDiff(..)
    , UnifiedDiff
    , parseUnifiedDiff
    )
import           TamaTsuzura.Common.Document
    ( Document
    , DocumentBody
    , DocumentFormat(..)
    , DocumentId
    , DocumentSummary(..)
    , DocumentTitle
    , FolderPath
    , isSummaryTrashed
    )
import           TamaTsuzura.Common.InlineDiff
    ( DiffDisplayMode(..)
    , buildSideBySideDiffView
    , buildUnifiedDiffView
    )
import           TamaTsuzura.Common.Revision
    ( RevisionCompareResponse(..)
    , RevisionDetail(..)
    , RevisionSummary(..)
    )
import           TamaTsuzura.Common.Share            (PublicSharedDocument(..))
import           TamaTsuzura.Common.Text             (ToText(..))

-- | 執筆統計詳細ポップオーバー展開中または現在文書に目標文字数が設定されている場合のみ、
-- 本文・フォーマット・読了速度の変更差分に応じて 'cachedWritingStats' を遅延再計算・メモ化する。
syncWritingStatsCache :: ClientState -> ClientState
syncWritingStatsCache state = modifyWorkspace syncWs state
  where
    speedCpm :: Int
    speedCpm = sanitizeReadingSpeedCpm state.device.displaySettings.device.readingSpeedCpm

    syncWs :: WorkspaceState -> WorkspaceState
    syncWs ws = case ws.editor.activeEditor of
        Nothing ->
            if Txt.null ws.editor.writingStats.cachedWritingStatsSource
                && ws.editor.writingStats.cachedWritingStatsFormat == FormatMarkdown
                && ws.editor.writingStats.cachedWritingStatsSpeed == defaultReadingSpeedCpm
                && ws.editor.writingStats.cachedWritingStats == emptyWritingStats
                then ws
                else ws
                    { editor = ws.editor
                        { writingStats = ws.editor.writingStats
                        { cachedWritingStatsSource = ""
                        , cachedWritingStatsFormat = FormatMarkdown
                        , cachedWritingStatsSpeed  = defaultReadingSpeedCpm
                        , cachedWritingStats       = emptyWritingStats
                        }
                        }
                    }
        Just ed
            | ws.ui.activeMenu /= Just MenuWritingStats && isNothing (Map.lookup ed.selectedDoc.id ws.editor.writingStats.writingGoals) ->
                ws
            | otherwise ->
                let rawBody :: Text
                    rawBody = toText ed.draft.body

                    curFmt :: DocumentFormat
                    curFmt = ed.draft.format
                in  if rawBody == ws.editor.writingStats.cachedWritingStatsSource
                        && curFmt == ws.editor.writingStats.cachedWritingStatsFormat
                        && speedCpm == ws.editor.writingStats.cachedWritingStatsSpeed
                        then ws
                        else ws
                            { editor = ws.editor
                                { writingStats = ws.editor.writingStats
                                { cachedWritingStatsSource = rawBody
                                , cachedWritingStatsFormat = curFmt
                                , cachedWritingStatsSpeed  = speedCpm
                                , cachedWritingStats       = computeWritingStatsWithOptions curFmt speedCpm rawBody
                                }
                                }
                            }

-- | 文書切替やアウトライン閉鎖時にライブアウトラインのキャッシュを O(1) で無効化・解放する。
invalidateOutlineCache :: ClientState -> ClientState
invalidateOutlineCache = modifyWorkspace $ \ ws ->
    if not ws.editor.outline.hasCachedOutline
        && Txt.null ws.editor.outline.cachedOutlineSource
        && null ws.editor.outline.cachedOutlineEntries
        then ws
        else ws
            { editor = ws.editor
                { outline = ws.editor.outline
                { hasCachedOutline     = False
                , cachedOutlineSource  = ""
                , cachedOutlineEntries = []
                }
                }
            }

-- | プレビュー表示中またはライブアウトライン表示中かつ本文・形式が変更された場合のみ、
-- ソース行番号付きプレビュー AST ('parseMarkdownLocated' / 'parsePlainTextLocated') を
-- 1 回だけパースしてキャッシュ更新する。
-- 文書未選択時は旧文書の AST・見出し一覧を解放してメモリ残留を防ぐ。
syncPreviewCache :: ClientState -> ClientState
syncPreviewCache = modifyWorkspace syncWs
  where
    clearPreviewCache :: PreviewCacheState -> PreviewCacheState
    clearPreviewCache pc = pc
        { hasCachedPreview        = False
        , cachedPreviewFormat     = FormatMarkdown
        , cachedPreviewSource     = ""
        , cachedPreviewBlocks     = []
        , cachedPreviewHeadings   = []
        , cachedPreviewCodeTokens = Map.empty
        }

    clearOutlineCache :: OutlineState -> OutlineState
    clearOutlineCache ol = ol
        { hasCachedOutline     = False
        , cachedOutlineSource  = ""
        , cachedOutlineEntries = []
        }

    syncWs :: WorkspaceState -> WorkspaceState
    syncWs ws = case ws.editor.activeEditor of
        Nothing ->
            if not ws.editor.previewCache.hasCachedPreview
                && Txt.null ws.editor.previewCache.cachedPreviewSource
                && null ws.editor.previewCache.cachedPreviewBlocks
                && null ws.editor.previewCache.cachedPreviewHeadings
                && Map.null ws.editor.previewCache.cachedPreviewCodeTokens
                && not ws.editor.outline.hasCachedOutline
                && Txt.null ws.editor.outline.cachedOutlineSource
                && null ws.editor.outline.cachedOutlineEntries
                then ws
                else ws
                    { editor = ws.editor
                        { previewCache = clearPreviewCache ws.editor.previewCache
                        , outline      = clearOutlineCache ws.editor.outline
                        }
                    }
        Just ed -> syncForEditor ws ed

    syncForEditor :: WorkspaceState -> ActiveEditor -> WorkspaceState
    syncForEditor ws ed
        | ed.draft.format /= FormatMarkdown =
            let clearedOutline :: WorkspaceState
                clearedOutline =
                    if not ws.editor.outline.hasCachedOutline
                        && Txt.null ws.editor.outline.cachedOutlineSource
                        && null ws.editor.outline.cachedOutlineEntries
                        then ws
                        else ws
                            { editor = ws.editor
                                { outline = clearOutlineCache ws.editor.outline
                                }
                            }
            in  if previewStale
                    then clearedOutline
                        { editor = clearedOutline.editor
                            { previewCache = clearedOutline.editor.previewCache
                            { hasCachedPreview        = True
                            , cachedPreviewFormat     = ed.draft.format
                            , cachedPreviewSource     = rawBody
                            , cachedPreviewBlocks     = parsePlainTextLocated rawBody
                            , cachedPreviewHeadings   = []
                            , cachedPreviewCodeTokens = Map.empty
                            }
                            }
                        }
                    else if not needsPreview && clearedOutline.editor.previewCache.hasCachedPreview
                        then clearedOutline
                            { editor = clearedOutline.editor
                                { previewCache = clearPreviewCache clearedOutline.editor.previewCache
                                }
                            }
                        else clearedOutline
        | not previewStale && not outlineStale =
            let clearPrev :: Bool
                clearPrev = not needsPreview && ws.editor.previewCache.hasCachedPreview

                clearOut :: Bool
                clearOut = not needsOutline && ws.editor.outline.hasCachedOutline
            in  if not clearPrev && not clearOut
                    then ws
                    else ws
                        { editor = ws.editor
                            { previewCache =
                                if clearPrev
                                    then clearPreviewCache ws.editor.previewCache
                                    else ws.editor.previewCache
                            , outline      =
                                if clearOut
                                    then clearOutlineCache ws.editor.outline
                                    else ws.editor.outline
                            }
                        }
        | not previewStale && outlineStale =
            let headings :: [OutlineHeading]
                headings
                    | ws.editor.previewCache.hasCachedPreview
                        && ws.editor.previewCache.cachedPreviewFormat == FormatMarkdown
                        && ws.editor.previewCache.cachedPreviewSource == rawBody =
                        ws.editor.previewCache.cachedPreviewHeadings
                    | otherwise =
                        extractOutlineHeadingsFast rawBody

                charCounts :: [Int]
                charCounts = computeOutlineSectionCharCounts FormatMarkdown rawBody (map (\ h -> (h.level, h.sourceLine)) headings)

                nextPreviewCache :: PreviewCacheState
                nextPreviewCache =
                    if not needsPreview && ws.editor.previewCache.hasCachedPreview
                        then clearPreviewCache ws.editor.previewCache
                        else ws.editor.previewCache
            in  ws
                { editor = ws.editor
                    { previewCache = nextPreviewCache
                    , outline      = ws.editor.outline
                        { hasCachedOutline     = True
                        , cachedOutlineSource  = rawBody
                        , cachedOutlineEntries = zipWith OutlineEntry headings charCounts
                        }
                    }
                }
        | otherwise =
            let located :: [LocatedMarkdownBlock]
                located = parseMarkdownLocated rawBody

                headings :: [OutlineHeading]
                headings = extractOutlineHeadings located

                codeTokens :: Map (Maybe Text, Text) [(CodeTokenKind, Text)]
                codeTokens = pretokenizeCodeBlocks located

                withPreview :: WorkspaceState
                withPreview = ws
                    { editor = ws.editor
                        { previewCache = ws.editor.previewCache
                        { hasCachedPreview        = True
                        , cachedPreviewFormat     = FormatMarkdown
                        , cachedPreviewSource     = rawBody
                        , cachedPreviewBlocks     = located
                        , cachedPreviewHeadings   = headings
                        , cachedPreviewCodeTokens = codeTokens
                        }
                        }
                    }
            in  if outlineStale
                    then
                        let charCounts :: [Int]
                            charCounts = computeOutlineSectionCharCounts FormatMarkdown rawBody (map (\ h -> (h.level, h.sourceLine)) headings)
                        in  withPreview
                            { editor = withPreview.editor
                                { outline = withPreview.editor.outline
                                    { hasCachedOutline     = True
                                    , cachedOutlineSource  = rawBody
                                    , cachedOutlineEntries = zipWith OutlineEntry headings charCounts
                                    }
                                }
                            }
                    else if not needsOutline && withPreview.editor.outline.hasCachedOutline
                        then withPreview
                            { editor = withPreview.editor
                                { outline = clearOutlineCache withPreview.editor.outline
                                }
                            }
                        else withPreview
      where
        rawBody :: Text
        rawBody = toText ed.draft.body

        needsPreview :: Bool
        needsPreview = ws.editor.editorViewMode /= ModeEdit

        needsOutline :: Bool
        needsOutline = isJust ws.ui.inspectorTab && ed.draft.format == FormatMarkdown

        previewStale :: Bool
        previewStale =
            needsPreview
                && not (ws.editor.previewCache.hasCachedPreview
                            && ws.editor.previewCache.cachedPreviewFormat == ed.draft.format
                            && ws.editor.previewCache.cachedPreviewSource == rawBody)

        outlineStale :: Bool
        outlineStale =
            needsOutline && not (ws.editor.outline.hasCachedOutline && ws.editor.outline.cachedOutlineSource == rawBody)

-- | プレビュー専用モード (@ModePreview@) の検索一致件数・アクティブ一致番号・ブロック展開上限を同期する。
-- @mTargetLine@ が 'Just ln' の場合は該当ソース行以降で最初に出現する一致を選択し、
-- アクティブ一致が 250 ブロック制限外にある場合は自動で 'previewRenderLimit' を拡張する。
syncPreviewSearchStatus :: Maybe Int -> ClientState -> ClientState
syncPreviewSearchStatus mTargetLine state = case workspaceMaybe state of
    Nothing -> state
    Just ws
        | ws.editor.editorViewMode /= ModePreview || not ws.editor.searchPanel.isOpen -> state
        | Txt.null ws.editor.searchPanel.query ->
            modifyWorkspace (\ w -> w { editor = w.editor { searchPanel = updatePreviewSearchPanel False 0 0 False w.editor.searchPanel } }) state
        | otherwise ->
            let synced :: ClientState
                synced = syncPreviewCache state
            in  flip modifyWorkspace synced $ \ sw ->
                    let blocks :: [LocatedMarkdownBlock]
                        blocks = sw.editor.previewCache.cachedPreviewBlocks

                        sp :: SearchPanelState
                        sp = sw.editor.searchPanel

                        probeSpec :: PreviewSearchSpec
                        probeSpec = PreviewSearchSpec
                            { psQuery         = sp.query
                            , psCaseSensitive = sp.caseSensitive
                            , psWholeWord     = sp.wholeWord
                            , psActiveMatch   = 0
                            }

                        probeRes :: PreviewSearchResult
                        probeRes = evaluatePreviewSearch probeSpec blocks

                        chosenActive :: Int
                        chosenActive
                            | probeRes.psMatchCount <= 0 = 0
                            | Just ln <- mTargetLine =
                                let hitIdx :: Int
                                    hitIdx = firstPreviewMatchForLine probeSpec ln blocks
                                in  if hitIdx >= 1 && hitIdx <= probeRes.psMatchCount then hitIdx else 1
                            | sp.activeMatch >= 1 && sp.activeMatch <= probeRes.psMatchCount = sp.activeMatch
                            | otherwise = 1

                        locatedRes :: PreviewSearchResult
                        locatedRes =
                            if chosenActive > 0
                                then evaluatePreviewSearch (probeSpec { psActiveMatch = chosenActive }) blocks
                                else probeRes

                        nextLimit :: Int
                        nextLimit = case locatedRes.psActiveBlockIdx of
                            Just blkIdx | blkIdx >= sw.editor.previewCache.previewRenderLimit -> blkIdx + 1
                            _                                                          -> sw.editor.previewCache.previewRenderLimit
                    in  sw
                        { editor = sw.editor
                            { previewCache = sw.editor.previewCache { previewRenderLimit = nextLimit }
                            , searchPanel  = updatePreviewSearchPanel False locatedRes.psMatchCount chosenActive locatedRes.psMatchCapped sp
                            }
                        }

updatePreviewSearchPanel :: Bool -> Int -> Int -> Bool -> SearchPanelState -> SearchPanelState
updatePreviewSearchPanel showRep cnt act capped sp = SearchPanelState
    { isOpen        = sp.isOpen
    , showReplace   = showRep
    , query         = sp.query
    , replacement   = sp.replacement
    , caseSensitive = sp.caseSensitive
    , wholeWord     = sp.wholeWord
    , useRegex      = sp.useRegex
    , matchCount    = cnt
    , activeMatch   = act
    , matchCapped   = capped
    , regexError    = Nothing
    }

-- | プレビュー専用モード (@ModePreview@) の検索一致位置を次 (@True@) または前 (@False@) へ循環移動する。
stepPreviewSearchMatch :: Bool -> ClientState -> ClientState
stepPreviewSearchMatch forward state =
    let synced :: ClientState
        synced = syncPreviewSearchStatus Nothing state
    in  case workspaceMaybe synced of
            Nothing -> synced
            Just ws ->
                let sp :: SearchPanelState
                    sp = ws.editor.searchPanel

                    cnt :: Int
                    cnt = sp.matchCount

                    cur :: Int
                    cur = sp.activeMatch
                in  if cnt <= 0
                        then synced
                        else
                            let nextIdx :: Int
                                nextIdx
                                    | forward   = if cur < 1 || cur >= cnt then 1 else cur + 1
                                    | otherwise = if cur <= 1 || cur > cnt then cnt else cur - 1
                            in  syncPreviewSearchStatus Nothing
                                    (modifyWorkspace (\ w -> w { editor = w.editor { searchPanel = updatePreviewSearchPanel False cnt nextIdx sp.matchCapped sp } }) synced)

-- | 'DiffBeforeSaveContext' を差分キャッシュキー用の整数コードへ正規化する。
diffContextCode :: DiffBeforeSaveContext -> Int
diffContextCode (SaveDiffContextLines n) = n
diffContextCode SaveDiffContextFull      = -1

-- | リビジョン詳細「差分」タブ用の軽量キャッシュキーを構築する。
mkRevDetailDiffKey :: ClientState -> RevisionDetail -> DiffRenderKey
mkRevDetailDiffKey state detail =
    let rh :: RevisionHistoryState
        rh = maybe emptyRevisionHistoryState (.tools.revisionHistory) (workspaceMaybe state)

        raw :: Text
        raw = toText detail.diff
    in  DiffKeyRevDetail
            rh.documentId
            detail.revision
            rh.detailContextLines
            rh.detailRequestSeq
            (Txt.take 32 raw)
            (Txt.takeEnd 32 raw)
            (effectiveDiffDisplayMode state)
            rh.diffLineLimit

-- | リビジョン履歴「2 版比較」タブ用の軽量キャッシュキーを構築する。
mkRevCompareDiffKey :: ClientState -> RevisionCompareResponse -> DiffRenderKey
mkRevCompareDiffKey state cmp =
    let rh :: RevisionHistoryState
        rh = maybe emptyRevisionHistoryState (.tools.revisionHistory) (workspaceMaybe state)

        raw :: Text
        raw = toText cmp.bodyDiff
    in  DiffKeyRevCompare
            rh.documentId
            cmp.fromRevision.revision
            cmp.toRevision.revision
            rh.compareContextLines
            rh.compareRequestSeq
            (Txt.take 32 raw)
            (Txt.takeEnd 32 raw)
            (effectiveDiffDisplayMode state)
            rh.diffLineLimit

-- | リビジョン履歴「編集中と比較」タブ用の軽量キャッシュキーを構築する。
mkRevDraftDiffKey :: ClientState -> DiffRenderKey
mkRevDraftDiffKey state =
    let rh :: RevisionHistoryState
        rh = maybe emptyRevisionHistoryState (.tools.revisionHistory) (workspaceMaybe state)

        vc :: ViewCacheState
        vc = maybe emptyViewCacheState (.account.viewCache) (workspaceMaybe state)
    in  DiffKeyRevDraft
            rh.documentId
            rh.selectedRevision
            (diffContextCode rh.draftDiffContext)
            rh.draftDiffAdded
            rh.draftDiffRemoved
            vc.vcDraftBodySeq
            (effectiveDiffDisplayMode state)
            rh.diffLineLimit

-- | 保存前差分確認モーダル用の軽量キャッシュキーを構築する。
mkSaveDiffKey :: ClientState -> DiffRenderKey
mkSaveDiffKey state =
    let ds :: DiffBeforeSaveState
        ds = maybe initialDiffBeforeSaveState (.transfer.diffBeforeSave) (workspaceMaybe state)

        vc :: ViewCacheState
        vc = maybe emptyViewCacheState (.account.viewCache) (workspaceMaybe state)
    in  DiffKeySaveDiff
            (selectedDocId state)
            (fmap (.revision) (selectedDocumentMaybe state))
            (diffContextCode ds.saveDiffContext)
            ds.saveDiffAddedCount
            ds.saveDiffRemovedCount
            vc.vcDraftBodySeq
            (effectiveDiffDisplayMode state)
            ds.saveDiffLineLimit

-- | 3-way マージ「結果プレビュー」タブ用の軽量キャッシュキーを構築する。
mkMergePreviewDiffKey :: UiMessages -> ClientState -> MergeSession -> DiffRenderKey
mkMergePreviewDiffKey msgs state mSess =
    DiffKeyMergePreview
        mSess.docId
        mSess.baseRevision
        mSess.serverDocument.revision
        (mSess.previewBaseline == MergePreviewVsBase)
        mSess.choices
        msgs.mergeLabelOurs
        msgs.mergeLabelTheirs
        (effectiveDiffDisplayMode state)
        mSess.previewDiffLineLimit

-- | 生の Unified Diff テキストからパースおよび文字単位インライン差分済みの描画データを算出する。
computeUnifiedDiffRendered :: DiffDisplayMode -> Int -> UnifiedDiff -> DiffRenderedContent
computeUnifiedDiffRendered effMode lineLimit diff
    | Txt.null (toText diff) = DiffRenderedEmpty
    | otherwise = case parseUnifiedDiff diff of
        Left _       -> DiffRenderedRaw (Txt.take defaultRevBodyDisplayLimit (toText diff))
        Right parsed -> computeParsedDiffRendered effMode lineLimit parsed

-- | パース済み 'ParsedDiff' から Unified / Side-by-Side 描画用ハンクと省略フラグを算出する。
computeParsedDiffRendered :: DiffDisplayMode -> Int -> ParsedDiff -> DiffRenderedContent
computeParsedDiffRendered effMode lineLimit parsed
    | null parsed.hunks = DiffRenderedEmpty
    | otherwise = case effMode of
        DiffModeUnified ->
            let (uHunks, trunc) = buildUnifiedDiffView lineLimit parsed
            in  DiffRenderedUnified uHunks trunc
        DiffModeSideBySide ->
            let (sHunks, trunc) = buildSideBySideDiffView lineLimit parsed
            in  DiffRenderedSideBySide sHunks trunc

-- | 形式変換エクスポートモーダル表示中のみ、変換結果とサイト別警告を状態キャッシュへ同期する (RF-CLH-07)。
syncExportModalCache :: ClientState -> ClientState
syncExportModalCache state = modifyWorkspace syncWs state
  where
    gfmBreaks :: Bool
    gfmBreaks = state.device.displaySettings.device.markdownGfmBreaks

    opts :: ExportConversionOptions
    opts = state.device.exportOptions

    syncWs :: WorkspaceState -> WorkspaceState
    syncWs ws = case (ws.ui.activeModal == Just ModalExport, ws.editor.activeEditor) of
        (True, Just ed) ->
            let doc :: Document
                doc = ed.selectedDoc

                docTitle :: Text
                docTitle = ed.draft.titleInput

                docFmt :: DocumentFormat
                docFmt = ed.draft.format

                bodySeq :: Int
                bodySeq = ws.account.viewCache.vcDraftBodySeq

                isFresh :: Bool
                isFresh = case ws.account.viewCache.vcExportModal of
                    Just cached ->
                        cached.emcDocId == doc.id
                            && cached.emcDraftBodySeq == bodySeq
                            && cached.emcGfmBreaks == gfmBreaks
                            && cached.emcTitle == docTitle
                            && cached.emcFormat == docFmt
                            && cached.emcOptions == opts
                    Nothing -> False
            in  if isFresh
                    then ws
                    else
                        let spec :: ExportSpec
                            spec = buildConvertedExportSpecWithGfmBreaks gfmBreaks docTitle ed.draft.body docFmt opts

                            warnings :: [ExportSiteWarningKind]
                            warnings = collectExportSiteWarnings opts.target spec.content

                            nextCache :: ExportModalCache
                            nextCache = ExportModalCache
                                { emcDocId        = doc.id
                                , emcDraftBodySeq = bodySeq
                                , emcGfmBreaks    = gfmBreaks
                                , emcTitle        = docTitle
                                , emcFormat       = docFmt
                                , emcOptions      = opts
                                , emcSpec         = spec
                                , emcSiteWarnings = warnings
                                }
                        in  ws { account = ws.account { viewCache = ws.account.viewCache { vcExportModal = Just nextCache } } }
        _ ->
            if isNothing ws.account.viewCache.vcExportModal
                then ws
                else ws { account = ws.account { viewCache = ws.account.viewCache { vcExportModal = Nothing } } }

-- | 形式変換エクスポートモーダル描画用の変換結果と警告一覧をキャッシュ優先で解決する。
-- キャッシュ未構築の純粋 View テスト等では安全にオンデマンド算出へフォールバックする。
resolveExportModalResult ::
       ClientState
    -> Text
    -> DocumentBody
    -> DocumentFormat
    -> Bool
    -> ExportConversionOptions
    -> (ExportSpec, [ExportSiteWarningKind])
resolveExportModalResult state docTitle docBody docFmt gfmBreaks opts =
    case workspaceMaybe state of
        Just ws
            | Just docId <- fmap (\ ed -> ed.selectedDoc.id) ws.editor.activeEditor
            , Just cached <- ws.account.viewCache.vcExportModal
            , cached.emcDocId == docId
                && cached.emcDraftBodySeq == ws.account.viewCache.vcDraftBodySeq
                && cached.emcGfmBreaks == gfmBreaks
                && cached.emcTitle == docTitle
                && cached.emcFormat == docFmt
                && cached.emcOptions == opts ->
                (cached.emcSpec, cached.emcSiteWarnings)
        _ ->
            let spec :: ExportSpec
                spec = buildConvertedExportSpecWithGfmBreaks gfmBreaks docTitle docBody docFmt opts
            in  (spec, collectExportSiteWarnings opts.target spec.content)

backupPlanSourceKey :: BackupZipModalState -> Maybe BackupPlanSourceKey
backupPlanSourceKey bz = case (bz.parsedBundle, bz.parsedZipArchive) of
    (Just bundle, _) ->
        let entryKeys :: [(DocumentTitle, Maybe FolderPath, DocumentFormat)]
            entryKeys = map (\ e -> (e.title, e.folder, e.format)) bundle.validEntries
        in  Just (BackupSourceBundle bundle.exportedAt bundle.totalCount (length bundle.validEntries) (length bundle.entryIssues) bundle.trashedCount bundle.totalRevisionCount entryKeys)
    (_, Just archive) ->
        Just (BackupSourceZip archive.zipHandle archive.zipTotalCount (length archive.zipValidCandidates) (length archive.zipEntryIssues))
    (Nothing, Nothing) ->
        Nothing

computeBackupPlanStats :: WorkspaceState -> Maybe (Int, Int, Int, Int, [BackupEntryIssue])
computeBackupPlanStats ws =
    let bz :: BackupZipModalState
        bz = ws.transfer.backupZip

        existing :: [DocumentSummary]
        existing = fromMaybe ws.list.documentSummaries bz.existingSummaries
    in  case (bz.parsedBundle, bz.parsedZipArchive) of
            (Just bundle, _) ->
                let plan :: BackupRestorePlan
                    plan = planBackupRestore bz.conflictPolicy existing bundle
                in  Just
                        ( bundle.totalCount
                        , length bundle.validEntries
                        , length plan.entriesToImport
                        , plan.skippedCount
                        , bundle.entryIssues
                        )
            (_, Just archive) ->
                let zipPlan :: ZipImportPlan
                    zipPlan = planZipImport bz.conflictPolicy existing archive
                in  Just
                        ( archive.zipTotalCount
                        , length archive.zipValidCandidates
                        , length zipPlan.zipEntriesToImport
                        , zipPlan.zipSkippedCount
                        , archive.zipEntryIssues
                        )
            (Nothing, Nothing) -> Nothing

-- | バックアップ／ZIP モーダル表示中のみ、復元プレビュー計画を状態キャッシュへ同期する (RF-CLH-07)。
-- 復元ループ実行中 (@isRestoring == True@) は復元開始前の計画スナップショットを凍結保持し、
-- 1 件ごとの進捗更新に伴う再計算を抑止する。
syncBackupPlanCache :: ClientState -> ClientState
syncBackupPlanCache = modifyWorkspace syncWs
  where
    syncWs :: WorkspaceState -> WorkspaceState
    syncWs ws
        | ws.ui.activeModal /= Just ModalBackupZip =
            if isNothing ws.account.viewCache.vcBackupPlan
                then ws
                else ws { account = ws.account { viewCache = ws.account.viewCache { vcBackupPlan = Nothing } } }
        | otherwise = case backupPlanSourceKey ws.transfer.backupZip of
            Nothing ->
                if isNothing ws.account.viewCache.vcBackupPlan
                    then ws
                    else ws { account = ws.account { viewCache = ws.account.viewCache { vcBackupPlan = Nothing } } }
            Just srcKey ->
                let bz :: BackupZipModalState
                    bz = ws.transfer.backupZip

                    fromModal :: Bool
                    fromModal = isJust bz.existingSummaries

                    existing :: [DocumentSummary]
                    existing = fromMaybe ws.list.documentSummaries bz.existingSummaries
                in  case ws.account.viewCache.vcBackupPlan of
                        Just cached
                            | bz.isRestoring
                                && cached.bpcPolicy == bz.conflictPolicy
                                && cached.bpcSourceKey == srcKey
                                && cached.bpcFileName == bz.selectedFileName ->
                                if cached.bpcFrozenForRestore
                                    then ws
                                    else ws { account = ws.account { viewCache = ws.account.viewCache { vcBackupPlan = Just cached { bpcFrozenForRestore = True } } } }
                        _ ->
                            let existingSig :: [(DocumentId, DocumentTitle, Maybe FolderPath, DocumentFormat, Bool)]
                                existingSig = map (\ s -> (s.id, s.title, s.folder, s.format, isSummaryTrashed s)) existing

                                isFresh :: Bool
                                isFresh = case ws.account.viewCache.vcBackupPlan of
                                    Just cached ->
                                        not cached.bpcFrozenForRestore
                                            && cached.bpcPolicy == bz.conflictPolicy
                                            && cached.bpcSourceKey == srcKey
                                            && cached.bpcFileName == bz.selectedFileName
                                            && cached.bpcExistingFromModal == fromModal
                                            && cached.bpcExistingSig == existingSig
                                    Nothing -> False
                            in  if isFresh
                                    then ws
                                    else case computeBackupPlanStats ws of
                                        Nothing -> ws { account = ws.account { viewCache = ws.account.viewCache { vcBackupPlan = Nothing } } }
                                        Just stats ->
                                            let nextCache :: BackupPlanCache
                                                nextCache = BackupPlanCache
                                                    { bpcPolicy            = bz.conflictPolicy
                                                    , bpcSourceKey         = srcKey
                                                    , bpcFileName          = bz.selectedFileName
                                                    , bpcExistingFromModal = fromModal
                                                    , bpcExistingSig       = existingSig
                                                    , bpcFrozenForRestore  = bz.isRestoring
                                                    , bpcStats             = stats
                                                    }
                                            in  ws { account = ws.account { viewCache = ws.account.viewCache { vcBackupPlan = Just nextCache } } }

-- | バックアップ／ZIP モーダルの復元プレビュー集計をキャッシュ優先で解決する。
resolveBackupPlanStats :: ClientState -> Maybe (Int, Int, Int, Int, [BackupEntryIssue])
resolveBackupPlanStats = withWorkspaceOr Nothing $ \ ws ->
    let bz :: BackupZipModalState
        bz = ws.transfer.backupZip
    in  case (backupPlanSourceKey bz, ws.account.viewCache.vcBackupPlan) of
            (Just srcKey, Just cached)
                | cached.bpcPolicy == bz.conflictPolicy
                    && cached.bpcSourceKey == srcKey
                    && cached.bpcFileName == bz.selectedFileName
                    && (bz.isRestoring && cached.bpcFrozenForRestore
                        || (not bz.isRestoring
                            && not cached.bpcFrozenForRestore
                            && cached.bpcExistingFromModal == isJust bz.existingSummaries)) ->
                    Just cached.bpcStats
            _ -> computeBackupPlanStats ws

-- | 3-way マージモーダルの「結果プレビュー」タブ表示中のみ、Myers 差分を状態キャッシュへ同期する (RF-CLH-07)。
syncMergePreviewCache :: UiMessages -> ClientState -> ClientState
syncMergePreviewCache msgs = modifyWorkspace syncWs
  where
    syncWs :: WorkspaceState -> WorkspaceState
    syncWs ws = case ws.ui.activeModal of
        Just (ModalConflictMerge (MergeReady mSess)) | mSess.mergeViewTab == MergeTabPreview ->
            let vsBase :: Bool
                vsBase = mSess.previewBaseline == MergePreviewVsBase

                isFresh :: Bool
                isFresh = case ws.account.viewCache.vcMergePreview of
                    Just cached ->
                        cached.mpcDocId == mSess.docId
                            && cached.mpcBaseRevision == mSess.baseRevision
                            && cached.mpcServerRevision == mSess.serverDocument.revision
                            && cached.mpcVsBase == vsBase
                            && cached.mpcChoices == mSess.choices
                            && cached.mpcOursLabel == msgs.mergeLabelOurs
                            && cached.mpcTheirsLabel == msgs.mergeLabelTheirs
                    Nothing -> False
            in  if isFresh
                    then ws
                    else
                        let (parsed, addedCnt, removedCnt, unresolvedCnt) =
                                buildMergePreviewDiff msgs.mergeLabelOurs msgs.mergeLabelTheirs mSess

                            nextCache :: MergePreviewCache
                            nextCache = MergePreviewCache
                                { mpcDocId          = mSess.docId
                                , mpcBaseRevision   = mSess.baseRevision
                                , mpcServerRevision = mSess.serverDocument.revision
                                , mpcVsBase         = vsBase
                                , mpcChoices        = mSess.choices
                                , mpcOursLabel      = msgs.mergeLabelOurs
                                , mpcTheirsLabel    = msgs.mergeLabelTheirs
                                , mpcParsedDiff     = parsed
                                , mpcAddedCount     = addedCnt
                                , mpcRemovedCount   = removedCnt
                                , mpcUnresolved     = unresolvedCnt
                                }
                        in  ws { account = ws.account { viewCache = ws.account.viewCache { vcMergePreview = Just nextCache } } }
        _ ->
            if isNothing ws.account.viewCache.vcMergePreview
                then ws
                else ws { account = ws.account { viewCache = ws.account.viewCache { vcMergePreview = Nothing } } }

-- | 3-way マージ結果プレビューの Myers 差分をキャッシュ優先で解決する。
resolveMergePreviewDiff :: UiMessages -> ClientState -> MergeSession -> (ParsedDiff, Int, Int, Int)
resolveMergePreviewDiff msgs state mSess =
    let vsBase :: Bool
        vsBase = mSess.previewBaseline == MergePreviewVsBase
    in  case workspaceMaybe state >>= (\ ws -> ws.account.viewCache.vcMergePreview) of
            Just cached
                | cached.mpcDocId == mSess.docId
                    && cached.mpcBaseRevision == mSess.baseRevision
                    && cached.mpcServerRevision == mSess.serverDocument.revision
                    && cached.mpcVsBase == vsBase
                    && cached.mpcChoices == mSess.choices
                    && cached.mpcOursLabel == msgs.mergeLabelOurs
                    && cached.mpcTheirsLabel == msgs.mergeLabelTheirs ->
                    (cached.mpcParsedDiff, cached.mpcAddedCount, cached.mpcRemovedCount, cached.mpcUnresolved)
            _ ->
                buildMergePreviewDiff msgs.mergeLabelOurs msgs.mergeLabelTheirs mSess

parsePublicShareDocument ::
       PublicSharedDocument
    -> ([LocatedMarkdownBlock], [OutlineHeading], Map (Maybe Text, Text) [(CodeTokenKind, Text)])
parsePublicShareDocument doc =
    let bodyRaw :: Text
        bodyRaw = toText doc.body
    in  case doc.format of
            FormatMarkdown ->
                let blocks :: [LocatedMarkdownBlock]
                    blocks = parseMarkdownLocated bodyRaw
                in  (blocks, extractOutlineHeadings blocks, pretokenizeCodeBlocks blocks)
            FormatPlainText ->
                (parsePlainTextLocated bodyRaw, [], Map.empty)

-- | 公開共有閲覧ルート (@/shared/\<token\>@) の Markdown AST・見出し・コードハイライトをキャッシュ同期する (RF-CLH-07)。
syncPublicShareCache :: ClientState -> ClientState
syncPublicShareCache state = case state.session of
    SessionPublicShare pv prior mTab -> case publicShareDocumentMaybe pv of
        Just doc ->
            let isFresh :: Bool
                isFresh = case pv.renderCache of
                    Just cached ->
                        cached.psrcToken == pv.token
                            && cached.psrcFetchSeq == pv.fetchSeq
                            && cached.psrcUpdatedAt == doc.updatedAt
                            && cached.psrcFormat == doc.format
                    Nothing -> False
            in  if isFresh
                    then state
                    else
                        let (blocks, headings, codeTokens) = parsePublicShareDocument doc
                            nextCache :: PublicShareRenderCache
                            nextCache = PublicShareRenderCache
                                { psrcToken      = pv.token
                                , psrcFetchSeq   = pv.fetchSeq
                                , psrcUpdatedAt  = doc.updatedAt
                                , psrcFormat     = doc.format
                                , psrcBlocks     = blocks
                                , psrcHeadings   = headings
                                , psrcCodeTokens = codeTokens
                                }
                        in  state { session = SessionPublicShare pv { renderCache = Just nextCache } prior mTab }
        Nothing ->
            if isNothing pv.renderCache
                then state
                else state { session = SessionPublicShare pv { renderCache = Nothing } prior mTab }
    _ -> state

-- | 公開共有文書のパース済み AST・見出し一覧・コードハイライトトークンをキャッシュ優先で解決する。
resolvePublicShareRender ::
       ClientState
    -> PublicShareViewState
    -> PublicSharedDocument
    -> ([LocatedMarkdownBlock], [OutlineHeading], Map (Maybe Text, Text) [(CodeTokenKind, Text)])
resolvePublicShareRender _ pv doc = case pv.renderCache of
    Just cached
        | cached.psrcToken == pv.token
            && cached.psrcFetchSeq == pv.fetchSeq
            && cached.psrcUpdatedAt == doc.updatedAt
            && cached.psrcFormat == doc.format ->
            (cached.psrcBlocks, cached.psrcHeadings, cached.psrcCodeTokens)
    _ -> parsePublicShareDocument doc

-- | 表示中の差分ビュー（履歴詳細・2 版比較・ドラフト比較・保存前差分・3-way マージプレビュー）の
-- パース結果および文字単位インライン差分ハンクをスロット別キャッシュへ同期する (RF-CLH-07)。
-- 非表示になったスロットは即座に削除してメモリ残留を防ぐ。
syncDiffRenderCache :: UiMessages -> ClientState -> ClientState
syncDiffRenderCache msgs state = modifyWorkspace syncWs state
  where
    effMode :: DiffDisplayMode
    effMode = effectiveDiffDisplayMode state

    syncWs :: WorkspaceState -> WorkspaceState
    syncWs ws =
        let prevMap :: Map DiffRenderSlot DiffRenderCache
            prevMap = ws.account.viewCache.vcDiffRender

            rh :: RevisionHistoryState
            rh = ws.tools.revisionHistory

            reuseOrCompute ::
                   DiffRenderSlot
                -> DiffRenderKey
                -> DiffRenderedContent
                -> (Map DiffRenderSlot DiffRenderCache, Bool)
                -> (Map DiffRenderSlot DiffRenderCache, Bool)
            reuseOrCompute slot key computed (!acc, !changed) = case Map.lookup slot prevMap of
                Just existing | existing.drcKey == key ->
                    (Map.insert slot existing acc, changed)
                _ ->
                    (Map.insert slot (DiffRenderCache key computed) acc, True)

            s1 :: (Map DiffRenderSlot DiffRenderCache, Bool)
            s1 = case (rh.isOpen && rh.activeTab == RevTabDiff, rh.revisionDetail) of
                (True, Just detail) ->
                    let key :: DiffRenderKey
                        key = mkRevDetailDiffKey state detail
                    in  reuseOrCompute DiffSlotRevDetail key (computeUnifiedDiffRendered effMode rh.diffLineLimit detail.diff) (Map.empty, False)
                _ -> (Map.empty, False)

            s2 :: (Map DiffRenderSlot DiffRenderCache, Bool)
            s2 = case (rh.isOpen && rh.activeTab == RevTabCompare, rh.compareResult) of
                (True, Just cmp) ->
                    let key :: DiffRenderKey
                        key = mkRevCompareDiffKey state cmp
                    in  reuseOrCompute DiffSlotRevCompare key (computeUnifiedDiffRendered effMode rh.diffLineLimit cmp.bodyDiff) s1
                _ -> s1

            s3 :: (Map DiffRenderSlot DiffRenderCache, Bool)
            s3
                | rh.isOpen && rh.activeTab == RevTabDraftDiff && isJust rh.revisionDetail =
                    let key :: DiffRenderKey
                        key = mkRevDraftDiffKey state
                    in  reuseOrCompute DiffSlotRevDraft key (computeParsedDiffRendered effMode rh.diffLineLimit rh.draftDiffParsed) s2
                | otherwise = s2

            s4 :: (Map DiffRenderSlot DiffRenderCache, Bool)
            s4
                | ws.ui.activeModal == Just ModalDiffBeforeSave && isJust ws.editor.activeEditor =
                    let key :: DiffRenderKey
                        key = mkSaveDiffKey state
                    in  reuseOrCompute DiffSlotSaveDiff key (computeParsedDiffRendered effMode ws.transfer.diffBeforeSave.saveDiffLineLimit ws.transfer.diffBeforeSave.saveDiffParsed) s3
                | otherwise = s3

            (m5, anyChanged) = case ws.ui.activeModal of
                Just (ModalConflictMerge (MergeReady mSess)) | mSess.mergeViewTab == MergeTabPreview ->
                    let key :: DiffRenderKey
                        key = mkMergePreviewDiffKey msgs state mSess

                        (parsed, _, _, _) = resolveMergePreviewDiff msgs state mSess
                    in  reuseOrCompute DiffSlotMergePreview key (computeParsedDiffRendered effMode mSess.previewDiffLineLimit parsed) s4
                _ -> s4
        in  if not anyChanged && Map.size m5 == Map.size prevMap
                then ws
                else ws { account = ws.account { viewCache = ws.account.viewCache { vcDiffRender = m5 } } }

-- | 指定スロット・キーの差分描画データをキャッシュから O(1) で取得し、未キャッシュ時はフォールバックを評価する。
resolveDiffRenderedContent ::
       DiffRenderSlot
    -> DiffRenderKey
    -> ClientState
    -> DiffRenderedContent
    -> DiffRenderedContent
resolveDiffRenderedContent slot key state fallback =
    case workspaceMaybe state >>= (\ ws -> Map.lookup slot ws.account.viewCache.vcDiffRender) of
        Just cached | cached.drcKey == key -> cached.drcContent
        _                                  -> fallback

formatSummaryRowTimestamp :: Int -> Text -> DocumentSummary -> Text
formatSummaryRowTimestamp tzOffset delPrefix summary = case summary.deletedAt of
    Just delAt -> delPrefix <> formatLocalTimestamp tzOffset delAt
    Nothing    -> formatLocalTimestamp tzOffset summary.updatedAt

-- | 文書一覧サマリ行のローカルタイムスタンプ整形結果を差分再利用付きでキャッシュ同期する (RF-CLH-07)。
-- タイムゾーンと削除日時接頭辞が変化していない場合、@(updatedAt, deletedAt)@ が一致する行は
-- 'formatLocalTimestamp' を再実行せず既存文字列をそのまま引き継ぐ。
syncDocTimestampsCache :: UiMessages -> ClientState -> ClientState
syncDocTimestampsCache msgs state = modifyWorkspace syncWs state
  where
    tzOffset :: Int
    tzOffset = state.device.tzOffsetMinutes

    delPrefix :: Text
    delPrefix = msgs.organizeUi.docDeletedAtPrefix

    syncWs :: WorkspaceState -> WorkspaceState
    syncWs ws =
        let prev :: DocTimestampsCache
            prev = ws.account.viewCache.vcDocTimestamps

            canReusePrev :: Bool
            canReusePrev = prev.dtcTzOffset == tzOffset && prev.dtcDeletedPrefix == delPrefix

            stepEntry ::
                   (Map DocumentId (UTCTime, Maybe UTCTime, Text), Bool)
                -> DocumentSummary
                -> (Map DocumentId (UTCTime, Maybe UTCTime, Text), Bool)
            stepEntry (!acc, !changed) sm =
                case if canReusePrev then Map.lookup sm.id prev.dtcEntries else Nothing of
                    Just entry@(prevUpd, prevDel, _)
                        | prevUpd == sm.updatedAt && prevDel == sm.deletedAt ->
                            (Map.insert sm.id entry acc, changed)
                    _ ->
                        let formatted :: Text
                            formatted = formatSummaryRowTimestamp tzOffset delPrefix sm
                        in  (Map.insert sm.id (sm.updatedAt, sm.deletedAt, formatted) acc, True)

            (nextEntries, anyRecomputed) = foldl' stepEntry (Map.empty, False) ws.list.documentSummaries
        in  if canReusePrev && not anyRecomputed && Map.size nextEntries == Map.size prev.dtcEntries
                then ws
                else ws
                    { account = ws.account
                        { viewCache = ws.account.viewCache
                        { vcDocTimestamps = DocTimestampsCache
                            { dtcTzOffset      = tzOffset
                            , dtcDeletedPrefix = delPrefix
                            , dtcEntries       = nextEntries
                            }
                        }
                        }
                    }

-- | 文書一覧行の表示用ローカル日時文字列をキャッシュ優先で解決する。
resolveDocRowTimestamp :: UiMessages -> ClientState -> DocumentSummary -> Text
resolveDocRowTimestamp msgs state summary =
    let delPrefix :: Text
        delPrefix = msgs.organizeUi.docDeletedAtPrefix

        tzOffset :: Int
        tzOffset = state.device.tzOffsetMinutes
    in  case workspaceMaybe state of
            Just ws
                | let cache = ws.account.viewCache.vcDocTimestamps
                , cache.dtcTzOffset == tzOffset && cache.dtcDeletedPrefix == delPrefix
                , Just (updAt, delAt, cachedTxt) <- Map.lookup summary.id cache.dtcEntries
                , updAt == summary.updatedAt && delAt == summary.deletedAt ->
                    cachedTxt
            _ -> formatSummaryRowTimestamp tzOffset delPrefix summary
