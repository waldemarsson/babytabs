namespace BabyTabs.Api.Tests;

using System.Net;
using Microsoft.AspNetCore.Mvc.Testing;

/// <summary>
/// Smoke tests for the SPA host + <c>/api/health</c> seam.
/// </summary>
public class HealthEndpointTests : IClassFixture<WebApplicationFactory<Program>>
{
    private readonly WebApplicationFactory<Program> _factory;

    public HealthEndpointTests(WebApplicationFactory<Program> factory) => _factory = factory;

    /// <summary>Health endpoint returns 200 with the expected status body.</summary>
    [Fact]
    public async Task HealthReturnsOkStatus()
    {
        var client = _factory.CreateClient();

        var response = await client.GetAsync("/api/health");

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var body = await response.Content.ReadAsStringAsync();
        Assert.Contains("\"status\":\"ok\"", body);
    }

    /// <summary>Unknown API routes 404 instead of falling back to the SPA shell.</summary>
    [Fact]
    public async Task UnknownApiRouteReturns404()
    {
        var client = _factory.CreateClient();

        var response = await client.GetAsync("/api/unknown");

        Assert.Equal(HttpStatusCode.NotFound, response.StatusCode);
    }

    /// <summary>Non-API deep links fall back to the SPA's index.html.</summary>
    [Fact]
    public async Task DeepLinkFallsBackToSpaIndex()
    {
        var client = _factory.CreateClient();

        var response = await client.GetAsync("/x/y");

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        Assert.Equal("text/html", response.Content.Headers.ContentType?.MediaType);
    }
}
