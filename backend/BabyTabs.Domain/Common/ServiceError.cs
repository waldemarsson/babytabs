namespace BabyTabs.Domain.Common;

/// <summary>
/// An expected failure as data (not an exception): a <see cref="ErrorCode"/> classification, a
/// human-readable <see cref="Detail"/>, and optional per-field validation <see cref="Failures"/>.
/// </summary>
public sealed record ServiceError(
    ErrorCode Code,
    string Detail,
    IReadOnlyDictionary<string, string[]>? Failures = null)
{
    /// <summary>Builds a <see cref="ErrorCode.Validation"/> error for a single field.</summary>
    public static ServiceError Validation(string field, string message) =>
        new(ErrorCode.Validation, message, new Dictionary<string, string[]> { [field] = [message] });

    /// <summary>Builds an <see cref="ErrorCode.Unauthorized"/> error.</summary>
    public static ServiceError Unauthorized(string detail) => new(ErrorCode.Unauthorized, detail);

    /// <summary>Builds a <see cref="ErrorCode.NotFound"/> error.</summary>
    public static ServiceError NotFound(string detail) => new(ErrorCode.NotFound, detail);
}
