namespace BabyTabs.Domain.Common;

using System.Diagnostics.CodeAnalysis;

/// <summary>
/// Outcome of an operation that can fail in expected ways: either a success value of type
/// <typeparamref name="TValue"/> or an error of type <typeparamref name="TError"/>. Avoids using
/// exceptions for flow control (the error is a constructed <see cref="DomainException"/>-derived
/// value, never thrown). Most domain code should use the <see cref="Result{TValue}"/> alias
/// (error type fixed to <see cref="DomainException"/>); reach for this two-parameter form only
/// when a genuinely different error type is needed.
/// </summary>
/// <typeparam name="TValue">The success value type.</typeparam>
/// <typeparam name="TError">The failure value type.</typeparam>
public readonly struct Result<TValue, TError>
    where TValue : notnull
    where TError : notnull
{
    private readonly TValue? _value;
    private readonly TError? _error;

    private Result(TValue value) => _value = value;

    private Result(TError error) => _error = error;

    /// <summary>True when the operation succeeded.</summary>
    public bool IsSuccess => _value is not null && _error is null;

    /// <summary>Implicitly lifts a value into a successful result.</summary>
    public static implicit operator Result<TValue, TError>(TValue value) => new(value);

    /// <summary>Implicitly lifts an error into a failed result.</summary>
    public static implicit operator Result<TValue, TError>(TError error) => new(error);

    /// <summary>Folds the result into a single value, handling both success and failure.</summary>
    public TResult Match<TResult>(Func<TValue, TResult> onSuccess, Func<TError, TResult> onError) =>
        IsSuccess ? onSuccess(_value!) : onError(_error!);

    /// <summary>
    /// TryGetValue-style access: returns true with <paramref name="value"/> set on success, or
    /// false with <paramref name="error"/> set on failure.
    /// </summary>
    public bool TryGetValue([NotNullWhen(true)] out TValue? value, [NotNullWhen(false)] out TError? error)
    {
        if (IsSuccess)
        {
            value = _value!;
            error = default;
            return true;
        }

        value = default;
        error = _error!;
        return false;
    }
}

/// <summary>
/// Convenience form of <see cref="Result{TValue, TError}"/> for the common case where the error
/// type is the shared <see cref="DomainException"/> hierarchy.
/// </summary>
/// <typeparam name="TValue">The success value type.</typeparam>
public readonly struct Result<TValue>
    where TValue : notnull
{
    private readonly Result<TValue, DomainException> _inner;

    private Result(Result<TValue, DomainException> inner) => _inner = inner;

    /// <summary>True when the operation succeeded.</summary>
    public bool IsSuccess => _inner.IsSuccess;

    /// <summary>Implicitly lifts a value into a successful result.</summary>
    public static implicit operator Result<TValue>(TValue value) => new((Result<TValue, DomainException>)value);

    /// <summary>Implicitly lifts a <see cref="DomainException"/> into a failed result.</summary>
    public static implicit operator Result<TValue>(DomainException error) => new((Result<TValue, DomainException>)error);

    /// <summary>Folds the result into a single value, handling both success and failure.</summary>
    public TResult Match<TResult>(Func<TValue, TResult> onSuccess, Func<DomainException, TResult> onError) =>
        _inner.Match(onSuccess, onError);

    /// <summary>
    /// TryGetValue-style access: returns true with <paramref name="value"/> set on success, or
    /// false with <paramref name="error"/> set on failure.
    /// </summary>
    public bool TryGetValue([NotNullWhen(true)] out TValue? value, [NotNullWhen(false)] out DomainException? error) =>
        _inner.TryGetValue(out value, out error);
}
