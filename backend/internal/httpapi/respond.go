package httpapi

import (
	"encoding/json"
	"errors"
	"net/http"

	"sharedgoods/backend/internal/store"
)

// writeJSON отправляет ответ с строгим Content-Type и запретом кэширования.
func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Header().Set("Cache-Control", "no-store")
	w.WriteHeader(status)
	enc := json.NewEncoder(w)
	enc.Encode(v)
}

// writeError отправляет ошибку в формате {"error":{"code":..., "message":...}}.
// message — нейтральный, без деталей внутреннего устройства.
func writeError(w http.ResponseWriter, status int, code, message string) {
	writeJSON(w, status, map[string]any{
		"error": map[string]string{"code": code, "message": message},
	})
}

// readJSON читает тело запроса (с ограничением размера) в dst.
func readJSON(w http.ResponseWriter, r *http.Request, dst any, maxBytes int64) error {
	r.Body = http.MaxBytesReader(w, r.Body, maxBytes)
	dec := json.NewDecoder(r.Body)
	if err := dec.Decode(dst); err != nil {
		return err
	}
	return nil
}

// storeError переводит ошибки хранилища в HTTP-коды.
func storeError(w http.ResponseWriter, err error) {
	switch {
	case errors.Is(err, store.ErrEmailTaken):
		writeError(w, http.StatusConflict, "email_taken",
			"account with this email already exists")
	case errors.Is(err, store.ErrUnauthorized):
		writeError(w, http.StatusUnauthorized, "invalid_credentials",
			"invalid email or password")
	case errors.Is(err, store.ErrNotFound):
		writeError(w, http.StatusNotFound, "not_found", "not found")
	case errors.Is(err, store.ErrAlreadyMember):
		writeError(w, http.StatusConflict, "already_member", "already a member")
	case errors.Is(err, store.ErrInvalidCode):
		writeError(w, http.StatusBadRequest, "invalid_code", "invalid code")
	case errors.Is(err, store.ErrValidation):
		writeError(w, http.StatusBadRequest, "validation", "invalid payload")
	default:
		writeError(w, http.StatusInternalServerError, "internal", "internal error")
	}
}
