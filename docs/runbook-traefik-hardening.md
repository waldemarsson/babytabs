# Runbook — Traefik hardening for the self-hosted deployment

Edge controls for running BabyTabs on TrueNAS behind Traefik with a static public IP and port
443 forwarded. Goal: cut indiscriminate scan traffic before it reaches the app, and bound the
damage from anything that gets through.

**Assumes Traefik v3.** The v2 syntax differs in ways that matter here — `ipWhiteList` was
renamed `ipAllowList`, and plugin config moved. Check with `traefik version` before pasting
anything below.

Config is shown as a **file provider** (`dynamic.yml`) plus **static config** (`traefik.yml`).
If your Traefik came from the TrueNAS app catalogue rather than a custom Docker Compose app,
editing static config is awkward — the catalogue chart owns the file and overwrites it on
upgrade. Running Traefik as a Custom App with your own compose file is the less painful path.

---

## ✅ Resolved: the credential no longer travels in the response

This runbook used to open with a warning that `POST /api/v1/auth/request-link` returned a working
login token in its response body, so anyone who knew an address could sign in as them. **That is
fixed.** Login now emails a six-digit code (`POST /api/v1/auth/request-code`), the response
carries no credential material in any environment, and the link flow is gone entirely — see
`docs/runbook-resend-sending-domain.md`.

Two controls below matter more than they used to, because a six-digit code is guessable in a way
the old 256-bit token was not. The app enforces its own limits (five attempts per code, and a
per-IP limiter on both `/auth/request-code` and `/auth/verify`), but those are per-instance and
only see the IP the proxy passes through — so **the `X-Forwarded-For` check at the end of this
document is load-bearing**, not a nicety. If the real client IP doesn't reach the app, every
attacker shares one rate-limit partition with every real user.

---

## What these controls are actually for

Calibrate expectations. Exposing 443 gets you constant background scanning — `/wp-login.php`,
`/.env`, `/.git/config`, `/phpmyadmin` — from hosts that have no idea what's behind the port.
Against a .NET app with no PHP and no admin panel, essentially all of it is noise.

| Layer | Stops | Real value |
|---|---|---|
| CrowdSec | Known-malicious IPs, detected scan patterns | **High** — the one that does the work |
| Rate limiting | Floods, credential/token grinding | **High** — cheap, bounds the auth endpoint |
| Security headers | Clickjacking, MIME sniffing | Medium — free, no downside |
| Probe-path blocking | 200-for-junk responses | Low — mostly log hygiene |
| Geoblocking | Everything outside Sweden | Situational — see the caveats, it has real costs |

---

## Layer 0 — access logs (prerequisite)

CrowdSec detects local patterns by reading Traefik's access log. Without this, you get the
community blocklist only and none of the behavioural detection.

**`traefik.yml` (static):**

```yaml
accessLog:
  filePath: /var/log/traefik/access.log
  format: json
  filters:
    statusCodes:
      - "200-599"
  fields:
    headers:
      defaultMode: drop
      names:
        # CrowdSec's bad-user-agent scenario needs this one. Everything else
        # is dropped so the log doesn't accumulate cookies and auth headers.
        User-Agent: keep
```

Mount `/var/log/traefik` into both Traefik and the CrowdSec container. Rotate it — a
scanned-constantly host produces a surprising amount of log, and TrueNAS won't rotate a file
inside a container for you.

---

## Layer 1 — CrowdSec

Two pieces: an **agent** that reads logs and decides, and a **bouncer** in Traefik that enforces.
The bouncer is a Traefik plugin, so there's no extra container for it.

### 1.1 Run the agent

```yaml
# docker-compose.yml (alongside Traefik)
services:
  crowdsec:
    image: crowdsecurity/crowdsec:latest
    restart: unless-stopped
    environment:
      COLLECTIONS: "crowdsecurity/traefik crowdsecurity/base-http-scenarios crowdsecurity/http-cve"
      GID: "1000"
    volumes:
      - ./crowdsec/acquis.yaml:/etc/crowdsec/acquis.yaml:ro
      - crowdsec-db:/var/lib/crowdsec/data
      - crowdsec-config:/etc/crowdsec
      - /var/log/traefik:/var/log/traefik:ro
    networks: [traefik]
```

**`crowdsec/acquis.yaml`:**

```yaml
filenames:
  - /var/log/traefik/access.log
labels:
  type: traefik
```

### 1.2 Enrol for the community blocklist

The locally-detected bans are useful; the community blocklist is what stops scanners *before*
they've done anything to you. It's free and needs an account:

```bash
docker exec crowdsec cscli console enroll <your-enrollment-key>
```

Then accept the instance in the CrowdSec console. Verify:

```bash
docker exec crowdsec cscli decisions list          # should populate within minutes
docker exec crowdsec cscli metrics                 # parsed lines > 0 means acquisition works
```

If "parsed lines" stays at 0, the agent isn't reading the log — check the mount and that
Traefik is actually writing JSON.

### 1.3 Generate a bouncer key

```bash
docker exec crowdsec cscli bouncers add traefik-bouncer
```

Copy the key. It goes in the middleware config below — put it in an env var or a Docker secret,
not in a file you commit.

### 1.4 Wire the bouncer into Traefik

**`traefik.yml` (static):**

```yaml
experimental:
  plugins:
    crowdsec:
      moduleName: "github.com/maxlerebourg/crowdsec-bouncer-traefik-plugin"
      version: "v1.4.6"
```

**`dynamic.yml`:**

```yaml
http:
  middlewares:
    crowdsec:
      plugin:
        crowdsec:
          enabled: true
          logLevel: INFO
          # stream mode caches the whole decision list locally and refreshes on a
          # timer, so a request costs a map lookup rather than an HTTP call to the
          # LAPI. Use "live" only if you need instant propagation of bans.
          crowdsecMode: stream
          crowdsecLapiHost: crowdsec:8080
          crowdsecLapiScheme: http
          crowdsecLapiKey: "<bouncer-key>"
```

Pin the plugin version rather than tracking latest — Traefik downloads plugin source at
startup, so a bad upstream release becomes a Traefik that won't boot.

---

## Layer 2 — rate limiting

Traefik's built-in `rateLimit`. This runs *before* the request reaches .NET, so it costs the app
nothing, and it covers every route rather than just the one endpoint the app limits itself.

```yaml
http:
  middlewares:
    ratelimit-general:
      rateLimit:
        # Deliberately permissive. First load of the PWA pulls ~30 assets before
        # the service worker caches the shell — a tight global limit breaks that
        # and looks like an app bug. This is a flood stop, not a security control.
        average: 50
        period: 1s
        burst: 100

    ratelimit-auth:
      rateLimit:
        # The real control. Applied only to /api/v1/auth/*.
        average: 5
        period: 1m
        burst: 5
```

**On `sourceCriterion`:** the default partitions on the client IP as Traefik sees it, which is
correct while Traefik is the edge. **If you ever put Cloudflare in front of this**, every request
arrives from a Cloudflare IP and the limiter collapses into one shared bucket for the entire
internet. At that point you must add:

```yaml
        sourceCriterion:
          ipStrategy:
            depth: 1
```

The app's own limiter (`ServiceCollectionExtensions.cs:52`) has the same dependency — it
partitions on `httpContext.Connection.RemoteIpAddress`, and the app trusts `X-Forwarded-For`
from any source (`KnownProxies.Clear()`). That's safe behind Traefik **only** because Traefik
overwrites client-supplied `X-Forwarded-For` by default. Confirm your entrypoint does not set:

```yaml
    forwardedHeaders:
      insecure: true      # ← must stay false/absent
```

With that flipped on, an attacker sets the header themselves, both limiters partition on an
attacker-controlled value, and neither limits anything. The failure is completely silent.

---

## Layer 3 — security headers

Free, and no reason not to. The app already sets HSTS via `UseHsts()`, so leave HSTS to the app
and add the rest at the edge:

```yaml
http:
  middlewares:
    security-headers:
      headers:
        frameDeny: true
        contentTypeNosniff: true
        referrerPolicy: strict-origin-when-cross-origin
        customResponseHeaders:
          # Don't advertise the stack. Matches the reasoning already applied to
          # the auth cookie name in AddSecurity().
          Server: ""
          X-Powered-By: ""
```

---

## Layer 4 — probe paths

Your SPA fallback serves `index.html` for anything not under `/api`, so `/wp-login.php` returns
**200**. That's not a leak — it's the SPA shell — but scanners read 200 as "alive, keep going,"
and it pollutes the access log CrowdSec is reading.

Traefik v3 has no "return status code" middleware, so the idiomatic trick is a higher-priority
router pointed at an allow-list that matches nothing:

```yaml
http:
  routers:
    babytabs-probes:
      rule: >-
        Host(`baby.kaktus.nu`) && (
          PathPrefix(`/wp-`) || PathPrefix(`/wordpress`) ||
          PathPrefix(`/.env`) || PathPrefix(`/.git`) ||
          PathPrefix(`/phpmyadmin`) || PathPrefix(`/admin`) ||
          PathPrefix(`/vendor`) || PathPrefix(`/cgi-bin`)
        )
      priority: 100          # must beat the main router
      service: babytabs
      middlewares: [block-all]
      tls: {}

  middlewares:
    block-all:
      ipAllowList:
        # TEST-NET-1 (RFC 5737). Reserved for documentation, routable by nobody,
        # so every real request fails the check and gets a 403.
        sourceRange: ["192.0.2.1/32"]
```

Honest assessment: this is log hygiene, not security. CrowdSec bans the hosts doing the probing
anyway, which is strictly better. Include it if you want clean logs; skip it without regret.

---

## Layer 5 — geoblocking (optional, with real costs)

```yaml
# traefik.yml (static)
experimental:
  plugins:
    geoblock:
      moduleName: "github.com/PascalMinder/geoblock"
      version: "v0.3.3"
```

```yaml
# dynamic.yml
http:
  middlewares:
    geoblock:
      plugin:
        geoblock:
          allowLocalRequests: true      # LAN keeps working
          allowUnknownCountries: false
          api: "https://get.geojs.io/v1/ip/country/{ip}"
          apiTimeoutMs: 500
          cacheSize: 250
          countries:
            - SE
```

**Three things to weigh before turning this on:**

1. **It puts a third-party API in your request path.** Every cache miss is a lookup against
   `get.geojs.io`. If that service is slow or down, you're eating up to `apiTimeoutMs` per new
   client IP. Raise `cacheSize` well above the default.
2. **It breaks when you travel.** Logging a feed from a hotel in Denmark fails, and the failure
   mode is an opaque 403 — at which point you're SSHing into a NAS from abroad to fix a baby
   tracker.
3. **CrowdSec already covers most of what this would catch.** The marginal gain over layers 1–2
   is smaller than it looks.

I'd leave this off initially and add it only if CrowdSec's metrics show meaningful traffic
you'd rather never see.

---

## Putting the chain together

Order matters — cheapest and most-blocking first, so an already-banned IP never triggers a geo
lookup or a rate-limiter bucket:

```yaml
http:
  routers:
    babytabs:
      rule: "Host(`baby.kaktus.nu`)"
      service: babytabs
      middlewares:
        - crowdsec
        - ratelimit-general
        - security-headers
      tls:
        certResolver: letsencrypt

    babytabs-auth:
      rule: "Host(`baby.kaktus.nu`) && PathPrefix(`/api/v1/auth`)"
      priority: 50          # above the main router, below the probe router
      service: babytabs
      middlewares:
        - crowdsec
        - ratelimit-auth      # strict limit replaces the general one
        - security-headers
      tls:
        certResolver: letsencrypt
```

---

## Verify each control actually works

Untested security config is decoration. Each of these takes under a minute.

**CrowdSec is enforcing** — ban your own external IP briefly and confirm you're locked out:

```bash
curl -s ifconfig.me                                             # your public IP
docker exec crowdsec cscli decisions add --ip <that-ip> -d 60s
curl -sI https://baby.kaktus.nu                                 # expect 403
docker exec crowdsec cscli decisions delete --ip <that-ip>
curl -sI https://baby.kaktus.nu                                 # expect 200
```

This is the single most valuable check here — it proves the bouncer, the LAPI key, and the
middleware chain are all wired up. A bouncer that silently fails open looks identical to one
that's working until the day it matters.

**Rate limiting bites:**

```bash
for i in $(seq 1 15); do
  curl -s -o /dev/null -w "%{http_code} " -X POST \
    -H 'Content-Type: application/json' -d '{"email":"test@example.com"}' \
    https://baby.kaktus.nu/api/v1/auth/request-code
done; echo
```

Expect `200` a few times then `429`. If you never see 429, the auth router isn't matching —
check its `priority` against the main router.

**The real client IP reaches the app** (this is what both limiters depend on):

```bash
curl -s -H 'X-Forwarded-For: 1.2.3.4' https://baby.kaktus.nu/api/v1/health/live
```

Then check the Traefik access log: `ClientHost` should be *your* IP, not `1.2.3.4`. If it shows
`1.2.3.4`, `forwardedHeaders.insecure` is on and both rate limiters are bypassable.

**Headers are applied:**

```bash
curl -sI https://baby.kaktus.nu | grep -iE 'x-frame|content-type-options|referrer|strict-transport'
```

**Ongoing:** `cscli metrics` weekly for the first month. Parsed lines should climb steadily and
you should accumulate decisions. Both flat means the log pipeline is broken.

---

## Deliberately not included

| | Why not |
|---|---|
| fail2ban | CrowdSec supersedes it and shares signal with the community. Running both duplicates work. |
| Basic auth at the edge | Breaks the PWA — the service worker can't satisfy a browser auth prompt, and installed-app launches fail opaquely. |
| Cloudflare proxy / Tunnel | Legitimate upgrade (DDoS absorption, origin IP hidden), but requires moving `kaktus.nu`'s nameservers to Cloudflare. Out of scope here — this document is the option that keeps DNS at Hostup. |
| ModSecurity / full WAF | Enormous tuning burden for an app with no PHP, no file upload, and no SQL string concatenation. CrowdSec's AppSec component is the lighter option if you later want signature-based rules. |

---

## Sources

- [CrowdSec Traefik bouncer plugin](https://github.com/maxlerebourg/crowdsec-bouncer-traefik-plugin) — `github.com/maxlerebourg/crowdsec-bouncer-traefik-plugin`
- [CrowdSec Traefik bouncer docs](https://docs.crowdsec.net/u/bouncers/traefik/)
- [GeoBlock plugin](https://github.com/PascalMinder/geoblock) — `github.com/PascalMinder/geoblock`
- [Traefik plugin catalogue](https://plugins.traefik.io/plugins/65840caf0f0494247310c697/crowdsec-bouncer-traefik-plugin)
