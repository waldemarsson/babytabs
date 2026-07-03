namespace BabyTabs.Domain.Common;

/// <summary>A rule/state conflict prevents the operation (maps to 409).</summary>
public sealed class ConflictException : DomainException
{
    /// <summary>Initializes a new instance of the <see cref="ConflictException"/> class.</summary>
    public ConflictException()
        : base("The request conflicts with the current state of the resource.")
    {
    }

    /// <summary>Initializes a new instance of the <see cref="ConflictException"/> class with a message.</summary>
    public ConflictException(string message)
        : base(message)
    {
    }

    /// <summary>Initializes a new instance of the <see cref="ConflictException"/> class with a message and inner exception.</summary>
    public ConflictException(string message, Exception innerException)
        : base(message, innerException)
    {
    }
}
