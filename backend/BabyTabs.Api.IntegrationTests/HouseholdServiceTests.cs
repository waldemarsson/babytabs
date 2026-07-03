namespace BabyTabs.Api.IntegrationTests;

using System.Net.Http.Json;
using BabyTabs.Api.Auth;
using BabyTabs.Domain.Common;
using BabyTabs.Domain.Households;
using BabyTabs.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;

/// <summary>Integration tests for <see cref="IHouseholdService"/> backed by EF Core + Postgres.</summary>
public class HouseholdServiceTests : IClassFixture<AuthApiFactory>
{
    private readonly AuthApiFactory _factory;

    public HouseholdServiceTests(AuthApiFactory factory) => _factory = factory;

    [Fact]
    public async Task CreateHouseholdAsync_Should_CreateAdminMembership_AndConflictOnSecondCreate()
    {
        var userId = await CreateUserAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IHouseholdService>();

        var created = await service.CreateHouseholdAsync(userId, TestContext.Current.CancellationToken);
        var second = await service.CreateHouseholdAsync(userId, TestContext.Current.CancellationToken);

        Assert.True(created.TryGetValue(out var snapshot, out _));
        var onlyMember = Assert.Single(snapshot.Members);
        Assert.Equal(userId, onlyMember.UserId);
        Assert.True(onlyMember.IsAdmin);
        Assert.False(second.TryGetValue(out _, out var secondError));
        _ = Assert.IsType<ConflictException>(secondError);
    }

    [Fact]
    public async Task GetCurrentHouseholdAsync_Should_ReturnNotFound_WhenUserHasNone()
    {
        var userId = await CreateUserAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IHouseholdService>();

        var result = await service.GetCurrentHouseholdAsync(userId, TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<NotFoundException>(error);
    }

    [Fact]
    public async Task JoinHouseholdAsync_Should_AddMemberAndReturnSharedSnapshot()
    {
        var ownerId = await CreateUserAsync();
        var joinerId = await CreateUserAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IHouseholdService>();

        var created = await service.CreateHouseholdAsync(ownerId, TestContext.Current.CancellationToken);
        Assert.True(created.TryGetValue(out var ownerSnapshot, out _));
        var addBaby = await service.AddBabyAsync(ownerId, "Elsa", new DateOnly(2026, 6, 14), AvatarColor.Sage, TestContext.Current.CancellationToken);
        Assert.True(addBaby.TryGetValue(out _, out _));

        var joined = await service.JoinHouseholdAsync(joinerId, ownerSnapshot.InviteCode.ToLowerInvariant(), TestContext.Current.CancellationToken);

        Assert.True(joined.TryGetValue(out var joinedSnapshot, out _));
        Assert.Equal(ownerSnapshot.Id, joinedSnapshot.Id);
        Assert.Equal(2, joinedSnapshot.Members.Count);
        Assert.Contains(joinedSnapshot.Members, member => member.UserId == joinerId && !member.IsAdmin);
        var joinedBaby = Assert.Single(joinedSnapshot.Babies);
        Assert.Equal("Elsa", joinedBaby.Name);
    }

    [Fact]
    public async Task JoinHouseholdAsync_Should_ReturnNotFoundForUnknownCode_AndConflictWhenAlreadyInHousehold()
    {
        var ownerId = await CreateUserAsync();
        var joinerId = await CreateUserAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IHouseholdService>();

        var missingCode = await service.JoinHouseholdAsync(joinerId, "NOPE-NOPE", TestContext.Current.CancellationToken);
        var ownerHousehold = await service.CreateHouseholdAsync(ownerId, TestContext.Current.CancellationToken);
        Assert.True(ownerHousehold.TryGetValue(out _, out _));
        var ownHousehold = await service.CreateHouseholdAsync(joinerId, TestContext.Current.CancellationToken);
        var ownerSnapshot = await service.GetCurrentHouseholdAsync(ownerId, TestContext.Current.CancellationToken);
        Assert.True(ownerSnapshot.TryGetValue(out var household, out _));
        var alreadyMember = await service.JoinHouseholdAsync(joinerId, household.InviteCode, TestContext.Current.CancellationToken);

        Assert.False(missingCode.TryGetValue(out _, out var missingError));
        _ = Assert.IsType<NotFoundException>(missingError);
        Assert.True(ownHousehold.TryGetValue(out _, out _));
        Assert.False(alreadyMember.TryGetValue(out _, out var alreadyMemberError));
        _ = Assert.IsType<ConflictException>(alreadyMemberError);
    }

    [Fact]
    public async Task RotateInviteCodeAsync_Should_InvalidateOldCode_AndAllowNewCode()
    {
        var ownerId = await CreateUserAsync();
        var joinerByOldCodeId = await CreateUserAsync();
        var joinerByNewCodeId = await CreateUserAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IHouseholdService>();

        var created = await service.CreateHouseholdAsync(ownerId, TestContext.Current.CancellationToken);
        Assert.True(created.TryGetValue(out var household, out _));
        var oldCode = household.InviteCode;
        var rotated = await service.RotateInviteCodeAsync(ownerId, TestContext.Current.CancellationToken);
        Assert.True(rotated.TryGetValue(out var newCode, out _));
        var joinOld = await service.JoinHouseholdAsync(joinerByOldCodeId, oldCode, TestContext.Current.CancellationToken);
        var joinNew = await service.JoinHouseholdAsync(joinerByNewCodeId, newCode, TestContext.Current.CancellationToken);

        Assert.NotEqual(oldCode, newCode);
        Assert.False(joinOld.TryGetValue(out _, out var oldJoinError));
        _ = Assert.IsType<NotFoundException>(oldJoinError);
        Assert.True(joinNew.TryGetValue(out _, out _));
    }

    [Fact]
    public async Task AddBabyAsync_Should_AddBabyToSnapshot_AndConflictWithoutHousehold()
    {
        var ownerId = await CreateUserAsync();
        var noHouseholdUserId = await CreateUserAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IHouseholdService>();

        var created = await service.CreateHouseholdAsync(ownerId, TestContext.Current.CancellationToken);
        Assert.True(created.TryGetValue(out _, out _));
        var added = await service.AddBabyAsync(ownerId, " Nova ", new DateOnly(2026, 1, 7), AvatarColor.Blue, TestContext.Current.CancellationToken);
        var snapshot = await service.GetCurrentHouseholdAsync(ownerId, TestContext.Current.CancellationToken);
        var withoutHousehold = await service.AddBabyAsync(
            noHouseholdUserId,
            "Noah",
            new DateOnly(2026, 1, 7),
            AvatarColor.Blue, TestContext.Current.CancellationToken);

        Assert.True(added.TryGetValue(out var baby, out _));
        Assert.Equal("Nova", baby.Name);
        Assert.True(snapshot.TryGetValue(out var household, out _));
        Assert.Contains(household.Babies, existing => existing.Id == baby.Id);
        Assert.False(withoutHousehold.TryGetValue(out _, out var withoutHouseholdError));
        _ = Assert.IsType<ConflictException>(withoutHouseholdError);
    }

    [Fact]
    public async Task GetBabyAsync_Should_ReturnBaby_ForMember_ForbiddenForOtherHousehold_AndNotFoundForMissing()
    {
        var ownerId = await CreateUserAsync();
        var otherId = await CreateUserAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IHouseholdService>();

        var ownerHousehold = await service.CreateHouseholdAsync(ownerId, TestContext.Current.CancellationToken);
        var otherHousehold = await service.CreateHouseholdAsync(otherId, TestContext.Current.CancellationToken);
        Assert.True(ownerHousehold.TryGetValue(out _, out _));
        Assert.True(otherHousehold.TryGetValue(out _, out _));
        var added = await service.AddBabyAsync(ownerId, "Mio", new DateOnly(2026, 3, 9), AvatarColor.Peach, TestContext.Current.CancellationToken);
        Assert.True(added.TryGetValue(out var baby, out _));

        var ownHousehold = await service.GetBabyAsync(ownerId, baby.Id, TestContext.Current.CancellationToken);
        var forbidden = await service.GetBabyAsync(otherId, baby.Id, TestContext.Current.CancellationToken);
        var missing = await service.GetBabyAsync(ownerId, Guid.NewGuid(), TestContext.Current.CancellationToken);

        Assert.True(ownHousehold.TryGetValue(out var found, out _));
        Assert.Equal(baby.Id, found.Id);
        Assert.False(forbidden.TryGetValue(out _, out var forbiddenError));
        _ = Assert.IsType<ForbiddenException>(forbiddenError);
        Assert.False(missing.TryGetValue(out _, out var missingError));
        _ = Assert.IsType<NotFoundException>(missingError);
    }

    [Fact]
    public async Task JoinHouseholdAsync_Should_ConflictOnSecondJoinAttempt_ForSameUser()
    {
        var ownerId = await CreateUserAsync();
        var joinerId = await CreateUserAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IHouseholdService>();

        var created = await service.CreateHouseholdAsync(ownerId, TestContext.Current.CancellationToken);
        Assert.True(created.TryGetValue(out var household, out _));
        var first = await service.JoinHouseholdAsync(joinerId, household.InviteCode, TestContext.Current.CancellationToken);
        var second = await service.JoinHouseholdAsync(joinerId, household.InviteCode, TestContext.Current.CancellationToken);

        Assert.True(first.TryGetValue(out _, out _));
        Assert.False(second.TryGetValue(out _, out var secondError));
        _ = Assert.IsType<ConflictException>(secondError);
    }

    private async Task<Guid> CreateUserAsync()
    {
        var email = $"household-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        var response = await client.PostAsJsonAsync("/api/v1/auth/request-link", new RequestLinkRequest(email));
        Assert.True(response.IsSuccessStatusCode);

        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var user = await db.Users.SingleAsync(existing => existing.Email == email);
        return user.Id;
    }
}
