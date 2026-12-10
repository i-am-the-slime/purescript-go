package ffi

import (
	"crypto/ecdsa"
	"crypto/ed25519"
	"crypto/elliptic"
	"crypto/rsa"
	"crypto/x509"
	"encoding/pem"
	"strings"
)

// ParsePrivateKeyPEMImpl reads the first private key of a PEM text: PKCS #8, PKCS #1 RSA or SEC 1
// EC. Only Ed25519, P-256 ECDSA and RSA keys of at least 2048 bits are accepted.
func ParsePrivateKeyPEMImpl[R any](
	notPEM R, unsupported func(string) R, malformed func(string) R,
	fromEd25519 func(ed25519.PrivateKey) R, fromECDSA func(*ecdsa.PrivateKey) R, fromRSA func(*rsa.PrivateKey) R,
	text string,
) R {
	block := firstBlock(text, func(kind string) bool { return strings.HasSuffix(kind, "PRIVATE KEY") })
	if block == nil {
		return notPEM
	}
	var key any
	var err error
	switch block.Type {
	case "RSA PRIVATE KEY":
		key, err = x509.ParsePKCS1PrivateKey(block.Bytes)
	case "EC PRIVATE KEY":
		key, err = x509.ParseECPrivateKey(block.Bytes)
	case "PRIVATE KEY":
		key, err = x509.ParsePKCS8PrivateKey(block.Bytes)
	default:
		return unsupported(block.Type)
	}
	if err != nil {
		return malformed(err.Error())
	}
	switch key := key.(type) {
	case ed25519.PrivateKey:
		return fromEd25519(key)
	case *ecdsa.PrivateKey:
		if key.Curve != elliptic.P256() {
			return unsupported("ECDSA on " + key.Curve.Params().Name)
		}
		return fromECDSA(key)
	case *rsa.PrivateKey:
		if key.N.BitLen() < 2048 {
			return unsupported("RSA key of fewer than 2048 bits")
		}
		return fromRSA(key)
	}
	return unsupported("key type")
}

// ParsePublicKeyPEMImpl reads the first public key of a PEM text: PKIX, PKCS #1 RSA, or the key of
// the first certificate.
func ParsePublicKeyPEMImpl[R any](
	notPEM R, unsupported func(string) R, malformed func(string) R,
	fromEd25519 func(ed25519.PublicKey) R, fromECDSA func(*ecdsa.PublicKey) R, fromRSA func(*rsa.PublicKey) R,
	text string,
) R {
	block := firstBlock(text, func(kind string) bool {
		return kind == "PUBLIC KEY" || kind == "RSA PUBLIC KEY" || kind == "CERTIFICATE"
	})
	if block == nil {
		return notPEM
	}
	var key any
	var err error
	switch block.Type {
	case "PUBLIC KEY":
		key, err = x509.ParsePKIXPublicKey(block.Bytes)
	case "RSA PUBLIC KEY":
		key, err = x509.ParsePKCS1PublicKey(block.Bytes)
	case "CERTIFICATE":
		var certificate *x509.Certificate
		certificate, err = x509.ParseCertificate(block.Bytes)
		if err == nil {
			key = certificate.PublicKey
		}
	}
	if err != nil {
		return malformed(err.Error())
	}
	switch key := key.(type) {
	case ed25519.PublicKey:
		return fromEd25519(key)
	case *ecdsa.PublicKey:
		if key.Curve != elliptic.P256() {
			return unsupported("ECDSA on " + key.Curve.Params().Name)
		}
		return fromECDSA(key)
	case *rsa.PublicKey:
		if key.N.BitLen() < 2048 {
			return unsupported("RSA key of fewer than 2048 bits")
		}
		return fromRSA(key)
	}
	return unsupported("key type")
}

func firstBlock(text string, wanted func(string) bool) *pem.Block {
	rest := []byte(text)
	for {
		var block *pem.Block
		block, rest = pem.Decode(rest)
		if block == nil {
			return nil
		}
		if wanted(block.Type) {
			return block
		}
	}
}

func privatePEM(key any) string {
	der, err := x509.MarshalPKCS8PrivateKey(key)
	if err != nil {
		panic(err)
	}
	return string(pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: der}))
}

func publicPEM(key any) string {
	der, err := x509.MarshalPKIXPublicKey(key)
	if err != nil {
		panic(err)
	}
	return string(pem.EncodeToMemory(&pem.Block{Type: "PUBLIC KEY", Bytes: der}))
}

func Ed25519PrivatePEMImpl(key ed25519.PrivateKey) string { return privatePEM(key) }
func ECDSAPrivatePEMImpl(key *ecdsa.PrivateKey) string    { return privatePEM(key) }
func RSAPrivatePEMImpl(key *rsa.PrivateKey) string        { return privatePEM(key) }
func Ed25519PublicPEMImpl(key ed25519.PublicKey) string   { return publicPEM(key) }
func ECDSAPublicPEMImpl(key *ecdsa.PublicKey) string      { return publicPEM(key) }
func RSAPublicPEMImpl(key *rsa.PublicKey) string          { return publicPEM(key) }
