module Go.Compress.Level
  ( Level(..)
  , levelNumber
  ) where

import Prelude

-- | How hard to compress, Go's `compress/flate` levels. `Level n` is clamped to 1 (fastest) to 9
-- | (smallest).
data Level
  = DefaultCompression
  | BestSpeed
  | BestCompression
  | NoCompression
  | HuffmanOnly
  | Level Int

derive instance Eq Level

instance Show Level where
  show = case _ of
    DefaultCompression -> "DefaultCompression"
    BestSpeed -> "BestSpeed"
    BestCompression -> "BestCompression"
    NoCompression -> "NoCompression"
    HuffmanOnly -> "HuffmanOnly"
    Level n -> "(Level " <> show n <> ")"

-- | The number Go's `NewWriterLevel` takes.
levelNumber :: Level -> Int
levelNumber = case _ of
  DefaultCompression -> -1
  BestSpeed -> 1
  BestCompression -> 9
  NoCompression -> 0
  HuffmanOnly -> -2
  Level n -> clamp 1 9 n
