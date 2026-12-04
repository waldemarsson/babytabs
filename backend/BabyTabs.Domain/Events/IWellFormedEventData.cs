namespace BabyTabs.Domain.Events;

/// <summary>
/// An event data shape that JSON can deserialize without error and still leave unusable — for
/// example with a non-nullable collection missing. Readers treat a shape that is not well formed
/// like one that failed to parse.
/// </summary>
public interface IWellFormedEventData
{
    /// <summary>Whether every member the shape's readers dereference is present.</summary>
    /// <remarks>A method rather than a property, so it is never serialized into the row.</remarks>
    public bool IsWellFormed();
}
