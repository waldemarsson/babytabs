using BabyTabs.Api.Extensions;
using BabyTabs.Domain.Common;
using BabyTabs.Infrastructure.Extensions;
using Scalar.AspNetCore;

// Every calendar day in the app is a Stockholm day, so a host without a timezone database must
// fail here rather than silently resolving days some other way on the first request.
AppTimeZone.EnsureAvailable();

var builder = WebApplication.CreateBuilder(args);

// PORT is honoured if the container sets it; default to 8080 otherwise. Single port serves
// SPA + API.
var port = Environment.GetEnvironmentVariable("PORT") ?? "8080";
builder.WebHost.UseUrls($"http://0.0.0.0:{port}");

// Outside dev, emit structured JSON so a log collector keeps each event - including exceptions -
// as one entry instead of fragmenting multi-line text across entries. Keep the readable console
// formatter locally.
if (!builder.Environment.IsDevelopment())
{
    _ = builder.Logging.AddJsonConsole();
}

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

