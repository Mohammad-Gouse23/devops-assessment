-- seed.sql
-- Generates realistic-ish sample data:
--   - 150 hotel_bookings
--   - 5 cities (including 'delhi', which the target query filters on)
--   - 6 organizations
--   - 4 statuses
--   - created_at spread over the last 90 days (so ~30-45 rows fall inside
--     the "last 30 days" window the target query filters on)
--   - booking_events for roughly 60% of bookings, 1-3 events each

BEGIN;

-- NOTE: city/org/status are picked via array indexing (arr[1 + floor(random()*n)])
-- rather than "(SELECT x FROM tmp_table ORDER BY random() LIMIT 1)". The
-- subquery form is an *uncorrelated* subquery, and Postgres is free to
-- evaluate it once and reuse the same value for every row of the outer
-- query, which produced 150 identical rows during testing. Array indexing
-- forces a fresh random() call per row.
WITH generated AS (
    SELECT
        gen_random_uuid() AS id,
        (ARRAY[
            '11111111-1111-1111-1111-111111111111',
            '22222222-2222-2222-2222-222222222222',
            '33333333-3333-3333-3333-333333333333',
            '44444444-4444-4444-4444-444444444444',
            '55555555-5555-5555-5555-555555555555',
            '66666666-6666-6666-6666-666666666666'
        ]::uuid[])[1 + floor(random() * 6)::int] AS org_id,
        'HTL-' || LPAD((100 + (random() * 300)::int)::text, 4, '0') AS hotel_id,
        (ARRAY['delhi', 'mumbai', 'bengaluru', 'dubai', 'hyderabad'])[1 + floor(random() * 5)::int] AS city,
        (ARRAY['confirmed', 'cancelled', 'pending', 'completed'])[1 + floor(random() * 4)::int] AS status,
        -- created_at spread across the last 90 days
        now() - (floor(random() * 90) || ' days')::interval
                - (floor(random() * 24) || ' hours')::interval AS created_at,
        round((50 + random() * 950)::numeric, 2) AS amount,
        (floor(random() * 30) + 1) AS stay_offset
    FROM generate_series(1, 150)
)
INSERT INTO hotel_bookings (id, org_id, hotel_id, city, checkin_date, checkout_date, amount, status, created_at)
SELECT
    id,
    org_id,
    hotel_id,
    city,
    (created_at + (stay_offset || ' days')::interval)::date AS checkin_date,
    (created_at + ((stay_offset + 1 + floor(random() * 5)) || ' days')::interval)::date AS checkout_date,
    amount,
    status,
    created_at
FROM generated;

-- Booking events for ~60% of bookings, 1-3 events each, spaced a few hours
-- apart starting from the booking's created_at.
WITH picked_bookings AS (
    SELECT id, created_at, (1 + floor(random() * 3))::int AS event_count
    FROM hotel_bookings
    WHERE random() < 0.6
),
expanded AS (
    SELECT
        pb.id AS booking_id,
        pb.created_at + (gs || ' hours')::interval AS event_created_at,
        (ARRAY['created', 'payment_received', 'confirmed', 'cancelled', 'completed'])[1 + floor(random() * 5)::int] AS event_type
    FROM picked_bookings pb
    CROSS JOIN LATERAL generate_series(1, pb.event_count) AS gs
)
INSERT INTO booking_events (booking_id, event_type, payload, created_at)
SELECT
    booking_id,
    event_type,
    jsonb_build_object('source', 'seed_script', 'note', 'auto-generated event'),
    event_created_at
FROM expanded;

COMMIT;

-- Quick sanity check output when run manually (harmless during docker-entrypoint init)
-- SELECT count(*) AS total_bookings FROM hotel_bookings;
-- SELECT city, count(*) FROM hotel_bookings GROUP BY city ORDER BY city;
