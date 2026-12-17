package httpapi

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"mime/multipart"
	"net/http"
	"net/http/httptest"
	"net/textproto"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"sharedgoods/backend/internal/config"
	"sharedgoods/backend/internal/store"
)

// newTestServer поднимает сервер на временном каталоге с быстрым PBKDF2.
func newTestServer(t *testing.T) (*httptest.Server, *store.Store) {
	t.Helper()
	dir := t.TempDir()
	st, err := store.Open(dir+"/state.json", 10000, time.Hour)
	if err != nil {
		t.Fatalf("store.Open: %v", err)
	}
	cfg := config.Config{
		Addr:             "test",
		DataDir:          dir,
		SessionTTL:       time.Hour,
		PBKDF2Iterations: 10000,
		MaxUploadBytes:   1024 * 1024,
	}
	ts := httptest.NewServer(New(cfg, st).Handler())
	t.Cleanup(ts.Close)
	return ts, st
}

type M = map[string]any

func doJSON(t *testing.T, ts *httptest.Server, method, path, token string, body any) (int, M) {
	t.Helper()
	var rd io.Reader
	if body != nil {
		raw, err := json.Marshal(body)
		if err != nil {
			t.Fatalf("marshal: %v", err)
		}
		rd = bytes.NewReader(raw)
	}
	req, err := http.NewRequest(method, ts.URL+path, rd)
	if err != nil {
		t.Fatalf("request: %v", err)
	}
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	resp, err := ts.Client().Do(req)
	if err != nil {
		t.Fatalf("%s %s: %v", method, path, err)
	}
	defer resp.Body.Close()
	out := M{}
	raw, _ := io.ReadAll(resp.Body)
	if len(raw) > 0 {
		if err := json.Unmarshal(raw, &out); err != nil {
			t.Fatalf("%s %s: мусор в ответе: %s", method, path, raw)
		}
	}
	return resp.StatusCode, out
}

func register(t *testing.T, ts *httptest.Server, name, email string) (token string, userID string) {
	t.Helper()
	code, out := doJSON(t, ts, "POST", "/v1/auth/register", "", M{
		"name": name, "email": email, "password": "secret1",
	})
	if code != http.StatusCreated {
		t.Fatalf("register %s: статус %d, ответ %v", email, code, out)
	}
	token, _ = out["token"].(string)
	if token == "" {
		t.Fatalf("register %s: пустой токен", email)
	}
	user := out["user"].(map[string]any)
	return token, user["id"].(string)
}

// dartTime — формат клиента: локальное ISO-8601 без смещения.
func dartTime(t *testing.T, when time.Time) string {
	t.Helper()
	return when.Format("2006-01-02T15:04:05.000000")
}

func nowDart(t *testing.T) string { return dartTime(t, time.Now()) }

func op(kind, entityID string, deleted bool, payload M, updatedAt string) M {
	return M{
		"type":      kind,
		"entityId":  entityID,
		"deleted":   deleted,
		"payload":   payload,
		"updatedAt": updatedAt,
	}
}

func sendOps(t *testing.T, ts *httptest.Server, token string, ops ...M) []M {
	t.Helper()
	code, out := doJSON(t, ts, "POST", "/v1/sync/ops", token, M{"ops": ops})
	if code != http.StatusOK {
		t.Fatalf("sync/ops: статус %d, ответ %v", code, out)
	}
	raw, _ := json.Marshal(out["results"])
	var results []M
	if err := json.Unmarshal(raw, &results); err != nil {
		t.Fatalf("sync/ops: разбор results: %v", err)
	}
	return results
}

func expectStatus(t *testing.T, res M, status string) {
	t.Helper()
	if res["status"] != status {
		t.Fatalf("ожидался статус %q, получен %v (code=%v)", status, res["status"], res["code"])
	}
}

func snapshot(t *testing.T, ts *httptest.Server, token string) map[string][]M {
	t.Helper()
	code, out := doJSON(t, ts, "GET", "/v1/sync", token, nil)
	if code != http.StatusOK {
		t.Fatalf("sync: статус %d", code)
	}
	result := map[string][]M{}
	for _, kind := range []string{
		"users", "groups", "categories", "characteristics", "products", "ratings", "comments",
	} {
		raw, _ := json.Marshal(out[kind])
		var list []M
		if err := json.Unmarshal(raw, &list); err != nil {
			t.Fatalf("sync: разбор %s: %v", kind, err)
		}
		result[kind] = list
	}
	return result
}

func makeGroup(t *testing.T, ownerToken, ownerID, groupID, name, code string) M {
	return M{
		"id":         groupID,
		"name":       name,
		"ownerId":    ownerID,
		"memberIds":  []string{ownerID},
		"inviteCode": code,
		"settings": M{
			"hideOthersRatingsUntilRated": false,
			"divergenceThreshold":         3.0,
		},
		"createdAt": nowDart(t),
		"updatedAt": nowDart(t),
	}
}

func TestHealth(t *testing.T) {
	ts, _ := newTestServer(t)
	code, out := doJSON(t, ts, "GET", "/v1/health", "", nil)
	if code != 200 || out["status"] != "ok" {
		t.Fatalf("health: %d %v", code, out)
	}
}

func TestAuthFlow(t *testing.T) {
	ts, _ := newTestServer(t)

	// Регистрация.
	tokenA, idA := register(t, ts, "Анна", "anna@example.com")
	if idA == "" {
		t.Fatal("нет id пользователя")
	}

	// Повторная регистрация того же email.
	code, _ := doJSON(t, ts, "POST", "/v1/auth/register", "", M{
		"name": "Кто-то", "email": "ANNA@example.com", "password": "secret1",
	})
	if code != http.StatusConflict {
		t.Fatalf("повторная регистрация: ожидался 409, получен %d", code)
	}

	// Слабый пароль отклоняется.
	code, _ = doJSON(t, ts, "POST", "/v1/auth/register", "", M{
		"name": "Борис", "email": "b@example.com", "password": "123",
	})
	if code != http.StatusBadRequest {
		t.Fatalf("слабый пароль: ожидался 400, получен %d", code)
	}

	// Вход с неверным паролем.
	code, _ = doJSON(t, ts, "POST", "/v1/auth/login", "",
		M{"email": "anna@example.com", "password": "wrong"})
	if code != http.StatusUnauthorized {
		t.Fatalf("неверный пароль: ожидался 401, получен %d", code)
	}
	// Вход с несуществующим email — тот же статус.
	code, _ = doJSON(t, ts, "POST", "/v1/auth/login", "",
		M{"email": "ghost@example.com", "password": "wrong"})
	if code != http.StatusUnauthorized {
		t.Fatalf("несуществующий email: ожидался 401, получен %d", code)
	}

	// Корректный вход.
	code, out := doJSON(t, ts, "POST", "/v1/auth/login", "",
		M{"email": "Anna@Example.com ", "password": "secret1"})
	if code != http.StatusOK {
		t.Fatalf("вход: ожидался 200, получен %d", code)
	}
	tokenB, _ := out["token"].(string)

	// me.
	code, out = doJSON(t, ts, "GET", "/v1/auth/me", tokenB, nil)
	if code != 200 || out["user"].(map[string]any)["id"] != idA {
		t.Fatalf("me: %d %v", code, out)
	}
	// Без токена — 401.
	code, _ = doJSON(t, ts, "GET", "/v1/auth/me", "", nil)
	if code != http.StatusUnauthorized {
		t.Fatalf("me без токена: ожидался 401, получен %d", code)
	}

	// Выход, токен отзывается.
	code, _ = doJSON(t, ts, "POST", "/v1/auth/logout", tokenA, nil)
	if code != http.StatusNoContent {
		t.Fatalf("logout: %d", code)
	}
	code, _ = doJSON(t, ts, "GET", "/v1/auth/me", tokenA, nil)
	if code != http.StatusUnauthorized {
		t.Fatalf("me после logout: ожидался 401, получен %d", code)
	}
}

func TestSyncIsolationAndJoin(t *testing.T) {
	ts, _ := newTestServer(t)
	tokenA, idA := register(t, ts, "Анна", "anna@example.com")
	tokenB, idB := register(t, ts, "Борис", "boris@example.com")

	// Анна создает группу.
	groupID := "g-anna-1"
	group := makeGroup(t, tokenA, idA, groupID, "Квартира", "AB2C-D9F2")
	res := sendOps(t, ts, tokenA, op("group", groupID, false, group, nowDart(t)))
	expectStatus(t, res[0], "applied")

	// Снимок Бориса: группы Анны нет, профиля Анны нет.
	snapB := snapshot(t, ts, tokenB)
	if len(snapB["groups"]) != 0 || len(snapB["users"]) != 1 {
		t.Fatalf("изоляция нарушена: %+v", snapB)
	}
	if snapB["users"][0]["id"] != idB {
		t.Fatalf("в снимке Бориса чужой профиль: %+v", snapB["users"])
	}

	// Борис не может создать группу с чужим ownerId.
	fake := makeGroup(t, tokenB, idA, "g-fake", "Фейк", "ZZZZ-ZZZZ")
	fake["ownerId"] = idA
	fake["memberIds"] = []string{idA, idB}
	res = sendOps(t, ts, tokenB, op("group", "g-fake", false, fake, nowDart(t)))
	expectStatus(t, res[0], "rejected")
	if res[0]["code"] != "forbidden" {
		t.Fatalf("fake group: %v", res[0])
	}

	// Вход по коду приглашения.
	code, out := doJSON(t, ts, "POST", "/v1/groups/join", tokenB, M{"code": "ab2c-d9f2"})
	if code != http.StatusOK {
		t.Fatalf("join: статус %d, ответ %v", code, out)
	}
	// Повторный вход — тот же 200 с alreadyMember (идемпотентность).
	code, out = doJSON(t, ts, "POST", "/v1/groups/join", tokenB, M{"code": "AB2C-D9F2"})
	if code != http.StatusOK || out["alreadyMember"] != true {
		t.Fatalf("повторный join: ожидался 200/alreadyMember, получен %d %v", code, out)
	}
	// Несуществующий код — 404.
	code, _ = doJSON(t, ts, "POST", "/v1/groups/join", tokenB, M{"code": "XXXX-XXXX"})
	if code != http.StatusNotFound {
		t.Fatalf("join по плохому коду: ожидался 404, получен %d", code)
	}

	// Теперь Борис видит группу и профиль Анны.
	snapB = snapshot(t, ts, tokenB)
	if len(snapB["groups"]) != 1 || snapB["groups"][0]["id"] != groupID {
		t.Fatalf("после join группа не видна: %+v", snapB["groups"])
	}
	if len(snapB["users"]) != 2 {
		t.Fatalf("после join профили: %+v", snapB["users"])
	}

	// Анна создает категорию, характеристику и товар.
	res = sendOps(t, ts, tokenA,
		op("category", "cat-1", false, M{
			"id": "cat-1", "groupId": groupID, "name": "Техника", "emoji": "📱",
			"characteristicIds": []string{"char-1"},
			"createdAt": nowDart(t), "updatedAt": nowDart(t),
		}, nowDart(t)),
		op("characteristic", "char-1", false, M{
			"id": "char-1", "groupId": groupID, "name": "Качество",
			"type": "scale10", "infoKind": "text", "scale": 10, "weight": 1.5,
		}, nowDart(t)),
		op("product", "prod-1", false, M{
			"id": "prod-1", "groupId": groupID, "categoryId": "cat-1",
			"name": "Пылесос", "price": "5000", "linkUrl": "https://shop.example/x",
			"infoValues": M{}, "characteristicIds": []string{"char-1"},
			"createdById": idA, "createdAt": nowDart(t), "updatedAt": nowDart(t),
		}, nowDart(t)),
	)
	for _, r := range res {
		expectStatus(t, r, "applied")
	}

	// Борис видит их в снимке.
	snapB = snapshot(t, ts, tokenB)
	if len(snapB["categories"]) != 1 || len(snapB["characteristics"]) != 1 ||
		len(snapB["products"]) != 1 {
		t.Fatalf("после join данные группы не видны: %+v", snapB)
	}

	// Борис ставит свою оценку — ок.
	res = sendOps(t, ts, tokenB, op("rating", "prod-1|char-1|"+idB, false, M{
		"productId": "prod-1", "characteristicId": "char-1",
		"userId": idB, "points": 8.0, "updatedAt": nowDart(t),
	}, nowDart(t)))
	expectStatus(t, res[0], "applied")

	// Попытка поставить оценку от имени Анны — запрещена.
	res = sendOps(t, ts, tokenB, op("rating", "prod-1|char-1|"+idA, false, M{
		"productId": "prod-1", "characteristicId": "char-1",
		"userId": idA, "points": 8.0, "updatedAt": nowDart(t),
	}, nowDart(t)))
	expectStatus(t, res[0], "rejected")
	if res[0]["code"] != "forbidden" {
		t.Fatalf("чужая оценка: %v", res[0])
	}

	// Оценка вне диапазона шкалы — валидация.
	res = sendOps(t, ts, tokenB, op("rating", "prod-1|char-1|"+idB, false, M{
		"productId": "prod-1", "characteristicId": "char-1",
		"userId": idB, "points": 99.0, "updatedAt": nowDart(t),
	}, nowDart(t)))
	expectStatus(t, res[0], "rejected")
	if res[0]["code"] != "validation" {
		t.Fatalf("вне диапазона: %v", res[0])
	}

	// Комментарий: свой — ок; с authorId Анны — запрещен.
	res = sendOps(t, ts, tokenB, op("comment", "com-1", false, M{
		"id": "com-1", "productId": "prod-1", "authorId": idB,
		"text": "Норм пылесос", "createdAt": nowDart(t), "updatedAt": nowDart(t),
	}, nowDart(t)))
	expectStatus(t, res[0], "applied")
	res = sendOps(t, ts, tokenB, op("comment", "com-2", false, M{
		"id": "com-2", "productId": "prod-1", "authorId": idA,
		"text": "Подделка", "createdAt": nowDart(t), "updatedAt": nowDart(t),
	}, nowDart(t)))
	expectStatus(t, res[0], "rejected")
	if res[0]["code"] != "forbidden" {
		t.Fatalf("чужой комментарий: %v", res[0])
	}

	// Обе оценки видны обоим; комментарий Бориса виден Анне.
	snapA := snapshot(t, ts, tokenA)
	borisRatings := 0
	for _, r := range snapA["ratings"] {
		if r["userId"] == idB {
			borisRatings++
		}
	}
	if len(snapA["ratings"]) != 1 || borisRatings != 1 {
		t.Fatalf("оценки в снимке Анны: %+v", snapA["ratings"])
	}
	if len(snapA["comments"]) != 1 {
		t.Fatalf("комментарии в снимке Анны: %+v", snapA["comments"])
	}
}

func TestGroupPermissionsAndDelete(t *testing.T) {
	ts, _ := newTestServer(t)
	tokenA, idA := register(t, ts, "Анна", "anna@example.com")
	tokenB, idB := register(t, ts, "Борис", "boris@example.com")

	groupID := "grp-1"
	group := makeGroup(t, tokenA, idA, groupID, "Дом", "QW3R-TY9P")
	expectStatus(t, sendOps(t, ts, tokenA, op("group", groupID, false, group, nowDart(t)))[0], "applied")
	if _, out := doJSON(t, ts, "POST", "/v1/groups/join", tokenB, M{"code": "QW3R-TY9P"}); out["alreadyMember"] != false {
		t.Fatalf("join: %v", out)
	}

	// Борис (не владелец) пытается переименовать группу — запрещено.
	renamed := makeGroup(t, tokenA, idA, groupID, "Дом переименован", "QW3R-TY9P")
	renamed["memberIds"] = []string{idA, idB}
	renamed["updatedAt"] = nowDart(t)
	res := sendOps(t, ts, tokenB, op("group", groupID, false, renamed, nowDart(t)))
	expectStatus(t, res[0], "rejected")
	if res[0]["code"] != "forbidden" {
		t.Fatalf("переименование не-владельцем: %v", res[0])
	}

	// Борис удаляет товар Анны (товар общий — можно, он участник).
	expectStatus(t, sendOps(t, ts, tokenA, op("product", "p1", false, M{
		"id": "p1", "groupId": groupID, "name": "Кресло", "infoValues": M{},
		"characteristicIds": []string{}, "createdById": idA,
		"createdAt": nowDart(t), "updatedAt": nowDart(t),
	}, nowDart(t)))[0], "applied")
	expectStatus(t, sendOps(t, ts, tokenB, op("product", "p1", true, M{}, nowDart(t)))[0], "applied")

	// Борис выходит из группы.
	left := makeGroup(t, tokenA, idA, groupID, "Дом", "QW3R-TY9P")
	left["memberIds"] = []string{idA}
	res = sendOps(t, ts, tokenB, op("group", groupID, false, left, nowDart(t)))
	expectStatus(t, res[0], "applied")

	// После выхода Борису запрещено менять данные группы.
	expectStatus(t, sendOps(t, ts, tokenB, op("category", "c-after-leave", false, M{
		"id": "c-after-leave", "groupId": groupID, "name": "Разное",
		"characteristicIds": []string{}, "createdAt": nowDart(t), "updatedAt": nowDart(t),
	}, nowDart(t)))[0], "rejected")

	// Борис не может удалить группу (не владелец).
	expectStatus(t, sendOps(t, ts, tokenB, op("group", groupID, true, M{}, nowDart(t)))[0], "rejected")

	// Анна создает новую категорию и товар, потом удаляет группу.
	expectStatus(t, sendOps(t, ts, tokenA,
		op("category", "c1", false, M{
			"id": "c1", "groupId": groupID, "name": "Мебель", "emoji": "🪑",
			"characteristicIds": []string{}, "createdAt": nowDart(t), "updatedAt": nowDart(t),
		}, nowDart(t)),
		op("product", "p2", false, M{
			"id": "p2", "groupId": groupID, "name": "Стол", "infoValues": M{},
			"characteristicIds": []string{}, "createdById": idA,
			"createdAt": nowDart(t), "updatedAt": nowDart(t),
		}, nowDart(t)),
	)[0], "applied")
	expectStatus(t, sendOps(t, ts, tokenA, op("group", groupID, true, M{}, nowDart(t)))[0], "applied")

	// Каскад: в снимке Анны не осталось данных группы.
	snapA := snapshot(t, ts, tokenA)
	for _, kind := range []string{"groups", "categories", "products"} {
		if len(snapA[kind]) != 0 {
			t.Fatalf("после удаления группы %s не пуст: %+v", kind, snapA[kind])
		}
	}

	// «Воскресить» группу нельзя.
	expectStatus(t, sendOps(t, ts, tokenA, op("group", groupID, false,
		makeGroup(t, tokenA, idA, groupID, "Дом", "QW3R-TY9P"), nowDart(t)))[0], "rejected")
}

func TestLWWAndDeletes(t *testing.T) {
	ts, _ := newTestServer(t)
	tokenA, idA := register(t, ts, "Анна", "anna@example.com")

	older := dartTime(t, time.Now().Add(-2*time.Hour))
	newer := dartTime(t, time.Now())
	oldest := dartTime(t, time.Now().Add(-3*time.Hour))

	grp := makeGroup(t, tokenA, idA, "g1", "Версия 2", "AAAA-BBB2")
	grp["createdAt"] = oldest
	grp["updatedAt"] = older
	expectStatus(t, sendOps(t, ts, tokenA, op("group", "g1", false, grp, older))[0], "applied")

	// Более старая версия не откатывает новую.
	grpOld := makeGroup(t, tokenA, idA, "g1", "Версия 1 (старая)", "AAAA-BBB2")
	grpOld["createdAt"] = oldest
	grpOld["updatedAt"] = oldest
	expectStatus(t, sendOps(t, ts, tokenA, op("group", "g1", false, grpOld, oldest))[0], "applied")
	if snap := snapshot(t, ts, tokenA); snap["groups"][0]["name"] != "Версия 2" {
		t.Fatalf("LWW нарушен: %+v", snap["groups"])
	}

	// Более новая — обновляет.
	grpNew := makeGroup(t, tokenA, idA, "g1", "Версия 3", "AAAA-BBB2")
	grpNew["createdAt"] = oldest
	grpNew["updatedAt"] = newer
	expectStatus(t, sendOps(t, ts, tokenA, op("group", "g1", false, grpNew, newer))[0], "applied")

	// Удаление с более свежим временем — стирает; повторное удаление — no-op.
	expectStatus(t, sendOps(t, ts, tokenA, op("group", "g1", true, M{}, dartTime(t, time.Now().Add(time.Hour))))[0], "applied")
	expectStatus(t, sendOps(t, ts, tokenA, op("group", "g1", true, M{}, dartTime(t, time.Now().Add(2*time.Hour))))[0], "applied")
	if snap := snapshot(t, ts, tokenA); len(snap["groups"]) != 0 {
		t.Fatalf("группа не удалена: %+v", snap["groups"])
	}
}

func TestUserOpsAndProfile(t *testing.T) {
	ts, _ := newTestServer(t)
	tokenA, idA := register(t, ts, "Анна", "anna@example.com")
	tokenB, _ := register(t, ts, "Борис", "boris@example.com")

	// Свой профиль: смена имени и фото.
	res := sendOps(t, ts, tokenA, op("user", idA, false, M{
		"id": idA, "email": "anna@example.com", "name": "Анна П.",
		"photoUrl": "https://cdn.example/a.jpg",
		"createdAt": nowDart(t), "updatedAt": nowDart(t),
	}, nowDart(t)))
	expectStatus(t, res[0], "applied")
	_, out := doJSON(t, ts, "GET", "/v1/auth/me", tokenA, nil)
	u := out["user"].(map[string]any)
	if u["name"] != "Анна П." || u["photoUrl"] != "https://cdn.example/a.jpg" {
		t.Fatalf("профиль не обновился: %v", u)
	}

	// photoUrl: null — снимается.
	res = sendOps(t, ts, tokenA, op("user", idA, false, M{
		"id": idA, "email": "anna@example.com", "name": "Анна П.", "photoUrl": nil,
		"createdAt": nowDart(t), "updatedAt": nowDart(t),
	}, nowDart(t)))
	expectStatus(t, res[0], "applied")
	_, out = doJSON(t, ts, "GET", "/v1/auth/me", tokenA, nil)
	if _, has := out["user"].(map[string]any)["photoUrl"]; has {
		t.Fatalf("photoUrl не снялся: %v", out["user"])
	}

	// Email менять нельзя.
	res = sendOps(t, ts, tokenA, op("user", idA, false, M{
		"id": idA, "email": "hacker@example.com", "name": "Анна",
		"createdAt": nowDart(t), "updatedAt": nowDart(t),
	}, nowDart(t)))
	expectStatus(t, res[0], "rejected")
	if res[0]["code"] != "forbidden" {
		t.Fatalf("смена email: %v", res[0])
	}

	// Чужой профиль менять нельзя (даже владелец группы).
	res = sendOps(t, ts, tokenA, op("user", idAOf(t, tokenB, ts), false, M{
		"id": idAOf(t, tokenB, ts), "email": "boris@example.com", "name": "Взломано",
		"createdAt": nowDart(t), "updatedAt": nowDart(t),
	}, nowDart(t)))
	expectStatus(t, res[0], "rejected")
	if res[0]["code"] != "forbidden" {
		t.Fatalf("чужой профиль: %v", res[0])
	}

	// Удаление профиля через синхронизацию запрещено.
	res = sendOps(t, ts, tokenA, op("user", idA, true, M{}, nowDart(t)))
	expectStatus(t, res[0], "rejected")
}

// idAOf — id пользователя по токену (для краткости теста).
func idAOf(t *testing.T, token string, ts *httptest.Server) string {
	t.Helper()
	_, out := doJSON(t, ts, "GET", "/v1/auth/me", token, nil)
	return out["user"].(map[string]any)["id"].(string)
}

// TestGroupMembershipServerAuthoritative — членство группы не
// переписывается операцией с устаревшим кэшем: вошедший по коду
// участник не исчезает после правок группы владельцем.
func TestGroupMembershipServerAuthoritative(t *testing.T) {
	ts, _ := newTestServer(t)
	tokenA, idA := register(t, ts, "Анна", "anna@example.com")
	tokenB, _ := register(t, ts, "Борис", "boris@example.com")

	groupID := "g-1"
	expectStatus(t, sendOps(t, ts, tokenA, op("group", groupID, false,
		makeGroup(t, tokenA, idA, groupID, "Квартира", "CD2E-FH9J"), nowDart(t)))[0], "applied")

	// Борис входит по коду приглашения.
	code, out := doJSON(t, ts, "POST", "/v1/groups/join", tokenB, M{"code": "cd2e-fh9j"})
	if code != http.StatusOK {
		t.Fatalf("join: %d %v", code, out)
	}

	// Устаревший кэш владельца: memberIds без Бориса, имя новое.
	stale := makeGroup(t, tokenA, idA, groupID, "Квартира 2", "CD2E-FH9J")
	stale["memberIds"] = []string{idA}
	res := sendOps(t, ts, tokenA, op("group", groupID, false, stale, nowDart(t)))
	expectStatus(t, res[0], "applied")

	// Переименование применилось, но членство на сервере не пострадало.
	snap := snapshot(t, ts, tokenB)
	if len(snap["groups"]) != 1 {
		t.Fatalf("Бориса молча выкинуло из группы: %+v", snap["groups"])
	}
	if snap["groups"][0]["name"] != "Квартира 2" {
		t.Fatalf("правка владельца не применилась: %+v", snap["groups"])
	}
	members, _ := snap["groups"][0]["memberIds"].([]any)
	if len(members) != 2 {
		t.Fatalf("состав группы изменился: %+v", snap["groups"][0])
	}

	// Участник по-прежнему выходит сам (своя операция).
	left := makeGroup(t, tokenA, idA, groupID, "Квартира 2", "CD2E-FH9J")
	left["memberIds"] = []string{idA}
	res = sendOps(t, ts, tokenB, op("group", groupID, false, left, nowDart(t)))
	expectStatus(t, res[0], "applied")
	snap = snapshot(t, ts, tokenB)
	if len(snap["groups"]) != 0 {
		t.Fatalf("выход из группы не сработал: %+v", snap["groups"])
	}
}

// TestWebDirServing — раздача web-версии с того же origin, что и API.
func TestWebDirServing(t *testing.T) {
	root := t.TempDir() // здесь state.json (данные)
	web := filepath.Join(root, "web")
	write := func(rel, content string) {
		t.Helper()
		full := filepath.Join(web, rel)
		if err := os.MkdirAll(filepath.Dir(full), 0o755); err != nil {
			t.Fatalf("mkdir: %v", err)
		}
		if err := os.WriteFile(full, []byte(content), 0o644); err != nil {
			t.Fatalf("write %s: %v", rel, err)
		}
	}
	write("index.html", "<html>sg-web</html>")
	write("assets/AssetManifest.bin", "asset-bytes")
	write("icons/Icon-192.png", "png-bytes")

	st, err := store.Open(filepath.Join(root, "state.json"), 10000, time.Hour)
	if err != nil {
		t.Fatalf("store.Open: %v", err)
	}
	cfg := config.Config{
		Addr:             "test",
		DataDir:          root,
		SessionTTL:       time.Hour,
		PBKDF2Iterations: 10000,
		MaxUploadBytes:   1024 * 1024,
		WebDir:           web,
	}
	ts := httptest.NewServer(New(cfg, st).Handler())
	t.Cleanup(ts.Close)

	get := func(p string) (int, http.Header, string) {
		t.Helper()
		resp, err := ts.Client().Get(ts.URL + p)
		if err != nil {
			t.Fatalf("GET %s: %v", p, err)
		}
		defer resp.Body.Close()
		raw, _ := io.ReadAll(resp.Body)
		return resp.StatusCode, resp.Header, string(raw)
	}

	// Корень — index.html, без долгого кэша.
	code, h, body := get("/")
	if code != http.StatusOK || body != "<html>sg-web</html>" {
		t.Fatalf("/ : %d %q", code, body)
	}
	if h.Get("Cache-Control") != "no-cache" {
		t.Fatalf("кэш index.html: %q", h.Get("Cache-Control"))
	}

	// Существующий ассет — с долгим кэшем.
	code, h, body = get("/assets/AssetManifest.bin")
	if code != http.StatusOK || body != "asset-bytes" {
		t.Fatalf("asset: %d %q", code, body)
	}
	if h.Get("Cache-Control") != "public, max-age=604800" {
		t.Fatalf("кэш asset: %q", h.Get("Cache-Control"))
	}

	// Незнакомый путь — SPA-fallback на index.html.
	code, _, body = get("/some/route")
	if code != http.StatusOK || body != "<html>sg-web</html>" {
		t.Fatalf("fallback: %d %q", code, body)
	}

	// Попытка выйти за каталог web — не отдает state.json.
	code, _, body = get("/../state.json")
	if code != http.StatusOK || strings.Contains(body, "credentials") ||
		!strings.Contains(body, "sg-web") {
		t.Fatalf("traversal: %d %q", code, body)
	}

	// API работает как раньше.
	code, out := doJSON(t, ts, "GET", "/v1/health", "", nil)
	if code != http.StatusOK || out["status"] != "ok" {
		t.Fatalf("health рядом со статикой: %d %v", code, out)
	}
}

func TestInviteCodeCollision(t *testing.T) {
	ts, _ := newTestServer(t)
	tokenA, idA := register(t, ts, "Анна", "anna@example.com")
	tokenB, idB := register(t, ts, "Борис", "boris@example.com")

	expectStatus(t, sendOps(t, ts, tokenA, op("group", "ga", false,
		makeGroup(t, tokenA, idA, "ga", "Группа А", "ABCD-EFGH"), nowDart(t)))[0], "applied")
	res := sendOps(t, ts, tokenB, op("group", "gb", false,
		makeGroup(t, tokenB, idB, "gb", "Группа Б", "ABCD-EFGH"), nowDart(t)))
	expectStatus(t, res[0], "applied")

	snapA := snapshot(t, ts, tokenA)
	snapB := snapshot(t, ts, tokenB)
	codeA := snapA["groups"][0]["inviteCode"].(string)
	codeB := snapB["groups"][0]["inviteCode"].(string)
	if codeA == codeB {
		t.Fatalf("коллизия кодов не устранена: %s == %s", codeA, codeB)
	}
}

func TestFilesUploadAndServe(t *testing.T) {
	ts, _ := newTestServer(t)
	tokenA, _ := register(t, ts, "Анна", "anna@example.com")

	// Минимальный валидный PNG (1x1).
	png := []byte{
		0x89, 'P', 'N', 'G', '\r', '\n', 0x1a, '\n', // сигнатура
		0, 0, 0, 13, 'I', 'H', 'D', 'R',
		0, 0, 0, 1, 0, 0, 0, 1, 8, 6, 0, 0, 0, 0, 0, 0, 0, 0,
		0, 0, 0, 0, 'I', 'E', 'N', 'D', 0xAE, 0x42, 0x60, 0x82,
	}

	// multipart-загрузка.
	var buf bytes.Buffer
	mw := multipartWriter(&buf, "file", "photo.png", "image/png", png)
	req, err := http.NewRequest("POST", ts.URL+"/v1/files", &buf)
	if err != nil {
		t.Fatal(err)
	}
	req.Header.Set("Content-Type", mw)
	req.Header.Set("Authorization", "Bearer "+tokenA)
	resp, err := ts.Client().Do(req)
	if err != nil {
		t.Fatal(err)
	}
	body, _ := io.ReadAll(resp.Body)
	resp.Body.Close()
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("upload: статус %d, тело %s", resp.StatusCode, body)
	}
	var out M
	json.Unmarshal(body, &out)
	path, _ := out["path"].(string)
	if path == "" || !strings.HasPrefix(path, "/v1/files/") {
		t.Fatalf("upload: путь %v", out)
	}

	// Выдача: правильный Content-Type и тело.
	get, err := ts.Client().Get(ts.URL + path)
	if err != nil {
		t.Fatal(err)
	}
	got, _ := io.ReadAll(get.Body)
	get.Body.Close()
	if get.StatusCode != 200 || get.Header.Get("Content-Type") != "image/png" {
		t.Fatalf("GET файла: %d %s", get.StatusCode, get.Header.Get("Content-Type"))
	}
	if !bytes.HasPrefix(got, png[:8]) {
		t.Fatal("GET файла: тело не совпадает")
	}
	if get.Header.Get("X-Content-Type-Options") != "nosniff" {
		t.Fatal("нет nosniff")
	}

	// Попытка обхода пути — отклоняется.
	if code, _ := doJSON(t, ts, "GET", "/v1/files/..%2fstate.json", "", nil); code != 404 {
		t.Fatalf("traversal: %d", code)
	}
	// Несуществующий файл — 404.
	if code, _ := doJSON(t, ts, "GET", "/v1/files/"+"0123456789abcdef0123456789abcdef.png", "", nil); code != 404 {
		t.Fatalf("несуществующий файл: %d", code)
	}

	// Не-изображение отклоняется.
	var buf2 bytes.Buffer
	ct2 := multipartWriter(&buf2, "file", "evil.txt", "image/png", []byte("это не картинка"))
	req2, _ := http.NewRequest("POST", ts.URL+"/v1/files", &buf2)
	req2.Header.Set("Content-Type", ct2)
	req2.Header.Set("Authorization", "Bearer "+tokenA)
	resp2, err := ts.Client().Do(req2)
	if err != nil {
		t.Fatal(err)
	}
	resp2.Body.Close()
	if resp2.StatusCode != http.StatusBadRequest {
		t.Fatalf("не-изображение: ожидался 400, получен %d", resp2.StatusCode)
	}
}

func multipartWriter(buf *bytes.Buffer, field, filename, ctype string, content []byte) string {
	w := multipart.NewWriter(buf)
	h := textproto.MIMEHeader{}
	h.Set("Content-Disposition",
		fmt.Sprintf(`form-data; name="%s"; filename="%s"`, field, filename))
	h.Set("Content-Type", ctype)
	part, _ := w.CreatePart(h)
	part.Write(content)
	w.Close()
	return w.FormDataContentType()
}
