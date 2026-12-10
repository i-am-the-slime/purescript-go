package ffi

import (
	"crypto/aes"
	"crypto/cipher"
	"crypto/rand"
)

// KeyFromBytesImpl accepts 16, 24 or 32 bytes: AES-128, AES-192 or AES-256.
func KeyFromBytesImpl[R any](wrongSize func(int) R, valid func([]byte) R, key []byte) R {
	switch len(key) {
	case 16, 24, 32:
		return valid(append([]byte(nil), key...))
	}
	return wrongSize(len(key))
}

func gcm(key []byte) cipher.AEAD {
	block, err := aes.NewCipher(key)
	if err != nil {
		panic(err) // keys are checked when they are made
	}
	aead, err := cipher.NewGCM(block)
	if err != nil {
		panic(err)
	}
	return aead
}

// SealImpl encrypts with AES-GCM under a fresh random 96-bit nonce, which it puts in front of the
// ciphertext. Associated data is authenticated but not encrypted.
func SealImpl(key []byte, associated []byte, plaintext []byte) []byte {
	aead := gcm(key)
	nonce := make([]byte, aead.NonceSize(), aead.NonceSize()+len(plaintext)+aead.Overhead())
	rand.Read(nonce)
	return aead.Seal(nonce, nonce, plaintext, associated)
}

// OpenImpl decrypts what SealImpl made, failing alike for a short, tampered or misattributed box.
func OpenImpl[R any](failed R, opened func([]byte) R, key []byte, associated []byte, sealed []byte) R {
	aead := gcm(key)
	if len(sealed) < aead.NonceSize()+aead.Overhead() {
		return failed
	}
	plaintext, err := aead.Open(nil, sealed[:aead.NonceSize()], sealed[aead.NonceSize():], associated)
	if err != nil {
		return failed
	}
	return opened(plaintext)
}
