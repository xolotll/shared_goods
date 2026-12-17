package httpapi

import (
	"log"
	"net/http"
	"strings"

	"sharedgoods/backend/internal/model"
	"sharedgoods/backend/internal/store"
)

// POST /v1/auth/register {name, email, password} → {token, user}
func (s *Server) handleRegister(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Name     string `json:"name"`
		Email    string `json:"email"`
		Password string `json:"password"`
	}
	if err := readJSON(w, r, &req, authMaxBodyBytes); err != nil {
		writeError(w, http.StatusBadRequest, "bad_request", "invalid JSON body")
		return
	}
	name := strings.TrimSpace(req.Name)
	email := strings.ToLower(strings.TrimSpace(req.Email))
	if name == "" || len(name) > 100 {
		writeError(w, http.StatusBadRequest, "validation", "name must be 1..100 characters")
		return
	}
	if !store.ValidEmail(email) {
		writeError(w, http.StatusBadRequest, "validation", "invalid email")
		return
	}
	if !store.ValidPasswordLength(req.Password) {
		writeError(w, http.StatusBadRequest, "validation",
			"password must be 6..128 characters")
		return
	}
	user, token, err := s.st.CreateUser(name, email, req.Password)
	if err != nil {
		storeError(w, err)
		return
	}
	log.Printf("Зарегистрирован пользователь %s (%s)", user.ID, user.Email)
	writeJSON(w, http.StatusCreated, map[string]any{"token": token, "user": user})
}

// POST /v1/auth/login {email, password} → {token, user}
func (s *Server) handleLogin(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Email    string `json:"email"`
		Password string `json:"password"`
	}
	if err := readJSON(w, r, &req, authMaxBodyBytes); err != nil {
		writeError(w, http.StatusBadRequest, "bad_request", "invalid JSON body")
		return
	}
	email := strings.ToLower(strings.TrimSpace(req.Email))
	if !store.ValidEmail(email) {
		// Тот же ответ, что и для неверного пароля: не раскрываем существование email.
		storeError(w, store.ErrUnauthorized)
		return
	}
	user, token, err := s.st.VerifyLogin(email, req.Password)
	if err != nil {
		storeError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"token": token, "user": user})
}

// GET /v1/auth/me → {user}
func (s *Server) handleMe(w http.ResponseWriter, _ *http.Request, user model.User) {
	writeJSON(w, http.StatusOK, map[string]any{"user": user})
}

// POST /v1/auth/logout → 204 (сессия отзывается)
func (s *Server) handleLogout(w http.ResponseWriter, r *http.Request, _ model.User) {
	s.st.DeleteSession(bearerToken(r))
	w.WriteHeader(http.StatusNoContent)
}

// POST /v1/auth/reset-password {email} → 202 всегда (не раскрываем,
// есть ли аккаунт). Код сброса печатается в лог сервера — его передает
// пользователю администратор (бэкенд не отправляет почту).
func (s *Server) handleResetPassword(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Email string `json:"email"`
	}
	if err := readJSON(w, r, &req, authMaxBodyBytes); err != nil {
		writeError(w, http.StatusBadRequest, "bad_request", "invalid JSON body")
		return
	}
	email := strings.ToLower(strings.TrimSpace(req.Email))
	if !store.ValidEmail(email) {
		// Ничем не отличается от ответа для существующего адреса.
		writeJSON(w, http.StatusAccepted, map[string]string{"status": "ok"})
		return
	}
	if code, ok := s.st.CreatePasswordReset(email); ok {
		log.Printf("Код сброса пароля для %s: %s (действует 1 час; передайте его пользователю)", email, code)
	}
	writeJSON(w, http.StatusAccepted, map[string]string{"status": "ok"})
}

// POST /v1/auth/confirm-reset {email, code, newPassword} → 202 | 400 invalid_code
func (s *Server) handleConfirmReset(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Email        string `json:"email"`
		Code         string `json:"code"`
		NewPassword  string `json:"newPassword"`
	}
	if err := readJSON(w, r, &req, authMaxBodyBytes); err != nil {
		writeError(w, http.StatusBadRequest, "bad_request", "invalid JSON body")
		return
	}
	email := strings.ToLower(strings.TrimSpace(req.Email))
	if !store.ValidEmail(email) || !store.ValidPasswordLength(req.NewPassword) {
		writeError(w, http.StatusBadRequest, "invalid_code", "invalid code")
		return
	}
	if err := s.st.ConfirmPasswordReset(email, req.Code, req.NewPassword); err != nil {
		storeError(w, err)
		return
	}
	log.Printf("Пароль обновлен через код сброса: %s", email)
	writeJSON(w, http.StatusAccepted, map[string]string{"status": "ok"})
}
