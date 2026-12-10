package ffi

import (
	"crypto/tls"
	"crypto/x509"
)

type TLSConfig = *tls.Config

type Certificate = tls.Certificate

// CertificateFromPEMImpl pairs a certificate chain with its private key, both PEM.
func CertificateFromPEMImpl[R any](failed func(error) R, made func(Certificate) R, certificatePEM string, keyPEM string) R {
	certificate, err := tls.X509KeyPair([]byte(certificatePEM), []byte(keyPEM))
	if err != nil {
		return failed(err)
	}
	return made(certificate)
}

func CertificateFromFilesImpl[R any](failed func(error) R, made func(Certificate) R, certificateFile string, keyFile string) R {
	certificate, err := tls.LoadX509KeyPair(certificateFile, keyFile)
	if err != nil {
		return failed(err)
	}
	return made(certificate)
}

func version(minimum int) uint16 {
	if minimum >= 13 {
		return tls.VersionTLS13
	}
	return tls.VersionTLS12
}

// ServerConfigImpl serves the certificates, picking one by SNI, from TLS 1.2 or 1.3 on. Go's
// defaults choose the cipher suites: only AEAD suites with forward secrecy for 1.2.
func ServerConfigImpl(certificates []Certificate, minimum int) TLSConfig {
	return &tls.Config{Certificates: certificates, MinVersion: version(minimum)}
}

// ClientConfigImpl trusts the system's roots, or only the PEM roots when there are some, and
// presents the certificates for mutual TLS. It answers nil when a root doesn't parse.
func ClientConfigImpl[R any](failed func(string) R, made func(TLSConfig) R, rootsPEM []string, certificates []Certificate, minimum int) R {
	config := &tls.Config{Certificates: certificates, MinVersion: version(minimum)}
	if len(rootsPEM) > 0 {
		pool := x509.NewCertPool()
		for _, root := range rootsPEM {
			if !pool.AppendCertsFromPEM([]byte(root)) {
				return failed(root)
			}
		}
		config.RootCAs = pool
	}
	return made(config)
}
