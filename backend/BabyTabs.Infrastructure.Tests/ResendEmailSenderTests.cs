namespace BabyTabs.Infrastructure.Tests;

using System.Net;
using System.Text.Json;
using BabyTabs.Domain.Email;
using BabyTabs.Infrastructure.Email;
using Microsoft.Extensions.Logging.Abstractions;
using Microsoft.Extensions.Options;

/// <summary>
/// Unit tests for the Resend transport. Everything runs against a stub handler — no network, no
/// Docker, no API key — so these stay in the fast suite.
/// </summary>
public class ResendEmailSenderTests
{
    private const string ApiKey = "re_test_supersecret";

    private static readonly EmailMessage Message =
        new("someone@example.com", "Your BabyTabs sign-in code", "<p>432918</p>", "432918 is your code.");

    /// <summary>A successful send posts the message to Resend's emails endpoint.</summary>
    [Fact]
    public async Task SendAsync_Should_PostTheMessage_When_ProviderAccepts()
    {
        var handler = new StubHandler(HttpStatusCode.OK, """{"id":"abc"}""");
        var sender = CreateSender(handler);

        await sender.SendAsync(Message, TestContext.Current.CancellationToken);

        Assert.Equal(HttpMethod.Post, handler.Request!.Method);
        Assert.Equal("https://api.resend.com/emails", handler.Request.RequestUri!.ToString());

        using var payload = JsonDocument.Parse(handler.Body!);
        var root = payload.RootElement;
        Assert.Equal("BabyTabs <noreply@baby.example.com>", root.GetProperty("from").GetString());
        Assert.Equal("someone@example.com", root.GetProperty("to")[0].GetString());
        Assert.Equal(Message.Subject, root.GetProperty("subject").GetString());
        Assert.Equal(Message.HtmlBody, root.GetProperty("html").GetString());
        Assert.Equal(Message.TextBody, root.GetProperty("text").GetString());
    }

    /// <summary>
    /// The bearer token is the one part of this call that fails silently if it is wrong — Resend
    /// answers 401 and nothing else notices — so it is asserted on the wire, not on the wiring.
    /// </summary>
    [Fact]
    public async Task SendAsync_Should_AuthenticateWithTheConfiguredApiKey()
    {
        var handler = new StubHandler(HttpStatusCode.OK, """{"id":"abc"}""");
        var sender = CreateSender(handler);

        await sender.SendAsync(Message, TestContext.Current.CancellationToken);

        var authorization = handler.Request!.Headers.Authorization;
        Assert.Equal("Bearer", authorization!.Scheme);
        Assert.Equal(ApiKey, authorization.Parameter);
    }

    /// <summary>Any non-2xx is a send failure — including the 403 an unverified domain produces.</summary>
    [Theory]
    [InlineData(HttpStatusCode.Forbidden)]
    [InlineData(HttpStatusCode.Unauthorized)]
    [InlineData(HttpStatusCode.UnprocessableEntity)]
    [InlineData(HttpStatusCode.InternalServerError)]
    public async Task SendAsync_Should_Throw_When_ProviderRejects(HttpStatusCode status)
    {
        var sender = CreateSender(new StubHandler(status, """{"message":"domain is not verified"}"""));

        _ = await Assert.ThrowsAsync<EmailSendException>(
            () => sender.SendAsync(Message, TestContext.Current.CancellationToken));
    }

    /// <summary>An unreachable provider is a send failure, not an unhandled transport exception.</summary>
    [Fact]
    public async Task SendAsync_Should_Throw_When_ProviderIsUnreachable()
    {
        var sender = CreateSender(new StubHandler(new HttpRequestException("no route to host")));

        _ = await Assert.ThrowsAsync<EmailSendException>(
            () => sender.SendAsync(Message, TestContext.Current.CancellationToken));
    }

    /// <summary>A client-side timeout is a send failure too, so a hung provider can't hang a request.</summary>
    [Fact]
    public async Task SendAsync_Should_Throw_When_ProviderTimesOut()
    {
        var sender = CreateSender(new StubHandler(new TaskCanceledException("timed out")));

        _ = await Assert.ThrowsAsync<EmailSendException>(
            () => sender.SendAsync(Message, TestContext.Current.CancellationToken));
    }

    /// <summary>
    /// A caller cancelling stays a cancellation. Mapping it to a send failure would turn every
    /// client disconnect into a logged provider error and a 502 nobody sees.
    /// </summary>
    [Fact]
    public async Task SendAsync_Should_Cancel_When_CallerCancels()
    {
        var sender = CreateSender(new StubHandler(new TaskCanceledException("cancelled")));
        using var cancelled = new CancellationTokenSource();
        await cancelled.CancelAsync();

        _ = await Assert.ThrowsAnyAsync<OperationCanceledException>(
            () => sender.SendAsync(Message, cancelled.Token));
    }

    /// <summary>The API key never reaches an exception message a caller might surface or log.</summary>
    [Fact]
    public async Task SendAsync_Should_NotLeakTheApiKey_When_SendingFails()
    {
        var sender = CreateSender(new StubHandler(HttpStatusCode.Unauthorized, """{"message":"invalid api key"}"""));

        var exception = await Assert.ThrowsAsync<EmailSendException>(
            () => sender.SendAsync(Message, TestContext.Current.CancellationToken));

        Assert.DoesNotContain(ApiKey, exception.ToString(), StringComparison.Ordinal);
    }

    private static ResendEmailSender CreateSender(StubHandler handler)
    {
        var client = new HttpClient(handler) { BaseAddress = new Uri("https://api.resend.com/") };
        var options = Options.Create(new EmailOptions
        {
            ApiKey = ApiKey,
            FromAddress = "noreply@baby.example.com",
            FromName = "BabyTabs"
        });

        return new ResendEmailSender(client, options, NullLogger<ResendEmailSender>.Instance);
    }

    private sealed class StubHandler : HttpMessageHandler
    {
        private readonly HttpStatusCode _status;
        private readonly string _body;
        private readonly Exception? _throws;

        public StubHandler(HttpStatusCode status, string body)
        {
            _status = status;
            _body = body;
        }

        public StubHandler(Exception throws)
        {
            _throws = throws;
            _body = string.Empty;
        }

        public HttpRequestMessage? Request { get; private set; }

        public string? Body { get; private set; }

        protected override async Task<HttpResponseMessage> SendAsync(
            HttpRequestMessage request,
            CancellationToken cancellationToken)
        {
            Request = request;
            Body = request.Content is null
                ? null
                : await request.Content.ReadAsStringAsync(cancellationToken);

            return _throws is not null
                ? throw _throws
                : new HttpResponseMessage(_status) { Content = new StringContent(_body) };
        }
    }
}
