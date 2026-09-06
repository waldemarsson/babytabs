namespace BabyTabs.Api.IntegrationTests;

using System.Net.Http.Json;
using BabyTabs.Api.Auth;
using BabyTabs.Domain.Common;
using BabyTabs.Domain.Events;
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
        var addBaby = await service.AddBabyAsync(ownerId, "Elsa", new DateOnly(2026, 6, 14), dueDate: null, AvatarColor.Sage, TestContext.Current.CancellationToken);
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
        var added = await service.AddBabyAsync(ownerId, " Nova ", new DateOnly(2026, 1, 7), dueDate: null, AvatarColor.Blue, TestContext.Current.CancellationToken);
        var snapshot = await service.GetCurrentHouseholdAsync(ownerId, TestContext.Current.CancellationToken);
        var withoutHousehold = await service.AddBabyAsync(
            noHouseholdUserId,
            "Noah",
            new DateOnly(2026, 1, 7),
            dueDate: null, AvatarColor.Blue, TestContext.Current.CancellationToken);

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
        var added = await service.AddBabyAsync(ownerId, "Mio", new DateOnly(2026, 3, 9), dueDate: null, AvatarColor.Peach, TestContext.Current.CancellationToken);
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

    [Fact]
    public async Task LeaveHouseholdAsync_Should_ReturnConflict_When_CallerIsSoleMember()
    {
        var ownerId = await CreateUserAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IHouseholdService>();
        var created = await service.CreateHouseholdAsync(ownerId, TestContext.Current.CancellationToken);
        Assert.True(created.TryGetValue(out _, out _));

        var result = await service.LeaveHouseholdAsync(ownerId, TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<ConflictException>(error);
    }

    [Fact]
    public async Task LeaveHouseholdAsync_Should_PromoteEarliestJoinedRemainingMember_When_AdminLeaves()
    {
        var ownerId = await CreateUserAsync();
        var secondId = await CreateUserAsync();
        var thirdId = await CreateUserAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IHouseholdService>();

        var created = await service.CreateHouseholdAsync(ownerId, TestContext.Current.CancellationToken);
        Assert.True(created.TryGetValue(out var household, out _));
        var secondJoin = await service.JoinHouseholdAsync(secondId, household.InviteCode, TestContext.Current.CancellationToken);
        Assert.True(secondJoin.TryGetValue(out _, out _));
        var thirdJoin = await service.JoinHouseholdAsync(thirdId, household.InviteCode, TestContext.Current.CancellationToken);
        Assert.True(thirdJoin.TryGetValue(out _, out _));

        var left = await service.LeaveHouseholdAsync(ownerId, TestContext.Current.CancellationToken);
        Assert.True(left.TryGetValue(out _, out _));

        var snapshot = await service.GetCurrentHouseholdAsync(secondId, TestContext.Current.CancellationToken);
        Assert.True(snapshot.TryGetValue(out var updated, out _));
        Assert.Equal(2, updated.Members.Count);
        Assert.DoesNotContain(updated.Members, member => member.UserId == ownerId);
        var newAdmin = Assert.Single(updated.Members, member => member.IsAdmin);
        Assert.Equal(secondId, newAdmin.UserId);
    }

    [Fact]
    public async Task LeaveHouseholdAsync_Should_ReturnNotFound_When_CallerHasNoHousehold()
    {
        var userId = await CreateUserAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IHouseholdService>();

        var result = await service.LeaveHouseholdAsync(userId, TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<NotFoundException>(error);
    }

    [Fact]
    public async Task RemoveMemberAsync_Should_ReturnForbidden_ForNonAdminCaller()
    {
        var ownerId = await CreateUserAsync();
        var memberId = await CreateUserAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IHouseholdService>();

        var created = await service.CreateHouseholdAsync(ownerId, TestContext.Current.CancellationToken);
        Assert.True(created.TryGetValue(out var household, out _));
        var joined = await service.JoinHouseholdAsync(memberId, household.InviteCode, TestContext.Current.CancellationToken);
        Assert.True(joined.TryGetValue(out _, out _));

        var result = await service.RemoveMemberAsync(memberId, ownerId, TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<ForbiddenException>(error);
    }

    [Fact]
    public async Task RemoveMemberAsync_Should_RemoveMember_ButKeepTheirLoggedEvents()
    {
        var ownerId = await CreateUserAsync();
        var memberId = await CreateUserAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IHouseholdService>();
        var eventService = scope.ServiceProvider.GetRequiredService<IEventService>();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();

        var created = await service.CreateHouseholdAsync(ownerId, TestContext.Current.CancellationToken);
        Assert.True(created.TryGetValue(out var household, out _));
        var joined = await service.JoinHouseholdAsync(memberId, household.InviteCode, TestContext.Current.CancellationToken);
        Assert.True(joined.TryGetValue(out _, out _));
        var addBaby = await service.AddBabyAsync(ownerId, "Nova", new DateOnly(2026, 1, 1), dueDate: null, AvatarColor.Blue, TestContext.Current.CancellationToken);
        Assert.True(addBaby.TryGetValue(out var baby, out _));
        var logged = await eventService.LogDiaperAsync(
            memberId,
            baby.Id,
            true,
            false,
            DiaperSize.Small,
            null,
            null,
            TestContext.Current.CancellationToken);
        Assert.True(logged.TryGetValue(out var loggedEvent, out _));

        var removed = await service.RemoveMemberAsync(ownerId, memberId, TestContext.Current.CancellationToken);
        Assert.True(removed.TryGetValue(out _, out _));

        var stillAMember = await db.HouseholdMembers.AnyAsync(member => member.UserId == memberId, TestContext.Current.CancellationToken);
        Assert.False(stillAMember);
        var eventStillExists = await db.Events.AnyAsync(e => e.Id == loggedEvent.Id, TestContext.Current.CancellationToken);
        Assert.True(eventStillExists);
    }

    [Fact]
    public async Task RemoveMemberAsync_Should_ReturnConflict_When_TargetIsCaller()
    {
        var ownerId = await CreateUserAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IHouseholdService>();
        var created = await service.CreateHouseholdAsync(ownerId, TestContext.Current.CancellationToken);
        Assert.True(created.TryGetValue(out _, out _));

        var result = await service.RemoveMemberAsync(ownerId, ownerId, TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<ConflictException>(error);
    }

    [Fact]
    public async Task DeleteHouseholdAsync_Should_ReturnForbidden_ForNonAdmin()
    {
        var ownerId = await CreateUserAsync();
        var memberId = await CreateUserAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IHouseholdService>();
        var created = await service.CreateHouseholdAsync(ownerId, TestContext.Current.CancellationToken);
        Assert.True(created.TryGetValue(out var household, out _));
        var joined = await service.JoinHouseholdAsync(memberId, household.InviteCode, TestContext.Current.CancellationToken);
        Assert.True(joined.TryGetValue(out _, out _));

        var result = await service.DeleteHouseholdAsync(memberId, TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<ForbiddenException>(error);
    }

    [Fact]
    public async Task DeleteHouseholdAsync_Should_ReturnConflict_When_NotSoleMember()
    {
        var ownerId = await CreateUserAsync();
        var memberId = await CreateUserAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IHouseholdService>();
        var created = await service.CreateHouseholdAsync(ownerId, TestContext.Current.CancellationToken);
        Assert.True(created.TryGetValue(out var household, out _));
        var joined = await service.JoinHouseholdAsync(memberId, household.InviteCode, TestContext.Current.CancellationToken);
        Assert.True(joined.TryGetValue(out _, out _));

        var result = await service.DeleteHouseholdAsync(ownerId, TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<ConflictException>(error);
    }

    [Fact]
    public async Task DeleteHouseholdAsync_Should_CascadeDeleteBabies_When_AdminIsSoleMember()
    {
        var ownerId = await CreateUserAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IHouseholdService>();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var created = await service.CreateHouseholdAsync(ownerId, TestContext.Current.CancellationToken);
        Assert.True(created.TryGetValue(out var household, out _));
        var addBaby = await service.AddBabyAsync(ownerId, "Nova", new DateOnly(2026, 1, 1), dueDate: null, AvatarColor.Blue, TestContext.Current.CancellationToken);
        Assert.True(addBaby.TryGetValue(out var baby, out _));

        var deleted = await service.DeleteHouseholdAsync(ownerId, TestContext.Current.CancellationToken);
        Assert.True(deleted.TryGetValue(out _, out _));

        var householdExists = await db.Households.AnyAsync(h => h.Id == household.Id, TestContext.Current.CancellationToken);
        var babyExists = await db.Babies.AnyAsync(b => b.Id == baby.Id, TestContext.Current.CancellationToken);
        var membershipExists = await db.HouseholdMembers.AnyAsync(member => member.UserId == ownerId, TestContext.Current.CancellationToken);
        Assert.False(householdExists);
        Assert.False(babyExists);
        Assert.False(membershipExists);
    }

    [Fact]
    public async Task UpdateBabyAsync_Should_UpdateAllFields_ForMember()
    {
        var ownerId = await CreateUserAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IHouseholdService>();
        var created = await service.CreateHouseholdAsync(ownerId, TestContext.Current.CancellationToken);
        Assert.True(created.TryGetValue(out _, out _));
        var added = await service.AddBabyAsync(ownerId, "Nova", new DateOnly(2026, 1, 1), dueDate: null, AvatarColor.Blue, TestContext.Current.CancellationToken);
        Assert.True(added.TryGetValue(out var baby, out _));

        var updated = await service.UpdateBabyAsync(ownerId, baby.Id, " Nova Updated ", new DateOnly(2026, 2, 2), dueDate: null, AvatarColor.Peach, TestContext.Current.CancellationToken);

        Assert.True(updated.TryGetValue(out var updatedBaby, out _));
        Assert.Equal("Nova Updated", updatedBaby.Name);
        Assert.Equal(new DateOnly(2026, 2, 2), updatedBaby.BirthDate);
        Assert.Equal(AvatarColor.Peach, updatedBaby.AvatarColor);
    }

    [Fact]
    public async Task UpdateBabyAsync_Should_ReturnForbidden_ForNonMember()
    {
        var ownerId = await CreateUserAsync();
        var otherId = await CreateUserAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IHouseholdService>();
        var created = await service.CreateHouseholdAsync(ownerId, TestContext.Current.CancellationToken);
        Assert.True(created.TryGetValue(out _, out _));
        var otherHousehold = await service.CreateHouseholdAsync(otherId, TestContext.Current.CancellationToken);
        Assert.True(otherHousehold.TryGetValue(out _, out _));
        var added = await service.AddBabyAsync(ownerId, "Nova", new DateOnly(2026, 1, 1), dueDate: null, AvatarColor.Blue, TestContext.Current.CancellationToken);
        Assert.True(added.TryGetValue(out var baby, out _));

        var result = await service.UpdateBabyAsync(otherId, baby.Id, "Nova", new DateOnly(2026, 1, 1), dueDate: null, AvatarColor.Blue, TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<ForbiddenException>(error);
    }

    [Fact]
    public async Task UpdateBabyAsync_Should_ReturnNotFound_ForUnknownBaby()
    {
        var ownerId = await CreateUserAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IHouseholdService>();
        var created = await service.CreateHouseholdAsync(ownerId, TestContext.Current.CancellationToken);
        Assert.True(created.TryGetValue(out _, out _));

        var result = await service.UpdateBabyAsync(ownerId, Guid.NewGuid(), "Nova", new DateOnly(2026, 1, 1), dueDate: null, AvatarColor.Blue, TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<NotFoundException>(error);
    }

    [Fact]
    public async Task RemoveBabyAsync_Should_RemoveBaby_AndThenGetReturnsNotFound()
    {
        var ownerId = await CreateUserAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IHouseholdService>();
        var created = await service.CreateHouseholdAsync(ownerId, TestContext.Current.CancellationToken);
        Assert.True(created.TryGetValue(out _, out _));
        var added = await service.AddBabyAsync(ownerId, "Nova", new DateOnly(2026, 1, 1), dueDate: null, AvatarColor.Blue, TestContext.Current.CancellationToken);
        Assert.True(added.TryGetValue(out var baby, out _));

        var removed = await service.RemoveBabyAsync(ownerId, baby.Id, TestContext.Current.CancellationToken);
        Assert.True(removed.TryGetValue(out _, out _));

        var getAfterRemove = await service.GetBabyAsync(ownerId, baby.Id, TestContext.Current.CancellationToken);
        Assert.False(getAfterRemove.TryGetValue(out _, out var error));
        _ = Assert.IsType<NotFoundException>(error);
    }

    private async Task<Guid> CreateUserAsync()
    {
        var email = $"household-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        var response = await client.PostAsJsonAsync("/api/v1/auth/request-code", new RequestCodeRequest(email));
        Assert.True(response.IsSuccessStatusCode);

        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var user = await db.Users.SingleAsync(existing => existing.Email == email);
        return user.Id;
    }
}
