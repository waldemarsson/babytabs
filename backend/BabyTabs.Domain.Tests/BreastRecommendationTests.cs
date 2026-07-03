namespace BabyTabs.Domain.Tests;

using BabyTabs.Domain.Events;

/// <summary>Unit tests for the "Better MVP rule" breast-recommendation algorithm (mvp.md §8.4).</summary>
public class BreastRecommendationTests
{
    private static readonly DateTimeOffset Start = new(2026, 7, 2, 14, 0, 0, TimeSpan.Zero);

    /// <summary>No previous session → no suggestion.</summary>
    [Fact]
    public void Recommend_Should_ReturnNull_WhenNoPreviousSession() => Assert.Null(BreastRecommendation.Recommend(null));

    /// <summary>No previous session (empty segments) → no suggestion.</summary>
    [Fact]
    public void Recommend_Should_ReturnNull_WhenSegmentsEmpty()
    {
        var data = new BreastFeedData([]);

        Assert.Null(BreastRecommendation.Recommend(data));
    }

    /// <summary>Previous session used left only → recommend right.</summary>
    [Fact]
    public void Recommend_Should_ReturnRight_WhenPreviousSessionUsedLeftOnly()
    {
        var data = new BreastFeedData([Segment("left", Start, Start.AddMinutes(12))]);

        Assert.Equal("right", BreastRecommendation.Recommend(data));
    }

    /// <summary>Previous session used right only → recommend left.</summary>
    [Fact]
    public void Recommend_Should_ReturnLeft_WhenPreviousSessionUsedRightOnly()
    {
        var data = new BreastFeedData([Segment("right", Start, Start.AddMinutes(12))]);

        Assert.Equal("left", BreastRecommendation.Recommend(data));
    }

    /// <summary>Left 12 min / Right 4 min → recommend the side with less time (right), per the
    /// mvp.md §8.4 worked example.</summary>
    [Fact]
    public void Recommend_Should_ReturnSideWithLessTime_WhenBothSidesUsed()
    {
        var data = new BreastFeedData(
        [
            Segment("left", Start, Start.AddMinutes(12)),
            Segment("right", Start.AddMinutes(12), Start.AddMinutes(16))
        ]);

        Assert.Equal("right", BreastRecommendation.Recommend(data));
    }

    /// <summary>Left 8 / Right 8, started left → recommend the opposite of the starting side
    /// (right), per the mvp.md §8.4 worked example.</summary>
    [Fact]
    public void Recommend_Should_ReturnOppositeOfStartingSide_WhenTiedAndStartedLeft()
    {
        var data = new BreastFeedData(
        [
            Segment("left", Start, Start.AddMinutes(8)),
            Segment("right", Start.AddMinutes(8), Start.AddMinutes(16))
        ]);

        Assert.Equal("right", BreastRecommendation.Recommend(data));
    }

    /// <summary>Left 8 / Right 8, started right → recommend the opposite of the starting side (left).</summary>
    [Fact]
    public void Recommend_Should_ReturnOppositeOfStartingSide_WhenTiedAndStartedRight()
    {
        var data = new BreastFeedData(
        [
            Segment("right", Start, Start.AddMinutes(8)),
            Segment("left", Start.AddMinutes(8), Start.AddMinutes(16))
        ]);

        Assert.Equal("left", BreastRecommendation.Recommend(data));
    }

    private static BreastSegment Segment(string side, DateTimeOffset startedAt, DateTimeOffset endedAt) =>
        new(side, startedAt, endedAt);
}
