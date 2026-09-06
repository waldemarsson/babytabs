namespace BabyTabs.Domain.Households;

using BabyTabs.Domain.Common;

/// <summary>
/// What a household chooses to track, and when its vitamin D reminder fires. Presentation
/// configuration for the client's home screen — deliberately <em>not</em> authorization: event
/// endpoints keep accepting writes for a type whose toggle is off, so a stale client, a deep link,
/// or a caregiver already mid-flow never meets a new rejection.
/// </summary>
/// <param name="TrackSleep">Whether sleep is offered on the home screen.</param>
/// <param name="TrackFeed">Whether feeds are offered on the home screen.</param>
/// <param name="TrackDiaper">Whether diapers are offered on the home screen.</param>
/// <param name="TrackVitaminD">Whether vitamin D is offered on the home screen.</param>
/// <param name="TrackDevelopment">
/// Whether the development surface is offered at all — the Today block and the development screen
/// both disappear when this is off, taking the weekly notes and the leaps with them. Unlike the
/// four above it gates a reference feature rather than a logging one, so switching it off hides the
/// surface without touching the leap marks already recorded.
/// </param>
/// <param name="VitaminDWarningEnabled">
/// Whether an unlogged dose warns at all. Independent of <paramref name="TrackVitaminD"/> so a
/// household can keep the tile and drop the nag.
/// </param>
/// <param name="VitaminDWarningHour">
/// The household-local clock hour from which an unlogged dose is flagged late.
/// </param>
public sealed record HouseholdPreferences(
    bool TrackSleep,
    bool TrackFeed,
    bool TrackDiaper,
    bool TrackVitaminD,
    bool TrackDevelopment,
    bool VitaminDWarningEnabled,
    int VitaminDWarningHour)
{
    /// <summary>Lowest accepted value for <see cref="VitaminDWarningHour"/>.</summary>
    public const int MinWarningHour = 0;

    /// <summary>Highest accepted value for <see cref="VitaminDWarningHour"/>.</summary>
    public const int MaxWarningHour = 23;

    /// <summary>
    /// The default hour, matching the fixed 14:00 threshold that shipped before the hour was
    /// configurable — so an untouched household behaves exactly as it did.
    /// </summary>
    public const int DefaultWarningHour = 14;

    /// <summary>
    /// What every household gets until it says otherwise: track everything, warn at 14:00. Also
    /// what each migration backfills onto existing rows, so a newly added preference is invisible
    /// until someone opts out.
    /// </summary>
    public static HouseholdPreferences Default { get; } = new(
        TrackSleep: true,
        TrackFeed: true,
        TrackDiaper: true,
        TrackVitaminD: true,
        TrackDevelopment: true,
        VitaminDWarningEnabled: true,
        VitaminDWarningHour: DefaultWarningHour);

    /// <summary>
    /// Rejects an out-of-range warning hour. The only field that can be wrong — the other six are
    /// booleans, which the model binder has already constrained.
    /// </summary>
    /// <returns>The validation failure, or <see langword="null"/> when the values are acceptable.</returns>
    public ValidationException? Validate() =>
        VitaminDWarningHour is < MinWarningHour or > MaxWarningHour
            ? ValidationException.ForField(
                nameof(VitaminDWarningHour),
                $"Warning hour must be between {MinWarningHour} and {MaxWarningHour}.")
            : null;
}
