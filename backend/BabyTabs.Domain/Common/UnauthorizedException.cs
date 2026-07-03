namespace BabyTabs.Domain.Common;

/// <summary>Credentials/token missing or invalid (maps to 401).</summary>
public sealed class UnauthorizedException : DomainException
{
    /// <summary>Initializes a new instance of the <see cref="UnauthorizedException"/> class.</summary>
    public UnauthorizedException()
        : base("Authentication is required or the supplied credentials are invalid.")
    {
    }

    /// <summary>Initializes a new instance of the <see cref="UnauthorizedException"/> class with a message.</summary>
    public UnauthorizedException(string message)
        : base(message)
    {
    }

    /// <summary>Initializes a new instance of the <see cref="UnauthorizedException"/> class with a message and inner exception.</summary>
    public UnauthorizedException(string message, Exception innerException)
        : base(message, innerException)
    {
    }
}
