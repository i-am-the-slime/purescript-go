package ffi

import (
	"strconv"
	"unicode/utf8"

	"github.com/i-am-the-slime/iris-go/prim"
)

// Builder collects the bytes of a string, which googoo keeps as WTF-8, the way prim.AppendString
// and prim.AppendRune join them, so that it builds what <> would.
type Builder = *builder

type builder struct {
	bytes []byte
	// shared tells that a string String gave out reads bytes. Appends only write past its end,
	// except one that completes a surrogate pair whose leading half the bytes end in, which
	// rewrites that half, and Reset, which starts over at the front: those copy first.
	shared bool
	// The first counted bytes are countedUnits UTF-16 code units long. Length counts only what
	// was appended since it last looked.
	counted      int
	countedUnits int
}

func NewImpl(capacity int) *builder { return &builder{bytes: make([]byte, 0, max(capacity, 0))} }

// AppendImpl is prim.AppendString, small enough for Go to inline where the text can't start a
// seam.
func AppendImpl(text string, into *builder) {
	if len(text) > 0 && text[0] == surrogateByte {
		into.appendStringAtSeam(text)
		return
	}
	into.bytes = append(into.bytes, text...)
}

// AppendCharImpl is prim.AppendRune, small enough for Go to inline for ASCII.
func AppendCharImpl(character rune, into *builder) {
	if character < utf8.RuneSelf {
		into.bytes = append(into.bytes, byte(character))
		return
	}
	into.appendRune(character)
}

func AppendIntImpl(number int, into *builder) {
	into.bytes = strconv.AppendInt(into.bytes, int64(number), 10)
}

func LengthImpl(of *builder) int { return of.Length() }

func ToStringImpl(of *builder) string { return of.String() }

func ResetImpl(of *builder) { of.Reset() }

func (b *builder) appendStringAtSeam(text string) {
	b.beforeSeam()
	b.bytes = prim.AppendString(b.bytes, text)
}

func (b *builder) appendRune(character rune) {
	if character >= trailingSurrogates && character < surrogatesEnd {
		b.beforeSeam()
	}
	b.bytes = prim.AppendRune(b.bytes, character)
}

// Length is the number of UTF-16 code units built so far. Joining two halves of a surrogate pair
// keeps the count, two code units either way, so it adds up what was appended since last time.
func (b *builder) Length() int {
	if b.counted < len(b.bytes) {
		b.countedUnits += prim.CodeUnitLength(prim.BufferString(b.bytes[b.counted:]))
		b.counted = len(b.bytes)
	}
	return b.countedUnits
}

// String shares the bytes, as strings.Builder does.
func (b *builder) String() string {
	b.shared = true
	return prim.BufferString(b.bytes)
}

func (b *builder) Reset() {
	if b.shared {
		b.bytes, b.shared = nil, false
	} else {
		b.bytes = b.bytes[:0]
	}
	b.counted, b.countedUnits = 0, 0
}

// beforeSeam readies the bytes for an append that may complete the leading surrogate they end
// in, which rewrites it in place: it copies the bytes a string shares, and counts the leading
// surrogate again, as part of the code point it becomes.
func (b *builder) beforeSeam() {
	if !endsInLeadingSurrogate(b.bytes) {
		return
	}
	if b.shared {
		b.bytes, b.shared = append([]byte(nil), b.bytes...), false
	}
	if b.counted == len(b.bytes) {
		b.counted -= 3
		b.countedUnits--
	}
}

const (
	surrogateByte      = 0xED
	trailingSurrogates = 0xDC00
	surrogatesEnd      = 0xE000
)

// endsInLeadingSurrogate tells whether the bytes end in a lone leading surrogate, which prim
// encodes as ED A0..AF 80..BF.
func endsInLeadingSurrogate(bytes []byte) bool {
	n := len(bytes)
	return n >= 3 && bytes[n-3] == surrogateByte && bytes[n-2]&0xF0 == 0xA0 && bytes[n-1]&0xC0 == 0x80
}
