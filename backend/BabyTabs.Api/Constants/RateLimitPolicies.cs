namespace BabyTabs.Api.Constants;

/// <summary>Named rate-limiting policies.</summary>
public static class RateLimitPolicies
{
    /// <summary>Throttles the unauthenticated login-code request endpoint (anti-spam/enumeration).</summary>
    public const string LoginCodeRequest = "login-code-request";

    /// <summary>
    /// Throttles login-code verification. Six digits are guessable in a way the 256-bit token this
    /// replaced was not: the per-code attempt cap bounds guessing against one issued code, and this
    /// bounds guessing across many.
    /// </summary>
    public const string LoginCodeVerify = "login-code-verify";
}
