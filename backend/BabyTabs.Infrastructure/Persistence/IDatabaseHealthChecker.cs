namespace BabyTabs.Infrastructure.Persistence;

/// <summary>Exposes a minimal, connectivity-only health surface over the database — the only
/// piece of persistence the API layer is allowed to depend on directly for health checks.</summary>
public interface IDatabaseHealthChecker
{
    /// <summary>True when a connection to the database can be opened.</summary>
    public Task<bool> CanConnectAsync(CancellationToken cancellationToken = default);
}
