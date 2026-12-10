package ffi

import (
	"encoding/hex"
	"errors"
)

func EncodeImpl(data []byte) string { return hex.EncodeToString(data) }

func DecodeImpl[R any](invalid func(rune) R, oddLength R, decoded func([]byte) R, text string) R {
	data, err := hex.DecodeString(text)
	var character hex.InvalidByteError
	switch {
	case errors.As(err, &character):
		return invalid(rune(character))
	case err != nil:
		return oddLength
	}
	return decoded(data)
}

func DumpImpl(data []byte) string { return hex.Dump(data) }
