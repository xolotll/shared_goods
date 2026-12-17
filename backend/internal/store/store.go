package store

import (
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"sync"
	"time"

	"sharedgoods/backend/internal/model"
)

// Ошибки, которые handlers превращают в HTTP-коды.
var (
	ErrEmailTaken    = errors.New("email_taken")
	ErrNotFound      = errors.New("not_found")
	ErrUnauthorized  = errors.New("unauthorized")
	ErrAlreadyMember = errors.New("already_member")
	ErrInvalidCode   = errors.New("invalid_code")
	ErrValidation    = errors.New("validation")
)

// persist — все данные бэкенда (файл state.json в каталоге данных).
type persist struct {
	Users       map[string]model.User              `json:"users"`
	Credentials map[string]model.Credential        `json:"credentials"`
	Sessions    map[string]model.Session           `json:"sessions"`
	Resets      map[string]model.PasswordReset    `json:"resets"`
	Entities    map[string]map[string]model.Entity `json:"entities"`
}

// Store — хранилище состояния. Все методы потокобезопасны; каждая мутация
// синхронно сохраняется на диск (атомарная запись через temp+rename).
// Для нагрузок уровня «группа друзей» этого более чем достаточно,
// а развертывание сводится к копированию одного файла.
type Store struct {
	mu         sync.Mutex
	path       string
	state      persist
	pbkdf2Iter int
	sessionTTL time.Duration
}

// Open загружает состояние из файла (или создает новое).
func Open(path string, pbkdf2Iter int, sessionTTL time.Duration) (*Store, error) {
	s := &Store{
		path:       path,
		pbkdf2Iter: pbkdf2Iter,
		sessionTTL: sessionTTL,
		state:      newPersist(),
	}
	raw, err := os.ReadFile(path)
	switch {
	case err == nil:
		if err := json.Unmarshal(raw, &s.state); err != nil {
			return nil, fmt.Errorf("файл состояния %s поврежден: %w", path, err)
		}
		s.normalize()
	case os.IsNotExist(err):
		// первый запуск — начнем с пустого состояния
	default:
		return nil, err
	}
	return s, nil
}

func newPersist() persist {
	p := persist{
		Users:       map[string]model.User{},
		Credentials: map[string]model.Credential{},
		Sessions:    map[string]model.Session{},
		Resets:      map[string]model.PasswordReset{},
		Entities:    map[string]map[string]model.Entity{},
	}
	for _, kind := range []string{
		model.KindGroup, model.KindCategory, model.KindCharacteristic,
		model.KindProduct, model.KindRating, model.KindComment,
	} {
		p.Entities[kind] = map[string]model.Entity{}
	}
	return p
}

func (s *Store) normalize() {
	if s.state.Users == nil {
		s.state.Users = map[string]model.User{}
	}
	if s.state.Credentials == nil {
		s.state.Credentials = map[string]model.Credential{}
	}
	if s.state.Sessions == nil {
		s.state.Sessions = map[string]model.Session{}
	}
	if s.state.Resets == nil {
		s.state.Resets = map[string]model.PasswordReset{}
	}
	if s.state.Entities == nil {
		s.state.Entities = map[string]map[string]model.Entity{}
	}
	for kind := range s.state.Entities {
		if !model.ValidKind(kind) {
			delete(s.state.Entities, kind)
		}
	}
	for _, kind := range []string{
		model.KindGroup, model.KindCategory, model.KindCharacteristic,
		model.KindProduct, model.KindRating, model.KindComment,
	} {
		if s.state.Entities[kind] == nil {
			s.state.Entities[kind] = map[string]model.Entity{}
		}
	}
}

// saveLocked пишет состояние на диск атомарно (tmp + fsync + rename).
// Вызывается только при удержанной s.mu.
func (s *Store) saveLocked() error {
	raw, err := json.Marshal(s.state)
	if err != nil {
		return err
	}
	if err := os.MkdirAll(filepath.Dir(s.path), 0o700); err != nil {
		return err
	}
	tmp := s.path + ".tmp"
	f, err := os.OpenFile(tmp, os.O_WRONLY|os.O_CREATE|os.O_TRUNC, 0o600)
	if err != nil {
		return err
	}
	if _, err := f.Write(raw); err != nil {
		f.Close()
		return err
	}
	if err := f.Sync(); err != nil {
		f.Close()
		return err
	}
	if err := f.Close(); err != nil {
		return err
	}
	return os.Rename(tmp, s.path)
}

// ---------------------------------------------------------------------------
// Время: клиент шлет Dart-формат ISO-8601 без смещения (локальное время),
// поэтому парсим оба варианта. Все времена в UTC.
// ---------------------------------------------------------------------------

func parseTime(s string) (time.Time, bool) {
	if s == "" {
		return time.Time{}, false
	}
	if t, err := time.Parse(time.RFC3339Nano, s); err == nil {
		return t.UTC(), true
	}
	if t, err := time.Parse("2006-01-02T15:04:05.999999999", s); err == nil {
		return t.UTC(), true
	}
	return time.Time{}, false
}

func nowRFC3339() string {
	return time.Now().UTC().Format(time.RFC3339Nano)
}

// ---------------------------------------------------------------------------
// Пользователи и учетные данные
// ---------------------------------------------------------------------------

var emailRe = regexp.MustCompile(`^[^@\s]+@[^@\s]+\.[^@\s]+$`)

// ValidEmail проверяет формат и длину адреса.
func ValidEmail(email string) bool {
	return len(email) <= 254 && emailRe.MatchString(email)
}

// CreateUser регистрирует пользователя и сразу открывает сессию.
func (s *Store) CreateUser(name, email, password string) (model.User, string, error) {
	s.mu.Lock()
	defer s.mu.Unlock()

	email = strings.ToLower(strings.TrimSpace(email))
	name = strings.TrimSpace(name)
	for _, u := range s.state.Users {
		if u.Email == email {
			return model.User{}, "", ErrEmailTaken
		}
	}

	id := newUUID()
	now := nowRFC3339()
	user := model.User{
		ID:        id,
		Email:     email,
		Name:      name,
		CreatedAt: now,
		UpdatedAt: now,
	}
	s.state.Users[id] = user
	s.state.Credentials[id] = model.Credential{Hash: HashPassword(password, s.pbkdf2Iter)}

	token, err := s.createSessionLocked(id)
	if err != nil {
		return model.User{}, "", err
	}
	if err := s.saveLocked(); err != nil {
		return model.User{}, "", err
	}
	return user, token, nil
}

// VerifyLogin проверяет email+пароль и открывает сессию.
// Для неизвестного email выполняется фиктивная проверка хеша,
// чтобы время ответа не раскрывало существование аккаунта.
func (s *Store) VerifyLogin(email, password string) (model.User, string, error) {
	s.mu.Lock()
	defer s.mu.Unlock()

	email = strings.ToLower(strings.TrimSpace(email))
	var user model.User
	found := false
	for _, u := range s.state.Users {
		if u.Email == email {
			user = u
			found = true
			break
		}
	}
	if !found {
		_ = VerifyPassword(password, DummyHash()) // выравниваем время ответа
		return model.User{}, "", ErrUnauthorized
	}
	cred := s.state.Credentials[user.ID]
	if !VerifyPassword(password, cred.Hash) {
		return model.User{}, "", ErrUnauthorized
	}
	token, err := s.createSessionLocked(user.ID)
	if err != nil {
		return model.User{}, "", err
	}
	if err := s.saveLocked(); err != nil {
		return model.User{}, "", err
	}
	return user, token, nil
}

// UserByID возвращает профиль пользователя.
func (s *Store) UserByID(id string) (model.User, bool) {
	s.mu.Lock()
	defer s.mu.Unlock()
	u, ok := s.state.Users[id]
	return u, ok
}

// UserByEmail служебный поиск профиля (CLI).
func (s *Store) UserByEmail(email string) (model.User, bool) {
	s.mu.Lock()
	defer s.mu.Unlock()
	email = strings.ToLower(strings.TrimSpace(email))
	for _, u := range s.state.Users {
		if u.Email == email {
			return u, true
		}
	}
	return model.User{}, false
}

// SetUserPassword устанавливает новый пароль и завершает все сессии.
func (s *Store) SetUserPassword(email, newPassword string) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	email = strings.ToLower(strings.TrimSpace(email))
	for id, u := range s.state.Users {
		if u.Email != email {
			continue
		}
		s.state.Credentials[id] = model.Credential{Hash: HashPassword(newPassword, s.pbkdf2Iter)}
		s.revokeUserSessionsLocked(id)
		delete(s.state.Resets, email)
		return s.saveLocked()
	}
	return ErrNotFound
}

// ---------------------------------------------------------------------------
// Сессии. Токен выдается один раз; в состоянии хранится только его SHA-256.
// ---------------------------------------------------------------------------

func newToken() string {
	b := make([]byte, 32)
	if _, err := rand.Read(b); err != nil {
		panic(fmt.Sprintf("crypto/rand недоступен: %v", err))
	}
	return hex.EncodeToString(b)
}

func tokenHash(token string) string {
	sum := sha256.Sum256([]byte(token))
	return hex.EncodeToString(sum[:])
}

func (s *Store) createSessionLocked(userID string) (string, error) {
	token := newToken()
	s.state.Sessions[tokenHash(token)] = model.Session{
		UserID:    userID,
		CreatedAt: nowRFC3339(),
		ExpiresAt: time.Now().Add(s.sessionTTL).UTC().Format(time.RFC3339Nano),
	}
	s.pruneSessionsLocked()
	return token, nil
}

func (s *Store) pruneSessionsLocked() {
	now := time.Now().UTC()
	for h, sess := range s.state.Sessions {
		if exp, ok := parseTime(sess.ExpiresAt); ok && exp.Before(now) {
			delete(s.state.Sessions, h)
		}
	}
}

// SessionUser возвращает пользователя по токену или ErrUnauthorized.
func (s *Store) SessionUser(token string) (model.User, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	h := tokenHash(token)
	sess, ok := s.state.Sessions[h]
	if !ok {
		return model.User{}, ErrUnauthorized
	}
	if exp, ok := parseTime(sess.ExpiresAt); !ok || exp.Before(time.Now().UTC()) {
		delete(s.state.Sessions, h)
		return model.User{}, ErrUnauthorized
	}
	u, ok := s.state.Users[sess.UserID]
	if !ok {
		return model.User{}, ErrUnauthorized
	}
	return u, nil
}

// DeleteSession завершает сессию (выход из аккаунта).
func (s *Store) DeleteSession(token string) {
	s.mu.Lock()
	defer s.mu.Unlock()
	delete(s.state.Sessions, tokenHash(token))
	_ = s.saveLocked()
}

func (s *Store) revokeUserSessionsLocked(userID string) {
	for h, sess := range s.state.Sessions {
		if sess.UserID == userID {
			delete(s.state.Sessions, h)
		}
	}
}

// ---------------------------------------------------------------------------
// Сброс пароля без SMTP: код пишется в лог сервера и передается пользователю
// администратором. Коды хранятся хешированными и живут один час.
// ---------------------------------------------------------------------------

// resetRand — точка инъекции для тестов (генерация кода сброса пароля).
var resetRand = rand.Read

func (s *Store) CreatePasswordReset(email string) (string, bool) {
	s.mu.Lock()
	defer s.mu.Unlock()
	email = strings.ToLower(strings.TrimSpace(email))
	found := false
	for _, u := range s.state.Users {
		if u.Email == email {
			found = true
			break
		}
	}
	if !found {
		return "", false
	}
	b := make([]byte, 4)
	if _, err := resetRand(b); err != nil {
		return "", false
	}
	code := strings.ToUpper(hex.EncodeToString(b))
	sum := sha256.Sum256([]byte(code))
	s.state.Resets[email] = model.PasswordReset{
		Email:     email,
		CodeHash:  hex.EncodeToString(sum[:]),
		ExpiresAt: time.Now().Add(time.Hour).UTC().Format(time.RFC3339Nano),
	}
	if err := s.saveLocked(); err != nil {
		return "", false
	}
	return code, true
}

func (s *Store) ConfirmPasswordReset(email, code, newPassword string) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	email = strings.ToLower(strings.TrimSpace(email))
	r, ok := s.state.Resets[email]
	if !ok {
		return ErrInvalidCode
	}
	if exp, okT := parseTime(r.ExpiresAt); !okT || exp.Before(time.Now().UTC()) {
		delete(s.state.Resets, email)
		return ErrInvalidCode
	}
	sum := sha256.Sum256([]byte(strings.ToUpper(strings.TrimSpace(code))))
	if hex.EncodeToString(sum[:]) != r.CodeHash {
		return ErrInvalidCode
	}
	for id, u := range s.state.Users {
		if u.Email != email {
			continue
		}
		s.state.Credentials[id] = model.Credential{Hash: HashPassword(newPassword, s.pbkdf2Iter)}
		s.revokeUserSessionsLocked(id)
		delete(s.state.Resets, email)
		return s.saveLocked()
	}
	return ErrInvalidCode
}

// ---------------------------------------------------------------------------
// Группы: приглашение по коду (единственная операция, требующая RPC —
// клиент не может найти группу по коду, пока не стал ее участником).
// ---------------------------------------------------------------------------

func newInviteCode() string {
	const alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
	b := make([]byte, 8)
	if _, err := rand.Read(b); err != nil {
		panic("crypto/rand недоступен")
	}
	for i := range b {
		b[i] = alphabet[int(b[i])%len(alphabet)]
	}
	return string(b[0:4]) + "-" + string(b[4:8])
}

var inviteCodeRe = regexp.MustCompile(`^[A-HJ-NP-Z2-9]{4}-[A-HJ-NP-Z2-9]{4}$`)

// ValidInviteCode проверяет формат кода приглашения.
func ValidInviteCode(code string) bool { return inviteCodeRe.MatchString(code) }

// groupPayload — только для чтения полей; сохраняется исходный JSON.
type groupPayload struct {
	ID         string        `json:"id"`
	Name       string        `json:"name"`
	OwnerID    string        `json:"ownerId"`
	MemberIDs  []string      `json:"memberIds"`
	InviteCode string        `json:"inviteCode"`
	Settings   groupSettings `json:"settings"`
	CreatedAt  string        `json:"createdAt"`
	UpdatedAt  string        `json:"updatedAt"`
}

type groupSettings struct {
	HideOthersRatingsUntilRated bool    `json:"hideOthersRatingsUntilRated"`
	DivergenceThreshold         float64 `json:"divergenceThreshold"`
}

func parseGroupPayload(raw json.RawMessage) (groupPayload, bool) {
	var g groupPayload
	if err := json.Unmarshal(raw, &g); err != nil {
		return g, false
	}
	return g, g.ID != "" && len(g.MemberIDs) > 0
}

// groupMembersOfLocked — участники существующей группы по payload.
func (s *Store) groupMembersOfLocked(groupID string) ([]string, bool) {
	e, ok := s.entityMap(model.KindGroup)[groupID]
	if !ok || e.Deleted {
		return nil, false
	}
	g, ok := parseGroupPayload(e.Payload)
	if !ok {
		return nil, false
	}
	return g.MemberIDs, true
}

// JoinGroup добавляет пользователя в группу по коду приглашения.
// Возвращает payload группы и признак «уже участник».
func (s *Store) JoinGroup(userID, code string) (json.RawMessage, bool, error) {
	s.mu.Lock()
	defer s.mu.Unlock()

	code = strings.ToUpper(strings.TrimSpace(code))
	for id, e := range s.entityMap(model.KindGroup) {
		if e.Deleted {
			continue
		}
		g, ok := parseGroupPayload(e.Payload)
		if !ok || strings.ToUpper(g.InviteCode) != code {
			continue
		}
		for _, m := range g.MemberIDs {
			if m == userID {
				return e.Payload, true, nil
			}
		}
		// Сервер сам дополняет memberIds и обновляет updatedAt — единственное
		// место, где бэкенд переписывает payload клиента.
		var m map[string]any
		if err := json.Unmarshal(e.Payload, &m); err != nil {
			return nil, false, ErrValidation
		}
		m["memberIds"] = append(g.MemberIDs, userID)
		m["updatedAt"] = nowRFC3339()
		raw, err := json.Marshal(m)
		if err != nil {
			return nil, false, err
		}
		e.Payload = raw
		e.UpdatedAt = nowRFC3339()
		s.entityMap(model.KindGroup)[id] = e
		if err := s.saveLocked(); err != nil {
			return nil, false, err
		}
		return raw, false, nil
	}
	return nil, false, ErrNotFound
}

// ---------------------------------------------------------------------------
// Снимок данных пользователя (GET /v1/sync): только его группы и
// профили участников. Это главный механизм изоляции данных.
// ---------------------------------------------------------------------------

func (s *Store) entityMap(kind string) map[string]model.Entity {
	if s.state.Entities[kind] == nil {
		s.state.Entities[kind] = map[string]model.Entity{}
	}
	return s.state.Entities[kind]
}

// SnapshotFor строит полный снимок данных, видимых пользователю.
// Формат совпадает со Snapshot.fromJson на клиенте.
func (s *Store) SnapshotFor(userID string) map[string]json.RawMessage {
	s.mu.Lock()
	defer s.mu.Unlock()

	groupIDs := map[string]bool{}
	groupsJSON := []json.RawMessage{}
	for _, e := range s.entityMap(model.KindGroup) {
		if e.Deleted {
			continue
		}
		g, ok := parseGroupPayload(e.Payload)
		if !ok {
			continue
		}
		for _, m := range g.MemberIDs {
			if m == userID {
				groupIDs[g.ID] = true
				groupsJSON = append(groupsJSON, e.Payload)
				break
			}
		}
	}

	userIDs := map[string]bool{userID: true}
	for gid := range groupIDs {
		if members, ok := s.groupMembersOfLocked(gid); ok {
			for _, m := range members {
				userIDs[m] = true
			}
		}
	}
	usersJSON := []json.RawMessage{}
	for uid := range userIDs {
		if u, ok := s.state.Users[uid]; ok {
			if raw, err := json.Marshal(u); err == nil {
				usersJSON = append(usersJSON, raw)
			}
		}
	}

	// Оценки и комментарии ссылаются на товар, а не на группу:
	// группу восстанавливаем по товару (для записей, добавленных до товара).
	resolveByProduct := func(e model.Entity) string {
		var p struct {
			ProductID string `json:"productId"`
		}
		if err := json.Unmarshal(e.Payload, &p); err != nil || p.ProductID == "" {
			return ""
		}
		if pe, ok := s.entityMap(model.KindProduct)[p.ProductID]; ok && !pe.Deleted {
			return pe.GroupID
		}
		return ""
	}

	collect := func(kind string, resolve func(e model.Entity) string) []json.RawMessage {
		out := []json.RawMessage{}
		for _, e := range s.entityMap(kind) {
			if e.Deleted {
				continue
			}
			gid := e.GroupID
			if gid == "" && resolve != nil {
				gid = resolve(e)
			}
			if groupIDs[gid] {
				out = append(out, e.Payload)
			}
		}
		return out
	}

	return map[string]json.RawMessage{
		"users":           mustMarshalList(usersJSON),
		"groups":          mustMarshalList(groupsJSON),
		"categories":      mustMarshalList(collect(model.KindCategory, nil)),
		"characteristics": mustMarshalList(collect(model.KindCharacteristic, nil)),
		"products":        mustMarshalList(collect(model.KindProduct, nil)),
		"ratings":         mustMarshalList(collect(model.KindRating, resolveByProduct)),
		"comments":        mustMarshalList(collect(model.KindComment, resolveByProduct)),
	}
}

func mustMarshalList(items []json.RawMessage) json.RawMessage {
	raw, err := json.Marshal(items)
	if err != nil {
		panic(err)
	}
	return raw
}

// newUUID генерирует UUID v4 (совпадает по формату с id клиента).
func newUUID() string {
	b := make([]byte, 16)
	if _, err := rand.Read(b); err != nil {
		panic("crypto/rand недоступен")
	}
	b[6] = (b[6] & 0x0f) | 0x40
	b[8] = (b[8] & 0x3f) | 0x80
	return fmt.Sprintf("%x-%x-%x-%x-%x", b[0:4], b[4:6], b[6:8], b[8:10], b[10:16])
}
