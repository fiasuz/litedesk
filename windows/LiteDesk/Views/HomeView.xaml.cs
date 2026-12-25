using System;
using System.Linq;
using System.Text.RegularExpressions;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Threading;
using LiteDesk.Localization;
using LiteDesk.Services;

namespace LiteDesk.Views;

// Unified home screen matching the "01 Ulanish" mockup: a "my address"
// panel (host role) and a "connect to other" panel (viewer role) shown
// together, no separate mode-select step. Hosting itself (Server/Tunnel) is
// owned by MainWindow, not this view, so the address keeps working while
// the window navigates to an active viewer session (see MainWindow) and
// back — a fresh HomeView just re-reads whatever state is already running.
public partial class HomeView : UserControl
{
    private const int Port = 5900;

    private readonly MainWindow _window;
    private readonly DispatcherTimer _hostPingTimer = new() { Interval = TimeSpan.FromSeconds(2) };
    private readonly DispatcherTimer _hostElapsedTimer = new() { Interval = TimeSpan.FromSeconds(1) };
    private readonly System.Diagnostics.Stopwatch _hostSessionStopwatch = new();
    private readonly DispatcherTimer _copiedTimer = new() { Interval = TimeSpan.FromSeconds(1.6) };
    private string _pin = "";
    private string? _connectionCode;
    private bool _viewerConnected;
    private bool _addressFailed;

    public HomeView(MainWindow window)
    {
        InitializeComponent();
        _window = window;

        LanguageCombo.SelectedIndex = (int)LocalizationManager.Instance.Language;
        LanguageCombo.SelectionChanged += LanguageCombo_SelectionChanged;

        _window.Server.ViewerConnected += OnViewerConnected;
        _window.Server.ViewerDisconnected += OnViewerDisconnected;
        _window.Server.ServerError += OnServerError;
        _window.Server.PongReceived += OnHostPongReceived;
        _window.Server.OutgoingStatsUpdated += OnHostStatsUpdated;
        _window.Tunnel.StateChanged += OnTunnelStateChanged;
        _window.ShortCode.StateChanged += OnShortCodeStateChanged;
        _window.ShortCode.Taken += OnShortCodeTaken;

        _hostPingTimer.Tick += (_, _) => _ = _window.Server.SendPingAsync();
        _hostElapsedTimer.Tick += (_, _) => HostElapsedText.Text = _hostSessionStopwatch.Elapsed.ToString(@"hh\:mm\:ss");
        _copiedTimer.Tick += (_, _) =>
        {
            _copiedTimer.Stop();
            CopyIcon.Kind = DoodleKind.Copy;
        };

        RefreshHostStatusText();

        if (_window.Server.IsRunning)
        {
            _pin = _window.Server.CurrentPassword ?? "";
            ApplyTunnelState(_window.Tunnel.CurrentState);
            if (_window.Server.HasViewer) BeginConnectedUi();
        }
        else
        {
            StartHosting();
        }

        Unloaded += (_, _) =>
        {
            _window.Server.ViewerConnected -= OnViewerConnected;
            _window.Server.ViewerDisconnected -= OnViewerDisconnected;
            _window.Server.ServerError -= OnServerError;
            _window.Server.PongReceived -= OnHostPongReceived;
            _window.Server.OutgoingStatsUpdated -= OnHostStatsUpdated;
            _window.Tunnel.StateChanged -= OnTunnelStateChanged;
            _window.ShortCode.StateChanged -= OnShortCodeStateChanged;
            _window.ShortCode.Taken -= OnShortCodeTaken;
            _hostPingTimer.Stop();
            _hostElapsedTimer.Stop();
            _copiedTimer.Stop();
        };
    }

    private static string Loc(string key) => LocalizationManager.Instance[key];

    private static string GenerateRandomPin() => Random.Shared.Next(100_000_000, 1_000_000_000).ToString();

    private void StartHosting()
    {
        _pin = GenerateRandomPin();
        ShowAddressStatus(Loc("Home.MyAddress.Opening"), isError: false);

        (bool success, string? error) = _window.Server.Start(Port, _pin);
        if (!success)
        {
            ShowAddressStatus($"{Loc("Common.Error")}: {error}", isError: true);
            return;
        }

        _window.Tunnel.Start(Port);
    }

    private void ApplyTunnelState(TunnelState state)
    {
        switch (state.Status)
        {
            case TunnelStatus.Running:
                _window.ShortCode.Claim(_pin, TunnelHost(state.Url!));
                _connectionCode = _window.ShortCode.State switch
                {
                    ShortCodeState.Claimed => FormatShortCode(_pin),
                    ShortCodeState.Claiming => null,
                    _ => BuildConnectionCode(_pin, state.Url!),
                };
                if (_connectionCode is null)
                {
                    ShowAddressStatus(Loc("Home.MyAddress.Opening"), isError: false);
                }
                else
                {
                    ShowAddress(_connectionCode);
                }
                CopyButton.IsEnabled = _connectionCode is not null;
                ShareButton.IsEnabled = _connectionCode is not null;
                break;
            case TunnelStatus.Failed:
                _window.ShortCode.Release();
                _connectionCode = null;
                ShowAddressStatus($"{Loc("Common.Error")}: {state.Error}", isError: true);
                CopyButton.IsEnabled = false;
                ShareButton.IsEnabled = false;
                break;
            default:
                _window.ShortCode.Release();
                _connectionCode = null;
                ShowAddressStatus(Loc("Home.MyAddress.Opening"), isError: false);
                CopyButton.IsEnabled = false;
                ShareButton.IsEnabled = false;
                break;
        }
    }

    // The fallback code when the rendezvous Worker can't hold the short one:
    // the digits and the tunnel host in one string the connect panel parses
    // (see TryParseConnectionCode) without any lookup. The
    // ".trycloudflare.com" suffix is stripped here and re-added on parse.
    private static string BuildConnectionCode(string pin, string url)
    {
        string host = TunnelHost(url);
        if (host.EndsWith(TunnelDomainSuffix, StringComparison.Ordinal))
        {
            host = host[..^TunnelDomainSuffix.Length];
        }
        return $"{pin}-{host}";
    }

    private static string TunnelHost(string url)
    {
        string host = url;
        foreach (string prefix in new[] { "https://", "http://" })
        {
            if (host.StartsWith(prefix, StringComparison.Ordinal)) host = host[prefix.Length..];
        }
        return host.TrimEnd('/');
    }

    // "482913507" -> "482 913 507".
    internal static string FormatShortCode(string digits) =>
        digits.Length == 9 ? $"{digits[..3]} {digits[3..6]} {digits[6..]}" : digits;

    // Every Cloudflare quick tunnel lives under this domain — stripped off
    // the shared code above so the user never sees or types it, re-added by
    // TryParseConnectionCode.
    internal const string TunnelDomainSuffix = ".trycloudflare.com";

    // Normally the short code, nine digits shown as "482 913 507", which the
    // rendezvous Worker turns into the host's tunnel. The long fallback is
    // "<digits>-<tunnel subdomain>", e.g. "482913507-actual-words". Either
    // way the digits are the password. Matched anywhere in the text, so a
    // whole pasted share message, a link, quotes or line breaks all work.
    private static readonly Regex LongCodePattern = new(
        @"(?<![0-9])([0-9]{3} ?[0-9]{3}(?: ?[0-9]{3})?)-([a-z0-9]+(?:-[a-z0-9]+)*)(?:\.trycloudflare\.com)?",
        RegexOptions.IgnoreCase | RegexOptions.Compiled);

    private static readonly Regex ShortCodePattern = new(
        @"(?<![0-9])([1-9][0-9]{2})[ \-.]?([0-9]{3})[ \-.]?([0-9]{3})(?![0-9]|-[a-z0-9])",
        RegexOptions.IgnoreCase | RegexOptions.Compiled);

    internal static string? ExtractConnectionCode(string text)
    {
        Match match = LongCodePattern.Match(text);
        if (match.Success)
        {
            return $"{match.Groups[1].Value.Replace(" ", "")}-{match.Groups[2].Value.ToLowerInvariant()}";
        }
        match = ShortCodePattern.Match(text);
        return match.Success ? $"{match.Groups[1].Value} {match.Groups[2].Value} {match.Groups[3].Value}" : null;
    }

    // Returns false for text with no code. Otherwise either host is set (long
    // form, connect directly) or it is null and pin must be looked up first.
    private static bool TryParseConnectionCode(string raw, out string? host, out string pin)
    {
        host = null;
        pin = string.Empty;

        string? code = ExtractConnectionCode(raw);
        if (code is null) return false;

        int dash = code.IndexOf('-');
        if (dash < 0)
        {
            pin = code.Replace(" ", "");
            return true;
        }
        pin = code[..dash];
        host = code[(dash + 1)..] + TunnelDomainSuffix;
        return true;
    }

    // A pasted share message or link is reduced to the bare code, so the
    // user sees exactly what will be used.
    private void ConnectAddressBox_TextChanged(object sender, TextChangedEventArgs e)
    {
        string? clean = ExtractConnectionCode(ConnectAddressBox.Text);
        if (clean is null || clean == ConnectAddressBox.Text) return;
        ConnectAddressBox.Text = clean;
        ConnectAddressBox.CaretIndex = clean.Length;
    }

    private void OnTunnelStateChanged(TunnelState state)
    {
        Dispatcher.Invoke(() => ApplyTunnelState(state));
    }

    private void OnShortCodeStateChanged()
    {
        Dispatcher.BeginInvoke(() => ApplyTunnelState(_window.Tunnel.CurrentState));
    }

    private void OnShortCodeTaken()
    {
        Dispatcher.BeginInvoke(RestartHosting);
    }

    private void OnViewerConnected()
    {
        Dispatcher.Invoke(BeginConnectedUi);
    }

    private void BeginConnectedUi()
    {
        _viewerConnected = true;
        HostStatusDot.Fill = (Brush)FindResource("OkBrush");
        RefreshHostStatusText();
        HostStatsPanel.Visibility = Visibility.Visible;
        HostPingText.Text = "—";
        HostFpsText.Text = "—";
        HostElapsedText.Text = "00:00:00";
        _hostSessionStopwatch.Restart();
        _hostElapsedTimer.Start();
        _hostPingTimer.Start();
    }

    private void OnViewerDisconnected()
    {
        Dispatcher.Invoke(() =>
        {
            _viewerConnected = false;
            HostStatusDot.Fill = (Brush)FindResource("SubtitleBrush");
            RefreshHostStatusText();
            HostStatsPanel.Visibility = Visibility.Collapsed;
            _hostElapsedTimer.Stop();
            _hostPingTimer.Stop();
            _hostSessionStopwatch.Reset();
        });
    }

    private void RefreshHostStatusText()
    {
        HostStatusText.Text = _viewerConnected ? Loc("Home.MyAddress.Connected") : Loc("Home.MyAddress.Waiting");
        RefreshMascot();
    }

    // The header mascot reports what the hosting side is doing.
    internal void RefreshMascot()
    {
        HeaderMascot.Mood = _window.ConnectionRequestPending ? MascotMood.Wow
            : _viewerConnected ? MascotMood.Happy
            : _addressFailed ? MascotMood.Wow
            : _connectionCode is not null ? MascotMood.Idle
            : MascotMood.Wait;
    }

    // Shows the connection code in JetBrains Mono on teal highlighter
    // swipes, one per hyphen-separated segment so wrapped lines each keep
    // their own swipe.
    private void ShowAddress(string code)
    {
        _addressFailed = false;
        MyAddressSegments.Children.Clear();
        int start = 0;
        for (int i = 0; i < code.Length; i++)
        {
            if (code[i] != '-' && code[i] != '.' && i != code.Length - 1) continue;
            string segment = code[start..(i + 1)];
            start = i + 1;
            MyAddressSegments.Children.Add(new Highlight
            {
                Margin = new Thickness(0, 0, -8, 6),
                Child = new TextBlock { Text = segment, Style = (Style)FindResource("AddressText") },
            });
        }
        System.Windows.Automation.AutomationProperties.SetName(MyAddressSegments, code);
        MyAddressSegments.Visibility = Visibility.Visible;
        MyAddressText.Visibility = Visibility.Collapsed;
        RefreshMascot();
    }

    private void ShowAddressStatus(string text, bool isError)
    {
        _addressFailed = isError;
        MyAddressSegments.Visibility = Visibility.Collapsed;
        MyAddressText.Text = text;
        MyAddressText.Foreground = (Brush)FindResource(isError ? "ErrBrush" : "SubtitleBrush");
        MyAddressText.Visibility = Visibility.Visible;
        RefreshMascot();
    }

    // Real round-trip time from a ping this side sent — see
    // HostServer.SendPingAsync / PongReceived. Never simulated.
    private void OnHostPongReceived(double rttMs)
    {
        Dispatcher.Invoke(() => HostPingText.Text = $"{Math.Round(rttMs)} ms");
    }

    // Real outgoing capture rate/throughput — see HostServer.OutgoingStatsUpdated,
    // computed from the actual frames pushed to the viewer.
    private void OnHostStatsUpdated(int fps, double kbps)
    {
        Dispatcher.Invoke(() => HostFpsText.Text = fps.ToString());
    }

    private void OnServerError(string message)
    {
        Dispatcher.Invoke(() => ShowAddressStatus($"{Loc("Common.Error")}: {message}", isError: true));
    }

    private void CopyButton_Click(object sender, RoutedEventArgs e)
    {
        if (_connectionCode is null) return;
        Clipboard.SetText(_connectionCode);
        CopyIcon.Kind = DoodleKind.Check;
        _copiedTimer.Stop();
        _copiedTimer.Start();
    }

    private void ShareButton_Click(object sender, RoutedEventArgs e)
    {
        // No native share sheet on Windows for this — clipboard is the
        // practical equivalent (matches Copy) until a real share target
        // exists.
        if (_connectionCode is not null) Clipboard.SetText(_connectionCode);
    }

    private void NewAddressButton_Click(object sender, RoutedEventArgs e) => RestartHosting();

    private void RestartHosting()
    {
        _window.ShortCode.Release();
        _window.Server.Stop();
        _window.Tunnel.Stop();
        StartHosting();
    }

    private void LanguageCombo_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (LanguageCombo.SelectedIndex < 0) return;
        LocalizationManager.Instance.Language = (AppLanguage)LanguageCombo.SelectedIndex;
        RefreshHostStatusText();
    }

    private async void ConnectButton_Click(object sender, RoutedEventArgs e)
    {
        if (!TryParseConnectionCode(ConnectAddressBox.Text, out string? parsedHost, out string password))
        {
            SetConnectStatus(Loc("Home.Connect.InvalidCode"), isError: true);
            return;
        }

        SetConnectStatus(Loc("Home.Connect.Connecting"), isError: false);
        ConnectButton.IsEnabled = false;

        string host;
        if (parsedHost is not null)
        {
            host = parsedHost;
        }
        else
        {
            var (status, found) = await Rendezvous.LookupAsync(password);
            if (status != LookupStatus.Found || found is null)
            {
                ConnectButton.IsEnabled = true;
                SetConnectStatus(Loc(status switch
                {
                    LookupStatus.NotFound => "Home.Connect.CodeNotFound",
                    LookupStatus.RateLimited => "Home.Connect.RateLimited",
                    _ => "Home.Connect.ServiceUnavailable",
                }), isError: true);
                return;
            }
            host = found;
        }

        var client = new ViewerClient();
        var (success, error, _, _) = await client.ConnectAsync(host, password);

        ConnectButton.IsEnabled = true;

        if (!success)
        {
            SetConnectStatus($"{Loc("Common.Error")}: {error}", isError: true);
            client.Disconnect();
            return;
        }

        SetConnectStatus(string.Empty, isError: false);
        _window.NavigateToSession(client, host);
    }

    private void SetConnectStatus(string text, bool isError)
    {
        ConnectStatusText.Text = text;
        ConnectStatusText.Foreground = (Brush)FindResource(isError ? "ErrBrush" : "SubtitleBrush");
    }
}
