package ffi

import (
	"crypto"
	"crypto/ecdsa"
	"crypto/ed25519"
	"crypto/elliptic"
	"crypto/hmac"
	"crypto/rand"
	"crypto/rsa"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"errors"
	"io"
	"math"
	"math/big"
	"net/http"
	"strings"
	"sync"
	"time"
)

// Algorithms of JWS (RFC 7518, RFC 8037) that the package signs and verifies. A key has exactly
// one: the algorithm comes from the key, never from the token.
const (
	hs256 = "HS256"
	rs256 = "RS256"
	es256 = "ES256"
	edDSA = "EdDSA"
)

// SigningKey is a private key or a shared secret, with the key id to put in the header.
type SigningKey struct {
	kid       string
	algorithm string
	secret    []byte
	rsa       *rsa.PrivateKey
	ecdsa     *ecdsa.PrivateKey
	ed25519   ed25519.PrivateKey
}

func HMACSigningKeyImpl(kid string, secret []byte) SigningKey {
	return SigningKey{kid: kid, algorithm: hs256, secret: append([]byte(nil), secret...)}
}

func RSASigningKeyImpl(kid string, key *rsa.PrivateKey) SigningKey {
	return SigningKey{kid: kid, algorithm: rs256, rsa: key}
}

func ECDSASigningKeyImpl(kid string, key *ecdsa.PrivateKey) SigningKey {
	return SigningKey{kid: kid, algorithm: es256, ecdsa: key}
}

func Ed25519SigningKeyImpl(kid string, key ed25519.PrivateKey) SigningKey {
	return SigningKey{kid: kid, algorithm: edDSA, ed25519: key}
}

var encoding = base64.RawURLEncoding

func (key SigningKey) sign(input []byte) []byte {
	switch key.algorithm {
	case hs256:
		mac := hmac.New(sha256.New, key.secret)
		mac.Write(input)
		return mac.Sum(nil)
	case rs256:
		digest := sha256.Sum256(input)
		signature, err := rsa.SignPKCS1v15(rand.Reader, key.rsa, crypto.SHA256, digest[:])
		if err != nil {
			panic(err)
		}
		return signature
	case es256:
		digest := sha256.Sum256(input)
		r, s, err := ecdsa.Sign(rand.Reader, key.ecdsa, digest[:])
		if err != nil {
			panic(err)
		}
		signature := make([]byte, 64)
		r.FillBytes(signature[:32])
		s.FillBytes(signature[32:])
		return signature
	default:
		return ed25519.Sign(key.ed25519, input)
	}
}

// SignImpl signs the claims, a JSON object, adding the registered claims the options ask for:
// iat always, exp when expiresIn is positive, nbf when notBefore is positive, aud and iss when not
// empty. Claims of those names in the object are replaced.
// It answers "" when the claims are not a JSON object.
func SignImpl(
	key SigningKey, claimsJSON string, expiresInSeconds float64, notBeforeSeconds float64, audience string, issuer string,
) string {
	var claims map[string]json.RawMessage
	if err := json.Unmarshal([]byte(claimsJSON), &claims); err != nil || claims == nil {
		return ""
	}
	now := time.Now().Unix()
	number := func(value int64) json.RawMessage { text, _ := json.Marshal(value); return text }
	text := func(value string) json.RawMessage { encoded, _ := json.Marshal(value); return encoded }
	claims["iat"] = number(now)
	if expiresInSeconds > 0 {
		claims["exp"] = number(now + int64(math.Ceil(expiresInSeconds)))
	}
	if notBeforeSeconds > 0 {
		claims["nbf"] = number(now + int64(math.Ceil(notBeforeSeconds)))
	}
	if audience != "" {
		claims["aud"] = text(audience)
	}
	if issuer != "" {
		claims["iss"] = text(issuer)
	}
	header := map[string]string{"alg": key.algorithm, "typ": "JWT"}
	if key.kid != "" {
		header["kid"] = key.kid
	}
	headerJSON, _ := json.Marshal(header)
	payloadJSON, _ := json.Marshal(claims)
	input := encoding.EncodeToString(headerJSON) + "." + encoding.EncodeToString(payloadJSON)
	return input + "." + encoding.EncodeToString(key.sign([]byte(input)))
}

// verificationKey is a public key or a shared secret that verifies tokens of its one algorithm.
type verificationKey struct {
	kid       string
	algorithm string
	secret    []byte
	rsa       *rsa.PublicKey
	ecdsa     *ecdsa.PublicKey
	ed25519   ed25519.PublicKey
}

func (key verificationKey) verify(input []byte, signature []byte) bool {
	switch key.algorithm {
	case hs256:
		mac := hmac.New(sha256.New, key.secret)
		mac.Write(input)
		return hmac.Equal(mac.Sum(nil), signature)
	case rs256:
		digest := sha256.Sum256(input)
		return rsa.VerifyPKCS1v15(key.rsa, crypto.SHA256, digest[:], signature) == nil
	case es256:
		if len(signature) != 64 {
			return false
		}
		digest := sha256.Sum256(input)
		return ecdsa.Verify(key.ecdsa, digest[:], new(big.Int).SetBytes(signature[:32]), new(big.Int).SetBytes(signature[32:]))
	case edDSA:
		return len(signature) == ed25519.SignatureSize && ed25519.Verify(key.ed25519, input, signature)
	}
	return false
}

// Keys are what verifies tokens: keys given up front, a JWK Set fetched from a URL, or both.
type KeysType struct {
	static []verificationKey
	set    *keySet
}

var EmptyKeysImpl = KeysType{}

func with(keys KeysType, key verificationKey) KeysType {
	keys.static = append(append([]verificationKey(nil), keys.static...), key)
	return keys
}

func WithHMACImpl(kid string, secret []byte, keys KeysType) KeysType {
	return with(keys, verificationKey{kid: kid, algorithm: hs256, secret: append([]byte(nil), secret...)})
}

func WithRSAImpl(kid string, key *rsa.PublicKey, keys KeysType) KeysType {
	return with(keys, verificationKey{kid: kid, algorithm: rs256, rsa: key})
}

func WithECDSAImpl(kid string, key *ecdsa.PublicKey, keys KeysType) KeysType {
	return with(keys, verificationKey{kid: kid, algorithm: es256, ecdsa: key})
}

func WithEd25519Impl(kid string, key ed25519.PublicKey, keys KeysType) KeysType {
	return with(keys, verificationKey{kid: kid, algorithm: edDSA, ed25519: key})
}

// Failures of VerifyImpl, as the PureScript side's JWTError constructors.
const (
	failMalformed = iota
	failAlgorithmNotAllowed
	failUnknownKey
	failBadSignature
	failExpired
	failNotYetValid
	failIssuedInTheFuture
	failWrongIssuer
	failWrongAudience
	failKeysUnavailable
)

type header struct {
	Alg  string   `json:"alg"`
	Kid  string   `json:"kid"`
	Crit []string `json:"crit"`
}

// VerifyImpl checks the token and answers its claims, a JSON object:
//   - the header's alg must be one of algorithms and the algorithm of the key that verifies it, so
//     "none", an HMAC key verifying an RS256 token and similar key confusion are refused;
//   - a header with kid is verified by the keys of that id only, one without by every key of its
//     algorithm; a JWK Set is fetched again for an unknown kid, at most once a rate-limit interval;
//   - exp, nbf and iat are checked against the clock with leeway seconds of skew, and iss and aud
//     against issuer and audience when they are not empty.
func VerifyImpl[R any](
	failed func(int) func(string) R, verified func(string) R,
	keys KeysType, algorithms []string, issuer string, audience string, leewaySeconds float64, token string,
) R {
	fail := func(code int, detail string) R { return failed(code)(detail) }
	parts := strings.Split(token, ".")
	if len(parts) != 3 {
		return fail(failMalformed, "a JWS has three parts")
	}
	headerJSON, errHeader := encoding.DecodeString(parts[0])
	payloadJSON, errPayload := encoding.DecodeString(parts[1])
	signature, errSignature := encoding.DecodeString(parts[2])
	if errHeader != nil || errPayload != nil || errSignature != nil {
		return fail(failMalformed, "not base64url")
	}
	var parsed header
	if err := json.Unmarshal(headerJSON, &parsed); err != nil {
		return fail(failMalformed, "header: "+err.Error())
	}
	if len(parsed.Crit) > 0 {
		return fail(failMalformed, "unsupported critical header parameters")
	}
	allowed := false
	for _, algorithm := range algorithms {
		allowed = allowed || algorithm == parsed.Alg
	}
	if !allowed || parsed.Alg == "none" {
		return fail(failAlgorithmNotAllowed, parsed.Alg)
	}
	candidates, problem := keys.lookup(parsed.Kid)
	if problem != nil {
		return fail(failKeysUnavailable, problem.Error())
	}
	input := []byte(parts[0] + "." + parts[1])
	sameAlgorithm := 0
	ok := false
	for _, key := range candidates {
		if key.algorithm != parsed.Alg {
			continue
		}
		sameAlgorithm++
		if key.verify(input, signature) {
			ok = true
			break
		}
	}
	if !ok && keys.set != nil && parsed.Kid != "" && sameAlgorithm == 0 {
		if refreshed, problem := keys.set.refreshFor(parsed.Kid); problem == nil {
			for _, key := range refreshed {
				if key.algorithm == parsed.Alg && key.verify(input, signature) {
					ok = true
					sameAlgorithm++
					break
				}
			}
		}
	}
	if !ok {
		if sameAlgorithm == 0 {
			return fail(failUnknownKey, parsed.Kid)
		}
		return fail(failBadSignature, "")
	}
	var claims map[string]json.RawMessage
	if err := json.Unmarshal(payloadJSON, &claims); err != nil || claims == nil {
		return fail(failMalformed, "the claims are not a JSON object")
	}
	now := float64(time.Now().Unix())
	if expires, present, valid := numericDate(claims, "exp"); !valid {
		return fail(failMalformed, "exp")
	} else if present && now >= expires+leewaySeconds {
		return fail(failExpired, formatted(expires))
	}
	if notBefore, present, valid := numericDate(claims, "nbf"); !valid {
		return fail(failMalformed, "nbf")
	} else if present && now+leewaySeconds < notBefore {
		return fail(failNotYetValid, formatted(notBefore))
	}
	if issuedAt, present, valid := numericDate(claims, "iat"); !valid {
		return fail(failMalformed, "iat")
	} else if present && now+leewaySeconds < issuedAt {
		return fail(failIssuedInTheFuture, formatted(issuedAt))
	}
	if issuer != "" {
		var got string
		if json.Unmarshal(claims["iss"], &got) != nil || got != issuer {
			return fail(failWrongIssuer, got)
		}
	}
	if audience != "" && !hasAudience(claims["aud"], audience) {
		return fail(failWrongAudience, string(claims["aud"]))
	}
	return verified(string(payloadJSON))
}

func numericDate(claims map[string]json.RawMessage, name string) (float64, bool, bool) {
	raw, present := claims[name]
	if !present {
		return 0, false, true
	}
	var value float64
	if err := json.Unmarshal(raw, &value); err != nil {
		return 0, true, false
	}
	return value, true, true
}

func formatted(seconds float64) string {
	return time.Unix(int64(seconds), 0).UTC().Format(time.RFC3339)
}

func hasAudience(raw json.RawMessage, audience string) bool {
	var single string
	if json.Unmarshal(raw, &single) == nil {
		return single == audience
	}
	var several []string
	if json.Unmarshal(raw, &several) == nil {
		for _, each := range several {
			if each == audience {
				return true
			}
		}
	}
	return false
}

func (keys KeysType) lookup(kid string) ([]verificationKey, error) {
	candidates := []verificationKey{}
	for _, key := range keys.static {
		if kid == "" || key.kid == "" || key.kid == kid {
			candidates = append(candidates, key)
		}
	}
	if keys.set == nil {
		return candidates, nil
	}
	fromSet, err := keys.set.current()
	if err != nil && len(candidates) == 0 {
		return nil, err
	}
	for _, key := range fromSet {
		if kid == "" || key.kid == kid {
			candidates = append(candidates, key)
		}
	}
	return candidates, nil
}

// keySet is a JWK Set fetched from a URL and kept for refreshEvery. A token naming a kid the set
// doesn't have fetches it again, at most once per minRefetch, so that rotated keys are picked up
// without letting forged kids hammer the identity provider. Responses over maxBytes are refused.
type keySet struct {
	url          string
	refreshEvery time.Duration
	minRefetch   time.Duration
	maxBytes     int64
	client       *http.Client

	mutex     sync.Mutex
	keys      []verificationKey
	fetchedAt time.Time
	triedAt   time.Time
	lastError error
}

func WithJWKSImpl(url string, refreshEverySeconds float64, minRefetchSeconds float64, keys KeysType) KeysType {
	keys.set = &keySet{
		url:          url,
		refreshEvery: time.Duration(refreshEverySeconds * float64(time.Second)),
		minRefetch:   time.Duration(minRefetchSeconds * float64(time.Second)),
		maxBytes:     1 << 20,
		client:       &http.Client{Timeout: 10 * time.Second},
	}
	return keys
}

func (set *keySet) current() ([]verificationKey, error) {
	set.mutex.Lock()
	defer set.mutex.Unlock()
	if set.keys != nil && time.Since(set.fetchedAt) < set.refreshEvery {
		return set.keys, nil
	}
	if set.keys == nil || time.Since(set.triedAt) >= set.minRefetch {
		set.fetch()
	}
	if set.keys == nil {
		return nil, set.lastError
	}
	return set.keys, nil
}

func (set *keySet) refreshFor(kid string) ([]verificationKey, error) {
	set.mutex.Lock()
	defer set.mutex.Unlock()
	if time.Since(set.triedAt) < set.minRefetch {
		return nil, errors.New("refetched recently")
	}
	set.fetch()
	matching := []verificationKey{}
	for _, key := range set.keys {
		if key.kid == kid {
			matching = append(matching, key)
		}
	}
	return matching, set.lastError
}

// fetch replaces the keys, keeping the old ones when the fetch fails. The mutex is held.
func (set *keySet) fetch() {
	set.triedAt = time.Now()
	response, err := set.client.Get(set.url)
	if err != nil {
		set.lastError = err
		return
	}
	defer response.Body.Close()
	if response.StatusCode != http.StatusOK {
		set.lastError = errors.New("JWKS answered " + response.Status)
		return
	}
	body, err := io.ReadAll(io.LimitReader(response.Body, set.maxBytes+1))
	if err != nil {
		set.lastError = err
		return
	}
	if int64(len(body)) > set.maxBytes {
		set.lastError = errors.New("JWKS response over 1 MiB")
		return
	}
	keys, err := parseKeySet(body)
	if err != nil {
		set.lastError = err
		return
	}
	set.keys, set.fetchedAt, set.lastError = keys, time.Now(), nil
}

type publicJWK struct {
	Kty string `json:"kty"`
	Kid string `json:"kid"`
	Use string `json:"use"`
	Crv string `json:"crv"`
	X   string `json:"x"`
	Y   string `json:"y"`
	N   string `json:"n"`
	E   string `json:"e"`
}

// parseKeySet reads the public signing keys of a JWK Set, skipping keys for encryption and keys of
// kinds the package doesn't verify with. Symmetric keys are never taken from a fetched set.
func parseKeySet(body []byte) ([]verificationKey, error) {
	var set struct {
		KeysType []publicJWK `json:"keys"`
	}
	if err := json.Unmarshal(body, &set); err != nil {
		return nil, err
	}
	keys := []verificationKey{}
	for _, key := range set.KeysType {
		if key.Use != "" && key.Use != "sig" {
			continue
		}
		switch key.Kty {
		case "RSA":
			n, errN := encoding.DecodeString(key.N)
			e, errE := encoding.DecodeString(key.E)
			if errN != nil || errE != nil || len(e) > 4 {
				continue
			}
			public := &rsa.PublicKey{N: new(big.Int).SetBytes(n), E: int(new(big.Int).SetBytes(e).Int64())}
			if public.N.BitLen() >= 2048 {
				keys = append(keys, verificationKey{kid: key.Kid, algorithm: rs256, rsa: public})
			}
		case "EC":
			x, errX := encoding.DecodeString(key.X)
			y, errY := encoding.DecodeString(key.Y)
			if key.Crv != "P-256" || errX != nil || errY != nil {
				continue
			}
			public := &ecdsa.PublicKey{Curve: elliptic.P256(), X: new(big.Int).SetBytes(x), Y: new(big.Int).SetBytes(y)}
			if public.Curve.IsOnCurve(public.X, public.Y) {
				keys = append(keys, verificationKey{kid: key.Kid, algorithm: es256, ecdsa: public})
			}
		case "OKP":
			x, err := encoding.DecodeString(key.X)
			if key.Crv == "Ed25519" && err == nil && len(x) == ed25519.PublicKeySize {
				keys = append(keys, verificationKey{kid: key.Kid, algorithm: edDSA, ed25519: ed25519.PublicKey(x)})
			}
		}
	}
	return keys, nil
}

func WithKidImpl(kid string, key SigningKey) SigningKey {
	key.kid = kid
	return key
}
