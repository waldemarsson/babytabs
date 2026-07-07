namespace BabyTabs.Api.IntegrationTests;

using System.Net.Http.Json;
using BabyTabs.Api.Auth;
using BabyTabs.Domain.Auth;
using BabyTabs.Domain.Common;
using BabyTabs.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;

/// <summary>Integration tests for <see cref="IUserService"/> backed by EF Core.</summary>
public class UserServiceTests : IClassFixture<AuthApiFactory>
{
    private readonly AuthApiFactory _factory;

    public UserServiceTests(AuthApiFactory factory) => _factory = factory;

    [Fact]
    public async Task UpdateProfileAsync_Should_PersistNameLanguageAndTimezone_When_UserExists()
    {
        var email = $"user-service-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        _ = await client.PostAsJsonAsync("/api/v1/auth/request-link", new RequestLinkRequest(email), TestContext.Current.CancellationToken);

        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var service = scope.ServiceProvider.GetRequiredService<IUserService>();
        var user = await db.Users.SingleAsync(u => u.Email == email, TestContext.Current.CancellationToken);

        var result = await service.UpdateProfileAsync(user.Id, "Baby Tabs", "sv", "Europe/Stockholm", TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var updated, out var error));
        Assert.Null(error);
        Assert.Equal("Baby Tabs", updated.Name);
        Assert.Equal("sv", updated.Language);
        Assert.Equal("Europe/Stockholm", updated.Timezone);

        var persisted = await db.Users.SingleAsync(u => u.Id == user.Id, TestContext.Current.CancellationToken);
        Assert.Equal("Baby Tabs", persisted.Name);
        Assert.Equal("sv", persisted.Language);
        Assert.Equal("Europe/Stockholm", persisted.Timezone);
    }

    [Fact]
    public async Task UpdateProfileAsync_Should_ReturnNotFound_When_UserDoesNotExist()
    {
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IUserService>();

        var result = await service.UpdateProfileAsync(Guid.NewGuid(), "Missing User", "en", "UTC", TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        var notFound = Assert.IsType<NotFoundException>(error);
        Assert.Contains("not found", notFound.Message, StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    public async Task UpdateProfileAsync_Should_TrimFields_When_FieldsHaveSurroundingWhitespace()
    {
        var email = $"user-service-trim-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        _ = await client.PostAsJsonAsync("/api/v1/auth/request-link", new RequestLinkRequest(email), TestContext.Current.CancellationToken);

        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var service = scope.ServiceProvider.GetRequiredService<IUserService>();
        var user = await db.Users.SingleAsync(u => u.Email == email, TestContext.Current.CancellationToken);

        var result = await service.UpdateProfileAsync(user.Id, "  Baby Tabs  ", " en ", " UTC ", TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var updated, out _));
        Assert.Equal("Baby Tabs", updated.Name);
        Assert.Equal("en", updated.Language);
        Assert.Equal("UTC", updated.Timezone);
    }

    [Fact]
    public async Task NewUser_Should_DefaultToEnglishAndUtc()
    {
        var email = $"user-service-default-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        _ = await client.PostAsJsonAsync("/api/v1/auth/request-link", new RequestLinkRequest(email), TestContext.Current.CancellationToken);

        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var user = await db.Users.SingleAsync(u => u.Email == email, TestContext.Current.CancellationToken);

        Assert.Equal("en", user.Language);
        Assert.Equal("UTC", user.Timezone);
    }

    [Fact]
    public async Task GetByIdAsync_Should_ReturnUser_When_UserExists()
    {
        var email = $"user-service-getbyid-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        _ = await client.PostAsJsonAsync("/api/v1/auth/request-link", new RequestLinkRequest(email), TestContext.Current.CancellationToken);

        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var service = scope.ServiceProvider.GetRequiredService<IUserService>();
        var user = await db.Users.SingleAsync(u => u.Email == email, TestContext.Current.CancellationToken);

        var found = await service.GetByIdAsync(user.Id, TestContext.Current.CancellationToken);

        Assert.NotNull(found);
        Assert.Equal(email, found.Email);
    }

    [Fact]
    public async Task GetByIdAsync_Should_ReturnNull_When_UserDoesNotExist()
    {
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IUserService>();

        var found = await service.GetByIdAsync(Guid.NewGuid(), TestContext.Current.CancellationToken);

        Assert.Null(found);
    }
}
