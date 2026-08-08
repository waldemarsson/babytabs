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

// One console format in every environment, so what you read locally is what you read on the NAS.
// Each event - including exceptions - stays on exactly one line, so a log viewer never fragments
// a stack trace across entries. This replaced AddJsonConsole(), which was inherited from Cloud
// Logging: nothing parses the NAS log, so its cost (every non-ASCII character escaped to \uXXXX
// by JavaScriptEncoder.Default, a State object restating the already-interpolated message, and no
// timestamp unless one is configured) bought nothing back. Message templates are unaffected; only
// the rendering changed.
_ = builder.Logging.AddSimpleConsole(options =>
{
    options.SingleLine = true;
    options.TimestampFormat = "yyyy-MM-ddTHH:mm:ss.fffZ ";

    // UTC in both environments, matching the rest of the app: instants are UTC everywhere, and
    // only calendar days are Stockholm days (see AppTimeZone).
    options.UseUtcTimestamp = true;

    // Enabled, not Default: Default emits colour only when stdout is a terminal, and a container
    // always has it redirected - so the deployed log would come out colourless. Enabled writes
    // ANSI unconditionally, which assumes a viewer that renders it; a viewer that doesn't will
    // show escape codes as literal text.
    options.ColorBehavior = LoggerColorBehavior.Enabled;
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

