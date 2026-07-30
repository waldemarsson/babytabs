namespace BabyTabs.Domain.Tests;

using BabyTabs.Domain.Events;

/// <summary>
/// Exhaustiveness test for <see cref="EventTypeSets"/> (AC9, AC11) — every <see cref="EventType"/>
/// member must be classified into exactly one of <see cref="EventTypeSets.TimelineKinds"/> or
/// <see cref="EventTypeSets.HiddenFromTimelineKinds"/>. This is the test that keeps the Today day
/// timeline's containment honest: a future <see cref="EventType"/> added without updating this
/// classification fails here with an actionable message, instead of silently appearing on (or
/// silently staying off) Today.
/// </summary>
public class EventTypeSetsTests
{
    [Fact]
    public void TimelineKinds_Should_NotBeEmpty() => Assert.NotEmpty(EventTypeSets.TimelineKinds);

    [Fact]
    public void HiddenFromTimelineKinds_Should_NotBeEmpty() => Assert.NotEmpty(EventTypeSets.HiddenFromTimelineKinds);

    [Fact]
    public void TimelineKinds_And_HiddenFromTimelineKinds_Should_NotOverlap()
    {
        var overlap = EventTypeSets.TimelineKinds.Intersect(EventTypeSets.HiddenFromTimelineKinds).ToList();

        Assert.True(
            overlap.Count == 0,
            $"EventTypeSets.TimelineKinds and HiddenFromTimelineKinds both classify: " +
            $"{string.Join(", ", overlap)}. An EventType must belong to exactly one set.");
    }

    [Fact]
    public void EveryEventType_Should_BeClassified_InExactlyOneSet()
    {
        var classified = EventTypeSets.TimelineKinds.Concat(EventTypeSets.HiddenFromTimelineKinds).ToHashSet();

        var unclassified = Enum.GetValues<EventType>().Where(type => !classified.Contains(type)).ToList();

        Assert.True(
            unclassified.Count == 0,
            $"EventType member(s) {string.Join(", ", unclassified)} are not classified in " +
            "EventTypeSets. Add each to EventTypeSets.TimelineKinds (if the Today day timeline " +
            "should show it) or EventTypeSets.HiddenFromTimelineKinds (if it should not) before " +
            "shipping a new EventType member.");
    }
}
