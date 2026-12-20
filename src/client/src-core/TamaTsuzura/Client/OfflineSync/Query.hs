{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}

-- | オフラインキャッシュ済み文書・サマリに対する純粋な絞り込み・ソート・全文検索一致情報・
-- バックリンク算出・タグ／フォルダ再集計ロジック。
module TamaTsuzura.Client.OfflineSync.Query
    ( -- * 複合フィルタ・ソート
      OfflineDocumentFilter(..)
    , sortDocumentSummaries
      -- * フルキャッシュ文書 ('CachedDocument') の絞り込み・検索・バックリンク
    , filterCachedDocuments
    , filterCachedDocumentsSorted
    , filterCachedDocumentsWithFilter
    , filterCachedDocumentsByFilter
    , computeOfflineBacklinks
    , computeOfflineSearchMatches
      -- * 軽量サマリ ('CachedDocumentSummary') の絞り込み・集計
    , filterCachedSummariesSorted
    , filterCachedSummariesWithFilter
    , filterCachedSummariesByFilter
    , maybeTagToTagFilter
    , matchesFormatFilter
    , matchesFolderFilter
    , collectCachedTagCountsByStatus
    , collectCachedTagsByStatus
    , collectCachedTagsAndFolders
    ) where

import           Data.List                                (find, sortOn)
import           Data.Map.Strict                          (Map)
import qualified Data.Map.Strict                          as Map
import           Data.Maybe                               (isNothing, mapMaybe)
import           Data.Ord                                 (Down(..))
import           Data.Set                                 (Set)
import qualified Data.Set                                 as Set
import           Data.Text                                (Text)
import qualified Data.Text                                as Txt
import           TamaTsuzura.Client.OfflineSync.SyncModel
    ( CachedDocument(..)
    , CachedDocumentSummary(..)
    )
import           TamaTsuzura.Common.Api
    ( DocumentSortOrder(..)
    , DocumentStatusFilter(..)
    , FolderFilter(..)
    , TagFilter(..)
    , TagFilterMode(..)
    , matchesDocumentStatus
    , matchesTagFilter
    )
import           TamaTsuzura.Common.Auth                  (UserId)
import           TamaTsuzura.Common.DocLink
    ( BacklinkItem(..)
    , BacklinksResponse(..)
    , ExtractedDocLink(..)
    , extractDocumentLinksWithSnippets
    , maxBacklinksPerQuery
    , normalizeDocLinkTitle
    )
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentFormat
    , DocumentId
    , DocumentSummary(..)
    , DocumentTitle
    , FolderPath
    , Tag
    , isFolderPrefixOf
    , isTrashed
    , mkTagSet
    , tagSetToList
    , toDocumentSummary
    )
import           TamaTsuzura.Common.Quantity              (nonNegativeLength)
import           TamaTsuzura.Common.Search
    ( ParsedSearchQuery(..)
    , SearchMatchInfo
    , computeSearchMatchInfo
    , matchesSearchFields
    , matchesSearchSummaryFields
    , parseSearchQueryText
    )
import           TamaTsuzura.Common.Text                  (ToText(..))

-- | 'DocumentSortOrder' に従って文書サマリ一覧を決定的に並べ替える。
-- ピン留め文書 (@isPinned == True@) はすべてのソート順において通常文書より先頭に固定される。
sortDocumentSummaries :: DocumentSortOrder -> [DocumentSummary] -> [DocumentSummary]
sortDocumentSummaries sortOrder = case sortOrder of
    SortUpdatedDesc -> sortOn (\ s -> (Down s.isPinned, Down s.updatedAt, s.id))
    SortUpdatedAsc  -> sortOn (\ s -> (Down s.isPinned, s.updatedAt, s.id))
    SortCreatedDesc -> sortOn (\ s -> (Down s.isPinned, Down s.createdAt, s.id))
    SortCreatedAsc  -> sortOn (\ s -> (Down s.isPinned, s.createdAt, s.id))
    SortTitleAsc    -> sortOn (\ s -> (Down s.isPinned, Txt.toCaseFold (toText s.title), Down s.updatedAt, s.id))
    SortTitleDesc   -> sortOn (\ s -> (Down s.isPinned, Down (Txt.toCaseFold (toText s.title)), Down s.updatedAt, s.id))
    SortDeletedDesc -> sortOn (\ s -> (Down s.isPinned, isNothing s.deletedAt, Down s.deletedAt, Down s.updatedAt, s.id))
    SortDeletedAsc  -> sortOn (\ s -> (Down s.isPinned, isNothing s.deletedAt, s.deletedAt, s.updatedAt, s.id))

-- | オフラインキャッシュ検索・絞り込み用の複合フィルタ条件。
-- サーバ側 @GET /api/documents@ と同一の 4 フィールド検索・複数タグ AND/OR・タグなし・形式・ピン留め・フォルダ条件を表現する。
data OfflineDocumentFilter = OfflineDocumentFilter
    { offlineStatus       :: !DocumentStatusFilter
      -- ^ 稼働中 / ゴミ箱 / すべて
    , offlineRawSearch    :: !Text
      -- ^ 生の検索クエリ文字列 (複数語 AND・@-term@ 除外・引用符フレーズ対応)
    , offlineTagFilter    :: !TagFilter
      -- ^ タグ絞り込み条件 (すべて / タグなし / 複数タグ AND・OR)
    , offlineFolderFilter :: !FolderFilter
      -- ^ フォルダ絞り込み条件 (すべて / ルート未分類 / 指定フォルダ)
    , offlineFormatFilter :: !(Maybe DocumentFormat)
      -- ^ 形式絞り込み条件 ('Nothing' で全形式)
    , offlinePinnedOnly   :: !Bool
      -- ^ ピン留め文書のみへ絞り込むか
    , offlineSortOrder    :: !DocumentSortOrder
      -- ^ 一覧の並び順
    } deriving (Eq)

-- | オフライン時にローカルキャッシュ済み文書から指定フィルタ条件に一致するサマリ一覧を構築する。
-- 現在ユーザー所有の文書のみを対象とし、ピン留め優先＋更新日時降順（同日時は文書 ID 昇順）で返す。
filterCachedDocuments ::
       UserId
    -> DocumentStatusFilter
    -> Text
    -> Maybe Tag
    -> Maybe FolderPath
    -> Bool
    -> [CachedDocument]
    -> [DocumentSummary]
filterCachedDocuments uid statusFilter rawSearch mTag mFolder includeSubfolders =
    filterCachedDocumentsSorted uid statusFilter rawSearch mTag mFolder includeSubfolders SortUpdatedDesc

-- | オフライン時にローカルキャッシュ済み文書から指定フィルタ条件とソート順に一致するサマリ一覧を構築する。
filterCachedDocumentsSorted ::
       UserId
    -> DocumentStatusFilter
    -> Text
    -> Maybe Tag
    -> Maybe FolderPath
    -> Bool
    -> DocumentSortOrder
    -> [CachedDocument]
    -> [DocumentSummary]
filterCachedDocumentsSorted uid statusFilter rawSearch mTag mFolder includeSubfolders =
    filterCachedDocumentsWithFilter
        uid
        statusFilter
        rawSearch
        mTag
        (maybe FolderFilterAll (`FolderFilterPath` includeSubfolders) mFolder)

-- | オフライン時にローカルキャッシュ済み文書から 'FolderFilter' (すべて・ルート未分類・指定フォルダ) と
-- ソート順に一致するサマリ一覧を構築する。
filterCachedDocumentsWithFilter ::
       UserId
    -> DocumentStatusFilter
    -> Text
    -> Maybe Tag
    -> FolderFilter
    -> DocumentSortOrder
    -> [CachedDocument]
    -> [DocumentSummary]
filterCachedDocumentsWithFilter uid statusFilter rawSearch mTag folderFilter sortOrder =
    filterCachedDocumentsByFilter
        uid
        OfflineDocumentFilter
            { offlineStatus       = statusFilter
            , offlineRawSearch    = rawSearch
            , offlineTagFilter    = maybeTagToTagFilter mTag
            , offlineFolderFilter = folderFilter
            , offlineFormatFilter = Nothing
            , offlinePinnedOnly   = False
            , offlineSortOrder    = sortOrder
            }

-- | オフライン時にローカルキャッシュ済み文書から複合条件 ('OfflineDocumentFilter') に一致するサマリ一覧を構築する。
-- オンライン検索と同一の 'parseSearchQueryText' / 'matchesSearchFields' (ASCII 小文字化・4 フィールド統一) を適用する。
filterCachedDocumentsByFilter ::
       UserId
    -> OfflineDocumentFilter
    -> [CachedDocument]
    -> [DocumentSummary]
filterCachedDocumentsByFilter uid flt cachedDocs =
    let parsedQuery :: ParsedSearchQuery
        parsedQuery = parseSearchQueryText (Txt.strip flt.offlineRawSearch)

        matched :: [DocumentSummary]
        matched =
            [ toDocumentSummary cd.document
            | cd <- cachedDocs
            , cd.ownerId == uid
            , matchesDocumentStatus flt.offlineStatus cd.document.deletedAt
            , matchesTagFilter flt.offlineTagFilter cd.document.tags
            , matchesFolderFilter flt.offlineFolderFilter cd.document.folder
            , matchesFormatFilter flt.offlineFormatFilter cd.document.format
            , not flt.offlinePinnedOnly || cd.document.isPinned
            , matchesSearchFields
                parsedQuery
                (toText cd.document.title)
                (toText cd.document.body)
                cd.document.folder
                cd.document.tags
            ]
    in  sortDocumentSummaries flt.offlineSortOrder matched

-- | オフラインキャッシュ済み文書一覧から指定対象文書へのバックリンク一覧を純粋に算出する (M67 Phase 3)。
-- ゴミ箱内の参照元文書および自己参照は除外し、サーバ SQL と同一順（更新日時降順・ID 昇順）で
-- 最大 'maxBacklinksPerQuery' 件を返す。
computeOfflineBacklinks ::
       DocumentId
    -> DocumentTitle
    -> [Document]
    -> BacklinksResponse
computeOfflineBacklinks targetDocId targetTitle docs =
    let normTargetTitle :: Text
        normTargetTitle = normalizeDocLinkTitle (toText targetTitle)

        matched :: [BacklinkItem]
        matched = mapMaybe (matchDoc normTargetTitle) docs

        ordered :: [BacklinkItem]
        ordered = take maxBacklinksPerQuery (sortOn (\ it -> (Down it.updatedAt, it.id)) matched)
    in  BacklinksResponse
            { backlinks = ordered
            , total     = nonNegativeLength ordered
            }
  where
    matchDoc :: Text -> Document -> Maybe BacklinkItem
    matchDoc normTitle doc
        | isTrashed doc || doc.id == targetDocId = Nothing
        | otherwise                              =
            let links :: [(ExtractedDocLink, Text)]
                links = extractDocumentLinksWithSnippets doc.format (toText doc.body)
            in  case find (matchesTarget normTitle . fst) links of
                    Nothing        -> Nothing
                    Just (_, snip) -> Just BacklinkItem
                        { id        = doc.id
                        , title     = doc.title
                        , folder    = doc.folder
                        , format    = doc.format
                        , updatedAt = doc.updatedAt
                        , snippet   = snip
                        }

    matchesTarget :: Text -> ExtractedDocLink -> Bool
    matchesTarget _ (LinkByDocId linkedId) =
        linkedId == targetDocId
    matchesTarget normTitle (LinkByTitle rawTitle) =
        not (Txt.null normTitle) && normalizeDocLinkTitle rawTitle == normTitle

-- | メモリ上キャッシュ済み文書 ('CachedDocument') から、検索条件に一致した文書の本文スニペット・一致件数・先頭ヒット行を算出する。
computeOfflineSearchMatches ::
       UserId
    -> OfflineDocumentFilter
    -> [CachedDocument]
    -> Map DocumentId SearchMatchInfo
computeOfflineSearchMatches uid flt cachedDocs =
    let parsedQuery :: ParsedSearchQuery
        parsedQuery = parseSearchQueryText (Txt.strip flt.offlineRawSearch)
    in  if null parsedQuery.includeTerms
            then Map.empty
            else Map.fromList
                [ (cd.document.id, info)
                | cd <- cachedDocs
                , cd.ownerId == uid
                , matchesDocumentStatus flt.offlineStatus cd.document.deletedAt
                , matchesTagFilter flt.offlineTagFilter cd.document.tags
                , matchesFolderFilter flt.offlineFolderFilter cd.document.folder
                , matchesFormatFilter flt.offlineFormatFilter cd.document.format
                , not flt.offlinePinnedOnly || cd.document.isPinned
                , matchesSearchFields
                    parsedQuery
                    (toText cd.document.title)
                    (toText cd.document.body)
                    cd.document.folder
                    cd.document.tags
                , Just info <-
                    [ computeSearchMatchInfo
                        parsedQuery
                        (toText cd.document.title)
                        (toText cd.document.body)
                        cd.document.folder
                        cd.document.tags
                    ]
                ]

-- | オフライン時に本文抜きキャッシュメタデータ一覧 ('CachedDocumentSummary') から
-- 指定フィルタ条件とソート順に一致するサマリ一覧を構築する。
filterCachedSummariesSorted ::
       UserId
    -> DocumentStatusFilter
    -> Text
    -> Maybe Tag
    -> Maybe FolderPath
    -> Bool
    -> DocumentSortOrder
    -> [CachedDocumentSummary]
    -> [DocumentSummary]
filterCachedSummariesSorted uid statusFilter rawSearch mTag mFolder includeSubfolders =
    filterCachedSummariesWithFilter
        uid
        statusFilter
        rawSearch
        mTag
        (maybe FolderFilterAll (`FolderFilterPath` includeSubfolders) mFolder)

-- | オフライン時に本文抜きキャッシュメタデータ一覧 ('CachedDocumentSummary') から
-- 'FolderFilter' (すべて・ルート未分類・指定フォルダ) とソート順に一致するサマリ一覧を構築する。
filterCachedSummariesWithFilter ::
       UserId
    -> DocumentStatusFilter
    -> Text
    -> Maybe Tag
    -> FolderFilter
    -> DocumentSortOrder
    -> [CachedDocumentSummary]
    -> [DocumentSummary]
filterCachedSummariesWithFilter uid statusFilter rawSearch mTag folderFilter sortOrder =
    filterCachedSummariesByFilter
        uid
        OfflineDocumentFilter
            { offlineStatus       = statusFilter
            , offlineRawSearch    = rawSearch
            , offlineTagFilter    = maybeTagToTagFilter mTag
            , offlineFolderFilter = folderFilter
            , offlineFormatFilter = Nothing
            , offlinePinnedOnly   = False
            , offlineSortOrder    = sortOrder
            }

-- | オフライン時に本文抜きキャッシュメタデータ一覧 ('CachedDocumentSummary') から
-- 複合条件 ('OfflineDocumentFilter') に一致するサマリ一覧を構築する。
filterCachedSummariesByFilter ::
       UserId
    -> OfflineDocumentFilter
    -> [CachedDocumentSummary]
    -> [DocumentSummary]
filterCachedSummariesByFilter uid flt summaries =
    let parsedQuery :: ParsedSearchQuery
        parsedQuery = parseSearchQueryText (Txt.strip flt.offlineRawSearch)

        matched :: [DocumentSummary]
        matched =
            [ cs.summary
            | cs <- summaries
            , cs.ownerId == uid
            , matchesDocumentStatus flt.offlineStatus cs.summary.deletedAt
            , matchesTagFilter flt.offlineTagFilter cs.summary.tags
            , matchesFolderFilter flt.offlineFolderFilter cs.summary.folder
            , matchesFormatFilter flt.offlineFormatFilter cs.summary.format
            , not flt.offlinePinnedOnly || cs.summary.isPinned
            , matchesSearchSummaryFields
                parsedQuery
                (toText cs.summary.title)
                cs.summary.folder
                cs.summary.tags
            ]
    in  sortDocumentSummaries flt.offlineSortOrder matched

-- | 単一タグ指定 ('Maybe Tag') を 'TagFilter' へ変換する。
maybeTagToTagFilter :: Maybe Tag -> TagFilter
maybeTagToTagFilter Nothing  = TagFilterAll
maybeTagToTagFilter (Just t) =
    either (const TagFilterAll) (`TagFilterTags` TagModeAnd) (mkTagSet [t])

-- | 文書形式フィルタ条件 ('Maybe DocumentFormat') に一致するか判定する。
matchesFormatFilter :: Maybe DocumentFormat -> DocumentFormat -> Bool
matchesFormatFilter Nothing       _   = True
matchesFormatFilter (Just target) fmt = target == fmt

-- | フォルダフィルタ条件 ('FolderFilter') に一致するか判定する。
matchesFolderFilter :: FolderFilter -> Maybe FolderPath -> Bool
matchesFolderFilter FolderFilterAll  _        = True
matchesFolderFilter FolderFilterRoot mDocFold = isNothing mDocFold
matchesFolderFilter (FolderFilterPath targetFolder includeSubfolders) mDocFold =
    case mDocFold of
        Nothing        -> False
        Just docFolder ->
            if includeSubfolders
                then isFolderPrefixOf targetFolder docFolder
                else docFolder == targetFolder

-- | キャッシュ済み文書の軽量メタデータ一覧から、指定ステータス文書が保有する
-- タグごとの所属文書件数マップを再集計する (オフライン起動・ゴミ箱タブ切替時の件数表示用)。
collectCachedTagCountsByStatus ::
       UserId
    -> DocumentStatusFilter
    -> Map DocumentId CachedDocumentSummary
    -> Map Tag Int
collectCachedTagCountsByStatus uid statusFilter summariesMap =
    let matchedSummaries :: [DocumentSummary]
        matchedSummaries =
            [ cs.summary
            | cs <- Map.elems summariesMap
            , cs.ownerId == uid
            , matchesDocumentStatus statusFilter cs.summary.deletedAt
            ]

        addSummaryTags :: Map Tag Int -> DocumentSummary -> Map Tag Int
        addSummaryTags acc s =
            foldl' (\ m tg -> Map.insertWith (+) tg 1 m) acc (tagSetToList s.tags)
    in  foldl' addSummaryTags Map.empty matchedSummaries

-- | キャッシュ済み文書の軽量メタデータ一覧から、指定ステータス文書が保有する一意・ソート済みの
-- タグ一覧を再集計する (オフライン起動・ゴミ箱タブ切替時のフィルタ補完用)。
collectCachedTagsByStatus ::
       UserId
    -> DocumentStatusFilter
    -> Map DocumentId CachedDocumentSummary
    -> [Tag]
collectCachedTagsByStatus uid statusFilter summariesMap =
    sortOn toText (Map.keys (collectCachedTagCountsByStatus uid statusFilter summariesMap))

-- | キャッシュ済み文書の軽量メタデータ一覧から、稼働中文書が保有する一意・ソート済みの
-- タグ一覧およびフォルダ一覧を再集計する (オフライン起動・オフライン保存時のフィルタ補完用)。
collectCachedTagsAndFolders ::
       UserId
    -> Map DocumentId CachedDocumentSummary
    -> ([Tag], [FolderPath])
collectCachedTagsAndFolders uid summariesMap =
    let activeSummaries :: [DocumentSummary]
        activeSummaries =
            [ cs.summary
            | cs <- Map.elems summariesMap
            , cs.ownerId == uid
            , isNothing cs.summary.deletedAt
            ]

        foldersSet :: Set FolderPath
        foldersSet = foldl' (\ acc s -> maybe acc (`Set.insert` acc) s.folder) Set.empty activeSummaries
    in  (collectCachedTagsByStatus uid StatusActive summariesMap, sortOn toText (Set.toList foldersSet))
