namespace BabyTabs.Api.Constants;

/// <summary>Antiforgery (CSRF) configuration constants.</summary>
public static class AntiforgeryConstants
{
    /// <summary>Header the SPA sends the antiforgery request token in.</summary>
    public const string HeaderName = "X-CSRF-TOKEN";
}
