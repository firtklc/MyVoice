using MyVoice.Windows.Platform;

namespace MyVoice.Windows.Tests;

/// <summary>
/// UAT 2026-12-18: AirPods drop out of headset mode within ~15–30 s of the mic closing, and the next dictation waited
/// ~10 s for "speak now" (once 15 s: "Mic not delivering audio"). The spike kept the mic open from the moment the
/// AirPods came out of the case: every dictation was ready in 0.5 s.
/// </summary>
public class MicKeeperTests
{
    double _now;
    string? _defaultMic;
    int _defaultLookups;
    Exception? _openError;
    readonly Queue<Action> _ui = new();
    readonly List<(string Id, FakeSource Source)> _opened = [];

    MicKeeper Make() => new(
        () => { _defaultLookups++; return _defaultMic; },
        id =>
        {
            var source = new FakeSource { StartError = _openError };
            _opened.Add((id, source));
            return source;
        },
        _ui.Enqueue,
        () => _now);

    FakeSource Latest => _opened[^1].Source;

    void Pump() { while (_ui.TryDequeue(out var a)) a(); }

    /// <summary>Real-time 20 ms blocks for <paramref name="seconds"/>, polling like the UI timer.</summary>
    void Flow(MicKeeper keeper, double seconds, bool engineSilence = false)
    {
        for (var end = _now + seconds; _now < end - 1e-9; _now += 0.02)
        {
            keeper.Poll();
            if (keeper.IsOpen) Latest.Emit(1000, engineSilence: engineSilence);
        }
    }

    void Wait(MicKeeper keeper, double seconds)
    {
        for (var end = _now + seconds; _now < end - 1e-9; _now += 0.05) keeper.Poll();
    }

    [Fact]
    public void NothingOpensWithoutAMic()
    {
        var keeper = Make();
        Wait(keeper, 10);
        Assert.Empty(_opened);
        Assert.False(keeper.IsOpen);
    }

    [Fact]
    public void OpensTheMicAsSoonAsOneAppears()
    {
        var keeper = Make();
        keeper.Poll();
        _defaultMic = "airpods";            // AirPods out of the case
        keeper.DevicesChanged();            // Windows' endpoint notification
        keeper.Poll();
        Assert.Equal("airpods", Assert.Single(_opened).Id);
        Assert.True(Latest.Started);
        Assert.True(keeper.IsOpen);
    }

    [Fact]
    public void FindsANewMicWithoutANotificationToo()
    {
        var keeper = Make();
        keeper.Poll();
        _defaultMic = "airpods";            // a missed notification
        Wait(keeper, MicKeeper.RecheckSeconds - 0.1);
        Assert.Empty(_opened);
        Wait(keeper, 0.2);
        Assert.Single(_opened);
    }

    [Fact]
    public void DoesNotAskWindowsForTheDefaultMicOnEveryTick()
    {
        _defaultMic = "airpods";
        var keeper = Make();
        Wait(keeper, 10);                   // 200 UI ticks
        Assert.InRange(_defaultLookups, 1, 10 / MicKeeper.RecheckSeconds + 1);
    }

    [Fact]
    public void ClosesQuietlyWhenTheMicGoesAway()
    {
        _defaultMic = "airpods";
        var keeper = Make();
        Flow(keeper, 3);
        _defaultMic = null;                 // AirPods back in the case
        Latest.RaiseStopped(new IOException("The audio device has been disconnected"));
        Pump();
        Assert.True(Latest.Disposed);
        Assert.False(keeper.IsOpen);
        Wait(keeper, 10);
        Assert.Single(_opened);             // nothing to reopen
    }

    [Fact]
    public void ReopensWhenTheMicComesBack()
    {
        _defaultMic = "airpods";
        var keeper = Make();
        Flow(keeper, 1);
        _defaultMic = null;
        Latest.RaiseStopped(new IOException("disconnected"));
        Pump();
        Wait(keeper, 5);
        _defaultMic = "airpods";
        keeper.DevicesChanged();
        keeper.Poll();
        Assert.Equal(2, _opened.Count);
        Assert.True(keeper.IsOpen);
    }

    [Fact]
    public void FollowsANewDefaultMic()
    {
        _defaultMic = "airpods";
        var keeper = Make();
        Flow(keeper, 1);
        var airpods = Latest;
        _defaultMic = "usb";
        keeper.DevicesChanged();
        keeper.Poll();
        Assert.True(airpods.Disposed);
        Assert.Equal("usb", _opened[^1].Id);
        Assert.True(keeper.IsOpen);
    }

    [Fact]
    public void KeepsTheSameMicWhenNothingChanged()
    {
        _defaultMic = "airpods";
        var keeper = Make();
        keeper.Poll();
        keeper.DevicesChanged();            // e.g. a speaker was plugged in
        Flow(keeper, 10);
        Assert.Single(_opened);
        Assert.False(Latest.Disposed);
    }

    [Fact]
    public void ReopensAStreamThatStopsDeliveringAudio()
    {
        // E.g. after sleep: the stream stays "open" but nothing arrives, so the headset would drop the mic again.
        _defaultMic = "airpods";
        var keeper = Make();
        Flow(keeper, 2);
        var stalled = Latest;
        Wait(keeper, MicKeeper.StallSeconds - 0.2);
        Assert.Single(_opened);
        Wait(keeper, 0.4);
        Assert.True(stalled.Disposed);
        Assert.Equal(2, _opened.Count);
        Assert.True(keeper.IsOpen);
    }

    [Fact]
    public void WaitsForAHeadsetThatIsStillSwitchingToItsMic()
    {
        // Opening AirPods can take ~10 s before the first audio; reopening then would only restart the switch.
        _defaultMic = "airpods";
        var keeper = Make();
        Wait(keeper, 12);
        Assert.Single(_opened);
        Flow(keeper, 1);
        Assert.Single(_opened);
    }

    [Fact]
    public void SilencePaddedByTheAudioEngineIsNotAudioFromTheMic()
    {
        _defaultMic = "airpods";
        var keeper = Make();
        Flow(keeper, 1);
        Flow(keeper, MicKeeper.StallSeconds + 0.5, engineSilence: true);
        Assert.Equal(2, _opened.Count);
    }

    [Fact]
    public void RetriesAMicThatFailedToOpenLater()
    {
        _defaultMic = "airpods";
        _openError = new UnauthorizedAccessException("denied");
        var keeper = Make();
        keeper.Poll();
        Assert.True(Latest.Disposed);
        Assert.False(keeper.IsOpen);
        Wait(keeper, MicKeeper.RetrySeconds - 0.2);
        Assert.Single(_opened);             // no retry on every tick
        _openError = null;
        Wait(keeper, 0.4);
        Assert.Equal(2, _opened.Count);
        Assert.True(keeper.IsOpen);
    }

    [Fact]
    public void AStreamThatKeepsStoppingIsNotReopenedOnEveryTick()
    {
        // Code review finding: a mic that opens and then stops at once (still connecting, or a driver glitch) was
        // reopened on the very next 50 ms tick, forever, logging twice each time.
        _defaultMic = "airpods";
        var keeper = Make();
        for (var end = _now + 3; _now < end - 1e-9; _now += 0.05)
        {
            keeper.Poll();
            if (keeper.IsOpen) { Latest.RaiseStopped(new IOException("device invalidated")); Pump(); }
        }
        Assert.InRange(_opened.Count, 2, 3 / MicKeeper.RetrySeconds + 1);
    }

    [Fact]
    public void AStopFromAReplacedStreamIsIgnored()
    {
        _defaultMic = "airpods";
        var keeper = Make();
        Flow(keeper, 1);
        var old = Latest;
        _defaultMic = "usb";
        keeper.DevicesChanged();
        keeper.Poll();
        old.RaiseStopped(new IOException("disconnected"));
        Pump();
        Assert.True(keeper.IsOpen);
        Assert.False(Latest.Disposed);
    }

    [Fact]
    public void DisposeClosesTheMicForGood()
    {
        _defaultMic = "airpods";
        var keeper = Make();
        Flow(keeper, 1);
        keeper.Dispose();
        Assert.True(Latest.Disposed);
        Assert.False(keeper.IsOpen);
        Latest.RaiseStopped();
        Pump();
        keeper.DevicesChanged();
        Wait(keeper, 10);
        Assert.Single(_opened);
    }
}
