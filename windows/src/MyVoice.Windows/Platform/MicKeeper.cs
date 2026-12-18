namespace MyVoice.Windows.Platform;

/// <summary>
/// Keeps the default microphone open between dictations, so a Bluetooth headset stays in headset (mic) mode. AirPods
/// drop out of it within ~15–30 s of the mic closing, and switching back made the next dictation wait ~10 s (UAT
/// 2026-12-18). With this stream holding the mic, each dictation's own stream is ready in 0.5 s.
/// Nothing is kept: a block only shows that the mic is alive. Opens when a mic appears (AirPods out of the case),
/// closes quietly when it goes (back in the case), follows a new default mic, and reopens a stream that stops
/// delivering audio. UI thread only: <see cref="Poll"/> runs on the UI timer, <see cref="DevicesChanged"/> on
/// Windows' endpoint notifications; stop notifications come back through <c>post</c>.
/// </summary>
sealed class MicKeeper(Func<string?> defaultMicId, Func<string, IAudioSource> create, Action<Action> post, Func<double> now) : IDisposable
{
    /// <summary>Look for a new or changed mic this often even without a notification.</summary>
    public const double RecheckSeconds = 2;

    /// <summary>Wait this long after a mic failed to open before trying again. UAT: AirPods that are still connecting
    /// refuse for a moment ("device disconnected or reconfigured"); a 5 s wait left them without a kept mic for 5 s.</summary>
    public const double RetrySeconds = 1;

    /// <summary>A stream that delivered audio and then nothing for this long is reopened (e.g. after sleep).
    /// Measured: AirPods deliver a block at least every ~40 ms once flowing.</summary>
    public const double StallSeconds = 5;

    sealed class Held(IAudioSource source, string deviceId)
    {
        public readonly IAudioSource Source = source;
        public readonly string DeviceId = deviceId;
        public double LastAudioAt = double.NaN; // written on the audio thread (Volatile)
    }

    Held? _held;
    double _nextCheck;
    string? _lastFailure;
    bool _disposed;

    public bool IsOpen => _held is not null;

    /// <summary>A capture device appeared, went away or became the default: check on the next <see cref="Poll"/>.</summary>
    public void DevicesChanged() => _nextCheck = 0;

    public void Poll()
    {
        if (_disposed) return;
        var t = now();
        if (_held is { } held && Volatile.Read(ref held.LastAudioAt) is var last && t - last > StallSeconds)
        {
            Log.Warn($"kept mic delivered no audio for {StallSeconds} s — reopening");
            Drop(held);
            _nextCheck = t;
        }
        if (t < _nextCheck) return;
        _nextCheck = t + RecheckSeconds;

        var id = defaultMicId();
        if (_held is { } current)
        {
            if (current.DeviceId == id) return;
            Log.Info(id is null ? "kept mic is no longer the default — closing it" : "default mic changed — keeping the new one open");
            Drop(current);
        }
        if (id is not null) Open(id, t);
    }

    void Open(string id, double t)
    {
        var source = create(id);
        var held = new Held(source, id);
        source.Samples += (samples, engineSilence) =>
        {
            if (!engineSilence && samples.Length > 0) Volatile.Write(ref held.LastAudioAt, now()); // padding isn't the device delivering
        };
        source.Stopped += error => post(() => OnStopped(held, error));
        try
        {
            source.Start();
        }
        catch (Exception e)
        {
            source.Dispose();
            if (e.Message != _lastFailure) Log.Warn($"mic could not be kept open: {e.Message}"); // once per reason, not every retry
            _lastFailure = e.Message;
            _nextCheck = t + RetrySeconds;
            return;
        }
        _held = held;
        _lastFailure = null;
        Log.Info($"mic kept open — {source.DeviceName}");
    }

    void OnStopped(Held held, Exception? error)
    {
        if (_held != held) return; // already replaced or closed
        Log.Info($"kept mic closed: {error?.Message ?? "it stopped"}"); // AirPods back in the case
        Drop(held);
        // Look again soon (another mic may be the default now), but not at once: a stream that stops right after
        // opening would otherwise be reopened on every tick. A device notification still checks immediately.
        _nextCheck = now() + RetrySeconds;
    }

    void Drop(Held held)
    {
        if (_held == held) _held = null;
        held.Source.Dispose();
    }

    public void Dispose()
    {
        _disposed = true;
        if (_held is { } held) Drop(held);
    }
}
