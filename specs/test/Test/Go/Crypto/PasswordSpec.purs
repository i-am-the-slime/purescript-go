module Test.Go.Crypto.PasswordSpec (spec) where

import Prelude

import Data.Either (Either(..), isLeft)
import Data.String.CodeUnits as CodeUnits
import Effect.Class (liftEffect)
import Effect.Exception (try)
import Go.Crypto.Password (Mebibytes(..), Password(..), PasswordHash(..), WrongPassword(..), hashPassword, hashPasswordWith, verifyPassword)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (shouldEqual)

spec :: Spec Unit
spec = describe "Go.Crypto.Password" do
  it "hashes with argon2id at OWASP's cost, in PHC form, salted afresh each time" do
    PasswordHash first <- liftEffect (hashPassword (Password "correct horse"))
    PasswordHash second <- liftEffect (hashPassword (Password "correct horse"))
    CodeUnits.take 31 first `shouldEqual` "$argon2id$v=19$m=19456,t=2,p=1$"
    (first == second) `shouldEqual` false

  it "verifies the right password and refuses a wrong one" do
    hash <- liftEffect (hashPassword (Password "correct horse"))
    liftEffect (verifyPassword hash (Password "correct horse")) >>= shouldEqual (Right unit)
    liftEffect (verifyPassword hash (Password "correct hors")) >>= shouldEqual (Left WrongPassword)

  it "hashes at the cost asked for" do
    PasswordHash hash <- liftEffect (hashPasswordWith { memory: Mebibytes 8.0, iterations: 3 } (Password "x"))
    CodeUnits.take 30 hash `shouldEqual` "$argon2id$v=19$m=8192,t=3,p=1$"

  it "verifies an argon2id hash made by another implementation" do
    -- Bun.password.hash("password", { algorithm: "argon2id", memoryCost: 19456, timeCost: 2 })
    let hash = PasswordHash "$argon2id$v=19$m=19456,t=2,p=1$qy7TMf7mVmk99YLZ2g9UsaGHaqKJ5yGVu76eEIAhLQg$xjoFyHFAUk8BDa5WxeKiYDw9knDPPPyQcWfKnnqBvQU"
    liftEffect (verifyPassword hash (Password "password")) >>= shouldEqual (Right unit)
    liftEffect (verifyPassword hash (Password "passwort")) >>= shouldEqual (Left WrongPassword)

  it "verifies bcrypt hashes made elsewhere" do
    -- OpenBSD's bcrypt of "U*U" at cost 5, from the original test vectors, and Bun's
    let hash = PasswordHash "$2a$05$CCCCCCCCCCCCCCCCCCCCC.E5YPO9kmyuRGyh0XouQYb4YMJKvyOeW"
    liftEffect (verifyPassword (PasswordHash "$2b$05$KqhnepDojTAhacXns78UDusGRlTt12ZDnE58zp5FDLMl1Tn2rWDl6") (Password "U*U")) >>= shouldEqual (Right unit)
    liftEffect (verifyPassword hash (Password "U*U")) >>= shouldEqual (Right unit)
    liftEffect (verifyPassword hash (Password "U*V")) >>= shouldEqual (Left WrongPassword)

  it "throws on a stored hash it can't read" do
    result <- liftEffect (try (verifyPassword (PasswordHash "plaintext") (Password "plaintext")))
    isLeft result `shouldEqual` true
