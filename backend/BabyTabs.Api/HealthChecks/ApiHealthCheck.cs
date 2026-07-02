namespace BabyTabs.Api.HealthChecks;

using Microsoft.Extensions.Diagnostics.HealthChecks;

/// <summary>
/// Liveness check for <c>GET /api/health</c>. No dependencies yet (no DB calls) — reports
/// healthy as long as the process is up and able to handle requests. Grows into a real
/// dependency check (e.g. DB connectivity) once one exists.
/// </summary>
public sealed class ApiHealthCheck : IHealthCheck
{
    public Task<HealthCheckResult> CheckHealthAsync(
        HealthCheckContext context,
        CancellationToken cancellationToken = default)
        => Task.FromResult(HealthCheckResult.Healthy("API is running."));
}
