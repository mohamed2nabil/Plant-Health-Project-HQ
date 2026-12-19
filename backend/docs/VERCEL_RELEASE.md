# Plant Health production release

## Supabase password rotation and migration

Reset the exposed database password in Supabase Database Settings and save the
replacement in the password manager. On Windows, run
`.venv\Scripts\python.exe scripts\update_database_password.py` from `backend` and
enter it at the masked prompt. The helper checks the TLS connection before updating
the ignored `backend/.env`. Update other clients that use the old URL.

If pooler authentication fails, compare the project reference and the Session
Pooler parameters with the Supabase Connect panel. Use `psql`'s own masked
password prompt for an independent check. Set `$poolerHost` and `$poolerUser` to
the dashboard values, and use the raw password at the prompt.

```powershell
$env:PGSSLMODE = 'require'
psql -X -W -h $poolerHost -p 5432 -U $poolerUser -d postgres -v ON_ERROR_STOP=1 -c 'SELECT 1'
```

If both pooler modes reject the password, test the dashboard's direct endpoint
from a network with IPv6 access. This separates database authentication from
shared pooler authentication.

Use a PostgreSQL 17 client and a disposable PostgreSQL 17 instance listening only
on loopback. From `backend`, pass the client directory and a private local backup
directory to the release script:

```powershell
.venv\Scripts\python.exe scripts\release_scan_migration.py `
  --pg-bin $pgBin --backup-dir $backupDir --restore-port 55439
```

The script takes a custom-format archive of the Supabase `public` application
schema using a consistent read-only snapshot. The archive contains account and
scan data. Keep it in private storage. The script restores the exact archive on
local PostgreSQL, compares application table contents with the source snapshot,
and rehearses migration `0004_scan_client_scan_id` before reporting the archive
path and checksum. Supabase-managed schemas are outside this application backup.

Add `--apply` for an approved production run. The script repeats verification
against a fresh snapshot, checks that the source scan rows still match, and applies
only `0004_scan_client_scan_id` in a PostgreSQL transaction. It verifies the revision,
existing records, ID backfill, and unique constraint before commit. After any
failure, check the live revision and transaction outcome before deciding on recovery.
The script performs no automatic downgrade.

## Vercel and Android

Deploy the `backend` directory as the FastAPI project root. Set `ENVIRONMENT` to
`production`. Store `DATABASE_URL`, `JWT_SECRET_KEY`, and `AI_API_KEY` as
sensitive production variables, and set the configured AI provider, base URL,
model, and timeout. Supply secret values through the Vercel dashboard or CLI stdin.
Create a staged deployment with `vercel deploy --prod --skip-domain`. Verify
`/api/v1/health/ready` reports a working database and check the farming-type
endpoint before promoting the deployment. After promotion, verify the public
HTTPS origin and check account, scan-sync, and chatbot requests.

Build from `mobile_app` with the verified production origin and release signing
environment variables. Set `PLANT_HEALTH_RELEASE_KEYSTORE` to the PKCS#12 path
and `PLANT_HEALTH_RELEASE_STORE_PASSWORD` in the build process environment.

```powershell
flutter build apk --release --dart-define="API_BASE_URL=$apiOrigin" `
  --dart-define=SCAN_IDEMPOTENT_RETRIES=true
```

Enable the scan retry flag after the production idempotency migration has been
verified. Verify the APK with Android SDK `apksigner verify --print-certs`. The
local release key is under `%LOCALAPPDATA%\PlantHealth\Signing`. Its password
file uses Windows DPAPI for the current user. Retain the key and secure access to
its password for future APK updates.
