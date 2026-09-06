namespace BabyTabs.Domain.Leaps;

/// <summary>
/// A caregiver's own judgement about a development leap, which overrides whatever the client's
/// age-derived window says. Stored as a string (see the EF conversion in <c>AppDbContext</c>) so
/// the persisted value stays readable and reordering the enum can never re-label existing rows.
/// </summary>
/// <remarks>
/// There is deliberately no <c>NotStarted</c> member. The absence of a row <em>is</em> "no opinion
/// recorded", which keeps the table holding only what a person actually said and lets the client
/// fall back to the derived status; a third member would give the same state two representations.
/// </remarks>
public enum LeapMark
{
    /// <summary>The caregiver says this leap is happening now, whatever the calendar says.</summary>
    InProgress,

    /// <summary>The caregiver says this leap is behind them. Removes it from the Today card even
    /// while its derived window is still open.</summary>
    Completed
}
