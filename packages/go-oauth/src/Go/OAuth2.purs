-- | OAuth 2.0 clients (`golang.org/x/oauth2`): the authorization code flow with PKCE, and refresh.
-- |
-- | DRAFT API: the names and types here are still being designed.
module Go.OAuth2
  ( Client
  , ClientId(..)
  , ClientSecret(..)
  , Scope(..)
  , State
  , newState
  , stateText
  , PKCEVerifier
  , newPKCEVerifier
  , AuthorizationCode(..)
  , AccessToken
  , revealAccessToken
  , RefreshToken
  , revealRefreshToken
  , refreshToken
  , IDToken(..)
  , Tokens
  , OAuthError(..)
  , authorizationURL
  , exchange
  , refresh
  ) where

import Prelude

import Data.DateTime.Instant (Instant, instant)
import Data.Either (Either(..))
import Data.Maybe (Maybe(..))
import Data.Newtype (class Newtype)
import Data.Time.Duration (Milliseconds(..))
import Effect (Effect)
import Go.Crypto.Random (revealToken, token)
import Go.IO (IO)
import Go.IO.Context (Context)
import Go.IO.Internal (IO(..))

newtype ClientId = ClientId String

derive instance Newtype ClientId _
derive newtype instance Eq ClientId
derive newtype instance Show ClientId

-- | The client's secret. It shows as `<ClientSecret>`.
newtype ClientSecret = ClientSecret String

instance Show ClientSecret where
  show _ = "<ClientSecret>"

newtype Scope = Scope String

derive instance Newtype Scope _
derive newtype instance Eq Scope
derive newtype instance Show Scope

-- | Who the app is to the authorization server, and where its endpoints are.
type Client =
  { clientId :: ClientId
  , clientSecret :: ClientSecret
  , authorizationEndpoint :: String
  , tokenEndpoint :: String
  , redirectURL :: String
  , scopes :: Array Scope
  }

-- | The random `state` of one login, to keep in the user's session and compare when they come back.
newtype State = State String

derive instance Eq State

instance Show State where
  show _ = "<State>"

newState :: Effect State
newState = State <<< revealToken <$> token 32

stateText :: State -> String
stateText (State text) = text

-- | PKCE's code verifier for one login, kept in the session until the code is exchanged.
newtype PKCEVerifier = PKCEVerifier String

instance Show PKCEVerifier where
  show _ = "<PKCEVerifier>"

newPKCEVerifier :: Effect PKCEVerifier
newPKCEVerifier = PKCEVerifier <$> newVerifierImpl

foreign import newVerifierImpl :: Effect String

-- | The `code` the user comes back with.
newtype AuthorizationCode = AuthorizationCode String

derive instance Newtype AuthorizationCode _

newtype AccessToken = AccessToken String

instance Show AccessToken where
  show _ = "<AccessToken>"

revealAccessToken :: AccessToken -> String
revealAccessToken (AccessToken text) = text

newtype RefreshToken = RefreshToken String

instance Show RefreshToken where
  show _ = "<RefreshToken>"

revealRefreshToken :: RefreshToken -> String
revealRefreshToken (RefreshToken text) = text

refreshToken :: String -> RefreshToken
refreshToken = RefreshToken

-- | An OpenID Connect ID token, for `Go.OIDC.verifyIDToken`.
newtype IDToken = IDToken String

derive instance Newtype IDToken _

type Tokens =
  { accessToken :: AccessToken
  , refreshToken :: Maybe RefreshToken
  , idToken :: Maybe IDToken
  , expiry :: Maybe Instant
  }

-- | The server's `error` code and description, such as `invalid_grant`, or a failure to reach it
-- | (an empty code).
data OAuthError = OAuthError { code :: String, description :: String }

derive instance Eq OAuthError

instance Show OAuthError where
  show (OAuthError { code, description }) = "(OAuthError " <> show code <> " " <> show description <> ")"

-- | Where to redirect the user to log in.
authorizationURL :: Client -> State -> PKCEVerifier -> String
authorizationURL client (State state) (PKCEVerifier verifier) =
  authorizationURLImpl (clientIdText client) (secretText client) client.authorizationEndpoint client.tokenEndpoint client.redirectURL (scopeTexts client) state verifier

foreign import authorizationURLImpl :: String -> String -> String -> String -> String -> Array String -> String -> String -> String

-- | Trades the code for tokens. Compare the `state` that came back with the session's first.
exchange :: Context -> Client -> AuthorizationCode -> PKCEVerifier -> IO (Either OAuthError Tokens)
exchange context client (AuthorizationCode code) (PKCEVerifier verifier) =
  IO (exchangeImpl failed received context (clientIdText client) (secretText client) client.authorizationEndpoint client.tokenEndpoint client.redirectURL (scopeTexts client) code verifier)

foreign import exchangeImpl
  :: forall r
   . (String -> String -> r)
  -> (String -> String -> String -> Number -> r)
  -> Context
  -> String
  -> String
  -> String
  -> String
  -> String
  -> Array String
  -> String
  -> String
  -> Effect r

refresh :: Context -> Client -> RefreshToken -> IO (Either OAuthError Tokens)
refresh context client (RefreshToken text) =
  IO (refreshImpl failed received context (clientIdText client) (secretText client) client.authorizationEndpoint client.tokenEndpoint client.redirectURL (scopeTexts client) text)

foreign import refreshImpl
  :: forall r
   . (String -> String -> r)
  -> (String -> String -> String -> Number -> r)
  -> Context
  -> String
  -> String
  -> String
  -> String
  -> String
  -> Array String
  -> String
  -> Effect r

failed :: String -> String -> Either OAuthError Tokens
failed code description = Left (OAuthError { code, description })

received :: String -> String -> String -> Number -> Either OAuthError Tokens
received access refreshText idToken expiry = Right
  { accessToken: AccessToken access
  , refreshToken: if refreshText == "" then Nothing else Just (RefreshToken refreshText)
  , idToken: if idToken == "" then Nothing else Just (IDToken idToken)
  , expiry: if expiry == 0.0 then Nothing else instant (Milliseconds (expiry * 1000.0))
  }

clientIdText :: Client -> String
clientIdText { clientId: ClientId text } = text

secretText :: Client -> String
secretText { clientSecret: ClientSecret text } = text

scopeTexts :: Client -> Array String
scopeTexts client = map (\(Scope text) -> text) client.scopes
