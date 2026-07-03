using BabyTabs.Api.Extensions;
using BabyTabs.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Scalar.AspNetCore;

var builder = WebApplication.CreateBuilder(args);

// Cloud Run injects PORT; default to 8080 for local runs. Single port serves SPA + API.
var port = Environment.GetEnvironmentVariable("PORT") ?? "8080";
builder.WebHost.UseUrls($"http://0.0.0.0:{port}");

builder.Services.AddApi(builder.Configuration, builder.Environment);

var app = builder.Build();

// Honour the Cloud Run TLS edge (X-Forwarded-Proto) before anything inspects the scheme.
app.UseForwardedHeaders();

// Single prod environment, no staging: applying migrations on startup is the simplest correct
// choice (no separate migration step/pipeline to keep in sync).
using (var scope = app.Services.CreateScope())
{
    var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
    db.Database.Migrate();
}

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

