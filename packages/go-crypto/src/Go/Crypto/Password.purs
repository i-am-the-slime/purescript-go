-- | Password hashing with argon2id (`golang.org/x/crypto/argon2`) in PHC string form. Hashes made
-- | elsewhere with bcrypt verify too.
-- |
-- | DRAFT API: the names and types here are still being designed.
module Go.Crypto.Password
  ( Password(..)
  , PasswordHash(..)
  , Mebibytes(..)
  , Cost
  , owaspCost
  , hashPassword
  , hashPasswordWith
  , WrongPassword(..)
  , verifyPassword
  ) where

import Prelude

import Data.Either (Either(..))
import Data.Newtype (class Newtype)
import Effect (Effect)
import Effect.Exception (throw)

-- | A password as the user typed it. It has no `Show` and no `Eq`, so it can't end up in a log or
-- | be compared in variable time.
newtype Password = Password String

-- | A stored hash: an argon2id PHC string, `$argon2id$v=19$m=19456,t=2,p=1$<salt>$<hash>`, or a
-- | bcrypt hash made elsewhere.
newtype PasswordHash = PasswordHash String

derive instance Newtype PasswordHash _
derive newtype instance Eq PasswordHash
derive newtype instance Show PasswordHash

newtype Mebibytes = Mebibytes Number

derive instance Newtype Mebibytes _
derive newtype instance Eq Mebibytes
derive newtype instance Show Mebibytes

-- | argon2id's cost: the memory each hash takes and how many passes it makes over it.
type Cost = { memory :: Mebibytes, iterations :: Int }

-- | OWASP's recommendation: 19 MiB and 2 iterations, one lane.
owaspCost :: Cost
owaspCost = { memory: Mebibytes 19.0, iterations: 2 }

-- | Hashes with argon2id at OWASP's cost and a fresh random salt. That takes tens of milliseconds
-- | and 19 MiB, on purpose.
hashPassword :: Password -> Effect PasswordHash
hashPassword = hashPasswordWith owaspCost

hashPasswordWith :: Cost -> Password -> Effect PasswordHash
hashPasswordWith cost (Password password) =
  PasswordHash <$> hashArgon2idImpl (kibibytes cost) cost.iterations 1 password

foreign import hashArgon2idImpl :: Int -> Int -> Int -> String -> Effect String

kibibytes :: Cost -> Int
kibibytes { memory: Mebibytes mebibytes } = intOf (mebibytes * 1024.0)
  where
  intOf number = intOfImpl number

foreign import intOfImpl :: Number -> Int

-- | The password is not the one hashed. It says nothing more, on purpose.
data WrongPassword = WrongPassword

derive instance Eq WrongPassword

instance Show WrongPassword where
  show _ = "WrongPassword"

-- | Checks the password in constant time. A stored hash that is neither argon2id nor bcrypt is
-- | a bug or a corrupt row, not a wrong password: it throws.
verifyPassword :: PasswordHash -> Password -> Effect (Either WrongPassword Unit)
verifyPassword (PasswordHash hash) (Password password) = do
  outcome <- verifyImpl password hash
  case outcome of
    1 -> pure (Right unit)
    0 -> pure (Left WrongPassword)
    _ -> throw "verifyPassword: the stored hash is neither argon2id nor bcrypt"

foreign import verifyImpl :: String -> String -> Effect Int
