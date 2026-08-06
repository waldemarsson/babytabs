# Runbook — Resend sending domain for login codes

BabyTabs emails a six-digit login code on every sign-in. Sending it needs two things Terraform
cannot do: a domain verified in Resend, and DNS records added by hand in the `kaktus.nu` zone.
This runbook covers both, plus how to tell a working setup from a silently broken one.

The app half is already wired. The API key is the only email setting that is a secret, so it is
the only one Terraform carries: `Email__ApiKey` is projected into Cloud Run
(`infra/cloud_run.tf`) from the `babytabs-resend-api-key` Secret Manager secret
(`infra/secret.tf`). The sender address is ordinary config and lives in
`backend/BabyTabs.Api/appsettings.json` (`Email:FromAddress`), with the display name defaulting
to `BabyTabs` in `EmailOptions`.

**Order matters on the first deploy.** `Email__ApiKey` is projected at version `latest`, and Cloud
Run resolves it when it creates the revision — so if `babytabs-resend-api-key` has no version yet,
the revision never becomes ready and `terraform apply` fails. Run step 4 (add the API key) before
the first apply that ships this change. There is no "boots without a key" fallback in this
deployment: the log-only sender exists for local development, where nothing projects the secret at
all.

---

## ⚠ Verify the same domain you send from

`_dmarc.kaktus.nu` publishes:

```
v=DMARC1; p=quarantine; rua=mailto:junk@kaktus.nu; pct=100; aspf=s; adkim=s
```

`aspf=s; adkim=s` is **strict alignment**, and there is no `sp=`, so `baby.kaktus.nu` inherits
`p=quarantine` under those same strict rules. Two consequences:

- **SPF cannot save you.** Resend's Return-Path lives at `send.<verified-domain>`, which never
  equals the From domain exactly, so strict SPF alignment always fails. DMARC has to pass on DKIM.
- **DKIM must match exactly.** Resend signs with `d=` the verified domain, and strict `adkim`
  requires that to equal the From domain character for character.

So: **verify `baby.kaktus.nu` and send from `@baby.kaktus.nu`.** Verifying the root `kaktus.nu`
while sending from the subdomain signs `d=kaktus.nu`, fails strict alignment, and lands sign-in
mail in spam — with no error anywhere in the app, because Resend accepted the message.

Every record below sits on a sub-name of `baby.kaktus.nu`, so the root's existing iCloud Mail MX
and `v=spf1 include:icloud.com ~all` are untouched and personal mail is unaffected.

---

## 1. Add the domain in Resend

1. Resend dashboard → **Domains** → **Add Domain**.
2. Enter `baby.kaktus.nu` (not `kaktus.nu`). Pick the region closest to Cloud Run's.
3. Resend shows the records to publish. **Use the dashboard's values, not the table below** —
   the DKIM public key is generated per domain and the selector can change.

## 2. Publish the DNS records

Add these in the `kaktus.nu` zone at the registrar (same place the Cloud Run domain-mapping CNAME
lives). Shapes, for recognising them — copy the actual values from the dashboard:

| Name | Type | Value |
|---|---|---|
| `resend._domainkey.baby` | TXT | `p=MIGfMA0GCSq…` (DKIM public key) |
| `send.baby` | MX | `feedback-smtp.<region>.amazonses.com` (priority 10) |
| `send.baby` | TXT | `v=spf1 include:amazonses.com ~all` |

Whether the `Name` column takes the bare label (`resend._domainkey.baby`) or the fully-qualified
name (`resend._domainkey.baby.kaktus.nu`) depends on the registrar's UI. Getting this wrong is the
single most common failure — it produces a record at
`resend._domainkey.baby.kaktus.nu.kaktus.nu`, which verification will never find.

**Optional but recommended:** publish a DMARC record for the subdomain with relaxed alignment, so
the app's mail is not held to the root's strict rules:

```
_dmarc.baby   TXT   "v=DMARC1; p=quarantine; rua=mailto:junk@kaktus.nu"
```

Alignment defaults to relaxed when `aspf`/`adkim` are omitted, which lets SPF pass on
`send.baby.kaktus.nu` as well as DKIM — belt and braces rather than DKIM alone.

## 3. Verify in Resend

Back in the dashboard, click **Verify**. Propagation is usually minutes; the dashboard reports
which record it still cannot see. Check from your side with:

```bash
dig +short TXT resend._domainkey.baby.kaktus.nu
dig +short MX  send.baby.kaktus.nu
dig +short TXT send.baby.kaktus.nu
```

## 4. Add the API key

Do this **before** the first `terraform apply` that ships the email change — see the ordering note
at the top. The secret container is itself Terraform-managed, though, so on the first run it does
not exist yet: create it on its own first, with a targeted apply that touches nothing else.

```bash
cd infra
terraform apply -target=google_secret_manager_secret.resend_api_key
```

Then create a key in Resend (**API Keys** → **Create**, sending permission only) and add it as the
secret's first version:

```bash
gcloud secrets versions add babytabs-resend-api-key --data-file=- \
  --project babytabs-prod-501218
# paste the key, then Ctrl-D
```

Now the full `terraform apply` can run: the revision it creates resolves `latest` and finds a
value. (`-target` is the right tool exactly once, here — creating the thing a later apply depends
on. It is not a general workflow.)

Cloud Run reads `latest` at container start, so **redeploy or restart the revision** after any
later key rotation — an already-running container keeps the value it booted with.

## 5. Confirm end to end

Request a code for a mailbox that is **not** the Resend account owner's, on a provider that
enforces DMARC (a Gmail address is the practical check). In Gmail, open the message →
**Show original** and confirm:

```
SPF:   PASS
DKIM:  PASS   with domain baby.kaktus.nu
DMARC: PASS
```

`DKIM: PASS with domain kaktus.nu` means the wrong domain was verified — go back to the warning at
the top. Landing in spam with all three passing is a reputation problem, not a configuration one,
and settles as volume builds.

---

## Diagnosing a broken setup

| Symptom | Cause |
|---|---|
| `502` from `POST /auth/request-code`, "domain is not verified" in the Cloud Run log | Records missing or not yet propagated. The app fails loudly on purpose. |
| `502`, "invalid api key" in the log | The key is wrong or revoked, or the revision predates the version you added. Rotate/redeploy. |
| `terraform apply` fails, "Revision is not ready", secret version not found | `babytabs-resend-api-key` has no version. Run step 4, then apply again. |
| Mail accepted, never arrives | Almost always the sender address. Confirm `Email:FromAddress`'s domain equals the verified domain exactly. |
| Mail arrives in spam, DMARC PASS | Reputation, not configuration. The optional `_dmarc.baby` record above helps. |

## Changing the sending address later

`Email:FromAddress` is a literal in `backend/BabyTabs.Api/appsettings.json`, so changing it is a
code change and ships with a deploy rather than a `terraform apply`. Its domain and the
Resend-verified domain must change together — strict `adkim` turns any gap between them into
quarantined mail, and nothing in the app will report it. Nothing enforces that pairing
mechanically: the address no longer derives from `var.custom_domain`, so if the app ever moves off
`baby.kaktus.nu`, this line has to move with it.
