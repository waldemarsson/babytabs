namespace BabyTabs.Domain.Tests;

using System.Text.RegularExpressions;
using BabyTabs.Domain.Households;

/// <summary>Unit tests for <see cref="InviteCodeGenerator"/>.</summary>
public partial class InviteCodeGeneratorTests
{
    private static readonly Regex InviteCodePattern = InviteCodeRegex();
    private const string AllowedCharacters = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";

    /// <summary>Generated codes always follow the <c>XXXX-XXXX</c> shape.</summary>
    [Fact]
    public void Generate_Should_ReturnCodeInExpectedFormat()
    {
        var code = InviteCodeGenerator.Generate();

        Assert.Matches(InviteCodePattern, code);
    }

    /// <summary>Generated codes use only the documented legibility-safe alphabet.</summary>
    [Fact]
    public void Generate_Should_UseOnlyDocumentedAlphabet()
    {
        var codes = Enumerable.Range(0, 200).Select(_ => InviteCodeGenerator.Generate()).ToArray();

        Assert.All(codes, code =>
            Assert.All(code.Where(character => character != '-'), character => Assert.Contains(character, AllowedCharacters)));
        Assert.DoesNotContain(codes, code => code.Contains('0') || code.Contains('O') || code.Contains('1') || code.Contains('I'));
    }

    /// <summary>Repeated generation returns non-constant values.</summary>
    [Fact]
    public void Generate_Should_ReturnDifferentValuesAcrossCalls()
    {
        var codes = Enumerable.Range(0, 24).Select(_ => InviteCodeGenerator.Generate()).ToArray();

        Assert.True(codes.Distinct(StringComparer.Ordinal).Count() > 1);
    }

    [GeneratedRegex("^[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{4}-[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{4}$")]
    private static partial Regex InviteCodeRegex();
}
