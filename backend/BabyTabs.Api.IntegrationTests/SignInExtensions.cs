namespace BabyTabs.Api.IntegrationTests;

using System.Net.Http.Json;
using BabyTabs.Api.Auth;

/// <summary>
/// The two-step sign-in every test class needs, in one place. Each file used to inline
/// request → read the token off the response → verify; the response no longer carries a
/// credential, so the code now comes from the captured email and the sequence is worth sharing.
/// </summary>
internal static class SignInExtensions
{
    /// <summary>
    /// Requests a login code for <paramref name="email"/> and exchanges it for a session on
    /// <paramref name="client"/>, leaving the auth cookie in that client's cookie container.
    /// </summary>
    /// <returns>The verify response, so callers can assert on it.</returns>
    public static async Task<HttpResponseMessage> SignInAsync(
        this HttpClient client,
        AuthApiFactory factory,
        string email,
        CancellationToken cancellationToken = default)
    {
        var requestCode = await client.PostAsJsonAsync(
            "/api/v1/auth/request-code",
            new RequestCodeRequest(email),
            cancellationToken);
        _ = requestCode.EnsureSuccessStatusCode();

        return await client.PostAsJsonAsync(
            "/api/v1/auth/verify",
            new VerifyRequest(email, factory.Emails.LastCodeTo(email)),
            cancellationToken);
    }
}
