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
the revision never becomes ready and `terraform apply` fails. Run step 3 (add the API key) before
the first apply that ships this change. There is no "boots without a key" fallback in this
deployment: the log-only sender exists for local development, where nothing projects the secret at
all.

---

## The sending domain is the root, `kaktus.nu`

Mail goes out as `noreply@kaktus.nu`, signed by the Resend-verified root domain. **The web app
still lives at `baby.kaktus.nu`** — the app domain and the mail domain are deliberately different
here, so don't "fix" one to match the other.

`_dmarc.kaktus.nu` publishes:

```
v=DMARC1; p=quarantine; rua=mailto:junk@kaktus.nu; pct=100; aspf=s; adkim=s
```

`aspf=s; adkim=s` is **strict alignment**. Two consequences that decide the whole setup:

- **DMARC rides on DKIM alone.** Resend signs with `d=` the verified domain — `kaktus.nu` — which
  matches the From domain character for character, so strict `adkim` passes.
- **SPF alignment can never pass.** Resend's Return-Path lives at `send.kaktus.nu`, which is not
  exactly `kaktus.nu`, so strict `aspf` fails by construction. That is fine: DMARC passes if
  *either* mechanism aligns. The `send.kaktus.nu` records in step 1 still matter — see why below.

The consequence to keep in mind: **the sender address and the Resend-verified domain must always
be the same domain, exactly.** Verifying one and sending from another signs the wrong `d=`, fails
strict alignment, and lands sign-in mail in spam — with no error anywhere in the app, because
Resend accepted the message.

### The tradeoff this accepts

`kaktus.nu` is also the personal iCloud mail domain, so app mail and personal mail now share a
sending reputation. Login codes are low-volume and transactional, which is about the safest traffic
there is, but a spam problem in one place is a spam problem in both.

The isolated alternative is a dedicated subdomain (`baby.kaktus.nu`): add *that* to Resend, publish
its records on sub-names of `baby`, and point `Email:FromAddress` at `noreply@baby.kaktus.nu`. Note
that the root's DMARC has no `sp=`, so a subdomain inherits `p=quarantine` under the same strict
rules — the DKIM-must-match-exactly reasoning above applies unchanged, just one level down. If you
go that way, publish `_dmarc.baby TXT "v=DMARC1; p=quarantine; rua=mailto:junk@kaktus.nu"` as well:
alignment defaults to relaxed when `aspf`/`adkim` are omitted, which lets SPF pass on
`send.baby.kaktus.nu` too, rather than resting the whole result on DKIM.

---

## 1. Publish the DNS records

`kaktus.nu` is already added in Resend and its DKIM key is published:

```bash
dig +short TXT resend._domainkey.kaktus.nu   # expect p=MIGfMA0GCSq…
```

**Publish whatever the domain's page in Resend lists, and nothing more.** Resend verifies on DKIM
alone, so a domain whose only listed record is `resend._domainkey` is complete as it stands —
there is nothing further to add, and Resend handles bounces on its own Return-Path domain.

If the page also lists a Return-Path pair, add it in the `kaktus.nu` zone at the registrar (same
place the Cloud Run domain-mapping CNAME lives). Shapes, for recognising them; copy the actual
values from the dashboard, since the region appears in the MX host:

| Name | Type | Value |
|---|---|---|
| `send` | MX | `feedback-smtp.<region>.amazonses.com` (priority 10) |
| `send` | TXT | `v=spf1 include:amazonses.com ~all` |

That MX is **not** Resend Inbound. It is the Return-Path address where remote servers deliver
bounce notifications, on a sub-name of its own — Resend's receiving feature is a separate thing,
stays disabled, and would want MX records on the domain you actually receive at. Enabling it here
would fight iCloud for `kaktus.nu`'s mail.

Both records sit on the `send` sub-name, so the root's iCloud Mail MX and its
`v=spf1 include:icloud.com ~all` are untouched and personal mail is unaffected. **Do not edit the
root `MX` or root `TXT` records** — that is the one mistake here that breaks incoming personal
mail.

Whether the `Name` column takes the bare label (`send`) or the fully-qualified name
(`send.kaktus.nu`) depends on the registrar's UI. Getting this wrong is the single most common
failure — it produces a record at `send.kaktus.nu.kaktus.nu`, which verification will never find.
The existing `resend._domainkey` record is a working example of which form this registrar wants.

Neither record is needed for DMARC to pass, since strict `aspf` rules SPF out regardless. Where
Resend does list them, they earn their place: the TXT stops receivers seeing a bare SPF **fail** on
the Return-Path domain and weighing it into spam scoring, and the MX is where bounces and
complaints land — without it, hard bounces accumulate invisibly against the domain's reputation.

## 2. Verify in Resend

Resend dashboard → **Domains** → `kaktus.nu` → **Verify**. Propagation is usually minutes; the
dashboard reports which record it still cannot see. Check from your side with (the `send` lookups
apply only if the dashboard asked for them):

```bash
dig +short TXT resend._domainkey.kaktus.nu
dig +short MX  send.kaktus.nu
dig +short TXT send.kaktus.nu
```

## 3. Add the API key

Do this **before** the first `terraform apply` that ships the email change — see the ordering note
at the top. The secret container is itself Terraform-managed, though, so on the first run it does
not exist yet: create it on its own first, with a targeted apply that touches nothing else.

```bash
cd infra
terraform apply -target=google_secret_manager_secret.resend_api_key
```

Then create a key in Resend (**API Keys** → **Create**) and add it as the secret's first version:

```bash
gcloud secrets versions add babytabs-resend-api-key --data-file=- \
  --project babytabs-prod-501218
# paste the key, then Ctrl-D
```

Give the key **sending permission**, and either full access or a domain restriction set to
`kaktus.nu`. Resend's key form scopes sending to *one* domain, and a key restricted to the wrong
one is rejected at send time with a 403 that names the domain it refused — see the diagnostics
table. A key's restriction cannot be edited after creation; changing it means a new key.

Now the full `terraform apply` can run: the revision it creates resolves `latest` and finds a
value. (`-target` is the right tool exactly once, here — creating the thing a later apply depends
on. It is not a general workflow.)

Cloud Run reads `latest` at container start, so **redeploy or restart the revision** after any
later key rotation — an already-running container keeps the value it booted with.

## 4. Confirm end to end

Request a code for a mailbox that is **not** the Resend account owner's, on a provider that
enforces DMARC (a Gmail address is the practical check). In Gmail, open the message →
**Show original** and confirm:

```
DKIM:  PASS   with domain kaktus.nu
DMARC: PASS
```

`SPF` is not part of the verdict either way: with no `send` records it reads `FAIL` or `NEUTRAL`
against Resend's own Return-Path domain, and with them it reads `PASS` but unaligned. Only the two
lines above decide delivery. `DKIM` showing any domain other than `kaktus.nu` means the wrong
domain is verified — go back to the section at the top.
Landing in spam with DKIM and DMARC passing is a reputation problem, not a configuration one, and
settles as volume builds.

Replies are not deliverable: `noreply@kaktus.nu` has no iCloud mailbox, so anything sent back
bounces. That is intended for a no-reply sender — but it does mean the address cannot double as a
contact address.

---

## Diagnosing a broken setup

| Symptom | Cause |
|---|---|
| `502` from `POST /auth/request-code`, "domain is not verified" in the Cloud Run log | Records missing or not yet propagated. The app fails loudly on purpose. |
| `502`, "This API key is not authorized to send emails from `<domain>`" in the log | The key's domain restriction does not cover `Email:FromAddress`'s domain. Restrictions are fixed at creation: make a new key, add a secret version, redeploy. |
| `502`, "invalid api key" in the log | The key is wrong or revoked, or the revision predates the version you added. Rotate/redeploy. |
| `terraform apply` fails, "Revision is not ready", secret version not found | `babytabs-resend-api-key` has no version. Run step 3, then apply again. |
| Mail accepted, never arrives | Almost always the sender address. Confirm `Email:FromAddress`'s domain equals the verified domain exactly. |
| Mail arrives in spam, DMARC PASS | Reputation, not configuration. |
| Personal mail to `@kaktus.nu` stops arriving | The root `MX` or root `TXT` was edited instead of the `send` sub-name. Restore iCloud's `MX` and `v=spf1 include:icloud.com ~all`. |

## Changing the sending address later

`Email:FromAddress` is a literal in `backend/BabyTabs.Api/appsettings.json`, so changing it is a
code change and ships with a deploy rather than a `terraform apply`. Three things move together and
nothing enforces the pairing mechanically:

1. the address's domain,
2. the domain verified in Resend,
3. the API key's domain restriction.

Strict `adkim` turns any gap between the first two into quarantined mail that nothing in the app
will report; a gap with the third is the 403 in the table above, which at least fails loudly. The
address does not derive from `var.custom_domain` — the app is served from `baby.kaktus.nu` while
mail comes from `kaktus.nu`, and they are independent on purpose.
