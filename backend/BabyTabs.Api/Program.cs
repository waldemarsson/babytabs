using BabyTabs.Api.Extensions;

var builder = WebApplication.CreateBuilder(args);

// Cloud Run injects PORT; default to 8080 for local runs. Single port serves SPA + API.
var port = Environment.GetEnvironmentVariable("PORT") ?? "8080";
builder.WebHost.UseUrls($"http://0.0.0.0:{port}");

// Bound for future DB wiring (T5+). No DB calls yet.
var connectionString = builder.Configuration.GetConnectionString("Default");

builder.Services.AddApi();

var app = builder.Build();

app.UseDefaultFiles();
app.UseStaticFiles();

app.MapApi();

app.Run();
