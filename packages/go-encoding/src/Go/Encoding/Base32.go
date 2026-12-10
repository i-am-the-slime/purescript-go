package ffi

import (
	"encoding/base32"
	"errors"
)

type GoEncodingType = *base32.Encoding

var StdEncodingImpl = base32.StdEncoding

var RawStdEncodingImpl = base32.StdEncoding.WithPadding(base32.NoPadding)

var HexEncodingImpl = base32.HexEncoding

var RawHexEncodingImpl = base32.HexEncoding.WithPadding(base32.NoPadding)

func EncodeImpl(encoding *base32.Encoding, data []byte) string {
	return encoding.EncodeToString(data)
}

func DecodeImpl[R any](corrupt func(int) R, decoded func([]byte) R, encoding *base32.Encoding, text string) R {
	data, err := encoding.DecodeString(text)
	var at base32.CorruptInputError
	if errors.As(err, &at) {
		return corrupt(int(at))
	}
	return decoded(data)
}
