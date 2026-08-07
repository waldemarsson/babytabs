namespace BabyTabs.Infrastructure.Events;

using System.Text.Json;
using Microsoft.Extensions.Logging;

/// <summary>
/// Defensive JSON (de)serialization for the events table's <c>data</c> column. A single
/// malformed/unexpected row (e.g. hand-seeded test data) must not fail the whole Today/timeline
/// response — parse failures are logged and treated as "no data for this field" rather than
/// thrown.
/// </summary>
internal static class EventDataParsing
{
    /// <summary>Deserializes <paramref name="json"/> as <typeparamref name="TShape"/>, returning
    /// <see langword="null"/> (and logging a warning) on malformed input.</summary>
    public static TShape? TryDeserialize<TShape>(string json, ILogger logger)
        where TShape : class
    {
        try
        {
            return JsonSerializer.Deserialize<TShape>(json, JsonSerializerOptions.Web);
        }
        catch (JsonException ex)
        {
            logger.LogWarning(ex, "Failed to deserialize event data as {Shape}.", typeof(TShape).Name);
            return null;
        }
    }
}
