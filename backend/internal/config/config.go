// Package config читает настройки сервера из переменных окружения.
package config

import (
	"os"
	"strconv"
	"strings"
	"time"
)

// Config — настройки сервера. Все значения имеют безопасные значения
// по умолчанию; для тонкой настройки достаточно переменных окружения.
type Config struct {
	// Addr — адрес, который слушает сервер (SG_ADDR, по умолчанию ":8080").
	Addr string
	// DataDir — каталог данных: state.json и загруженные фото
	// (SG_DATA_DIR, по умолчанию "./data").
	DataDir string
	// CORSOrigins — origins, которым разрешен доступ из браузера
	// (SG_CORS_ORIGINS, список через запятую; пусто — CORS выключен:
	// мобильным приложениям он не нужен).
	CORSOrigins []string
	// SessionTTL — срок жизни сессии (SG_SESSION_TTL, по умолчанию 2160h = 90 дней).
	SessionTTL time.Duration
	// PBKDF2Iterations — стоимость хеширования паролей
	// (SG_PBKDF2_ITERATIONS, по умолчанию 600000 — рекомендация OWASP).
	PBKDF2Iterations int
	// MaxUploadBytes — максимальный размер загружаемого фото
	// (SG_MAX_UPLOAD_MB, по умолчанию 5 МБ).
	MaxUploadBytes int64
	// TrustProxy — доверять ли X-Forwarded-For (за nginx с прокси-заголовками;
	// SG_TRUST_PROXY=1). Без прокси не включайте: заголовок подделывается.
	TrustProxy bool
	// WebDir — каталог со static-файлами web-версии приложения (результат
	// `flutter build web`). SG_WEB_DIR, по умолчанию пусто — раздача выключена.
	// При включении PWA доступна с того же origin, что и API: устройству в
	// локальной сети не нужны ни CORS, ни HTTPS.
	WebDir string
}

// FromEnv собирает конфигурацию из окружения.
func FromEnv() Config {
	cfg := Config{
		Addr:            envOr("SG_ADDR", ":8080"),
		DataDir:         envOr("SG_DATA_DIR", "./data"),
		SessionTTL:      envDurationOr("SG_SESSION_TTL", 2160*time.Hour),
		PBKDF2Iterations: envIntOr("SG_PBKDF2_ITERATIONS", 600000),
		MaxUploadBytes:  int64(envIntOr("SG_MAX_UPLOAD_MB", 5)) * 1024 * 1024,
		TrustProxy:      envBoolOr("SG_TRUST_PROXY", false),
		WebDir:          envOr("SG_WEB_DIR", ""),
	}
	if raw := strings.TrimSpace(os.Getenv("SG_CORS_ORIGINS")); raw != "" {
		for _, o := range strings.Split(raw, ",") {
			if o = strings.TrimSpace(o); o != "" {
				cfg.CORSOrigins = append(cfg.CORSOrigins, o)
			}
		}
	}
	if cfg.PBKDF2Iterations < 10000 {
		cfg.PBKDF2Iterations = 600000
	}
	return cfg
}

// StatePath — путь к файлу состояния.
func (c Config) StatePath() string { return c.DataDir + string(os.PathSeparator) + "state.json" }

// FilesDir — каталог загруженных фото.
func (c Config) FilesDir() string { return c.DataDir + string(os.PathSeparator) + "files" }

func envOr(key, def string) string {
	if v := strings.TrimSpace(os.Getenv(key)); v != "" {
		return v
	}
	return def
}

func envDurationOr(key string, def time.Duration) time.Duration {
	v := strings.TrimSpace(os.Getenv(key))
	if v == "" {
		return def
	}
	if d, err := time.ParseDuration(v); err == nil && d > 0 {
		return d
	}
	return def
}

func envIntOr(key string, def int) int {
	v := strings.TrimSpace(os.Getenv(key))
	if v == "" {
		return def
	}
	if n, err := strconv.Atoi(v); err == nil && n > 0 {
		return n
	}
	return def
}

func envBoolOr(key string, def bool) bool {
	v := strings.TrimSpace(os.Getenv(key))
	if v == "" {
		return def
	}
	return v == "1" || strings.EqualFold(v, "true") || strings.EqualFold(v, "yes")
}
