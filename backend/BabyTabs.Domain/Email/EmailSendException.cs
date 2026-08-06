namespace BabyTabs.Domain.Email;

/// <summary>
/// An email could not be handed to the delivery provider. Thrown rather than returned as a
/// <see cref="Common.Result{TValue}"/> because it is an infrastructure failure, not an expected
/// domain outcome — the caller's job is to surface it, not to branch on it.
/// </summary>
public sealed class EmailSendException : Exception
{
    /// <summary>Initializes a new instance of the <see cref="EmailSendException"/> class.</summary>
    public EmailSendException()
        : base("The email could not be sent.")
    {
    }

    /// <summary>Initializes a new instance of the <see cref="EmailSendException"/> class with a message.</summary>
    public EmailSendException(string message)
        : base(message)
    {
    }

    /// <summary>Initializes a new instance of the <see cref="EmailSendException"/> class with a message and inner exception.</summary>
    public EmailSendException(string message, Exception innerException)
        : base(message, innerException)
    {
    }
}
