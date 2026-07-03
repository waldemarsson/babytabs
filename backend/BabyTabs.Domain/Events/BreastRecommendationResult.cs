namespace BabyTabs.Domain.Events;

/// <summary>Recommended next breastfeeding side (<c>"left"</c>/<c>"right"</c>), or
/// <see langword="null"/> when no completed breastfeed sessions exist.</summary>
/// <param name="Side">The recommended side.</param>
public sealed record BreastRecommendationResult(string? Side);
