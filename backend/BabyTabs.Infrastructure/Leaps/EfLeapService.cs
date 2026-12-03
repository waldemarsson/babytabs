namespace BabyTabs.Infrastructure.Leaps;

using BabyTabs.Domain.Common;
using BabyTabs.Domain.Leaps;
using BabyTabs.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;

/// <summary>EF Core implementation of <see cref="ILeapService"/>, backed by SQLite.</summary>
internal sealed class EfLeapService(AppDbContext db, TimeProvider timeProvider) : ILeapService
{
    private const string MarkUniqueColumns = "BabyLeapMarks.BabyId, BabyLeapMarks.LeapNumber";

    /// <inheritdoc />
    public async Task<Result<IReadOnlyList<BabyLeapMarkRecord>>> GetMarksAsync(
        Guid userId,
        Guid babyId,
        CancellationToken cancellationToken)
    {
        if (!await CallerCanSeeBabyAsync(userId, babyId, cancellationToken))
        {
            return BabyNotFound(babyId);
        }

        var marks = await (
            from mark in db.BabyLeapMarks.AsNoTracking()
            join user in db.Users on mark.MarkedByUserId equals user.Id into markedBy
            from user in markedBy.DefaultIfEmpty()
            where mark.BabyId == babyId
            orderby mark.LeapNumber
            select new BabyLeapMarkRecord(mark.LeapNumber, mark.Mark, mark.MarkedAt, user.Name))
            .ToListAsync(cancellationToken);

        return marks;
    }

    /// <inheritdoc />
    public async Task<Result<BabyLeapMarkRecord>> SetMarkAsync(
        Guid userId,
        Guid babyId,
        int leapNumber,
        LeapMark mark,
        CancellationToken cancellationToken)
    {
        if (!BabyLeapMark.IsValidLeapNumber(leapNumber))
        {
            return InvalidLeapNumber();
        }

        // The enum converter also accepts integers, so an undefined number reaches here.
        if (!Enum.IsDefined(mark))
        {
            return ValidationException.ForField("mark", "Mark is not a recognised value.");
        }

        if (!await CallerCanSeeBabyAsync(userId, babyId, cancellationToken))
        {
            return BabyNotFound(babyId);
        }

        var existing = await FindMarkAsync(babyId, leapNumber, cancellationToken);

        if (existing is null)
        {
            existing = new BabyLeapMark
            {
                BabyId = babyId,
                LeapNumber = leapNumber,
                Mark = mark,
                MarkedAt = timeProvider.GetUtcNow(),
                MarkedByUserId = userId
            };
            _ = db.BabyLeapMarks.Add(existing);

            try
            {
                _ = await db.SaveChangesAsync(cancellationToken);
            }
            catch (DbUpdateException ex) when (SqliteConstraintErrors.IsUniqueViolation(ex, MarkUniqueColumns))
            {
                // Another request (a second caregiver, or a double-tap) inserted this leap's row
                // between the read above and this insert. Re-mark that row, as if it had been read.
                db.Entry(existing).State = EntityState.Detached;
                existing = await FindMarkAsync(babyId, leapNumber, cancellationToken)
                    ?? throw new InvalidOperationException("The conflicting leap mark row is missing.");
                Remark(existing, mark, userId, timeProvider.GetUtcNow());
                _ = await db.SaveChangesAsync(cancellationToken);
            }
        }
        else
        {
            Remark(existing, mark, userId, timeProvider.GetUtcNow());
            _ = await db.SaveChangesAsync(cancellationToken);
        }

        var markedByName = await db.Users
            .Where(user => user.Id == userId)
            .Select(user => user.Name)
            .SingleOrDefaultAsync(cancellationToken);

        return new BabyLeapMarkRecord(leapNumber, mark, existing.MarkedAt, markedByName);
    }

    /// <inheritdoc />
    public async Task<Result<bool>> ClearMarkAsync(
        Guid userId,
        Guid babyId,
        int leapNumber,
        CancellationToken cancellationToken)
    {
        if (!BabyLeapMark.IsValidLeapNumber(leapNumber))
        {
            return InvalidLeapNumber();
        }

        if (!await CallerCanSeeBabyAsync(userId, babyId, cancellationToken))
        {
            return BabyNotFound(babyId);
        }

        var existing = await db.BabyLeapMarks
            .SingleOrDefaultAsync(m => m.BabyId == babyId && m.LeapNumber == leapNumber, cancellationToken);
        if (existing is null)
        {
            // Already in the requested state. Succeeding with false keeps clearing idempotent, so a
            // double-tap on the overview is not an error.
            return false;
        }

        _ = db.BabyLeapMarks.Remove(existing);
        _ = await db.SaveChangesAsync(cancellationToken);
        return true;
    }

    /// <summary>
    /// True when the caller shares a household with the baby. A baby in someone else's household is
    /// reported as not found rather than forbidden, matching the baby endpoints and leaking nothing
    /// about whether the id exists.
    /// </summary>
    private Task<bool> CallerCanSeeBabyAsync(Guid userId, Guid babyId, CancellationToken cancellationToken) =>
        db.Babies
            .Where(baby => baby.Id == babyId)
            .AnyAsync(
                baby => db.HouseholdMembers.Any(
                    member => member.UserId == userId && member.HouseholdId == baby.HouseholdId),
                cancellationToken);

    private Task<BabyLeapMark?> FindMarkAsync(Guid babyId, int leapNumber, CancellationToken cancellationToken) =>
        db.BabyLeapMarks.SingleOrDefaultAsync(m => m.BabyId == babyId && m.LeapNumber == leapNumber, cancellationToken);

    // Re-marking replaces the row rather than appending: the unique index forbids a second row for
    // the same leap, and this feature does not promise a history of who changed their mind. All
    // three fields move together — see BabyLeapMark's mutability note.
    private static void Remark(BabyLeapMark existing, LeapMark mark, Guid userId, DateTimeOffset now)
    {
        existing.Mark = mark;
        existing.MarkedAt = now;
        existing.MarkedByUserId = userId;
    }

    private static NotFoundException BabyNotFound(Guid babyId) =>
        new($"Baby '{babyId}' was not found.");

    private static ValidationException InvalidLeapNumber() =>
        ValidationException.ForField(
            "leapNumber",
            $"Leap number must be between {BabyLeapMark.MinLeapNumber} and {BabyLeapMark.MaxLeapNumber}.");
}
