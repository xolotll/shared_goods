// Package store содержит хранилище состояния бэкенда и криптографию паролей.
package store

import (
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"strconv"
	"strings"
)

// PBKDF2-HMAC-SHA256 (RFC 8018). Итерации зафиксированы в самом хеше,
// поэтому изменение стоимости в конфигурации не ломает старые пароли.
//
// Формат: pbkdf2$<iterations>$<hex(salt)>$<hex(key)>
const (
	pbkdf2Scheme    = "pbkdf2"
	saltLen         = 16
	keyLen          = 32
	defaultIters    = 600000 // OWASP-рекомендация для PBKDF2-HMAC-SHA256
	minPasswordLen  = 6     // как в валидации клиента
	maxPasswordLen   = 128
)

// pbkdf2Key вычисляет PBKDF2 (RFC 8018) с HMAC-SHA256 в качестве PRF.
func pbkdf2Key(password, salt []byte, iter, keyLen int) []byte {
	prf := hmac.New(sha256.New, password)
	hashLen := prf.Size()
	numBlocks := (keyLen + hashLen - 1) / hashLen
	var buf [4]byte
	dk := make([]byte, 0, numBlocks*hashLen)
	u := make([]byte, hashLen)
	for block := 1; block <= numBlocks; block++ {
		// U1 = PRF(P, S || INT(i)); Ui = PRF(P, U(i-1))
		prf.Reset()
		prf.Write(salt)
		buf[0] = byte(block >> 24)
		buf[1] = byte(block >> 16)
		buf[2] = byte(block >> 8)
		buf[3] = byte(block)
		prf.Write(buf[:4])
		dk = prf.Sum(dk)
		t := dk[len(dk)-hashLen:]
		copy(u, t)
		// T_i = U1 ^ U2 ^ ... ^ Uc
		for n := 2; n <= iter; n++ {
			prf.Reset()
			prf.Write(u)
			u = u[:0]
			u = prf.Sum(u)
			for x := range u {
				t[x] ^= u[x]
			}
		}
	}
	return dk[:keyLen]
}

// HashPassword подбирает случайную соль и вычисляет хеш в формате
// pbkdf2$<iter>$<hex salt>$<hex key>. Паникует при сбое CSPRNG —
// это фатальная ошибка окружения.
func HashPassword(password string, iterations int) string {
	if iterations < 10000 {
		iterations = defaultIters
	}
	salt := make([]byte, saltLen)
	if _, err := rand.Read(salt); err != nil {
		panic(fmt.Sprintf("crypto/rand недоступен: %v", err))
	}
	key := pbkdf2Key([]byte(password), salt, iterations, keyLen)
	return fmt.Sprintf("%s$%d$%s$%s", pbkdf2Scheme, iterations,
		hex.EncodeToString(salt), hex.EncodeToString(key))
}

// VerifyPassword сверяет пароль с хешем в постоянном времени.
// Возвращает false для хешей неизвестного формата.
func VerifyPassword(password, encoded string) bool {
	parts := strings.Split(encoded, "$")
	if len(parts) != 4 || parts[0] != pbkdf2Scheme {
		return false
	}
	iter, err := strconv.Atoi(parts[1])
	if err != nil || iter < 1 || iter > 10_000_000 {
		return false
	}
	salt, err := hex.DecodeString(parts[2])
	if err != nil {
		return false
	}
	want, err := hex.DecodeString(parts[3])
	if err != nil {
		return false
	}
	got := pbkdf2Key([]byte(password), salt, iter, len(want))
	return hmac.Equal(got, want)
}

// ValidPasswordLength проверяет длину пароля (границы — как на клиенте,
// верхняя — защита от неограниченных входных данных).
func ValidPasswordLength(pw string) bool {
	return len(pw) >= minPasswordLen && len(pw) <= maxPasswordLen
}

// DummyHash — заранее вычисленный хеш для «пустой» проверки, чтобы
// ответ на вход для несуществующего email не отличался по времени.
func DummyHash() string {
	// Детерминированный «мусорный» хеш: pbkdf2$600000$<salt>$<key>.
	// Значение не соответствует никакому паролю, который кто-то введет,
	// но стоимость проверки такая же, как у настоящего хеша.
	return "pbkdf2$600000$00000000000000000000000000000000$" +
		"0000000000000000000000000000000000000000000000000000000000000000"
}
