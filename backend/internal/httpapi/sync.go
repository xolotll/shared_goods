package httpapi

import (
	"net/http"
	"time"

	"sharedgoods/backend/internal/model"
	"sharedgoods/backend/internal/store"
)

// GET /v1/sync → полный снимок данных пользователя
// (только его группы, участники и данные этих групп).
func (s *Server) handleSyncSnapshot(w http.ResponseWriter, _ *http.Request, user model.User) {
	writeJSON(w, http.StatusOK, s.st.SnapshotFor(user.ID))
}

// POST /v1/sync/ops {ops:[...]} → {results:[...]}
// Операции применяются по одной; каждая проверяется на права доступа
// и валидность. Отклоненная операция помечается "rejected" — клиент
// выбрасывает ее из очереди и продолжает работу.
func (s *Server) handleSyncOps(w http.ResponseWriter, r *http.Request, user model.User) {
	// Лимит по токену: защита от зацикленных клиентов.
	if !s.limiter.Allow("tok:"+user.ID, syncPerMinute, time.Minute) {
		writeError(w, http.StatusTooManyRequests, "rate_limited", "too many requests")
		return
	}
	var req struct {
		Ops []store.Op `json:"ops"`
	}
	if err := readJSON(w, r, &req, opsMaxBodyBytes); err != nil {
		writeError(w, http.StatusBadRequest, "bad_request", "invalid JSON body")
		return
	}
	if len(req.Ops) > opsPerBatch {
		writeError(w, http.StatusBadRequest, "validation", "too many ops in batch")
		return
	}
	if len(req.Ops) == 0 {
		writeJSON(w, http.StatusOK, map[string]any{"results": []store.OpResult{}})
		return
	}
	results, err := s.st.ApplyOps(user.ID, req.Ops)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "internal error")
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"results": results})
}
