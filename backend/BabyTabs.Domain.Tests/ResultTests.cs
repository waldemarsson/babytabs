namespace BabyTabs.Domain.Tests;

using BabyTabs.Domain.Common;

/// <summary>Unit tests for the <see cref="Result{T}"/> success/failure behaviour.</summary>
public class ResultTests
{
    /// <summary>A value implicitly becomes a successful result.</summary>
    [Fact]
    public void ImplicitValue_Should_BeSuccess()
    {
        Result<int> result = 42;

        Assert.True(result.IsSuccess);
        Assert.Equal(42, result.Match(v => v, _ => -1));
    }

    /// <summary>An error implicitly becomes a failed result.</summary>
    [Fact]
    public void ImplicitError_Should_BeFailure()
    {
        Result<int> result = ServiceError.NotFound("missing");

        Assert.False(result.IsSuccess);
        Assert.Equal(ErrorCode.NotFound, result.Match(_ => ErrorCode.Validation, e => e.Code));
    }

    /// <summary>A validation error carries the offending field in its failures map.</summary>
    [Fact]
    public void Validation_Should_CarryFieldFailure()
    {
        var error = ServiceError.Validation("email", "Email is required.");

        Assert.Equal(ErrorCode.Validation, error.Code);
        Assert.Equal(["Email is required."], error.Failures!["email"]);
    }
}
