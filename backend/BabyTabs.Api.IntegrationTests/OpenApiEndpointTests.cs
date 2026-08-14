namespace BabyTabs.Api.IntegrationTests;

using System.Net;
using System.Text.Json;

/// <summary>
/// Guards the OpenAPI document + Scalar UI seam. These endpoints have no other coverage, so a
/// break in the Microsoft.OpenApi / Microsoft.AspNetCore.OpenApi / Scalar stack — most likely
/// from a package upgrade — would otherwise ship silently.
/// </summary>
public class OpenApiEndpointTests : IClassFixture<AuthApiFactory>
{
    private readonly AuthApiFactory _factory;

    public OpenApiEndpointTests(AuthApiFactory factory) => _factory = factory;

    /// <summary>The generated OpenAPI document is served and describes the API surface.</summary>
    [Fact]
    public async Task OpenApiDocumentIsServed()
    {
        var client = _factory.CreateClient();

        var response = await client.GetAsync("/openapi/v1.json", TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);

        var body = await response.Content.ReadAsStringAsync(TestContext.Current.CancellationToken);
        using var document = JsonDocument.Parse(body);

        // Generation silently degrading to an empty document is the failure mode worth catching,
        // so assert on content rather than just the status code.
        Assert.True(document.RootElement.TryGetProperty("openapi", out _));
        Assert.NotEmpty(document.RootElement.GetProperty("paths").EnumerateObject());
    }

    /// <summary>The Scalar API reference UI is served.</summary>
    [Fact]
    public async Task ScalarUiIsServed()
    {
        var client = _factory.CreateClient();

        var response = await client.GetAsync("/scalar/v1", TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
    }
}
