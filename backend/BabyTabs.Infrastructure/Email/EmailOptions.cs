namespace BabyTabs.Infrastructure.Email;

using System.ComponentModel.DataAnnotations;

/// <summary>
/// Email delivery settings, bound from the <c>Email</c> config section. Leaving
/// <see cref="ApiKey"/> unset is a supported mode, not a misconfiguration: it selects the
/// log-only sender used for local development and tests.
/// </summary>
public sealed class EmailOptions : IValidatableObject
{
    /// <summary>Configuration section these options bind to.</summary>
    public const string SectionKey = "Email";

    /// <summary>
    /// Resend API key. Supplied as the <c>Email__ApiKey</c> container environment variable in
    /// deployed environments and absent locally; never committed, and never written to a log.
    /// </summary>
    public string? ApiKey { get; init; }

    /// <summary>
    /// Sender address. Its domain must be the domain verified in Resend — <c>example.com</c>
    /// publishes DMARC with strict alignment (<c>adkim=s</c>), so a mismatch between the signing
    /// domain and this address gets the mail quarantined rather than bounced.
    /// </summary>
    [EmailAddress]
    public string? FromAddress { get; init; }

    /// <summary>Display name shown alongside <see cref="FromAddress"/>.</summary>
    public string FromName { get; init; } = "BabyTabs";

    /// <summary>True when a provider key is present, i.e. real mail can be sent.</summary>
    public bool IsConfigured => !string.IsNullOrWhiteSpace(ApiKey);

    /// <inheritdoc />
    public IEnumerable<ValidationResult> Validate(ValidationContext validationContext)
    {
        // Only meaningful once a key is present: without one nothing is sent, so demanding a
        // sender address would break local development for no benefit.
        if (IsConfigured && string.IsNullOrWhiteSpace(FromAddress))
        {
            yield return new ValidationResult(
                $"{nameof(FromAddress)} is required when {nameof(ApiKey)} is set.",
                [nameof(FromAddress)]);
        }
    }
}
