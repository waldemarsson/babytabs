namespace BabyTabs.Api.IntegrationTests;

using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using BabyTabs.Api.Auth;
using Microsoft.AspNetCore.Mvc;

/// <summary>HTTP integration tests for <c>/api/v1/babies/*</c> endpoints.</summary>
public class BabyEndpointsTests : IClassFixture<AuthApiFactory>
{
    private readonly AuthApiFactory _factory;

    public BabyEndpointsTests(AuthApiFactory factory) => _factory = factory;

    [Fact]
    public async Task PostBabies_Should_ReturnConflict_WhenCallerHasNoHousehold()
    {
        var client = await SignInAsync();

        var response = await PostWithCsrfAsync(client, "/api/v1/babies", new
        {
            name = "Elsa",
            birthDate = "2026-06-14",
            avatarColor = "sage"
        });

        Assert.Equal(HttpStatusCode.Conflict, response.StatusCode);
    }

    [Fact]
    public async Task PostBabies_Should_ReturnValidationProblem_WhenNameIsEmpty()
    {
        var client = await SignInWithHouseholdAsync();

        var response = await PostWithCsrfAsync(client, "/api/v1/babies", new
        {
            name = "   ",
            birthDate = "2026-06-14",
            avatarColor = "sage"
        });

        Assert.Equal(HttpStatusCode.UnprocessableEntity, response.StatusCode);
        var problem = await response.Content.ReadFromJsonAsync<ValidationProblemDetails>();
        Assert.True(problem!.Errors.ContainsKey("name"));
    }

    [Fact]
    public async Task BabyEndpoints_Should_RoundTripAvatarColorAsLowercase()
    {
        var client = await SignInWithHouseholdAsync();

        var create = await PostWithCsrfAsync(client, "/api/v1/babies", new
        {
            name = "Elsa",
            birthDate = "2026-06-14",
            avatarColor = "sage"
        });
        Assert.Equal(HttpStatusCode.OK, create.StatusCode);
        var createBody = await create.Content.ReadAsStringAsync();
        using var createJson = JsonDocument.Parse(createBody);
        Assert.Equal("sage", createJson.RootElement.GetProperty("avatarColor").GetString());
        var createdBabyId = createJson.RootElement.GetProperty("id").GetGuid();

        var get = await client.GetAsync($"/api/v1/babies/{createdBabyId}");
        Assert.Equal(HttpStatusCode.OK, get.StatusCode);
        var getBody = await get.Content.ReadAsStringAsync();
        using var getJson = JsonDocument.Parse(getBody);
        Assert.Equal("sage", getJson.RootElement.GetProperty("avatarColor").GetString());
    }

    [Fact]
    public async Task GetBaby_Should_ReturnNotFound_ForUnknownId()
    {
        var client = await SignInWithHouseholdAsync();

        var response = await client.GetAsync($"/api/v1/babies/{Guid.NewGuid()}");

        Assert.Equal(HttpStatusCode.NotFound, response.StatusCode);
    }

    [Fact]
    public async Task GetBaby_Should_ReturnForbidden_WhenCallerIsDifferentHousehold()
    {
        var owner = await SignInWithHouseholdAsync();
        var createBaby = await PostWithCsrfAsync(owner, "/api/v1/babies", new
        {
            name = "Elsa",
            birthDate = "2026-06-14",
            avatarColor = "sage"
        });
        var baby = await createBaby.Content.ReadFromJsonAsync<BabyResponseBody>();

        var outsider = await SignInWithHouseholdAsync();
        var response = await outsider.GetAsync($"/api/v1/babies/{baby!.Id}");

        Assert.Equal(HttpStatusCode.Forbidden, response.StatusCode);
    }

    [Fact]
    public async Task PostBabies_Should_RequireAntiforgeryToken()
    {
        var client = await SignInWithHouseholdAsync();

        var response = await client.PostAsJsonAsync("/api/v1/babies", new
        {
            name = "Elsa",
            birthDate = "2026-06-14",
            avatarColor = "sage"
        });

        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
    }

    private async Task<HttpClient> SignInAsync()
    {
        var email = $"baby-endpoint-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        var requestLink = await client.PostAsJsonAsync("/api/v1/auth/request-link", new RequestLinkRequest(email));
        var token = (await requestLink.Content.ReadFromJsonAsync<RequestLinkResponse>())!.Token;
        var verify = await client.PostAsJsonAsync("/api/v1/auth/verify", new VerifyRequest(token));
        Assert.Equal(HttpStatusCode.OK, verify.StatusCode);
        return client;
    }

    private async Task<HttpClient> SignInWithHouseholdAsync()
    {
        var client = await SignInAsync();
        var createHousehold = await PostWithCsrfAsync(client, "/api/v1/households", new { });
        Assert.Equal(HttpStatusCode.OK, createHousehold.StatusCode);
        return client;
    }

    private static async Task<HttpResponseMessage> PostWithCsrfAsync(
        HttpClient client,
        string path,
        object body)
    {
        var antiforgery = await client.GetFromJsonAsync<AntiforgeryTokenResponse>("/api/v1/auth/antiforgery");
        using var request = new HttpRequestMessage(HttpMethod.Post, path)
        {
            Content = JsonContent.Create(body)
        };
        request.Headers.Add("X-CSRF-TOKEN", antiforgery!.Token);
        return await client.SendAsync(request);
    }

    private sealed record BabyResponseBody(Guid Id, string Name, string BirthDate, string AvatarColor);
}
