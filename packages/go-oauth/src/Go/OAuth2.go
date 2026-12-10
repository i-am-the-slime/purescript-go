package ffi

import (
	"context"
	"errors"

	"golang.org/x/oauth2"
)

type Context = context.Context

func config(clientID, clientSecret, authURL, tokenURL, redirectURL string, scopes []string) *oauth2.Config {
	return &oauth2.Config{
		ClientID:     clientID,
		ClientSecret: clientSecret,
		Endpoint:     oauth2.Endpoint{AuthURL: authURL, TokenURL: tokenURL},
		RedirectURL:  redirectURL,
		Scopes:       scopes,
	}
}

func NewVerifierImpl() string { return oauth2.GenerateVerifier() }

// AuthorizationURLImpl is where to send the user: the authorization code flow with PKCE (S256)
// and the state to check when they come back.
func AuthorizationURLImpl(clientID, clientSecret, authURL, tokenURL, redirectURL string, scopes []string, state string, verifier string) string {
	return config(clientID, clientSecret, authURL, tokenURL, redirectURL, scopes).
		AuthCodeURL(state, oauth2.AccessTypeOffline, oauth2.S256ChallengeOption(verifier))
}

// tokens hands the token response to the PureScript side positionally: access token, refresh token
// ("" without one), ID token ("" without one) and expiry in Unix seconds (0 without one).
func tokens[R any](failed func(string) func(string) R, received func(string) func(string) func(string) func(float64) R, token *oauth2.Token, err error) R {
	if err != nil {
		var retrieve *oauth2.RetrieveError
		if errors.As(err, &retrieve) {
			return failed(retrieve.ErrorCode)(retrieve.ErrorDescription)
		}
		return failed("")(err.Error())
	}
	idToken, _ := token.Extra("id_token").(string)
	expiry := 0.0
	if !token.Expiry.IsZero() {
		expiry = float64(token.Expiry.Unix())
	}
	return received(token.AccessToken)(token.RefreshToken)(idToken)(expiry)
}

// ExchangeImpl trades the code the user came back with for tokens, proving the PKCE verifier.
func ExchangeImpl[R any](
	failed func(string) func(string) R, received func(string) func(string) func(string) func(float64) R,
	ctx Context, clientID, clientSecret, authURL, tokenURL, redirectURL string, scopes []string, code string, verifier string,
) R {
	token, err := config(clientID, clientSecret, authURL, tokenURL, redirectURL, scopes).
		Exchange(ctx, code, oauth2.VerifierOption(verifier))
	return tokens(failed, received, token, err)
}

// RefreshImpl trades a refresh token for fresh tokens.
func RefreshImpl[R any](
	failed func(string) func(string) R, received func(string) func(string) func(string) func(float64) R,
	ctx Context, clientID, clientSecret, authURL, tokenURL, redirectURL string, scopes []string, refreshToken string,
) R {
	source := config(clientID, clientSecret, authURL, tokenURL, redirectURL, scopes).
		TokenSource(ctx, &oauth2.Token{RefreshToken: refreshToken})
	token, err := source.Token()
	return tokens(failed, received, token, err)
}
