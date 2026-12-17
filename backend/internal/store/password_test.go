package store

import (
	"bytes"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"strings"
	"testing"
)

// pbkdf2Ref — независимая «наивная» реализация RFC 8018 для перекрестной
// проверки основной (написана без оптимизаций, максимально прямо по спецификации).
func pbkdf2Ref(password, salt []byte, iter, keyLen int) []byte {
	hmacSum := func(key, data []byte) []byte {
		m := hmac.New(sha256.New, key)
		m.Write(data)
		return m.Sum(nil)
	}
	var out []byte
	for block := 1; len(out) < keyLen; block++ {
		intBlock := []byte{byte(block >> 24), byte(block >> 16), byte(block >> 8), byte(block)}
		u := hmacSum(password, append(append([]byte{}, salt...), intBlock...))
		t := append([]byte{}, u...)
		for n := 2; n <= iter; n++ {
			u = hmacSum(password, u)
			for i := range t {
				t[i] ^= u[i]
			}
		}
		out = append(out, t...)
	}
	return out[:keyLen]
}

// Векторы сгенерированы .NET Rfc2898DeriveBytes(HMACSHA256) — внешний
// источник, не моя реализация.
func TestPbkdf2AgainstDotNetVectors(t *testing.T) {
	cases := []struct {
		password string
		salt     string
		iter     int
		keyLen   int
		want     string
	}{
		{"password", "salt-salt", 1, 32,
			"e4a879a1a4736d59016ca704a081a08a6e8c0d723a100a1fa01ded91a7ba45ff"},
		{"p@ssw0rd", "shared-goods", 4096, 32,
			"2bccbcd6f51a9c791814ca8fa3fe4556c0eac2dbb46e07773a34daa2b2207ff6"},
		{"passw0rd-long", "0123456789abcdef", 77777, 64,
			"fef9608a09279c0672a80d2b57299ecc8c1185608f9d7cea1b612af47f8d8a93" +
				"86e24fd78349b3c465978c687023bf784cfedd4b96cd6a16ebf1eb163b9a2170"},
	}
	for _, c := range cases {
		got := pbkdf2Key([]byte(c.password), []byte(c.salt), c.iter, c.keyLen)
		if hex.EncodeToString(got) != c.want {
			t.Errorf("pbkdf2Key(%q,%q,%d) = %x, want %s",
				c.password, c.salt, c.iter, got, c.want)
		}
	}
}

func TestPbkdf2MatchesNaiveReference(t *testing.T) {
	passwords := []string{"", "a", "secret1", "пароль-長い-🌍", strings.Repeat("x", 300)}
	for _, pw := range passwords {
		for _, iter := range []int{1, 2, 3, 7, 100} {
			for _, keyLen := range []int{1, 16, 32, 33, 64} {
				a := pbkdf2Key([]byte(pw), []byte("some-salt"), iter, keyLen)
				b := pbkdf2Ref([]byte(pw), []byte("some-salt"), iter, keyLen)
				if !bytes.Equal(a, b) {
					t.Fatalf("pbkdf2Key(%q, iter=%d, len=%d) = %x, ref = %x",
						pw, iter, keyLen, a, b)
				}
			}
		}
	}
}

func TestPasswordHashRoundtrip(t *testing.T) {
	h := HashPassword("secret1", 20000)
	if !strings.HasPrefix(h, "pbkdf2$20000$") {
		t.Fatalf("неожиданный формат хеша: %s", h)
	}
	if !VerifyPassword("secret1", h) {
		t.Error("VerifyPassword отклонил верный пароль")
	}
	if VerifyPassword("secret2", h) {
		t.Error("VerifyPassword принял неверный пароль")
	}
	// Хеш содержит соль => два вызова дают разные строки.
	if HashPassword("secret1", 20000) == h {
		t.Error("соль не случайная: два хеша совпали")
	}
	if VerifyPassword("secret1", "мусор") || VerifyPassword("secret1", "") {
		t.Error("VerifyPassword принял мусорный хеш")
	}
	// DummyHash должен проходить полную стоимость проверки.
	if !strings.HasPrefix(DummyHash(), "pbkdf2$") {
		t.Error("DummyHash не в формате pbkdf2")
	}
	_ = VerifyPassword("x", DummyHash())
}

func TestValidPasswordLength(t *testing.T) {
	if ValidPasswordLength("12345") {
		t.Error("пароль из 5 символов не должен проходить")
	}
	if !ValidPasswordLength("secret1") {
		t.Error("пароль из 7 символов должен проходить")
	}
	if ValidPasswordLength(strings.Repeat("x", 129)) {
		t.Error("пароль длиннее 128 символов не должен проходить")
	}
}
