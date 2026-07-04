# План выравнивания PostgreSQL с ТЗ «Глина»

## TOC / Todo реализации

- [x] [DB-00. Зафиксировать аудит расхождений](#db-00-зафиксировать-аудит-расхождений)
- [x] [DB-01. Миграция 00003_align_glina.sql](#db-01-миграция-00003_align_glinasql)
- [x] [DB-02. Обновить dev-seed под «Глину»](#db-02-обновить-dev-seed-под-глину)
- [x] [DB-03. Persist price_total при createBooking](#db-03-persist-price_total-при-createbooking)
- [x] [DB-04. Порог отмены 12 часов](#db-04-порог-отмены-12-часов)
- [x] [DB-05. Условный UPDATE availability](#db-05-условный-update-availability)
- [ ] [DB-06. Регенерация OpenAPI / oapi-codegen](#db-06-регенерация-openapi--oapi-codegen)
- [ ] [DB-07. max_seats_per_booking в ответах slots API](#db-07-max_seats_per_booking-в-ответах-slots-api)
- [ ] [DB-08. Обновить mock_client_app_states.sql и k6 seed](#db-08-обновить-mock_client_app_statessql-и-k6-seed)

## Контекст

Источники истины:

- [`01-analysis/4-design/data-model.md`](../01-analysis/4-design/data-model.md)
- [`01-analysis/api/`](../01-analysis/api/) — OpenAPI домены
- [`01-analysis/5-mobile-app-spec/09_Логики/LOGIC-004_Отмена-ранняя-поздняя.md`](../01-analysis/5-mobile-app-spec/09_Логики/LOGIC-004_Отмена-ранняя-поздняя.md)
- Текущая схема: [`backend/migrations/00001_init.sql`](../backend/migrations/00001_init.sql)

Миграция `00001_init.sql` создана под домен SUP «Волна» (capacity 8/12, статусы без `club_cancelled`, `price_total` не хранится). Этот план выравнивает схему и связанный код под «Глину».

**Greenfield:** `00001_init.sql` обновлён сразу под «Глину» (capacity 6/10, `price_total`, `club_cancelled`).  
**Brownfield:** уже развёрнутым БД нужна только `00003_align_glina.sql`.

---

## DB-00. Зафиксировать аудит расхождений

| # | Инвариант ТЗ | Было в 00001 | Действие |
|---|--------------|--------------|----------|
| 1 | `routes.capacity_cap`: novice ≤ 6, experienced ≤ 10 | 8 / 12 | **00003** |
| 2 | `bookings.status` incl. `club_cancelled` (FR-16) | 3 статуса | **00003** |
| 3 | `bookings.cancellation_reason` при `club_cancelled` | нет колонки | **00003** |
| 4 | `bookings.price_total` фиксируется при создании (FR-18) | пересчёт при чтении | **00003 + bookings.go** |
| 5 | `routes.description`, `instructors.photo_url` | нет | **00003** |
| 6 | `rental_boards_total DEFAULT 12` | hardcoded | **00003** DROP DEFAULT |
| 7 | Порог отмены **12 ч** (FR-14, LOGIC-004) | service: 2 ч | **service.go** |
| 8 | Овербукинг: UPDATE с проверкой availability | UPDATE без WHERE | **bookings.go** |
| 9 | `max_seats_per_booking` в Slot API | не отдаётся | **DB-07** (app layer) |
| 10 | OpenAPI `club_cancelled`, `cancel_preview` | generated code stale | **DB-06** |

---

## DB-01. Миграция 00003_align_glina.sql

Файл: [`backend/migrations/00003_align_glina.sql`](../backend/migrations/00003_align_glina.sql)

Содержит:

1. `routes.description`, `instructors.photo_url`
2. Backfill `capacity_cap` 8→6, 12→10 перед ужесточением CHECK
3. `bookings.price_total` + backfill из текущих цен слота
4. `bookings.cancellation_reason` + расширение CHECK статусов
5. `DROP DEFAULT` на `slots.rental_boards_total`
6. Коррекция `slots.total_seats` / `free_seats` под новые потолки программ

Применение:

```bash
cd backend
make migrate
```

Проверка:

```bash
TEST_DATABASE_URL=postgres://volna:volna@localhost:5432/volna?sslmode=disable go test ./internal/storage/postgres -run TestBookingConstraints -count=1
```

---

## DB-02. Обновить dev-seed под «Глину»

Файл: [`backend/migrations/00002_seed_dev.sql`](../backend/migrations/00002_seed_dev.sql)

| Было (SUP) | Стало («Глина») |
|------------|-----------------|
| «Острова и каналы», capacity 8 | «Лепка для новичков», capacity **6** |
| «Большая вода», capacity 12 | «Работа на круге», capacity **10** |
| Лодочная станция | ул. Гончарная, 12, мастерская «Глина» |
| duration 90/120 | 120/150 мин |
| slot total_seats 8/12 | **6/10** |

---

## DB-03. Persist price_total при createBooking

Изменения в [`backend/internal/storage/postgres/bookings.go`](../backend/internal/storage/postgres/bookings.go):

- `INSERT` пишет `price_total = slot.price * seats_count + slot.rental_price * rental_count`
- `SELECT` читает `b.price_total`, не пересчитывает из актуальных цен слота
- Fallback-пересчёт только если `price_total = 0` (legacy rows до backfill)

Трассировка: FR-18, data-model §«price_total фиксируется при создании».

---

## DB-04. Порог отмены 12 часов

Изменения в [`backend/internal/service/booking/service.go`](../backend/internal/service/booking/service.go):

```go
const earlyCancellationWindow = 12 * time.Hour

func CancellationStatus(now, startAt time.Time) (string, bool) {
    if !now.Before(startAt) {
        return "", false
    }
    if startAt.Sub(now) >= earlyCancellationWindow {
        return "cancelled", true
    }
    return "late_cancel", true
}
```

Тесты: [`cancel_test.go`](../backend/internal/service/booking/cancel_test.go) — границы 12h ± 1s.

Интеграционный тест поздней отмены: слот `start_at = now() + 1h` остаётся `late_cancel` при пороге 12h.

---

## DB-05. Условный UPDATE availability

```sql
UPDATE slots
SET free_seats = free_seats - $2,
    free_rental_boards = free_rental_boards - $3
WHERE id = $1
  AND free_seats >= $2
  AND free_rental_boards >= $3
```

При `RowsAffected() == 0` → `ErrSlotFull` с актуальной availability.

---

## DB-06. Регенерация OpenAPI / oapi-codegen

Generated code в `backend/internal/http/openapi/` отстаёт от `01-analysis/api/`:

- `BookingStatus.club_cancelled`
- `Booking.cancellation_reason`, `cancel_preview`
- `Route.description`, `Instructor.photo_url`
- `Slot.max_seats_per_booking`
- capacity_cap описания 6/10

Команды:

```bash
npm --prefix 01-analysis/api install
npm --prefix 01-analysis/api run lint
cd backend && make generate
```

После регенерации:

- handlers: маппинг новых полей
- `ListBookings`: фильтр по `club_cancelled`
- `GetBooking`: вычисление `cancel_preview` через `CancellationStatus`

---

## DB-07. max_seats_per_booking в ответах slots API

Формула (LOGIC-002, SCR-004):

```text
max_seats_per_booking = min(free_seats, route.capacity_cap, 3)
```

Реализовать в handler/service при маппинге `Slot` / `SlotSummary` после DB-06.

DB CHECK `seats_count BETWEEN 1 AND 3` остаётся согласованным с MVP.

---

## DB-08. Обновить mock_client_app_states.sql и k6 seed

Файлы с legacy SUP-данными (capacity 8/12):

- [`backend/seed/mock_client_app_states.sql`](../backend/seed/mock_client_app_states.sql)
- [`backend/cmd/k6seed/main.go`](../backend/cmd/k6seed/main.go) — проверить slot capacities

Обновить после стабилизации 00003 на dev/staging.

---

## Матрица трассировки

| Изменение | FR / LOGIC | Файлы |
|-----------|------------|-------|
| capacity 6/10 | FR-9, data-model §Program | 00003, 00002 |
| club_cancelled | FR-16, FR-19 | 00003 |
| price_total persist | FR-18 | 00003, bookings.go |
| rental 0..seats_count | FR-10 | 00001 ✓ |
| active unique (client, slot) | NFR-3 | 00001 ✓ |
| idempotency | createBooking | 00001 ✓ |
| cancel 12h | FR-14, FR-15, LOGIC-004 | service.go |
| conditional UPDATE | FR-11, NFR-3 | bookings.go |

---

## Критерии готовности

- [ ] `make migrate` на пустой PostgreSQL проходит 00001 → 00003
- [ ] `go test ./...` зелёный с `TEST_DATABASE_URL`
- [ ] `TestBookingConstraintsRejectInvalidCounts` проходит
- [ ] `TestCreateBookingFlowAndIdempotency` — `price_total` совпадает с формулой и не меняется при UPDATE `slots.price`
- [ ] `TestCancelBookingEarlyLateAndAfterStart` — early/late по 12h
- [ ] `TestCreateBookingConcurrencyDoesNotOverbook` — successes = min(free_seats, rental_boards) при seats=1, rental=1
- [ ] Seed отражает домен «Глина», не SUP

---

## История

| Дата | Версия | Описание |
|------|--------|----------|
| 2026-07-04 | 1.0.0 | Первоначальный план по аудиту 00001 vs ТЗ «Глина» |
