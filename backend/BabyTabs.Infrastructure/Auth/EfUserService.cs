namespace BabyTabs.Infrastructure.Auth;

using BabyTabs.Domain.Auth;
using BabyTabs.Domain.Common;
using BabyTabs.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;

/// <summary>EF Core-backed implementation of <see cref="IUserService"/>.</summary>
internal sealed class EfUserService(AppDbContext db) : IUserService
{
    /// <inheritdoc />
    public async Task<Result<User>> UpdateProfileAsync(
        Guid userId,
        string name,
        string language,
        string timezone,
        CancellationToken ct = default)
    {
        var user = await db.Users.SingleOrDefaultAsync(existing => existing.Id == userId, ct);
        if (user is null)
        {
            return new NotFoundException($"User '{userId}' was not found.");
        }

        user.Name = name.Trim();
        user.Language = language.Trim();
        user.Timezone = timezone.Trim();
        _ = await db.SaveChangesAsync(ct);

        return user;
    }

    /// <inheritdoc />
    public Task<User?> GetByIdAsync(Guid userId, CancellationToken ct = default) =>
        db.Users.SingleOrDefaultAsync(existing => existing.Id == userId, ct);
}
