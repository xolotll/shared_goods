package httpapi

import (
	"crypto/rand"
	"encoding/hex"
	"fmt"
	"io"
	"mime/multipart"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"time"

	"sharedgoods/backend/internal/model"
)

// Загрузка фото: только изображения, размер ограничен, имя выдает сервер
// (случайные 128 бит), поэтому выдача по ссылке — capability URL.
// GET публичный: картинки рендерятся через Image.network без заголовков.
var fileNameRe = regexp.MustCompile(`^[a-f0-9]{32}\.(jpg|png|gif|webp)$`)

var allowedImageTypes = map[string]string{
	"image/jpeg": ".jpg",
	"image/png":  ".png",
	"image/gif":  ".gif",
	"image/webp": ".webp",
}

// POST /v1/files (multipart, поле file) → {id, path}
func (s *Server) handleFileUpload(w http.ResponseWriter, r *http.Request, user model.User) {
	if !s.limiter.Allow("up:"+user.ID, uploadPerMinute, time.Minute) {
		writeError(w, http.StatusTooManyRequests, "rate_limited", "too many requests")
		return
	}
	// Граница multipart + тело не больше лимита + запас на обертку.
	r.Body = http.MaxBytesReader(w, r.Body, s.cfg.MaxUploadBytes+(64<<10))

	mr, err := r.MultipartReader()
	if err != nil {
		writeError(w, http.StatusBadRequest, "bad_request", "expected multipart body")
		return
	}
	for {
		part, err := mr.NextPart()
		if err == io.EOF {
			break
		}
		if err != nil {
			writeError(w, http.StatusBadRequest, "bad_request", "malformed multipart body")
			return
		}
		if part.FormName() != "file" {
			part.Close()
			continue
		}
		id, path, err := s.saveImage(part)
		part.Close()
		if err != nil {
			var he *httpError
			if ok := asHTTPError(err, &he); ok {
				writeError(w, he.code, he.kind, he.msg)
			} else {
				storeError(w, err)
			}
			return
		}
		writeJSON(w, http.StatusCreated, map[string]string{
			"id":   id,
			"path": "/v1/files/" + id + filepath.Ext(path),
		})
		return
	}
	writeError(w, http.StatusBadRequest, "validation", "missing 'file' field")
}

// saveImage проверяет тип (по сигнатуре, не по заявленному Content-Type)
// и размер, сохраняет под случайным именем.
func (s *Server) saveImage(part *multipart.Part) (string, string, error) {
	head := make([]byte, 512)
	n, err := io.ReadFull(part, head)
	if err != nil && err != io.ErrUnexpectedEOF {
		return "", "", errBadRequest("not an image")
	}
	ctype := http.DetectContentType(head[:n])
	ext, ok := allowedImageTypes[ctype]
	if !ok {
		return "", "", errBadRequest("only jpeg, png, gif or webp allowed")
	}

	rawID := make([]byte, 16)
	if _, err := rand.Read(rawID); err != nil {
		return "", "", errInternal(err)
	}
	id := hex.EncodeToString(rawID)

	if err := os.MkdirAll(s.cfg.FilesDir(), 0o700); err != nil {
		return "", "", errInternal(err)
	}
	path := filepath.Join(s.cfg.FilesDir(), id+ext)
	f, err := os.OpenFile(path, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0o600)
	if err != nil {
		return "", "", errInternal(err)
	}
	defer f.Close()

	// head + остаток, но не больше лимита.
	if _, err := f.Write(head[:n]); err != nil {
		return "", "", errInternal(err)
	}
	remaining := s.cfg.MaxUploadBytes - int64(n)
	if remaining < 0 {
		os.Remove(path)
		return "", "", errTooLarge()
	}
	written, err := io.Copy(f, io.LimitReader(part, remaining+1))
	if err != nil {
		os.Remove(path)
		return "", "", errInternal(err)
	}
	if written > remaining {
		os.Remove(path)
		return "", "", errTooLarge()
	}
	return id, path, nil
}

// GET /v1/files/{name} — выдача сохраненного фото (без авторизации:
// 128-битные случайные имена + лимит запросов).
func (s *Server) handleFileGet(w http.ResponseWriter, r *http.Request) {
	name := r.PathValue("name")
	if !fileNameRe.MatchString(name) {
		writeError(w, http.StatusNotFound, "not_found", "not found")
		return
	}
	if !s.limiter.Allow("img:"+clientIP(r, s.cfg.TrustProxy), fileGetPerMinute, time.Minute) {
		writeError(w, http.StatusTooManyRequests, "rate_limited", "too many requests")
		return
	}
	path := filepath.Join(s.cfg.FilesDir(), filepath.Base(name))
	if _, err := os.Stat(path); err != nil {
		writeError(w, http.StatusNotFound, "not_found", "not found")
		return
	}
	switch filepath.Ext(path) {
	case ".jpg":
		w.Header().Set("Content-Type", "image/jpeg")
	case ".png":
		w.Header().Set("Content-Type", "image/png")
	case ".gif":
		w.Header().Set("Content-Type", "image/gif")
	case ".webp":
		w.Header().Set("Content-Type", "image/webp")
	}
	// Имя неизменяемо => можно кэшировать; nosniff ставится глобально.
	w.Header().Set("Cache-Control", "public, max-age=604800")
	w.Header().Set("Content-Disposition", "inline")
	http.ServeFile(w, r, path)
}

// asHTTPError — альтернатива errors.As без лишнего импорта ошибок.
func asHTTPError(err error, target **httpError) bool {
	he, ok := err.(*httpError)
	if ok {
		*target = he
	}
	return ok
}

// Ошибки загрузки как хранимые sentinel-значения.
type httpError struct {
	code int
	kind string
	msg  string
}

func (e *httpError) Error() string { return e.msg }

func errBadRequest(msg string) error {
	return &httpError{code: http.StatusBadRequest, kind: "validation", msg: msg}
}

func errTooLarge() error {
	return &httpError{code: http.StatusRequestEntityTooLarge, kind: "too_large",
		msg: "file too large"}
}

func errInternal(err error) error {
	return fmt.Errorf("internal: %w", err)
}
