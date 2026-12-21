{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | ドラフト・文書・フィルタ・検索・オフラインキャッシュ・Wiki リンク・3-way マージに関する
-- 純粋ヘルパ群 (M79 RF-CLH-06)。
module TamaTsuzura.Client.State.DocHelpers
    ( -- * ドラフト変換・照合・救出・検証・ダーティ管理
      draftFromDocument
    , editorDraftFromStored
    , toStoredDraft
    , reconcileDocumentWithDraft
    , buildRecoveryRequestFromStoredDraft
    , validateEditorDraft
    , mergeDraftAfterSave
    , isDraftDirty
    , isCurrentDocumentDirty
    , mkCleanActiveEditor
    , syncDirtyFlagsKeepPending
    , syncAllDirtyFlags
    , syncBodyDirtyFlag
    , syncMetaDirtyFlag
    , clearDirtyFlags
    , setDraftTitle
    , setDraftBody
    , setDraftFormat
    , setDraftFolder
    , setDraftTags
      -- * 保存前差分・リビジョン・フォーク
    , diffBeforeSaveHasChanges
    , buildDiffBeforeSaveState
    , validateRevisionMetaInputs
    , computeRevisionDraftDiff
    , buildForkDocumentRequest
      -- * 認証フォーム・フォルダ／タグ入力検証と候補提案
    , parseDisplayNameInput
    , validateLoginForm
    , validateRegisterForm
    , parseFolderInput
    , parseTagsInput
    , formatTagsInput
    , buildFolderSuggestionItems
    , applyFolderSuggestion
    , buildTagSuggestionItems
    , applyTagSuggestion
      -- * 未同期保存・オフライン LRU キャッシュ・フィルタ／検索・表示モード
    , applyPendingSaveToDocument
    , documentFromPendingSave
    , insertCachedDocWithLru
    , resizeCachedDocLruForDevice
    , releaseWorkspaceBackgroundMemory
    , touchCachedDoc
    , filterOfflineSummariesForState
    , computeOfflineSearchMatchesForState
    , findOwnedPendingSave
    , overlayPendingSaveOnDocument
    , pendingSaveToDocument
    , applyPendingSavesToBulkDocs
    , buildListQueryFromFilter
    , hasActiveFilters
    , buildCreateRequestFromFilter
    , setFilterStatus
    , setFilterIncludeSubfolders
    , setSearchQueryText
    , setSearchReplaceText
    , toggleSearchCase
    , toggleSearchWholeWord
    , toggleSearchRegexMode
    , setSearchStatus
    , resolveDocumentViewMode
    , mergeLoadedDocViewModes
      -- * Wiki リンク・バックリンク・ドラフトセンター・3-way マージ・軽量比較
    , buildDocLinkCandidatesForState
    , resolveWikiLinkTitleInState
    , computeOfflineBacklinksForState
    , collectDraftCenterStoredDrafts
    , countDraftCenterItems
    , buildMergedPreviewText
    , buildMergePreviewDiff
    , buildMergeSaveAsNewRequest
    , sameSelectedDocumentLightweight
    ) where

import           Control.Monad                   (when)
import           Data.Either                     (fromRight)
import           Data.List                       (sortOn)
import           Data.Map.Strict                 (Map)
import qualified Data.Map.Strict                 as Map
import           Data.Maybe                      (fromMaybe, isJust)
import           Data.Ord                        (Down(..))
import           Data.Set                        (Set)
import qualified Data.Set                        as Set
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           Data.Time.Clock                 (UTCTime)
import           TamaTsuzura.Client.DraftStorage
    ( StoredDraft(..)
    )
import           TamaTsuzura.Client.EditorBridge
    ( DocLinkCandidate(..)
    , EditorSearchStatus(..)
    , computeTextStats
    , defaultReadingSpeedCpm
    , emptyWritingStats
    )
import           TamaTsuzura.Client.FolderTree
    ( FolderSelection(..)
    )
import           TamaTsuzura.Client.I18n
    ( UiMessages(..)
    , formatValidationError
    )
import           TamaTsuzura.Client.OfflineSync
    ( CachedDocument(..)
    , CachedDocumentSummary(..)
    , DeviceLayoutPrefs(..)
    , DisplaySettings(..)
    , OfflineDocumentFilter
    , PendingSyncSave(..)
    , computeOfflineBacklinks
    , computeOfflineSearchMatches
    , filterCachedDocumentsByFilter
    , filterCachedSummariesByFilter
    , sortDocumentSummaries
    , toCachedDocumentSummary
    )
import           TamaTsuzura.Client.State
    ( ActiveEditor(..)
    , ActiveSaveOp(..)
    , AuthFormState(..)
    , BackupZipModalState(..)
    , ClientState(..)
    , DiffBeforeSaveContext(..)
    , DiffBeforeSaveState(..)
    , DocTimestampsCache(..)
    , DraftReconcileResult(..)
    , EditorDraft(..)
    , EditorViewMode(..)
    , FilterState(..)
    , FolderSuggestionItem(..)
    , LruCache(..)
    , MergePreviewBaseline(..)
    , MergeSession(..)
    , OutlineState(..)
    , PreviewCacheState(..)
    , QuickPaletteState(..)
    , SearchPanelState(..)
    , SecretText(..)
    , SessionState(..)
    , TagSuggestionItem(..)
    , ViewCacheState(..)
    , WsAccountState(..)
    , WsCacheState(..)
    , WsDraftState(..)
    , WsEditorState(..)
    , WsListState(..)
    , WsSyncState(..)
    , WsToolsState(..)
    , WsTransferState(..)
    , WorkspaceState(..)
    , WritingStatsState(..)
    , authModeUserId
    , defaultDiffLineLimit
    , effectiveCachedDocCap
    , filterStateToFolderFilter
    , filterStateToOfflineFilter
    , filterStateToTagFilter
    , lruElems
    , lruEvictUnprotected
    , lruInsertWithTieBreaker
    , lruResize
    , lruSize
    , lruTouch
    , mapActiveEditor
    , mkActiveEditor
    , modifyWorkspace
    , resolveMergeMetadata
    , selectedFolderPath
    , withWorkspaceOr
    )
import           TamaTsuzura.Common.Api
    ( CreateDocumentRequest(..)
    , DocumentListQuery(..)
    , DocumentSortOrder(..)
    , DocumentStatusFilter(..)
    , TagFilter(..)
    , UpdateDocumentRequest(..)
    , defaultCreateDocumentRequest
    , defaultDocumentListQuery
    , defaultDocumentSortOrder
    , mkSearchQuery
    )
import           TamaTsuzura.Common.Auth
    ( DisplayName
    , LoginRequest(..)
    , RegisterRequest(..)
    , UserId
    , mkDisplayName
    , mkPassword
    , mkUsername
    , validateNewPassword
    , validateRegisterRequest
    , validatedNewPassword
    )
import           TamaTsuzura.Common.Diff
    ( ParsedDiff(..)
    , countParsedDiffLines
    , defaultContextLines
    , generateDiffWithContext
    )
import           TamaTsuzura.Common.DocLink
    ( BacklinksResponse
    , mkBacklinksResponse
    , normalizeDocLinkTitle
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
    , emptyDocumentTitle
    , emptyTagSet
    , isSummaryTrashed
    , isTrashed
    , mkDocumentTitle
    , mkFolderPath
    , mkTagSetFromTexts
    , tagSetToList
    , validateDocumentBody
    )
import           TamaTsuzura.Common.Merge
    ( ConflictBlock(..)
    , MergeOutcome(..)
    , MergeRegion(..)
    , resolveConflictBlock
    , resolveMergeOutcome
    )
import           TamaTsuzura.Common.Quantity     (ConflictIndex)
import           TamaTsuzura.Common.Revision
    ( RevisionDetail(..)
    , RevisionNote
    , SnapshotLabel
    , mkOptionalRevisionNote
    , mkOptionalSnapshotLabel
    , mkRevisionNote
    )
import           TamaTsuzura.Common.Search       (SearchMatchInfo)
import           TamaTsuzura.Common.Text         (ToText(..))
import           TamaTsuzura.Common.Validation
    ( ValidationError
    , maxDocumentTitleLength
    , maxRevisionNoteLength
    , minDiffContextLines
    )

-- | サーバから取得した 'Document' から編集ドラフトを初期化する。
draftFromDocument :: Document -> EditorDraft
draftFromDocument doc = EditorDraft
    { titleInput  = toText doc.title
    , body        = doc.body
    , format      = doc.format
    , folderInput = maybe "" toText doc.folder
    , tagsInput   = formatTagsInput doc.tags
    }

-- | IndexedDB に退避された 'StoredDraft' をエディタ上の 'EditorDraft' へ復元変換する。
editorDraftFromStored :: StoredDraft -> EditorDraft
editorDraftFromStored sd = EditorDraft
    { titleInput  = sd.titleInput
    , body        = sd.body
    , format      = sd.format
    , folderInput = sd.folderInput
    , tagsInput   = sd.tagsInput
    }

-- | 現在の認証済みユーザー ID・保存済み 'Document'・編集中 'EditorDraft' から
-- IndexedDB 退避用 'StoredDraft' を構築する。
-- 所有者 ID を常に記録することで、同一ブラウザで別ユーザーへ切り替えた際のドラフト誤露出を防ぐ。
toStoredDraft :: UserId -> Document -> EditorDraft -> UTCTime -> StoredDraft
toStoredDraft ownerUid doc currentDraft now = StoredDraft
    { docId         = doc.id
    , ownerId       = Just ownerUid
    , titleInput    = currentDraft.titleInput
    , body          = currentDraft.body
    , format        = currentDraft.format
    , folderInput   = currentDraft.folderInput
    , tagsInput     = currentDraft.tagsInput
    , baseUpdatedAt = doc.updatedAt
    , savedAt       = now
    }

-- | サーバ文書とローカルドラフトを照合し、自動復元・自動掃除・警告提示のいずれを取るか判定する。
reconcileDocumentWithDraft :: Document -> Maybe StoredDraft -> DraftReconcileResult
reconcileDocumentWithDraft _ Nothing = NoLocalDraft
reconcileDocumentWithDraft doc (Just sd)
    | isTrashed doc = PromptStaleLocalDraft sd
    | not (isDraftDirty doc (editorDraftFromStored sd)) = RedundantLocalDraft
    | sd.baseUpdatedAt == doc.updatedAt = RestoreLocalDraft sd
    | otherwise = PromptStaleLocalDraft sd

-- | サーバ上で削除済み (404) となった孤立ドラフトから新規作成リクエストを安全に構築する。
-- タイトル・フォルダ・タグに編集途中の不正値が含まれていた場合でも本文救出を優先して既定値へフォールバックする。
buildRecoveryRequestFromStoredDraft :: StoredDraft -> Either ValidationError CreateDocumentRequest
buildRecoveryRequestFromStoredDraft sd = do
    validBody <- validateDocumentBody sd.body
    let validTitle :: DocumentTitle
        validTitle = fromRight emptyDocumentTitle (mkDocumentTitle sd.titleInput)

        validFolder :: Maybe FolderPath
        validFolder = fromRight Nothing (parseFolderInput sd.folderInput)

        validTags :: TagSet
        validTags = fromRight emptyTagSet (parseTagsInput sd.tagsInput)
    Right CreateDocumentRequest
        { title         = validTitle
        , body          = validBody
        , format        = sd.format
        , folder        = validFolder
        , tags          = validTags
        , isPinned      = False
        , revisionNote  = Nothing
        , snapshotLabel = Nothing
        }

-- | 保存前差分確認モーダルに本文またはメタデータの変更が含まれるか判定する。
diffBeforeSaveHasChanges :: DiffBeforeSaveState -> Bool
diffBeforeSaveHasChanges ds =
    not (null ds.saveDiffParsed.hunks)
        || isJust ds.saveDiffTitleChange
        || isJust ds.saveDiffFmtChange
        || isJust ds.saveDiffFolderChange
        || isJust ds.saveDiffTagsChange

-- | 直近保存済み 'Document' と現在の 'EditorDraft' から保存前差分モーダル状態を純粋に構築する。
buildDiffBeforeSaveState :: DiffBeforeSaveContext -> Document -> EditorDraft -> DiffBeforeSaveState
buildDiffBeforeSaveState ctxOpt doc currentDraft =
    let (parsed, addCnt, remCnt) = computeRevisionDraftDiff ctxOpt doc.body currentDraft

        mTitleChange :: Maybe (Text, Text)
        mTitleChange =
            if mkDocumentTitle currentDraft.titleInput /= Right doc.title
                then Just (toText doc.title, either (const currentDraft.titleInput) toText (mkDocumentTitle currentDraft.titleInput))
                else Nothing

        mFmtChange :: Maybe (DocumentFormat, DocumentFormat)
        mFmtChange =
            if currentDraft.format /= doc.format
                then Just (doc.format, currentDraft.format)
                else Nothing

        mFolderChange :: Maybe (Maybe FolderPath, Text)
        mFolderChange =
            if parseFolderInput currentDraft.folderInput /= Right doc.folder
                then Just (doc.folder, either (const currentDraft.folderInput) (maybe "" toText) (parseFolderInput currentDraft.folderInput))
                else Nothing

        mTagsChange :: Maybe (TagSet, Text)
        mTagsChange =
            if parseTagsInput currentDraft.tagsInput /= Right doc.tags
                then Just (doc.tags, either (const currentDraft.tagsInput) formatTagsInput (parseTagsInput currentDraft.tagsInput))
                else Nothing

        contentChanged :: Bool
        contentChanged = not (null parsed.hunks) || isJust mTitleChange || isJust mFmtChange

        mValErr :: Maybe ValidationError
        mValErr = either Just (const Nothing) (validateEditorDraft currentDraft)
    in  DiffBeforeSaveState
            { saveDiffContext        = ctxOpt
            , saveDiffLineLimit      = defaultDiffLineLimit
            , saveDiffParsed         = parsed
            , saveDiffAddedCount     = addCnt
            , saveDiffRemovedCount   = remCnt
            , saveDiffTitleChange    = mTitleChange
            , saveDiffFmtChange      = mFmtChange
            , saveDiffFolderChange   = mFolderChange
            , saveDiffTagsChange     = mTagsChange
            , saveDiffValidation     = mValErr
            , saveDiffNoteInput      = ""
            , saveDiffLabelInput     = ""
            , saveDiffContentChanged = contentChanged
            }

-- | フォーム入力から任意のリビジョンメモ・名前付きスナップショットラベルを検証する (M68 Phase 1)。
validateRevisionMetaInputs ::
       Text
    -> Text
    -> Either ValidationError (Maybe RevisionNote, Maybe SnapshotLabel)
validateRevisionMetaInputs rawNote rawLabel = do
    mNote  <- mkOptionalRevisionNote rawNote
    mLabel <- mkOptionalSnapshotLabel rawLabel
    Right (mNote, mLabel)

-- | 基準本文 (保存版または過去リビジョン) と現在の編集ドラフト本文の構造化差分および追加・削除行数を算出する (M68 Phase 1)。
computeRevisionDraftDiff ::
       DiffBeforeSaveContext
    -> DocumentBody
    -> EditorDraft
    -> (ParsedDiff, Int, Int)
computeRevisionDraftDiff ctxOpt baseBody currentDraft =
    let ctxInt :: Int
        ctxInt = case ctxOpt of
            SaveDiffContextLines n -> max minDiffContextLines n
            SaveDiffContextFull    -> maxBound

        parsed :: ParsedDiff
        parsed = generateDiffWithContext ctxInt (toText baseBody) (toText currentDraft.body)

        (addCnt, remCnt) = countParsedDiffLines parsed
    in  (parsed, addCnt, remCnt)

-- | 選択中の過去リビジョン詳細から別文書複製（フォーク）用の 'CreateDocumentRequest' を構築する (M68 Phase 1)。
-- タイトルは上限 ('maxDocumentTitleLength') 内で安全に切り詰めてリビジョン接尾辞を付与し、
-- 現行文書のフォルダ・タグおよび過去リビジョン時点の形式・本文を引き継ぐ。
buildForkDocumentRequest ::
       Text
       -- ^ 元タイトルが空の場合に用いる既定ラベル
    -> Text
       -- ^ 接尾辞の前半 (例: @" (r"@)
    -> Text
       -- ^ 接尾辞の後半 (例: @" から複製)"@)
    -> Text
       -- ^ 初版へ付与する既定メモの後半 (例: @" から複製"@)
    -> Document
       -- ^ 親文書 (フォルダ・タグの引き継ぎ元)
    -> RevisionDetail
       -- ^ フォーク対象の過去リビジョン詳細
    -> Either ValidationError CreateDocumentRequest
buildForkDocumentRequest untitledLabel suffixPrefix suffixSuffix noteSuffix doc detail = do
    validBody <- validateDocumentBody detail.body
    let revText :: Text
        revText = toText detail.revision

        suffix :: Text
        suffix = suffixPrefix <> revText <> suffixSuffix

        rawBase :: Text
        rawBase = Txt.strip (toText detail.title)

        baseTitle :: Text
        baseTitle = if Txt.null rawBase then untitledLabel else rawBase

        maxBaseLen :: Int
        maxBaseLen = max 0 (maxDocumentTitleLength - Txt.length suffix)

        candidateTitle :: Text
        candidateTitle = Txt.take maxDocumentTitleLength (Txt.take maxBaseLen baseTitle <> suffix)

        validTitle :: DocumentTitle
        validTitle = fromRight emptyDocumentTitle (mkDocumentTitle candidateTitle)

        mForkNote :: Maybe RevisionNote
        mForkNote = either (const Nothing) Just (mkRevisionNote ("r" <> revText <> noteSuffix))
    Right CreateDocumentRequest
        { title         = validTitle
        , body          = validBody
        , format        = detail.format
        , folder        = doc.folder
        , tags          = doc.tags
        , isPinned      = False
        , revisionNote  = mForkNote
        , snapshotLabel = Nothing
        }

-- | 任意の表示名入力欄の生文字列を検証する。空白のみの入力は未設定 ('Nothing') とみなす。
parseDisplayNameInput :: Text -> Either ValidationError (Maybe DisplayName)
parseDisplayNameInput raw =
    let trimmed :: Text
        trimmed = Txt.strip raw
    in  if Txt.null trimmed
            then Right Nothing
            else Just <$> mkDisplayName trimmed

-- | ログインフォームの入力値を検証して 'LoginRequest' を構築する。
validateLoginForm :: UiMessages -> AuthFormState -> Either Text LoginRequest
validateLoginForm msgs form = do
    validUser <- mapValErr (mkUsername form.usernameInput)
    validPass <- mapValErr (mkPassword form.passwordInput.unWrap)
    Right LoginRequest
        { username = validUser
        , password = validPass
        }
  where
    mapValErr :: Either ValidationError a -> Either Text a
    mapValErr = either (Left . formatValidationError msgs) Right

-- | 新規ユーザー登録フォームの入力値を検証して 'RegisterRequest' を構築する。
-- パスワード確認欄の一致確認と 'validateRegisterRequest' の最小文字数検証を送信前に完了させる。
validateRegisterForm :: UiMessages -> AuthFormState -> Either Text RegisterRequest
validateRegisterForm msgs form = do
    validUser    <- mapValErr (mkUsername form.usernameInput)
    validDisplay <- mapValErr (parseDisplayNameInput form.displayNameInput)
    rawPass      <- mapValErr (mkPassword form.passwordInput.unWrap)
    validPass    <- mapValErr (validateNewPassword rawPass)
    when (form.passwordInput /= form.passwordConfirmInput) $
        Left (msgs.errValidationPrefix <> " (" <> msgs.valPasswordMismatch <> ")")
    let req :: RegisterRequest
        req = RegisterRequest
            { username    = validUser
            , displayName = validDisplay
            , password    = validatedNewPassword validPass
            }
    _ <- mapValErr (validateRegisterRequest req)
    Right req
  where
    mapValErr :: Either ValidationError a -> Either Text a
    mapValErr = either (Left . formatValidationError msgs) Right

-- | フォルダ入力欄の生文字列を検証する。空白のみの入力はルート ('Nothing') とみなす。
parseFolderInput :: Text -> Either ValidationError (Maybe FolderPath)
parseFolderInput raw =
    let trimmed :: Text
        trimmed = Txt.strip raw
    in  if Txt.null trimmed
            then Right Nothing
            else Just <$> mkFolderPath trimmed

-- | タグ入力欄の区切り文字 (半角カンマ・全角読点・全角カンマ) を判定する。
isTagInputDelimiter :: Char -> Bool
isTagInputDelimiter ch = ch == ',' || ch == '、' || ch == '，'

-- | カンマ区切り (全角読点・全角カンマ含む) のタグ入力文字列を検証して 'TagSet' へ変換する。
-- 空入力および区切り文字のみによる空要素は除去する。
parseTagsInput :: Text -> Either ValidationError TagSet
parseTagsInput raw =
    let parts :: [Text]
        parts = filter (not . Txt.null) (map Txt.strip (Txt.split isTagInputDelimiter raw))
    in  if null parts
            then Right emptyTagSet
            else mkTagSetFromTexts parts

-- | 'TagSet' を編集フォーム用のカンマ区切りテキストへ整形する。
formatTagsInput :: TagSet -> Text
formatTagsInput tags = Txt.intercalate ", " (map toText (tagSetToList tags))

-- | 整理パネルのフォルダ候補リストを生成する。
-- 入力が空、または正規化後に既存フォルダと完全一致している場合は全既存フォルダを表示して
-- 現在選択中をハイライトする（他フォルダへの切替や再タップ解除を容易にするため）。
-- 途中入力中（既存フォルダと不一致の非空文字列）の場合は大文字・小文字を区別しない部分一致で絞り込む。
buildFolderSuggestionItems :: Text -> [FolderPath] -> [FolderSuggestionItem]
buildFolderSuggestionItems rawInput folders =
    let trimmed :: Text
        trimmed = Txt.strip rawInput

        mCurrent :: Maybe FolderPath
        mCurrent = case parseFolderInput rawInput of
            Right (Just fp) -> Just fp
            _               -> Nothing

        isExactExisting :: Bool
        isExactExisting = case mCurrent of
            Just fp -> fp `elem` folders
            Nothing -> False

        queryFold :: Text
        queryFold = Txt.toCaseFold trimmed
    in  if Txt.null trimmed || isExactExisting
            then map (\ fp -> FolderSuggestionItem { folder = fp, isActive = mCurrent == Just fp }) folders
            else
                [ FolderSuggestionItem { folder = fp, isActive = False }
                | fp <- folders
                , queryFold `Txt.isInfixOf` Txt.toCaseFold (toText fp)
                ]

-- | フォルダ候補タップ後の入力文字列を計算する。
-- 現在すでに同じフォルダが設定されていれば解除（空欄＝ルート）し、それ以外は選択フォルダパスを設定する。
applyFolderSuggestion :: Text -> FolderPath -> Text
applyFolderSuggestion rawInput target =
    case parseFolderInput rawInput of
        Right (Just current) | current == target -> ""
        _                                        -> toText target

-- | カンマ区切りタグ入力文字列を「確定済み非空パート列」と「末尾のトリム済みトークン」へ分解する。
splitTagsInputParts :: Text -> ([Text], Text)
splitTagsInputParts rawInput =
    let rawParts :: [Text]
        rawParts = map Txt.strip (Txt.split isTagInputDelimiter rawInput)
    in  case reverse rawParts of
            []              -> ([], "")
            trailing : rest -> (reverse (filter (not . Txt.null) rest), trailing)

-- | 順序を保ったままテキスト列から重複を除去する。
dedupTextsPreserveOrder :: [Text] -> [Text]
dedupTextsPreserveOrder = go Set.empty
  where
    go :: Set Text -> [Text] -> [Text]
    go _    []       = []
    go seen (x : xs)
        | Set.member x seen = go seen xs
        | otherwise         = x : go (Set.insert x seen) xs

-- | 整理パネルのタグ候補リストを生成する。
-- 末尾トークンが空、または既存タグと完全一致している場合は全既存タグを表示し、
-- 設定済みタグをアクティブとして返す（複数タグの連続ワンタップ追加・解除を可能にするため）。
-- 末尾トークンが既存タグと不一致の非空文字列（入力途中）の場合は、未選択既存タグを部分一致で絞り込む。
buildTagSuggestionItems :: Text -> [Tag] -> [TagSuggestionItem]
buildTagSuggestionItems rawInput tags =
    let availableSet :: Set Text
        availableSet = Set.fromList (map toText tags)

        (precedingParts, trailingToken) = splitTagsInputParts rawInput

        isTrailingFiltering :: Bool
        isTrailingFiltering = not (Txt.null trailingToken) && not (Set.member trailingToken availableSet)

        selectedSet :: Set Text
        selectedSet =
            if isTrailingFiltering || Txt.null trailingToken
                then Set.fromList precedingParts
                else Set.fromList (trailingToken : precedingParts)

        queryFold :: Text
        queryFold = Txt.toCaseFold trailingToken
    in  if not isTrailingFiltering
            then map (\ tg -> TagSuggestionItem { tag = tg, isActive = Set.member (toText tg) selectedSet }) tags
            else
                [ TagSuggestionItem { tag = tg, isActive = False }
                | tg <- tags
                , not (Set.member (toText tg) selectedSet)
                , queryFold `Txt.isInfixOf` Txt.toCaseFold (toText tg)
                ]

-- | タグ候補タップ後の入力文字列を計算する。
-- 既に入力済みのタグなら除去（トグル解除）し、末尾トークンが未確定の絞り込み入力中なら
-- その末尾トークンを候補タグで置換、それ以外は末尾へ重複なく追加する。
applyTagSuggestion :: [Tag] -> Text -> Tag -> Text
applyTagSuggestion knownTags rawInput targetTag =
    let target :: Text
        target = toText targetTag

        availableSet :: Set Text
        availableSet = Set.fromList (map toText knownTags)

        (precedingParts, trailingToken) = splitTagsInputParts rawInput

        isTrailingFiltering :: Bool
        isTrailingFiltering = not (Txt.null trailingToken) && not (Set.member trailingToken availableSet)

        allEnteredParts :: [Text]
        allEnteredParts =
            if Txt.null trailingToken
                then precedingParts
                else precedingParts <> [trailingToken]

        nextParts :: [Text]
        nextParts
            | not isTrailingFiltering && target `elem` allEnteredParts =
                filter (/= target) allEnteredParts
            | isTrailingFiltering && target `elem` precedingParts =
                filter (/= target) allEnteredParts
            | isTrailingFiltering =
                dedupTextsPreserveOrder (precedingParts <> [target])
            | otherwise =
                dedupTextsPreserveOrder (allEnteredParts <> [target])
    in  Txt.intercalate ", " nextParts

-- | 現在の 'EditorDraft' を厳格検証し、@PUT /api/documents/{id}@ 用 'UpdateDocumentRequest' を生成する。
validateEditorDraft :: EditorDraft -> Either ValidationError UpdateDocumentRequest
validateEditorDraft currentDraft = do
    validTitle  <- mkDocumentTitle currentDraft.titleInput
    validBody   <- validateDocumentBody currentDraft.body
    validFolder <- parseFolderInput currentDraft.folderInput
    validTags   <- parseTagsInput currentDraft.tagsInput
    Right UpdateDocumentRequest
        { title         = validTitle
        , body          = validBody
        , format        = currentDraft.format
        , folder        = validFolder
        , tags          = validTags
        , isPinned      = Nothing
        , baseRevision  = Nothing
        , baseUpdatedAt = Nothing
        , revisionNote  = Nothing
        , snapshotLabel = Nothing
        }

-- | 保存送信時点のドラフト (@sentDraft@)、サーバ正規化済みドラフト (@savedDraft@)、
-- および応答到着時点の現在ドラフト (@currentDraft@) をフィールド単位で合成する。
-- 保存通信中にユーザーが追記したフィールドは保持し、未変更フィールドのみサーバ正規化値へ揃えることで
-- Model と CodeMirror 6 の乖離や追加入力の無言消失を防ぐ。
mergeDraftAfterSave :: EditorDraft -> EditorDraft -> EditorDraft -> EditorDraft
mergeDraftAfterSave sentDraft savedDraft currentDraft = EditorDraft
    { titleInput  =
        if currentDraft.titleInput == sentDraft.titleInput
            then savedDraft.titleInput
            else currentDraft.titleInput
    , body        =
        if currentDraft.body == sentDraft.body
            then savedDraft.body
            else currentDraft.body
    , format      =
        if currentDraft.format == sentDraft.format
            then savedDraft.format
            else currentDraft.format
    , folderInput =
        if currentDraft.folderInput == sentDraft.folderInput
            then savedDraft.folderInput
            else currentDraft.folderInput
    , tagsInput   =
        if currentDraft.tagsInput == sentDraft.tagsInput
            then savedDraft.tagsInput
            else currentDraft.tagsInput
    }

-- | 保存済み 'Document' の本文と現在の 'EditorDraft' 本文に差分があるか判定する。
isDraftBodyDirty :: Document -> EditorDraft -> Bool
isDraftBodyDirty doc currentDraft =
    not (isTrashed doc) && currentDraft.body /= doc.body

-- | 保存済み 'Document' のメタデータと現在の 'EditorDraft' メタデータに差分があるか判定する。
-- 本文比較を行わないため、数 MB の文書編集中にタイトル・フォルダ・タグを入力しても O(1) で判定できる。
isDraftMetaDirty :: Document -> EditorDraft -> Bool
isDraftMetaDirty doc currentDraft
    | isTrashed doc = False
    | otherwise =
        currentDraft.format /= doc.format
            || mkDocumentTitle currentDraft.titleInput /= Right doc.title
            || parseFolderInput currentDraft.folderInput /= Right doc.folder
            || parseTagsInput currentDraft.tagsInput /= Right doc.tags

-- | 保存済み 'Document' と現在の 'EditorDraft' を比較し、未保存変更があるか判定する。
-- ゴミ箱内の文書は読み取り専用のため常に 'False' を返す。
-- タイトル・フォルダ・タグに未検証/不正な入力がある場合も変更あり ('True') とみなす。
isDraftDirty :: Document -> EditorDraft -> Bool
isDraftDirty doc currentDraft
    | isTrashed doc = False
    | otherwise     = isDraftBodyDirty doc currentDraft || isDraftMetaDirty doc currentDraft

-- | 現在選択中の文書に未保存変更があるかどうかを増分管理キャッシュから O(1) で返す。
isCurrentDocumentDirty :: ClientState -> Bool
isCurrentDocumentDirty = withWorkspaceOr False $ \ ws -> case ws.editor.activeEditor of
    Nothing -> False
    Just ed -> ed.hasPendingEditorBody || ed.bodyDirty || ed.metaDirty

-- | 指定文書からクリーン状態の 'ActiveEditor'（ドラフトおよび本文統計を含む）を構築する。
mkCleanActiveEditor :: Document -> ActiveEditor
mkCleanActiveEditor doc =
    mkActiveEditor doc (draftFromDocument doc) (computeTextStats (toText doc.body))

-- | 本文・メタデータ双方のダーティキャッシュを再計算しつつ、CodeMirror 側の未同期本文フラグは維持する。
-- エディタをリセットしない保存・バックグラウンド同期完了時に、通信中の追加入力による未保存状態を保護する。
syncDirtyFlagsKeepPending :: ClientState -> ClientState
syncDirtyFlagsKeepPending = mapActiveEditor $ \ ed -> ed
    { bodyDirty = isDraftBodyDirty ed.selectedDoc ed.draft
    , metaDirty = isDraftMetaDirty ed.selectedDoc ed.draft
    }

-- | 本文・メタデータ双方のダーティキャッシュを選択中ドキュメントとドラフトから再計算する。
syncAllDirtyFlags :: ClientState -> ClientState
syncAllDirtyFlags = mapActiveEditor $ \ ed -> ed
    { bodyDirty            = isDraftBodyDirty ed.selectedDoc ed.draft
    , metaDirty            = isDraftMetaDirty ed.selectedDoc ed.draft
    , hasPendingEditorBody = False
    }

-- | 本文ダーティキャッシュのみを再計算し、メタデータ側の再検証を避ける。
syncBodyDirtyFlag :: ClientState -> ClientState
syncBodyDirtyFlag = mapActiveEditor $ \ ed -> ed
    { bodyDirty            = isDraftBodyDirty ed.selectedDoc ed.draft
    , hasPendingEditorBody = False
    }

-- | メタデータダーティキャッシュのみを再計算し、数 MB 本文の比較を回避する。
syncMetaDirtyFlag :: ClientState -> ClientState
syncMetaDirtyFlag = mapActiveEditor $ \ ed -> ed
    { metaDirty = isDraftMetaDirty ed.selectedDoc ed.draft
    }

-- | ダーティキャッシュおよび未同期本文フラグをすべてクリアする。
clearDirtyFlags :: ClientState -> ClientState
clearDirtyFlags = mapActiveEditor $ \ ed -> ed
    { bodyDirty            = False
    , metaDirty            = False
    , hasPendingEditorBody = False
    }

-- | 編集ドラフトのタイトル入力文字列を更新する。
setDraftTitle :: Text -> EditorDraft -> EditorDraft
setDraftTitle nextTitle d = EditorDraft
    { titleInput  = nextTitle
    , body        = d.body
    , format      = d.format
    , folderInput = d.folderInput
    , tagsInput   = d.tagsInput
    }

-- | 編集ドラフトの本文を更新する。
setDraftBody :: DocumentBody -> EditorDraft -> EditorDraft
setDraftBody nextBody d = EditorDraft
    { titleInput  = d.titleInput
    , body        = nextBody
    , format      = d.format
    , folderInput = d.folderInput
    , tagsInput   = d.tagsInput
    }

-- | 編集ドラフトのフォーマット種別を更新する。
setDraftFormat :: DocumentFormat -> EditorDraft -> EditorDraft
setDraftFormat nextFmt d = EditorDraft
    { titleInput  = d.titleInput
    , body        = d.body
    , format      = nextFmt
    , folderInput = d.folderInput
    , tagsInput   = d.tagsInput
    }

-- | 編集ドラフトのフォルダ入力文字列を更新する。
setDraftFolder :: Text -> EditorDraft -> EditorDraft
setDraftFolder nextFolder d = EditorDraft
    { titleInput  = d.titleInput
    , body        = d.body
    , format      = d.format
    , folderInput = nextFolder
    , tagsInput   = d.tagsInput
    }

-- | 編集ドラフトのタグ入力文字列を更新する。
setDraftTags :: Text -> EditorDraft -> EditorDraft
setDraftTags nextTags d = EditorDraft
    { titleInput  = d.titleInput
    , body        = d.body
    , format      = d.format
    , folderInput = d.folderInput
    , tagsInput   = nextTags
    }

-- | サーバまたはキャッシュの 'Document' へ未同期保存キュー ('PendingSyncSave') の最新内容を上書き適用する。
-- 未同期のオフライン保存がある文書をオンラインで開いた際、サーバ旧版でローカル変更が巻き戻るのを防ぐ。
applyPendingSaveToDocument :: PendingSyncSave -> Document -> Document
applyPendingSaveToDocument ps doc =
    let nextLifecycle :: DocumentLifecycle
        nextLifecycle = case doc.lifecycle of
            DocActive curPinned -> DocActive (fromMaybe curPinned ps.isPinned)
            DocTrashed ts       -> DocTrashed ts
    in  Document
            { summary = DocumentSummary
                { id        = doc.id
                , title     = ps.title
                , format    = ps.format
                , folder    = ps.folder
                , tags      = ps.tags
                , lifecycle = nextLifecycle
                , revision  = doc.revision
                , createdAt = doc.createdAt
                , updatedAt = doc.updatedAt
                }
            , body = ps.body
            }

-- | キャッシュから LRU 退避された場合でも未同期保存キュー ('PendingSyncSave') 単体から閲覧・編集用の 'Document' を復元する。
documentFromPendingSave :: PendingSyncSave -> Document
documentFromPendingSave ps = Document
    { summary = DocumentSummary
        { id        = ps.docId
        , title     = ps.title
        , format    = ps.format
        , folder    = ps.folder
        , tags      = ps.tags
        , lifecycle = DocActive (fromMaybe False ps.isPinned)
        , revision  = ps.baseRevision
        , createdAt = ps.queuedAt
        , updatedAt = ps.queuedAt
        }
    , body = ps.body
    }

-- | メモリ上のキャッシュマップへ端末に応じた LRU 上限付きで文書を追加し、軽量メタデータマップおよびアクセス順位も同時更新する。
insertCachedDocWithLru :: CachedDocument -> ClientState -> ClientState
insertCachedDocWithLru cd st =
    let cap :: Int
        cap = effectiveCachedDocCap st.device
    in  flip modifyWorkspace st $ \ ws ->
            let protected :: Set DocumentId
                protected = protectedDocIdsForWs ws

                resized :: LruCache DocumentId CachedDocument
                resized = lruResize (`Set.member` protected) cap ws.cache.cachedDocLru

                nextLru :: LruCache DocumentId CachedDocument
                nextLru = lruInsertWithTieBreaker
                    (`Set.member` protected)
                    (\ did item -> (item.cachedAt, did))
                    cd.document.id
                    cd
                    resized
            in  ws
                { cache = ws.cache
                    { cachedDocLru       = nextLru
                    , cachedDocSummaries = Map.insert cd.document.id (toCachedDocumentSummary cd) ws.cache.cachedDocSummaries
                    }
                }

-- | 現在の端末プロファイル（デスクトップ／モバイル）に応じて 'cachedDocLru' の容量上限を同期し、
-- 超過している非保護エントリを古い順に退避する (M84 P-MEM-03)。
resizeCachedDocLruForDevice :: ClientState -> ClientState
resizeCachedDocLruForDevice st =
    let cap :: Int
        cap = effectiveCachedDocCap st.device
    in  flip modifyWorkspace st $ \ ws ->
            let protected :: Set DocumentId
                protected = protectedDocIdsForWs ws
            in  if ws.cache.cachedDocLru.capacity == cap && lruSize ws.cache.cachedDocLru <= cap
                    then ws
                    else ws { cache = ws.cache { cachedDocLru = lruResize (`Set.member` protected) cap ws.cache.cachedDocLru } }

-- | バックグラウンド退避 (@visibilitychange: hidden@ / @freeze@) 時に再構築可能な派生キャッシュを解放する (M84 P-MEM-05)。
-- 編集中のドラフト ('activeEditor')、未同期保存キュー ('pendingSaves')、保存処理中対象、
-- デバウンス世代番号、および 'cachedDocLru' の容量上限設定は一切破壊せず保持する。
releaseWorkspaceBackgroundMemory :: ClientState -> ClientState
releaseWorkspaceBackgroundMemory = modifyWorkspace $ \ ws ->
    let protected :: Set DocumentId
        protected = protectedDocIdsForWs ws

        trimmedLru :: LruCache DocumentId CachedDocument
        trimmedLru = lruEvictUnprotected (`Set.member` protected) ws.cache.cachedDocLru

        clearedPreview :: PreviewCacheState
        clearedPreview = ws.editor.previewCache
            { hasCachedPreview        = False
            , cachedPreviewFormat     = FormatMarkdown
            , cachedPreviewSource     = ""
            , cachedPreviewBlocks     = []
            , cachedPreviewHeadings   = []
            , cachedPreviewCodeTokens = Map.empty
            }

        clearedOutline :: OutlineState
        clearedOutline = ws.editor.outline
            { hasCachedOutline     = False
            , cachedOutlineSource  = ""
            , cachedOutlineEntries = []
            }

        clearedStats :: WritingStatsState
        clearedStats = ws.editor.writingStats
            { cachedWritingStatsSource = ""
            , cachedWritingStatsFormat = FormatMarkdown
            , cachedWritingStatsSpeed  = defaultReadingSpeedCpm
            , cachedWritingStats       = emptyWritingStats
            }

        clearedViewCache :: ViewCacheState
        clearedViewCache = ws.account.viewCache
            { vcExportModal   = Nothing
            -- Preserve frozen backup plan while a ZIP/JSON restore loop is active (bpcFrozenForRestore invariant).
            , vcBackupPlan    = if ws.transfer.backupZip.isRestoring then ws.account.viewCache.vcBackupPlan else Nothing
            , vcMergePreview  = Nothing
            , vcPalette       = Nothing
            , vcDiffRender    = Map.empty
            , vcDocTimestamps = ws.account.viewCache.vcDocTimestamps { dtcEntries = Map.empty }
            }
    in  ws
            { editor  = ws.editor
                { previewCache = clearedPreview
                , outline      = clearedOutline
                , writingStats = clearedStats
                }
            , cache   = ws.cache { cachedDocLru = trimmedLru }
            , account = ws.account { viewCache = clearedViewCache }
            }

protectedDocIdsForWs :: WorkspaceState -> Set DocumentId
protectedDocIdsForWs ws =
    let baseProtected :: Set DocumentId
        baseProtected = maybe
            (Map.keysSet ws.sync.pendingSaves)
            (\ ed -> Set.insert ed.selectedDoc.id (Map.keysSet ws.sync.pendingSaves))
            ws.editor.activeEditor
    in  maybe
            baseProtected
            (\ saveOp -> Set.insert saveOp.docId baseProtected)
            ws.editor.activeSave

-- | メモリ上本文キャッシュにヒットした文書の LRU アクセス順位を最新へ更新する。
touchCachedDoc :: DocumentId -> ClientState -> ClientState
touchCachedDoc docId = modifyWorkspace $ \ ws -> ws
    { cache = ws.cache { cachedDocLru = lruTouch docId ws.cache.cachedDocLru }
    }

-- | 軽量メタデータキャッシュとメモリ上本文キャッシュを統合し、現在のフィルタ・ソート順でオフライン一覧を構築する。
-- 本文がメモリ上に存在する文書については本文検索も行い、それ以外はメタデータ (タイトル等) 検索で補完する。
filterOfflineSummariesForState :: UserId -> ClientState -> [DocumentSummary]
filterOfflineSummariesForState uid = withWorkspaceOr [] $ \ ws ->
    let offlineFlt :: OfflineDocumentFilter
        offlineFlt = filterStateToOfflineFilter ws.list.filterState

        bodyMatched :: [DocumentSummary]
        bodyMatched = filterCachedDocumentsByFilter
            uid
            offlineFlt
            (lruElems ws.cache.cachedDocLru)

        summaryOnly :: [CachedDocumentSummary]
        summaryOnly = Map.elems (Map.difference ws.cache.cachedDocSummaries ws.cache.cachedDocLru.entries)

        metaMatched :: [DocumentSummary]
        metaMatched = filterCachedSummariesByFilter
            uid
            offlineFlt
            summaryOnly

        combined :: Map DocumentId DocumentSummary
        combined = Map.fromList [ (s.id, s) | s <- metaMatched <> bodyMatched ]
    in  sortDocumentSummaries ws.list.filterState.sortOrder (Map.elems combined)

-- | メモリ上キャッシュ済み文書群から現在の検索クエリに対するスニペット・一致件数マップを算出する。
computeOfflineSearchMatchesForState :: UserId -> ClientState -> Map DocumentId SearchMatchInfo
computeOfflineSearchMatchesForState uid = withWorkspaceOr Map.empty $ \ ws ->
    computeOfflineSearchMatches uid (filterStateToOfflineFilter ws.list.filterState) (lruElems ws.cache.cachedDocLru)

-- | 所有者一致の未同期保存キューエントリを検索する。
findOwnedPendingSave :: UserId -> DocumentId -> Map DocumentId PendingSyncSave -> Maybe PendingSyncSave
findOwnedPendingSave uid targetId pendingMap =
    case Map.lookup targetId pendingMap of
        Just ps | ps.ownerId == uid -> Just ps
        _                           -> Nothing

-- | 未同期保存キュー ('PendingSyncSave') の最新内容を既存 'Document' へ上書き合成する。
overlayPendingSaveOnDocument :: PendingSyncSave -> Document -> Document
overlayPendingSaveOnDocument ps doc =
    let nextLifecycle :: DocumentLifecycle
        nextLifecycle = case doc.lifecycle of
            DocActive curPinned -> DocActive (fromMaybe curPinned ps.isPinned)
            DocTrashed ts       -> DocTrashed ts
    in  Document
            { summary = DocumentSummary
                { id        = doc.id
                , title     = ps.title
                , format    = ps.format
                , folder    = ps.folder
                , tags      = ps.tags
                , lifecycle = nextLifecycle
                , revision  = doc.revision
                , createdAt = doc.createdAt
                , updatedAt = ps.queuedAt
                }
            , body = ps.body
            }

-- | サーバ未同期のローカル新規文書 ('PendingSyncSave') をエクスポート用 'Document' へ変換する。
pendingSaveToDocument :: PendingSyncSave -> Document
pendingSaveToDocument = documentFromPendingSave

-- | 一括エクスポート対象文書一覧へ、該当ユーザーの未同期保存キュー ('pendingSaves') を
-- 上書き合成およびローカル新規文書の追加として反映する。
applyPendingSavesToBulkDocs :: UserId -> Map DocumentId PendingSyncSave -> [Document] -> [Document]
applyPendingSavesToBulkDocs uid pendingMap baseDocs =
    let baseMap :: Map DocumentId Document
        baseMap = Map.fromList [(d.id, d) | d <- baseDocs]

        ownedPending :: [PendingSyncSave]
        ownedPending = [ps | ps <- Map.elems pendingMap, ps.ownerId == uid]

        mergedMap :: Map DocumentId Document
        mergedMap = foldl' applyOne baseMap ownedPending
    in  Map.elems mergedMap
  where
    applyOne :: Map DocumentId Document -> PendingSyncSave -> Map DocumentId Document
    applyOne acc ps = case Map.lookup ps.docId acc of
        Just existing -> Map.insert ps.docId (overlayPendingSaveOnDocument ps existing) acc
        Nothing       -> Map.insert ps.docId (pendingSaveToDocument ps) acc

-- | 現在のフィルタ状態から @GET /api/documents@ 用の検証済み 'DocumentListQuery' を構築する。
buildListQueryFromFilter :: FilterState -> Either ValidationError DocumentListQuery
buildListQueryFromFilter flt = do
    mSearch <- mkSearchQuery flt.searchInput
    Right defaultDocumentListQuery
        { status       = flt.status
        , tagFilter    = filterStateToTagFilter flt
        , folderFilter = filterStateToFolderFilter flt
        , formatFilter = flt.selectedFormat
        , pinnedOnly   = flt.onlyPinned
        , search       = mSearch
        , sort         = flt.sortOrder
        }

-- | 検索語・タグ/タグなし・形式・ピン留め・フォルダのいずれかのフィルタが適用されているか判定する。
hasActiveFilters :: FilterState -> Bool
hasActiveFilters flt =
    not (Txt.null (Txt.strip flt.searchInput))
        || flt.tagSelection /= TagFilterAll
        || isJust flt.selectedFormat
        || flt.onlyPinned
        || flt.folderSelection /= FolderSelectAll

-- | 現在のフォルダ・タグ・形式フィルタ選択状態を引き継いで新規文書作成リクエストを構築する。
buildCreateRequestFromFilter :: FilterState -> CreateDocumentRequest
buildCreateRequestFromFilter flt
    | flt.status == StatusTrashed = defaultCreateDocumentRequest
    | otherwise =
        let initialTags :: TagSet
            initialTags = case flt.tagSelection of
                TagFilterTags ts _ -> ts
                _                  -> emptyTagSet
        in  CreateDocumentRequest
                { title         = defaultCreateDocumentRequest.title
                , body          = defaultCreateDocumentRequest.body
                , format        = fromMaybe defaultCreateDocumentRequest.format flt.selectedFormat
                , folder        = selectedFolderPath flt
                , tags          = initialTags
                , isPinned      = False
                , revisionNote  = Nothing
                , snapshotLabel = Nothing
                }

-- | 一覧フィルタのステータス種別（通常／ゴミ箱）を更新する。
-- ゴミ箱タブから通常一覧へ戻る際に削除日時ソートが選択されていた場合は既定ソートへ戻す。
setFilterStatus :: DocumentStatusFilter -> FilterState -> FilterState
setFilterStatus nextStatus flt = FilterState
    { status            = nextStatus
    , searchInput       = flt.searchInput
    , tagSelection      = flt.tagSelection
    , selectedFormat    = flt.selectedFormat
    , onlyPinned        = flt.onlyPinned
    , folderSelection   = flt.folderSelection
    , includeSubfolders = flt.includeSubfolders
    , sortOrder         = case (nextStatus, flt.sortOrder) of
        (StatusTrashed, ord) -> ord
        (_, SortDeletedDesc) -> defaultDocumentSortOrder
        (_, SortDeletedAsc)  -> defaultDocumentSortOrder
        (_, ord)             -> ord
    }

-- | 一覧フィルタの配下フォルダ包含フラグを更新する。
setFilterIncludeSubfolders :: Bool -> FilterState -> FilterState
setFilterIncludeSubfolders inc flt = flt
    { includeSubfolders = inc
    }

-- | 検索パネルの検索クエリ文字列を更新する。
setSearchQueryText :: Text -> SearchPanelState -> SearchPanelState
setSearchQueryText nextQuery sp = SearchPanelState
    { isOpen        = sp.isOpen
    , showReplace   = sp.showReplace
    , query         = nextQuery
    , replacement   = sp.replacement
    , caseSensitive = sp.caseSensitive
    , wholeWord     = sp.wholeWord
    , useRegex      = sp.useRegex
    , matchCount    = sp.matchCount
    , activeMatch   = sp.activeMatch
    , matchCapped   = sp.matchCapped
    , regexError    = sp.regexError
    }

-- | 検索パネルの置換文字列を更新する。
setSearchReplaceText :: Text -> SearchPanelState -> SearchPanelState
setSearchReplaceText nextReplace sp = SearchPanelState
    { isOpen        = sp.isOpen
    , showReplace   = sp.showReplace
    , query         = sp.query
    , replacement   = nextReplace
    , caseSensitive = sp.caseSensitive
    , wholeWord     = sp.wholeWord
    , useRegex      = sp.useRegex
    , matchCount    = sp.matchCount
    , activeMatch   = sp.activeMatch
    , matchCapped   = sp.matchCapped
    , regexError    = sp.regexError
    }

-- | 検索パネルの大文字／小文字区別フラグを反転する。
toggleSearchCase :: SearchPanelState -> SearchPanelState
toggleSearchCase sp = SearchPanelState
    { isOpen        = sp.isOpen
    , showReplace   = sp.showReplace
    , query         = sp.query
    , replacement   = sp.replacement
    , caseSensitive = not sp.caseSensitive
    , wholeWord     = sp.wholeWord
    , useRegex      = sp.useRegex
    , matchCount    = sp.matchCount
    , activeMatch   = sp.activeMatch
    , matchCapped   = sp.matchCapped
    , regexError    = sp.regexError
    }

-- | 検索パネルの単語単位一致フラグを反転する。
toggleSearchWholeWord :: SearchPanelState -> SearchPanelState
toggleSearchWholeWord sp = SearchPanelState
    { isOpen        = sp.isOpen
    , showReplace   = sp.showReplace
    , query         = sp.query
    , replacement   = sp.replacement
    , caseSensitive = sp.caseSensitive
    , wholeWord     = not sp.wholeWord
    , useRegex      = sp.useRegex
    , matchCount    = sp.matchCount
    , activeMatch   = sp.activeMatch
    , matchCapped   = sp.matchCapped
    , regexError    = sp.regexError
    }

-- | 検索パネルの正規表現検索フラグを反転する。
toggleSearchRegexMode :: SearchPanelState -> SearchPanelState
toggleSearchRegexMode sp = SearchPanelState
    { isOpen        = sp.isOpen
    , showReplace   = sp.showReplace
    , query         = sp.query
    , replacement   = sp.replacement
    , caseSensitive = sp.caseSensitive
    , wholeWord     = sp.wholeWord
    , useRegex      = not sp.useRegex
    , matchCount    = sp.matchCount
    , activeMatch   = sp.activeMatch
    , matchCapped   = sp.matchCapped
    , regexError    = sp.regexError
    }

-- | CodeMirror 6 から通知された最新の一致件数・位置ステータスを検索パネルへ反映する。
setSearchStatus :: EditorSearchStatus -> SearchPanelState -> SearchPanelState
setSearchStatus st sp = SearchPanelState
    { isOpen        = sp.isOpen
    , showReplace   = sp.showReplace
    , query         = sp.query
    , replacement   = sp.replacement
    , caseSensitive = sp.caseSensitive
    , wholeWord     = sp.wholeWord
    , useRegex      = sp.useRegex
    , matchCount    = st.matchCount
    , activeMatch   = st.activeMatch
    , matchCapped   = st.matchCapped
    , regexError    = st.regexError
    }

-- | 文書オープン時に適用する表示モードと、狭幅による 'ModeSplit' 一時フォールバック有無を決定する。
-- @rememberDocViewMode@ が有効な場合は Markdown / プレーンテキスト双方で当該文書の端末ローカル記憶値を復元し、
-- 狭幅ビューポート時の 'ModeSplit' は記憶値を破壊せず表示上のみ 'ModeEdit' へフォールバックする
-- (第 2 要素 'True')。未記憶文書・記憶 OFF 時は常に @(ModeEdit, False)@ を返す。
resolveDocumentViewMode ::
       DisplaySettings
    -> Bool
    -> Map DocumentId EditorViewMode
    -> DocumentId
    -> DocumentFormat
    -> (EditorViewMode, Bool)
resolveDocumentViewMode ds isNarrow viewModeMap docId _fmt
    | not ds.device.rememberDocViewMode = (ModeEdit, False)
    | otherwise = case Map.lookup docId viewModeMap of
        Just ModeSplit | isNarrow -> (ModeEdit, True)
        Just savedMode            -> (savedMode, False)
        Nothing                   -> (ModeEdit, False)

-- | IndexedDB から読み込んだ文書別表示モードマップを、セッション内で記録済みの現在マップと合成する。
-- セッション開始後に本タブの手動切替や他タブ通知で記録された最新エントリ (左辺) を優先して保護する。
mergeLoadedDocViewModes ::
       Map DocumentId EditorViewMode
    -> Map DocumentId EditorViewMode
    -> Map DocumentId EditorViewMode
mergeLoadedDocViewModes = Map.union

-- | 現在の認証済みクライアント状態からアクティブ文書の最新サマリマップ（ID キー）を構築する。
-- 未同期保存キュー・選択中文書・一覧サマリ・IndexedDB 軽量キャッシュ・クイックスイッチャー検索結果を
-- 優先順で統合し、ゴミ箱文書は除外する (M67 Phase 3)。
collectActiveLinkSummaryMap :: ClientState -> Map DocumentId (Text, Maybe FolderPath, UTCTime)
collectActiveLinkSummaryMap state = case state.session of
    SessionWorkspace mode ws ->
        let uid :: UserId
            uid = authModeUserId mode

            fromQuick :: Map DocumentId (Text, Maybe FolderPath, UTCTime)
            fromQuick = Map.fromList
                [ (sm.id, (toText sm.title, sm.folder, sm.updatedAt))
                | sm <- ws.tools.quickPalette.quickSwitcherDocs
                , not (isSummaryTrashed sm)
                ]

            fromCached :: Map DocumentId (Text, Maybe FolderPath, UTCTime)
            fromCached = Map.fromList
                [ (cs.summary.id, (toText cs.summary.title, cs.summary.folder, cs.summary.updatedAt))
                | cs <- Map.elems ws.cache.cachedDocSummaries
                , cs.ownerId == uid
                , not (isSummaryTrashed cs.summary)
                ]

            fromList :: Map DocumentId (Text, Maybe FolderPath, UTCTime)
            fromList = Map.fromList
                [ (sm.id, (toText sm.title, sm.folder, sm.updatedAt))
                | sm <- ws.list.documentSummaries
                , not (isSummaryTrashed sm)
                ]

            fromSelected :: Map DocumentId (Text, Maybe FolderPath, UTCTime)
            fromSelected = case ws.editor.activeEditor of
                Just ed | not (isTrashed ed.selectedDoc) ->
                    Map.singleton ed.selectedDoc.id (toText ed.selectedDoc.title, ed.selectedDoc.folder, ed.selectedDoc.updatedAt)
                _ -> Map.empty

            fromPending :: Map DocumentId (Text, Maybe FolderPath, UTCTime)
            fromPending = Map.fromList
                [ (ps.docId, (toText ps.title, ps.folder, ps.queuedAt))
                | ps <- Map.elems ws.sync.pendingSaves
                , ps.ownerId == uid
                ]
        in  Map.unions [fromPending, fromSelected, fromList, fromCached, fromQuick]
    _ -> Map.empty

-- | CodeMirror 6 の @[[文書タイトル]]@ 入力補完へ同期する文書候補一覧を純粋に構築する (M67 Phase 3)。
-- 未ログイン時は空リストを返し、タイトルが空の文書は補完対象から除外する。
buildDocLinkCandidatesForState :: ClientState -> [DocLinkCandidate]
buildDocLinkCandidatesForState state =
    let entries :: [(DocumentId, (Text, Maybe FolderPath, UTCTime))]
        entries = Map.toList (collectActiveLinkSummaryMap state)

        nonEmpty :: [(DocumentId, (Text, Maybe FolderPath, UTCTime))]
        nonEmpty = filter (\ (_, (ttl, _, _)) -> not (Txt.null (Txt.strip ttl))) entries

        ordered :: [(DocumentId, (Text, Maybe FolderPath, UTCTime))]
        ordered = take 500 (sortOn (\ (did, (ttl, _, _)) -> (Txt.toCaseFold ttl, toText did)) nonEmpty)
    in  [ DocLinkCandidate
            { docId  = toText did
            , title  = Txt.strip ttl
            , folder = fmap toText mFolder
            }
        | (did, (ttl, mFolder, _)) <- ordered
        ]

-- | @[[文書タイトル]]@ のターゲットタイトルをクライアント保持中の稼働中文書から解決する (M67 Phase 3)。
-- サーバ側 SQLite の @lower(trim(title))@ と同一の 'normalizeDocLinkTitle' で照合し、
-- 同名文書が複数ある場合は更新日時降順・文書 ID 昇順で一意に選択する。
resolveWikiLinkTitleInState :: ClientState -> Text -> Maybe DocumentId
resolveWikiLinkTitleInState state rawTitle =
    let targetNorm :: Text
        targetNorm = normalizeDocLinkTitle rawTitle
    in  if Txt.null targetNorm
            then Nothing
            else
                let matches :: [(DocumentId, UTCTime)]
                    matches =
                        [ (did, updAt)
                        | (did, (ttl, _, updAt)) <- Map.toList (collectActiveLinkSummaryMap state)
                        , normalizeDocLinkTitle ttl == targetNorm
                        ]
                in  case sortOn (\ (did, updAt) -> (Down updAt, did)) matches of
                        ((bestId, _) : _) -> Just bestId
                        []                -> Nothing

-- | オフライン時・ローカル仮文書向けに、クライアントのメモリ上キャッシュ文書と未同期保存キューから
-- 対象文書へのバックリンク一覧を純粋に算出する (M67 Phase 3)。
computeOfflineBacklinksForState :: Document -> ClientState -> BacklinksResponse
computeOfflineBacklinksForState targetDoc state = case state.session of
    SessionWorkspace mode ws ->
        let uid :: UserId
            uid = authModeUserId mode

            cachedOwned :: [Document]
            cachedOwned =
                [ cd.document
                | cd <- lruElems ws.cache.cachedDocLru
                , cd.ownerId == uid
                ]

            mergedDocs :: [Document]
            mergedDocs = applyPendingSavesToBulkDocs uid ws.sync.pendingSaves cachedOwned
        in  computeOfflineBacklinks targetDoc.id targetDoc.title mergedDocs
    _ -> mkBacklinksResponse [] False

-- | ドラフトセンターに表示する未保存ローカルドラフト一覧を全フォルダ横断で収集する (M68 Phase 2)。
-- 現在編集中の文書に未保存変更があり IndexedDB デバウンス前（'storedDrafts' 未反映）の場合も漏れなく含め、
-- 更新日時降順で返す。各タプルは @(文書ID, ドラフト, 現在選択中文書か)@。
collectDraftCenterStoredDrafts :: ClientState -> [(DocumentId, StoredDraft, Bool)]
collectDraftCenterStoredDrafts state = case state.session of
    SessionWorkspace mode ws ->
        let uid :: UserId
            uid = authModeUserId mode

            mSelectedId :: Maybe DocumentId
            mSelectedId = fmap (\ ed -> ed.selectedDoc.id) ws.editor.activeEditor

            baseMap :: Map DocumentId StoredDraft
            baseMap =
                let withLive :: Map DocumentId StoredDraft
                    withLive = case ws.editor.activeEditor of
                        Just ed | not (isTrashed ed.selectedDoc) && (ed.hasPendingEditorBody || ed.bodyDirty || ed.metaDirty) ->
                            let doc :: Document
                                doc = ed.selectedDoc

                                liveDraft :: StoredDraft
                                liveDraft = case Map.lookup doc.id ws.drafts.storedDrafts of
                                    Just prev -> toStoredDraft uid doc ed.draft prev.savedAt
                                    Nothing   -> toStoredDraft uid doc ed.draft doc.updatedAt
                            in  Map.insert doc.id liveDraft ws.drafts.storedDrafts
                        _ -> ws.drafts.storedDrafts
                in  Map.difference withLive ws.drafts.orphanedDrafts

            ordered :: [(DocumentId, StoredDraft)]
            ordered = sortOn (\ (did, sd) -> (Down sd.savedAt, toText did)) (Map.toList baseMap)
        in  [ (did, sd, mSelectedId == Just did)
            | (did, sd) <- ordered
            ]
    _ -> []

-- | ドラフトセンターで注意・確認対象となる全項目（未保存ドラフト・孤立ドラフト・未同期キュー・競合）の総件数を返す (M68 Phase 2)。
countDraftCenterItems :: ClientState -> Int
countDraftCenterItems state = withWorkspaceOr 0 countWs state
  where
    countWs :: WorkspaceState -> Int
    countWs ws =
        length (collectDraftCenterStoredDrafts state)
            + Map.size ws.drafts.orphanedDrafts
            + Map.size ws.sync.pendingSaves
            + Map.size ws.sync.syncConflicts

-- | 3-way マージセッションの現在の選択状態からマージ結果全文と未解決競合件数を生成する (M68 Phase 2)。
-- 未解決の競合ブロックが残っている場合は、事前差分確認用に競合マーカーで仮展開する。
buildMergedPreviewText :: Text -> Text -> MergeSession -> (Text, Int)
buildMergedPreviewText oursLabel theirsLabel ms =
    let stepRegion :: MergeRegion -> (Text, Int)
        stepRegion (MergeClean ls) = (Txt.concat ls, 0)
        stepRegion (MergeConflict cb) = case Map.lookup cb.conflictIndex ms.choices of
            Just choice -> (resolveConflictBlock choice cb, 0)
            Nothing     ->
                let marker :: Text
                    marker =
                        "<<<<<<< " <> oursLabel <> "\n"
                            <> Txt.concat cb.oursLines
                            <> "=======\n"
                            <> Txt.concat cb.theirsLines
                            <> ">>>>>>> " <> theirsLabel <> "\n"
                in  (marker, 1)

        parts :: [(Text, Int)]
        parts = map stepRegion ms.mergeOutcome.regions
    in  (Txt.concat (map fst parts), sum (map snd parts))

-- | 3-way マージ結果全文と基準版（サーバ最新版または共通祖先 Base）の事前差分プレビューを算出する (M68 Phase 2)。
buildMergePreviewDiff :: Text -> Text -> MergeSession -> (ParsedDiff, Int, Int, Int)
buildMergePreviewDiff oursLabel theirsLabel ms =
    let (mergedTxt, unresolvedCnt) = buildMergedPreviewText oursLabel theirsLabel ms

        baselineTxt :: Text
        baselineTxt = case ms.previewBaseline of
            MergePreviewVsServer -> toText ms.serverDocument.body
            MergePreviewVsBase   -> toText ms.baseBody

        parsed :: ParsedDiff
        parsed = generateDiffWithContext defaultContextLines baselineTxt mergedTxt

        (addedCnt, removedCnt) = countParsedDiffLines parsed
    in  (parsed, addedCnt, removedCnt, unresolvedCnt)

-- | 解決済み 3-way マージ結果から別文書新規作成用 'CreateDocumentRequest' を構築する (M68 Phase 2)。
-- 未解決の競合ブロックが残っている場合は 'Left' を返す（呼出元でエラー表示）。
buildMergeSaveAsNewRequest ::
       Text
    -> Text
    -> Text
    -> MergeSession
    -> Either (Either ConflictIndex ValidationError) CreateDocumentRequest
buildMergeSaveAsNewRequest untitledLabel titleSuffix noteSuffix ms =
    case resolveMergeOutcome ms.choices ms.mergeOutcome of
        Left unresolvedIdx -> Left (Left unresolvedIdx)
        Right mergedTxt ->
            case validateDocumentBody (DocumentBody mergedTxt) of
                Left vErr -> Left (Right vErr)
                Right validBody ->
                    let (resolvedTitle, resolvedFormat, resolvedFolder, resolvedTags, _) = resolveMergeMetadata ms

                        rawBase :: Text
                        rawBase =
                            let t = Txt.strip (toText resolvedTitle)
                            in  if Txt.null t then untitledLabel else t

                        safeSuffix :: Text
                        safeSuffix = Txt.take maxDocumentTitleLength titleSuffix

                        maxBaseLen :: Int
                        maxBaseLen = max 0 (maxDocumentTitleLength - Txt.length safeSuffix)

                        candidateTitle :: Text
                        candidateTitle = Txt.take maxBaseLen rawBase <> safeSuffix

                        rawNote :: Text
                        rawNote = Txt.take maxRevisionNoteLength ("r" <> toText ms.serverDocument.revision <> noteSuffix)
                    in  case mkDocumentTitle candidateTitle of
                            Left vErr -> Left (Right vErr)
                            Right newTitle ->
                                Right CreateDocumentRequest
                                    { title         = newTitle
                                    , body          = validBody
                                    , format        = resolvedFormat
                                    , folder        = resolvedFolder
                                    , tags          = resolvedTags
                                    , isPinned      = False
                                    , revisionNote  = either (const Nothing) Just (mkRevisionNote rawNote)
                                    , snapshotLabel = ms.localSave.snapshotLabel
                                    }

-- | 選択中文書 ('selectedDocument') の同一性を O(1) のメタデータ・リビジョン比較のみで判定する (RF-CLH-07)。
-- 最大 5 MiB になり得る本文 ('DocumentBody') の全走査を避けつつ、文書切替・保存・復元・ゴミ箱移動・
-- メタデータ更新に伴うリフレッシュ世代 ('selectedRefreshSeq') インクリメントを漏れなく検知する。
sameSelectedDocumentLightweight :: Maybe Document -> Maybe Document -> Bool
sameSelectedDocumentLightweight Nothing Nothing = True
sameSelectedDocumentLightweight (Just a) (Just b) =
    a.id == b.id
        && a.revision == b.revision
        && a.updatedAt == b.updatedAt
        && a.createdAt == b.createdAt
        && a.title == b.title
        && a.format == b.format
        && a.folder == b.folder
        && a.tags == b.tags
        && a.isPinned == b.isPinned
        && a.deletedAt == b.deletedAt
sameSelectedDocumentLightweight _ _ = False
