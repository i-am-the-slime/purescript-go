-- | Signing keys of any of the supported kinds, read from and written to PEM.
-- |
-- | DRAFT API: the names and types here are still being designed.
module Go.Crypto.Key
  ( PrivateKey(..)
  , PublicKey(..)
  , KeyError(..)
  , publicKey
  , parsePrivateKeyPEM
  , parsePublicKeyPEM
  , privateKeyPEM
  , publicKeyPEM
  ) where

import Prelude

import Data.Either (Either(..))
import Go.Crypto.ECDSA as ECDSA
import Go.Crypto.Ed25519 as Ed25519
import Go.Crypto.RSA as RSA

data PrivateKey
  = Ed25519Private Ed25519.PrivateKey
  | ECDSAPrivate ECDSA.PrivateKey
  | RSAPrivate RSA.PrivateKey

instance Show PrivateKey where
  show = case _ of
    Ed25519Private key -> show key
    ECDSAPrivate key -> show key
    RSAPrivate key -> show key

data PublicKey
  = Ed25519Public Ed25519.PublicKey
  | ECDSAPublic ECDSA.PublicKey
  | RSAPublic RSA.PublicKey

instance Show PublicKey where
  show = case _ of
    Ed25519Public key -> show key
    ECDSAPublic key -> show key
    RSAPublic key -> show key

data KeyError
  = NotPEM
  | UnsupportedKey String
  | MalformedKey String

derive instance Eq KeyError

instance Show KeyError where
  show = case _ of
    NotPEM -> "NotPEM"
    UnsupportedKey what -> "(UnsupportedKey " <> show what <> ")"
    MalformedKey why -> "(MalformedKey " <> show why <> ")"

publicKey :: PrivateKey -> PublicKey
publicKey = case _ of
  Ed25519Private key -> Ed25519Public (Ed25519.publicKey key)
  ECDSAPrivate key -> ECDSAPublic (ECDSA.publicKey key)
  RSAPrivate key -> RSAPublic (RSA.publicKey key)

-- | The first private key of a PEM text: PKCS #8, PKCS #1 (RSA) or SEC 1 (EC). Ed25519, P-256
-- | ECDSA and RSA of at least 2048 bits are supported.
parsePrivateKeyPEM :: String -> Either KeyError PrivateKey
parsePrivateKeyPEM text =
  parsePrivateKeyPEMImpl (Left NotPEM) (Left <<< UnsupportedKey) (Left <<< MalformedKey)
    (Right <<< Ed25519Private) (Right <<< ECDSAPrivate) (Right <<< RSAPrivate) text

foreign import parsePrivateKeyPEMImpl
  :: forall r
   . r
  -> (String -> r)
  -> (String -> r)
  -> (Ed25519.PrivateKey -> r)
  -> (ECDSA.PrivateKey -> r)
  -> (RSA.PrivateKey -> r)
  -> String
  -> r

-- | The first public key of a PEM text: PKIX, PKCS #1 (RSA), or the key of a certificate.
parsePublicKeyPEM :: String -> Either KeyError PublicKey
parsePublicKeyPEM text =
  parsePublicKeyPEMImpl (Left NotPEM) (Left <<< UnsupportedKey) (Left <<< MalformedKey)
    (Right <<< Ed25519Public) (Right <<< ECDSAPublic) (Right <<< RSAPublic) text

foreign import parsePublicKeyPEMImpl
  :: forall r
   . r
  -> (String -> r)
  -> (String -> r)
  -> (Ed25519.PublicKey -> r)
  -> (ECDSA.PublicKey -> r)
  -> (RSA.PublicKey -> r)
  -> String
  -> r

-- | PKCS #8, `-----BEGIN PRIVATE KEY-----`. Store it as a secret.
privateKeyPEM :: PrivateKey -> String
privateKeyPEM = case _ of
  Ed25519Private key -> ed25519PrivatePEMImpl key
  ECDSAPrivate key -> eCDSAPrivatePEMImpl key
  RSAPrivate key -> rSAPrivatePEMImpl key

-- | PKIX, `-----BEGIN PUBLIC KEY-----`.
publicKeyPEM :: PublicKey -> String
publicKeyPEM = case _ of
  Ed25519Public key -> ed25519PublicPEMImpl key
  ECDSAPublic key -> eCDSAPublicPEMImpl key
  RSAPublic key -> rSAPublicPEMImpl key

foreign import ed25519PrivatePEMImpl :: Ed25519.PrivateKey -> String
foreign import eCDSAPrivatePEMImpl :: ECDSA.PrivateKey -> String
foreign import rSAPrivatePEMImpl :: RSA.PrivateKey -> String
foreign import ed25519PublicPEMImpl :: Ed25519.PublicKey -> String
foreign import eCDSAPublicPEMImpl :: ECDSA.PublicKey -> String
foreign import rSAPublicPEMImpl :: RSA.PublicKey -> String
