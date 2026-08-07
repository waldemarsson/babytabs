# PostgreSQL to SQLite migration

This document covers the application changes needed to replace PostgreSQL with a fresh local
SQLite database. Existing PostgreSQL data will not be imported. It assumes the application will
run as one instance on a NAS with persistent storage. Cloud hosting and Terraform are out of
scope.

The existing routes remain unchanged, but event responses use distinct `bottle` and `breast` type
values rather than a generic `feed` type.

Starting with an empty database removes the data importer and cross-database conversion step. It
does not remove the provider-specific fixes: registration, migrations, JSON storage and queries,
timestamp mapping, locking, exception handling, tests and persistent storage still need to
change before the application can run correctly on SQLite.

## 1. Replace the EF Core provider

### Infrastructure project

In `backend/BabyTabs.Infrastructure/BabyTabs.Infrastructure.csproj`:

- Remove `Npgsql.EntityFrameworkCore.PostgreSQL`.
- Add `Microsoft.EntityFrameworkCore.Sqlite` at the same EF Core version used by the project.
- Regenerate `backend/BabyTabs.Infrastructure/packages.lock.json`.

### Integration-test project

In `backend/BabyTabs.Api.IntegrationTests/BabyTabs.Api.IntegrationTests.csproj`:

- Remove `Npgsql.EntityFrameworkCore.PostgreSQL`.
- Remove `Testcontainers.PostgreSql`.
- Add `Microsoft.EntityFrameworkCore.Sqlite`.
- Regenerate `backend/BabyTabs.Api.IntegrationTests/packages.lock.json`.

## 2. Configure SQLite

### Runtime registration

In `backend/BabyTabs.Infrastructure/DependencyInjection.cs`:

- Replace `UseNpgsql(...)` with `UseSqlite(...)`.
- Remove `EnableRetryOnFailure`. SQLite does not use Npgsql's transient-failure execution
  strategy.
- Continue resolving `ConnectionStrings:Default` from configuration.

A suitable container connection string is:

```text
Data Source=/data/babytabs.db;Default Timeout=30;Pooling=True
```

### Design-time context

In `backend/BabyTabs.Infrastructure/Persistence/AppDbContextFactory.cs`:

- Replace `UseNpgsql` with `UseSqlite`.
- Replace the PostgreSQL fallback connection string with a local SQLite path, for example:

```text
Data Source=babytabs.db
```

### Migration startup errors

In `backend/BabyTabs.Infrastructure/Extensions/DatabaseMigrationExtensions.cs`:

- Keep `Database.Migrate()` on startup.
- Replace the Npgsql-specific error documentation and log message with SQLite wording.
- Do not include the database path or connection string in logged exceptions.

## 3. Make the EF model compatible with SQLite

Update `backend/BabyTabs.Infrastructure/Persistence/AppDbContext.cs`.

### JSON storage

Store `BabyEvent.Data` directly in one required SQLite text column:

```sql
"Data" TEXT NOT NULL CHECK (json_valid("Data") = 1)
```

The application serializes and deserializes this type-specific JSON string directly. There is no
JSONB shadow property, generated text projection, or save interceptor.

### Date and time storage

The application frequently compares and orders `DateTimeOffset` values. SQLite has no native
`DateTimeOffset` type, and the EF SQLite provider cannot reliably translate all ordering and
range operations using its default representation.

Configure every persisted `DateTimeOffset` and nullable `DateTimeOffset` property to store a
UTC tick value as SQLite `INTEGER`. Values must be normalized to UTC on write and reconstructed
with a zero offset on read.

Affected properties are:

- `User.CreatedAt`
- `LoginCode.ExpiresAt`
- `LoginCode.ConsumedAt`
- `LoginCode.CreatedAt`
- `Household.CreatedAt`
- `HouseholdMember.JoinedAt`
- `Baby.CreatedAt`
- `BabyEvent.StartTime`
- `BabyEvent.EndTime`
- `BabyEvent.CreatedAt`
- `BabyEvent.UpdatedAt`
- `BabyEvent.DeletedAt`

This preserves correct behavior for range filters, ordering, indexes and Stockholm-day
boundary calculations. Timestamp strings inside event JSON remain JSON strings and need no EF
conversion.

### Other types

SQLite can represent the remaining model without application-level changes:

- GUID keys: `TEXT` or `BLOB`, as selected consistently by the provider.
- `DateOnly`: supported by the EF SQLite provider.
- Booleans: SQLite integers.
- Event enums and avatar colors: existing string conversions.
- `DataProtectionKey.Id`: SQLite integer primary key/autoincrement.

### Partial indexes

Keep the unique active-sleep index:

```sql
CREATE UNIQUE INDEX "IX_Events_BabyId_ActiveSleep"
ON "Events" ("BabyId")
WHERE "Type" = 'sleep' AND "EndTime" IS NULL AND "DeletedAt" IS NULL;
```

The filter syntax is valid in SQLite.

## 4. Query feed types through the event type column

Bottle and breast feeds have `Type = 'bottle'` and `Type = 'breast'`, respectively. Filter
breastfeeding history and recommendations by the `Type` column; queries for any feed must include
both values explicitly. No JSON extraction or generated feed discriminator is needed.

## 5. Replace PostgreSQL row locking

`EfEventService.LogVitaminDAsync()` currently serializes concurrent requests with:

```sql
SELECT 1 FROM "Babies" WHERE "Id" = ... FOR UPDATE
```

SQLite does not support `SELECT ... FOR UPDATE`.

Add a nullable `EventDate` column to `Events`, containing the Stockholm calendar date relevant
to a date-scoped event. For vitamin D events, set it before insertion and enforce:

```sql
CREATE UNIQUE INDEX "IX_Events_BabyId_VitaminD_EventDate"
ON "Events" ("BabyId", "Type", "EventDate")
WHERE "Type" = 'vitamind' AND "DeletedAt" IS NULL;
```

Then:

- Remove the explicit row-lock query and transaction.
- Insert the vitamin D event normally.
- Convert a violation of this index into the existing conflict response.

This preserves correctness when two caregivers submit a dose concurrently. It also permits a
new dose after the previous one is soft-deleted.

## 6. Replace Npgsql exception handling

### Household service

`backend/BabyTabs.Infrastructure/Households/EfHouseholdService.cs` directly checks
`PostgresException`, `PostgresErrorCodes.UniqueViolation` and PostgreSQL constraint names.

Replace these checks with `Microsoft.Data.Sqlite.SqliteException` constraint handling. SQLite
reports a unique constraint through error code `SQLITE_CONSTRAINT` and extended code
`SQLITE_CONSTRAINT_UNIQUE`, but it does not reliably expose the index name as structured data.

Handle each operation according to its known constraints:

- Household creation: after a unique failure, clear failed tracked entities and recheck whether
  the user acquired a membership. Return the membership conflict if so; otherwise retry invite
  generation.
- Household join: treat a unique membership failure as the existing membership conflict.
- Invite rotation: treat a unique failure as an invite collision and retry.

### Event service

`backend/BabyTabs.Infrastructure/Events/EfEventService.cs` uses PostgreSQL exception details to
recognize the active-sleep index.

Replace this with SQLite unique-constraint handling for:

- The active-sleep partial index.
- The new vitamin-D date index.

Preserve the current conflict messages and HTTP behavior.

## 7. Replace the migration history

The existing migrations under `backend/BabyTabs.Infrastructure/Migrations/` contain:

- PostgreSQL types such as `uuid`, PostgreSQL `jsonb` and `timestamp with time zone`.
- Npgsql identity annotations.
- An Npgsql-specific model snapshot.

They cannot initialize a SQLite database.

Because PostgreSQL support is being removed rather than retained alongside SQLite:

1. Finish the SQLite model changes.
2. Remove the existing generated migration files and model snapshot.
3. Generate one new SQLite baseline migration from the final model.
4. Inspect its schema and partial indexes.
5. Verify a fresh empty database can migrate on application startup.

If PostgreSQL and SQLite ever need to remain supported simultaneously, use separate migration
assemblies per provider instead. That additional abstraction is not needed for this cutover.

## 8. Initialize a fresh database

No PostgreSQL data-transfer utility is needed. The first application start must create the empty
SQLite file and apply the new SQLite baseline migration.

Existing users, households, babies, events, login codes, cookies and Data Protection keys will
not survive the cutover. Every user will sign in as a new account and recreate their household.

After first startup, verify:

```sql
PRAGMA foreign_key_check;
PRAGMA integrity_check;
```

Then create a test account and verify:

- Signup and login persist across an application restart.
- Household and baby records persist.
- Each event type can be written and read.
- `typeof(Data)` is `text`.
- `json_valid(Data)` returns true for every event.
- Bottle and breast rows have `Type` values `bottle` and `breast`, respectively.
- The active-sleep and vitamin-D uniqueness rules hold.

## 9. Update integration tests

### Test database factory

Replace the PostgreSQL Testcontainer in
`backend/BabyTabs.Api.IntegrationTests/AuthApiFactory.cs` with a unique file-backed SQLite
database per fixture.

A file-backed database is preferable to `:memory:` here because:

- The production deployment is file-backed.
- Several application connections must share the same database.
- `DataProtectionKeyPersistenceTests` starts a second application host against the same database.
- Locking and concurrency behavior should be exercised.

Create the database in a unique temporary directory, retain its path for the fixture lifetime,
and delete only that fixture's database, WAL and shared-memory files during disposal.

### Direct provider use

Replace direct `UseNpgsql` calls in:

- `backend/BabyTabs.Api.IntegrationTests/DropUserTimezoneMigrationTests.cs`
- `backend/BabyTabs.Api.IntegrationTests/TodayRoundTripTests.cs`

`DropUserTimezoneMigrationTests` tests an intermediate PostgreSQL migration that will no longer
exist. Remove it and cover fresh SQLite baseline integrity instead.

### Behavior coverage

Keep the full API integration suite and add or retain concurrent-request coverage for:

- Only one active sleep per baby.
- Only one vitamin D dose per Stockholm day.
- Single-use login-code consumption.
- Atomic login-code attempt increments.
- Household membership uniqueness.
- Invite-code collision retries.
- Data Protection keys shared between two application hosts.

Update comments and assertions that refer specifically to PostgreSQL `jsonb`, JSONB projections,
generated feed discriminators, microsecond
timestamp truncation, Npgsql or network round trips.

## 10. Configure the NAS deployment

The SQLite database must live on storage local to the machine running SQLite. A container bind
mount or Docker-managed volume backed by the NAS host's local filesystem is suitable.

Do not place the database on an SMB or NFS share and open it from another machine. SQLite
depends on filesystem locking semantics that network filesystems may not implement safely.

Run exactly one application instance against the database file.

### Compose changes

In `docker-compose.yml`:

- Remove the `postgres` service.
- Remove its health check, port and `babytabs-pg-data` volume.
- Remove the backend dependency on `postgres`.
- Mount persistent storage at `/data`.
- Set:

```yaml
ConnectionStrings__Default: 'Data Source=/data/babytabs.db;Default Timeout=30;Pooling=True'
```

Example volume shape:

```yaml
services:
  backend:
    volumes:
      - babytabs-data:/data

volumes:
  babytabs-data:
```

A bind mount to a known NAS-local directory can be used instead when that makes backup and
restore easier.

### SQLite pragmas

Configure each database connection, or initialize the database consistently, with:

```sql
PRAGMA foreign_keys = ON;
PRAGMA journal_mode = WAL;
PRAGMA busy_timeout = 30000;
PRAGMA synchronous = FULL;
```

`foreign_keys` is connection-scoped and must be enabled for every connection unless the
connection string/provider configuration guarantees it.

WAL improves reader/writer concurrency. `synchronous = FULL` prioritizes durability, which is
appropriate for baby-care records on persistent local storage.

Ensure the container user can create and modify files in `/data`. The directory must persist
across image replacements and container recreation.

## 11. Backup and recovery

Do not copy only `babytabs.db` while the application is running in WAL mode. Recent committed
data may still be in `babytabs.db-wal`.

Use one of:

- SQLite's online backup API.
- `sqlite3 ... ".backup ..."` against the live database.
- `VACUUM INTO` to create a consistent snapshot.
- Stop the application cleanly, then copy the database together with any WAL state.

Store backups outside the application volume and test restoration. A restore test should start
the application against a copied database and verify login, household loading and event history.

## 12. Documentation cleanup

Update current operational documentation:

- `README.md`
- `docker-compose.yml` comments
- `docs/architecture.md`
- Any current runbook that instructs developers to start or inspect local PostgreSQL

Historical roadmap and acceptance documents may retain PostgreSQL references when they describe
what was true at that milestone. They should not be used as current setup instructions.

Cloud/Terraform files can remain untouched if that deployment path is simply retired. Remove
them separately only if the repository should no longer contain the obsolete hosting setup.

## Completion criteria

The migration is complete when:

- No runtime or test project references Npgsql or PostgreSQL Testcontainers.
- The bundled SQLite runtime is version 3.45 or later.
- A fresh SQLite database is created and migrated automatically.
- Every event payload is stored directly as validated SQLite `TEXT`.
- The complete integration suite passes against file-backed SQLite.
- Active-sleep, vitamin-D, login-code and household concurrency guarantees still hold.
- The application starts from the NAS deployment with `/data` persisted.
- A newly created account, household, baby and event history survive an application restart.
- A backup can be created and restored successfully.
