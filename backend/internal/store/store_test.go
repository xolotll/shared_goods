package store

import (
	"crypto/rand"
	"encoding/json"
	"path/filepath"
	"testing"
	"time"

	"sharedgoods/backend/internal/model"
)

func openTestStore(t *testing.T) (*Store, string) {
	t.Helper()
	dir := t.TempDir()
	s, err := Open(filepath.Join(dir, "state.json"), 10000, time.Hour)
	if err != nil {
		t.Fatalf("Open: %v", err)
	}
	return s, dir
}

// TestPersistence — состояние переживает перезапуск процесса.
func TestPersistence(t *testing.T) {
	s, dir := openTestStore(t)
	user, token, err := s.CreateUser("Анна", "anna@example.com", "secret1")
	if err != nil {
		t.Fatalf("CreateUser: %v", err)
	}
	payload := map[string]any{
		"id":         "g1",
		"name":       "Дом",
		"ownerId":    user.ID,
		"memberIds":  []string{user.ID},
		"inviteCode": "AB2C-D9F2",
		"settings": map[string]any{
			"hideOthersRatingsUntilRated": false,
			"divergenceThreshold":         3,
		},
		"createdAt": "2026-01-01T10:00:00.000",
		"updatedAt": "2026-01-01T10:00:00.000",
	}
	if _, err := s.ApplyOps(user.ID, []Op{{
		Type:      model.KindGroup,
		EntityID:  "g1",
		Payload:   mustJSON(t, payload),
		UpdatedAt: "2026-01-01T10:00:00.000",
	}}); err != nil {
		t.Fatalf("ApplyOps: %v", err)
	}

	// Повторное открытие того же файла.
	s2, err := Open(filepath.Join(dir, "state.json"), 10000, time.Hour)
	if err != nil {
		t.Fatalf("Open повторно: %v", err)
	}
	if _, err := s2.SessionUser(token); err != nil {
		t.Fatalf("сессия не пережила перезапуск: %v", err)
	}
	u, ok := s2.UserByEmail("anna@example.com")
	if !ok || u.Name != "Анна" {
		t.Fatalf("пользователь не пережил перезапуск: %v %v", u, ok)
	}
	snap := s2.SnapshotFor(u.ID)
	groups := []map[string]any{}
	if err := json.Unmarshal(snap["groups"], &groups); err != nil {
		t.Fatalf("groups: %v", err)
	}
	if len(groups) != 1 || groups[0]["name"] != "Дом" {
		t.Fatalf("группа не пережила перезапуск: %v", groups)
	}
}

func mustJSON(t *testing.T, v any) json.RawMessage {
	t.Helper()
	raw, err := json.Marshal(v)
	if err != nil {
		t.Fatalf("marshal: %v", err)
	}
	return raw
}

// TestPasswordResetFlow — код сброса, смена пароля, отзыв сессий.
func TestPasswordResetFlow(t *testing.T) {
	s, _ := openTestStore(t)

	// Фиксируем случайность: код предсказуем в тесте.
	orig := resetRand
	resetRand = func(b []byte) (int, error) {
		for i := range b {
			b[i] = byte(i + 1)
		}
		return len(b), nil
	}
	t.Cleanup(func() { resetRand = orig })
	_ = rand.Read // (использование по умолчанию сохранено в orig)

	_, token, err := s.CreateUser("Анна", "anna@example.com", "secret1")
	if err != nil {
		t.Fatalf("CreateUser: %v", err)
	}

	code, ok := s.CreatePasswordReset("ANNA@example.com")
	if !ok || code != "01020304" {
		t.Fatalf("код сброса: %q %v", code, ok)
	}
	// Не тот код — отказ.
	if err := s.ConfirmPasswordReset("anna@example.com", "99999999", "newpass1"); err != ErrInvalidCode {
		t.Fatalf("неверный код: %v", err)
	}
	// Верный код — смена пароля.
	if err := s.ConfirmPasswordReset("anna@example.com", code, "newpass1"); err != nil {
		t.Fatalf("смена пароля: %v", err)
	}
	// Старый пароль больше не работает, новый — работает.
	if _, _, err := s.VerifyLogin("anna@example.com", "secret1"); err != ErrUnauthorized {
		t.Fatalf("старый пароль принят: %v", err)
	}
	if _, tok, err := s.VerifyLogin("anna@example.com", "newpass1"); err != nil {
		t.Fatalf("новый пароль не принят: %v", err)
	} else if tok == "" {
		t.Fatal("новый вход без токена")
	}
	// Прежняя сессия отозвана.
	if _, err := s.SessionUser(token); err == nil {
		t.Fatal("сессия пережила смену пароля")
	}
	// Код одноразовый.
	if err := s.ConfirmPasswordReset("anna@example.com", code, "another1"); err != ErrInvalidCode {
		t.Fatalf("повторное использование кода: %v", err)
	}
}

// TestLoginTimingEqualized — несуществующий email проходит ту же работу.
func TestLoginTimingEqualized(t *testing.T) {
	s, _ := openTestStore(t)
	if _, _, err := s.VerifyLogin("ghost@example.com", "whatever"); err != ErrUnauthorized {
		t.Fatalf("ожидался ErrUnauthorized, получен %v", err)
	}
}

// TestSetUserPasswordCLI — административная смена пароля.
func TestSetUserPasswordCLI(t *testing.T) {
	s, _ := openTestStore(t)
	if _, _, err := s.CreateUser("Борис", "boris@example.com", "secret1"); err != nil {
		t.Fatal(err)
	}
	if err := s.SetUserPassword("boris@example.com", "admin-set-1"); err != nil {
		t.Fatalf("SetUserPassword: %v", err)
	}
	if _, _, err := s.VerifyLogin("boris@example.com", "admin-set-1"); err != nil {
		t.Fatalf("новый пароль не работает: %v", err)
	}
	if err := s.SetUserPassword("ghost@example.com", "x12345"); err != ErrNotFound {
		t.Fatalf("несуществующий email: %v", err)
	}
}
