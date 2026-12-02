module Test.Go.Strings.BuilderSpec where

import Prelude

import Data.Array as Array
import Data.DateTime.Instant (diff)
import Data.Foldable (for_)
import Data.String.CodeUnits (toCharArray)
import Data.String.CodeUnits as CodeUnits
import Data.Time.Duration (Milliseconds(..))
import Effect (Effect)
import Effect.Class (class MonadEffect, liftEffect)
import Effect.Now (now)
import Go.Strings.Builder (Builder)
import Go.Strings.Builder as Builder
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (shouldEqual, shouldSatisfy)

spec :: Spec Unit
spec = describe "Go.Strings.Builder" do
  it "builds strings, characters and numbers in the order they come" do
    built <- buildFrom \builder -> do
      Builder.append "x=" builder
      Builder.appendInt 42 builder
      Builder.appendChar ',' builder
      Builder.appendInt (-7) builder
    built `shouldEqual` "x=42,-7"

  it "joins the halves of a surrogate pair as <> does" do
    fromStrings <- buildFrom \builder -> do
      Builder.append leadingHalf builder
      Builder.append trailingHalf builder
    fromChars <- buildFrom \builder -> for_ (toCharArray "𝐀") \half -> Builder.appendChar half builder
    fromStringThenChars <- buildFrom \builder -> do
      Builder.append leadingHalf builder
      for_ (toCharArray trailingHalf) \codeUnit -> Builder.appendChar codeUnit builder
    fromStrings `shouldEqual` (leadingHalf <> trailingHalf)
    fromStrings `shouldEqual` "a𝐀b"
    fromChars `shouldEqual` "𝐀"
    fromStringThenChars `shouldEqual` "a𝐀b"

  it "counts its length in UTF-16 code units, as Data.String.CodeUnits.length does" do
    builder <- Builder.new # liftEffect
    Builder.append "héllo😀" builder # liftEffect
    afterEmoji <- Builder.length builder # liftEffect
    Builder.append leadingHalf builder # liftEffect
    withLoneHalf <- Builder.length builder # liftEffect
    Builder.append trailingHalf builder # liftEffect
    withWholePair <- Builder.length builder # liftEffect
    built <- Builder.toString builder # liftEffect
    { afterEmoji, withLoneHalf, withWholePair } `shouldEqual` { afterEmoji: 7, withLoneHalf: 9, withWholePair: 11 }
    withWholePair `shouldEqual` CodeUnits.length built

  it "leaves a string it gave out as it was, whatever comes after" do
    builder <- Builder.newWithCapacity 64 # liftEffect
    Builder.append "head" builder # liftEffect
    head <- Builder.toString builder # liftEffect
    Builder.append "tail" builder # liftEffect
    Builder.append leadingHalf builder # liftEffect
    endingInLoneHalf <- Builder.toString builder # liftEffect
    Builder.append trailingHalf builder # liftEffect
    whole <- Builder.toString builder # liftEffect
    Builder.reset builder # liftEffect
    Builder.append "next" builder # liftEffect
    next <- Builder.toString builder # liftEffect
    [ head, endingInLoneHalf, whole, next ] `shouldEqual` [ "head", "headtaila\xD835", "headtaila𝐀b", "next" ]

  it "appends a million short strings" do
    built <- buildFrom (appendTimes 1_000_000 "ab")
    CodeUnits.length built `shouldEqual` 2_000_000

  it "takes eight times as long for eight times as many appends, not sixty-four" do
    few <- timeToAppend 250_000 # liftEffect
    many <- timeToAppend 2_000_000 # liftEffect
    many `shouldSatisfy` (_ < Milliseconds 24.0 `times` max few (Milliseconds 1.0))
  where
  leadingHalf = "a\xD835"
  trailingHalf = "\x00DC00b"
  times (Milliseconds factor) (Milliseconds duration) = Milliseconds (factor * duration)

buildFrom :: forall m. MonadEffect m => (Builder -> Effect Unit) -> m String
buildFrom fill = do
  builder <- Builder.new # liftEffect
  fill builder # liftEffect
  Builder.toString builder # liftEffect

appendTimes :: Int -> String -> Builder -> Effect Unit
appendTimes count piece builder = for_ (Array.range 1 count) \_ -> Builder.append piece builder

timeToAppend :: Int -> Effect Milliseconds
timeToAppend count = do
  builder <- Builder.new
  started <- now
  appendTimes count "ab" builder
  finished <- now
  pure (diff finished started)
