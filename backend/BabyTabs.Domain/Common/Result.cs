namespace BabyTabs.Domain.Common;

/// <summary>
/// Outcome of an operation that can fail in expected ways: either a success value of type
/// <typeparamref name="T"/> or a <see cref="ServiceError"/>. Avoids using exceptions for flow control.
/// </summary>
/// <typeparam name="T">The success value type.</typeparam>
public readonly struct Result<T>
{
    private readonly T? _value;
    private readonly ServiceError? _error;

    internal Result(T value)
    {
        _value = value;
        _error = null;
    }

    internal Result(ServiceError error)
    {
        _value = default;
        _error = error;
    }

    /// <summary>True when the operation succeeded.</summary>
    public bool IsSuccess => _error is null;

    /// <summary>Implicitly lifts a value into a successful result.</summary>
    public static implicit operator Result<T>(T value) => new(value);

    /// <summary>Implicitly lifts an error into a failed result.</summary>
    public static implicit operator Result<T>(ServiceError error) => new(error);

    /// <summary>Folds the result into a single value, handling both success and failure.</summary>
    public TOut Match<TOut>(Func<T, TOut> onSuccess, Func<ServiceError, TOut> onError) =>
        IsSuccess ? onSuccess(_value!) : onError(_error!);
}

/// <summary>Factory helpers for <see cref="Result{T}"/> (kept off the generic type to satisfy CA1000).</summary>
public static class Result
{
    /// <summary>Wraps a success value.</summary>
    public static Result<T> Success<T>(T value) => new(value);

    /// <summary>Wraps a failure.</summary>
    public static Result<T> Failure<T>(ServiceError error) => new(error);
}
