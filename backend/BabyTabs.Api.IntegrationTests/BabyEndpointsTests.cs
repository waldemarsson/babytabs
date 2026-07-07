namespace BabyTabs.Api.IntegrationTests;

using System.Net;
using System.Net.Http.Json;
using BabyTabs.Api.Auth;
using BabyTabs.Api.Babies;
using BabyTabs.Domain.Households;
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
        var problem = await response.Content.ReadFromJsonAsync<ValidationProblemDetails>(TestContext.Current.CancellationToken);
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
        var createdBaby = await create.Content.ReadFromJsonAsync<BabyResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.Equal(AvatarColor.Sage, createdBaby!.AvatarColor);

        var get = await client.GetAsync($"/api/v1/babies/{createdBaby.Id}", TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.OK, get.StatusCode);
        var fetchedBaby = await get.Content.ReadFromJsonAsync<BabyResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.Equal(AvatarColor.Sage, fetchedBaby!.AvatarColor);
    }

    [Fact]
    public async Task GetBaby_Should_ReturnNotFound_ForUnknownId()
    {
        var client = await SignInWithHouseholdAsync();

        var response = await client.GetAsync($"/api/v1/babies/{Guid.NewGuid()}", TestContext.Current.CancellationToken);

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
        var baby = await createBaby.Content.ReadFromJsonAsync<BabyResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);

        var outsider = await SignInWithHouseholdAsync();
        var response = await outsider.GetAsync($"/api/v1/babies/{baby!.Id}", TestContext.Current.CancellationToken);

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
        }, TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
    }

    [Fact]
    public async Task PatchBaby_Should_UpdateAllFields()
    {
        var client = await SignInWithHouseholdAsync();
        var create = await PostWithCsrfAsync(client, "/api/v1/babies", new
        {
            name = "Elsa",
            birthDate = "2026-06-14",
            avatarColor = "sage"
        });
        var baby = await create.Content.ReadFromJsonAsync<BabyResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);

        var patch = await PatchWithCsrfAsync(client, $"/api/v1/babies/{baby!.Id}", new
        {
            name = "Elsa Updated",
            birthDate = "2026-07-01",
            avatarColor = "peach"
        });

        Assert.Equal(HttpStatusCode.OK, patch.StatusCode);
        var updated = await patch.Content.ReadFromJsonAsync<BabyResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.Equal("Elsa Updated", updated!.Name);
        Assert.Equal(new DateOnly(2026, 7, 1), updated.BirthDate);
        Assert.Equal(AvatarColor.Peach, updated.AvatarColor);
    }

    [Fact]
    public async Task PatchBaby_Should_ReturnForbidden_ForOtherHousehold()
    {
        var owner = await SignInWithHouseholdAsync();
        var create = await PostWithCsrfAsync(owner, "/api/v1/babies", new
        {
            name = "Elsa",
            birthDate = "2026-06-14",
            avatarColor = "sage"
        });
        var baby = await create.Content.ReadFromJsonAsync<BabyResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);

        var outsider = await SignInWithHouseholdAsync();
        var patch = await PatchWithCsrfAsync(outsider, $"/api/v1/babies/{baby!.Id}", new
        {
            name = "Elsa",
            birthDate = "2026-06-14",
            avatarColor = "sage"
        });

        Assert.Equal(HttpStatusCode.Forbidden, patch.StatusCode);
    }

    [Fact]
    public async Task PatchBaby_Should_ReturnNotFound_ForUnknownId()
    {
        var client = await SignInWithHouseholdAsync();

        var patch = await PatchWithCsrfAsync(client, $"/api/v1/babies/{Guid.NewGuid()}", new
        {
            name = "Elsa",
            birthDate = "2026-06-14",
            avatarColor = "sage"
        });

        Assert.Equal(HttpStatusCode.NotFound, patch.StatusCode);
    }

    [Fact]
    public async Task DeleteBaby_Should_RemoveBaby_AndThenGetReturnsNotFound()
    {
        var client = await SignInWithHouseholdAsync();
        var create = await PostWithCsrfAsync(client, "/api/v1/babies", new
        {
            name = "Elsa",
            birthDate = "2026-06-14",
            avatarColor = "sage"
        });
        var baby = await create.Content.ReadFromJsonAsync<BabyResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);

        var delete = await DeleteWithCsrfAsync(client, $"/api/v1/babies/{baby!.Id}");
        Assert.Equal(HttpStatusCode.OK, delete.StatusCode);

        var get = await client.GetAsync($"/api/v1/babies/{baby.Id}", TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.NotFound, get.StatusCode);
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

    private static async Task<HttpResponseMessage> PatchWithCsrfAsync(
        HttpClient client,
        string path,
        object body)
    {
        var antiforgery = await client.GetFromJsonAsync<AntiforgeryTokenResponse>("/api/v1/auth/antiforgery");
        using var request = new HttpRequestMessage(HttpMethod.Patch, path)
        {
            Content = JsonContent.Create(body)
        };
        request.Headers.Add("X-CSRF-TOKEN", antiforgery!.Token);
        return await client.SendAsync(request);
    }

    private static async Task<HttpResponseMessage> DeleteWithCsrfAsync(HttpClient client, string path)
    {
        var antiforgery = await client.GetFromJsonAsync<AntiforgeryTokenResponse>("/api/v1/auth/antiforgery");
        using var request = new HttpRequestMessage(HttpMethod.Delete, path);
        request.Headers.Add("X-CSRF-TOKEN", antiforgery!.Token);
        return await client.SendAsync(request);
    }
}
