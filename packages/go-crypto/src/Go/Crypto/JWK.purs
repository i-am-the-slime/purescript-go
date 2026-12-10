-- | JSON Web Keys (RFC 7517) and JWK Sets: Ed25519 (OKP), P-256 (EC), RSA and symmetric (oct)
-- | keys, as identity providers publish them at their `jwks_uri`.
-- |
-- | DRAFT API: the names and types here are still being designed.
module Go.Crypto.JWK
  ( JWK
  , KeyId(..)
  , JWKKey(..)
  , JWKError(..)
  , parseJWK
  , parseJWKSet
  , publicJWK
  , privateJWK
  ) where

import Prelude

import Data.Either (Either(..))
import Data.Maybe (Maybe(..))
import Data.Newtype (class Newtype)
import Go.Bytes (Bytes)
import Go.Crypto.ECDSA as ECDSA
import Go.Crypto.Ed25519 as Ed25519
import Go.Crypto.HMAC (HMACKey, hmacKey)
import Go.Crypto.Key (PrivateKey(..), PublicKey(..))
import Go.Crypto.RSA as RSA

-- | A key's `kid`, which a token's header names to say which key signed it.
newtype KeyId = KeyId String

derive instance Newtype KeyId _
derive newtype instance Eq KeyId
derive newtype instance Ord KeyId
derive newtype instance Show KeyId

data JWKKey
  = PrivateJWK PrivateKey
  | PublicJWK PublicKey
  | SymmetricJWK HMACKey

instance Show JWKKey where
  show = case _ of
    PrivateJWK key -> "(PrivateJWK " <> show key <> ")"
    PublicJWK key -> "(PublicJWK " <> show key <> ")"
    SymmetricJWK key -> "(SymmetricJWK " <> show key <> ")"

type JWK = { keyId :: Maybe KeyId, algorithm :: Maybe String, key :: JWKKey }

data JWKError
  = MalformedJWK String
  | UnsupportedJWK String

derive instance Eq JWKError

instance Show JWKError where
  show = case _ of
    MalformedJWK why -> "(MalformedJWK " <> show why <> ")"
    UnsupportedJWK what -> "(UnsupportedJWK " <> show what <> ")"

parseJWK :: String -> Either JWKError JWK
parseJWK text =
  parseJWKImpl (Left <<< MalformedJWK) (Left <<< UnsupportedJWK)
    (built (PrivateJWK <<< Ed25519Private))
    (built (PublicJWK <<< Ed25519Public))
    (built (PrivateJWK <<< ECDSAPrivate))
    (built (PublicJWK <<< ECDSAPublic))
    (built (PrivateJWK <<< RSAPrivate))
    (built (PublicJWK <<< RSAPublic))
    (built (SymmetricJWK <<< hmacKey))
    text

-- | Every key of a JWK Set, each read on its own: a key of a kind this package doesn't support is a
-- | `Left` among the others, not a failure of the whole set.
parseJWKSet :: String -> Either JWKError (Array (Either JWKError JWK))
parseJWKSet text = case parseJWKSetImpl (\why -> [ Left (MalformedJWK why) ]) (Left <<< MalformedJWK) (Left <<< UnsupportedJWK)
  (built (PrivateJWK <<< Ed25519Private))
  (built (PublicJWK <<< Ed25519Public))
  (built (PrivateJWK <<< ECDSAPrivate))
  (built (PublicJWK <<< ECDSAPublic))
  (built (PrivateJWK <<< RSAPrivate))
  (built (PublicJWK <<< RSAPublic))
  (built (SymmetricJWK <<< hmacKey))
  text of
  results -> Right results

built :: forall key. (key -> JWKKey) -> String -> String -> key -> Either JWKError JWK
built toKey kid alg key = Right { keyId: optional KeyId kid, algorithm: optional identity alg, key: toKey key }
  where
  optional :: forall a. (String -> a) -> String -> Maybe a
  optional wrap text = if text == "" then Nothing else Just (wrap text)

foreign import parseJWKImpl
  :: forall r
   . (String -> r)
  -> (String -> r)
  -> (String -> String -> Ed25519.PrivateKey -> r)
  -> (String -> String -> Ed25519.PublicKey -> r)
  -> (String -> String -> ECDSA.PrivateKey -> r)
  -> (String -> String -> ECDSA.PublicKey -> r)
  -> (String -> String -> RSA.PrivateKey -> r)
  -> (String -> String -> RSA.PublicKey -> r)
  -> (String -> String -> Bytes -> r)
  -> String
  -> r

foreign import parseJWKSetImpl
  :: forall r
   . (String -> Array r)
  -> (String -> r)
  -> (String -> r)
  -> (String -> String -> Ed25519.PrivateKey -> r)
  -> (String -> String -> Ed25519.PublicKey -> r)
  -> (String -> String -> ECDSA.PrivateKey -> r)
  -> (String -> String -> ECDSA.PublicKey -> r)
  -> (String -> String -> RSA.PrivateKey -> r)
  -> (String -> String -> RSA.PublicKey -> r)
  -> (String -> String -> Bytes -> r)
  -> String
  -> Array r

-- | The public key as a JWK, to publish in a JWK Set.
publicJWK :: Maybe KeyId -> PublicKey -> String
publicJWK keyId = case _ of
  Ed25519Public key -> ed25519PublicJWKImpl kid key
  ECDSAPublic key -> eCDSAPublicJWKImpl kid key
  RSAPublic key -> rSAPublicJWKImpl kid key
  where
  kid = case keyId of
    Just (KeyId text) -> text
    Nothing -> ""

-- | The private key as a JWK. Store it as a secret.
privateJWK :: Maybe KeyId -> PrivateKey -> String
privateJWK keyId = case _ of
  Ed25519Private key -> ed25519PrivateJWKImpl kid key
  ECDSAPrivate key -> eCDSAPrivateJWKImpl kid key
  RSAPrivate key -> rSAPrivateJWKImpl kid key
  where
  kid = case keyId of
    Just (KeyId text) -> text
    Nothing -> ""

foreign import ed25519PublicJWKImpl :: String -> Ed25519.PublicKey -> String
foreign import ed25519PrivateJWKImpl :: String -> Ed25519.PrivateKey -> String
foreign import eCDSAPublicJWKImpl :: String -> ECDSA.PublicKey -> String
foreign import eCDSAPrivateJWKImpl :: String -> ECDSA.PrivateKey -> String
foreign import rSAPublicJWKImpl :: String -> RSA.PublicKey -> String
foreign import rSAPrivateJWKImpl :: String -> RSA.PrivateKey -> String
