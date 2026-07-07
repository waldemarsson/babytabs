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

    private async Task<HouseholdSnapshot> GetSnapshotByHouseholdIdAsync(Guid householdId, CancellationToken ct)
    {
        var household = await db.Households.AsNoTracking().SingleAsync(existing => existing.Id == householdId, ct);
        var members = await (
            from membership in db.HouseholdMembers.AsNoTracking()
            join user in db.Users on membership.UserId equals user.Id
            where membership.HouseholdId == householdId
            orderby membership.JoinedAt
            select new MemberRecord(membership.UserId, user.Name, membership.IsAdmin))
            .ToListAsync(ct);
        var babies = await db.Babies
            .AsNoTracking()
            .Where(baby => baby.HouseholdId == householdId)
            .OrderBy(baby => baby.CreatedAt)
            .Select(baby => new BabyRecord(baby.Id, baby.Name, baby.BirthDate, baby.AvatarColor))
            .ToListAsync(ct);

        return new HouseholdSnapshot(household.Id, household.InviteCode, members, babies);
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
