namespace BabyTabs.Api.OpenApi;

using BabyTabs.Api.Constants;
using BabyTabs.Api.Http;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.OpenApi;
using Microsoft.AspNetCore.RateLimiting;
using Microsoft.OpenApi;

/// <summary>
/// Derives each operation's auth, CSRF and rate-limit documentation from the endpoint metadata
/// that enforces them, so the document cannot drift from the behavior: <c>RequireAuthorization</c>
/// adds the cookie requirement and <c>401</c>, <see cref="RouteHandlerBuilderExtensions.RequireAntiforgeryToken"/>
/// the <c>X-CSRF-TOKEN</c> header, and <c>RequireRateLimiting</c> the <c>429</c>.
/// </summary>
internal sealed class ContractOperationTransformer : IOpenApiOperationTransformer
{
    /// <inheritdoc />
    public Task TransformAsync(
        OpenApiOperation operation,
        OpenApiOperationTransformerContext context,
        CancellationToken cancellationToken)
    {
        var metadata = context.Description.ActionDescriptor.EndpointMetadata;
        operation.Responses ??= [];

        if (metadata.OfType<IAuthorizeData>().Any() && !metadata.OfType<IAllowAnonymous>().Any())
        {
            operation.Security =
            [
                new OpenApiSecurityRequirement
                {
                    [new OpenApiSecuritySchemeReference(OpenApiSecuritySchemes.CookieAuth, context.Document)] = []
                }
            ];
            _ = operation.Responses.TryAdd("401", new OpenApiResponse
            {
                Description = "No valid session cookie. Empty body."
            });
        }

        var requiresAntiforgeryToken = metadata.OfType<RequiresAntiforgeryTokenMetadata>().Any();
        if (requiresAntiforgeryToken)
        {
            operation.Parameters ??= [];
            operation.Parameters.Add(new OpenApiParameter
            {
                Name = Antiforgery.HeaderName,
                In = ParameterLocation.Header,
                Required = true,
                Description = "Token from `GET /api/v1/auth/antiforgery`, sent together with the antiforgery cookie it set.",
                Schema = new OpenApiSchema { Type = JsonSchemaType.String }
            });
        }

        if (metadata.OfType<EnableRateLimitingAttribute>().Any())
        {
            const string perClientIp = "Rate limited. The per-client-IP limiter answers with an empty body";
            if (operation.Responses.TryGetValue("429", out var declared))
            {
                // Declared by the endpoint itself: it has a limit of its own besides the policy.
                declared.Description = $"{perClientIp}; the endpoint's own limit answers with problem details.";
            }
            else
            {
                operation.Responses["429"] = new OpenApiResponse { Description = $"{perClientIp}." };
            }
        }

        if (operation.Responses.TryGetValue("400", out var badRequest))
        {
            const string unreadable =
                "The request body could not be read, e.g. malformed JSON or an unknown enum value (empty body).";
            badRequest.Description = requiresAntiforgeryToken
                ? $"Antiforgery token missing or invalid (problem details), or: {unreadable}"
                : unreadable;
        }

        if (operation.Responses.TryGetValue("422", out var unprocessable))
        {
            unprocessable.Description = "Validation failed; `errors` maps each field to its messages.";
        }

        // Metadata order differs per endpoint; status order makes the contract easier to read.
        var sorted = new OpenApiResponses();
        foreach (var (status, response) in operation.Responses.OrderBy(pair => pair.Key, StringComparer.Ordinal))
        {
            sorted.Add(status, response);
        }

        operation.Responses = sorted;

        return Task.CompletedTask;
    }
}
