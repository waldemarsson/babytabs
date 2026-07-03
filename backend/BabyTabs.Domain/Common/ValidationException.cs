namespace BabyTabs.Domain.Common;

/// <summary>Input failed validation (maps to 422), optionally with per-field failure messages.</summary>
public sealed class ValidationException : DomainException
{
    /// <summary>Initializes a new instance of the <see cref="ValidationException"/> class.</summary>
    public ValidationException()
        : base("The request failed validation.")
    {
    }

    /// <summary>Initializes a new instance of the <see cref="ValidationException"/> class with a message.</summary>
    public ValidationException(string message)
        : base(message)
    {
    }

    /// <summary>Initializes a new instance of the <see cref="ValidationException"/> class with a message and inner exception.</summary>
    public ValidationException(string message, Exception innerException)
        : base(message, innerException)
    {
    }

    /// <summary>Initializes a new instance of the <see cref="ValidationException"/> class with per-field failures.</summary>
    public ValidationException(string message, IReadOnlyDictionary<string, string[]> failures)
        : base(message) => Failures = failures;

    /// <summary>Per-field validation messages, when the failure is field-scoped.</summary>
    public IReadOnlyDictionary<string, string[]>? Failures { get; }

    /// <summary>Builds a validation failure for a single field.</summary>
    public static ValidationException ForField(string field, string message) =>
        new(message, new Dictionary<string, string[]> { [field] = [message] });
}
