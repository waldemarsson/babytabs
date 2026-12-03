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

    /// <summary>The optional due date round-trips. It exists only so the development-leap timeline
    /// can be measured from the right origin — a baby born early reaches each leap later than the
    /// birth date alone would predict.</summary>
    [Fact]
    public async Task PostBabies_Should_PersistDueDate_When_Supplied()
    {
        var client = await SignInWithHouseholdAsync();

        var create = await PostWithCsrfAsync(client, "/api/v1/babies", new
        {
            name = "Elsa",
            birthDate = "2026-06-14",
            dueDate = "2026-07-10",
            avatarColor = "sage"
        });

        Assert.Equal(HttpStatusCode.OK, create.StatusCode);
        var created = await create.Content.ReadFromJsonAsync<BabyResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.Equal(new DateOnly(2026, 7, 10), created!.DueDate);

        // Read back through a fresh request, so this covers persistence rather than echo.
        var reread = await client.GetFromJsonAsync<BabyResponse>(
            $"/api/v1/babies/{created.Id}",
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);
        Assert.Equal(new DateOnly(2026, 7, 10), reread!.DueDate);
    }

    /// <summary>Omitting the field leaves it null — the normal state for every baby created before
    /// this feature, and for anyone who does not remember the date.</summary>
    [Fact]
    public async Task PostBabies_Should_LeaveDueDateNull_When_Omitted()
    {
        var client = await SignInWithHouseholdAsync();

        var create = await PostWithCsrfAsync(client, "/api/v1/babies", new
        {
            name = "Elsa",
            birthDate = "2026-06-14",
            avatarColor = "sage"
        });

        Assert.Equal(HttpStatusCode.OK, create.StatusCode);
        var created = await create.Content.ReadFromJsonAsync<BabyResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.Null(created!.DueDate);
    }

    /// <summary>A whole-profile replace, like <c>PATCH /auth/me</c>: sending null clears a due date
    /// rather than leaving the stored one alone.</summary>
    [Fact]
    public async Task PatchBabies_Should_ClearDueDate_When_SentAsNull()
    {
        var client = await SignInWithHouseholdAsync();
        var create = await PostWithCsrfAsync(client, "/api/v1/babies", new
        {
            name = "Elsa",
            birthDate = "2026-06-14",
            dueDate = "2026-07-10",
            avatarColor = "sage"
        });
        var created = await create.Content.ReadFromJsonAsync<BabyResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);

        var patch = await PatchWithCsrfAsync(client, $"/api/v1/babies/{created!.Id}", new
        {
            name = "Elsa",
            birthDate = "2026-06-14",
            dueDate = (string?)null,
            avatarColor = "sage"
        });

        Assert.Equal(HttpStatusCode.OK, patch.StatusCode);
        var updated = await patch.Content.ReadFromJsonAsync<BabyResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.Null(updated!.DueDate);
    }

    /// <summary>A due date months from the birth date is a mistyped year, not an obstetric history.
    /// Rejected in both directions, and field-scoped so the message actually reaches the caregiver
    /// rather than surfacing as the bare status title.</summary>
    [Theory]
    [InlineData("2026-01-01")]
    [InlineData("2026-12-01")]
    public async Task PostBabies_Should_ReturnValidationProblem_When_DueDateIsFarFromBirthDate(string dueDate)
    {
        var client = await SignInWithHouseholdAsync();

        var response = await PostWithCsrfAsync(client, "/api/v1/babies", new
        {
            name = "Elsa",
            birthDate = "2026-06-14",
            dueDate,
            avatarColor = "sage"
        });

        Assert.Equal(HttpStatusCode.UnprocessableEntity, response.StatusCode);
        var problem = await response.Content.ReadFromJsonAsync<ValidationProblemDetails>(TestContext.Current.CancellationToken);
        Assert.True(problem!.Errors.ContainsKey("dueDate"));
    }

    /// <summary>A due date before the birth date is accepted: a baby born after its due date is
    /// ordinary, and the leap timeline then simply runs from the earlier origin.</summary>
    [Fact]
    public async Task PostBabies_Should_AcceptDueDate_When_BeforeBirthDate()
    {
        var client = await SignInWithHouseholdAsync();

        var response = await PostWithCsrfAsync(client, "/api/v1/babies", new
        {
            name = "Elsa",
            birthDate = "2026-06-14",
            dueDate = "2026-06-01",
            avatarColor = "sage"
        });

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var created = await response.Content.ReadFromJsonAsync<BabyResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.Equal(new DateOnly(2026, 6, 1), created!.DueDate);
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
        var verify = await client.SignInAsync(_factory, email);
        Assert.Equal(HttpStatusCode.OK, verify.StatusCode);
        return client;
    }

    /// <summary>
    /// The enum converter also accepts integers, so a number outside <see cref="AvatarColor"/> must
    /// be refused on create and on update rather than stored.
    /// </summary>
    [Theory]
    [InlineData(false)]
    [InlineData(true)]
    public async Task SaveBaby_Should_Return422_When_AvatarColorIsNotADefinedValue(bool update)
    {
        var client = await SignInWithHouseholdAsync();
        var body = new { name = "Elsa", birthDate = "2026-06-14", avatarColor = 42 };
        HttpResponseMessage response;
        if (update)
        {
            var created = await PostWithCsrfAsync(client, "/api/v1/babies", new { name = "Elsa", birthDate = "2026-06-14", avatarColor = "sage" });
            var baby = await created.Content.ReadFromJsonAsync<BabyResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
            response = await PatchWithCsrfAsync(client, $"/api/v1/babies/{baby!.Id}", body);
        }
        else
        {
            response = await PostWithCsrfAsync(client, "/api/v1/babies", body);
        }

        Assert.Equal(HttpStatusCode.UnprocessableEntity, response.StatusCode);
        var problem = await response.Content.ReadFromJsonAsync<ValidationProblemDetails>(TestContext.Current.CancellationToken);
        Assert.True(problem!.Errors.ContainsKey("avatarColor"));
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
