namespace BabyTabs.Api.Http;

/// <summary>
/// Marks an endpoint guarded by <see cref="AntiforgeryEndpointFilter"/>. Endpoint filters are not
/// endpoint metadata, so without this marker the OpenAPI document could not tell which operations
/// need the <c>X-CSRF-TOKEN</c> header.
/// </summary>
internal sealed class RequiresAntiforgeryTokenMetadata
{
    /// <summary>The shared instance; the marker carries no state.</summary>
    public static RequiresAntiforgeryTokenMetadata Instance { get; } = new();

    private RequiresAntiforgeryTokenMetadata()
    {
    }
}
