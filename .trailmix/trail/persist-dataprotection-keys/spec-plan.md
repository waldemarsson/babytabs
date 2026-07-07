---
slug: persist-dataprotection-keys
title: Persist Data Protection keys to Postgres
created: 2026-07-07
updated: 2026-07-07
waypoint: spec-plan
status: approved
document: done
---

## Problem

Production auth logouts mid-session. Root cause: ASP.NET Core's Data Protection key ring
(encrypts the `babytabs_auth` cookie and antiforgery tokens) has no persistent/shared store
configured (`backend/BabyTabs.Api/Extensions/ServiceCollectionExtensions.cs`). Default falls
back to an ephemeral, per-container key ring. Every new Cloud Run instance — from a deploy or
plain scale-out — mints its own keys, so a cookie encrypted by one instance can't be decrypted by
another. Confirmed in prod logs: deploy at 15:12:22 rotated to a fresh instance; next request to
`/log/feed` got 401 on `auth/me` and `households/current`.

## Fix

Persist the key ring to the existing Postgres database via
`Microsoft.AspNetCore.DataProtection.EntityFrameworkCore`, using the existing `AppDbContext`.
Avoids adding a new cloud dependency (no GCS/KMS wiring) — Postgres is already the shared,
durable store every instance already talks to.

## Design decision: where the DI registration lives

`AppDbContext` is `internal` to `BabyTabs.Infrastructure` — the project comment states the API
layer must go through service interfaces, never touch persistence directly, and only
`BabyTabs.Api.IntegrationTests` has `InternalsVisibleTo`. Rather than poke a hole in that
boundary for `BabyTabs.Api`, register `AddDataProtection().PersistKeysToDbContext<AppDbContext>()`
inside `BabyTabs.Infrastructure/DependencyInjection.cs::AddInfrastructure`, alongside the existing
`AddDbContext<AppDbContext>` call. This keeps `AppDbContext` internal-only, consistent with the
current architecture.

## Changes

1. `BabyTabs.Infrastructure/BabyTabs.Infrastructure.csproj` — add package
   `Microsoft.AspNetCore.DataProtection.EntityFrameworkCore`, plus
   `<FrameworkReference Include="Microsoft.AspNetCore.App" />` (needed since this is a plain
   `Microsoft.NET.Sdk` library, not `Sdk.Web`).
2. `BabyTabs.Infrastructure/Persistence/AppDbContext.cs` — implement `IDataProtectionKeyContext`;
   add `DbSet<DataProtectionKey> DataProtectionKeys => Set<DataProtectionKey>();`.
3. New EF Core migration adding the `DataProtectionKeys` table.
4. `BabyTabs.Infrastructure/DependencyInjection.cs` — in `AddInfrastructure`, add
   `services.AddDataProtection().PersistKeysToDbContext<AppDbContext>().SetApplicationName("BabyTabs")`.
   Explicit `SetApplicationName` pins the key-ring discriminator so it can't drift if the
   container's content-root path ever changes between deploys.

## Out of scope (flagged, not fixed here)

Keys are stored **unencrypted** in Postgres (`No XML encryptor configured` warning is already
present today with ephemeral storage, so this doesn't regress anything — same lack of
at-rest encryption, now just durable/shared instead of per-container). Wrapping keys with
Google Cloud KMS (`ProtectKeysWithGoogleKms` or similar) would close that gap but is a separate,
larger change (new GCP dependency + IAM). Not doing it now; call out to the human as a follow-up.

## Verification

- New EF migration applies cleanly (`dotnet ef database update` / integration test suite, which
  spins up a real Postgres via Testcontainers).
- Manual: log in, note `Set-Cookie`, restart the API process (simulating an instance
  swap/redeploy) without clearing the DB, confirm the same cookie still authenticates
  (`auth/me` returns 200) instead of 401.
