package store

import (
	"encoding/json"
	"fmt"
	"math"
	"strings"
	"time"

	"sharedgoods/backend/internal/model"
)

// Операция синхронизации от клиента (см. ChangeOp в sync_models.dart).
type Op struct {
	Type      string          `json:"type"`
	EntityID  string          `json:"entityId"`
	Deleted   bool            `json:"deleted"`
	Payload   json.RawMessage `json:"payload"`
	UpdatedAt string          `json:"updatedAt"`
}

// OpResult — результат применения одной операции.
type OpResult struct {
	Index  int    `json:"index"`
	Status string `json:"status"` // "applied" | "rejected"
	Code   string `json:"code,omitempty"`
}

// Границы валидации (защита от мусорных/гигантских данных).
const (
	maxEntityIDLen = 200
	maxNameLen     = 200
	maxTextLen     = 4000
	maxCommentLen  = 2000
	maxURLLen      = 2048
	maxListLen     = 200
	maxMembers     = 100
	maxInfoEntries = 100
	minWeight      = 0.5
	maxWeight      = 3.0
	maxDivergence  = 10.0
	minDivergence  = 0.0
)

func applied(index int) OpResult { return OpResult{Index: index, Status: "applied"} }

func rejected(index int, code string) OpResult {
	return OpResult{Index: index, Status: "rejected", Code: code}
}

// ApplyOps применяет пакет операций от пользователя userID.
// Каждая операция проверяется на права доступа: пользователь может менять
// только свой профиль, свои оценки и свои комментарии, и только данные
// тех групп, участником которых является (владельческие операции группы —
// только владелец). LWW по updatedAt: устаревшая операция — no-op «applied».
// Отклоненные операции клиент из очереди выбрасывает; временные сбои
// (сеть, 5xx) он повторяет.
func (s *Store) ApplyOps(userID string, ops []Op) ([]OpResult, error) {
	s.mu.Lock()
	defer s.mu.Unlock()

	results := make([]OpResult, len(ops))
	for i, op := range ops {
		results[i] = s.applyOneLocked(userID, i, op)
	}
	if err := s.saveLocked(); err != nil {
		return nil, fmt.Errorf("сохранение состояния: %w", err)
	}
	return results, nil
}

func (s *Store) applyOneLocked(userID string, index int, op Op) OpResult {
	if !model.ValidKind(op.Type) {
		return rejected(index, "validation")
	}
	if len(op.EntityID) == 0 || len(op.EntityID) > maxEntityIDLen {
		return rejected(index, "validation")
	}
	if _, ok := parseTime(op.UpdatedAt); !ok {
		return rejected(index, "validation")
	}

	switch op.Type {
	case model.KindUser:
		return s.applyUserLocked(userID, index, op)
	case model.KindGroup:
		return s.applyGroupLocked(userID, index, op)
	case model.KindCategory:
		return s.applyCategoryLocked(userID, index, op)
	case model.KindCharacteristic:
		return s.applyCharacteristicLocked(userID, index, op)
	case model.KindProduct:
		return s.applyProductLocked(userID, index, op)
	case model.KindRating:
		return s.applyRatingLocked(userID, index, op)
	case model.KindComment:
		return s.applyCommentLocked(userID, index, op)
	}
	return rejected(index, "validation")
}

// staleLocked — истина, если хранимая версия строго новее операции
// (при равенстве применяем — как и локальный «клауд» в демо-режиме).
func staleLocked(stored model.Entity, opTime time.Time) bool {
	storedTime, ok := parseTime(stored.UpdatedAt)
	return ok && storedTime.After(opTime)
}

func (s *Store) putEntityLocked(kind, id string, e model.Entity) {
	s.entityMap(kind)[id] = e
}

func (s *Store) tombstoneLocked(kind, id string, t time.Time) {
	s.entityMap(kind)[id] = model.Entity{
		UpdatedAt: t.UTC().Format(time.RFC3339Nano),
		Deleted:   true,
	}
}

func contains(list []string, v string) bool {
	for _, s := range list {
		if s == v {
			return true
		}
	}
	return false
}

// ---------------------------------------------------------------------------
// user: только свой профиль, только имя и фото; email/даты иммутабельны.
// ---------------------------------------------------------------------------

func (s *Store) applyUserLocked(userID string, index int, op Op) OpResult {
	if op.EntityID != userID {
		return rejected(index, "forbidden")
	}
	if op.Deleted {
		return rejected(index, "forbidden") // удаление аккаунта — не через синхронизацию
	}
	u, ok := s.state.Users[userID]
	if !ok {
		return rejected(index, "not_found")
	}

	var p struct {
		ID    string          `json:"id"`
		Email *string         `json:"email"`
		Name  *string         `json:"name"`
		Photo json.RawMessage `json:"photoUrl"`
	}
	if err := json.Unmarshal(op.Payload, &p); err != nil || p.ID == "" || p.ID != op.EntityID {
		return rejected(index, "validation")
	}
	if p.Email != nil && strings.ToLower(strings.TrimSpace(*p.Email)) != u.Email {
		return rejected(index, "forbidden") // email неизменяем
	}
	name := u.Name
	if p.Name != nil {
		name = strings.TrimSpace(*p.Name)
	}
	if name == "" || len(name) > maxNameLen {
		return rejected(index, "validation")
	}
	// photoUrl: отсутствие ключа — оставить; null — убрать; строка — поставить.
	photo := u.PhotoURL
	if len(p.Photo) > 0 {
		if string(p.Photo) == "null" {
			photo = ""
		} else {
			var v string
			if err := json.Unmarshal(p.Photo, &v); err != nil || len(v) > maxURLLen {
				return rejected(index, "validation")
			}
			photo = v
		}
	}

	opTime, _ := parseTime(op.UpdatedAt)
	if storedTime, ok := parseTime(u.UpdatedAt); ok && storedTime.After(opTime) {
		return applied(index) // LWW: устаревшая правка профиля
	}
	u.Name = name
	u.PhotoURL = photo
	u.UpdatedAt = opTime.UTC().Format(time.RFC3339Nano)
	s.state.Users[userID] = u
	return applied(index)
}

// ---------------------------------------------------------------------------
// group: участник — состав (только за свой счет); владелец — всё остальное
// и удаление группы с каскадом.
// ---------------------------------------------------------------------------

func (s *Store) applyGroupLocked(userID string, index int, op Op) OpResult {
	stored, exists := s.entityMap(model.KindGroup)[op.EntityID]
	opTime, _ := parseTime(op.UpdatedAt)

	if op.Deleted {
		if !exists || stored.Deleted {
			return applied(index) // идемпотентно
		}
		g, ok := parseGroupPayload(stored.Payload)
		if !ok {
			return rejected(index, "validation")
		}
		if g.OwnerID != userID {
			return rejected(index, "forbidden") // удалить группу может только владелец
		}
		s.tombstoneLocked(model.KindGroup, op.EntityID, opTime)
		// Каскад: все данные группы.
		for _, kind := range []string{
			model.KindCategory, model.KindCharacteristic,
			model.KindProduct, model.KindRating, model.KindComment,
		} {
			for id, e := range s.entityMap(kind) {
				if e.GroupID == op.EntityID {
					s.tombstoneLocked(kind, id, opTime)
				}
			}
		}
		return applied(index)
	}

	var g groupPayload
	if err := json.Unmarshal(op.Payload, &g); err != nil || g.ID == "" || g.ID != op.EntityID {
		return rejected(index, "validation")
	}
	name := strings.TrimSpace(g.Name)
	if name == "" || len(name) > maxNameLen {
		return rejected(index, "validation")
	}
	if g.OwnerID == "" || len(g.OwnerID) > maxEntityIDLen {
		return rejected(index, "validation")
	}
	if len(g.MemberIDs) == 0 || len(g.MemberIDs) > maxMembers {
		return rejected(index, "validation")
	}
	for _, m := range g.MemberIDs {
		if _, ok := s.state.Users[m]; !ok {
			return rejected(index, "validation") // участники — реальные пользователи
		}
	}
	if math.IsNaN(g.Settings.DivergenceThreshold) ||
		g.Settings.DivergenceThreshold < minDivergence ||
		g.Settings.DivergenceThreshold > maxDivergence {
		return rejected(index, "validation")
	}
	if !ValidInviteCode(g.InviteCode) {
		return rejected(index, "validation")
	}

	if !exists {
		// Создание группы: владелец — сам пользователь, и он в составе.
		if g.OwnerID != userID || !contains(g.MemberIDs, userID) {
			return rejected(index, "forbidden")
		}
		if _, ok := parseTime(g.CreatedAt); !ok {
			return rejected(index, "validation")
		}
		payload, err := s.fixInviteCodeLocked(op.Payload, g)
		if err != nil {
			return rejected(index, "validation")
		}
		s.putEntityLocked(model.KindGroup, op.EntityID, model.Entity{
			UpdatedAt: opTime.UTC().Format(time.RFC3339Nano),
			GroupID:   op.EntityID,
			Payload:   payload,
		})
		return applied(index)
	}

	if staleLocked(stored, opTime) {
		return applied(index) // LWW
	}
	if stored.Deleted {
		return rejected(index, "not_found") // «воскрешать» группу нельзя
	}
	old, ok := parseGroupPayload(stored.Payload)
	if !ok {
		return rejected(index, "validation")
	}
	if !contains(old.MemberIDs, userID) {
		return rejected(index, "forbidden") // действующий участник — только участник
	}

	// Членство — прерогатива сервера: вход — только через JoinGroup
	// (по коду приглашения), выход — только своя операция. Операция от
	// владельца с устаревшим кэшем (memberIds без недавних новичков)
	// не должна молча выкидывать их из группы.
	memberIDs := old.MemberIDs
	if old.OwnerID != userID {
		// Не-владелец: имя/владелец/настройки/код — нельзя,
		// состав — только добавить/убрать себя.
		if old.Name != g.Name || old.OwnerID != g.OwnerID ||
			old.InviteCode != g.InviteCode || old.Settings != g.Settings {
			return rejected(index, "forbidden")
		}
		for _, m := range g.MemberIDs {
			if m != userID && !contains(old.MemberIDs, m) {
				return rejected(index, "forbidden")
			}
		}
		for _, m := range old.MemberIDs {
			if m != userID && !contains(g.MemberIDs, m) {
				return rejected(index, "forbidden")
			}
		}
		memberIDs = g.MemberIDs
	}

	payload, err := withMemberIDs(op.Payload, memberIDs)
	if err != nil {
		return rejected(index, "validation")
	}
	payload, err = s.fixInviteCodeLocked(payload, g)
	if err != nil {
		return rejected(index, "validation")
	}
	s.putEntityLocked(model.KindGroup, op.EntityID, model.Entity{
		UpdatedAt: opTime.UTC().Format(time.RFC3339Nano),
		GroupID:   op.EntityID,
		Payload:   payload,
	})
	return applied(index)
}

// withMemberIDs подставляет в payload актуальный состав группы.
func withMemberIDs(payload json.RawMessage, memberIDs []string) (json.RawMessage, error) {
	var m map[string]any
	if err := json.Unmarshal(payload, &m); err != nil {
		return nil, err
	}
	m["memberIds"] = memberIDs
	return json.Marshal(m)
}

// fixInviteCodeLocked защищает от коллизий кодов приглашения:
// если код уже занят другой живой группой, сервер выдает новый.
func (s *Store) fixInviteCodeLocked(payload json.RawMessage, g groupPayload) (json.RawMessage, error) {
	for id, e := range s.entityMap(model.KindGroup) {
		if id == g.ID || e.Deleted {
			continue
		}
		other, ok := parseGroupPayload(e.Payload)
		if ok && strings.EqualFold(other.InviteCode, g.InviteCode) {
			var m map[string]any
			if err := json.Unmarshal(payload, &m); err != nil {
				return nil, err
			}
			m["inviteCode"] = newInviteCode()
			return json.Marshal(m)
		}
	}
	return payload, nil
}

// ---------------------------------------------------------------------------
// Категория, характеристика, товар: участник группы; groupId иммутабелен.
// ---------------------------------------------------------------------------

// checkGroupScopeLocked проверяет, что группа существует, не удалена
// и пользователь — ее участник. Возвращает код отклонения или "".
func (s *Store) checkGroupScopeLocked(groupID, userID string) string {
	members, ok := s.groupMembersOfLocked(groupID)
	if !ok {
		return "not_found"
	}
	if !contains(members, userID) {
		return "forbidden"
	}
	return ""
}

// applyScopedEntityLocked — общая схема для категорий/характеристик/товаров:
// удаление по факту существования, апсерт с проверками.
func (s *Store) applyScopedEntityLocked(
	index int,
	kind string,
	userID string,
	op Op,
	validate func(payload json.RawMessage, entityID string) (groupID string, code string),
) OpResult {
	stored, exists := s.entityMap(kind)[op.EntityID]
	opTime, _ := parseTime(op.UpdatedAt)

	if op.Deleted {
		if !exists || stored.Deleted {
			return applied(index)
		}
		if code := s.checkGroupScopeLocked(stored.GroupID, userID); code != "" {
			return rejected(index, code)
		}
		s.tombstoneLocked(kind, op.EntityID, opTime)
		return applied(index)
	}

	groupID, code := validate(op.Payload, op.EntityID)
	if code != "" {
		return rejected(index, code)
	}
	if exists {
		if stored.Deleted {
			return rejected(index, "not_found")
		}
		if stored.GroupID != groupID {
			return rejected(index, "forbidden") // перенос между группами запрещен
		}
		if staleLocked(stored, opTime) {
			return applied(index)
		}
	}
	if code := s.checkGroupScopeLocked(groupID, userID); code != "" {
		return rejected(index, code)
	}
	s.putEntityLocked(kind, op.EntityID, model.Entity{
		UpdatedAt: opTime.UTC().Format(time.RFC3339Nano),
		GroupID:   groupID,
		Payload:   op.Payload,
	})
	return applied(index)
}

func (s *Store) applyCategoryLocked(userID string, index int, op Op) OpResult {
	return s.applyScopedEntityLocked(index, model.KindCategory, userID, op,
		func(payload json.RawMessage, entityID string) (string, string) {
			var p struct {
				ID                string   `json:"id"`
				GroupID           string   `json:"groupId"`
				Name              string   `json:"name"`
				Emoji             string   `json:"emoji"`
				CharacteristicIDs []string `json:"characteristicIds"`
			}
			if err := json.Unmarshal(payload, &p); err != nil {
				return "", "validation"
			}
			name := strings.TrimSpace(p.Name)
			if p.ID == "" || p.ID != entityID || p.GroupID == "" ||
				name == "" || len(name) > maxNameLen || len(p.Emoji) > 16 {
				return "", "validation"
			}
			if len(p.CharacteristicIDs) > maxListLen {
				return "", "validation"
			}
			for _, id := range p.CharacteristicIDs {
				if id == "" || len(id) > maxEntityIDLen {
					return "", "validation"
				}
			}
			return p.GroupID, ""
		})
}

func (s *Store) applyCharacteristicLocked(userID string, index int, op Op) OpResult {
	return s.applyScopedEntityLocked(index, model.KindCharacteristic, userID, op,
		func(payload json.RawMessage, entityID string) (string, string) {
			var p struct {
				ID       string  `json:"id"`
				GroupID  string  `json:"groupId"`
				Name     string  `json:"name"`
				Type     string  `json:"type"`
				InfoKind string  `json:"infoKind"`
				Scale    float64 `json:"scale"`
				Weight   float64 `json:"weight"`
			}
			if err := json.Unmarshal(payload, &p); err != nil {
				return "", "validation"
			}
			name := strings.TrimSpace(p.Name)
			if p.ID == "" || p.ID != entityID || p.GroupID == "" ||
				name == "" || len(name) > maxNameLen {
				return "", "validation"
			}
			switch p.Type {
			case "scale5", "scale10", "yesNo", "info":
			default:
				return "", "validation"
			}
			switch p.InfoKind {
			case "text", "number", "price", "link":
			default:
				return "", "validation"
			}
			if p.Scale != 5 && p.Scale != 10 {
				return "", "validation"
			}
			if math.IsNaN(p.Weight) || p.Weight < minWeight || p.Weight > maxWeight {
				return "", "validation"
			}
			return p.GroupID, ""
		})
}

func (s *Store) applyProductLocked(userID string, index int, op Op) OpResult {
	return s.applyScopedEntityLocked(index, model.KindProduct, userID, op,
		func(payload json.RawMessage, entityID string) (string, string) {
			var p struct {
				ID                string            `json:"id"`
				GroupID           string            `json:"groupId"`
				Name              string            `json:"name"`
				CategoryID        string            `json:"categoryId"`
				PhotoPath         string            `json:"photoPath"`
				Price             string            `json:"price"`
				LinkURL           string            `json:"linkUrl"`
				Notes             string            `json:"notes"`
				InfoValues        map[string]string `json:"infoValues"`
				CharacteristicIDs []string          `json:"characteristicIds"`
				CreatedByID       string            `json:"createdById"`
			}
			if err := json.Unmarshal(payload, &p); err != nil {
				return "", "validation"
			}
			name := strings.TrimSpace(p.Name)
			if p.ID == "" || p.ID != entityID || p.GroupID == "" ||
				name == "" || len(name) > maxNameLen ||
				len(p.CategoryID) > maxEntityIDLen || len(p.PhotoPath) > maxURLLen ||
				len(p.Price) > maxNameLen || len(p.Notes) > maxTextLen ||
				len(p.CreatedByID) > maxEntityIDLen {
				return "", "validation"
			}
			if p.LinkURL != "" &&
				!(strings.HasPrefix(p.LinkURL, "http://") || strings.HasPrefix(p.LinkURL, "https://")) {
				return "", "validation"
			}
			if len(p.InfoValues) > maxInfoEntries {
				return "", "validation"
			}
			for k, v := range p.InfoValues {
				if len(k) > maxEntityIDLen || len(v) > 1000 {
					return "", "validation"
				}
			}
			if len(p.CharacteristicIDs) > maxListLen {
				return "", "validation"
			}
			for _, id := range p.CharacteristicIDs {
				if id == "" || len(id) > maxEntityIDLen {
					return "", "validation"
				}
			}
			if p.CreatedByID != "" {
				if _, ok := s.state.Users[p.CreatedByID]; !ok {
					return "", "validation"
				}
			}
			return p.GroupID, ""
		})
}

// ---------------------------------------------------------------------------
// Оценка: только своя (третья часть entityId), точки в пределах шкалы.
// ---------------------------------------------------------------------------

type ratingPayload struct {
	ProductID        string  `json:"productId"`
	CharacteristicID string  `json:"characteristicId"`
	UserID           string  `json:"userId"`
	Points           float64 `json:"points"`
}

// characteristicRange — допустимый диапазон баллов по типу характеристики.
func characteristicRange(kind string, scale float64) (min, max float64, evaluated bool) {
	switch kind {
	case "scale5":
		return 1, 5, true
	case "scale10":
		return 1, 10, true
	case "yesNo":
		if scale >= 10 {
			return 0, 10, true
		}
		return 1, 5, true
	}
	return 0, 0, false // info
}

func (s *Store) applyRatingLocked(userID string, index int, op Op) OpResult {
	parts := strings.Split(op.EntityID, "|")
	if len(parts) != 3 || parts[2] != userID {
		return rejected(index, "forbidden") // только свои оценки
	}
	stored, exists := s.entityMap(model.KindRating)[op.EntityID]
	opTime, _ := parseTime(op.UpdatedAt)

	if op.Deleted {
		if !exists || stored.Deleted {
			return applied(index)
		}
		var old ratingPayload
		if err := json.Unmarshal(stored.Payload, &old); err != nil || old.UserID != userID {
			return rejected(index, "forbidden")
		}
		s.tombstoneLocked(model.KindRating, op.EntityID, opTime)
		return applied(index)
	}

	var p ratingPayload
	if err := json.Unmarshal(op.Payload, &p); err != nil {
		return rejected(index, "validation")
	}
	if p.ProductID != parts[0] || p.CharacteristicID != parts[1] {
		return rejected(index, "validation")
	}
	if math.IsNaN(p.Points) || math.IsInf(p.Points, 0) {
		return rejected(index, "validation")
	}
	// Диапазон — по известной характеристике (по справочным не оценивают).
	if ce, ok := s.entityMap(model.KindCharacteristic)[p.CharacteristicID]; ok && !ce.Deleted {
		var c struct {
			Type  string  `json:"type"`
			Scale float64 `json:"scale"`
		}
		if err := json.Unmarshal(ce.Payload, &c); err == nil {
			min, max, evaluated := characteristicRange(c.Type, c.Scale)
			if !evaluated {
				return rejected(index, "validation")
			}
			if p.Points < min || p.Points > max {
				return rejected(index, "validation")
			}
		}
	}
	// Членство — по группе товара.
	groupID := ""
	if pe, ok := s.entityMap(model.KindProduct)[p.ProductID]; ok && !pe.Deleted {
		if code := s.checkGroupScopeLocked(pe.GroupID, userID); code != "" {
			return rejected(index, code)
		}
		groupID = pe.GroupID
	}
	// Товар еще не известен (придет в этом же пакете раньше/позже):
	// сохраняем без группы — в снимки запись не попадет, пока не появится товар.

	if exists {
		if stored.Deleted {
			return rejected(index, "not_found")
		}
		if staleLocked(stored, opTime) {
			return applied(index)
		}
	}
	s.putEntityLocked(model.KindRating, op.EntityID, model.Entity{
		UpdatedAt: opTime.UTC().Format(time.RFC3339Nano),
		GroupID:   groupID,
		Payload:   op.Payload,
	})
	return applied(index)
}

// ---------------------------------------------------------------------------
// Комментарий: только свой, группа — по товару.
// ---------------------------------------------------------------------------

type commentPayload struct {
	ID        string `json:"id"`
	ProductID string `json:"productId"`
	AuthorID  string `json:"authorId"`
	Text      string `json:"text"`
}

func (s *Store) applyCommentLocked(userID string, index int, op Op) OpResult {
	stored, exists := s.entityMap(model.KindComment)[op.EntityID]
	opTime, _ := parseTime(op.UpdatedAt)

	if op.Deleted {
		if !exists || stored.Deleted {
			return applied(index)
		}
		var old commentPayload
		if err := json.Unmarshal(stored.Payload, &old); err != nil || old.AuthorID != userID {
			return rejected(index, "forbidden")
		}
		s.tombstoneLocked(model.KindComment, op.EntityID, opTime)
		return applied(index)
	}

	var p commentPayload
	if err := json.Unmarshal(op.Payload, &p); err != nil {
		return rejected(index, "validation")
	}
	if p.ID == "" || p.ID != op.EntityID || p.ProductID == "" {
		return rejected(index, "validation")
	}
	if p.AuthorID != userID {
		return rejected(index, "forbidden") // только свои комментарии
	}
	if strings.TrimSpace(p.Text) == "" || len(p.Text) > maxCommentLen {
		return rejected(index, "validation")
	}
	groupID := ""
	if pe, ok := s.entityMap(model.KindProduct)[p.ProductID]; ok && !pe.Deleted {
		if code := s.checkGroupScopeLocked(pe.GroupID, userID); code != "" {
			return rejected(index, code)
		}
		groupID = pe.GroupID
	}

	if exists {
		if stored.Deleted {
			return rejected(index, "not_found")
		}
		if staleLocked(stored, opTime) {
			return applied(index)
		}
	}
	s.putEntityLocked(model.KindComment, op.EntityID, model.Entity{
		UpdatedAt: opTime.UTC().Format(time.RFC3339Nano),
		GroupID:   groupID,
		Payload:   op.Payload,
	})
	return applied(index)
}
