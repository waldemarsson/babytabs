namespace BabyTabs.Api.HealthChecks;

using BabyTabs.Infrastructure.Persistence;
using Microsoft.Extensions.Diagnostics.HealthChecks;

/// <summary>
/// Readiness check for <c>GET /api/v1/health/ready</c>: verifies the app can open a connection to
/// its database, so the platform only routes traffic once dependencies are reachable. Kept cheap
/// (a bounded <c>CanConnect</c>, not a full migration scan) so frequent probes stay inexpensive.
/// </summary>
public sealed class DatabaseReadyHealthCheck(IDatabaseHealthChecker healthChecker) : IHealthCheck
{
    /// <inheritdoc />
    public async Task<HealthCheckResult> CheckHealthAsync(
        HealthCheckContext context,
        CancellationToken cancellationToken = default)
    {
        var canConnect = await healthChecker.CanConnectAsync(cancellationToken);

        return canConnect
            ? HealthCheckResult.Healthy("Database reachable.")
            : HealthCheckResult.Unhealthy("Database unreachable.");
    }
}
