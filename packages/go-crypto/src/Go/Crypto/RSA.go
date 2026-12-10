package ffi

import (
	"crypto"
	"crypto/rand"
	"crypto/rsa"
	"crypto/sha256"
)

type PrivateKey = *rsa.PrivateKey

type PublicKeyType = *rsa.PublicKey

// GenerateImpl makes a key of the given size; the PureScript side refuses fewer than 2048 bits.
func GenerateImpl(bits int) PrivateKey {
	private, err := rsa.GenerateKey(rand.Reader, bits)
	if err != nil {
		panic(err)
	}
	return private
}

func PublicKeyImpl(private PrivateKey) PublicKeyType { return &private.PublicKey }

func SizeImpl(public PublicKeyType) int { return public.N.BitLen() }

// SignImpl is RSASSA-PKCS1-v1_5 with SHA-256, JWS's RS256.
func SignImpl(private PrivateKey, message []byte) []byte {
	digest := sha256.Sum256(message)
	signature, err := rsa.SignPKCS1v15(rand.Reader, private, crypto.SHA256, digest[:])
	if err != nil {
		panic(err)
	}
	return signature
}

func VerifyImpl(public PublicKeyType, message []byte, signature []byte) bool {
	digest := sha256.Sum256(message)
	return rsa.VerifyPKCS1v15(public, crypto.SHA256, digest[:], signature) == nil
}
