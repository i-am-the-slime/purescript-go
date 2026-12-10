-- | JSON Web Tokens (RFC 7519) signed with JWS (RFC 7515): HS256, RS256, ES256 and EdDSA.
-- |
-- | Your claims are your own record, written and read with yoga-json. The registered claims
-- | (`exp`, `nbf`, `iat`, `aud`, `iss`) come from the options when signing and are checked by
-- | `verifyJWT`, which reads the clock itself.
-- |
-- | DRAFT API: the names and types here are still being designed.
module Go.JWT
  ( Token(..)
  , SigningKey
  , hs256
  , rs256
  , es256
  , edDSA
  , withKeyId
  , SignOptions
  , signJWT
  , Keys
  , VerificationKey(..)
  , keys
  , jwks
  , jwksWith
  , Algorithm(..)
  , VerifyOptions
  , JWTError(..)
  , Verified
  , verifiedClaims
  , verifyJWT
  ) where

import Prelude

import Data.Array as Array
import Data.Either (Either(..))
import Data.Maybe (Maybe(..))
import Data.Newtype (class Newtype, un)
import Data.Time.Duration (Minutes(..), Seconds(..), convertDuration)
import Effect (Effect)
import Effect.Exception (throw)
import Foreign (MultipleErrors)
import Go.Bytes (Bytes)
import Go.Crypto.ECDSA as ECDSA
import Go.Crypto.Ed25519 as Ed25519
import Go.Crypto.HMAC (HMACKey, revealHMACKey)
import Go.Crypto.JWK (KeyId(..))
import Go.Crypto.RSA as RSA
import Go.IO (IO)
import Go.IO.Internal (IO(..))
import Prim.Row (class Nub, class Union)
import Record as Record
import Yoga.JSON (class ReadForeign, class WriteForeign, readJSON, writeJSON)

-- | A compact JWS, `header.payload.signature`.
newtype Token = Token String

derive instance Newtype Token _
derive newtype instance Eq Token
derive newtype instance Show Token

-- | A key that signs: a shared secret for HS256, or a private key for RS256, ES256 or EdDSA. The
-- | key decides the algorithm.
foreign import data SigningKey :: Type

instance Show SigningKey where
  show _ = "<SigningKey>"

hs256 :: HMACKey -> SigningKey
hs256 key = hMACSigningKeyImpl "" (revealHMACKey key)

rs256 :: RSA.PrivateKey -> SigningKey
rs256 key = rSASigningKeyImpl "" key

es256 :: ECDSA.PrivateKey -> SigningKey
es256 key = eCDSASigningKeyImpl "" key

edDSA :: Ed25519.PrivateKey -> SigningKey
edDSA key = ed25519SigningKeyImpl "" key

-- | Names the key in the tokens' `kid` header, so that verifiers holding several keys, such as a JWK
-- | Set during a rotation, know which one to use.
withKeyId :: KeyId -> SigningKey -> SigningKey
withKeyId (KeyId kid) key = withKidImpl kid key

foreign import hMACSigningKeyImpl :: String -> Bytes -> SigningKey
foreign import rSASigningKeyImpl :: String -> RSA.PrivateKey -> SigningKey
foreign import eCDSASigningKeyImpl :: String -> ECDSA.PrivateKey -> SigningKey
foreign import ed25519SigningKeyImpl :: String -> Ed25519.PrivateKey -> SigningKey
foreign import withKidImpl :: String -> SigningKey -> SigningKey

-- | What `signJWT` adds to your claims: `exp` after `expiresIn`, `nbf` after `notBefore`, `aud`
-- | and `iss`. `iat` is always the time of signing.
type SignOptions =
  ( expiresIn :: Minutes
  , notBefore :: Minutes
  , audience :: String
  , issuer :: String
  )

defaultSignOptions :: { | SignOptions }
defaultSignOptions = { expiresIn: Minutes 0.0, notBefore: Minutes 0.0, audience: "", issuer: "" }

-- | Signs your claims, a record yoga-json writes as a JSON object.
-- |
-- | ```purescript
-- | token <- signJWT key { expiresIn: 15.0 # Minutes, audience: "api" } { sub: "u1", roles: [ "admin" ] }
-- | ```
signJWT
  :: forall options rest merged claims
   . Union options rest SignOptions
  => Union options SignOptions merged
  => Nub merged SignOptions
  => WriteForeign { | claims }
  => SigningKey
  -> { | options }
  -> { | claims }
  -> Effect Token
signJWT key given claims = do
  let options = Record.merge given defaultSignOptions :: { | SignOptions }
  let Seconds expiresIn = convertDuration options.expiresIn
  let Seconds notBefore = convertDuration options.notBefore
  token <- signImpl key (writeJSON claims) expiresIn notBefore options.audience options.issuer
  if token == "" then throw "signJWT: the claims are not a JSON object" else pure (Token token)

foreign import signImpl
  :: SigningKey
  -> String
  -> Number
  -> Number
  -> String
  -> String
  -> Effect String

-- | A key that verifies: the shared secret, or the public key of the one that signed.
data VerificationKey
  = HS256Key (Maybe KeyId) HMACKey
  | RS256Key (Maybe KeyId) RSA.PublicKey
  | ES256Key (Maybe KeyId) ECDSA.PublicKey
  | EdDSAKey (Maybe KeyId) Ed25519.PublicKey

-- | What `verifyJWT` verifies with.
foreign import data Keys :: Type

instance Show Keys where
  show _ = "<Keys>"

-- | Keys you have. A token whose header names a `kid` is verified with the keys of that id and the
-- | keys without one.
keys :: Array VerificationKey -> Keys
keys = Array.foldl add emptyKeysImpl
  where
  add collected = case _ of
    HS256Key kid key -> withHMACImpl (idText kid) (revealHMACKey key) collected
    RS256Key kid key -> withRSAImpl (idText kid) key collected
    ES256Key kid key -> withECDSAImpl (idText kid) key collected
    EdDSAKey kid key -> withEd25519Impl (idText kid) key collected
  idText = case _ of
    Just (KeyId kid) -> kid
    Nothing -> ""

-- | The public keys an identity provider publishes as a JWK Set, such as Auth0's or Google's
-- | `jwks_uri`. They are fetched when first needed and kept for an hour; a token naming a key id the
-- | set doesn't have fetches it again, at most every 30 seconds, so that rotated keys work at once.
jwks :: String -> Keys
jwks url = jwksWith { refreshEvery: Minutes 60.0, minimumRefetch: Seconds 30.0 } url

jwksWith :: { refreshEvery :: Minutes, minimumRefetch :: Seconds } -> String -> Keys
jwksWith { refreshEvery, minimumRefetch: Seconds minimumRefetch } url =
  withJWKSImpl url (un Seconds (convertDuration refreshEvery)) minimumRefetch emptyKeysImpl

foreign import emptyKeysImpl :: Keys
foreign import withHMACImpl :: String -> Bytes -> Keys -> Keys
foreign import withRSAImpl :: String -> RSA.PublicKey -> Keys -> Keys
foreign import withECDSAImpl :: String -> ECDSA.PublicKey -> Keys -> Keys
foreign import withEd25519Impl :: String -> Ed25519.PublicKey -> Keys -> Keys
foreign import withJWKSImpl :: String -> Number -> Number -> Keys -> Keys

data Algorithm = HS256 | RS256 | ES256 | EdDSA

derive instance Eq Algorithm

instance Show Algorithm where
  show = case _ of
    HS256 -> "HS256"
    RS256 -> "RS256"
    ES256 -> "ES256"
    EdDSA -> "EdDSA"

-- | What `verifyJWT` checks besides the signature and the times: the `aud` and `iss` it must have
-- | (not checked when empty), the clock skew it tolerates, and the algorithms it accepts at all.
type VerifyOptions =
  ( audience :: String
  , issuer :: String
  , leeway :: Seconds
  , algorithms :: Array Algorithm
  )

defaultVerifyOptions :: { | VerifyOptions }
defaultVerifyOptions = { audience: "", issuer: "", leeway: Seconds 30.0, algorithms: [ HS256, RS256, ES256, EdDSA ] }

data JWTError
  = Malformed String
  | AlgorithmNotAllowed String
  | UnknownKey (Maybe KeyId)
  | BadSignature
  | Expired String
  | NotYetValid String
  | IssuedInTheFuture String
  | WrongIssuer String
  | WrongAudience String
  | KeysUnavailable String
  | ClaimsDoNotDecode MultipleErrors

derive instance Eq JWTError

instance Show JWTError where
  show = case _ of
    Malformed why -> "(Malformed " <> show why <> ")"
    AlgorithmNotAllowed algorithm -> "(AlgorithmNotAllowed " <> show algorithm <> ")"
    UnknownKey kid -> "(UnknownKey " <> show kid <> ")"
    BadSignature -> "BadSignature"
    Expired at -> "(Expired " <> show at <> ")"
    NotYetValid from -> "(NotYetValid " <> show from <> ")"
    IssuedInTheFuture at -> "(IssuedInTheFuture " <> show at <> ")"
    WrongIssuer issuer -> "(WrongIssuer " <> show issuer <> ")"
    WrongAudience audience -> "(WrongAudience " <> show audience <> ")"
    KeysUnavailable why -> "(KeysUnavailable " <> show why <> ")"
    ClaimsDoNotDecode errors -> "(ClaimsDoNotDecode " <> show errors <> ")"

-- | Claims that came out of a token whose signature, times, issuer and audience checked out. Only
-- | `verifyJWT` makes them.
newtype Verified claims = Verified claims

verifiedClaims :: forall claims. Verified claims -> claims
verifiedClaims (Verified claims) = claims

-- | Verifies the token and reads its claims. It runs in `IO` because keys from a JWK Set may be
-- | fetched; keys you gave don't block.
-- |
-- | ```purescript
-- | result <- verifyJWT @{ sub :: String, roles :: Array String } verifier { audience: "api" } token
-- | ```
verifyJWT
  :: forall @claims options rest merged
   . ReadForeign claims
  => Union options rest VerifyOptions
  => Union options VerifyOptions merged
  => Nub merged VerifyOptions
  => Keys
  -> { | options }
  -> Token
  -> IO (Either JWTError (Verified claims))
verifyJWT verifier given (Token token) = IO (verifyImpl failed decoded verifier algorithms options.issuer options.audience leeway token)
  where
  options = Record.merge given defaultVerifyOptions :: { | VerifyOptions }
  algorithms = map show options.algorithms
  Seconds leeway = options.leeway
  decoded payload = case readJSON payload of
    Right claims -> Right (Verified claims)
    Left errors -> Left (ClaimsDoNotDecode errors)
  failed code detail = Left case code of
    0 -> Malformed detail
    1 -> AlgorithmNotAllowed detail
    2 -> UnknownKey (if detail == "" then Nothing else Just (KeyId detail))
    3 -> BadSignature
    4 -> Expired detail
    5 -> NotYetValid detail
    6 -> IssuedInTheFuture detail
    7 -> WrongIssuer detail
    8 -> WrongAudience detail
    _ -> KeysUnavailable detail

foreign import verifyImpl
  :: forall r
   . (Int -> String -> r)
  -> (String -> r)
  -> Keys
  -> Array String
  -> String
  -> String
  -> Number
  -> String
  -> Effect r
