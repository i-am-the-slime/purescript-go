package ffi

import (
	"crypto/ed25519"
	"crypto/rand"
)

type PrivateKey = ed25519.PrivateKey

type PublicKeyType = ed25519.PublicKey

func GenerateImpl() PrivateKey {
	_, private, err := ed25519.GenerateKey(rand.Reader)
	if err != nil {
		panic(err) // crypto/rand does not fail
	}
	return private
}

// FromSeedImpl is the key of a 32-byte seed, as RFC 8032 and JWK's "d" store it.
func FromSeedImpl[R any](wrongSize func(int) R, made func(PrivateKey) R, seed []byte) R {
	if len(seed) != ed25519.SeedSize {
		return wrongSize(len(seed))
	}
	return made(ed25519.NewKeyFromSeed(seed))
}

func PublicFromBytesImpl[R any](wrongSize func(int) R, made func(PublicKeyType) R, key []byte) R {
	if len(key) != ed25519.PublicKeySize {
		return wrongSize(len(key))
	}
	return made(PublicKeyType(append([]byte(nil), key...)))
}

func PublicKeyImpl(private PrivateKey) PublicKeyType { return private.Public().(ed25519.PublicKey) }

func PublicBytesImpl(public PublicKeyType) []byte { return append([]byte(nil), public...) }

func SeedImpl(private PrivateKey) []byte { return append([]byte(nil), private.Seed()...) }

func SignImpl(private PrivateKey, message []byte) []byte { return ed25519.Sign(private, message) }

func VerifyImpl(public PublicKeyType, message []byte, signature []byte) bool {
	return ed25519.Verify(public, message, signature)
}
