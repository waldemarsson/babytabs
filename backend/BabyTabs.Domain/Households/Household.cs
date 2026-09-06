namespace BabyTabs.Domain.Households;

/// <summary>A household groups caregivers and babies into one shared timeline space.</summary>
public sealed record Household
{
    /// <summary>Surrogate primary key.</summary>
    public Guid Id { get; init; } = Guid.NewGuid();

    /// <summary>
    /// Join code displayed to caregivers. Mutable because invite rotation replaces this value.
    /// </summary>
    public required string InviteCode { get; set; }

    /// <summary>UTC creation timestamp.</summary>
    public DateTimeOffset CreatedAt { get; init; } = DateTimeOffset.UtcNow;

    /// <summary>Whether the household tracks sleep. See <see cref="HouseholdPreferences"/>.</summary>
    public bool TrackSleep { get; set; } = HouseholdPreferences.Default.TrackSleep;

    /// <summary>Whether the household tracks feeds.</summary>
    public bool TrackFeed { get; set; } = HouseholdPreferences.Default.TrackFeed;

    /// <summary>Whether the household tracks diapers.</summary>
    public bool TrackDiaper { get; set; } = HouseholdPreferences.Default.TrackDiaper;

    /// <summary>Whether the household tracks vitamin D.</summary>
    public bool TrackVitaminD { get; set; } = HouseholdPreferences.Default.TrackVitaminD;

    /// <summary>Whether the household shows development leaps.</summary>
    public bool TrackDevelopment { get; set; } = HouseholdPreferences.Default.TrackDevelopment;

    /// <summary>Whether an unlogged vitamin D dose warns at all.</summary>
    public bool VitaminDWarningEnabled { get; set; } = HouseholdPreferences.Default.VitaminDWarningEnabled;

    /// <summary>Clock hour from which an unlogged vitamin D dose is flagged late.</summary>
    public int VitaminDWarningHour { get; set; } = HouseholdPreferences.Default.VitaminDWarningHour;

    /// <summary>Projects the seven persisted columns into the value record the domain passes around.</summary>
    public HouseholdPreferences ToPreferences() =>
        new(
            TrackSleep,
            TrackFeed,
            TrackDiaper,
            TrackVitaminD,
            TrackDevelopment,
            VitaminDWarningEnabled,
            VitaminDWarningHour);

    /// <summary>Copies a validated preference set onto this household.</summary>
    public void ApplyPreferences(HouseholdPreferences preferences)
    {
        TrackSleep = preferences.TrackSleep;
        TrackFeed = preferences.TrackFeed;
        TrackDiaper = preferences.TrackDiaper;
        TrackVitaminD = preferences.TrackVitaminD;
        TrackDevelopment = preferences.TrackDevelopment;
        VitaminDWarningEnabled = preferences.VitaminDWarningEnabled;
        VitaminDWarningHour = preferences.VitaminDWarningHour;
    }
}
