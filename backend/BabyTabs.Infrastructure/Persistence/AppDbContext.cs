namespace BabyTabs.Infrastructure.Persistence;

using BabyTabs.Domain.Auth;
using BabyTabs.Domain.Events;
using BabyTabs.Domain.Households;
using Microsoft.AspNetCore.DataProtection.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore;

/// <summary>EF Core context backing the passwordless auth feature (accounts + login codes).</summary>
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

    /// <summary>Data Protection key ring, persisted so every instance shares the same keys.</summary>
    public DbSet<DataProtectionKey> DataProtectionKeys => Set<DataProtectionKey>();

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
            // Indexed on the owner, not the hash: verification looks a code up by user, and a
            // six-digit space collides often enough that a unique index on the hash would reject
            // a legitimate issuance whenever two users happened to hold the same digits.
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

            // Database-level defaults, not just CLR ones: they are what carry households created
            // before tracking preferences existed onto HouseholdPreferences.Default without a
            // backfill script (and what keeps a raw INSERT honest).
            _ = entity.Property(h => h.TrackSleep)
                .HasDefaultValue(HouseholdPreferences.Default.TrackSleep);
            _ = entity.Property(h => h.TrackFeed)
                .HasDefaultValue(HouseholdPreferences.Default.TrackFeed);
            _ = entity.Property(h => h.TrackDiaper)
                .HasDefaultValue(HouseholdPreferences.Default.TrackDiaper);
            _ = entity.Property(h => h.TrackVitaminD)
                .HasDefaultValue(HouseholdPreferences.Default.TrackVitaminD);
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
                .OnDelete(DeleteBehavior.NoAction);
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

        _ = modelBuilder.Entity<BabyEvent>(entity =>
        {
            // Stored lowercase (`sleep`/`feed`/`diaper`) per the events-table stable contract —
            // not the default enum-to-string behavior, since hand-seeded/manually-inserted SQL
            // rows must round-trip through this exact casing.
            _ = entity.Property(e => e.Type)
                .HasConversion(
                    type => type.ToString().ToLowerInvariant(),
                    value => Enum.Parse<EventType>(value, ignoreCase: true));
            _ = entity.Property(e => e.Data).HasColumnType("jsonb").IsRequired();
            _ = entity
                .HasOne(e => e.Baby)
                .WithMany()
                .HasForeignKey(e => e.BabyId)
                .OnDelete(DeleteBehavior.Cascade);
            _ = entity.HasIndex(e => new { e.BabyId, e.StartTime });
            _ = entity.HasIndex(e => new { e.BabyId, e.Type, e.StartTime });
            _ = entity.HasIndex(e => e.BabyId)
                .HasDatabaseName("IX_Events_BabyId_ActiveSleep")
                .IsUnique()
                .HasFilter("\"Type\" = 'sleep' AND \"EndTime\" IS NULL AND \"DeletedAt\" IS NULL");
        });
    }
}
