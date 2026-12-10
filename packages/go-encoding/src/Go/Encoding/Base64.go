package ffi

import (
	"encoding/base64"
	"errors"
)

type GoEncodingType = *base64.Encoding

var StdEncodingImpl = base64.StdEncoding

var RawStdEncodingImpl = base64.RawStdEncoding

var UrlEncodingImpl = base64.URLEncoding

var RawURLEncodingImpl = base64.RawURLEncoding

func EncodeImpl(encoding *base64.Encoding, data []byte) string {
	return encoding.EncodeToString(data)
}

func DecodeImpl[R any](corrupt func(int) R, decoded func([]byte) R, encoding *base64.Encoding, text string) R {
	data, err := encoding.DecodeString(text)
	var at base64.CorruptInputError
	if errors.As(err, &at) {
		return corrupt(int(at))
	}
	return decoded(data)
}
