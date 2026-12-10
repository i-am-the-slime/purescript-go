package ffi

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/sha256"
	"math/big"
)

type PrivateKey = *ecdsa.PrivateKey

type PublicKeyType = *ecdsa.PublicKey

// GenerateImpl makes a P-256 key, the curve of JWS's ES256.
func GenerateImpl() PrivateKey {
	private, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		panic(err)
	}
	return private
}

func PublicKeyImpl(private PrivateKey) PublicKeyType { return &private.PublicKey }

// SignImpl signs the SHA-256 of the message, as fixed-size r‖s (64 bytes), the form JWS uses.
func SignImpl(private PrivateKey, message []byte) []byte {
	digest := sha256.Sum256(message)
	r, s, err := ecdsa.Sign(rand.Reader, private, digest[:])
	if err != nil {
		panic(err)
	}
	signature := make([]byte, 64)
	r.FillBytes(signature[:32])
	s.FillBytes(signature[32:])
	return signature
}

func VerifyImpl(public PublicKeyType, message []byte, signature []byte) bool {
	if len(signature) != 64 {
		return false
	}
	digest := sha256.Sum256(message)
	r := new(big.Int).SetBytes(signature[:32])
	s := new(big.Int).SetBytes(signature[32:])
	return ecdsa.Verify(public, digest[:], r, s)
}
