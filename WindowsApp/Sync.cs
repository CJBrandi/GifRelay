using System.Buffers.Binary;
using System.Text;
using System.Threading.Channels;
using Windows.Networking.ServiceDiscovery.Dnssd;
using Windows.Networking.Sockets;

namespace GifRelay;

static class Sync
{
    public static async Task Send(byte[] data, Func<string, bool> approve, CancellationToken stop, Action<ushort>? ready = null)
    {
        using var listener = new StreamSocketListener();
        var connections = Channel.CreateBounded<StreamSocket>(4);
        listener.ConnectionReceived += (_, args) =>
        {
            if (!connections.Writer.TryWrite(args.Socket)) args.Socket.Dispose();
        };
        try
        {
            await listener.BindServiceNameAsync("0");
            var port = ushort.Parse(listener.Information.LocalPort);
            var service = new DnssdServiceInstance($"{Environment.MachineName}._gifrelay._tcp.local.", null, port);
            var result = await service.RegisterStreamSocketListenerAsync(listener);
            if (result.Status != DnssdRegistrationStatus.Success)
                throw new IOException($"Could not advertise Wi-Fi Sync ({result.Status}).");

            ready?.Invoke(port);
            while (true)
            {
                using var phone = await connections.Reader.ReadAsync(stop);
                using var input = phone.InputStream.AsStreamForRead();
                using var output = phone.OutputStream.AsStreamForWrite();
                string name;
                try { name = await ReadName(input, stop); }
                catch (Exception) when (!stop.IsCancellationRequested) { continue; }
                await Transfer(name, input, output, data, approve, stop);
                break;
            }
            GC.KeepAlive(service);
        }
        finally
        {
            connections.Writer.TryComplete();
            while (connections.Reader.TryRead(out var unused)) unused.Dispose();
        }
    }

    // Matches Shared/SyncFrame.swift. The phone sends its name, then acknowledges the saved list.
    static async Task<string> ReadName(Stream input, CancellationToken stop)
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
        return name;
    }

    internal static async Task Transfer(string name, Stream input, Stream output, byte[] data, Func<string, bool> approve, CancellationToken stop)
    {
        if (!approve(name)) throw new OperationCanceledException();
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(stop);
        timeout.CancelAfter(TimeSpan.FromSeconds(90));
        var header = new byte[4];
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
