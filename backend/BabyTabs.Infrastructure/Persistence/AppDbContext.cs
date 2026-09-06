namespace BabyTabs.Infrastructure.Persistence;

using BabyTabs.Domain.Auth;
using BabyTabs.Domain.Events;
using BabyTabs.Domain.Households;
using BabyTabs.Domain.Leaps;
using Microsoft.AspNetCore.DataProtection.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Storage.ValueConversion;

/// <summary>EF Core context backing persistence with SQLite.</summary>
internal sealed class AppDbContext(DbContextOptions<AppDbContext> options)
    : DbContext(options), IDataProtectionKeyContext
{
    /// <summary>Accounts.</summary>
    public DbSet<User> Users => Set<User>();

    /// <summary>Outstanding and spent login codes.</summary>
    public DbSet<LoginCode> LoginCodes => Set<LoginCode>();

    /// <summary>Households.</summary>
    public DbSet<Household> Households => Set<Household>();

    /// <summary>Household memberships.</summary>
    public DbSet<HouseholdMember> HouseholdMembers => Set<HouseholdMember>();

    /// <summary>Babies.</summary>
    public DbSet<Baby> Babies => Set<Baby>();

    /// <summary>Logged baby-care events (sleep, feed, diaper).</summary>
    public DbSet<BabyEvent> Events => Set<BabyEvent>();

    /// <summary>Caregiver marks against development leaps. Only leaps someone has an opinion about
    /// have rows; the catalogue itself is client-side content and has no table.</summary>
    public DbSet<BabyLeapMark> BabyLeapMarks => Set<BabyLeapMark>();

    /// <summary>Data Protection key ring, persisted so every instance shares the same keys.</summary>
    public DbSet<DataProtectionKey> DataProtectionKeys => Set<DataProtectionKey>();

    protected override void ConfigureConventions(ModelConfigurationBuilder configurationBuilder)
    {
        // Store all DateTimeOffset as UTC ticks (long) for sortable, lossless persistence.
        _ = configurationBuilder.Properties<DateTimeOffset>()
            .HaveConversion<DateTimeOffsetToUtcTicksConverter>();
        _ = configurationBuilder.Properties<DateTimeOffset?>()
            .HaveConversion<NullableDateTimeOffsetToUtcTicksConverter>();
    }

    protected override void OnModelCreating(ModelBuilder modelBuilder)
    {
        _ = modelBuilder.Entity<User>(entity =>
        {
            _ = entity.HasIndex(u => u.Email).IsUnique();
            _ = entity.Property(u => u.Email).IsRequired();
            _ = entity.Property(u => u.Language).IsRequired().HasDefaultValue("en");
        });

        _ = modelBuilder.Entity<LoginCode>(entity =>
        {
            _ = entity.HasIndex(c => c.UserId);
            _ = entity
                .HasOne(c => c.User)
                .WithMany()
                .HasForeignKey(c => c.UserId)
                .OnDelete(DeleteBehavior.Cascade);
        });

        _ = modelBuilder.Entity<Household>(entity =>
        {
            _ = entity.Property(h => h.InviteCode).IsRequired();
            _ = entity.HasIndex(h => h.InviteCode).IsUnique();

            _ = entity.Property(h => h.TrackSleep)
                .HasDefaultValue(HouseholdPreferences.Default.TrackSleep);
            _ = entity.Property(h => h.TrackFeed)
                .HasDefaultValue(HouseholdPreferences.Default.TrackFeed);
            _ = entity.Property(h => h.TrackDiaper)
                .HasDefaultValue(HouseholdPreferences.Default.TrackDiaper);
            _ = entity.Property(h => h.TrackVitaminD)
                .HasDefaultValue(HouseholdPreferences.Default.TrackVitaminD);
            _ = entity.Property(h => h.TrackDevelopment)
                .HasDefaultValue(HouseholdPreferences.Default.TrackDevelopment);
            _ = entity.Property(h => h.VitaminDWarningEnabled)
                .HasDefaultValue(HouseholdPreferences.Default.VitaminDWarningEnabled);
            _ = entity.Property(h => h.VitaminDWarningHour)
                .HasDefaultValue(HouseholdPreferences.Default.VitaminDWarningHour);
        });

        _ = modelBuilder.Entity<HouseholdMember>(entity =>
        {
            _ = entity.HasIndex(member => member.UserId).IsUnique();
            _ = entity.HasIndex(member => new { member.HouseholdId, member.UserId }).IsUnique();
            _ = entity
                .HasOne(member => member.Household)
                .WithMany()
                .HasForeignKey(member => member.HouseholdId)
                .OnDelete(DeleteBehavior.Cascade);
            _ = entity
                .HasOne<User>()
                .WithMany()
                .HasForeignKey(member => member.UserId)
                .OnDelete(DeleteBehavior.Restrict);
        });

        _ = modelBuilder.Entity<Baby>(entity =>
        {
            _ = entity.Property(baby => baby.Name).IsRequired();
            _ = entity.Property(baby => baby.AvatarColor).HasConversion<string>();
            _ = entity
                .HasOne(baby => baby.Household)
                .WithMany()
                .HasForeignKey(baby => baby.HouseholdId)
                .OnDelete(DeleteBehavior.Cascade);
        });

        _ = modelBuilder.Entity<BabyLeapMark>(entity =>
        {
            // Stored as its name, not its ordinal: the value stays readable in the database and
            // reordering the enum can never silently re-label existing rows.
            _ = entity.Property(mark => mark.Mark).HasConversion<string>();

            _ = entity
                .HasOne(mark => mark.Baby)
                .WithMany()
                .HasForeignKey(mark => mark.BabyId)
                .OnDelete(DeleteBehavior.Cascade);

            _ = entity
                .HasOne<User>()
                .WithMany()
                .HasForeignKey(mark => mark.MarkedByUserId)
                .OnDelete(DeleteBehavior.Restrict);

            // One mark per leap per baby. Re-marking updates this row; the service relies on the
            // index to make a duplicate insert impossible rather than trusting a read-then-write.
            _ = entity.HasIndex(mark => new { mark.BabyId, mark.LeapNumber }).IsUnique();
        });

        _ = modelBuilder.Entity<BabyEvent>(entity =>
        {
            _ = entity.Property(e => e.Type)
                .HasConversion(
                    type => type.ToString().ToLowerInvariant(),
                    value => Enum.Parse<EventType>(value, ignoreCase: true));

            // Data: the one physical event-payload column — required TEXT storing type-specific
            // JSON directly. The CHECK constraint below is the only guard against malformed JSON;
            // there is no BLOB shadow property, generated projection, or save interceptor.
            _ = entity.Property(e => e.Data)
                .HasColumnName("Data")
                .HasColumnType("TEXT")
                .IsRequired();

            // EventDate: shadow property storing the Stockholm DateOnly for vitamin-D uniqueness.
            // Set explicitly on vitamin-D insertion; null for other event types.
            _ = entity.Property<string?>("EventDate")
                .HasColumnName("EventDate")
                .HasColumnType("TEXT");

            _ = entity
                .HasOne(e => e.Baby)
                .WithMany()
                .HasForeignKey(e => e.BabyId)
                .OnDelete(DeleteBehavior.Cascade);
            _ = entity.HasIndex(e => new { e.BabyId, e.StartTime });
            _ = entity.HasIndex(e => new { e.BabyId, e.Type, e.StartTime });

            // SQLite partial unique index for active sleep constraint.
            _ = entity.HasIndex(e => e.BabyId)
                .HasDatabaseName("IX_Events_BabyId_ActiveSleep")
                .IsUnique()
                .HasFilter("\"Type\" = 'sleep' AND \"EndTime\" IS NULL AND \"DeletedAt\" IS NULL");

            // Partial unique index enforcing one non-deleted vitamin-D dose per baby per Stockholm
            // day. The EventDate column is set on insertion; soft delete (DeletedAt != null) removes
            // the row from the index, permitting re-logging after deletion.
            _ = entity.HasIndex("BabyId", "Type", "EventDate")
                .HasDatabaseName("IX_Events_BabyId_VitaminD_EventDate")
                .IsUnique()
                .HasFilter("\"Type\" = 'vitamind' AND \"DeletedAt\" IS NULL");

            // Strict JSON validity CHECK: rejects any row whose Data is not well-formed JSON.
            _ = entity.ToTable(t => t.HasCheckConstraint(
                "CK_Events_Data_Valid",
                "json_valid(\"Data\") = 1"));
        });
    }
}

/// <summary>Converts <see cref="DateTimeOffset"/> to UTC ticks for sortable SQLite storage.</summary>
internal sealed class DateTimeOffsetToUtcTicksConverter()
    : ValueConverter<DateTimeOffset, long>(
        dto => dto.UtcDateTime.Ticks,
        ticks => new DateTimeOffset(ticks, TimeSpan.Zero));

/// <summary>Converts nullable <see cref="DateTimeOffset"/> to UTC ticks for sortable SQLite storage.</summary>
internal sealed class NullableDateTimeOffsetToUtcTicksConverter()
    : ValueConverter<DateTimeOffset?, long?>(
        dto => dto.HasValue ? dto.Value.UtcDateTime.Ticks : null,
        ticks => ticks.HasValue ? new DateTimeOffset(ticks.Value, TimeSpan.Zero) : null);
