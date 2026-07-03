namespace BabyTabs.Domain.Tests;

using BabyTabs.Domain.Common;

/// <summary>Unit tests for the <see cref="Result{TValue}"/> success/failure behaviour.</summary>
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

    /// <summary>An exception implicitly becomes a failed result.</summary>
    [Fact]
    public void ImplicitError_Should_BeFailure()
    {
        Result<int> result = new NotFoundException("missing");

        Assert.False(result.IsSuccess);
    }

    /// <summary>TryGetValue returns true and the value on success.</summary>
    [Fact]
    public void TryGetValue_Should_ReturnValue_OnSuccess()
    {
        Result<int> result = 42;

        var success = result.TryGetValue(out var value, out var error);

        Assert.True(success);
        Assert.Equal(42, value);
        Assert.Null(error);
    }

    /// <summary>TryGetValue returns false and the error on failure.</summary>
    [Fact]
    public void TryGetValue_Should_ReturnError_OnFailure()
    {
        Result<int> result = new ConflictException("already exists");

        var success = result.TryGetValue(out var value, out var error);

        Assert.False(success);
        Assert.Equal(0, value);
        _ = Assert.IsType<ConflictException>(error);
    }

    /// <summary>A field-scoped validation exception carries the offending field in its failures map.</summary>
    [Fact]
    public void ValidationException_Should_CarryFieldFailure()
    {
        var error = ValidationException.ForField("email", "Email is required.");

        Assert.Equal(["Email is required."], error.Failures!["email"]);
    }

    /// <summary>The generic two-error-type form also supports implicit conversion and matching.</summary>
    [Fact]
    public void GenericResult_Should_SupportCustomErrorType()
    {
        Result<int, string> result = "boom";

        Assert.False(result.IsSuccess);
        Assert.Equal("boom", result.Match(_ => "unexpected", e => e));
    }
}
