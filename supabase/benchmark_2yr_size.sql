-- Run inside a dev/local database to measure actual Postgres storage
-- (tables + indexes) for 2 years of planning-scale operations (~30 sales/day).
-- Wrapped in BEGIN ... ROLLBACK if you want zero persistent side effects,
-- though note autovacuum/TOAST stats are clearest on committed tables in local dev.

-- Usage: run after schema + seed_phase1.sql, then check pg_total_relation_size.
select
  relname as table_name,
  pg_size_pretty(pg_relation_size(relid)) as heap_size,
  pg_size_pretty(pg_indexes_size(relid)) as index_size,
  pg_size_pretty(pg_total_relation_size(relid)) as total_size,
  pg_total_relation_size(relid) as total_bytes
from pg_catalog.pg_statio_user_tables
order by pg_total_relation_size(relid) desc;
