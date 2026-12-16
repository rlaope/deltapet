using System;
using System.Net.Http;
using System.Threading.Tasks;

namespace DeltaPet;

internal static class Updates
{
    internal const string Site = "https://rlaope.github.io/deltapet/";
    internal static readonly Version Installed = Version.Parse(
        typeof(Updates).Assembly.GetName().Version!.ToString(3)
    );

    static readonly HttpClient client = new(new HttpClientHandler { AllowAutoRedirect = false })
    {
        Timeout = TimeSpan.FromSeconds(8),
        MaxResponseContentBufferSize = 1024,
    };

    internal static Version Parse(string body)
    {
        string text = body.Trim();
        if (!Version.TryParse(text, out var version) || version.Build < 0 || version.Revision >= 0
            || version.ToString() != text)
            throw new FormatException("Expected a three-part DeltaPet version.");
        return version;
    }

    internal static async Task<Version> LatestAsync() =>
        Parse(await client.GetStringAsync(Site + "version.txt"));
}
