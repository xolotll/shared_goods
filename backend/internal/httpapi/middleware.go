package httpapi

import (
	"log"
	"net"
	"net/http"
	"sync"
	"time"
)

// Limiter — простой in-memory rate limiter со скользящим окном.
// Для сервера уровня «группа друзей» достаточно; перезапуск обнуляет счетчики.
type Limiter struct {
	mu    sync.Mutex
	seen  map[string][]time.Time
	prune time.Time
}

// NewLimiter создает лимитер.
func NewLimiter() *Limiter {
	return &Limiter{seen: map[string][]time.Time{}, prune: time.Now()}
}

// Allow пропускает запрос, если за окно window было меньше max обращений с ключа key.
func (l *Limiter) Allow(key string, max int, window time.Duration) bool {
	now := time.Now()
	l.mu.Lock()
	defer l.mu.Unlock()

	// Периодическая очистка протухших ключей.
	if now.Sub(l.prune) > time.Minute {
		for k, ts := range l.seen {
			alive := ts[:0]
			for _, t := range ts {
				if now.Sub(t) < window {
					alive = append(alive, t)
				}
			}
			if len(alive) == 0 {
				delete(l.seen, k)
			} else {
				l.seen[k] = alive
			}
		}
		l.prune = now
	}

	ts := l.seen[key]
	alive := ts[:0]
	for _, t := range ts {
		if now.Sub(t) < window {
			alive = append(alive, t)
		}
	}
	if len(alive) >= max {
		l.seen[key] = alive
		return false
	}
	l.seen[key] = append(alive, now)
	return true
}

// clientIP возвращает адрес клиента. За доверенным обратным прокси
// (cfg.TrustProxy) берется первый X-Forwarded-For, иначе — RemoteAddr.
// Заголовок не читается, если прокси не настроен: иначе его подделывают.
func clientIP(r *http.Request, trustProxy bool) string {
	if trustProxy {
		if xff := r.Header.Get("X-Forwarded-For"); xff != "" {
			first := xff
			for i := 0; i < len(xff); i++ {
				if xff[i] == ',' {
					first = xff[:i]
					break
				}
			}
			if host := normalizeHost(first); host != "" {
				return host
			}
		}
	}
	return normalizeHost(r.RemoteAddr)
}

func normalizeHost(addr string) string {
	host, _, err := net.SplitHostPort(addr)
	if err != nil {
		return addr
	}
	return host
}

// statusRecorder — ResponseWriter, запоминающий статус для лога.
type statusRecorder struct {
	http.ResponseWriter
	status int
}

func (r *statusRecorder) WriteHeader(code int) {
	r.status = code
	r.ResponseWriter.WriteHeader(code)
}

// logMiddleware пишет по одной строке на запрос. Токены и пароли в лог не попадают.
func logMiddleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		rec := &statusRecorder{ResponseWriter: w, status: http.StatusOK}
		start := time.Now()
		next.ServeHTTP(rec, r)
		log.Printf("%s %s %d %s %s",
			r.Method, r.URL.Path, rec.status, time.Since(start), clientIP(r, false))
	})
}

// recoverMiddleware не дает панике уронить сервер.
func recoverMiddleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		defer func() {
			if err := recover(); err != nil {
				log.Printf("ПАНИКА на %s %s: %v", r.Method, r.URL.Path, err)
				writeError(w, http.StatusInternalServerError,
					"internal", "internal error")
			}
		}()
		next.ServeHTTP(w, r)
	})
}

// secureHeadersMiddleware ставит защитные заголовки на все ответы.
func secureHeadersMiddleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		h := w.Header()
		h.Set("X-Content-Type-Options", "nosniff")
		h.Set("X-Frame-Options", "DENY")
		h.Set("Referrer-Policy", "no-referrer")
		next.ServeHTTP(w, r)
	})
}
