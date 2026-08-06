namespace BabyTabs.Infrastructure.Email;

using System.Globalization;
using System.Net;
using BabyTabs.Domain.Email;

/// <summary>
/// Composes the login-code email. Single source of the copy, so both senders — and the tests —
/// agree on what the user actually receives.
/// </summary>
/// <remarks>
/// Public, unlike the senders it feeds: the API layer composes the message and hands it to
/// <see cref="IEmailSender"/>, which keeps "what we say" separate from "how it is delivered".
/// </remarks>
public static class LoginCodeEmail
{
    /// <summary>Subject line. Deliberately excludes the code: lock-screen previews are shoulder-surfable.</summary>
    public const string Subject = "Your BabyTabs sign-in code";

    /// <summary>Builds the message for a freshly issued code.</summary>
    /// <param name="toEmail">Recipient address.</param>
    /// <param name="code">The raw six-digit code.</param>
    /// <param name="lifetime">How long the code stays valid; stated in the body so the copy can't drift from config.</param>
    public static EmailMessage Build(string toEmail, string code, TimeSpan lifetime)
    {
        var minutes = ((int)lifetime.TotalMinutes).ToString(CultureInfo.InvariantCulture);

        // The leading "<code> is your … code" phrasing is load-bearing: it is the pattern iOS
        // scans mail for to offer the code as a keyboard suggestion above the input. Rewording
        // this sentence silently removes autofill.
        var text =
            $"""
            {code} is your BabyTabs sign-in code.

            Enter it in BabyTabs to sign in. It expires in {minutes} minutes.

            If you requested more than one code, only the newest one works.

            Didn't request this? You can safely ignore this email.
            """;

        var encodedCode = WebUtility.HtmlEncode(code);
        var html =
            $"""
            <p>{encodedCode} is your BabyTabs sign-in code.</p>
            <p style="font-size:32px;font-weight:700;letter-spacing:4px;">{encodedCode}</p>
            <p>Enter it in BabyTabs to sign in. It expires in {WebUtility.HtmlEncode(minutes)} minutes.</p>
            <p>If you requested more than one code, only the newest one works.</p>
            <p>Didn't request this? You can safely ignore this email.</p>
            """;

        return new EmailMessage(toEmail, Subject, html, text);
    }
}
