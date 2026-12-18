using System.Runtime.InteropServices;
using NAudio.CoreAudioApi;

namespace MyVoice.Windows.Platform;

/// <summary>Windows' capture endpoints (Core Audio). UI thread only: the enumerator lives in its COM apartment.</summary>
static class AudioDevices
{
    static readonly Lazy<MMDeviceEnumerator> Enumerator = new(() => new MMDeviceEnumerator());
    static string? _lastError;

    /// <summary>The default microphone (Sound settings › Input) as an endpoint ID, or null when there is none.</summary>
    public static string? DefaultMicId()
    {
        try
        {
            if (!Enumerator.Value.TryGetDefaultAudioEndpoint(DataFlow.Capture, Role.Console, out var device)) return null;
            using (device) return device.ID;
        }
        catch (COMException e)
        {
            if (e.Message != _lastError) Log.Warn($"default mic could not be read: {e.Message}");
            _lastError = e.Message;
            return null;
        }
    }

    public static MMDevice Get(string id) => Enumerator.Value.GetDevice(id);

    /// <summary>Calls <paramref name="changed"/> on the calling thread's synchronization context whenever an audio
    /// endpoint appears, goes away, changes state or becomes the default (AirPods in or out of the case).</summary>
    public static IDisposable Watch(Action changed)
    {
        var client = Enumerator.Value.CreateNotificationClient(useSynchronizationContext: true);
        client.DeviceAdded += (_, _) => changed();
        client.DeviceRemoved += (_, _) => changed();
        client.DeviceStateChanged += (_, _) => changed();
        client.DefaultDeviceChanged += (_, _) => changed();
        return client;
    }
}
