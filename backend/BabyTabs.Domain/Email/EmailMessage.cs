namespace BabyTabs.Domain.Email;

/// <summary>A single outbound email, independent of how it is delivered.</summary>
/// <param name="To">Recipient address.</param>
/// <param name="Subject">Subject line.</param>
/// <param name="HtmlBody">HTML body; every interpolated value must already be HTML-encoded.</param>
/// <param name="TextBody">Plain-text body, for clients that don't render HTML.</param>
public sealed record EmailMessage(string To, string Subject, string HtmlBody, string TextBody);
