var builder = WebApplication.CreateBuilder(args);

// Cloud Run injects PORT; default to 8080 for local runs. Single port serves SPA + API.
var port = Environment.GetEnvironmentVariable("PORT") ?? "8080";
builder.WebHost.UseUrls($"http://0.0.0.0:{port}");

// Bound for future DB wiring (T5+). No DB calls yet.
var connectionString = builder.Configuration.GetConnectionString("Default");

var app = builder.Build();

app.UseDefaultFiles();
app.UseStaticFiles();

app.MapGet("/api/health", () => Results.Ok(new { status = "ok" }));

// Anything under /api/* that wasn't matched above is a real 404, not a SPA route.
// Everything else falls through to the SPA's index.html (client-side routing).
app.MapFallback(async context =>
{
    if (context.Request.Path.StartsWithSegments("/api"))
    {
        context.Response.StatusCode = StatusCodes.Status404NotFound;
        return;
    }

    var webRoot = string.IsNullOrEmpty(app.Environment.WebRootPath)
        ? Path.Combine(AppContext.BaseDirectory, "wwwroot")
        : app.Environment.WebRootPath;
    var indexPath = Path.Combine(webRoot, "index.html");
    context.Response.ContentType = "text/html";
    await context.Response.SendFileAsync(indexPath);
});

app.Run();
