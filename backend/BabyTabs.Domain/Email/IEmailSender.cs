namespace BabyTabs.Domain.Email;

/// <summary>Delivers outbound email. The only seam between the app and an email provider.</summary>
public interface IEmailSender
{
    /// <summary>Sends <paramref name="message"/>, returning normally once the provider accepts it.</summary>
    /// <param name="message">The message to deliver.</param>
    /// <param name="cancellationToken">Cancels the send.</param>
    /// <exception cref="EmailSendException">
    /// The provider rejected the message, was unreachable, or did not answer in time. Acceptance is
    /// not delivery: a provider can accept a message it later fails to deliver, and no exception
    /// reports that.
    /// </exception>
    public Task SendAsync(EmailMessage message, CancellationToken cancellationToken = default);
}
