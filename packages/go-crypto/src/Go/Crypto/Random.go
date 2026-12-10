package ffi

import (
	"crypto/rand"
	"encoding/base64"
)

// RandomBytesImpl reads count bytes from the operating system's CSPRNG. crypto/rand.Read never
// fails on supported platforms; it crashes the program rather than hand back weak randomness.
func RandomBytesImpl(count int) []byte {
	buffer := make([]byte, max(count, 0))
	rand.Read(buffer)
	return buffer
}

// TokenImpl is count random bytes in unpadded base64url, for session ids, CSRF tokens and API keys.
func TokenImpl(count int) string {
	return base64.RawURLEncoding.EncodeToString(RandomBytesImpl(count))
}
