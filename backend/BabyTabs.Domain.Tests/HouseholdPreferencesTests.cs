namespace BabyTabs.Domain.Tests;

using BabyTabs.Domain.Households;

/// <summary>
/// Boundary tests for <see cref="HouseholdPreferences"/> — the warning hour is the only field that
/// can be wrong (the other five are booleans the model binder already constrains), and it is
/// asserted here rather than only through the endpoint so the rule survives the API being
/// reshaped.
/// </summary>
public class HouseholdPreferencesTests
{
    [Theory]
    [InlineData(0)]
    [InlineData(14)]
    [InlineData(23)]
    public void Validate_Should_AcceptAnHourInRange(int hour) =>
        Assert.Null(Preferences(hour).Validate());

    [Theory]
    [InlineData(-1)]
    [InlineData(24)]
    [InlineData(int.MinValue)]
    [InlineData(int.MaxValue)]
    public void Validate_Should_RejectAnHourOutOfRange(int hour) =>
        Assert.NotNull(Preferences(hour).Validate());

    [Fact]
    public void Validate_Should_NameTheOffendingField()
    {
        // The failure is field-scoped so the API renders it as an HttpValidationProblemDetails the
        // client can attribute to the hour control rather than to the request as a whole.
        var failure = Preferences(24).Validate();

        Assert.NotNull(failure);
        Assert.NotNull(failure.Failures);
        Assert.Contains(nameof(HouseholdPreferences.VitaminDWarningHour), failure.Failures.Keys);
    }

    [Fact]
    public void Default_Should_TrackEverythingAndWarnAtFourteen()
    {
        // The pre-configurability behavior, preserved exactly: an untouched household must not
        // notice that the hour became settable. Also what the migration backfills onto existing
        // rows, so this doubles as the contract that change is invisible.
        var defaults = HouseholdPreferences.Default;

        Assert.True(defaults.TrackSleep);
        Assert.True(defaults.TrackFeed);
        Assert.True(defaults.TrackDiaper);
        Assert.True(defaults.TrackVitaminD);
        Assert.True(defaults.TrackDevelopment);
        Assert.True(defaults.VitaminDWarningEnabled);
        Assert.Equal(14, defaults.VitaminDWarningHour);
        Assert.Null(defaults.Validate());
    }

    private static HouseholdPreferences Preferences(int warningHour) =>
        HouseholdPreferences.Default with { VitaminDWarningHour = warningHour };
}
