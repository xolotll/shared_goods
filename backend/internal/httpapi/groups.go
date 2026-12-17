package httpapi

import (
	"net/http"
	"strings"
	"time"

	"sharedgoods/backend/internal/model"
	"sharedgoods/backend/internal/store"
)

// POST /v1/groups/join {code} → {group} | 409 already_member | 404 not_found
// Единственная «RPC»-операция поверх протокола синхронизации: до входа
// в группу клиент не может найти ее по коду (данных группы у него нет).
// Лимит по пользователю — защита от перебора кодов.
func (s *Server) handleJoinGroup(w http.ResponseWriter, r *http.Request, user model.User) {
	if !s.limiter.Allow("join:"+user.ID, joinPerMinute, time.Minute) {
		writeError(w, http.StatusTooManyRequests, "rate_limited", "too many attempts")
		return
	}
	var req struct {
		Code string `json:"code"`
	}
	if err := readJSON(w, r, &req, authMaxBodyBytes); err != nil {
		writeError(w, http.StatusBadRequest, "bad_request", "invalid JSON body")
		return
	}
	code := strings.TrimSpace(req.Code)
	if code == "" || len(code) > 64 {
		writeError(w, http.StatusBadRequest, "validation", "invalid invite code")
		return
	}
	group, alreadyMember, err := s.st.JoinGroup(user.ID, code)
	switch {
	case err == store.ErrNotFound:
		writeError(w, http.StatusNotFound, "not_found", "group not found")
		return
	case err != nil:
		storeError(w, err)
		return
	}
	// И новый вход, и «уже участник» — 200: операция идемпотентна,
	// группа в обоих случаях возвращается клиенту.
	writeJSON(w, http.StatusOK, map[string]any{
		"group":         group,
		"alreadyMember": alreadyMember,
	})
}
