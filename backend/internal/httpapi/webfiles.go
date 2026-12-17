package httpapi

import (
	"net/http"
	"os"
	"path"
	"path/filepath"
	"strings"
)

// Раздача web-версии приложения (результат `flutter build web`) с того
// же origin, что и API — включается переменной SG_WEB_DIR (см.
// internal/config). Один бинарник обслуживает и приложение, и API:
// браузеру не нужен CORS, а адрес страницы напрямую используется
// ссылками-приглашениями (?invite=КОД).

// handleWebIndex — GET / : index.html web-версии.
func (s *Server) handleWebIndex(w http.ResponseWriter, r *http.Request) {
	s.serveWebFile(w, r, filepath.Join(s.cfg.WebDir, "index.html"), false)
}

// handleWebStatic — GET /... : существующие файлы web-версии;
// незнакомые пути — SPA-fallback на index.html (веб-приложение — одна
// страница, «маршрутов» у него нет, но ссылка-приглашение может
// прийти с любым GET-путем).
//
// Примеры маршрутов API (/v1/...) перехватываются более специфичными
// паттернами ServeMux и сюда не попадают.
func (s *Server) handleWebStatic(w http.ResponseWriter, r *http.Request) {
	// Нормализация URL-пути с «якорем» в корне: сегменты «..»
	// съедаются, выйти за WebDir невозможно.
	upath := path.Clean("/" + r.URL.Path)
	name := strings.TrimPrefix(upath, "/")
	full := filepath.Join(s.cfg.WebDir, filepath.FromSlash(name))
	if st, err := os.Stat(full); err == nil && !st.IsDir() {
		s.serveWebFile(w, r, full, isLongCacheable(upath))
		return
	}
	s.serveWebFile(w, r, filepath.Join(s.cfg.WebDir, "index.html"), false)
}

// serveWebFile — выдача файла с осмысленным кэшированием:
// контентно-адресуемые ассеты Flutter — на неделю, документы
// (index.html, service worker, manifest) — только revalidate.
func (s *Server) serveWebFile(w http.ResponseWriter, r *http.Request, filename string, cacheable bool) {
	if !cacheable {
		w.Header().Set("Cache-Control", "no-cache")
	} else {
		w.Header().Set("Cache-Control", "public, max-age=604800")
	}
	http.ServeFile(w, r, filename)
}

// Имена в assets/ у Flutter web содержат хеш содержимого — кэшируем.
func isLongCacheable(urlPath string) bool {
	return strings.HasPrefix(urlPath, "/assets/") ||
		strings.HasPrefix(urlPath, "/icons/")
}
