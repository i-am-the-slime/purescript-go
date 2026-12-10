package ffi

import (
	"context"

	"github.com/coreos/go-oidc/v3/oidc"
)

type Context = context.Context

type Provider = *oidc.Provider

// DiscoverImpl reads the issuer's /.well-known/openid-configuration. The issuer in it must be the
// one asked for.
func DiscoverImpl[R any](failed func(string) R, found func(Provider) R, ctx Context, issuer string) R {
	provider, err := oidc.NewProvider(ctx, issuer)
	if err != nil {
		return failed(err.Error())
	}
	return found(provider)
}

func AuthorizationEndpointImpl(provider Provider) string { return provider.Endpoint().AuthURL }

func TokenEndpointImpl(provider Provider) string { return provider.Endpoint().TokenURL }

// VerifyIDTokenImpl checks an ID token's signature against the provider's JWK Set, its issuer,
// its audience (the client id), its expiry and, when nonce isn't empty, its nonce, and answers its
// claims as JSON.
func VerifyIDTokenImpl[R any](failed func(string) R, verified func(string) R, ctx Context, provider Provider, clientID string, nonce string, rawToken string) R {
	token, err := provider.Verifier(&oidc.Config{ClientID: clientID}).Verify(ctx, rawToken)
	if err != nil {
		return failed(err.Error())
	}
	if nonce != "" && token.Nonce != nonce {
		return failed("the nonce is not the one sent")
	}
	var claims rawJSON
	if err := token.Claims(&claims); err != nil {
		return failed(err.Error())
	}
	return verified(string(claims))
}

type rawJSON []byte

func (raw *rawJSON) UnmarshalJSON(data []byte) error {
	*raw = append((*raw)[:0], data...)
	return nil
}
