-- +goose Up
-- Align schema with «Глина» domain (data-model.md, FR-14..FR-18).

ALTER TABLE routes ADD COLUMN IF NOT EXISTS description text;

ALTER TABLE instructors ADD COLUMN IF NOT EXISTS photo_url text;

-- Normalize legacy SUP capacity caps before tightening CHECK.
UPDATE routes SET capacity_cap = 6 WHERE type = 'novice' AND capacity_cap > 6;
UPDATE routes SET capacity_cap = 10 WHERE type = 'experienced' AND capacity_cap > 10;

ALTER TABLE routes DROP CONSTRAINT routes_capacity_chk;
ALTER TABLE routes ADD CONSTRAINT routes_capacity_chk CHECK (
    capacity_cap > 0
    AND ((type = 'novice' AND capacity_cap <= 6) OR (type = 'experienced' AND capacity_cap <= 10))
);

UPDATE slots s
SET
    total_seats = LEAST(s.total_seats, r.capacity_cap),
    free_seats = LEAST(s.free_seats, r.capacity_cap)
FROM routes r
WHERE r.id = s.route_id
  AND s.total_seats > r.capacity_cap;

ALTER TABLE slots ALTER COLUMN rental_boards_total DROP DEFAULT;

ALTER TABLE bookings ADD COLUMN IF NOT EXISTS price_total integer;
ALTER TABLE bookings ADD COLUMN IF NOT EXISTS cancellation_reason text;

UPDATE bookings b
SET price_total = s.price * b.seats_count + s.rental_price * b.rental_count
FROM slots s
WHERE s.id = b.slot_id
  AND b.price_total IS NULL;

ALTER TABLE bookings ALTER COLUMN price_total SET NOT NULL;
ALTER TABLE bookings ADD CONSTRAINT bookings_price_total_chk CHECK (price_total >= 0);

ALTER TABLE bookings DROP CONSTRAINT bookings_status_chk;
ALTER TABLE bookings ADD CONSTRAINT bookings_status_chk
    CHECK (status IN ('active', 'cancelled', 'late_cancel', 'club_cancelled'));

ALTER TABLE bookings ADD CONSTRAINT bookings_cancellation_reason_chk CHECK (
    (status = 'club_cancelled' AND cancellation_reason IS NOT NULL)
    OR (status <> 'club_cancelled')
);

-- +goose Down
ALTER TABLE bookings DROP CONSTRAINT IF EXISTS bookings_cancellation_reason_chk;
ALTER TABLE bookings DROP CONSTRAINT IF EXISTS bookings_status_chk;
ALTER TABLE bookings ADD CONSTRAINT bookings_status_chk
    CHECK (status IN ('active', 'cancelled', 'late_cancel'));
ALTER TABLE bookings DROP CONSTRAINT IF EXISTS bookings_price_total_chk;
ALTER TABLE bookings DROP COLUMN IF EXISTS cancellation_reason;
ALTER TABLE bookings DROP COLUMN IF EXISTS price_total;

ALTER TABLE slots ALTER COLUMN rental_boards_total SET DEFAULT 12;

ALTER TABLE routes DROP CONSTRAINT routes_capacity_chk;
ALTER TABLE routes ADD CONSTRAINT routes_capacity_chk CHECK (
    capacity_cap > 0
    AND ((type = 'novice' AND capacity_cap <= 8) OR (type = 'experienced' AND capacity_cap <= 12))
);

ALTER TABLE instructors DROP COLUMN IF EXISTS photo_url;
ALTER TABLE routes DROP COLUMN IF EXISTS description;
