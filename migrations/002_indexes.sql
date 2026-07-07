-- 002_indexes.sql
-- Index to optimize:
--
--   SELECT org_id, status, COUNT(*), SUM(amount)
--   FROM hotel_bookings
--   WHERE city = 'delhi'
--     AND created_at >= NOW() - INTERVAL '30 days'
--   GROUP BY org_id, status;
--
-- Column order rationale:
--   1. city        -> equality predicate, so it leads the index (narrows to
--                      a single b-tree range immediately).
--   2. created_at   -> range predicate, second column lets Postgres do a
--                      single tight index range scan (city = X AND
--                      created_at >= Y) instead of scanning every 'delhi' row.
--   3. INCLUDE (org_id, status, amount) -> these are only ever read, never
--                      filtered/sorted on. Adding them as INCLUDE columns
--                      (rather than part of the key) makes the index a
--                      covering index for this query: Postgres can satisfy
--                      the whole SELECT + GROUP BY from the index alone via
--                      an index-only scan, without touching the heap at all
--                      (as long as the visibility map is up to date).
CREATE INDEX IF NOT EXISTS idx_hotel_bookings_city_created_at
    ON hotel_bookings (city, created_at)
    INCLUDE (org_id, status, amount);

-- Keep planner statistics fresh after bulk seeding so it actually chooses
-- the new index.
ANALYZE hotel_bookings;
