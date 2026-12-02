-- | A mutable string builder: Go's `strings.Builder`, for strings as googoo keeps them. Appending
-- | costs what it costs in Go, so building a long string in pieces takes time in proportion to its
-- | length, wherever the pieces come from.
-- |
-- | What it builds is what `<>` would make of the pieces, also where one piece ends in the first
-- | half of a surrogate pair and the next starts with the second.
module Go.Strings.Builder
  ( Builder
  , new
  , newWithCapacity
  , append
  , appendChar
  , appendInt
  , length
  , toString
  , reset
  ) where

import Prelude hiding (append)

import Effect (Effect)

foreign import data Builder :: Type

new :: Effect Builder
new = newImpl 0

-- | A builder with room for this many bytes before it grows. ASCII takes one byte a character.
newWithCapacity :: Int -> Effect Builder
newWithCapacity = newImpl

foreign import newImpl :: Int -> Effect Builder

append :: String -> Builder -> Effect Unit
append = appendImpl

foreign import appendImpl :: String -> Builder -> Effect Unit

appendChar :: Char -> Builder -> Effect Unit
appendChar = appendCharImpl

foreign import appendCharImpl :: Char -> Builder -> Effect Unit

-- | Appends the number as `show` writes it.
appendInt :: Int -> Builder -> Effect Unit
appendInt = appendIntImpl

foreign import appendIntImpl :: Int -> Builder -> Effect Unit

-- | The length of what was built so far in UTF-16 code units, as `Data.String.CodeUnits.length`
-- | counts it.
length :: Builder -> Effect Int
length = lengthImpl

foreign import lengthImpl :: Builder -> Effect Int

-- | What was built so far. It doesn't copy, and later appends leave it as it is.
toString :: Builder -> Effect String
toString = toStringImpl

foreign import toStringImpl :: Builder -> Effect String

-- | Starts over, empty. Strings it gave out stay as they are.
reset :: Builder -> Effect Unit
reset = resetImpl

foreign import resetImpl :: Builder -> Effect Unit
