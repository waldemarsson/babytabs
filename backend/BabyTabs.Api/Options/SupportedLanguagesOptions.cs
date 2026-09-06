namespace BabyTabs.Api.Options;

using System.ComponentModel.DataAnnotations;

/// <summary>
/// The set of language codes accepted by <c>PATCH /auth/me</c>, bound from the
/// <c>SupportedLanguages</c> config section. Must be kept in sync with the locales registered in
/// the frontend's <c>frontend/src/lib/i18n/state.svelte.ts</c>.
/// </summary>
public sealed class SupportedLanguagesOptions
{
    /// <summary>Configuration section these options bind to.</summary>
    public const string SectionKey = "SupportedLanguages";

    /// <summary>
    /// Accepted language codes. The default matches what <c>appsettings.json</c> configures and
    /// what the frontend ships dictionaries for; it is a fallback for a host with no
    /// <c>SupportedLanguages</c> section at all, not an independent source of truth.
    /// </summary>
    [MinLength(1)]
    public IReadOnlyList<string> Languages { get; init; } = ["en", "sv"];
}
