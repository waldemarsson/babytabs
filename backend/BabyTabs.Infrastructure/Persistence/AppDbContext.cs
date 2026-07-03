namespace BabyTabs.Infrastructure.Persistence;

using BabyTabs.Domain.Auth;
using Microsoft.EntityFrameworkCore;

/// <summary>EF Core context backing the magic-link auth feature (accounts + login tokens).</summary>
internal sealed class AppDbContext(DbContextOptions<AppDbContext> options) : DbContext(options)
{
    /// <summary>Accounts.</summary>
    public DbSet<User> Users => Set<User>();

    /// <summary>Outstanding and spent magic-link login tokens.</summary>
    public DbSet<MagicLinkToken> MagicLinkTokens => Set<MagicLinkToken>();

    protected override void OnModelCreating(ModelBuilder modelBuilder)
    {
        _ = modelBuilder.Entity<User>(entity =>
        {
            _ = entity.HasIndex(u => u.Email).IsUnique();
            _ = entity.Property(u => u.Email).IsRequired();
        });

        _ = modelBuilder.Entity<MagicLinkToken>(entity =>
        {
            _ = entity.HasIndex(t => t.TokenHash).IsUnique();
            _ = entity
                .HasOne(t => t.User)
                .WithMany()
                .HasForeignKey(t => t.UserId)
                .OnDelete(DeleteBehavior.Cascade);
        });
    }
}
