namespace BabyTabs.Domain.Common;

/// <summary>A requested resource exists but access is forbidden for the current user (maps to 403).</summary>
public sealed class ForbiddenException : DomainException
{
    /// <summary>Initializes a new instance of the <see cref="ForbiddenException"/> class.</summary>
    public ForbiddenException()
        : base("You do not have permission to access this resource.")
    {
    }

    /// <summary>Initializes a new instance of the <see cref="ForbiddenException"/> class with a message.</summary>
    public ForbiddenException(string message)
        : base(message)
    {
    }

    /// <summary>Initializes a new instance of the <see cref="ForbiddenException"/> class with a message and inner exception.</summary>
    public ForbiddenException(string message, Exception innerException)
        : base(message, innerException)
    {
    }
}
