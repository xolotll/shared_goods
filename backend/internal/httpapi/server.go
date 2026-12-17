// Package httpapi — HTTP-интерфейс бэкенда (JSON API v1).
package httpapi

import (
	"log"
	"net/http"
	"os"
	"strings"
	"time"

	"sharedgoods/backend/internal/config"
	"sharedgoods/backend/internal/model"
	"sharedgoods/backend/internal/store"
)

// Лимиты запросов (скользящее окно).
const (
	authIPPerMinute = 15 // register/login/reset с одного IP
	syncPerMinute   = 300
	uploadPerMinute = 20
	fileGetPerMinute = 600
	joinPerMinute   = 10 // вход по коду приглашения (перебор кодов)
	opsPerBatch     = 2000
	opsMaxBodyBytes = 8 << 20 // 8 МБ
	authMaxBodyBytes = 8 << 10 // 8 КБ
)

// Server — HTTP-сервер бэкенда.
type Server struct {
	cfg     config.Config
	st      *store.Store
	limiter *Limiter
	mux     *http.ServeMux
}

// New собирает сервер поверх хранилища.
func New(cfg config.Config, st *store.Store) *Server {
	if cfg.WebDir != "" {
		if info, err := os.Stat(cfg.WebDir); err != nil || !info.IsDir() {
			log.Printf("SG_WEB_DIR %q недоступен — раздача web-версии выключена", cfg.WebDir)
			cfg.WebDir = ""
		}
	}
	s := &Server{
		cfg:     cfg,
		st:      st,
		limiter: NewLimiter(),
		mux:     http.NewServeMux(),
	}
	s.routes()
	return s
}

func (s *Server) routes() {
	s.mux.HandleFunc("GET /v1/health", s.handleHealth)

	// Аутентификация: без токена, лимит по IP против перебора.
	s.mux.HandleFunc("POST /v1/auth/register", s.ipLimited(authIPPerMinute, s.handleRegister))
	s.mux.HandleFunc("POST /v1/auth/login", s.ipLimited(authIPPerMinute, s.handleLogin))
	s.mux.HandleFunc("POST /v1/auth/reset-password", s.ipLimited(authIPPerMinute, s.handleResetPassword))
	s.mux.HandleFunc("POST /v1/auth/confirm-reset", s.ipLimited(authIPPerMinute, s.handleConfirmReset))

	// Сессия.
	s.mux.Handle("GET /v1/auth/me", s.authed(s.handleMe))
	s.mux.Handle("POST /v1/auth/logout", s.authed(s.handleLogout))

	// Группы: вход по коду приглашения — RPC (данные группы до входа не видны).
	s.mux.Handle("POST /v1/groups/join", s.authed(s.handleJoinGroup))

	// Синхронизация.
	s.mux.Handle("GET /v1/sync", s.authed(s.handleSyncSnapshot))
	s.mux.Handle("POST /v1/sync/ops", s.authed(s.handleSyncOps))

	// Фото товаров и аватары.
	s.mux.Handle("POST /v1/files", s.authed(s.handleFileUpload))
	s.mux.HandleFunc("GET /v1/files/{name}", s.handleFileGet)

	// Web-версия приложения (результат `flutter build web`) с того же
	// origin, что и API: SG_WEB_DIR. Один бинарник раздает и приложение,
	// и API — без CORS; устройства в локальной сети получают всё с
	// одного адреса.
	if s.cfg.WebDir != "" {
		s.mux.HandleFunc("GET /{$}", s.handleWebIndex)
		s.mux.HandleFunc("GET /", s.handleWebStatic)
	}
}

// Handler — итоговый обработчик с цепочкой middleware.
func (s *Server) Handler() http.Handler {
	var h http.Handler = s.mux
	h = corsMiddleware(h, s.cfg.CORSOrigins)
	h = secureHeadersMiddleware(h)
	h = logMiddleware(h)
	h = recoverMiddleware(h)
	return h
}

// authed требует Bearer-токен и передает пользователя дальше; лимит — по токену.
func (s *Server) authed(h func(http.ResponseWriter, *http.Request, model.User)) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		token := bearerToken(r)
		if token == "" {
			writeError(w, http.StatusUnauthorized, "unauthorized", "missing bearer token")
			return
		}
		user, err := s.st.SessionUser(token)
		if err != nil {
			writeError(w, http.StatusUnauthorized, "unauthorized", "invalid or expired token")
			return
		}
		h(w, r, user)
	})
}

func bearerToken(r *http.Request) string {
	raw := r.Header.Get("Authorization")
	const prefix = "bearer "
	if len(raw) > len(prefix) && strings.EqualFold(raw[:len(prefix)], prefix) {
		return strings.TrimSpace(raw[len(prefix):])
	}
	return ""
}

// ipLimited — лимит по IP (защита от перебора учетных данных).
func (s *Server) ipLimited(max int, h http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if !s.limiter.Allow("ip:"+clientIP(r, s.cfg.TrustProxy), max, time.Minute) {
			writeError(w, http.StatusTooManyRequests, "rate_limited", "too many requests")
			return
		}
		h(w, r)
	}
}

func (s *Server) handleHealth(w http.ResponseWriter, _ *http.Request) {
	writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
}

// corsMiddleware включает CORS только для явно перечисленных origins
// (нужно лишь для web-версии приложения; мобильным приложениям не требуется).
func corsMiddleware(next http.Handler, origins []string) http.Handler {
	allowed := map[string]bool{}
	for _, o := range origins {
		allowed[strings.ToLower(strings.TrimRight(o, "/"))] = true
	}
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if len(allowed) > 0 && r.Method == http.MethodOptions {
			origin := strings.ToLower(r.Header.Get("Origin"))
			if allowed[origin] {
				h := w.Header()
				h.Set("Access-Control-Allow-Origin", r.Header.Get("Origin"))
				h.Set("Vary", "Origin")
				h.Set("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
				h.Set("Access-Control-Allow-Headers", "Authorization, Content-Type")
				h.Set("Access-Control-Max-Age", "600")
			}
			w.WriteHeader(http.StatusNoContent)
			return
		}
		if len(allowed) > 0 {
			origin := strings.ToLower(r.Header.Get("Origin"))
			if allowed[origin] {
				h := w.Header()
				h.Set("Access-Control-Allow-Origin", r.Header.Get("Origin"))
				h.Set("Vary", "Origin")
			}
		}
		next.ServeHTTP(w, r)
	})
}
