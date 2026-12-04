namespace BabyTabs.Api.IntegrationTests;

using System.Net;
using System.Net.Http.Json;
using BabyTabs.Api.Auth;
using BabyTabs.Api.Households;
using Microsoft.AspNetCore.Mvc;

/// <summary>HTTP integration tests for <c>/api/v1/households/*</c> endpoints.</summary>
public class HouseholdEndpointsTests : IClassFixture<AuthApiFactory>
{
    private readonly AuthApiFactory _factory;

    public HouseholdEndpointsTests(AuthApiFactory factory) => _factory = factory;

    [Fact]
    public async Task HouseholdFlow_Should_CreateJoinAndReturnSharedSnapshot()
    {
        var clientA = await SignInAsync();
        var created = await PostWithCsrfAsync(clientA, "/api/v1/households", body: new { });
        Assert.Equal(HttpStatusCode.OK, created.StatusCode);
        var householdA = await created.Content.ReadFromJsonAsync<HouseholdResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);

        var addBaby = await PostWithCsrfAsync(clientA, "/api/v1/babies", new
        {
            name = "Elsa",
            birthDate = "2026-06-14",
            avatarColor = "sage"
        });
        Assert.Equal(HttpStatusCode.OK, addBaby.StatusCode);

        var currentA = await clientA.GetAsync("/api/v1/households/current", TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.OK, currentA.StatusCode);
        var currentAHousehold = await currentA.Content.ReadFromJsonAsync<HouseholdResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        var baby = Assert.Single(currentAHousehold!.Babies);

        var clientB = await SignInAsync();
        var join = await PostWithCsrfAsync(clientB, "/api/v1/households/join", new { code = householdA!.InviteCode });
        Assert.Equal(HttpStatusCode.OK, join.StatusCode);
        var joinedHousehold = await join.Content.ReadFromJsonAsync<HouseholdResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);

        var currentB = await clientB.GetAsync("/api/v1/households/current", TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.OK, currentB.StatusCode);
        var currentBHousehold = await currentB.Content.ReadFromJsonAsync<HouseholdResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);

        Assert.Equal(householdA.Id, joinedHousehold!.Id);
        Assert.Equal(householdA.Id, currentBHousehold!.Id);
        Assert.Equal(2, currentBHousehold.Members.Count);
        Assert.Contains(currentBHousehold.Members, member => member.IsAdmin);
        Assert.Contains(currentBHousehold.Members, member => !member.IsAdmin);
        Assert.Contains(currentBHousehold.Babies, existing => existing.Id == baby.Id);
    }

    [Fact]
    public async Task PostHouseholds_Should_ReturnConflict_WhenUserAlreadyHasOne()
    {
        var client = await SignInAsync();
        var first = await PostWithCsrfAsync(client, "/api/v1/households", body: new { });
        var second = await PostWithCsrfAsync(client, "/api/v1/households", body: new { });

        Assert.Equal(HttpStatusCode.OK, first.StatusCode);
        Assert.Equal(HttpStatusCode.Conflict, second.StatusCode);
    }

    [Fact]
    public async Task GetCurrent_Should_ReturnNotFound_WhenNoHousehold()
    {
        var client = await SignInAsync();

        var response = await client.GetAsync("/api/v1/households/current", TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.NotFound, response.StatusCode);
    }

    [Fact]
    public async Task Join_Should_ReturnNotFound_ForUnknownCode()
    {
        var client = await SignInAsync();

        var response = await PostWithCsrfAsync(client, "/api/v1/households/join", new { code = "NOPE-NOPE" });

        Assert.Equal(HttpStatusCode.NotFound, response.StatusCode);
    }

    [Fact]
    public async Task Join_Should_ReturnConflict_WhenCallerAlreadyHasHousehold()
    {
        var inviter = await SignInAsync();
        var create = await PostWithCsrfAsync(inviter, "/api/v1/households", new { });
        var household = await create.Content.ReadFromJsonAsync<HouseholdResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);

        var joiner = await SignInAsync();
        var ownHousehold = await PostWithCsrfAsync(joiner, "/api/v1/households", new { });
        Assert.Equal(HttpStatusCode.OK, ownHousehold.StatusCode);

        var response = await PostWithCsrfAsync(joiner, "/api/v1/households/join", new { code = household!.InviteCode });

        Assert.Equal(HttpStatusCode.Conflict, response.StatusCode);
    }

    [Fact]
    public async Task RotateInvite_Should_InvalidateOldCode_AndAcceptNewCode()
    {
        var owner = await SignInAsync();
        var created = await PostWithCsrfAsync(owner, "/api/v1/households", new { });
        var household = await created.Content.ReadFromJsonAsync<HouseholdResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);

        var rotated = await PostWithCsrfAsync(owner, "/api/v1/households/invite", body: new { });
        Assert.Equal(HttpStatusCode.OK, rotated.StatusCode);
        var rotatedBody = await rotated.Content.ReadFromJsonAsync<InviteCodeResponse>(TestContext.Current.CancellationToken);

        var oldCodeClient = await SignInAsync();
        var joinWithOldCode = await PostWithCsrfAsync(oldCodeClient, "/api/v1/households/join", new
        {
            code = household!.InviteCode
        });

        var newCodeClient = await SignInAsync();
        var joinWithNewCode = await PostWithCsrfAsync(newCodeClient, "/api/v1/households/join", new
        {
            code = rotatedBody!.InviteCode
        });

        Assert.NotEqual(household.InviteCode, rotatedBody.InviteCode);
        Assert.Equal(HttpStatusCode.NotFound, joinWithOldCode.StatusCode);
        Assert.Equal(HttpStatusCode.OK, joinWithNewCode.StatusCode);
    }

    [Fact]
    public async Task RotateInvite_Should_ReturnForbidden_ForNonAdminMember()
    {
        var owner = await SignInAsync();
        var created = await PostWithCsrfAsync(owner, "/api/v1/households", new { });
        var household = await created.Content.ReadFromJsonAsync<HouseholdResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);

        var member = await SignInAsync();
        var joined = await PostWithCsrfAsync(member, "/api/v1/households/join", new { code = household!.InviteCode });
        Assert.Equal(HttpStatusCode.OK, joined.StatusCode);

        var rotate = await PostWithCsrfAsync(member, "/api/v1/households/invite", new { });

        Assert.Equal(HttpStatusCode.Forbidden, rotate.StatusCode);
    }

    [Fact]
    public async Task HouseholdMutations_Should_RequireAntiforgeryToken()
    {
        var client = await SignInAsync();

        var create = await client.PostAsJsonAsync("/api/v1/households", new { }, TestContext.Current.CancellationToken);
        var join = await client.PostAsJsonAsync("/api/v1/households/join", new { code = "ABCD-EFGH" }, TestContext.Current.CancellationToken);
        var rotate = await client.PostAsJsonAsync("/api/v1/households/invite", new { }, TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.BadRequest, create.StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, join.StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, rotate.StatusCode);
    }

    [Fact]
    public async Task Leave_Should_ReturnConflict_ForSoleMember_AndSucceed_WhenOthersRemain()
    {
        var owner = await SignInAsync();
        var created = await PostWithCsrfAsync(owner, "/api/v1/households", new { });
        var household = await created.Content.ReadFromJsonAsync<HouseholdResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);

        var soleLeave = await PostWithCsrfAsync(owner, "/api/v1/households/leave", new { });
        Assert.Equal(HttpStatusCode.Conflict, soleLeave.StatusCode);

        var member = await SignInAsync();
        var joined = await PostWithCsrfAsync(member, "/api/v1/households/join", new { code = household!.InviteCode });
        Assert.Equal(HttpStatusCode.OK, joined.StatusCode);

        var leave = await PostWithCsrfAsync(owner, "/api/v1/households/leave", new { });
        Assert.Equal(HttpStatusCode.OK, leave.StatusCode);

        var currentForMember = await member.GetAsync("/api/v1/households/current", TestContext.Current.CancellationToken);
        var memberHousehold = await currentForMember.Content.ReadFromJsonAsync<HouseholdResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        var onlyMember = Assert.Single(memberHousehold!.Members);
        Assert.True(onlyMember.IsAdmin);
    }

    [Fact]
    public async Task RemoveMember_Should_ReturnForbidden_ForNonAdmin_AndSucceed_ForAdmin()
    {
        var owner = await SignInAsync();
        var created = await PostWithCsrfAsync(owner, "/api/v1/households", new { });
        var household = await created.Content.ReadFromJsonAsync<HouseholdResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);

        var member = await SignInAsync();
        var joined = await PostWithCsrfAsync(member, "/api/v1/households/join", new { code = household!.InviteCode });
        var joinedHousehold = await joined.Content.ReadFromJsonAsync<HouseholdResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        var ownerId = joinedHousehold!.Members.Single(m => m.IsAdmin).UserId;
        var memberId = joinedHousehold.Members.Single(m => !m.IsAdmin).UserId;

        var forbidden = await DeleteWithCsrfAsync(member, $"/api/v1/households/members/{ownerId}");
        Assert.Equal(HttpStatusCode.Forbidden, forbidden.StatusCode);

        var removed = await DeleteWithCsrfAsync(owner, $"/api/v1/households/members/{memberId}");
        Assert.Equal(HttpStatusCode.OK, removed.StatusCode);

        var currentForOwner = await owner.GetAsync("/api/v1/households/current", TestContext.Current.CancellationToken);
        var ownerHousehold = await currentForOwner.Content.ReadFromJsonAsync<HouseholdResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        _ = Assert.Single(ownerHousehold!.Members);
    }

    [Fact]
    public async Task DeleteHousehold_Should_ReturnConflict_WhenNotSoleMember_AndSucceed_WhenSoleAdmin()
    {
        var owner = await SignInAsync();
        var created = await PostWithCsrfAsync(owner, "/api/v1/households", new { });
        var household = await created.Content.ReadFromJsonAsync<HouseholdResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);

        var member = await SignInAsync();
        var joined = await PostWithCsrfAsync(member, "/api/v1/households/join", new { code = household!.InviteCode });
        Assert.Equal(HttpStatusCode.OK, joined.StatusCode);

        var conflict = await DeleteWithCsrfAsync(owner, "/api/v1/households");
        Assert.Equal(HttpStatusCode.Conflict, conflict.StatusCode);

        var leftMember = await PostWithCsrfAsync(member, "/api/v1/households/leave", new { });
        Assert.Equal(HttpStatusCode.OK, leftMember.StatusCode);

        var deleted = await DeleteWithCsrfAsync(owner, "/api/v1/households");
        Assert.Equal(HttpStatusCode.OK, deleted.StatusCode);

        var currentAfterDelete = await owner.GetAsync("/api/v1/households/current", TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.NotFound, currentAfterDelete.StatusCode);
    }

    [Fact]
    public async Task Preferences_Should_DefaultToEverythingTracked_ForANewHousehold()
    {
        var client = await SignInAsync();
        var created = await PostWithCsrfAsync(client, "/api/v1/households", new { });
        var household = await created.Content.ReadFromJsonAsync<HouseholdResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);

        // Also the state every household that predates this feature migrates into: the columns
        // carry database-level defaults, so an existing row needs no backfill to land here.
        Assert.True(household!.Preferences.TrackSleep);
        Assert.True(household.Preferences.TrackFeed);
        Assert.True(household.Preferences.TrackDiaper);
        Assert.True(household.Preferences.TrackVitaminD);
        Assert.True(household.Preferences.TrackDevelopment);
        Assert.True(household.Preferences.VitaminDWarningEnabled);
        Assert.Equal(14, household.Preferences.VitaminDWarningHour);
    }

    [Fact]
    public async Task PutPreferences_Should_RoundTripEveryField()
    {
        var client = await SignInAsync();
        _ = await PostWithCsrfAsync(client, "/api/v1/households", new { });

        var updated = await PutWithCsrfAsync(client, "/api/v1/households/current/preferences", new
        {
            trackSleep = false,
            trackFeed = true,
            trackDiaper = false,
            trackVitaminD = true,
            trackDevelopment = false,
            vitaminDWarningEnabled = false,
            vitaminDWarningHour = 7
        });
        Assert.Equal(HttpStatusCode.OK, updated.StatusCode);

        // Read back through a separate GET, not just the PUT's own response body: the point is
        // that the values were persisted, not that the endpoint can echo its request.
        var current = await client.GetAsync("/api/v1/households/current", TestContext.Current.CancellationToken);
        var household = await current.Content.ReadFromJsonAsync<HouseholdResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);

        Assert.False(household!.Preferences.TrackSleep);
        Assert.True(household.Preferences.TrackFeed);
        Assert.False(household.Preferences.TrackDiaper);
        Assert.True(household.Preferences.TrackVitaminD);
        Assert.False(household.Preferences.TrackDevelopment);
        Assert.False(household.Preferences.VitaminDWarningEnabled);
        Assert.Equal(7, household.Preferences.VitaminDWarningHour);
    }

    /// <summary>
    /// Pins the whole-object PUT semantics that every toggle shares: an omitted boolean binds to
    /// <see langword="false"/> and switches the feature off. Asserted rather than assumed because
    /// it is a live hazard for this app specifically — it is a PWA with a service worker, so a
    /// caregiver running cached JS from before a new toggle existed will PUT without it and quietly
    /// disable it. Recoverable (toggle it back once the new bundle loads) but worth being a
    /// documented property rather than a surprise.
    /// </summary>
    [Fact]
    public async Task PutPreferences_Should_DisableOmittedToggle_When_RequestPredatesIt()
    {
        var client = await SignInAsync();
        _ = await PostWithCsrfAsync(client, "/api/v1/households", new { });

        // Exactly the body an older client sends: every field it knew about, and no trackDevelopment.
        var updated = await PutWithCsrfAsync(client, "/api/v1/households/current/preferences", new
        {
            trackSleep = true,
            trackFeed = true,
            trackDiaper = true,
            trackVitaminD = true,
            vitaminDWarningEnabled = true,
            vitaminDWarningHour = 14
        });
        Assert.Equal(HttpStatusCode.OK, updated.StatusCode);

        var current = await client.GetAsync("/api/v1/households/current", TestContext.Current.CancellationToken);
        var household = await current.Content.ReadFromJsonAsync<HouseholdResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);

        Assert.False(household!.Preferences.TrackDevelopment);
        Assert.True(household.Preferences.TrackSleep);
    }

    [Theory]
    [InlineData(-1)]
    [InlineData(24)]
    public async Task PutPreferences_Should_RejectOutOfRangeHour_AndChangeNothing(int hour)
    {
        var client = await SignInAsync();
        _ = await PostWithCsrfAsync(client, "/api/v1/households", new { });

        var rejected = await PutWithCsrfAsync(client, "/api/v1/households/current/preferences", new
        {
            trackSleep = false,
            trackFeed = false,
            trackDiaper = false,
            trackVitaminD = false,
            vitaminDWarningEnabled = false,
            vitaminDWarningHour = hour
        });

        Assert.Equal(HttpStatusCode.UnprocessableEntity, rejected.StatusCode);

        var current = await client.GetAsync("/api/v1/households/current", TestContext.Current.CancellationToken);
        var household = await current.Content.ReadFromJsonAsync<HouseholdResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.True(household!.Preferences.TrackSleep);
        Assert.Equal(14, household.Preferences.VitaminDWarningHour);
    }

    [Theory]
    [InlineData(0)]
    [InlineData(23)]
    public async Task PutPreferences_Should_AcceptTheBoundaryHours(int hour)
    {
        var client = await SignInAsync();
        _ = await PostWithCsrfAsync(client, "/api/v1/households", new { });

        var response = await PutWithCsrfAsync(client, "/api/v1/households/current/preferences", new
        {
            trackSleep = true,
            trackFeed = true,
            trackDiaper = true,
            trackVitaminD = true,
            vitaminDWarningEnabled = true,
            vitaminDWarningHour = hour
        });

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var household = await response.Content.ReadFromJsonAsync<HouseholdResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.Equal(hour, household!.Preferences.VitaminDWarningHour);
    }

    [Fact]
    public async Task PutPreferences_Should_SucceedForNonAdminMember_AndBeVisibleToTheOther()
    {
        var owner = await SignInAsync();
        var created = await PostWithCsrfAsync(owner, "/api/v1/households", new { });
        var household = await created.Content.ReadFromJsonAsync<HouseholdResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);

        var member = await SignInAsync();
        var joined = await PostWithCsrfAsync(member, "/api/v1/households/join", new { code = household!.InviteCode });
        Assert.Equal(HttpStatusCode.OK, joined.StatusCode);

        // Unlike invite rotation, this is open to non-admins on purpose — it configures the shared
        // home screen rather than the household's structure.
        var updated = await PutWithCsrfAsync(member, "/api/v1/households/current/preferences", new
        {
            trackSleep = true,
            trackFeed = true,
            trackDiaper = false,
            trackVitaminD = true,
            vitaminDWarningEnabled = true,
            vitaminDWarningHour = 18
        });
        Assert.Equal(HttpStatusCode.OK, updated.StatusCode);

        var ownerView = await owner.GetAsync("/api/v1/households/current", TestContext.Current.CancellationToken);
        var ownerHousehold = await ownerView.Content.ReadFromJsonAsync<HouseholdResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.False(ownerHousehold!.Preferences.TrackDiaper);
        Assert.Equal(18, ownerHousehold.Preferences.VitaminDWarningHour);
    }

    [Fact]
    public async Task PutPreferences_Should_ReturnNotFound_WhenCallerHasNoHousehold()
    {
        var client = await SignInAsync();

        var response = await PutWithCsrfAsync(client, "/api/v1/households/current/preferences", new
        {
            trackSleep = true,
            trackFeed = true,
            trackDiaper = true,
            trackVitaminD = true,
            vitaminDWarningEnabled = true,
            vitaminDWarningHour = 14
        });

        Assert.Equal(HttpStatusCode.NotFound, response.StatusCode);
    }

    [Fact]
    public async Task PutPreferences_Should_RequireAntiforgeryToken()
    {
        var client = await SignInAsync();
        _ = await PostWithCsrfAsync(client, "/api/v1/households", new { });

        var response = await client.PutAsJsonAsync(
            "/api/v1/households/current/preferences",
            new
            {
                trackSleep = true,
                trackFeed = true,
                trackDiaper = true,
                trackVitaminD = true,
                vitaminDWarningEnabled = true,
                vitaminDWarningHour = 14
            },
            TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
    }

    [Fact]
    public async Task PutPreferences_Should_LeaveMembersBabiesAndInviteCodeUntouched()
    {
        var client = await SignInAsync();
        var created = await PostWithCsrfAsync(client, "/api/v1/households", new { });
        var before = await created.Content.ReadFromJsonAsync<HouseholdResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        _ = await PostWithCsrfAsync(client, "/api/v1/babies", new
        {
            name = "Elsa",
            birthDate = "2026-06-14",
            avatarColor = "sage"
        });

        var updated = await PutWithCsrfAsync(client, "/api/v1/households/current/preferences", new
        {
            trackSleep = false,
            trackFeed = false,
            trackDiaper = false,
            trackVitaminD = false,
            vitaminDWarningEnabled = false,
            vitaminDWarningHour = 0
        });

        var after = await updated.Content.ReadFromJsonAsync<HouseholdResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.Equal(before!.Id, after!.Id);
        Assert.Equal(before.InviteCode, after.InviteCode);
        _ = Assert.Single(after.Members);
        _ = Assert.Single(after.Babies);
    }

    /// <summary>
    /// A missing or blank invite code is a field error on <c>code</c>, not a server error (null) or
    /// an "unknown code" 404 (blank).
    /// </summary>
    [Theory]
    [InlineData(null)]
    [InlineData("   ")]
    public async Task Join_Should_Return422_When_CodeIsMissing(string? code)
    {
        var client = await SignInAsync();

        var response = await PostWithCsrfAsync(client, "/api/v1/households/join", new { code });

        Assert.Equal(HttpStatusCode.UnprocessableEntity, response.StatusCode);
        var problem = await response.Content.ReadFromJsonAsync<ValidationProblemDetails>(TestContext.Current.CancellationToken);
        Assert.True(problem!.Errors.ContainsKey("code"));
    }

    private static async Task<HttpResponseMessage> PutWithCsrfAsync(HttpClient client, string path, object body)
    {
        var antiforgery = await client.GetFromJsonAsync<AntiforgeryTokenResponse>("/api/v1/auth/antiforgery");
        using var request = new HttpRequestMessage(HttpMethod.Put, path)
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

    private async Task<HttpClient> SignInAsync()
    {
        var email = $"household-endpoint-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        var verify = await client.SignInAsync(_factory, email);
        Assert.Equal(HttpStatusCode.OK, verify.StatusCode);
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
}
