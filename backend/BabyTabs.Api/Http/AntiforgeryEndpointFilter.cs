namespace BabyTabs.Api.Http;

using Microsoft.AspNetCore.Antiforgery;

/// <summary>
/// Endpoint filter that enforces an antiforgery token on cookie-authenticated, state-changing
/// requests. JSON minimal-API endpoints are not validated by the antiforgery middleware
/// automatically, so this filter validates them explicitly and returns a 400 ProblemDetails
/// when the token is missing or invalid.
/// </summary>
public sealed class AntiforgeryEndpointFilter(IAntiforgery antiforgery) : IEndpointFilter
{
    /// <inheritdoc />
    public async ValueTask<object?> InvokeAsync(EndpointFilterInvocationContext context, EndpointFilterDelegate next)
    {
        try
        {
            await antiforgery.ValidateRequestAsync(context.HttpContext);
        }
        catch (AntiforgeryValidationException)
        {
            return TypedResults.Problem(
                detail: "Antiforgery token validation failed.",
                statusCode: StatusCodes.Status400BadRequest);
        }

        return await next(context);
    }
}
