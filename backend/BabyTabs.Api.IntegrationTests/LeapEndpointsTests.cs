namespace BabyTabs.Api.IntegrationTests;

using System.Net;
using System.Net.Http.Json;
using BabyTabs.Api.Auth;
using BabyTabs.Api.Babies;
using BabyTabs.Api.Households;
using BabyTabs.Api.Leaps;
using BabyTabs.Domain.Leaps;
using Microsoft.AspNetCore.Mvc;

/// <summary>HTTP integration tests for <c>/api/v1/babies/{babyId}/leaps</c>.</summary>
public class LeapEndpointsTests : IClassFixture<AuthApiFactory>
{
    private readonly AuthApiFactory _factory;

    public LeapEndpointsTests(AuthApiFactory factory) => _factory = factory;

    /// <summary>A baby with no marks reports none — every leap's status is then derived from age
    /// on the client, which is the normal state for most of the catalogue most of the time.</summary>
    [Fact]
    public async Task GetLeaps_Should_ReturnNoMarks_When_NoneRecorded()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var marks = await client.GetFromJsonAsync<LeapMarksResponse>(
            $"/api/v1/babies/{babyId}/leaps",
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);

        Assert.Empty(marks!.Marks);
    }

    /// <summary>Setting a mark persists it, and attributes it to the member who set it — which is
    /// what makes the overview readable in a two-caregiver household.</summary>
    [Fact]
    public async Task PutLeap_Should_PersistMark_And_AttributeIt()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        // A signed-in user has no display name until onboarding sets one, and an unnamed marker
        // would make the attribution assertion below vacuous.
        var named = await PatchWithCsrfAsync(client, "/api/v1/auth/me", new { name = "Ada", language = "en" });
        Assert.Equal(HttpStatusCode.OK, named.StatusCode);

        var set = await PutWithCsrfAsync(client, $"/api/v1/babies/{babyId}/leaps/5", new { mark = "inProgress" });
        Assert.Equal(HttpStatusCode.OK, set.StatusCode);

        // Read back through a fresh GET, so this covers persistence rather than echo.
        var marks = await client.GetFromJsonAsync<LeapMarksResponse>(
            $"/api/v1/babies/{babyId}/leaps",
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);

        var mark = Assert.Single(marks!.Marks);
        Assert.Equal(5, mark.LeapNumber);
        Assert.Equal(LeapMark.InProgress, mark.Mark);
        Assert.Equal("Ada", mark.MarkedByName);
    }

    /// <summary>Re-marking replaces the row rather than adding a second one — the unique index
    /// forbids a duplicate, so a service that appended would fail here rather than silently.</summary>
    [Fact]
    public async Task PutLeap_Should_ReplaceMark_When_AlreadyMarked()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        _ = await PutWithCsrfAsync(client, $"/api/v1/babies/{babyId}/leaps/5", new { mark = "inProgress" });
        var second = await PutWithCsrfAsync(client, $"/api/v1/babies/{babyId}/leaps/5", new { mark = "completed" });
        Assert.Equal(HttpStatusCode.OK, second.StatusCode);

        var marks = await client.GetFromJsonAsync<LeapMarksResponse>(
            $"/api/v1/babies/{babyId}/leaps",
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);

        var mark = Assert.Single(marks!.Marks);
        Assert.Equal(LeapMark.Completed, mark.Mark);
    }

    /// <summary>Clearing returns the leap to its age-derived status, and is idempotent: clearing a
    /// leap that carries no mark is not an error, so a double-tap on the overview is harmless.</summary>
    [Fact]
    public async Task DeleteLeap_Should_ClearMark_And_BeIdempotent()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        _ = await PutWithCsrfAsync(client, $"/api/v1/babies/{babyId}/leaps/5", new { mark = "completed" });

        var first = await DeleteWithCsrfAsync(client, $"/api/v1/babies/{babyId}/leaps/5");
        var second = await DeleteWithCsrfAsync(client, $"/api/v1/babies/{babyId}/leaps/5");

        Assert.Equal(HttpStatusCode.NoContent, first.StatusCode);
        Assert.Equal(HttpStatusCode.NoContent, second.StatusCode);

        var marks = await client.GetFromJsonAsync<LeapMarksResponse>(
            $"/api/v1/babies/{babyId}/leaps",
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);
        Assert.Empty(marks!.Marks);
    }

    /// <summary>The catalogue has ten leaps; anything outside that is a client bug, not data.</summary>
    [Theory]
    [InlineData(0)]
    [InlineData(11)]
    public async Task PutLeap_Should_ReturnValidationProblem_When_LeapNumberIsOutsideCatalogue(int leapNumber)
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var response = await PutWithCsrfAsync(
            client,
            $"/api/v1/babies/{babyId}/leaps/{leapNumber}",
            new { mark = "inProgress" });

        Assert.Equal(HttpStatusCode.UnprocessableEntity, response.StatusCode);
        var problem = await response.Content.ReadFromJsonAsync<ValidationProblemDetails>(TestContext.Current.CancellationToken);
        Assert.True(problem!.Errors.ContainsKey("leapNumber"));
    }

    /// <summary>Another household's baby is not found rather than forbidden — the same shape the
    /// baby endpoints use, so an id cannot be probed for existence.</summary>
    [Fact]
    public async Task PutLeap_Should_ReturnNotFound_When_BabyBelongsToAnotherHousehold()
    {
        var (_, babyId) = await SignInWithBabyAsync();
        var outsider = await SignInWithHouseholdAsync();

        var response = await PutWithCsrfAsync(
            outsider,
            $"/api/v1/babies/{babyId}/leaps/5",
            new { mark = "inProgress" });

        Assert.Equal(HttpStatusCode.NotFound, response.StatusCode);
    }

    /// <summary>A mark set by one caregiver is visible to the other — the whole reason marks live
    /// on the server rather than in the browser.</summary>
    [Fact]
    public async Task GetLeaps_Should_ShowMark_When_SetByAnotherHouseholdMember()
    {
        var (owner, babyId) = await SignInWithBabyAsync();
        var household = await owner.GetFromJsonAsync<HouseholdResponse>(
            "/api/v1/households/current",
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);

        var partner = await SignInAsync();
        var joined = await PostWithCsrfAsync(partner, "/api/v1/households/join", new { code = household!.InviteCode });
        Assert.Equal(HttpStatusCode.OK, joined.StatusCode);

        _ = await PutWithCsrfAsync(owner, $"/api/v1/babies/{babyId}/leaps/6", new { mark = "inProgress" });

        var seenByPartner = await partner.GetFromJsonAsync<LeapMarksResponse>(
            $"/api/v1/babies/{babyId}/leaps",
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);

        var mark = Assert.Single(seenByPartner!.Marks);
        Assert.Equal(6, mark.LeapNumber);
        Assert.Equal(LeapMark.InProgress, mark.Mark);
    }

    /// <summary>
    /// The enum converter also accepts integers, so a number outside <see cref="LeapMark"/> must be
    /// refused rather than stored as a mark no client can display.
    /// </summary>
    [Fact]
    public async Task PutMark_Should_Return422_When_MarkIsNotADefinedValue()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var response = await PutWithCsrfAsync(client, $"/api/v1/babies/{babyId}/leaps/2", new { mark = 99 });

        Assert.Equal(HttpStatusCode.UnprocessableEntity, response.StatusCode);
        var problem = await response.Content.ReadFromJsonAsync<ValidationProblemDetails>(TestContext.Current.CancellationToken);
        Assert.True(problem!.Errors.ContainsKey("mark"));
    }

    /// <summary>
    /// Two caregivers (or one double-tap) marking the same unmarked leap at once both succeed: the
    /// loser of the insert race updates the winner's row instead of failing on the unique index.
    /// </summary>
    [Fact]
    public async Task PutMark_Should_SucceedForEveryRequest_When_TheSameLeapIsMarkedConcurrently()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var responses = await Task.WhenAll(Enumerable.Range(0, 8).Select(_ =>
            PutWithCsrfAsync(client, $"/api/v1/babies/{babyId}/leaps/3", new { mark = "inProgress" })));

        Assert.All(responses, response => Assert.Equal(HttpStatusCode.OK, response.StatusCode));
        var marks = await client.GetFromJsonAsync<LeapMarksResponse>(
            $"/api/v1/babies/{babyId}/leaps",
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);
        _ = Assert.Single(marks!.Marks);
    }

    /// <summary>
    /// A mark is stamped with the app's clock (the injected <see cref="TimeProvider"/>), on first
    /// mark and on re-mark alike, so it agrees with every other server-set instant.
    /// </summary>
    [Fact]
    public async Task PutMark_Should_StampMarkedAtFromTheAppClock()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        foreach (var mark in new[] { "inProgress", "completed" })
        {
            _factory.TimeProvider.Advance(TimeSpan.FromDays(3));
            var response = await PutWithCsrfAsync(client, $"/api/v1/babies/{babyId}/leaps/4", new { mark });
            Assert.Equal(HttpStatusCode.OK, response.StatusCode);
            var stored = await response.Content.ReadFromJsonAsync<LeapMarkResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);

            Assert.Equal(_factory.TimeProvider.GetUtcNow(), stored!.MarkedAt, TimeSpan.FromMilliseconds(1));
        }
    }

    private async Task<HttpClient> SignInAsync()
    {
        var client = _factory.CreateClient();
        var email = $"leaps-{Guid.NewGuid()}@example.com";
        var verify = await client.SignInAsync(_factory, email);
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

    private async Task<(HttpClient Client, Guid BabyId)> SignInWithBabyAsync()
    {
        var client = await SignInWithHouseholdAsync();
        var create = await PostWithCsrfAsync(client, "/api/v1/babies", new
        {
            name = "Elsa",
            birthDate = "2026-06-14",
            avatarColor = "sage"
        });
        Assert.Equal(HttpStatusCode.OK, create.StatusCode);
        var baby = await create.Content.ReadFromJsonAsync<BabyResponse>(
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);
        return (client, baby!.Id);
    }

    private static async Task<HttpResponseMessage> SendWithCsrfAsync(
        HttpClient client,
        HttpMethod method,
        string path,
        object? body)
    {
        var antiforgery = await client.GetFromJsonAsync<AntiforgeryTokenResponse>("/api/v1/auth/antiforgery");
        using var request = new HttpRequestMessage(method, path);
        if (body is not null)
        {
            request.Content = JsonContent.Create(body);
        }

        request.Headers.Add("X-CSRF-TOKEN", antiforgery!.Token);
        return await client.SendAsync(request);
    }

    private static Task<HttpResponseMessage> PostWithCsrfAsync(HttpClient client, string path, object body) =>
        SendWithCsrfAsync(client, HttpMethod.Post, path, body);

    private static Task<HttpResponseMessage> PutWithCsrfAsync(HttpClient client, string path, object body) =>
        SendWithCsrfAsync(client, HttpMethod.Put, path, body);

    private static Task<HttpResponseMessage> PatchWithCsrfAsync(HttpClient client, string path, object body) =>
        SendWithCsrfAsync(client, HttpMethod.Patch, path, body);

    private static Task<HttpResponseMessage> DeleteWithCsrfAsync(HttpClient client, string path) =>
        SendWithCsrfAsync(client, HttpMethod.Delete, path, body: null);
}
