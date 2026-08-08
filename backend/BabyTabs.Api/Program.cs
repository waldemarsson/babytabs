using BabyTabs.Api.Extensions;
using BabyTabs.Domain.Common;
using BabyTabs.Infrastructure.Extensions;
using Microsoft.Extensions.Logging.Console;
using Scalar.AspNetCore;

// Every calendar day in the app is a Stockholm day, so a host without a timezone database must
// fail here rather than silently resolving days some other way on the first request.
AppTimeZone.EnsureAvailable();

var builder = WebApplication.CreateBuilder(args);

// PORT is honoured if the container sets it; default to 8080 otherwise. Single port serves
// SPA + API.
var port = Environment.GetEnvironmentVariable("PORT") ?? "8080";
builder.WebHost.UseUrls($"http://0.0.0.0:{port}");

// This replaced AddJsonConsole(), which was inherited from Cloud Logging: nothing parses the NAS
// log, so its cost (every non-ASCII character escaped to \uXXXX by JavaScriptEncoder.Default, a
// State object restating the already-interpolated message, and no timestamp unless one is
// configured) bought nothing back. Message templates are unaffected; only the rendering changed.
//
// The two decorative options differ per environment because the deployed log is read through
// TrueNAS's viewer, which imposes both constraints below. Everything structural stays identical.
var isDevelopment = builder.Environment.IsDevelopment();

_ = builder.Logging.AddSimpleConsole(options =>
{
    // Every environment: each event - including exceptions - stays on exactly one line, so a
    // viewer never fragments a stack trace across entries. This is what AddJsonConsole() was
    // really providing, and it survives without the escaping.
    options.SingleLine = true;

    // The container runtime already stamps every line it captures, and TrueNAS emits no separator
    // between that stamp and the payload - so a second timestamp renders as
    // "2026-08-08 10:48:24.855889+00:002026-08-08T10:48:24.853Z". Nothing prepends anything to
    // `dotnet run`, so keep ours locally. UTC either way, matching the rest of the app: instants
    // are UTC everywhere and only calendar days are Stockholm days (see AppTimeZone).
    options.TimestampFormat = isDevelopment ? "yyyy-MM-ddTHH:mm:ss.fffZ " : null;
    options.UseUtcTimestamp = true;

    // TrueNAS's log viewer does not interpret ANSI - colour codes arrive as literal "[32m" noise
    // around every level. Disabled there; a terminal renders them properly, so keep them locally.
    // Note Enabled, not Default, is what colours a redirected stream: Default suppresses colour
    // whenever stdout is not a terminal, which includes `dotnet run` piped to a file.
    options.ColorBehavior = isDevelopment
        ? LoggerColorBehavior.Enabled
        : LoggerColorBehavior.Disabled;
});

builder.Services.AddApi(builder.Configuration, builder.Environment);

var app = builder.Build();

// Honour the reverse proxy's TLS edge (X-Forwarded-Proto) before anything inspects the scheme.
app.UseForwardedHeaders();

// Single prod environment, no staging: applying migrations on startup is the simplest correct
// choice (no separate migration step/pipeline to keep in sync).
app.Services.MigrateDatabase();

if (!app.Environment.IsDevelopment())
{
    _ = app.UseHsts();
}

app.UseExceptionHandler();
app.UseResponseCompression();
app.UseRateLimiter();

app.UseDefaultFiles();
app.UseStaticFiles();

app.UseAuthentication();
app.UseAuthorization();
app.UseAntiforgery();

// The OpenAPI document + Scalar UI reveal the full API surface; keep them out of Production.
if (!app.Environment.IsProduction())
{
    _ = app.MapOpenApi();
    _ = app.MapScalarApiReference();
}

app.MapApi();

app.Run();

