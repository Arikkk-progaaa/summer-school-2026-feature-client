-- +goose Up
INSERT INTO routes (id, name, type, capacity_cap, duration_min, description, geometry)
VALUES
    (
        '11111111-1111-1111-1111-111111111111',
        'Лепка для новичков',
        'novice',
        6,
        120,
        'Базовые техники лепки из глины — подходит тем, кто никогда не пробовал.',
        NULL
    ),
    (
        '22222222-2222-2222-2222-222222222222',
        'Работа на круге',
        'experienced',
        10,
        150,
        'Работа на гончарном круге для тех, кто уже пробовал лепить.',
        NULL
    )
ON CONFLICT (id) DO NOTHING;

INSERT INTO instructors (id, name, photo_url)
VALUES
    ('33333333-3333-3333-3333-333333333333', 'Марина', NULL),
    ('44444444-4444-4444-4444-444444444444', 'Алексей', NULL)
ON CONFLICT (id) DO NOTHING;

INSERT INTO slots (
    id,
    route_id,
    instructor_id,
    start_at,
    total_seats,
    free_seats,
    rental_boards_total,
    free_rental_boards,
    price,
    rental_price,
    meeting_point,
    meeting_point_lat,
    meeting_point_lng,
    status
)
VALUES
    (
        '55555555-5555-5555-5555-555555555555',
        '11111111-1111-1111-1111-111111111111',
        '33333333-3333-3333-3333-333333333333',
        '2030-06-01 10:00:00+03',
        6,
        6,
        10,
        10,
        2500,
        500,
        'ул. Гончарная, 12, мастерская «Глина»',
        59.934,
        30.335,
        'scheduled'
    ),
    (
        '66666666-6666-6666-6666-666666666666',
        '22222222-2222-2222-2222-222222222222',
        '44444444-4444-4444-4444-444444444444',
        '2030-06-02 12:00:00+03',
        10,
        10,
        10,
        8,
        3200,
        500,
        'ул. Гончарная, 12, мастерская «Глина»',
        59.934,
        30.335,
        'scheduled'
    )
ON CONFLICT (id) DO NOTHING;

-- +goose Down
DELETE FROM slots WHERE id IN ('55555555-5555-5555-5555-555555555555', '66666666-6666-6666-6666-666666666666');
DELETE FROM instructors WHERE id IN ('33333333-3333-3333-3333-333333333333', '44444444-4444-4444-4444-444444444444');
DELETE FROM routes WHERE id IN ('11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222');
