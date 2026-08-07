namespace BabyTabs.Infrastructure.Persistence;

using Microsoft.Data.Sqlite;
using Microsoft.EntityFrameworkCore;

/// <summary>Classifies SQLite unique constraint errors by their exact ordered column list.</summary>
internal static class SqliteConstraintErrors
{
    /// <summary>SQLite extended error code for UNIQUE constraint violation.</summary>
    private const int SqliteConstraintUnique = 2067; // SQLITE_CONSTRAINT_UNIQUE
    private const string UniqueConstraintMarker = "UNIQUE constraint failed: ";

    /// <summary>Determines whether the exception is a unique violation for the exact columns.</summary>
    internal static bool IsUniqueViolation(DbUpdateException exception, string constrainedColumns)
    {
        if (exception.InnerException is not SqliteException sqliteEx)
        {
            return false;
        }

        // SqliteErrorCode 19 = CONSTRAINT, SqliteExtendedErrorCode 2067 = CONSTRAINT_UNIQUE
        if (sqliteEx.SqliteExtendedErrorCode != SqliteConstraintUnique)
        {
            return false;
        }

        var markerIndex = sqliteEx.Message.IndexOf(UniqueConstraintMarker, StringComparison.Ordinal);
        if (markerIndex < 0)
        {
            return false;
        }

        var valueStart = markerIndex + UniqueConstraintMarker.Length;
        var valueEnd = sqliteEx.Message.IndexOf('\'', valueStart);
        if (valueEnd < 0)
        {
            valueEnd = sqliteEx.Message.Length;
        }

        var actualColumns = sqliteEx.Message[valueStart..valueEnd].TrimEnd('.', ' ');
        return string.Equals(actualColumns, constrainedColumns, StringComparison.Ordinal);
    }

    /// <summary>Determines whether the exception matches any exact ordered column list.</summary>
    internal static bool IsUniqueViolationAny(DbUpdateException exception, params string[] constrainedColumnSets) =>
        constrainedColumnSets.Any(columns => IsUniqueViolation(exception, columns));
}
