using GifRelay;
using System.Net.Sockets;
using System.Buffers.Binary;

ProfileTest.Run();
var list = Favorites.Parse("""
    {"format":"gifrelay-discord-v1","favorites":[
      {"url":"http://example.org/insecure.gif","order":3},
      {"url":"https://example.org/a.gif","order":1},
      {"url":"https://example.org/a.gif","order":2}]}
    """);
if (list.favorites.Single().order != 2) throw new Exception("Duplicate ordering failed");
var payload = list.Encode();
byte[] name = [0, 0, 0, 6, .. "iPhone"u8];
using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(30));
using var output = new MemoryStream();
try
{
    await Sync.Transfer(new MemoryStream(name), output, payload, _ => false, timeout.Token);
    throw new Exception("Rejected request succeeded");
}
catch (OperationCanceledException) when (output.Length == 0) { }

var ready = new TaskCompletionSource<ushort>(TaskCreationOptions.RunContinuationsAsynchronously);
var send = Sync.Send(payload, device => device == "iPhone", timeout.Token, port => ready.SetResult(port));
await await Task.WhenAny(send, ready.Task).WaitAsync(timeout.Token);
using var client = new TcpClient();
await client.ConnectAsync("127.0.0.1", await ready.Task, timeout.Token);
var stream = client.GetStream();
await stream.WriteAsync(name, timeout.Token);
var buffer = new byte[4 + payload.Length];
await stream.ReadExactlyAsync(buffer, timeout.Token);
if (BinaryPrimitives.ReadInt32BigEndian(buffer) != payload.Length || !buffer.AsSpan(4).SequenceEqual(payload))
    throw new Exception("Unexpected sync payload");
await stream.WriteAsync(new byte[] { 0, 0, 0, 1, 1 }, timeout.Token);
await send;
Console.WriteLine("Windows registration, rejection, transfer and acknowledgment passed.");
