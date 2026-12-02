-- | Go's built-in `map[K]V`: a mutable hash map that you read and write in `Effect`, like a
-- | `Ref`. Inserts, lookups and deletes are Go's own, so a map that a loop fills costs what it
-- | costs in Go.
-- |
-- | Keys are the types Go can hash and order: `Int`, `String`, `Char` and `Number`. Go visits a
-- | map in random order, so `entries`, `keys` and `values` sort by key to stay deterministic.
-- | `foldUnordered` and `forEachUnordered` skip the sort and take Go's order as it comes.
module Go.Map
  ( GoMap
  , class Key
  , new
  , newWithCapacity
  , lookup
  , member
  , insert
  , delete
  , alter
  , size
  , entries
  , keys
  , values
  , foldUnordered
  , forEachUnordered
  ) where

import Prelude

import Data.Maybe (Maybe(..))
import Effect (Effect)
import Data.Tuple.Nested (type (/\), (/\))
import Effect.Uncurried (EffectFn2, EffectFn3, mkEffectFn2, mkEffectFn3)

foreign import data GoMap :: Type -> Type -> Type

type role GoMap nominal representational

-- | The key types Go can hash and order.
class Key :: Type -> Constraint
class Key k

instance Key Int
instance Key String
instance Key Char
instance Key Number

new :: forall k v. Key k => Effect (GoMap k v)
new = newImpl 0

-- | A map with room for this many entries before it grows.
newWithCapacity :: forall k v. Key k => Int -> Effect (GoMap k v)
newWithCapacity = newImpl

foreign import newImpl :: forall k v. Int -> Effect (GoMap k v)

lookup :: forall k v. Key k => k -> GoMap k v -> Effect (Maybe v)
lookup = lookupImpl Just Nothing

foreign import lookupImpl :: forall k v. (v -> Maybe v) -> Maybe v -> k -> GoMap k v -> Effect (Maybe v)

member :: forall k v. Key k => k -> GoMap k v -> Effect Boolean
member = memberImpl

foreign import memberImpl :: forall k v. k -> GoMap k v -> Effect Boolean

insert :: forall k v. Key k => k -> v -> GoMap k v -> Effect Unit
insert = insertImpl

foreign import insertImpl :: forall k v. k -> v -> GoMap k v -> Effect Unit

delete :: forall k v. Key k => k -> GoMap k v -> Effect Unit
delete = deleteImpl

foreign import deleteImpl :: forall k v. k -> GoMap k v -> Effect Unit

-- | Writes or deletes the key with the function's answer for what's there now.
alter :: forall k v. Key k => (Maybe v -> Maybe v) -> k -> GoMap k v -> Effect Unit
alter change key map = do
  current <- lookup key map
  case change current of
    Just value -> insert key value map
    Nothing -> delete key map

size :: forall k v. GoMap k v -> Effect Int
size = sizeImpl

foreign import sizeImpl :: forall k v. GoMap k v -> Effect Int

-- | Every key and value, sorted by key.
entries :: forall k v. Key k => GoMap k v -> Effect (Array (k /\ v))
entries = entriesImpl (/\)

foreign import entriesImpl :: forall k v. (k -> v -> k /\ v) -> GoMap k v -> Effect (Array (k /\ v))

-- | Every key, sorted.
keys :: forall k v. Key k => GoMap k v -> Effect (Array k)
keys = keysImpl

foreign import keysImpl :: forall k v. GoMap k v -> Effect (Array k)

-- | Every value, sorted by its key.
values :: forall k v. Key k => GoMap k v -> Effect (Array v)
values = valuesImpl

foreign import valuesImpl :: forall k v. GoMap k v -> Effect (Array v)

-- | Runs through every entry once, in whatever order Go keeps them, like Go's
-- | `for key, value := range map`. That order changes from run to run, so only fold to a result
-- | that doesn't depend on it: a sum, a count, another map.
foldUnordered :: forall k v a. (a -> k -> v -> a) -> a -> GoMap k v -> Effect a
foldUnordered step = foldUnorderedImpl (mkEffectFn3 \result key value -> pure (step result key value))

-- The step goes over as an EffectFn3, which googoo hands to Go as one `func(A, K, V) A`. A pure
-- `Fn3` or curried function would arrive as `func(A) func(K) func(V) A`, a closure per entry.
foreign import foldUnorderedImpl :: forall k v a. EffectFn3 a k v a -> a -> GoMap k v -> Effect a

-- | Runs the effect for every entry once, in whatever order Go keeps them. That order changes from
-- | run to run, like `foldUnordered`'s.
forEachUnordered :: forall k v. (k -> v -> Effect Unit) -> GoMap k v -> Effect Unit
forEachUnordered visit = forEachUnorderedImpl (mkEffectFn2 visit)

foreign import forEachUnorderedImpl :: forall k v. EffectFn2 k v Unit -> GoMap k v -> Effect Unit
