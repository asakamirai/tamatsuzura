{-# LANGUAGE DuplicateRecordFields #-}

-- | ユーザー設定・カーソル位置同期の DTO、検証、正規化および 3-way マージを再エクスポートするファサードモジュール。
-- 実体は 'TamaTsuzura.Common.Preferences.Types' および 'TamaTsuzura.Common.Preferences.Validation' へ分割配置されている。
module TamaTsuzura.Common.Preferences
    ( -- * 同期対象表示設定型 (端末共通 12 項目)
      SyncedDisplaySettings(..)
    , defaultSyncedDisplaySettings
      -- * ユーザー設定同期 DTO
    , SavedSearch(..)
    , UserPreferencesPayload(..)
    , emptyUserPreferencesPayload
    , UserPreferencesResponse(..)
    , UpdateUserPreferencesRequest(..)
      -- * 文書別カーソル位置同期 DTO
    , SyncedCursorPosition(..)
    , CursorPositionsResponse(..)
    , BatchUpsertCursorsRequest(..)
    , BatchUpsertCursorsResponse(..)
      -- * 上限・境界定数
    , maxUserPreferencesBytes
    , maxEnabledExtensionsCount
    , maxExtensionIdLength
    , maxExtensionParamCommands
    , maxExtensionParamsPerCommand
    , maxExtensionParamKeyLength
    , maxExtensionParamValueLength
    , maxCustomShortcutsCount
    , maxShortcutTargetLength
    , maxShortcutChordLength
    , maxMacroSlotsCount
    , maxWritingGoalsCount
    , maxSavedSearchesCount
    , maxSavedSearchIdLength
    , maxSavedSearchNameLength
    , maxQuickBarCommandsCount
    , maxSaveHookCommandsCount
    , minWritingGoalValue
    , maxWritingGoalValue
    , maxCursorSyncBatchSize
    , maxStoredUserCursors
    , maxCursorOffsetValue
    , maxScrollTopValue
      -- * 純粋バリデーション・正規化・3-way マージ
    , encodeUserPreferencesCanonicalText
    , validateUserPreferencesPayloadV
    , validateUserPreferencesPayload
    , validateUpdateUserPreferencesRequestV
    , validateUpdateUserPreferencesRequest
    , validateBatchUpsertCursorsRequestV
    , validateBatchUpsertCursorsRequest
    , mergeSyncedDisplaySettings
    , mergeUserPreferencesPayload
      -- re-export
    , ThemeMode(..)
    , EditorFontSize(..)
    , EditorFontFamily(..)
    , EditorLineHeight(..)
    , EditorContentWidth(..)
    , PreviewWritingDirection(..)
    , UiLocale(..)
    , MacroStore(..)
    ) where

import           TamaTsuzura.Common.Display
    ( EditorContentWidth(..)
    , EditorFontFamily(..)
    , EditorFontSize(..)
    , EditorLineHeight(..)
    , PreviewWritingDirection(..)
    , ThemeMode(..)
    , UiLocale(..)
    )
import           TamaTsuzura.Common.ExtensionKey
    ( maxExtensionIdLength
    , maxExtensionParamKeyLength
    , maxExtensionParamValueLength
    , maxExtensionParamsPerCommand
    )
import           TamaTsuzura.Common.Macro                  (MacroStore(..))
import           TamaTsuzura.Common.Preferences.Types
    ( BatchUpsertCursorsRequest(..)
    , BatchUpsertCursorsResponse(..)
    , CursorPositionsResponse(..)
    , SavedSearch(..)
    , SyncedCursorPosition(..)
    , SyncedDisplaySettings(..)
    , UpdateUserPreferencesRequest(..)
    , UserPreferencesPayload(..)
    , UserPreferencesResponse(..)
    , defaultSyncedDisplaySettings
    , emptyUserPreferencesPayload
    )
import           TamaTsuzura.Common.Preferences.Validation
    ( encodeUserPreferencesCanonicalText
    , maxCursorOffsetValue
    , maxCursorSyncBatchSize
    , maxCustomShortcutsCount
    , maxEnabledExtensionsCount
    , maxExtensionParamCommands
    , maxMacroSlotsCount
    , maxQuickBarCommandsCount
    , maxSaveHookCommandsCount
    , maxSavedSearchIdLength
    , maxSavedSearchNameLength
    , maxSavedSearchesCount
    , maxScrollTopValue
    , maxShortcutChordLength
    , maxShortcutTargetLength
    , maxStoredUserCursors
    , maxUserPreferencesBytes
    , maxWritingGoalValue
    , maxWritingGoalsCount
    , mergeSyncedDisplaySettings
    , mergeUserPreferencesPayload
    , minWritingGoalValue
    , validateBatchUpsertCursorsRequest
    , validateBatchUpsertCursorsRequestV
    , validateUpdateUserPreferencesRequest
    , validateUpdateUserPreferencesRequestV
    , validateUserPreferencesPayload
    , validateUserPreferencesPayloadV
    )
