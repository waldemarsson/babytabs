namespace BabyTabs.Api.Http;

using BabyTabs.Domain.Common;

/// <summary>Maps a domain <see cref="DomainException"/> onto the appropriate HTTP result / status code.</summary>
public static class DomainExceptionResults
{
    /// <summary>Translates a <see cref="DomainException"/> to its HTTP status code.</summary>
    public static int ToStatusCode(this DomainException exception) => exception switch
    {
        ValidationException => StatusCodes.Status422UnprocessableEntity,
        NotFoundException => StatusCodes.Status404NotFound,
        UnauthorizedException => StatusCodes.Status401Unauthorized,
        ForbiddenException => StatusCodes.Status403Forbidden,
        ConflictException => StatusCodes.Status409Conflict,
        _ => StatusCodes.Status500InternalServerError
    };

    /// <summary>
    /// Produces a ProblemDetails result for the exception: a validation problem when per-field
    /// failures are present, otherwise a plain problem with the mapped status code.
    /// </summary>
    public static IResult ToProblem(this DomainException exception)
    {
        var status = exception.ToStatusCode();

        if (exception is ValidationException { Failures.Count: > 0 } validation)
        {
            var problem = new HttpValidationProblemDetails(
                validation.Failures.ToDictionary(pair => pair.Key, pair => pair.Value))
            {
                Detail = exception.Message,
                Status = status
            };
            return TypedResults.Problem(problem);
        }

        return TypedResults.Problem(detail: exception.Message, statusCode: status);
    }

    /// <summary>Folds a <see cref="Result{TValue}"/> into an HTTP result, mapping failures to ProblemDetails.</summary>
    public static Task<IResult> ToHttpResultAsync<TValue>(this Result<TValue> result, Func<TValue, Task<IResult>> onSuccess)
        where TValue : notnull =>
        result.Match(onSuccess, error => Task.FromResult(error.ToProblem()));
}
