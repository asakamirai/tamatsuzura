{-# LANGUAGE CPP #-}

module Main
    ( main
    ) where

#ifdef WASM
import           Miso                                 (defaultEvents, startApp)
#endif
import           TamaTsuzura.Client.Api
    ( AppBasePath
    , defaultApiClientWithEtagCache
    , resolveApiBaseUrlWithAppBase
    , resolveAppBasePath
    )
import           TamaTsuzura.Client.App
    ( ClientEnv
    , defaultClientEnvWithBase
    , mkClientComponentWithInitialState
    , resolveInitialClientState
    )
import           TamaTsuzura.Client.ExtensionRegistry (bundledExtensions)
import           TamaTsuzura.Client.Ffi
    ( readConfiguredApiBaseUrl
    , readConfiguredAppBasePath
    , readDerivedAppBasePath
    , readLocationPathname
    )
import           TamaTsuzura.Client.I18n              (jaMessages)
import           TamaTsuzura.Client.View              (viewClient)

#ifdef WASM
foreign export javascript "hs_start" main :: IO ()
#endif

-- | GHC Wasm (Miso) クライアントのエントリポイント。
-- ブラウザ実行時 (Wasm) は HTML メタタグ・ES モジュール位置・現在パスから
-- 同一オリジン用アプリベースパスと API ベース URL をそれぞれ解決し、
-- 同梱拡張レジストリを注入して Miso アプリケーションをマウントする。
main :: IO ()
main = do
    rawApiBaseUrl <- readConfiguredApiBaseUrl
    rawAppBase    <- readConfiguredAppBasePath
    derivedBase   <- readDerivedAppBasePath
    locationPath  <- readLocationPathname
    let appBase :: AppBasePath
        appBase = resolveAppBasePath rawAppBase derivedBase locationPath
    apiClient <- defaultApiClientWithEtagCache (resolveApiBaseUrlWithAppBase rawApiBaseUrl appBase)
    let env :: ClientEnv
        env = defaultClientEnvWithBase
            appBase
            apiClient
            bundledExtensions
            jaMessages
    initState <- resolveInitialClientState env
#ifdef WASM
    startApp defaultEvents (mkClientComponentWithInitialState env initState viewClient)
#else
    -- ネイティブバイナリはビルド疎通・テスト専用のため DOM 起動を行わず安全に終了する
    seq (mkClientComponentWithInitialState env initState viewClient) (pure ())
#endif
