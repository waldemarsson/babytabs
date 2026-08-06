namespace BabyTabs.Domain.Auth;

/// <summary>
/// The one definition of what makes two spellings of an address the same account.
/// </summary>
/// <remarks>
/// Shared rather than duplicated because anything keyed on an address — the account lookup, and
/// the per-address limit on how often a login code can be requested — has to agree. If the limiter
/// keyed on the raw string while the account lookup lower-cased it, requesting for
/// <c>Ada@example.com</c> and <c>ada@example.com</c> would fill two buckets and mail one mailbox.
/// </remarks>
public static class EmailAddress
{
    /// <summary>Trims surrounding whitespace and lower-cases, giving the stored account key.</summary>
    public static string Normalize(string email) => email.Trim().ToLowerInvariant();
}
