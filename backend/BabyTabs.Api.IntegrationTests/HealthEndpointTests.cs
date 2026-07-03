namespace BabyTabs.Api.IntegrationTests;

using System.Net;

/// <summary>
/// Smoke tests for the SPA host + <c>/api/v1/health/*</c> seam.
/// </summary>
public class HealthEndpointTests : IClassFixture<AuthApiFactory>
{
    private readonly AuthApiFactory _factory;

    public HealthEndpointTests(AuthApiFactory factory) => _factory = factory;

    /// <summary>Liveness probe returns 200 with the expected status body.</summary>
    [Fact]
    public async Task LiveProbeReturnsOkStatus()
    {
        var client = _factory.CreateClient();

        var response = await client.GetAsync("/api/v1/health/live", TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var body = await response.Content.ReadAsStringAsync(TestContext.Current.CancellationToken);
        Assert.Equal("Healthy", body);
    }

    /// <summary>Readiness probe returns 200 once the database is reachable.</summary>
    [Fact]
    public async Task ReadyProbeReturnsOkStatus()
    {
        var client = _factory.CreateClient();

        var response = await client.GetAsync("/api/v1/health/ready", TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var body = await response.Content.ReadAsStringAsync(TestContext.Current.CancellationToken);
        Assert.Equal("Healthy", body);
    }

    /// <summary>Unknown API routes 404 instead of falling back to the SPA shell.</summary>
    [Fact]
    public async Task UnknownApiRouteReturns404()
    {
        var client = _factory.CreateClient();

        var response = await client.GetAsync("/api/unknown", TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.NotFound, response.StatusCode);
    }

    /// <summary>Non-API deep links fall back to the SPA's index.html.</summary>
    [Fact]
    public async Task DeepLinkFallsBackToSpaIndex()
    {
        var client = _factory.CreateClient();

        var response = await client.GetAsync("/x/y", TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        Assert.Equal("text/html", response.Content.Headers.ContentType?.MediaType);
    }
}
