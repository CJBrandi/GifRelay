using System.Buffers.Binary;
using System.Text;
using Windows.Networking.ServiceDiscovery.Dnssd;
using Windows.Networking.Sockets;

namespace GifRelay;

static class Sync
{
    public static async Task Send(byte[] data, Func<string, bool> approve, CancellationToken stop, Action<ushort>? ready = null)
    {
        using var listener = new StreamSocketListener();
        var pending = new TaskCompletionSource<StreamSocket>(TaskCreationOptions.RunContinuationsAsynchronously);
        listener.ConnectionReceived += (_, args) =>
        {
            if (!pending.TrySetResult(args.Socket)) args.Socket.Dispose();
        };
        using var registration = stop.Register(() => pending.TrySetCanceled(stop));
        try
        {
            await listener.BindServiceNameAsync("0");
            var port = ushort.Parse(listener.Information.LocalPort);
            var service = new DnssdServiceInstance($"{Environment.MachineName}._gifrelay._tcp.local.", null, port);
            var result = await service.RegisterStreamSocketListenerAsync(listener);
            if (result.Status != DnssdRegistrationStatus.Success)
                throw new IOException($"Could not advertise Wi-Fi Sync ({result.Status}).");

            ready?.Invoke(port);
            var phone = await pending.Task;
            using var input = phone.InputStream.AsStreamForRead();
            using var output = phone.OutputStream.AsStreamForWrite();
            await Transfer(input, output, data, approve, stop);
            GC.KeepAlive(service);
        }
        finally
        {
            if (!pending.TrySetCanceled() && pending.Task.IsCompletedSuccessfully)
                pending.Task.Result.Dispose();
        }
    }

    // Matches Shared/SyncFrame.swift. The phone sends its name, then acknowledges the saved list.
    internal static async Task Transfer(Stream input, Stream output, byte[] data, Func<string, bool> approve, CancellationToken stop)
    {
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(stop);
        timeout.CancelAfter(TimeSpan.FromSeconds(20));
        var header = new byte[4];
        await input.ReadExactlyAsync(header, timeout.Token);
        int size = BinaryPrimitives.ReadInt32BigEndian(header);
        if (size is < 1 or > 128) throw new InvalidDataException("Invalid device name length.");
        var bytes = new byte[size];
        await input.ReadExactlyAsync(bytes, timeout.Token);
        var name = new UTF8Encoding(false, true).GetString(bytes);
        if (string.IsNullOrWhiteSpace(name) || name.Any(c => char.IsControl(c) ||
            char.GetUnicodeCategory(c) == System.Globalization.UnicodeCategory.Format))
            throw new InvalidDataException("Invalid device name.");

        timeout.CancelAfter(TimeSpan.FromSeconds(90));
        if (!approve(name)) throw new OperationCanceledException();
        BinaryPrimitives.WriteInt32BigEndian(header, data.Length);
        await output.WriteAsync(header, timeout.Token);
        await output.WriteAsync(data, timeout.Token);
        await output.FlushAsync(timeout.Token);
        var reply = new byte[5];
        await input.ReadExactlyAsync(reply, timeout.Token);
        if (!reply.SequenceEqual(new byte[] { 0, 0, 0, 1, 1 }))
            throw new IOException("The phone did not confirm saving the favorites.");
    }
}
