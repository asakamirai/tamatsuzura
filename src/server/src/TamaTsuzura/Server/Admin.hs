module TamaTsuzura.Server.Admin
    ( -- * 管理 CLI コマンド型 (re-export)
      PasswordInputSource(..)
    , AdminCommand(..)
    , AdminOptions(..)
      -- * CLI 引数パース・実行 (re-export)
    , parseAdminArgs
    , adminUsageText
    , runAdminCommand
    , runAdminCommandWithPrefix
    ) where

import           TamaTsuzura.Server.Admin.Cli
    ( AdminCommand(..)
    , AdminOptions(..)
    , PasswordInputSource(..)
    , adminUsageText
    , parseAdminArgs
    )
import           TamaTsuzura.Server.Admin.Handlers
    ( runAdminCommand
    , runAdminCommandWithPrefix
    )
