namespace BabyTabs.Infrastructure.Persistence;

/// <summary>EF Core-backed <see cref="IDatabaseHealthChecker"/>.</summary>
internal sealed class EfDatabaseHealthChecker(AppDbContext db) : IDatabaseHealthChecker
{
    /// <inheritdoc />
    public Task<bool> CanConnectAsync(CancellationToken cancellationToken = default) =>
        db.Database.CanConnectAsync(cancellationToken);
}
