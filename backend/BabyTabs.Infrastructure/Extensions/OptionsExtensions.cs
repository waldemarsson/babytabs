namespace BabyTabs.Infrastructure.Extensions;

using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Options;

/// <summary>Shared helpers for registering validated <see cref="IOptions{TOptions}"/> bindings.</summary>
public static class OptionsExtensions
{
    /// <summary>
    /// Binds <typeparamref name="TOptions"/> to <paramref name="sectionKey"/>, validates data
    /// annotations, and fails fast on startup if the section is missing or invalid.
    /// </summary>
    public static IServiceCollection AddAndValidateOptions<TOptions>(
        this IServiceCollection services,
        IConfiguration configuration,
        string sectionKey)
        where TOptions : class
    {
        _ = services
            .AddOptions<TOptions>()
            .Bind(configuration.GetSection(sectionKey))
            .ValidateDataAnnotations()
            .ValidateOnStart();

        return services;
    }
}
