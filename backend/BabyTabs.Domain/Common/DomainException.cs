namespace BabyTabs.Domain.Common;

/// <summary>
/// Base type for expected, "known" failures carried as data via <see cref="Result{TValue}"/>
/// rather than thrown as control flow — instances are constructed and returned, never thrown or
/// caught. The API layer maps each concrete subtype to an HTTP status + ProblemDetails; the
/// domain itself stays ignorant of HTTP.
/// </summary>
public abstract class DomainException : Exception
{
    /// <summary>Initializes a new instance of the <see cref="DomainException"/> class.</summary>
    protected DomainException()
    {
    }

    /// <summary>Initializes a new instance of the <see cref="DomainException"/> class with a message.</summary>
    protected DomainException(string message)
        : base(message)
    {
    }

    /// <summary>Initializes a new instance of the <see cref="DomainException"/> class with a message and inner exception.</summary>
    protected DomainException(string message, Exception innerException)
        : base(message, innerException)
    {
    }
}
