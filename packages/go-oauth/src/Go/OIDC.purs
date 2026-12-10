-- | OpenID Connect (`github.com/coreos/go-oidc`): discovery, and verifying ID tokens against the
-- | provider's keys.
-- |
-- | DRAFT API: the names and types here are still being designed.
module Go.OIDC
  ( Provider
  , Issuer(..)
  , Nonce(..)
  , OIDCError(..)
  , discover
  , client
  , VerifiedIDToken
  , idTokenClaims
  , verifyIDToken
  ) where

import Prelude

import Data.Either (Either(..))
import Data.Maybe (Maybe(..))
import Data.Newtype (class Newtype)
import Effect (Effect)
import Foreign (MultipleErrors)
import Go.IO (IO)
import Go.IO.Context (Context)
import Go.IO.Internal (IO(..))
import Go.OAuth2 (Client, ClientId(..), ClientSecret, IDToken(..), Scope)
import Yoga.JSON (class ReadForeign, readJSON)

-- | A provider found by discovery: its endpoints and its keys.
foreign import data Provider :: Type

instance Show Provider where
  show _ = "<Provider>"

newtype Issuer = Issuer String

derive instance Newtype Issuer _
derive newtype instance Eq Issuer
derive newtype instance Show Issuer

-- | The `nonce` sent with the login, to check in the ID token.
newtype Nonce = Nonce String

derive instance Newtype Nonce _

data OIDCError
  = DiscoveryFailed String
  | InvalidIDToken String
  | ClaimsDoNotDecode MultipleErrors

derive instance Eq OIDCError

instance Show OIDCError where
  show = case _ of
    DiscoveryFailed why -> "(DiscoveryFailed " <> show why <> ")"
    InvalidIDToken why -> "(InvalidIDToken " <> show why <> ")"
    ClaimsDoNotDecode errors -> "(ClaimsDoNotDecode " <> show errors <> ")"

-- | Reads the issuer's `/.well-known/openid-configuration`.
discover :: Context -> Issuer -> IO (Either OIDCError Provider)
discover context (Issuer issuer) = IO (discoverImpl (Left <<< DiscoveryFailed) Right context issuer)

foreign import discoverImpl :: forall r. (String -> r) -> (Provider -> r) -> Context -> String -> Effect r

-- | An OAuth 2.0 client for the provider, with its endpoints from discovery. Ask for the `openid`
-- | scope to get an ID token.
client :: Provider -> { clientId :: ClientId, clientSecret :: ClientSecret, redirectURL :: String, scopes :: Array Scope } -> Client
client provider { clientId, clientSecret, redirectURL, scopes } =
  { clientId
  , clientSecret
  , authorizationEndpoint: authorizationEndpointImpl provider
  , tokenEndpoint: tokenEndpointImpl provider
  , redirectURL
  , scopes
  }

foreign import authorizationEndpointImpl :: Provider -> String
foreign import tokenEndpointImpl :: Provider -> String

-- | Claims of an ID token that checked out. Only `verifyIDToken` makes them.
newtype VerifiedIDToken claims = VerifiedIDToken claims

idTokenClaims :: forall claims. VerifiedIDToken claims -> claims
idTokenClaims (VerifiedIDToken claims) = claims

-- | Checks the ID token's signature with the provider's keys, its issuer, that it was issued to
-- | this client, its expiry and the nonce, and reads its claims.
verifyIDToken
  :: forall @claims
   . ReadForeign claims
  => Context
  -> Provider
  -> ClientId
  -> Maybe Nonce
  -> IDToken
  -> IO (Either OIDCError (VerifiedIDToken claims))
verifyIDToken context provider (ClientId clientId) nonce (IDToken token) =
  IO (verifyIDTokenImpl (Left <<< InvalidIDToken) decoded context provider clientId nonceText token)
  where
  nonceText = case nonce of
    Just (Nonce text) -> text
    Nothing -> ""
  decoded json = case readJSON json of
    Right claims -> Right (VerifiedIDToken claims)
    Left errors -> Left (ClaimsDoNotDecode errors)

foreign import verifyIDTokenImpl
  :: forall r. (String -> r) -> (String -> r) -> Context -> Provider -> String -> String -> String -> Effect r
