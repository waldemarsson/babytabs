namespace BabyTabs.Api.Auth;

using Microsoft.EntityFrameworkCore;

/// <summary>EF Core context backing the magic-link auth feature (accounts + login tokens).</summary>
public class AppDbContext(DbContextOptions<AppDbContext> options) : DbContext(options)
{
    public DbSet<User> Users => Set<User>();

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
