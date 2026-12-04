namespace BabyTabs.Api.OpenApi;

using BabyTabs.Api.Constants;
using Microsoft.AspNetCore.OpenApi;
using Microsoft.OpenApi;

/// <summary>
/// Shapes the generated document into the committed client contract (<c>docs/openapi.json</c>):
/// deterministic, with concrete <c>/api/v1</c> paths, the session-cookie security scheme and the
/// health probes, which <c>MapHealthChecks</c> does not describe.
/// </summary>
internal sealed class ContractDocumentTransformer : IOpenApiDocumentTransformer
{
    // The versioned group's route template, as the generator renders it, and the one version the
    // API serves. Asp.Versioning's own OpenAPI package would substitute it, at the cost of a
    // dependency for one string.
    private const string VersionTemplatePrefix = "/api/v{version}/";
    private const string V1Prefix = "/api/v1/";

    // Every request body DTO is named *Request (AddBabyRequest, EditSegmentRequest, ...).
    private const string RequestSchemaSuffix = "Request";

    /// <inheritdoc />
    public Task TransformAsync(
        OpenApiDocument document,
        OpenApiDocumentTransformerContext context,
        CancellationToken cancellationToken)
    {
        document.Info = new OpenApiInfo
        {
            Title = "BabyTabs API",
            Version = "v1",
            Description =
                "Contract for BabyTabs clients. Authentication is the `babytabs_auth` session " +
                "cookie set by `POST /api/v1/auth/verify`. Every mutating endpoint also needs the " +
                "`X-CSRF-TOKEN` header, holding the token from `GET /api/v1/auth/antiforgery` " +
                "(which also sets the matching antiforgery cookie). Errors are RFC 9457 problem " +
                "details unless a response says otherwise; field validation failures are `422` " +
                "with an `errors` map. Instants are ISO-8601 UTC; calendar days (`YYYY-MM-DD`) are " +
                "Europe/Stockholm days."
        };

        // The server URL is the request's own host, so it differs per environment and test run.
        // Clients configure their base URL; the paths below are absolute from the origin.
        document.Servers = [];

        var paths = new OpenApiPaths();
        foreach (var (path, item) in document.Paths
            .Select(pair => (Path: Rewrite(pair.Key), Item: pair.Value))
            .Concat(HealthPaths())
            .OrderBy(pair => pair.Path, StringComparer.Ordinal))
        {
            paths.Add(path, item);
        }

        document.Paths = paths;

        document.Components ??= new OpenApiComponents();
        document.Components.SecuritySchemes = new Dictionary<string, IOpenApiSecurityScheme>
        {
            [OpenApiSecuritySchemes.CookieAuth] = new OpenApiSecurityScheme
            {
                Type = SecuritySchemeType.ApiKey,
                In = ParameterLocation.Cookie,
                Name = AuthCookie.Name,
                Description = "Session cookie issued by `POST /api/v1/auth/verify`; 30-day sliding expiry."
            }
        };

        if (document.Components.Schemas is { } schemas)
        {
            foreach (var (name, schema) in schemas)
            {
                if (name.EndsWith(RequestSchemaSuffix, StringComparison.Ordinal))
                {
                    RelaxNullableRequestProperties(schema);
                }
            }

            document.Components.Schemas = schemas
                .OrderBy(pair => pair.Key, StringComparer.Ordinal)
                .ToDictionary(pair => pair.Key, pair => pair.Value);
        }

        return Task.CompletedTask;
    }

    // The generator marks every record constructor parameter required. That holds for responses,
    // which always carry every property (null included), but a request may omit a nullable
    // property: System.Text.Json binds it as null, which each request DTO documents as "absent"
    // (e.g. LogBottleRequest.FedAt defaults to now). Non-nullable properties stay required — an
    // omitted one binds its default (false, 0), which is rarely what the client meant.
    private static void RelaxNullableRequestProperties(IOpenApiSchema schema)
    {
        if (schema is not OpenApiSchema { Required: { } required, Properties: { } properties })
        {
            return;
        }

        foreach (var (property, propertySchema) in properties)
        {
            if (IsNullable(propertySchema))
            {
                _ = required.Remove(property);
            }
        }
    }

    private static bool IsNullable(IOpenApiSchema schema) =>
        (schema.Type is { } type && type.HasFlag(JsonSchemaType.Null)) ||
        (schema.OneOf?.Any(option => option.Type == JsonSchemaType.Null) ?? false);

    private static string Rewrite(string path) =>
        path.StartsWith(VersionTemplatePrefix, StringComparison.Ordinal)
            ? string.Concat(V1Prefix, path.AsSpan(VersionTemplatePrefix.Length))
            : path;

    private static IEnumerable<(string Path, IOpenApiPathItem Item)> HealthPaths()
    {
        yield return (
            $"{V1Prefix}health/live",
            HealthPath("Liveness: the process is up. Anonymous and free of database work."));
        yield return (
            $"{V1Prefix}health/ready",
            HealthPath("Readiness: the database is reachable."));
    }

    private static OpenApiPathItem HealthPath(string summary) => new()
    {
        Operations = new Dictionary<HttpMethod, OpenApiOperation>
        {
            [HttpMethod.Get] = new()
            {
                Tags = new HashSet<OpenApiTagReference> { new("Health") },
                Summary = summary,
                Responses = new OpenApiResponses
                {
                    ["200"] = PlainText("Healthy"),
                    ["503"] = PlainText("Unhealthy")
                }
            }
        }
    };

    private static OpenApiResponse PlainText(string description) => new()
    {
        Description = description,
        Content = new Dictionary<string, OpenApiMediaType>
        {
            ["text/plain"] = new() { Schema = new OpenApiSchema { Type = JsonSchemaType.String } }
        }
    };
}
