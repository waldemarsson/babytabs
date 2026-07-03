namespace BabyTabs.Api.Http;

using BabyTabs.Domain.Common;

/// <summary>Maps a domain <see cref="ServiceError"/> onto the appropriate HTTP result / status code.</summary>
public static class ServiceErrorResults
{
    /// <summary>Translates an <see cref="ErrorCode"/> to its HTTP status code.</summary>
    public static int ToStatusCode(this ErrorCode code) => code switch
    {
        ErrorCode.Validation => StatusCodes.Status422UnprocessableEntity,
        ErrorCode.NotFound => StatusCodes.Status404NotFound,
        ErrorCode.Unauthorized => StatusCodes.Status401Unauthorized,
        ErrorCode.Conflict => StatusCodes.Status409Conflict,
        _ => StatusCodes.Status500InternalServerError,
    };

    /// <summary>
    /// Produces a ProblemDetails result for the error: a validation problem when per-field
    /// failures are present, otherwise a plain problem with the mapped status code.
    /// </summary>
    public static IResult ToProblem(this ServiceError error)
    {
        var status = error.Code.ToStatusCode();

        if (error.Failures is { Count: > 0 })
        {
            var problem = new HttpValidationProblemDetails(
                error.Failures.ToDictionary(pair => pair.Key, pair => pair.Value))
            {
                Detail = error.Detail,
                Status = status,
            };
            return TypedResults.Problem(problem);
        }

        return TypedResults.Problem(detail: error.Detail, statusCode: status);
    }

    /// <summary>Folds a <see cref="Result{T}"/> into an HTTP result, mapping failures to ProblemDetails.</summary>
    public static Task<IResult> ToHttpResultAsync<T>(this Result<T> result, Func<T, Task<IResult>> onSuccess) =>
        result.Match(onSuccess, error => Task.FromResult(error.ToProblem()));
}
