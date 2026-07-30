namespace BabyTabs.Domain.Events;

/// <summary>
/// Shape stored in <see cref="BabyEvent.Data"/> for <see cref="EventType.Weight"/> events — a
/// single integer measurement in grams. Grams throughout, per the weight-tracking spec's "no
/// floating-point weight anywhere in the stack" constraint.
/// </summary>
/// <param name="Grams">The measured weight in grams.</param>
public sealed record WeightData(int Grams);
