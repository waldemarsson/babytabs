namespace BabyTabs.Infrastructure.Email;

using System.Globalization;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json.Serialization;
using BabyTabs.Domain.Email;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;

/// <summary>
/// Sends mail through Resend's HTTP API. One JSON POST with a bearer token, so it uses a typed
/// <see cref="HttpClient"/> directly rather than the SDK.
/// </summary>
/// <remarks>
/// No resilience handler, by design: <c>POST /emails</c> is not idempotent, and the repo's own
/// guidance (ref 03) says not to retry non-idempotent requests — a retry on a timeout that
/// actually succeeded sends the user a second code and invalidates the first. That leaves the
/// timeout configured on the client as the whole resilience story, which is the intent.
/// </remarks>
internal sealed class ResendEmailSender(
    HttpClient httpClient,
    IOptions<EmailOptions> options,
    ILogger<ResendEmailSender> logger) : IEmailSender
{
    /// <inheritdoc />
    public async Task SendAsync(EmailMessage message, CancellationToken cancellationToken = default)
    {
        var settings = options.Value;
        var payload = new ResendEmailRequest(
            From: $"{settings.FromName} <{settings.FromAddress}>",
            To: [message.To],
            Subject: message.Subject,
            Html: message.HtmlBody,
            Text: message.TextBody);

        // The bearer token is attached per request rather than baked into the client's default
        // headers at registration: it keeps the whole transport — URL, auth, body — in one place
        // the unit tests can assert on, and it means a rotated key takes effect without a restart.
        using var request = new HttpRequestMessage(HttpMethod.Post, "emails")
        {
            Content = JsonContent.Create(payload),
            Headers = { Authorization = new AuthenticationHeaderValue("Bearer", settings.ApiKey) }
        };

        HttpResponseMessage response;
        try
        {
            response = await httpClient.SendAsync(request, cancellationToken);
        }
        catch (HttpRequestException ex)
        {
            throw new EmailSendException("Resend was unreachable.", ex);
        }
        catch (TaskCanceledException ex) when (!cancellationToken.IsCancellationRequested)
        {
            // The client's own timeout, not the caller cancelling — a caller-driven cancel must
            // stay a cancellation so the request pipeline can unwind normally.
            throw new EmailSendException("Resend did not respond in time.", ex);
        }

        using (response)
        {
            if (response.IsSuccessStatusCode)
            {
                return;
            }

            // Resend's error body explains *why* (unverified domain, bad key, malformed
            // recipient) and is worth logging; the message we sent is not, since it carries the
            // login code. The API key lives in a header and never reaches either.
            var reason = await response.Content.ReadAsStringAsync(cancellationToken);
            logger.LogError(
                "Resend rejected the message with {StatusCode}: {Reason}",
                (int)response.StatusCode,
                reason);

            throw new EmailSendException(string.Create(
                CultureInfo.InvariantCulture,
                $"Resend rejected the message with status {(int)response.StatusCode}."));
        }
    }

    /// <summary>Resend's <c>POST /emails</c> payload; property names match its JSON contract.</summary>
    private sealed record ResendEmailRequest(
        [property: JsonPropertyName("from")] string From,
        [property: JsonPropertyName("to")] string[] To,
        [property: JsonPropertyName("subject")] string Subject,
        [property: JsonPropertyName("html")] string Html,
        [property: JsonPropertyName("text")] string Text);
}
