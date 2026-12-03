namespace BabyTabs.Api.IntegrationTests;

using System.Net;
using System.Text.Json;

/// <summary>
/// Guards the OpenAPI document + Scalar UI seam, and holds the served document to the committed
/// client contract in <c>docs/openapi.json</c>. A break in the Microsoft.OpenApi /
/// Microsoft.AspNetCore.OpenApi / Scalar stack — most likely from a package upgrade — would
/// otherwise ship silently, and so would an API change the contract does not show.
/// </summary>
public class OpenApiEndpointTests : IClassFixture<AuthApiFactory>
{
    /// <summary>Set to <c>1</c> to rewrite the committed contract instead of comparing against it.</summary>
    private const string UpdateVariable = "BABYTABS_UPDATE_OPENAPI";

    private const string RegenerateCommand =
        $"cd backend && {UpdateVariable}=1 dotnet test BabyTabs.Api.IntegrationTests --filter FullyQualifiedName~OpenApiEndpointTests";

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

    /// <summary>
    /// The served document matches <c>docs/openapi.json</c> byte for byte (line endings aside), so
    /// any change to the API surface shows up in review as a diff of the contract.
    /// </summary>
    [Fact]
    public async Task OpenApiDocument_Should_MatchCommittedContract()
    {
        var client = _factory.CreateClient();

        var served = Normalize(await client.GetStringAsync("/openapi/v1.json", TestContext.Current.CancellationToken));
        var contractPath = Path.Combine(FindRepositoryRoot(), "docs", "openapi.json");

        if (Environment.GetEnvironmentVariable(UpdateVariable) == "1")
        {
            await File.WriteAllTextAsync(contractPath, served, TestContext.Current.CancellationToken);
            return;
        }

        Assert.True(File.Exists(contractPath), $"{contractPath} is missing. Generate it with: {RegenerateCommand}");
        var committed = Normalize(await File.ReadAllTextAsync(contractPath, TestContext.Current.CancellationToken));

        Assert.True(
            string.Equals(committed, served, StringComparison.Ordinal),
            $"docs/openapi.json does not match the document the API serves. If the API change is intended, regenerate it with: {RegenerateCommand}");
    }

    private static string Normalize(string json) => json.ReplaceLineEndings("\n").TrimEnd() + "\n";

    // The test runs from backend/<project>/bin/...; the contract lives beside backend/, in docs/.
    private static string FindRepositoryRoot()
    {
        for (var directory = new DirectoryInfo(AppContext.BaseDirectory); directory is not null; directory = directory.Parent)
        {
            if (File.Exists(Path.Combine(directory.FullName, "backend", "BabyTabs.slnx")))
            {
                return directory.FullName;
            }
        }

        throw new InvalidOperationException($"No repository root (containing backend/BabyTabs.slnx) above {AppContext.BaseDirectory}.");
    }
}
