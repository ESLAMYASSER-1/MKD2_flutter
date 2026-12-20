# Runs the round-4 migration on a real PostgreSQL 15+ server with the Phase 1
# migration, the round-3 migration and the Phase 2 base-schema stub, then runs
# the SQL review and live RLS tests twice (the second pass proves idempotency).
#
# Usage (PowerShell):
#   $env:PG_BIN = 'C:\Program Files\PostgreSQL\16\bin'
#   .\supabase\tests\run_local_postgres_round6.ps1 *> round6_psql_output.txt
param(
  [string]$PgBin = $env:PG_BIN,
  [string]$HostName = '127.0.0.1',
  [int]$Port = 5433,
  [string]$User = 'postgres',
  [string]$Database = 'mkd2_round6_test'
)

if (-not $PgBin) {
  throw 'Set PG_BIN (or -PgBin) to the PostgreSQL bin directory.'
}
$psql = Join-Path $PgBin 'psql.exe'
if (-not (Test-Path $psql)) {
  throw "psql.exe not found under $PgBin"
}

$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
Set-Location $repo

function Invoke-Psql([string[]]$Arguments) {
  Write-Host "`n### psql $($Arguments -join ' ')"
  & $psql -h $HostName -p $Port -U $User @Arguments
  if ($LASTEXITCODE -ne 0) {
    throw "psql failed with exit code $LASTEXITCODE"
  }
}

Invoke-Psql @('-c', "drop database if exists $Database;")
Invoke-Psql @('-c', "create database $Database;")
Invoke-Psql @('-d', $Database, '-c', 'select version();')

$files = @(
  'supabase/tests/local_pg_bootstrap.sql',
  'supabase/migrations/20261213000001_phase1_feasibility.sql',
  'supabase/migrations/20261219000001_phase2_round3_schema_fixes.sql',
  'supabase/tests/base_schema_stub.sql',
  'supabase/tests/phase2_round6_legacy_seed.sql',
  'supabase/migrations/20261220000001_phase2_round4_schema_fixes.sql'
)
foreach ($file in $files) {
  Invoke-Psql @('-d', $Database, '-v', 'ON_ERROR_STOP=1', '-f', $file)
}
Invoke-Psql @('-d', $Database, '-v', 'ON_ERROR_STOP=1', '-c',
  'grant select on all tables in schema public to authenticated, anon;')

$tests = @(
  'supabase/tests/phase2_round4_review_test.sql',
  'supabase/tests/phase2_round6_live_test.sql'
)
foreach ($test in $tests) {
  Invoke-Psql @('-d', $Database, '-v', 'ON_ERROR_STOP=1', '-f', $test)
}

# Second application of the same migration on the same database (idempotency).
Invoke-Psql @('-d', $Database, '-v', 'ON_ERROR_STOP=1', '-f',
  'supabase/migrations/20261220000001_phase2_round4_schema_fixes.sql')
foreach ($test in $tests) {
  Invoke-Psql @('-d', $Database, '-v', 'ON_ERROR_STOP=1', '-f', $test)
}

Write-Host "`nRound 6 local PostgreSQL run completed successfully."
