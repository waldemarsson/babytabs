using BabyTabs.Api.Auth;
using BabyTabs.Api.Extensions;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);

// Cloud Run injects PORT; default to 8080 for local runs. Single port serves SPA + API.
var port = Environment.GetEnvironmentVariable("PORT") ?? "8080";
builder.WebHost.UseUrls($"http://0.0.0.0:{port}");

builder.Services.AddApi();

var app = builder.Build();

// Single prod environment, no staging: applying migrations on startup is the simplest correct
// choice (no separate migration step/pipeline to keep in sync).
using (var scope = app.Services.CreateScope())
{
    var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
    db.Database.Migrate();
}

app.UseDefaultFiles();
app.UseStaticFiles();

app.UseAuthentication();
app.UseAuthorization();

app.MapApi();

app.Run();
