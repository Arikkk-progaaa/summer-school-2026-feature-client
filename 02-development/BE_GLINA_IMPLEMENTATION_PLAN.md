# План реализации Backend API · «Глина»

> Итеративный чек-лист реализации Go REST API клиентского приложения гончарной мастерской.
> Один пункт = одна итерация: минимальный вертикальный срез + тесты + проверка.

**Источники:** [`01-analysis/4-design/data-model.md`](../01-analysis/4-design/data-model.md) ·
[`01-analysis/api/`](../01-analysis/api/) ·
[`01-analysis/5-mobile-app-spec/`](../01-analysis/5-mobile-app-spec/) ·
[`DB_MIGRATION_ALIGNMENT_PLAN.md`](DB_MIGRATION_ALIGNMENT_PLAN.md)

**Скоуп:** только роль «Клиент» и client-facing API. Без CRUD расписания, admin/master UI, оплаты, рейтингов, loyalty, no-show.

---

## TOC / Чек-лист

### Фаза 0 · Каркас и контракт

- [x] [BE-00. Каркас приложения](#be-00-каркас-приложения)
- [x] [BE-01. OpenAPI-first codegen](#be-01-openapi-first-codegen)
- [x] [BE-02. HTTP-инфраструктура](#be-02-http-инфраструктура)
- [ ] [BE-03. Синхронизация generated code с OpenAPI «Глина»](#be-03-синхронизация-generated-code-с-openapi-глина)

### Фаза 1 · Данные

- [x] [BE-04. Схема PostgreSQL (greenfield)](#be-04-схема-postgresql-greenfield)
- [x] [BE-05. Миграция brownfield + dev-seed «Глина»](#be-05-миграция-brownfield--dev-seed-глина)
- [ ] [BE-06. Seed/fixtures для интеграционных и k6-тестов](#be-06-seedfixtures-для-интеграционных-и-k6-тестов)

### Фаза 2 · Domain layer

- [ ] [BE-07. Пакет internal/domain](#be-07-пакет-internaldomain)
- [ ] [BE-08. Injectable clock и конфиг политик](#be-08-injectable-clock-и-конфиг-политик)

### Фаза 3 · Вертикальные срезы API

- [x] [BE-09. Auth: OTP, сессия, logout](#be-09-auth-otp-сессия-logout)
- [ ] [BE-10. Auth: refreshToken, push-токены](#be-10-auth-refreshtoken-push-токены)
- [x] [BE-11. Profile (минимум для SCR-001)](#be-11-profile-минимум-для-scr-001)
- [x] [BE-12. Каталог: slots + instructors (read-only)](#be-12-каталог-slots--instructors-read-only)
- [ ] [BE-13. Slots: max_seats_per_booking и поля OpenAPI](#be-13-slots-max_seats_per_booking-и-поля-openapi)
- [x] [BE-14. Bookings: createBooking + idempotency](#be-14-bookings-createbooking--idempotency)
- [x] [BE-15. Bookings: list + get](#be-15-bookings-list--get)
- [x] [BE-16. Bookings: cancel (12 ч)](#be-16-bookings-cancel-12-ч)
- [ ] [BE-17. Bookings: club_cancelled + cancel_preview](#be-17-bookings-club_cancelled--cancel_preview)
- [ ] [BE-18. createBooking: is_first_booking](#be-18-createbooking-is_first_booking)

### Фаза 4 · Качество и эксплуатация

- [x] [BE-19. Контрактные ошибки и валидация](#be-19-контрактные-ошибки-и-валидация)
- [x] [BE-20. Go unit/integration/concurrency tests](#be-20-go-unitintegrationconcurrency-tests)
- [ ] [BE-21. Тест неизменности price_total](#be-21-тест-неизменности-price_total)
- [x] [BE-22. k6 smoke + 300 VU](#be-22-k6-smoke--300-vu)
- [ ] [BE-23. k6/seed под домен «Глина»](#be-23-k6seed-под-домен-глина)
- [x] [BE-24. README, Compose, .env.example](#be-24-readme-compose-envexample)
- [ ] [BE-25. Финальная сверка с ТЗ и OpenAPI](#be-25-финальная-сверка-с-тз-и-openapi)

---

## Стек и архитектура

| Слой | Технология |
|------|------------|
| HTTP | `net/http` + chi, middleware |
| Контракт | OpenAPI → oapi-codegen |
| Use cases | `internal/service/*` |
| Domain | `internal/domain` (pure rules) |
| Persistence | PostgreSQL 16, pgx, goose |
| Auth | OTP + JWT Bearer |
| Logs | slog (JSON) |
| Tests | Go test + testcontainers/PG, k6 |

```text
cmd/api/main.go
  → internal/http/handlers     (transport, thin)
  → internal/service           (use cases, transactions orchestration)
  → internal/domain            (entities, policies — без SQL/HTTP)
  → internal/storage/postgres  (repositories)
```

**Правила итерации:**

1. Публичное изменение API → сначала `01-analysis/api/*` → `npm --prefix 01-analysis/api run lint`.
2. Бизнес-инварианты — в domain/service, не только в handlers/SQL.
3. Booking/cancel — только внутри транзакции с `FOR UPDATE`.
4. Не расширять MVP без явного изменения требований.

---

## Endpoints MVP

| Домен | operationId | Метод | FR / SCR |
|-------|-------------|-------|----------|
| Auth | `requestAuthCode` | POST /auth/request-code | FR-1, SCR-001 |
| Auth | `verifyAuthCode` | POST /auth/verify-code | FR-1 |
| Auth | `refreshToken` | POST /auth/refresh | LOGIC-001 |
| Auth | `logout` | POST /auth/logout | LOGIC-001 |
| Auth | `registerPushToken` | POST /auth/push-token | FR-19, LOGIC-007 |
| Auth | `deletePushToken` | DELETE /auth/push-token | FR-19 |
| Profile | `getProfile` | GET /profile | опционально |
| Profile | `updateProfile` | PATCH /profile | SCR-001 (`is_new`) |
| Profile | `deleteAccount` | DELETE /profile | вне MVP UI, в API есть |
| Profile | `requestPhoneChangeCode` | POST /profile/phone/request-code | вне MVP UI |
| Profile | `confirmPhoneChange` | POST /profile/phone/confirm | вне MVP UI |
| Slots | `listSlots` | GET /slots | FR-2…FR-4, SCR-002 |
| Slots | `getSlot` | GET /slots/{slotId} | FR-5, SCR-003 |
| Instructors | `listInstructors` | GET /instructors | BS-001 |
| Bookings | `createBooking` | POST /bookings | FR-6…FR-11, SCR-004 |
| Bookings | `listBookings` | GET /bookings | FR-12, SCR-005 |
| Bookings | `getBooking` | GET /bookings/{bookingId} | SCR-006 |
| Bookings | `cancelBooking` | POST /bookings/{bookingId}/cancel | FR-13…FR-15, BS-003 |

Служебные (вне OpenAPI): `GET /healthz`, `GET /readyz`.

---

## Фаза 0 · Каркас и контракт

### BE-00. Каркас приложения

**Сделать:**

- [x] `backend/`: Go module, `cmd/api/main.go`, `internal/config`, `internal/http`, `internal/service`, `internal/storage/postgres`
- [x] Makefile: `fmt`, `lint`, `test`, `run`, `migrate`, `generate`, `k6-smoke`
- [x] Docker Compose: PostgreSQL, API, migrations, k6 profile

**Готово, когда:**

- [x] `go test ./...` проходит (unit без PG)
- [x] API стартует, `/healthz` отвечает 200

**Трассировка:** baseline architecture (`AGENTS.md`).

---

### BE-01. OpenAPI-first codegen

**Сделать:**

- [x] oapi-codegen для доменов `auth`, `profile`, `slots`, `bookings`, `instructors`
- [x] `operationId` сохранены в handler-методах
- [x] Generated files не редактируются вручную

**Готово, когда:**

- [x] `make generate` воспроизводит код
- [x] `make lint-api` проходит

---

### BE-02. HTTP-инфраструктура

**Сделать:**

- [x] Middleware: request-id, access log, recovery, JSON content-type
- [x] Bearer auth extractor
- [x] Error mapper: `{ code, message, details? }` по `common/models.yaml`

**Готово, когда:**

- [x] 401/404/400 возвращают контрактный JSON
- [x] `router_contract_test.go` зелёный

**Трассировка:** NFR-5, LOGIC-001 (401).

---

### BE-03. Синхронизация generated code с OpenAPI «Глина»

**Сделать:**

- [ ] `npm --prefix 01-analysis/api run lint`
- [ ] `make generate` — подтянуть из актуального OpenAPI:
  - `BookingStatus.club_cancelled`
  - `Booking.cancellation_reason`, `cancel_preview`
  - `Route.description`, `Instructor.photo_url`
  - `Slot.max_seats_per_booking`
  - `CreateBookingResponse.is_first_booking`, `reminder_hours`
- [ ] Исправить compile errors в handlers после регенерации

**Готово, когда:**

- [ ] Generated structs совпадают с `01-analysis/api/*/models.yaml`
- [ ] `go build ./...` проходит

**Трассировка:** DB-06, FR-16, LOGIC-002, LOGIC-004.

---

## Фаза 1 · Данные

### BE-04. Схема PostgreSQL (greenfield)

**Сделать:**

- [x] Таблицы: `clients`, `auth_sessions`, `otp_codes`, `routes`, `instructors`, `slots`, `bookings`, `idempotency_keys`
- [x] CHECK: phone E.164, `seats_count` 1..3, `rental_count` 0..`seats_count`
- [x] CHECK: capacity novice ≤ **6**, experienced ≤ **10**
- [x] CHECK: booking status incl. **`club_cancelled`**, `price_total >= 0`
- [x] Partial unique: одна **active** бронь на `(client_id, slot_id)`
- [x] Индексы: phone, slot_id, client_id, start_at, status

**Готово, когда:**

- [x] `00001_init.sql` применяется на пустую БД
- [x] `TestBookingConstraintsRejectInvalidCounts` проходит

**Трассировка:** data-model, FR-9, FR-10, FR-16, FR-18, NFR-3.

---

### BE-05. Миграция brownfield + dev-seed «Глина»

**Сделать:**

- [x] `00003_align_glina.sql` для уже развёрнутых БД
- [x] `00002_seed_dev.sql`: «Лепка для новичков» / «Работа на круге», адрес мастерской
- [x] Persist `price_total` при INSERT брони
- [x] Conditional UPDATE `free_seats` / `free_rental_boards`
- [x] Порог отмены **12 часов** в service

**Готово, когда:**

- [x] `make migrate` на greenfield и brownfield
- [ ] `go test ./...` с `TEST_DATABASE_URL` — зелёный

**Детали:** [`DB_MIGRATION_ALIGNMENT_PLAN.md`](DB_MIGRATION_ALIGNMENT_PLAN.md).

---

### BE-06. Seed/fixtures для интеграционных и k6-тестов

**Сделать:**

- [ ] Обновить `seed/mock_client_app_states.sql` под capacity 6/10 и домен «Глина»
- [ ] Проверить `cmd/k6seed/main.go` — slot capacities согласованы с миграциями
- [ ] Добавить fixture-слот для сценария `club_cancelled` (inactive booking, slot cancelled)

**Готово, когда:**

- [ ] Mock seed применяется без нарушения CHECK
- [ ] k6 smoke проходит на обновлённых данных

**Трассировка:** DB-08, FR-16.

---

## Фаза 2 · Domain layer

### BE-07. Пакет internal/domain

**Сделать:**

- [ ] Вынести pure-функции из service:
  - `AvailabilityPolicy`: `maxSeatsPerBooking(slot) = min(free_seats, capacity_cap, 3)`
  - `BookingPriceCalculator`: `price*seats + rental_price*rental`
  - `CancellationPolicy`: early/late/unavailable (12 ч)
- [ ] Domain errors, mappable один раз в HTTP
- [ ] Unit tests без PostgreSQL

**Готово, когда:**

- [ ] `internal/domain/*_test.go` покрывают границы 12h, rental ≤ seats, max seats
- [ ] Service использует domain, не дублирует формулы

**Трассировка:** LOGIC-002, LOGIC-003, LOGIC-004, FR-9…FR-15.

---

### BE-08. Injectable clock и конфиг политик

**Сделать:**

- [ ] `internal/clock` — `Now() time.Time` через DI
- [ ] `earlyCancellationWindow` из env/config (default 12h) для тестируемости
- [ ] Подключить clock в booking service и cancel tests

**Готово, когда:**

- [ ] Cancel boundary tests не зависят от `time.Now()` напрямую
- [ ] Integration tests могут фиксировать «сейчас»

---

## Фаза 3 · Вертикальные срезы API

### BE-09. Auth: OTP, сессия, logout

**Сделать:**

- [x] `requestAuthCode`: E.164, rate limit, OTP hash, TTL, dev log code
- [x] `verifyAuthCode`: token + `client` + `is_new`
- [x] `logout`: revoke session

**Готово, когда:**

- [x] Integration test: request → verify → authorized call → logout → 401
- [x] Unit tests: expired/consumed/wrong OTP

**Трассировка:** FR-1, LOGIC-001, SCR-001.

---

### BE-10. Auth: refreshToken, push-токены

**Сделать:**

- [ ] Таблица `push_tokens` (client_id, token, platform, created_at) — если нет в схеме
- [ ] `refreshToken`: rotate access token по refresh JWT
- [ ] `registerPushToken` / `deletePushToken`

**Готово, когда:**

- [ ] Integration tests для refresh и push register/delete
- [ ] Handlers зарегистрированы в router

**Трассировка:** FR-19, FR-20, LOGIC-001, LOGIC-007.

---

### BE-11. Profile (минимум для SCR-001)

**Сделать:**

- [x] `GET /profile`, `PATCH /profile` (имя)
- [x] `DELETE /profile`, phone change flow (в API, UI вне MVP)
- [x] Доступ только к своему профилю

**Готово, когда:**

- [x] `updateProfile` после `verifyAuthCode` с `is_new=true`
- [x] 403 для чужих ресурсов

**Трассировка:** FR-1, SCR-001.

---

### BE-12. Каталог: slots + instructors (read-only)

**Сделать:**

- [x] `GET /slots`: фильтры date, route_type, instructor_id, only_available, pagination
- [x] `GET /slots/{slotId}`: полная карточка
- [x] `GET /instructors`: справочник с pagination
- [x] Сортировка `start_at ASC`; default window 7 дней — на клиенте, сервер отдаёт по фильтру

**Готово, когда:**

- [x] Integration tests: фильтры, empty, 404
- [x] Клиент **не** может POST/PATCH/DELETE slots

**Трассировка:** FR-2…FR-5, NFR-2.

---

### BE-13. Slots: max_seats_per_booking и поля OpenAPI

**Сделать:**

- [ ] В handler/service вычислять и отдавать `max_seats_per_booking`
- [ ] Маппинг `Route.description`, `Instructor.photo_url` из БД
- [ ] `meeting_point_lat/lng` nullable в ответе (карта вне MVP)

**Готово, когда:**

- [ ] `GET /slots` и `GET /slots/{id}` содержат все required поля OpenAPI
- [ ] Contract test сверяет `max_seats_per_booking` с формулой LOGIC-002

**Трассировка:** LOGIC-002, SCR-004, FR-9.

---

### BE-14. Bookings: createBooking + idempotency

**Сделать:**

- [x] `Idempotency-Key` + persisted key per client
- [x] Transaction: lock slot → validate → decrement availability → insert booking
- [x] Валидация `seats_count` 1..3, `rental_count` 0..`seats_count`
- [x] Errors: `slot_full` (+ details), `double_booking`, `slot_cancelled` (410), `slot_started` (422)
- [x] Persist **`price_total`** at create

**Готово, когда:**

- [x] Concurrency test: no overbooking
- [x] Idempotent retry returns same booking id
- [ ] Price immutable after slot price change (см. BE-21)

**Трассировка:** FR-6…FR-11, FR-18, NFR-3, UC-1.

---

### BE-15. Bookings: list + get

**Сделать:**

- [x] `GET /bookings`: только свои, filter by status, pagination
- [x] `GET /bookings/{id}`: slot embedded для SCR-006
- [x] 403 чужая бронь, 404 unknown
- [x] Нет статуса `past` — только derived from `slot.start_at`

**Готово, когда:**

- [x] Integration tests: list, get, forbidden, filter

**Трассировка:** FR-12, SCR-005, SCR-006, NFR-5.

---

### BE-16. Bookings: cancel (12 ч)

**Сделать:**

- [x] Transaction: lock booking + slot
- [x] Доступно только до `slot.start_at`
- [x] **≥ 12 h** → `cancelled`, seats/rental возвращаются
- [x] **< 12 h** → `late_cancel`, seats/rental **не** возвращаются
- [x] Ровно 12 h = early
- [x] Повторная отмена → `409 already_cancelled`

**Готово, когда:**

- [x] Unit tests: 12h±1s boundaries
- [x] Concurrency cancel: availability restored once

**Трассировка:** FR-13…FR-15, LOGIC-004, BS-003.

---

### BE-17. Bookings: club_cancelled + cancel_preview

**Сделать:**

- [ ] Read-path: при `getBooking` для `active` вычислять `cancel_preview` (`early`/`late`)
- [ ] Поддержка статуса `club_cancelled` + `cancellation_reason` в list/get
- [ ] `ListBookings` filter по `club_cancelled`
- [ ] `createBooking` на cancelled slot → **410** (FR-17)
- [ ] (Опционально) internal/admin hook или seed job для перевода active → `club_cancelled` при slot.status=cancelled

**Готово, когда:**

- [ ] Integration test: booking со status `club_cancelled` и reason
- [ ] `getBooking` возвращает `cancel_preview` для active брони
- [ ] Повторная запись на club-cancelled slot → 410

**Трассировка:** FR-16, FR-17, FR-19, LOGIC-004, BS-003.

---

### BE-18. createBooking: is_first_booking

**Сделать:**

- [ ] После успешного create проверить count prior active/cancelled bookings клиента
- [ ] Вернуть `is_first_booking: true` для BS-002 / LOGIC-007
- [ ] `reminder_hours: [24, 2]` per OpenAPI (FR-20 Should)

**Готово, когда:**

- [ ] Integration test: first booking → `is_first_booking=true`; second → false

**Трассировка:** FR-20, BS-002, LOGIC-007.

---

## Фаза 4 · Качество и эксплуатация

### BE-19. Контрактные ошибки и валидация

**Сделать:**

- [x] Machine codes: `slot_full`, `double_booking`, `idempotency_conflict`, …
- [x] JSON errors на всех endpoints
- [x] Validation query/path/body

**Готово, когда:**

- [x] `router_contract_test.go` + handler error tests

---

### BE-20. Go unit/integration/concurrency tests

**Сделать:**

- [x] Unit: auth OTP, cancel policy
- [x] Integration: all MVP endpoints vs PostgreSQL
- [x] Concurrency: create + cancel

**Готово, когда:**

- [ ] `go test ./...` и `go test -race ./...` стабильно с `TEST_DATABASE_URL`

---

### BE-21. Тест неизменности price_total

**Сделать:**

- [ ] Integration test:
  1. createBooking → capture `price_total`
  2. UPDATE `slots.price`
  3. getBooking → `price_total` **не изменился**

**Готово, когда:**

- [ ] Test green; подтверждает FR-18 invariant

---

### BE-22. k6 smoke + 300 VU

**Сделать:**

- [x] `k6/smoke.js`
- [x] `k6/booking_300_vu.js`, `k6/cancel_300_vu.js`
- [x] `make k6-seed`, Compose profile

**Готово, когда:**

- [x] Smoke одной командой; 300 VU без overbooking

**Трассировка:** NFR-3, BE plan load target.

---

### BE-23. k6/seed под домен «Глина»

**Сделать:**

- [ ] Обновить k6 scenarios под slot ids/capacities из нового seed
- [ ] Thresholds latency/error rate задокументировать

**Готово, когда:**

- [ ] 300 VU на seed «Глина» без ложных conflict из-за устаревших лимитов

---

### BE-24. README, Compose, .env.example

**Сделать:**

- [x] `backend/README.md`
- [x] `.env.example`, Compose profiles
- [ ] Обновить README: домен «Глина», порог 12 ч, не «Volna»

**Готово, когда:**

- [ ] Новый разработчик поднимает API по README за один проход

---

### BE-25. Финальная сверка с ТЗ и OpenAPI

**Сделать:**

- [ ] `npm --prefix 01-analysis/api run lint && run bundle`
- [ ] `make test`, k6 smoke
- [ ] Матрица operationId ↔ handler ↔ FR/SCR
- [ ] Checklist out-of-scope: нет schedule CRUD, payment, ratings

**Готово, когда:**

- [ ] Все Must FR/NFR для backend закрыты
- [ ] Нет расхождений OpenAPI ↔ runtime responses на MVP paths

---

## Сводка прогресса

| Фаза | Выполнено | Всего |
|------|-----------|-------|
| 0 · Каркас | 3 | 4 |
| 1 · Данные | 2 | 3 |
| 2 · Domain | 0 | 2 |
| 3 · API | 6 | 10 |
| 4 · Качество | 4 | 7 |
| **Итого** | **15** | **26** |

**Следующие итерации (рекомендуемый порядок):** BE-03 → BE-13 → BE-17 → BE-10 → BE-18 → BE-06 → BE-21 → BE-25.

---

## Связанные документы

| Документ | Назначение |
|----------|------------|
| [`BE_IMPLEMENTATION_PLAN.md`](BE_IMPLEMENTATION_PLAN.md) | Исторический план «Волна» (baseline, выполнен) |
| [`DB_MIGRATION_ALIGNMENT_PLAN.md`](DB_MIGRATION_ALIGNMENT_PLAN.md) | Детали миграций и DB-инвариантов |
| [`CMP_CLIENT_IMPLEMENTATION_PLAN.md`](CMP_CLIENT_IMPLEMENTATION_PLAN.md) | Клиент CMP — зависимости от BE |

---

## История

| Дата | Версия | Описание |
|------|--------|----------|
| 2026-07-04 | 1.0.0 | План на основе ТЗ «Глина» и аудита текущего backend |
