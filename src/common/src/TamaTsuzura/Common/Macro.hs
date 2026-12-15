-- | キーボードマクロのデータモデル、複数スロット管理、JSON 互換コーデック、
-- 厳格バリデーションおよび 3-way マージを再エクスポートするファサードモジュール。
-- 実体は 'TamaTsuzura.Common.Macro.Types' および 'TamaTsuzura.Common.Macro.Store' へ分割配置されている。
module TamaTsuzura.Common.Macro
    ( -- * 上限定数・既定スロット識別子
      maxMacroSlots
    , maxMacroSteps
    , maxMacroTextChars
    , maxMacroRepeatCount
    , maxMacroNameLength
    , quickSlotId
      -- * コアドメイン型
    , MacroSlotId(..)
    , isValidMacroSlotId
    , MacroSearchSnapshot(..)
    , MacroMarkdownAction(..)
    , MacroStep(..)
    , MacroSlot(..)
    , MacroStore(..)
      -- * 既定値・サニタイズ・スロット管理純粋操作
    , defaultMacroStore
    , clampMacroRepeatCount
    , sanitizeMacroSlotName
    , sanitizeMacroSteps
    , sanitizeMacroStore
    , validateMacroStore
    , mergeMacroStore
    , findMacroSlot
    , getActiveMacroSlot
    , setActiveMacroSlot
    , upsertRecordedMacro
    , saveMacroAsNewSlot
    , duplicateMacroSlot
    , renameMacroSlot
    , deleteMacroSlot
    , deleteMacroStepAt
    , moveMacroStep
    , updateLastRepeatPrefs
    , summarizeMacroStep
      -- * 寛容 JSON 互換コーデック (IndexedDB / 旧形式インポート向け)
    , encodeMacroStoreValue
    , parseMacroStoreValue
    ) where

import           TamaTsuzura.Common.Macro.Store
    ( clampMacroRepeatCount
    , defaultMacroStore
    , deleteMacroSlot
    , deleteMacroStepAt
    , duplicateMacroSlot
    , encodeMacroStoreValue
    , findMacroSlot
    , getActiveMacroSlot
    , mergeMacroStore
    , moveMacroStep
    , parseMacroStoreValue
    , renameMacroSlot
    , sanitizeMacroSlotName
    , sanitizeMacroSteps
    , sanitizeMacroStore
    , saveMacroAsNewSlot
    , setActiveMacroSlot
    , summarizeMacroStep
    , updateLastRepeatPrefs
    , upsertRecordedMacro
    , validateMacroStore
    )
import           TamaTsuzura.Common.Macro.Types
    ( MacroMarkdownAction(..)
    , MacroSearchSnapshot(..)
    , MacroSlot(..)
    , MacroSlotId(..)
    , MacroStep(..)
    , MacroStore(..)
    , isValidMacroSlotId
    , maxMacroNameLength
    , maxMacroRepeatCount
    , maxMacroSlots
    , maxMacroSteps
    , maxMacroTextChars
    , quickSlotId
    )
