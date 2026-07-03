namespace BabyTabs.Domain.Common;

/// <summary>
/// Stable, transport-agnostic classification of an expected failure. The API layer maps each
/// code to an HTTP status + ProblemDetails; the domain stays ignorant of HTTP.
/// </summary>
public enum ErrorCode
{
    /// <summary>Input failed validation (maps to 400/422).</summary>
    Validation,

    /// <summary>A requested resource does not exist (maps to 404).</summary>
    NotFound,

    /// <summary>Credentials/token missing or invalid (maps to 401).</summary>
    Unauthorized,

    /// <summary>A rule/state conflict prevents the operation (maps to 409).</summary>
    Conflict,
}
