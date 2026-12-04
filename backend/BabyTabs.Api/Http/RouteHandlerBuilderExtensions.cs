namespace BabyTabs.Api.Http;

/// <summary>Endpoint conventions shared by the API's route handlers.</summary>
public static class RouteHandlerBuilderExtensions
{
    /// <summary>
    /// Requires a valid antiforgery token in the <c>X-CSRF-TOKEN</c> header, answering
    /// <c>400</c> ProblemDetails without one, and records that in the endpoint's metadata so the
    /// OpenAPI document declares the header.
    /// </summary>
    public static RouteHandlerBuilder RequireAntiforgeryToken(this RouteHandlerBuilder builder) =>
        builder
            .AddEndpointFilter<AntiforgeryEndpointFilter>()
            .WithMetadata(RequiresAntiforgeryTokenMetadata.Instance)
            .ProducesProblem(StatusCodes.Status400BadRequest);
}
