namespace BabyTabs.Domain.Households;

using System.Security.Cryptography;

/// <summary>Creates user-friendly invite codes in the <c>XXXX-XXXX</c> format.</summary>
public static class InviteCodeGenerator
{
    private const string Alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";

    /// <summary>
    /// Generates an uppercase invite code using the legibility-safe alphabet
    /// <c>ABCDEFGHJKLMNPQRSTUVWXYZ23456789</c> in the shape <c>XXXX-XXXX</c>.
    /// </summary>
    public static string Generate()
    {
        Span<char> chars = stackalloc char[9];
        chars[4] = '-';
        for (var i = 0; i < 9; i++)
        {
            if (i == 4)
            {
                continue;
            }

            chars[i] = Alphabet[RandomNumberGenerator.GetInt32(Alphabet.Length)];
        }

        return new string(chars);
    }
}
