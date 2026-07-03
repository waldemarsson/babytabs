namespace BabyTabs.Api.Http;

using System.Security.Claims;

internal static class ClaimsPrincipalExtensions
{
    internal static bool TryGetUserId(this ClaimsPrincipal user, out Guid userId) =>
        Guid.TryParse(user.FindFirstValue(ClaimTypes.NameIdentifier), out userId);
}
