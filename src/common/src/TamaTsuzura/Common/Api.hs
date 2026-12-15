{-# LANGUAGE DuplicateRecordFields #-}

-- | Web API の共通 DTO・クエリ・エラー表現を再エクスポートするファサードモジュール。
-- 実体は責務別のサブモジュール ('TamaTsuzura.Common.Api.*') へ分割配置されている。
module TamaTsuzura.Common.Api
    ( -- * ヘルスチェック・バージョン情報・一覧クエリ
      HealthStatus(..)
    , healthOk
    , SystemVersionInfo(..)
    , emptySystemVersionInfo
    , DocumentStatusFilter(..)
    , defaultDocumentStatusFilter
    , parseDocumentStatusFilter
    , matchesDocumentStatus
    , DocumentSortOrder(..)
    , defaultDocumentSortOrder
    , parseDocumentSortOrder
    , FolderFilter(..)
    , TagFilterMode(..)
    , defaultTagFilterMode
    , parseTagFilterMode
    , TagFilter(..)
    , matchesTagFilter
    , SearchQuery
    , mkSearchQuery
    , ListLimit
    , mkListLimit
    , defaultListLimitValue
    , listLimitValue
    , ListOffset
    , mkListOffset
    , defaultListOffsetValue
    , listOffsetValue
    , DocumentListQuery(..)
    , defaultDocumentListQuery
      -- * 文書 CRUD リクエスト / レスポンス DTO
    , CreateDocumentRequest(..)
    , defaultCreateDocumentRequest
    , validateCreateDocumentRequest
    , UpdateDocumentRequest(..)
    , validateUpdateDocumentRequest
    , UpdateDocumentPinRequest(..)
    , DocumentListResponse(..)
    , mkDocumentListResponse
    , TagCountEntry(..)
    , TagListResponse(..)
    , emptyTagListResponse
    , mkSimpleTagListResponse
    , FolderCountEntry(..)
    , FolderListResponse(..)
    , emptyFolderListResponse
    , mkSimpleFolderListResponse
      -- * 文書一括操作・フォルダ／タグ管理 DTO (M66)
    , DocumentBatchAction(..)
    , DocumentBatchRequest(..)
    , validateDocumentBatchRequest
    , DocumentBatchResponse(..)
    , batchAffectedCount
    , RenameFolderRequest(..)
    , validateRenameFolderRequest
    , FolderDeleteMode(..)
    , parseFolderDeleteMode
    , DeleteFolderRequest(..)
    , FolderMutationResponse(..)
    , RenameTagRequest(..)
    , validateRenameTagRequest
    , TagMutationResponse(..)
      -- * 共通エラーレスポンス
    , ApiErrorCode(..)
    , parseApiErrorCode
    , ApiError(..)
    , validationErrorToApiError
      -- re-export
    , isDescendantFolderPath
    ) where

import           TamaTsuzura.Common.Api.Documents
    ( CreateDocumentRequest(..)
    , DocumentListResponse(..)
    , FolderCountEntry(..)
    , FolderListResponse(..)
    , TagCountEntry(..)
    , TagListResponse(..)
    , UpdateDocumentPinRequest(..)
    , UpdateDocumentRequest(..)
    , defaultCreateDocumentRequest
    , emptyFolderListResponse
    , emptyTagListResponse
    , mkDocumentListResponse
    , mkSimpleFolderListResponse
    , mkSimpleTagListResponse
    , validateCreateDocumentRequest
    , validateUpdateDocumentRequest
    )
import           TamaTsuzura.Common.Api.Error
    ( ApiError(..)
    , ApiErrorCode(..)
    , parseApiErrorCode
    , validationErrorToApiError
    )
import           TamaTsuzura.Common.Api.Organize
    ( DeleteFolderRequest(..)
    , DocumentBatchAction(..)
    , DocumentBatchRequest(..)
    , DocumentBatchResponse(..)
    , FolderDeleteMode(..)
    , FolderMutationResponse(..)
    , RenameFolderRequest(..)
    , RenameTagRequest(..)
    , TagMutationResponse(..)
    , batchAffectedCount
    , parseFolderDeleteMode
    , validateDocumentBatchRequest
    , validateRenameFolderRequest
    , validateRenameTagRequest
    )
import           TamaTsuzura.Common.Api.Query
    ( DocumentListQuery(..)
    , DocumentSortOrder(..)
    , DocumentStatusFilter(..)
    , FolderFilter(..)
    , HealthStatus(..)
    , ListLimit
    , ListOffset
    , SearchQuery
    , SystemVersionInfo(..)
    , TagFilter(..)
    , TagFilterMode(..)
    , defaultDocumentListQuery
    , defaultDocumentSortOrder
    , defaultDocumentStatusFilter
    , defaultListLimitValue
    , defaultListOffsetValue
    , defaultTagFilterMode
    , emptySystemVersionInfo
    , healthOk
    , listLimitValue
    , listOffsetValue
    , matchesDocumentStatus
    , matchesTagFilter
    , mkListLimit
    , mkListOffset
    , mkSearchQuery
    , parseDocumentSortOrder
    , parseDocumentStatusFilter
    , parseTagFilterMode
    )
import           TamaTsuzura.Common.Document      (isDescendantFolderPath)
