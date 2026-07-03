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

    /// <summary>Peeks the <c>feedType</c> discriminator without fully deserializing, so the caller
    /// can pick between bottle and breastfeed shapes.</summary>
    public static string? TryGetFeedType(string json, ILogger logger)
    {
        try
        {
            using var document = JsonDocument.Parse(json);
            return document.RootElement.TryGetProperty("feedType", out var value) ? value.GetString() : null;
        }
        catch (JsonException ex)
        {
            logger.LogWarning(ex, "Failed to parse event data as JSON.");
            return null;
        }
    }
}
