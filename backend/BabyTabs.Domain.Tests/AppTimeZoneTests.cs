namespace BabyTabs.Domain.Tests;

using BabyTabs.Domain.Common;

/// <summary>
/// Behavior of <see cref="AppTimeZone"/> — the backend's sole authority on which calendar day an
/// instant belongs to. The DST cases are the point: 2026-03-29 is a 23-hour Stockholm day and
/// 2026-10-25 is a 25-hour one, so any implementation that derives the day end by adding 24 hours
/// to the start fails here rather than in production twice a year.
/// </summary>
public class AppTimeZoneTests
{
    private static readonly DateOnly SummerDate = new(2026, 7, 15);
    private static readonly DateOnly WinterDate = new(2026, 1, 15);
    private static readonly DateOnly SpringForwardDate = new(2026, 3, 29);
    private static readonly DateOnly FallBackDate = new(2026, 10, 25);

    [Fact]
    public void DayRange_Should_StartAt2200PreviousUtcDay_When_SummerDate()
    {
        var (start, end) = AppTimeZone.DayRange(SummerDate);

        Assert.Equal(new DateTimeOffset(2026, 7, 14, 22, 0, 0, TimeSpan.Zero), start);
        Assert.Equal(new DateTimeOffset(2026, 7, 15, 22, 0, 0, TimeSpan.Zero), end);
        Assert.Equal(TimeSpan.FromHours(24), end - start);
    }

    [Fact]
    public void DayRange_Should_StartAt2300PreviousUtcDay_When_WinterDate()
    {
        var (start, end) = AppTimeZone.DayRange(WinterDate);

        Assert.Equal(new DateTimeOffset(2026, 1, 14, 23, 0, 0, TimeSpan.Zero), start);
        Assert.Equal(new DateTimeOffset(2026, 1, 15, 23, 0, 0, TimeSpan.Zero), end);
        Assert.Equal(TimeSpan.FromHours(24), end - start);
    }

    [Fact]
    public void DayRange_Should_Span23Hours_When_SpringForwardDate()
    {
        var (start, end) = AppTimeZone.DayRange(SpringForwardDate);

        Assert.Equal(new DateTimeOffset(2026, 3, 28, 23, 0, 0, TimeSpan.Zero), start);
        Assert.Equal(new DateTimeOffset(2026, 3, 29, 22, 0, 0, TimeSpan.Zero), end);
        Assert.Equal(TimeSpan.FromHours(23), end - start);
    }

    [Fact]
    public void DayRange_Should_Span25Hours_When_FallBackDate()
    {
        var (start, end) = AppTimeZone.DayRange(FallBackDate);

        Assert.Equal(new DateTimeOffset(2026, 10, 24, 22, 0, 0, TimeSpan.Zero), start);
        Assert.Equal(new DateTimeOffset(2026, 10, 25, 23, 0, 0, TimeSpan.Zero), end);
        Assert.Equal(TimeSpan.FromHours(25), end - start);
    }

    [Theory]
    [MemberData(nameof(AdjacentDatePairs))]
    public void DayRange_Should_BeHalfOpen_When_DatesAreAdjacent(DateOnly date)
    {
        var (_, end) = AppTimeZone.DayRange(date);
        var (nextStart, _) = AppTimeZone.DayRange(date.AddDays(1));

        Assert.Equal(nextStart, end);
    }

    [Theory]
    [MemberData(nameof(AdjacentDatePairs))]
    public void ToAppDate_Should_SplitAtMidnight_When_InstantsStraddleTheDayEnd(DateOnly date)
    {
        var (_, end) = AppTimeZone.DayRange(date);

        Assert.Equal(date, AppTimeZone.ToAppDate(end.AddMilliseconds(-1)));
        Assert.Equal(date.AddDays(1), AppTimeZone.ToAppDate(end));
        Assert.Equal(date.AddDays(1), AppTimeZone.ToAppDate(end.AddMilliseconds(1)));
    }

    [Fact]
    public void ToAppDate_Should_ReturnStockholmDate_When_InstantIsLateInTheUtcDay()
    {
        // 2026-07-15 22:30 UTC is 2026-07-16 00:30 in Stockholm — the window where the UTC date
        // and the app date disagree.
        var instant = new DateTimeOffset(2026, 7, 15, 22, 30, 0, TimeSpan.Zero);

        Assert.Equal(new DateOnly(2026, 7, 16), AppTimeZone.ToAppDate(instant));
    }

    [Fact]
    public void ToAppDate_Should_IgnoreTheOffsetOfTheInstant_When_InstantIsNotUtc()
    {
        var utc = new DateTimeOffset(2026, 7, 15, 22, 30, 0, TimeSpan.Zero);
        var sameInstantElsewhere = utc.ToOffset(TimeSpan.FromHours(12));

        Assert.Equal(AppTimeZone.ToAppDate(utc), AppTimeZone.ToAppDate(sameInstantElsewhere));
    }

    [Fact]
    public void OverlapWithDay_Should_ReturnOnlyTheMinutesInsideTheDay_When_IntervalCrossesBothMidnights()
    {
        var (start, end) = AppTimeZone.DayRange(SummerDate);

        var overlap = AppTimeZone.OverlapWithDay(SummerDate, start.AddHours(-2), end.AddHours(3));

        Assert.Equal(TimeSpan.FromHours(24), overlap);
    }

    [Fact]
    public void OverlapWithDay_Should_ClipTheStart_When_IntervalStartsOnThePreviousDay()
    {
        var (start, _) = AppTimeZone.DayRange(SummerDate);

        Assert.Equal(TimeSpan.FromHours(6), AppTimeZone.OverlapWithDay(SummerDate, start.AddHours(-2), start.AddHours(6)));
        Assert.Equal(TimeSpan.FromHours(2), AppTimeZone.OverlapWithDay(SummerDate.AddDays(-1), start.AddHours(-2), start.AddHours(6)));
    }

    [Fact]
    public void OverlapWithDay_Should_ReturnZero_When_IntervalEndsExactlyAtDayStart()
    {
        var (start, _) = AppTimeZone.DayRange(SummerDate);

        Assert.Equal(TimeSpan.Zero, AppTimeZone.OverlapWithDay(SummerDate, start.AddHours(-2), start));
    }

    [Fact]
    public void OverlapWithDay_Should_ReturnZero_When_IntervalLiesAfterTheDay()
    {
        var (_, end) = AppTimeZone.DayRange(SummerDate);

        Assert.Equal(TimeSpan.Zero, AppTimeZone.OverlapWithDay(SummerDate, end.AddHours(1), end.AddHours(2)));
    }

    [Fact]
    public void OverlapWithDay_Should_ReturnZero_When_EndPrecedesStart()
    {
        var (start, _) = AppTimeZone.DayRange(SummerDate);

        Assert.Equal(TimeSpan.Zero, AppTimeZone.OverlapWithDay(SummerDate, start.AddHours(3), start.AddHours(1)));
    }

    [Theory]
    [MemberData(nameof(DstDates))]
    public void OverlapWithDay_Should_CoverTheWholeDstDay_When_IntervalSpansIt(DateOnly date, int expectedHours)
    {
        var (start, end) = AppTimeZone.DayRange(date);

        Assert.Equal(TimeSpan.FromHours(expectedHours), AppTimeZone.OverlapWithDay(date, start.AddHours(-1), end.AddHours(1)));
    }

    [Fact]
    public void SplitByDay_Should_AttributeEachPartToItsOwnDay_When_IntervalCrossesMidnight()
    {
        var (_, end) = AppTimeZone.DayRange(SummerDate);

        var parts = AppTimeZone.SplitByDay(end.AddMinutes(-10), end.AddMinutes(5));

        Assert.Equal(
            [(SummerDate, TimeSpan.FromMinutes(10)), (SummerDate.AddDays(1), TimeSpan.FromMinutes(5))],
            parts);
    }

    [Fact]
    public void SplitByDay_Should_ReturnOnePart_When_IntervalEndsExactlyAtMidnight()
    {
        var (start, end) = AppTimeZone.DayRange(SummerDate);

        var parts = AppTimeZone.SplitByDay(start.AddHours(20), end);

        Assert.Equal([(SummerDate, TimeSpan.FromHours(4))], parts);
    }

    [Fact]
    public void SplitByDay_Should_ReturnNothing_When_IntervalIsEmpty()
    {
        var (start, _) = AppTimeZone.DayRange(SummerDate);

        Assert.Empty(AppTimeZone.SplitByDay(start, start));
        Assert.Empty(AppTimeZone.SplitByDay(start.AddHours(1), start));
    }

    [Fact]
    public void SplitByDay_Should_SpanSeveralDays_When_IntervalCoversAWholeDstDay()
    {
        var (start, end) = AppTimeZone.DayRange(FallBackDate);

        var parts = AppTimeZone.SplitByDay(start.AddHours(-1), end.AddHours(1));

        Assert.Equal(
            [
                (FallBackDate.AddDays(-1), TimeSpan.FromHours(1)),
                (FallBackDate, TimeSpan.FromHours(25)),
                (FallBackDate.AddDays(1), TimeSpan.FromHours(1)),
            ],
            parts);
    }

    [Fact]
    public void EnsureAvailable_Should_NotThrow() => AppTimeZone.EnsureAvailable();

    [Fact]
    public void Id_Should_BeTheStockholmIanaId() => Assert.Equal("Europe/Stockholm", AppTimeZone.Id);

    public static TheoryData<DateOnly, int> DstDates() =>
        new() { { SpringForwardDate, 23 }, { FallBackDate, 25 } };

    public static TheoryData<DateOnly> AdjacentDatePairs() =>
        [SummerDate, WinterDate, SpringForwardDate.AddDays(-1), SpringForwardDate, FallBackDate.AddDays(-1), FallBackDate];
}
