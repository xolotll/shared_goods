// Package model содержит типы данных, разделяемые между пакетами бэкенда.
//
// Форматы JSON согласованы с мобильным приложением (см.
// lib/domain/sync/sync_models.dart и lib/domain/models/*.dart):
// сервер хранит сущности как прозрачные JSON-документы и валидирует их,
// не переопределяя структуру.
package model

import "encoding/json"

// Типы сущностей протокола синхронизации (EntityType на клиенте).
const (
	KindUser         = "user"
	KindGroup        = "group"
	KindCategory     = "category"
	KindCharacteristic = "characteristic"
	KindProduct      = "product"
	KindRating       = "rating"
	KindComment      = "comment"
)

// ValidKind сообщает, известен ли тип сущности.
func ValidKind(kind string) bool {
	switch kind {
	case KindUser, KindGroup, KindCategory, KindCharacteristic,
		KindProduct, KindRating, KindComment:
		return true
	}
	return false
}

// User — профиль пользователя в том виде, в котором его видит клиент
// (JSON-поля совпадают с UserProfile.toJson на клиенте).
// Учетные данные (хеш пароля) хранятся отдельно, в Credentials.
type User struct {
	ID        string `json:"id"`
	Email     string `json:"email"`
	Name      string `json:"name"`
	PhotoURL  string `json:"photoUrl,omitempty"`
	CreatedAt string `json:"createdAt"`
	UpdatedAt string `json:"updatedAt"`
}

// Credential — хеш пароля (полный формат pbkdf2$<iter>$<salt>$<key>),
// отделен от профиля, чтобы никогда не попадать в ответы API.
type Credential struct {
	Hash string `json:"hash"`
}

// Session — активная сессия пользователя.
// Ключом в хранилище служит SHA-256 токена (сам токен не хранится).
type Session struct {
	UserID    string `json:"userId"`
	CreatedAt string `json:"createdAt"`
	ExpiresAt string `json:"expiresAt"`
}

// PasswordReset — одноразовый код сброса пароля (без SMTP админ
// передает код пользователю из лога сервера).
type PasswordReset struct {
	Email     string `json:"email"`
	CodeHash  string `json:"codeHash"` // hex
	ExpiresAt string `json:"expiresAt"`
}

// Entity — сохраненная сущность протокола синхронизации.
// Payload — исходный JSON от клиента (проверенный, но не переформатированный),
// поэтому снимок гарантированно совпадает с ожиданиями клиента.
type Entity struct {
	UpdatedAt string          `json:"updatedAt"` // RFC3339, UTC
	Deleted   bool            `json:"deleted"`
	GroupID   string          `json:"groupId,omitempty"` // денормализация для среза данных
	Payload   json.RawMessage `json:"payload,omitempty"`
}
