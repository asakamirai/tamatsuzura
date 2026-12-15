{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE StandaloneDeriving    #-}

-- | サイドバーの折りたたみフォルダ階層ツリー構築・オフラインフォルダ件数集計・
-- 文書複製リクエスト構築を担う純粋ロジックモジュール。
-- UI・DOM・I/O から完全に分離しており、単体テストおよび QuickCheck で直接検証できる。
module TamaTsuzura.Client.FolderTree
    ( -- * フォルダ階層ツリー型・構築・フラット化
      FolderSelection(..)
    , selectedFolderPathFromSelection
    , folderSelectionToFilter
    , FolderTreeNode(..)
    , FolderTreeRow(..)
    , buildFolderTree
    , buildFolderTreeWithSelected
    , flattenVisibleFolderTree
    , toggleCollapsedFolder
    , collectFolderListFromSummaries
      -- * 文書複製タイトル・リクエスト構築
    , buildDuplicateTitle
    , buildDuplicateDocumentRequest
    ) where

import           Data.Either                    (fromRight)
import           Data.List                      (sortOn)
import qualified Data.List.NonEmpty             as NE
import           Data.Map.Strict                (Map)
import qualified Data.Map.Strict                as Map
import           Data.Set                       (Set)
import qualified Data.Set                       as Set
import           Data.Text                      (Text)
import qualified Data.Text                      as Txt
import           TamaTsuzura.Client.OfflineSync (CachedDocumentSummary(..))
import           TamaTsuzura.Common.Api
    ( CreateDocumentRequest(..)
    , DocumentStatusFilter
    , FolderCountEntry(..)
    , FolderFilter(..)
    , FolderListResponse(..)
    , matchesDocumentStatus
    )
import           TamaTsuzura.Common.Auth       (UserId)
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentId
    , DocumentSummary(..)
    , DocumentTitle
    , FolderPath
    , emptyDocumentTitle
    , folderParent
    , folderSegments
    , mkDocumentTitle
    , validateDocumentBody
    )
import           TamaTsuzura.Common.Quantity    (clampNonNegativeInt, nonNegativeIntValue)
import           TamaTsuzura.Common.Text       (ToText(..))
import           TamaTsuzura.Common.Validation (ValidationError, maxDocumentTitleLength)

-- | サイドバーでのフォルダ絞り込み選択状態。
-- 「すべて」「未分類 (ルート直下)」「指定フォルダ」を直和型で表現し、
-- フォルダ指定と未分類指定が同時に有効になる矛盾状態をコンパイル時に排除する。
data FolderSelection
    = FolderSelectAll
      -- ^ すべてのフォルダ (絞り込みなし)
    | FolderSelectRoot
      -- ^ 未分類 (ルート直下・@folder IS NULL@) のみ
    | FolderSelectPath !FolderPath
      -- ^ 指定したフォルダパスで絞り込み
    deriving (Eq, Ord)

-- | 'FolderSelection' から具体的な選択フォルダパスを取り出す。
-- 「すべて」および「未分類 (ルート)」では 'Nothing' を返す。
selectedFolderPathFromSelection :: FolderSelection -> Maybe FolderPath
selectedFolderPathFromSelection (FolderSelectPath fp) = Just fp
selectedFolderPathFromSelection FolderSelectAll       = Nothing
selectedFolderPathFromSelection FolderSelectRoot      = Nothing

-- | 'FolderSelection' とサブフォルダ包含フラグから API 用の 'FolderFilter' を構築する。
folderSelectionToFilter :: FolderSelection -> Bool -> FolderFilter
folderSelectionToFilter FolderSelectAll       _          = FolderFilterAll
folderSelectionToFilter FolderSelectRoot      _          = FolderFilterRoot
folderSelectionToFilter (FolderSelectPath fp) includeSub = FolderFilterPath fp includeSub

-- | 折りたたみ可能なフォルダ階層ツリーの 1 ノード。
-- 直接所属する文書が存在しない中間親フォルダ (例: @novel/ch1@ のみ存在する場合の @novel@) も
-- 自動補完され、配下の合算件数 ('subtreeCount') を集計する。
data FolderTreeNode = FolderTreeNode
    { path         :: !FolderPath
      -- ^ ノードが表す正規化済みフルフォルダパス
    , segmentName  :: !Text
      -- ^ 表示用の末尾セグメント名 (例: @novel/ch1@ なら @ch1@)
    , depth        :: !Int
      -- ^ 階層の深さ (最上位フォルダが @0@)
    , directCount  :: !Int
      -- ^ 当該フォルダ直下に直接所属する文書件数 (0 以上)
    , subtreeCount :: !Int
      -- ^ 当該フォルダ直下および全配下サブフォルダの合計文書件数 (@>= directCount@)
    , children     :: ![FolderTreeNode]
      -- ^ 直下の子フォルダ一覧 (パス昇順)
    } deriving (Eq)

-- | 折りたたみ状態を反映して可視行へフラット化した描画用ツリー行。
data FolderTreeRow = FolderTreeRow
    { path         :: !FolderPath
      -- ^ 対象フォルダパス
    , segmentName  :: !Text
      -- ^ 末尾セグメント名
    , depth        :: !Int
      -- ^ インデント計算用の深さ (0 始まり)
    , directCount  :: !Int
      -- ^ 直下文書件数
    , subtreeCount :: !Int
      -- ^ 配下含む合算文書件数
    , hasChildren  :: !Bool
      -- ^ 子フォルダを持つか (開閉トグルボタン表示判定用)
    , isExpanded   :: !Bool
      -- ^ 現在展開中か (子フォルダを持たない場合は常に 'False')
    } deriving (Eq)

-- | 'FolderListResponse' から中間親フォルダを補完しつつ階層ツリーを構築する。
buildFolderTree :: FolderListResponse -> [FolderTreeNode]
buildFolderTree = buildFolderTreeWithSelected Nothing

-- | 現在絞り込み中のフォルダ ('Maybe FolderPath') が 0 件でもツリーから消えないよう
-- 維持しながら、'FolderListResponse' から階層ツリーを構築する。
buildFolderTreeWithSelected :: Maybe FolderPath -> FolderListResponse -> [FolderTreeNode]
buildFolderTreeWithSelected mSelected res =
    let baseZeroMap :: Map FolderPath Int
        baseZeroMap = Map.fromList [ (fp, 0) | fp <- res.folders ]

        countsMap :: Map FolderPath Int
        countsMap = foldl'
            (\ acc entry -> Map.insert entry.folder (nonNegativeIntValue entry.count) acc)
            baseZeroMap
            res.folderCounts

        directMap :: Map FolderPath Int
        directMap = case mSelected of
            Nothing  -> countsMap
            Just sel -> Map.insertWith (\ _ existing -> existing) sel 0 countsMap

        allPaths :: Set FolderPath
        allPaths = foldl' addWithAncestors Set.empty (Map.keys directMap)

        childrenByParent :: Map (Maybe FolderPath) [FolderPath]
        childrenByParent =
            Map.map (sortOn toText) $
                Set.foldl'
                    (\ acc fp -> Map.insertWith (<>) (folderParent fp) [fp] acc)
                    Map.empty
                    allPaths

        buildNode :: Int -> FolderPath -> FolderTreeNode
        buildNode depthVal fp =
            let childPaths :: [FolderPath]
                childPaths = Map.findWithDefault [] (Just fp) childrenByParent

                childNodes :: [FolderTreeNode]
                childNodes = map (buildNode (depthVal + 1)) childPaths

                ownDirect :: Int
                ownDirect = Map.findWithDefault 0 fp directMap

                subTotal :: Int
                subTotal = ownDirect + foldl' (\ acc child -> acc + child.subtreeCount) 0 childNodes
            in  FolderTreeNode
                    { path         = fp
                    , segmentName  = folderLeafSegment fp
                    , depth        = depthVal
                    , directCount  = ownDirect
                    , subtreeCount = subTotal
                    , children     = childNodes
                    }

        rootPaths :: [FolderPath]
        rootPaths = Map.findWithDefault [] Nothing childrenByParent
    in  map (buildNode 0) rootPaths
  where
    folderLeafSegment :: FolderPath -> Text
    folderLeafSegment fp = case folderSegments fp of
        firstSeg NE.:| restSegs -> foldl' (\ _ seg -> seg) firstSeg restSegs

    addWithAncestors :: Set FolderPath -> FolderPath -> Set FolderPath
    addWithAncestors acc fp
        | Set.member fp acc = acc
        | otherwise =
            let inserted :: Set FolderPath
                inserted = Set.insert fp acc
            in  case folderParent fp of
                    Nothing     -> inserted
                    Just parent -> addWithAncestors inserted parent

-- | 折りたたみフォルダ集合 (@collapsed@) を適用し、画面に描画すべき可視ツリー行を
-- 先行順 (pre-order) でフラット化して返す。
flattenVisibleFolderTree :: Set FolderPath -> [FolderTreeNode] -> [FolderTreeRow]
flattenVisibleFolderTree collapsed = concatMap go
  where
    go :: FolderTreeNode -> [FolderTreeRow]
    go node =
        let hasKids :: Bool
            hasKids = not (null node.children)

            expanded :: Bool
            expanded = hasKids && not (Set.member node.path collapsed)

            row :: FolderTreeRow
            row = FolderTreeRow
                { path         = node.path
                , segmentName  = node.segmentName
                , depth        = node.depth
                , directCount  = node.directCount
                , subtreeCount = node.subtreeCount
                , hasChildren  = hasKids
                , isExpanded   = expanded
                }
        in  if expanded
                then row : concatMap go node.children
                else [row]

-- | 指定フォルダの折りたたみ状態を反転した新しい 'Set FolderPath' を返す。
toggleCollapsedFolder :: FolderPath -> Set FolderPath -> Set FolderPath
toggleCollapsedFolder fp collapsed
    | Set.member fp collapsed = Set.delete fp collapsed
    | otherwise               = Set.insert fp collapsed

-- | 'collectFolderListFromSummaries' 用の正格アキュムレータ。
data FolderCountAcc = FolderCountAcc !(Map FolderPath Int) !Int !Int

-- | オフライン時の軽量メタデータキャッシュ ('CachedDocumentSummary') から、
-- サーバの @GET /api/folders?status=...@ と同一意味論の 'FolderListResponse' を集計する。
-- 指定ユーザー所有かつ 'DocumentStatusFilter' に一致する文書のみを対象とする。
collectFolderListFromSummaries ::
       UserId
    -> DocumentStatusFilter
    -> Map DocumentId CachedDocumentSummary
    -> FolderListResponse
collectFolderListFromSummaries uid statusFilter summariesMap =
    let FolderCountAcc countsMap rootCnt totalCnt =
            foldl' step (FolderCountAcc Map.empty 0 0) (Map.elems summariesMap)

        sortedEntries :: [FolderCountEntry]
        sortedEntries =
            sortOn (toText . (.folder))
                [ FolderCountEntry { folder = fp, count = clampNonNegativeInt cnt }
                | (fp, cnt) <- Map.toList countsMap
                , cnt > 0
                ]
    in  FolderListResponse
            { folders      = map (.folder) sortedEntries
            , folderCounts = sortedEntries
            , rootCount    = clampNonNegativeInt rootCnt
            , totalCount   = clampNonNegativeInt totalCnt
            }
  where
    step :: FolderCountAcc -> CachedDocumentSummary -> FolderCountAcc
    step acc@(FolderCountAcc folderAcc rootAcc totalAcc) cs
        | cs.ownerId /= uid = acc
        | not (matchesDocumentStatus statusFilter cs.summary.deletedAt) = acc
        | otherwise =
            let nextTotal :: Int
                nextTotal = totalAcc + 1
            in  case cs.summary.folder of
                    Nothing ->
                        FolderCountAcc folderAcc (rootAcc + 1) nextTotal
                    Just fp ->
                        FolderCountAcc (Map.insertWith (+) fp 1 folderAcc) rootAcc nextTotal

-- | 文書複製時の新タイトルを 'maxDocumentTitleLength' 上限内で安全に生成する。
-- 元タイトルが空の場合は @untitledCopyLabel@ を採用し、非空の場合は @copySuffix@ を末尾へ付与する。
buildDuplicateTitle :: Text -> Text -> DocumentTitle -> DocumentTitle
buildDuplicateTitle untitledCopyLabel copySuffix origTitle =
    let baseText :: Text
        baseText = toText origTitle

        candidate :: Text
        candidate
            | Txt.null baseText =
                Txt.take maxDocumentTitleLength untitledCopyLabel
            | otherwise =
                let maxBaseLen :: Int
                    maxBaseLen = max 0 (maxDocumentTitleLength - Txt.length copySuffix)
                in  Txt.take maxDocumentTitleLength (Txt.take maxBaseLen baseText <> copySuffix)
    in  fromRight emptyDocumentTitle (mkDocumentTitle candidate)

-- | 既存 'Document' から文書複製用の検証済み 'CreateDocumentRequest' を構築する。
-- 本文・形式・フォルダ・タグを引き継ぎ、複製タイトルを付与し、
-- M51 仕様どおり複製直後のピン留め状態は既定で @isPinned = False@ とする。
buildDuplicateDocumentRequest ::
       Text
    -> Text
    -> Document
    -> Either ValidationError CreateDocumentRequest
buildDuplicateDocumentRequest untitledCopyLabel copySuffix sourceDoc = do
    validBody <- validateDocumentBody sourceDoc.body
    Right CreateDocumentRequest
        { title         = buildDuplicateTitle untitledCopyLabel copySuffix sourceDoc.title
        , body          = validBody
        , format        = sourceDoc.format
        , folder        = sourceDoc.folder
        , tags          = sourceDoc.tags
        , isPinned      = False
        , revisionNote  = Nothing
        , snapshotLabel = Nothing
        }

-- Wasm ビルド時は不要な Show 辞書生成を省略してバイナリ肥大化を抑え、ネイティブテスト (shouldBe) のみ維持する。
#ifndef WASM
deriving instance Show FolderSelection
deriving instance Show FolderTreeNode
deriving instance Show FolderTreeRow
#endif
