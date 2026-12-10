package ffi

import (
	"crypto/rand"
	"crypto/subtle"
	"encoding/base64"
	"fmt"
	"math"
	"strings"

	"golang.org/x/crypto/argon2"
	"golang.org/x/crypto/bcrypt"
)

// HashArgon2idImpl hashes with argon2id and a fresh 16-byte salt into a PHC string:
// $argon2id$v=19$m=19456,t=2,p=1$<salt>$<hash>, the salt and hash in unpadded standard base64.
func HashArgon2idImpl(memoryKiB int, iterations int, parallelism int, password string) string {
	salt := make([]byte, 16)
	rand.Read(salt)
	key := argon2.IDKey([]byte(password), salt, uint32(iterations), uint32(memoryKiB), uint8(parallelism), 32)
	return fmt.Sprintf("$argon2id$v=%d$m=%d,t=%d,p=%d$%s$%s", argon2.Version, memoryKiB, iterations, parallelism,
		base64.RawStdEncoding.EncodeToString(salt), base64.RawStdEncoding.EncodeToString(key))
}


type argon2Parameters struct {
	memory, iterations uint32
	parallelism        uint8
	salt, key          []byte
}

func parseArgon2id(encoded string) (argon2Parameters, bool) {
	parts := strings.Split(encoded, "$")
	var parameters argon2Parameters
	var version int
	if len(parts) != 6 || parts[1] != "argon2id" {
		return parameters, false
	}
	if _, err := fmt.Sscanf(parts[2], "v=%d", &version); err != nil || version != argon2.Version {
		return parameters, false
	}
	var parallelism uint32
	if _, err := fmt.Sscanf(parts[3], "m=%d,t=%d,p=%d", &parameters.memory, &parameters.iterations, &parallelism); err != nil {
		return parameters, false
	}
	if parallelism == 0 || parallelism > 255 || parameters.iterations == 0 {
		return parameters, false
	}
	parameters.parallelism = uint8(parallelism)
	salt, errSalt := base64.RawStdEncoding.DecodeString(parts[4])
	key, errKey := base64.RawStdEncoding.DecodeString(parts[5])
	if errSalt != nil || errKey != nil || len(key) == 0 {
		return parameters, false
	}
	parameters.salt, parameters.key = salt, key
	return parameters, true
}

// VerifyImpl checks a password against an argon2id PHC string or a bcrypt hash ($2a$, $2b$, $2y$)
// in constant time: 1 when it matches, 0 when it doesn't, -1 when the hash is neither.
func VerifyImpl(password string, encoded string) int {
	if strings.HasPrefix(encoded, "$2") {
		if _, err := bcrypt.Cost([]byte(encoded)); err != nil {
			return -1
		}
		if bcrypt.CompareHashAndPassword([]byte(encoded), []byte(password)) == nil {
			return 1
		}
		return 0
	}
	parameters, ok := parseArgon2id(encoded)
	if !ok {
		return -1
	}
	key := argon2.IDKey([]byte(password), parameters.salt, parameters.iterations, parameters.memory, parameters.parallelism, uint32(len(parameters.key)))
	return subtle.ConstantTimeCompare(key, parameters.key)
}



// IntOfImpl rounds a whole number of kibibytes.
func IntOfImpl(number float64) int { return int(math.Round(number)) }
