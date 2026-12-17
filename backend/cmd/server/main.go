// Сервер бэкенда приложения «Совместные списки товаров» (shared_goods).
//
// Развертывание: один бинарник + каталог данных. Все настройки —
// переменные окружения (см. internal/config) или флаги командной строки.
package main

import (
	"context"
	"errors"
	"flag"
	"log"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"sharedgoods/backend/internal/config"
	"sharedgoods/backend/internal/httpapi"
	"sharedgoods/backend/internal/store"
)

var version = "1.0.0"

func main() {
	cfg := config.FromEnv()

	fs := flag.NewFlagSet("shared-goods-backend", flag.ExitOnError)
	addrFlag := fs.String("addr", cfg.Addr, "адрес :8080")
	dataDirFlag := fs.String("data-dir", cfg.DataDir, "каталог данных")
	setPassword := fs.String("set-password", "",
		"не запускать сервер: установить пароль пользователю (аргумент: email=новыйпароль)")
	if err := fs.Parse(os.Args[1:]); err != nil {
		log.Fatalf("Аргументы командной строки: %v", err)
	}
	cfg.Addr = *addrFlag
	cfg.DataDir = *dataDirFlag

	if err := os.MkdirAll(cfg.DataDir, 0o700); err != nil {
		log.Fatalf("Не удалось создать каталог данных %s: %v", cfg.DataDir, err)
	}

	st, err := store.Open(cfg.StatePath(), cfg.PBKDF2Iterations, cfg.SessionTTL)
	if err != nil {
		log.Fatalf("Не удалось открыть хранилище: %v", err)
	}

	// Административный режим: -set-password email=пароль
	// (сброс пароля без SMTP — см. README).
	if *setPassword != "" {
		runSetPassword(st, *setPassword)
		return
	}

	srv := &http.Server{
		Addr:              cfg.Addr,
		Handler: corsMiddleware(httpapi.New(cfg, st).Handler()),
		ReadHeaderTimeout: 10 * time.Second,
		ReadTimeout:       60 * time.Second,
		WriteTimeout:      120 * time.Second,
		IdleTimeout:       120 * time.Second,
	}

	go func() {
		log.Printf("shared-goods-backend %s слушает %s (данные: %s)",
			version, cfg.Addr, cfg.DataDir)
		if err := srv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			log.Fatalf("Сервер завершился с ошибкой: %v", err)
		}
	}()

	stop := make(chan os.Signal, 1)
	signal.Notify(stop, os.Interrupt, syscall.SIGTERM)
	<-stop
	log.Printf("Завершение по сигналу...")

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	if err := srv.Shutdown(ctx); err != nil {
		log.Printf("Ошибка при остановке: %v", err)
	}
	log.Printf("Остановлено.")
}

// runSetPassword: -set-password email=новыйпароль.
func runSetPassword(st *store.Store, arg string) {
	const usage = "формат: -set-password email=новыйпароль"
	for i := 0; i < len(arg); i++ {
		if arg[i] == '=' {
			email, password := arg[:i], arg[i+1:]
			if email == "" || !store.ValidEmail(email) {
				log.Fatalf("Некорректный email. %s", usage)
			}
			if !store.ValidPasswordLength(password) {
				log.Fatalf("Пароль должен быть от 6 до 128 символов. %s", usage)
			}
			if err := st.SetUserPassword(email, password); err != nil {
				log.Fatalf("Не удалось установить пароль для %s: %v (пользователь существует?)",
					email, err)
			}
			log.Printf("Пароль для %s обновлен. Все сессии пользователя завершены.", email)
			return
		}
	}
	log.Fatalf("%s", usage)
}

func corsMiddleware(next http.Handler) http.Handler {
    allowedOrigins := map[string]bool{
        "https://xolotll.github.io": true,
        "http://localhost:5000":     true,
        "http://localhost:8080":     true,
        "http://127.0.0.1:5000":     true,
    }

    return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
        origin := r.Header.Get("Origin")

        if origin != "" && !allowedOrigins[origin] {
            http.Error(w, "CORS origin not allowed", http.StatusForbidden)
            return
        }

        if origin != "" {
            w.Header().Set("Access-Control-Allow-Origin", origin)
            w.Header().Set("Vary", "Origin")
            w.Header().Set(
                "Access-Control-Allow-Methods",
                "GET, POST, PUT, PATCH, DELETE, OPTIONS",
            )
            w.Header().Set(
                "Access-Control-Allow-Headers",
                "Content-Type, Authorization",
            )
        }

        if r.Method == http.MethodOptions {
            w.WriteHeader(http.StatusNoContent)
            return
        }

        next.ServeHTTP(w, r)
    })
}
