package ffi

import (
	"crypto/md5"
	"crypto/sha1"
	"crypto/sha256"
	"crypto/sha512"
	"encoding/hex"
	"hash"
	"io"
	"os"
	"unsafe"
)

type HashConstructor = func() hash.Hash

var Md5Impl HashConstructor = md5.New

var Sha1Impl HashConstructor = sha1.New

var Sha256Impl HashConstructor = sha256.New

var Sha512Impl HashConstructor = sha512.New

// HashStringImpl hashes the string's own bytes without copying them: a hash only reads what it is
// given.
func HashStringImpl(newHash HashConstructor, text string) string {
	return HashBytesImpl(newHash, unsafe.Slice(unsafe.StringData(text), len(text)))
}

func HashBytesImpl(newHash HashConstructor, data []byte) string {
	digest := newHash()
	digest.Write(data)
	return hexOf(digest)
}

func HashFileImpl[R any](failed func(error) R, hashed func(string) R, newHash HashConstructor, path string) R {
	file, err := os.Open(path)
	if err != nil {
		return failed(err)
	}
	defer file.Close()
	digest := newHash()
	if _, err := io.Copy(digest, file); err != nil {
		return failed(err)
	}
	return hashed(hexOf(digest))
}

func hexOf(digest hash.Hash) string {
	var sum [sha512.Size]byte
	return hex.EncodeToString(digest.Sum(sum[:0]))
}
