package ffi

import (
	"crypto/hmac"
	"hash"
)

type HashConstructor = func() hash.Hash

// SignImpl is the HMAC of message under key.
func SignImpl(newHash HashConstructor, key []byte, message []byte) []byte {
	mac := hmac.New(newHash, key)
	mac.Write(message)
	return mac.Sum(nil)
}

// VerifyImpl recomputes the HMAC and compares it in constant time.
func VerifyImpl(newHash HashConstructor, key []byte, message []byte, tag []byte) bool {
	return hmac.Equal(SignImpl(newHash, key, message), tag)
}
