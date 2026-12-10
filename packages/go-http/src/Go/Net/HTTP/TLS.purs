-- | TLS for `Go.Net.HTTP`'s servers and clients (Go's `crypto/tls`). TLS 1.2 is the minimum; Go
-- | chooses the cipher suites, all of them AEAD with forward secrecy.
-- |
-- | DRAFT API: the names and types here are still being designed.
module Go.Net.HTTP.TLS
  ( Certificate
  , TLSVersion(..)
  , certificateFromPEM
  , certificateFromFiles
  , serverTLS
  , clientTLS
  , ClientTLSOptions
  , startTLS
  , sendWithTLS
  ) where

import Prelude

import Data.Either (Either(..))
import Data.Newtype (un)
import Effect (Effect)
import Go.Error (GoError)
import Go.FilePath (FilePath(..))
import Go.IO (IO)
import Go.IO.Internal (IO(..))
import Go.Net.HTTP (Address(..), ClientRequest, ClientResponse, Handler, Server, TLSConfig, sendWithTLSImpl, startTLSImpl, answer)

-- | A certificate chain with its private key.
foreign import data Certificate :: Type

instance Show Certificate where
  show _ = "<Certificate>"

data TLSVersion = TLS12 | TLS13

derive instance Eq TLSVersion

certificateFromPEM :: { certificate :: String, key :: String } -> Either GoError Certificate
certificateFromPEM { certificate, key } = certificateFromPEMImpl Left Right certificate key

foreign import certificateFromPEMImpl :: forall r. (GoError -> r) -> (Certificate -> r) -> String -> String -> r

certificateFromFiles :: { certificate :: FilePath, key :: FilePath } -> Effect (Either GoError Certificate)
certificateFromFiles { certificate, key } = certificateFromFilesImpl Left Right (un FilePath certificate) (un FilePath key)

foreign import certificateFromFilesImpl :: forall r. (GoError -> r) -> (Certificate -> r) -> String -> String -> Effect r

-- | A server's TLS, choosing among the certificates by the name the client asks for.
serverTLS :: { certificates :: Array Certificate, minimumVersion :: TLSVersion } -> TLSConfig
serverTLS { certificates, minimumVersion } = serverConfigImpl certificates (versionNumber minimumVersion)

foreign import serverConfigImpl :: Array Certificate -> Int -> TLSConfig

-- | What a client trusts and presents: `roots` replaces the system's trusted roots when it isn't
-- | empty, and `certificates` are presented for mutual TLS.
type ClientTLSOptions = { roots :: Array String, certificates :: Array Certificate, minimumVersion :: TLSVersion }

-- | A client's TLS, or the root that didn't parse as PEM.
clientTLS :: ClientTLSOptions -> Either String TLSConfig
clientTLS { roots, certificates, minimumVersion } = clientConfigImpl Left Right roots certificates (versionNumber minimumVersion)

foreign import clientConfigImpl :: forall r. (String -> r) -> (TLSConfig -> r) -> Array String -> Array Certificate -> Int -> r

versionNumber :: TLSVersion -> Int
versionNumber = case _ of
  TLS12 -> 12
  TLS13 -> 13

-- | `Go.Net.HTTP.start` over TLS.
startTLS :: TLSConfig -> Address -> Handler -> Effect (Either GoError Server)
startTLS config (Address address) handler = startTLSImpl Left Right config address (answer handler)

-- | `Go.Net.HTTP.send` with this TLS.
sendWithTLS :: TLSConfig -> ClientRequest -> IO (Either GoError ClientResponse)
sendWithTLS config request = IO (sendWithTLSImpl Left Right config request)
