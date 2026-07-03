namespace BabyTabs.Api.Http;

using Microsoft.AspNetCore.Diagnostics;

/// <summary>
/// Catches otherwise-unhandled exceptions and renders them as RFC 9457 ProblemDetails (500) via
/// the shared <see cref="IProblemDetailsService"/> pipeline, so every error response has the same
/// shape. Expected failures are represented as <see cref="Domain.Common.DomainException"/> values
/// returned via <see cref="Domain.Common.Result{TValue}"/> and never thrown, so they never reach here.
/// </summary>
public sealed class GlobalExceptionHandler(
    IProblemDetailsService problemDetailsService,
    ILogger<GlobalExceptionHandler> logger) : IExceptionHandler
{
    /// <inheritdoc />
    public async ValueTask<bool> TryHandleAsync(
        HttpContext httpContext,
        Exception exception,
        CancellationToken cancellationToken)
    {
        logger.LogError(exception, "Unhandled exception processing {Method} {Path}", httpContext.Request.Method, httpContext.Request.Path);

        httpContext.Response.StatusCode = StatusCodes.Status500InternalServerError;

        return await problemDetailsService.TryWriteAsync(new ProblemDetailsContext
        {
            HttpContext = httpContext,
            Exception = exception,
            ProblemDetails =
            {
                Title = "An unexpected error occurred.",
                Status = StatusCodes.Status500InternalServerError,
            },
        });
    }
}
