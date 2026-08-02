namespace BabyTabs.Infrastructure.Households;

using BabyTabs.Domain.Common;
using BabyTabs.Domain.Households;
using BabyTabs.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Npgsql;

/// <summary>EF Core-backed implementation of <see cref="IHouseholdService"/>.</summary>
internal sealed class EfHouseholdService(AppDbContext db) : IHouseholdService
{
    private const int InviteCodeGenerationAttempts = 16;
    private const string InviteCodeUniqueIndexName = "IX_Households_InviteCode";
    private const string HouseholdUserUniqueIndexName = "IX_HouseholdMembers_UserId";
    private const string HouseholdPairUniqueIndexName = "IX_HouseholdMembers_HouseholdId_UserId";

    /// <inheritdoc />
    public async Task<Result<HouseholdSnapshot>> CreateHouseholdAsync(Guid userId, CancellationToken ct = default)
    {
        if (await UserHasHouseholdAsync(userId, ct))
        {
            return new ConflictException("You are already a member of a household.");
        }

        for (var attempt = 0; attempt < InviteCodeGenerationAttempts; attempt++)
        {
            var inviteCode = await GenerateUniqueInviteCodeAsync(ct);
            var household = new Household { InviteCode = inviteCode };
            var member = new HouseholdMember
            {
                Household = household,
                HouseholdId = household.Id,
                UserId = userId,
                IsAdmin = true
            };

            _ = db.Households.Add(household);
            _ = db.HouseholdMembers.Add(member);

            try
            {
                _ = await db.SaveChangesAsync(ct);
                return await GetSnapshotByHouseholdIdAsync(household.Id, ct);
            }
            catch (DbUpdateException ex) when (IsInviteCodeUniqueViolation(ex))
            {
                db.Entry(household).State = EntityState.Detached;
                db.Entry(member).State = EntityState.Detached;
            }
            catch (DbUpdateException ex) when (IsMembershipUniqueViolation(ex))
            {
                db.Entry(household).State = EntityState.Detached;
                db.Entry(member).State = EntityState.Detached;
                return new ConflictException("You are already a member of a household.");
            }
        }

        return new ConflictException("Failed to allocate a unique invite code. Please retry.");
    }

    /// <inheritdoc />
    public async Task<Result<HouseholdSnapshot>> GetCurrentHouseholdAsync(Guid userId, CancellationToken ct = default)
    {
        var householdId = await GetHouseholdIdForUserAsync(userId, ct);
        if (householdId is null)
        {
            return new NotFoundException("No household was found for the current user.");
        }

        return await GetSnapshotByHouseholdIdAsync(householdId.Value, ct);
    }

    /// <inheritdoc />
    public async Task<Result<HouseholdSnapshot>> JoinHouseholdAsync(Guid userId, string inviteCode, CancellationToken ct = default)
    {
        if (await UserHasHouseholdAsync(userId, ct))
        {
            return new ConflictException("You are already a member of a household.");
        }

        var normalizedCode = NormalizeInviteCode(inviteCode);
        var household = await db.Households.SingleOrDefaultAsync(h => h.InviteCode == normalizedCode, ct);
        if (household is null)
        {
            return new NotFoundException($"Invite code '{normalizedCode}' was not found.");
        }

        var membership = new HouseholdMember
        {
            HouseholdId = household.Id,
            UserId = userId,
            IsAdmin = false
        };
        _ = db.HouseholdMembers.Add(membership);

        try
        {
            _ = await db.SaveChangesAsync(ct);
        }
        catch (DbUpdateException ex) when (IsMembershipUniqueViolation(ex))
        {
            db.Entry(membership).State = EntityState.Detached;
            return new ConflictException("You are already a member of a household.");
        }

        return await GetSnapshotByHouseholdIdAsync(household.Id, ct);
    }

    /// <inheritdoc />
    public async Task<Result<string>> RotateInviteCodeAsync(Guid userId, CancellationToken ct = default)
    {
        var householdId = await GetHouseholdIdForUserAsync(userId, ct);
        if (householdId is null)
        {
            return new NotFoundException("No household was found for the current user.");
        }

        var isAdmin = await db.HouseholdMembers.AnyAsync(
            member => member.UserId == userId && member.HouseholdId == householdId.Value && member.IsAdmin,
            ct);
        if (!isAdmin)
        {
            return new ForbiddenException("You are not allowed to rotate invite codes for this household.");
        }

        var household = await db.Households.SingleAsync(h => h.Id == householdId.Value, ct);

        for (var attempt = 0; attempt < InviteCodeGenerationAttempts; attempt++)
        {
            household.InviteCode = await GenerateUniqueInviteCodeAsync(ct);

            try
            {
                _ = await db.SaveChangesAsync(ct);
                return household.InviteCode;
            }
            catch (DbUpdateException ex) when (IsInviteCodeUniqueViolation(ex))
            {
                db.Entry(household).State = EntityState.Unchanged;
            }
        }

        return new ConflictException("Failed to allocate a unique invite code. Please retry.");
    }

    /// <inheritdoc />
    public async Task<Result<HouseholdSnapshot>> UpdatePreferencesAsync(
        Guid userId,
        HouseholdPreferences preferences,
        CancellationToken ct = default)
    {
        if (preferences.Validate() is { } failure)
        {
            return failure;
        }

        var householdId = await GetHouseholdIdForUserAsync(userId, ct);
        if (householdId is null)
        {
            return new NotFoundException("No household was found for the current user.");
        }

        // No admin check here, unlike rotate/remove/delete above — see IHouseholdService.
        var household = await db.Households.SingleAsync(existing => existing.Id == householdId.Value, ct);
        household.ApplyPreferences(preferences);
        _ = await db.SaveChangesAsync(ct);

        return await GetSnapshotByHouseholdIdAsync(householdId.Value, ct);
    }

    /// <inheritdoc />
    public async Task<Result<BabyRecord>> AddBabyAsync(
        Guid userId,
        string name,
        DateOnly birthDate,
        AvatarColor avatarColor,
        CancellationToken ct = default)
    {
        var householdId = await GetHouseholdIdForUserAsync(userId, ct);
        if (householdId is null)
        {
            return new ConflictException("Create or join a household before adding a baby.");
        }

        var baby = new Baby
        {
            HouseholdId = householdId.Value,
            Name = name.Trim(),
            BirthDate = birthDate,
            AvatarColor = avatarColor
        };
        _ = db.Babies.Add(baby);
        _ = await db.SaveChangesAsync(ct);

        return ToBabyRecord(baby);
    }

    /// <inheritdoc />
    public async Task<Result<BabyRecord>> GetBabyAsync(Guid userId, Guid babyId, CancellationToken ct = default)
    {
        var baby = await db.Babies.AsNoTracking().SingleOrDefaultAsync(existing => existing.Id == babyId, ct);
        if (baby is null)
        {
            return new NotFoundException($"Baby '{babyId}' was not found.");
        }

        var isMember = await db.HouseholdMembers
            .AnyAsync(member => member.UserId == userId && member.HouseholdId == baby.HouseholdId, ct);
        if (!isMember)
        {
            return new ForbiddenException("You are not a member of this baby's household.");
        }

        return ToBabyRecord(baby);
    }

    /// <inheritdoc />
    public async Task<HouseholdSummary?> GetHouseholdSummaryAsync(Guid userId, CancellationToken ct = default)
    {
        var householdId = await GetHouseholdIdForUserAsync(userId, ct);
        if (householdId is null)
        {
            return null;
        }

        var memberCount = await db.HouseholdMembers.CountAsync(member => member.HouseholdId == householdId.Value, ct);
        var babyCount = await db.Babies.CountAsync(baby => baby.HouseholdId == householdId.Value, ct);

        return new HouseholdSummary(householdId.Value, memberCount, babyCount);
    }

    /// <inheritdoc />
    public async Task<Result<bool>> LeaveHouseholdAsync(Guid userId, CancellationToken ct = default)
    {
        var membership = await db.HouseholdMembers.SingleOrDefaultAsync(member => member.UserId == userId, ct);
        if (membership is null)
        {
            return new NotFoundException("No household was found for the current user.");
        }

        var otherMembers = await db.HouseholdMembers
            .Where(member => member.HouseholdId == membership.HouseholdId && member.UserId != userId)
            .OrderBy(member => member.JoinedAt)
            .ToListAsync(ct);

        if (otherMembers.Count == 0)
        {
            return new ConflictException("You are the sole member of this household — delete it instead of leaving.");
        }

        _ = db.HouseholdMembers.Remove(membership);
        if (membership.IsAdmin)
        {
            var successor = otherMembers[0];
            db.Entry(successor).Property(member => member.IsAdmin).CurrentValue = true;
        }

        _ = await db.SaveChangesAsync(ct);
        return true;
    }

    /// <inheritdoc />
    public async Task<Result<bool>> RemoveMemberAsync(Guid adminUserId, Guid targetUserId, CancellationToken ct = default)
    {
        if (adminUserId == targetUserId)
        {
            return new ConflictException("Use Leave household to remove your own membership.");
        }

        var householdId = await GetHouseholdIdForUserAsync(adminUserId, ct);
        if (householdId is null)
        {
            return new NotFoundException("No household was found for the current user.");
        }

        var isAdmin = await db.HouseholdMembers.AnyAsync(
            member => member.UserId == adminUserId && member.HouseholdId == householdId.Value && member.IsAdmin,
            ct);
        if (!isAdmin)
        {
            return new ForbiddenException("You are not allowed to remove members from this household.");
        }

        var target = await db.HouseholdMembers.SingleOrDefaultAsync(
            member => member.UserId == targetUserId && member.HouseholdId == householdId.Value,
            ct);
        if (target is null)
        {
            return new NotFoundException($"User '{targetUserId}' is not a member of this household.");
        }

        _ = db.HouseholdMembers.Remove(target);
        _ = await db.SaveChangesAsync(ct);
        return true;
    }

    /// <inheritdoc />
    public async Task<Result<bool>> DeleteHouseholdAsync(Guid userId, CancellationToken ct = default)
    {
        var householdId = await GetHouseholdIdForUserAsync(userId, ct);
        if (householdId is null)
        {
            return new NotFoundException("No household was found for the current user.");
        }

        var members = await db.HouseholdMembers
            .Where(member => member.HouseholdId == householdId.Value)
            .ToListAsync(ct);
        var callerMembership = members.SingleOrDefault(member => member.UserId == userId);
        if (callerMembership is null || !callerMembership.IsAdmin)
        {
            return new ForbiddenException("You are not allowed to delete this household.");
        }

        if (members.Count > 1)
        {
            return new ConflictException("Delete is only available when you're the sole member.");
        }

        // Household -> Baby and Household -> HouseholdMember are both configured with
        // DeleteBehavior.Cascade (see AppDbContext.OnModelCreating), so Postgres removes the
        // babies and membership rows itself; only the household row needs removing here.
        var household = await db.Households.SingleAsync(existing => existing.Id == householdId.Value, ct);
        _ = db.Households.Remove(household);

        _ = await db.SaveChangesAsync(ct);
        return true;
    }

    /// <inheritdoc />
    public async Task<Result<BabyRecord>> UpdateBabyAsync(
        Guid userId,
        Guid babyId,
        string name,
        DateOnly birthDate,
        AvatarColor avatarColor,
        CancellationToken ct = default)
    {
        var baby = await db.Babies.SingleOrDefaultAsync(existing => existing.Id == babyId, ct);
        if (baby is null)
        {
            return new NotFoundException($"Baby '{babyId}' was not found.");
        }

        var isMember = await db.HouseholdMembers
            .AnyAsync(member => member.UserId == userId && member.HouseholdId == baby.HouseholdId, ct);
        if (!isMember)
        {
            return new ForbiddenException("You are not a member of this baby's household.");
        }

        var trimmedName = name.Trim();
        db.Entry(baby).Property(existing => existing.Name).CurrentValue = trimmedName;
        db.Entry(baby).Property(existing => existing.BirthDate).CurrentValue = birthDate;
        db.Entry(baby).Property(existing => existing.AvatarColor).CurrentValue = avatarColor;
        _ = await db.SaveChangesAsync(ct);

        return ToBabyRecord(baby with { Name = trimmedName, BirthDate = birthDate, AvatarColor = avatarColor });
    }

    /// <inheritdoc />
    public async Task<Result<bool>> RemoveBabyAsync(Guid userId, Guid babyId, CancellationToken ct = default)
    {
        var baby = await db.Babies.SingleOrDefaultAsync(existing => existing.Id == babyId, ct);
        if (baby is null)
        {
            return new NotFoundException($"Baby '{babyId}' was not found.");
        }

        var isMember = await db.HouseholdMembers
            .AnyAsync(member => member.UserId == userId && member.HouseholdId == baby.HouseholdId, ct);
        if (!isMember)
        {
            return new ForbiddenException("You are not a member of this baby's household.");
        }

        _ = db.Babies.Remove(baby);
        _ = await db.SaveChangesAsync(ct);
        return true;
    }

    private async Task<HouseholdSnapshot> GetSnapshotByHouseholdIdAsync(Guid householdId, CancellationToken ct)
    {
        var household = await db.Households.AsNoTracking().SingleAsync(existing => existing.Id == householdId, ct);
        var members = await (
            from membership in db.HouseholdMembers.AsNoTracking()
            join user in db.Users on membership.UserId equals user.Id
            where membership.HouseholdId == householdId
            orderby membership.JoinedAt
            select new MemberRecord(membership.UserId, user.Name, membership.IsAdmin, membership.JoinedAt))
            .ToListAsync(ct);
        var babies = await db.Babies
            .AsNoTracking()
            .Where(baby => baby.HouseholdId == householdId)
            .OrderBy(baby => baby.CreatedAt)
            .Select(baby => new BabyRecord(baby.Id, baby.Name, baby.BirthDate, baby.AvatarColor))
            .ToListAsync(ct);

        return new HouseholdSnapshot(household.Id, household.InviteCode, members, babies, household.ToPreferences());
    }

    private static BabyRecord ToBabyRecord(Baby baby) =>
        new(baby.Id, baby.Name, baby.BirthDate, baby.AvatarColor);

    private Task<bool> UserHasHouseholdAsync(Guid userId, CancellationToken ct) =>
        db.HouseholdMembers.AnyAsync(member => member.UserId == userId, ct);

    private Task<Guid?> GetHouseholdIdForUserAsync(Guid userId, CancellationToken ct) =>
        db.HouseholdMembers
            .Where(member => member.UserId == userId)
            .Select(member => (Guid?)member.HouseholdId)
            .SingleOrDefaultAsync(ct);

    private async Task<string> GenerateUniqueInviteCodeAsync(CancellationToken ct)
    {
        for (var attempt = 0; attempt < InviteCodeGenerationAttempts; attempt++)
        {
            var inviteCode = NormalizeInviteCode(InviteCodeGenerator.Generate());
            var exists = await db.Households.AnyAsync(household => household.InviteCode == inviteCode, ct);
            if (!exists)
            {
                return inviteCode;
            }
        }

        return NormalizeInviteCode(InviteCodeGenerator.Generate());
    }

    private static string NormalizeInviteCode(string inviteCode) => inviteCode.Trim().ToUpperInvariant();

    private static bool IsInviteCodeUniqueViolation(DbUpdateException exception) =>
        IsUniqueViolation(exception, InviteCodeUniqueIndexName);

    private static bool IsMembershipUniqueViolation(DbUpdateException exception) =>
        IsUniqueViolation(exception, HouseholdUserUniqueIndexName) ||
        IsUniqueViolation(exception, HouseholdPairUniqueIndexName);

    private static bool IsUniqueViolation(DbUpdateException exception, string indexName) =>
        exception.InnerException is PostgresException
        {
            SqlState: PostgresErrorCodes.UniqueViolation,
            ConstraintName: var constraintName
        } && string.Equals(constraintName, indexName, StringComparison.Ordinal);
}
