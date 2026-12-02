module Test.Go.MapSpec where

import Prelude

import Data.Array (range)
import Data.Foldable (for_)
import Data.Map as Map
import Data.Maybe (Maybe(..))
import Data.String as String
import Data.Tuple.Nested ((/\))
import Effect.Ref as Ref
import Effect.Class (liftEffect)
import Go.Map (GoMap)
import Go.Map as GoMap
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (shouldEqual)

spec :: Spec Unit
spec = describe "Go.Map" do
  it "finds what was inserted and forgets what was deleted" do
    squares <- GoMap.new # liftEffect
    for_ [ 1, 2, 3 ] (\n -> GoMap.insert n (n * n) squares) # liftEffect
    GoMap.delete 2 squares # liftEffect
    two <- GoMap.lookup 2 squares # liftEffect
    three <- GoMap.lookup 3 squares # liftEffect
    hasOne <- GoMap.member 1 squares # liftEffect
    count <- GoMap.size squares # liftEffect
    { two, three, hasOne, count } `shouldEqual` { two: Nothing, three: Just 9, hasOne: true, count: 2 }

  it "overwrites a key's value" do
    names <- GoMap.new # liftEffect
    GoMap.insert "a" "first" names # liftEffect
    GoMap.insert "a" "second" names # liftEffect
    found <- GoMap.lookup "a" names # liftEffect
    found `shouldEqual` Just "second"

  it "alters a key, adding, changing and removing it" do
    tallies <- GoMap.newWithCapacity 4 # liftEffect
    for_ [ "b", "a", "b", "c", "b" ] (\word -> GoMap.alter countOneMore word tallies) # liftEffect
    GoMap.alter (const Nothing) "c" tallies # liftEffect
    counted <- GoMap.entries tallies # liftEffect
    counted `shouldEqual` [ "a" /\ 1, "b" /\ 3 ]

  it "lists keys and values sorted by key, whatever order Go keeps them in" do
    letters <- GoMap.new # liftEffect
    for_ [ 'z', 'a', 'm', 'q', 'b' ] (\letter -> GoMap.insert letter (show letter) letters) # liftEffect
    keys <- GoMap.keys letters # liftEffect
    values <- GoMap.values letters # liftEffect
    keys `shouldEqual` [ 'a', 'b', 'm', 'q', 'z' ]
    values `shouldEqual` [ "'a'", "'b'", "'m'", "'q'", "'z'" ]

  it "takes Number keys" do
    prices <- (GoMap.new :: _ (GoMap Number String)) # liftEffect
    GoMap.insert 2.5 "cheap" prices # liftEffect
    found <- GoMap.lookup 2.5 prices # liftEffect
    found `shouldEqual` Just "cheap"

  it "folds every value into a sum and every key into a count, in Go's order" do
    squares <- GoMap.new # liftEffect
    for_ (range 1 100) (\n -> GoMap.insert n (n * n) squares) # liftEffect
    total <- GoMap.foldUnordered (\sum _ square -> sum + square) 0 squares # liftEffect
    counted <- GoMap.foldUnordered (\count _ _ -> count + 1) 0 squares # liftEffect
    keySum <- GoMap.foldUnordered (\sum n _ -> sum + n) 0 squares # liftEffect
    { total, counted, keySum } `shouldEqual` { total: 338350, counted: 100, keySum: 5050 }

  it "builds another map, which comes out the same whatever order Go took" do
    letters <- GoMap.new # liftEffect
    for_ [ 'z', 'a', 'm' ] (\letter -> GoMap.insert letter (show letter) letters) # liftEffect
    folded <- GoMap.foldUnordered (\byShown letter shown -> Map.insert shown letter byShown) Map.empty letters # liftEffect
    flipped <- GoMap.new # liftEffect
    GoMap.forEachUnordered (\letter shown -> GoMap.insert shown letter flipped) letters # liftEffect
    visited <- GoMap.entries flipped # liftEffect
    Map.toUnfoldable folded `shouldEqual` [ "'a'" /\ 'a', "'m'" /\ 'm', "'z'" /\ 'z' ]
    visited `shouldEqual` [ "'a'" /\ 'a', "'m'" /\ 'm', "'z'" /\ 'z' ]

  it "visits every entry exactly once" do
    words <- GoMap.new # liftEffect
    for_ [ "one", "two", "three", "four" ] (\word -> GoMap.insert word (String.length word) words) # liftEffect
    visits <- GoMap.new # liftEffect
    GoMap.forEachUnordered (\word _ -> GoMap.alter countOneMore word visits) words # liftEffect
    visited <- GoMap.entries visits # liftEffect
    visited `shouldEqual` [ "four" /\ 1, "one" /\ 1, "three" /\ 1, "two" /\ 1 ]

  it "folds an empty map to the start and visits nothing" do
    empty <- (GoMap.new :: _ (GoMap Int Int)) # liftEffect
    total <- GoMap.foldUnordered (\sum _ value -> sum + value) 42 empty # liftEffect
    visits <- Ref.new 0 # liftEffect
    GoMap.forEachUnordered (\_ _ -> Ref.modify_ (_ + 1) visits) empty # liftEffect
    visited <- Ref.read visits # liftEffect
    { total, visited } `shouldEqual` { total: 42, visited: 0 }
  where
  countOneMore = case _ of
    Nothing -> Just 1
    Just count -> Just (count + 1)
