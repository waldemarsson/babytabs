namespace BabyTabs.Infrastructure.Email;

using BabyTabs.Domain.Email;
using Microsoft.Extensions.Logging;

/// <summary>
/// Writes outbound mail to the app log instead of sending it. Selected when no Resend API key is
/// configured, which is the normal state for local development and the integration test suite —
/// the developer reads the login code out of the console.
/// </summary>
/// <remarks>
/// This deliberately logs a live credential, which is only acceptable because it is unreachable
/// whenever a key is configured. Registration, not environment name, is what guarantees that
/// (see <c>DependencyInjection</c>).
/// </remarks>
internal sealed class LoggingEmailSender(ILogger<LoggingEmailSender> logger) : IEmailSender
{
    /// <inheritdoc />
    public Task SendAsync(EmailMessage message, CancellationToken cancellationToken = default)
    {
        logger.LogInformation(
            "Email not sent (no Resend API key configured). To: {To}; Subject: {Subject}\n{Body}",
            message.To,
            message.Subject,
            message.TextBody);

        return Task.CompletedTask;
    }
}
