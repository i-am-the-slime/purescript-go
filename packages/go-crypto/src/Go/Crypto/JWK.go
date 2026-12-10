package ffi

import (
	"crypto/ecdsa"
	"crypto/ed25519"
	"crypto/elliptic"
	"crypto/rsa"
	"encoding/base64"
	"encoding/json"
	"math/big"
)

// jwk is RFC 7517's JSON Web Key, with the members of the key types RFC 7518 and RFC 8037 define
// that the package supports: OKP Ed25519, EC P-256, RSA and oct.
type jwk struct {
	Kty string `json:"kty"`
	Kid string `json:"kid,omitempty"`
	Alg string `json:"alg,omitempty"`
	Use string `json:"use,omitempty"`
	Crv string `json:"crv,omitempty"`
	X   string `json:"x,omitempty"`
	Y   string `json:"y,omitempty"`
	D   string `json:"d,omitempty"`
	N   string `json:"n,omitempty"`
	E   string `json:"e,omitempty"`
	P   string `json:"p,omitempty"`
	Q   string `json:"q,omitempty"`
	Dp  string `json:"dp,omitempty"`
	Dq  string `json:"dq,omitempty"`
	Qi  string `json:"qi,omitempty"`
	K   string `json:"k,omitempty"`
}

// jwkBuilders turn a parsed key into its PureScript value: each gets the key id and the
// algorithm, "" when absent.
type jwkBuilders[R any] struct {
	Malformed      func(string) R
	Unsupported    func(string) R
	Ed25519Private func(string) func(string) func(ed25519.PrivateKey) R
	Ed25519Public  func(string) func(string) func(ed25519.PublicKey) R
	ECDSAPrivate   func(string) func(string) func(*ecdsa.PrivateKey) R
	ECDSAPublic    func(string) func(string) func(*ecdsa.PublicKey) R
	RSAPrivate     func(string) func(string) func(*rsa.PrivateKey) R
	RSAPublic      func(string) func(string) func(*rsa.PublicKey) R
	Symmetric      func(string) func(string) func([]byte) R
}

func decode(field string) ([]byte, bool) {
	value, err := base64.RawURLEncoding.DecodeString(field)
	return value, err == nil && field != ""
}

func (b jwkBuilders[R]) build(key jwk) R {
	switch key.Kty {
	case "OKP":
		if key.Crv != "Ed25519" {
			return b.Unsupported("OKP curve " + key.Crv)
		}
		x, ok := decode(key.X)
		if !ok || len(x) != ed25519.PublicKeySize {
			return b.Malformed("x")
		}
		if key.D == "" {
			return b.Ed25519Public(key.Kid)(key.Alg)(ed25519.PublicKey(x))
		}
		d, ok := decode(key.D)
		if !ok || len(d) != ed25519.SeedSize {
			return b.Malformed("d")
		}
		private := ed25519.NewKeyFromSeed(d)
		if string(private.Public().(ed25519.PublicKey)) != string(x) {
			return b.Malformed("x does not match d")
		}
		return b.Ed25519Private(key.Kid)(key.Alg)(private)
	case "EC":
		if key.Crv != "P-256" {
			return b.Unsupported("EC curve " + key.Crv)
		}
		x, okX := decode(key.X)
		y, okY := decode(key.Y)
		if !okX || !okY || len(x) != 32 || len(y) != 32 {
			return b.Malformed("x or y")
		}
		public := ecdsa.PublicKey{Curve: elliptic.P256(), X: new(big.Int).SetBytes(x), Y: new(big.Int).SetBytes(y)}
		if !public.Curve.IsOnCurve(public.X, public.Y) {
			return b.Malformed("point is not on P-256")
		}
		if key.D == "" {
			return b.ECDSAPublic(key.Kid)(key.Alg)(&public)
		}
		d, ok := decode(key.D)
		if !ok || len(d) != 32 {
			return b.Malformed("d")
		}
		private := &ecdsa.PrivateKey{PublicKey: public, D: new(big.Int).SetBytes(d)}
		x2, y2 := elliptic.P256().ScalarBaseMult(d)
		if x2.Cmp(public.X) != 0 || y2.Cmp(public.Y) != 0 {
			return b.Malformed("x and y do not match d")
		}
		return b.ECDSAPrivate(key.Kid)(key.Alg)(private)
	case "RSA":
		n, okN := decode(key.N)
		e, okE := decode(key.E)
		if !okN || !okE || len(e) > 4 {
			return b.Malformed("n or e")
		}
		public := rsa.PublicKey{N: new(big.Int).SetBytes(n), E: int(new(big.Int).SetBytes(e).Int64())}
		if public.N.BitLen() < 2048 {
			return b.Unsupported("RSA key of fewer than 2048 bits")
		}
		if key.D == "" {
			return b.RSAPublic(key.Kid)(key.Alg)(&public)
		}
		d, okD := decode(key.D)
		p, okP := decode(key.P)
		q, okQ := decode(key.Q)
		if !okD || !okP || !okQ {
			return b.Malformed("d, p or q")
		}
		private := &rsa.PrivateKey{
			PublicKey: public,
			D:         new(big.Int).SetBytes(d),
			Primes:    []*big.Int{new(big.Int).SetBytes(p), new(big.Int).SetBytes(q)},
		}
		if err := private.Validate(); err != nil {
			return b.Malformed(err.Error())
		}
		private.Precompute()
		return b.RSAPrivate(key.Kid)(key.Alg)(private)
	case "oct":
		k, ok := decode(key.K)
		if !ok {
			return b.Malformed("k")
		}
		return b.Symmetric(key.Kid)(key.Alg)(k)
	}
	return b.Unsupported("kty " + key.Kty)
}

// ParseJWKImpl reads one JWK. The constructors come in the order of jwkBuilders' fields.
func ParseJWKImpl[R any](
	malformed func(string) R, unsupported func(string) R,
	ed25519Private func(string) func(string) func(ed25519.PrivateKey) R, ed25519Public func(string) func(string) func(ed25519.PublicKey) R,
	ecdsaPrivate func(string) func(string) func(*ecdsa.PrivateKey) R, ecdsaPublic func(string) func(string) func(*ecdsa.PublicKey) R,
	rsaPrivate func(string) func(string) func(*rsa.PrivateKey) R, rsaPublic func(string) func(string) func(*rsa.PublicKey) R,
	symmetric func(string) func(string) func([]byte) R,
	text string,
) R {
	builders := jwkBuilders[R]{malformed, unsupported, ed25519Private, ed25519Public, ecdsaPrivate, ecdsaPublic, rsaPrivate, rsaPublic, symmetric}
	return builders.parse(text)
}

func (builders jwkBuilders[R]) parse(text string) R {
	var key jwk
	if err := json.Unmarshal([]byte(text), &key); err != nil {
		return builders.Malformed(err.Error())
	}
	return builders.build(key)
}

// ParseJWKSetImpl reads a JWK Set, { "keys": [...] }, each key on its own: one that fails to read
// is one result among the others, so a set with a key of an unknown kind still gives the rest.
func ParseJWKSetImpl[R any](
	failed func(string) []R,
	malformed func(string) R, unsupported func(string) R,
	ed25519Private func(string) func(string) func(ed25519.PrivateKey) R, ed25519Public func(string) func(string) func(ed25519.PublicKey) R,
	ecdsaPrivate func(string) func(string) func(*ecdsa.PrivateKey) R, ecdsaPublic func(string) func(string) func(*ecdsa.PublicKey) R,
	rsaPrivate func(string) func(string) func(*rsa.PrivateKey) R, rsaPublic func(string) func(string) func(*rsa.PublicKey) R,
	symmetric func(string) func(string) func([]byte) R,
	text string,
) []R {
	builders := jwkBuilders[R]{malformed, unsupported, ed25519Private, ed25519Public, ecdsaPrivate, ecdsaPublic, rsaPrivate, rsaPublic, symmetric}
	var set struct {
		Keys []json.RawMessage `json:"keys"`
	}
	if err := json.Unmarshal([]byte(text), &set); err != nil {
		return failed(err.Error())
	}
	results := make([]R, 0, len(set.Keys))
	for _, raw := range set.Keys {
		results = append(results, builders.parse(string(raw)))
	}
	return results
}

func encode(value []byte) string { return base64.RawURLEncoding.EncodeToString(value) }

func fixed(value *big.Int, size int) string {
	buffer := make([]byte, size)
	value.FillBytes(buffer)
	return encode(buffer)
}

func marshal(key jwk) string {
	text, _ := json.Marshal(key)
	return string(text)
}

func Ed25519PublicJWKImpl(kid string, key ed25519.PublicKey) string {
	return marshal(jwk{Kty: "OKP", Kid: kid, Crv: "Ed25519", X: encode(key)})
}

func Ed25519PrivateJWKImpl(kid string, key ed25519.PrivateKey) string {
	return marshal(jwk{Kty: "OKP", Kid: kid, Crv: "Ed25519", X: encode(key.Public().(ed25519.PublicKey)), D: encode(key.Seed())})
}

func ECDSAPublicJWKImpl(kid string, key *ecdsa.PublicKey) string {
	return marshal(jwk{Kty: "EC", Kid: kid, Crv: "P-256", X: fixed(key.X, 32), Y: fixed(key.Y, 32)})
}

func ECDSAPrivateJWKImpl(kid string, key *ecdsa.PrivateKey) string {
	return marshal(jwk{Kty: "EC", Kid: kid, Crv: "P-256", X: fixed(key.X, 32), Y: fixed(key.Y, 32), D: fixed(key.D, 32)})
}

func RSAPublicJWKImpl(kid string, key *rsa.PublicKey) string {
	return marshal(jwk{Kty: "RSA", Kid: kid, N: encode(key.N.Bytes()), E: encode(big.NewInt(int64(key.E)).Bytes())})
}

func RSAPrivateJWKImpl(kid string, key *rsa.PrivateKey) string {
	key.Precompute()
	return marshal(jwk{
		Kty: "RSA", Kid: kid,
		N: encode(key.N.Bytes()), E: encode(big.NewInt(int64(key.E)).Bytes()),
		D: encode(key.D.Bytes()), P: encode(key.Primes[0].Bytes()), Q: encode(key.Primes[1].Bytes()),
		Dp: encode(key.Precomputed.Dp.Bytes()), Dq: encode(key.Precomputed.Dq.Bytes()), Qi: encode(key.Precomputed.Qinv.Bytes()),
	})
}
