-- | OpenTelemetry's rules for instrument names, checked by the compiler: an ASCII letter first,
-- | then up to 254 more of ASCII letters, digits, `_`, `.`, `-` and `/`.
-- |
-- | ```
-- | counter @"http requests" "…"
-- | -- The instrument name "http requests" has " " at position 5: after the first letter, only
-- | -- ASCII letters, digits, _ . - and / may follow.
-- | ```
module Go.OTel.Metric.Name
  ( class ValidInstrumentName
  , class InstrumentNameStart
  , class InstrumentNameRest
  , class InstrumentNameCharacter
  , class InstrumentNameLength
  ) where

import Prim.Int (class Add, class Compare)
import Prim.Ordering (GT, Ordering)
import Prim.Symbol as Symbol
import Prim.TypeError (class Fail, Beside, QuoteLabel, Text)

-- | A name OpenTelemetry accepts for an instrument.
class ValidInstrumentName (name :: Symbol)

instance Fail (Text "An instrument name can't be empty: OpenTelemetry wants an ASCII letter first.") => ValidInstrumentName ""
else instance
  ( Symbol.Cons first rest name
  , InstrumentNameStart first name
  , InstrumentNameRest rest name 2
  ) =>
  ValidInstrumentName name

-- | The first character, which must be an ASCII letter.
class InstrumentNameStart (character :: Symbol) (name :: Symbol)

instance InstrumentNameStart "a" name
else instance InstrumentNameStart "b" name
else instance InstrumentNameStart "c" name
else instance InstrumentNameStart "d" name
else instance InstrumentNameStart "e" name
else instance InstrumentNameStart "f" name
else instance InstrumentNameStart "g" name
else instance InstrumentNameStart "h" name
else instance InstrumentNameStart "i" name
else instance InstrumentNameStart "j" name
else instance InstrumentNameStart "k" name
else instance InstrumentNameStart "l" name
else instance InstrumentNameStart "m" name
else instance InstrumentNameStart "n" name
else instance InstrumentNameStart "o" name
else instance InstrumentNameStart "p" name
else instance InstrumentNameStart "q" name
else instance InstrumentNameStart "r" name
else instance InstrumentNameStart "s" name
else instance InstrumentNameStart "t" name
else instance InstrumentNameStart "u" name
else instance InstrumentNameStart "v" name
else instance InstrumentNameStart "w" name
else instance InstrumentNameStart "x" name
else instance InstrumentNameStart "y" name
else instance InstrumentNameStart "z" name
else instance InstrumentNameStart "A" name
else instance InstrumentNameStart "B" name
else instance InstrumentNameStart "C" name
else instance InstrumentNameStart "D" name
else instance InstrumentNameStart "E" name
else instance InstrumentNameStart "F" name
else instance InstrumentNameStart "G" name
else instance InstrumentNameStart "H" name
else instance InstrumentNameStart "I" name
else instance InstrumentNameStart "J" name
else instance InstrumentNameStart "K" name
else instance InstrumentNameStart "L" name
else instance InstrumentNameStart "M" name
else instance InstrumentNameStart "N" name
else instance InstrumentNameStart "O" name
else instance InstrumentNameStart "P" name
else instance InstrumentNameStart "Q" name
else instance InstrumentNameStart "R" name
else instance InstrumentNameStart "S" name
else instance InstrumentNameStart "T" name
else instance InstrumentNameStart "U" name
else instance InstrumentNameStart "V" name
else instance InstrumentNameStart "W" name
else instance InstrumentNameStart "X" name
else instance InstrumentNameStart "Y" name
else instance InstrumentNameStart "Z" name
else instance
  Fail
    ( Beside (Text "The instrument name ")
        ( Beside (QuoteLabel name)
            (Beside (Text " starts with ") (Beside (QuoteLabel character) (Text ": OpenTelemetry wants an ASCII letter first.")))
        )
    ) =>
  InstrumentNameStart character name

-- | The characters after the first, at their position, counted from 1.
class InstrumentNameRest (rest :: Symbol) (name :: Symbol) (position :: Int)

instance (Add position (-1) length, Compare length 255 ordering, InstrumentNameLength ordering length name) => InstrumentNameRest "" name position
else instance
  ( Symbol.Cons character rest remaining
  , InstrumentNameCharacter character name position
  , Add position 1 next
  , InstrumentNameRest rest name next
  ) =>
  InstrumentNameRest remaining name position

-- | A name of at most 255 characters.
class InstrumentNameLength (ordering :: Ordering) (length :: Int) (name :: Symbol)

instance
  Fail
    ( Beside (Text "The instrument name ")
        ( Beside (QuoteLabel name)
            (Text " is too long: OpenTelemetry allows 255 characters at most.")
        )
    ) =>
  InstrumentNameLength GT length name
else instance InstrumentNameLength ordering length name

-- | A character after the first: an ASCII letter, a digit, `_`, `.`, `-` or `/`.
class InstrumentNameCharacter (character :: Symbol) (name :: Symbol) (position :: Int)

instance InstrumentNameCharacter "a" name position
else instance InstrumentNameCharacter "b" name position
else instance InstrumentNameCharacter "c" name position
else instance InstrumentNameCharacter "d" name position
else instance InstrumentNameCharacter "e" name position
else instance InstrumentNameCharacter "f" name position
else instance InstrumentNameCharacter "g" name position
else instance InstrumentNameCharacter "h" name position
else instance InstrumentNameCharacter "i" name position
else instance InstrumentNameCharacter "j" name position
else instance InstrumentNameCharacter "k" name position
else instance InstrumentNameCharacter "l" name position
else instance InstrumentNameCharacter "m" name position
else instance InstrumentNameCharacter "n" name position
else instance InstrumentNameCharacter "o" name position
else instance InstrumentNameCharacter "p" name position
else instance InstrumentNameCharacter "q" name position
else instance InstrumentNameCharacter "r" name position
else instance InstrumentNameCharacter "s" name position
else instance InstrumentNameCharacter "t" name position
else instance InstrumentNameCharacter "u" name position
else instance InstrumentNameCharacter "v" name position
else instance InstrumentNameCharacter "w" name position
else instance InstrumentNameCharacter "x" name position
else instance InstrumentNameCharacter "y" name position
else instance InstrumentNameCharacter "z" name position
else instance InstrumentNameCharacter "A" name position
else instance InstrumentNameCharacter "B" name position
else instance InstrumentNameCharacter "C" name position
else instance InstrumentNameCharacter "D" name position
else instance InstrumentNameCharacter "E" name position
else instance InstrumentNameCharacter "F" name position
else instance InstrumentNameCharacter "G" name position
else instance InstrumentNameCharacter "H" name position
else instance InstrumentNameCharacter "I" name position
else instance InstrumentNameCharacter "J" name position
else instance InstrumentNameCharacter "K" name position
else instance InstrumentNameCharacter "L" name position
else instance InstrumentNameCharacter "M" name position
else instance InstrumentNameCharacter "N" name position
else instance InstrumentNameCharacter "O" name position
else instance InstrumentNameCharacter "P" name position
else instance InstrumentNameCharacter "Q" name position
else instance InstrumentNameCharacter "R" name position
else instance InstrumentNameCharacter "S" name position
else instance InstrumentNameCharacter "T" name position
else instance InstrumentNameCharacter "U" name position
else instance InstrumentNameCharacter "V" name position
else instance InstrumentNameCharacter "W" name position
else instance InstrumentNameCharacter "X" name position
else instance InstrumentNameCharacter "Y" name position
else instance InstrumentNameCharacter "Z" name position
else instance InstrumentNameCharacter "0" name position
else instance InstrumentNameCharacter "1" name position
else instance InstrumentNameCharacter "2" name position
else instance InstrumentNameCharacter "3" name position
else instance InstrumentNameCharacter "4" name position
else instance InstrumentNameCharacter "5" name position
else instance InstrumentNameCharacter "6" name position
else instance InstrumentNameCharacter "7" name position
else instance InstrumentNameCharacter "8" name position
else instance InstrumentNameCharacter "9" name position
else instance InstrumentNameCharacter "_" name position
else instance InstrumentNameCharacter "." name position
else instance InstrumentNameCharacter "-" name position
else instance InstrumentNameCharacter "/" name position
else instance
  Fail
    ( Beside (Text "The instrument name ")
        ( Beside (QuoteLabel name)
            ( Beside (Text " has ")
                (Beside (QuoteLabel character) (Text " after its first letter, where only ASCII letters, digits, _ . - and / may follow."))
            )
        )
    ) =>
  InstrumentNameCharacter character name position
