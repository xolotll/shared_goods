# shared-goods-backend

Бэкенд мобильного приложения «Совместные списки товаров» на **Go**.
Один бинарник без внешних зависимостей (только стандартная библиотека),
хранение — JSON-файл на диске. Рассчитан на нагрузку уровня «группа
друзей/семья» — разворачивается копированием одного файла.

## Что умеет

* **Аутентификация**: регистрация/вход по email+паролю, Bearer-токены
  сессий, сброс пароля по коду, выход. Пароли — PBKDF2-HMAC-SHA256
  (600 000 итераций, рекомендация OWASP).
* **Синхронизация данных** (протокол приложения, offline-first):
  полный снимок данных пользователя + пакетное применение операций
  (LWW по `updatedAt`), серверная проверка **прав каждой операции**
  (только свои оценки/комментарии, только свои группы, владельческие
  операции — только владельцу).
* **Группы**: вход по коду приглашения (единственная RPC-операция),
  изоляция данных между группами, каскадное удаление группы.
* **Фото**: загрузка (только изображения, проверка по сигнатуре,
  лимит размера, случайные 128-бит имена) и выдача.
* **Безопасность**: rate limiting, защитные заголовки, тайм-ауты,
  атомарная запись состояния, graceful shutdown.

## API

| Метод | Путь | Описание |
|---|---|---|
| GET | `/v1/health` | Проверка живости |
| POST | `/v1/auth/register` | `{name, email, password}` → `{token, user}` |
| POST | `/v1/auth/login` | `{email, password}` → `{token, user}` |
| POST | `/v1/auth/reset-password` | `{email}` → всегда 202; код в логе сервера |
| POST | `/v1/auth/confirm-reset` | `{email, code, newPassword}` → 202 |
| GET | `/v1/auth/me` | Текущий профиль (Bearer) |
| POST | `/v1/auth/logout` | Отзыв сессии (Bearer) |
| POST | `/v1/groups/join` | `{code}` → `{group, alreadyMember}` (Bearer) |
| GET | `/v1/sync` | Полный снимок данных пользователя (Bearer) |
| POST | `/v1/sync/ops` | `{ops: [...]}` → `{results: [...]}` (Bearer) |
| POST | `/v1/files` | multipart, поле `file` → `{id, path}` (Bearer) |
| GET | `/v1/files/{name}` | Выдача фото |

Все ошибки — `{"error": {"code": "...", "message": "..."}}`.

## Сборка и запуск

Требуется Go 1.22+ (проверено на 1.27). Внешних зависимостей нет.

```
cd backend
go build -o shared-goods-backend ./cmd/server
./shared-goods-backend
```

Сервер слушает `:8080`, данные — в `./data` (создается автоматически).
Тесты: `go test ./...`.

Кросс-компиляция под Linux с Windows:

```
set GOOS=linux
set GOARCH=amd64
set CGO_ENABLED=0
go build -o shared-goods-backend-linux ./cmd/server
```

(в PowerShell: `$env:GOOS="linux"; $env:GOARCH="amd64"; $env:CGO_ENABLED="0"`)

## Конфигурация

Все настройки — переменные окружения (и два флага командной строки).
Значения по умолчанию безопасны.

| Переменная | По умолчанию | Описание |
|---|---|---|
| `SG_ADDR` | `:8080` | Адрес, который слушает сервер (флаг `-addr`) |
| `SG_DATA_DIR` | `./data` | Каталог данных: `state.json` + `files/` (флаг `-data-dir`) |
| `SG_SESSION_TTL` | `2160h` (90 дней) | Срок жизни сессии |
| `SG_PBKDF2_ITERATIONS` | `600000` | Итерации хеширования паролей (min 10000) |
| `SG_MAX_UPLOAD_MB` | `5` | Лимит размера фото |
| `SG_CORS_ORIGINS` | пусто (CORS выключен) | Origins для web-клиента, через запятую |
| `SG_TRUST_PROXY` | `0` | Доверять `X-Forwarded-For` (только за nginx!) |
| `SG_WEB_DIR` | пусто (выключено) | Каталог web-версии приложения (`flutter build web`): сервер раздает PWA с того же origin, что и API — без CORS и HTTPS. См. раздел «Web-версия (PWA) и iPhone» |

## Развёртывание

### Вариант 1: бинарник на VPS (проще всего)

1. Скросс-скомпилируйте под ОС сервера (см. выше) и скопируйте.
2. Создайте пользователя и каталог:

   ```
   sudo useradd -r -s /usr/sbin/nologin sharedgoods
   sudo mkdir -p /opt/shared-goods/data
   sudo chown -R sharedgoods:sharedgoods /opt/shared-goods
   ```

3. Положите `shared-goods-backend` в `/opt/shared-goods/` и сделайте
   исполняемым: `chmod 750 /opt/shared-goods/shared-goods-backend`.
4. Запустите через systemd — unit-файл в [deploy/shared-goods.service](deploy/shared-goods.service):

   ```
   sudo cp deploy/shared-goods.service /etc/systemd/system/
   sudo systemctl daemon-reload
   sudo systemctl enable --now shared-goods
   sudo journalctl -u shared-goods -f   # смотреть логи
   ```

### Вариант 2: Docker / docker-compose

```
cd backend
docker compose up -d --build
```

`docker-compose.yml` монтирует `./data` наружу — все данные переживают
пересоздание контейнера. Обновление: `docker compose up -d --build`.

### Вариант 3: любой хостинг контейнеров

Образ собирается из [Dockerfile](Dockerfile) (multi-stage, alpine,
непривилегированный пользователь). Переменные из таблицы выше передаются
как environment, каталог `/data` — том.

### HTTPS (обязательно для продакшена)

Приложение ходит по сети с токенами — ставьте бэкенд за nginx с TLS.
Минимальный конфиг (`SG_TRUST_PROXY=1`, чтобы rate limit считал
правильные IP):

```nginx
server {
    listen 443 ssl;
    server_name api.example.com;

    ssl_certificate     /etc/letsencrypt/live/api.example.com/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/api.example.com/privkey.pem;

    location / {
        proxy_pass http://127.0.0.1:8080;
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_read_timeout 120s;
        client_max_body_size 8m;
    }
}
```

Сертификат: `sudo certbot --nginx -d api.example.com`.
HTTP на 80-м порту перенаправляйте на HTTPS.

## Подключение мобильного приложения

Адрес бэкенда передается при сборке приложения (без изменения кода):

```
flutter build apk --release \
  --dart-define=API_BASE_URL=https://api.example.com
```

Для отладки на реальном устройстве в той же сети:

```
flutter run --dart-define=API_BASE_URL=http://192.168.1.10:8080
```

(Android-эмулятор видит хост-машину как `10.0.2.2`.)
Без `API_BASE_URL` приложение работает в прежнем локальном режиме.

## Web-версия (PWA) и iPhone

На iOS без Mac/Xcode приложение доступно только как PWA (web-версия).
Почему она «не шлет запросы к бэку» на iPhone, хотя Android-приложение
работает с тем же адресом:

1. **Mixed content.** Страница по HTTPS не может обращаться к
   `http://`-API: браузер молча блокирует запрос — он не отправляется
   вовсе (на iOS он даже не появляется в консоли). Нативное
   Android-приложение — не браузер, ограничения нет. Поэтому PWA с
   GitHub Pages (`https://…`) + домашний `http://192.168.x.x:8080` —
   никогда не заработает, какой бы адрес ни был вшит в сборку.
2. **CORS.** Если PWA открыта с origin, отличного от бэкенда (например,
   GitHub Pages), браузер шлет OPTIONS-preflight к каждому запросу с
   `Authorization`. Без `SG_CORS_ORIGINS` преflight не проходит.

Обе проблемы снимаются, когда web-версию раздает сам бэкенд.

### Вариант 1: раздача с бэкенда (домашняя сеть — без HTTPS и CORS)

Сборка для «того же origin» (`API_BASE_URL=self` — адрес API вычисляется
из адреса страницы, IP/порт бэкенда можно менять без пересборки):

```
flutter build web --release --dart-define=API_BASE_URL=self
```

CI уже собирает такой бандл: артефакт `pwa-selfhosted` каждого запуска
[deploy-web.yml](../.github/workflows/deploy-web.yml). Распакуйте его в
каталог рядом с бэкендом и укажите `SG_WEB_DIR`:

```
# PowerShell
$env:SG_WEB_DIR = "C:\shared-goods\web"
.\shared-goods-backend.exe
```

```
# Linux
SG_WEB_DIR=/opt/shared-goods/web ./shared-goods-backend
```

iPhone в той же Wi-Fi сети: Safari → `http://<ip-бэкенда>:8080` →
«Поделиться» → «На экран “Домой”». Приложение и API — один origin:
запросы работают, CORS не нужен, сервер в настройках профиля менять
не требуется.

Нюансы http-origin: service worker (офлайн-кэш Flutter) регистрируется
только на «безопасном» origin (HTTPS/localhost) — с `http://` его нет,
но на работу приложения это не влияет. Хранилище PWA на iOS живет
отдельно от Safari.

### Вариант 2: бэкенд за HTTPS (публичная установка)

Если PWA остается на GitHub Pages, бэкенд должен быть доступен по
HTTPS (домен + сертификат — раздел выше; или туннель):

```
cloudflared tunnel --url http://127.0.0.1:8080   # выдаст https://….trycloudflare.com
```

Затем: переменная репозитория `API_BASE_URL` = выданный https-адрес,
а бэкенду — origin PWA:

```
SG_CORS_ORIGINS=https://xolotll.github.io ./shared-goods-backend
```

(без завершающего слеша; для nginx-прокси — как обычно, `SG_TRUST_PROXY=1`).
Так https-страница ходит на https-API, преflight проходит — PWA работает
и на iPhone.

За HTTPS-прокси работает и вариант 1: домен бэкенда раздает и приложение
(`self`), и API — CORS по-прежнему не нужен.

## Операции

* **Логи**: systemd — `journalctl -u shared-goods`; Docker — `docker compose logs`.
* **Бэкап**: остановите сервер (или достаточно `cp` между запросами —
  запись атомарная) и сохраните каталог данных целиком:
  `tar czf backup-$(date +%F).tgz /opt/shared-goods/data`.
  Восстановление — распаковать и перезапустить.
* **Сброс пароля пользователя** (без SMTP): коды сброса печатаются
  в лог сервера (`journalctl -u shared-goods | grep "Код сброса"`)
  и передаются пользователю; либо администратор напрямую:

  ```
  ./shared-goods-backend -set-password user@example.com=новыйпароль
  ```

  (команда завершает все сессии пользователя).
* **Миграция на другой сервер**: скопируйте бинарник + каталог данных.

## Архитектура

```
cmd/server/          точка входа: конфиг, graceful shutdown, CLI
internal/config/     переменные окружения
internal/model/      разделяемые типы (User, Session, Entity...)
internal/store/      хранилище: PBKDF2, сессии, снимки, LWW + права (ops.go)
internal/httpapi/     HTTP: middleware (лимиты, лог, panic-recover),
                     auth, sync, groups, files
```

Состояние — один JSON-файл (`state.json`), каждая мутация пишется
атомарно (tmp + fsync + rename). Это осознанный выбор для модульного
сервера без внешней нагрузки: ноль зависимостей, простые бэкапы,
легкий откат. Если группа вырастет до сотен активных участников —
слой `store` изолирован и заменяется на БД без изменения HTTP-части.
