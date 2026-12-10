package ffi

import (
	"net/http"
)

// CookieImpl is the value of the request's first cookie of that name.
func CookieImpl[R any](missing R, found func(string) R, name string, request *http.Request) R {
	cookie, err := request.Cookie(name)
	if err != nil {
		return missing
	}
	return found(cookie.Value)
}

// SetCookieTextImpl is a Set-Cookie header value, or "" when Go refuses the name or the value. A
// negative maxAge deletes the cookie; zero leaves Max-Age out, making a session cookie.
func SetCookieTextImpl(name string, value string, path string, domain string, maxAgeSeconds int, secure bool, httpOnly bool, sameSite int) string {
	cookie := &http.Cookie{Name: name, Value: value, Path: path, Domain: domain, MaxAge: maxAgeSeconds, Secure: secure, HttpOnly: httpOnly}
	switch sameSite {
	case 0:
		cookie.SameSite = http.SameSiteLaxMode
	case 1:
		cookie.SameSite = http.SameSiteStrictMode
	default:
		cookie.SameSite = http.SameSiteNoneMode
	}
	if cookie.Valid() != nil {
		return ""
	}
	return cookie.String()
}
