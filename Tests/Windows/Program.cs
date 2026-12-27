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
foreach (var (link, expired) in new[] {
    ("https://cdn.discordapp.com/attachments/1/2/a.gif?ex=1&is=2&hm=3", true),
    ("//media.discordapp.net/attachments/1/2/a.gif?is=2&ex=1&hm=3", true),
    ("https://cdn.discordapp.com/attachments/1/2/a.gif?ex=ffffffff&is=2&hm=3", false),
    ("https://example.org/attachments/a.gif?ex=1", false) })
    if (new Favorite("https://example.org/a", link, 1).Expired() != expired) throw new Exception($"Wrong expiry for {link}");
var payload = list.Encode();
byte[] name = [0, 0, 0, 6, .. "iPhone"u8];
using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(30));
using var output = new MemoryStream();
try
{
    await Sync.Transfer("iPhone", new MemoryStream(), output, payload, _ => false, timeout.Token);
    throw new Exception("Rejected request succeeded");
}
catch (OperationCanceledException) when (output.Length == 0) { }

var ready = new TaskCompletionSource<ushort>(TaskCreationOptions.RunContinuationsAsynchronously);
var send = Sync.Send(payload, device => device == "iPhone", timeout.Token, port => ready.SetResult(port));
await await Task.WhenAny(send, ready.Task).WaitAsync(timeout.Token);
using (var dropped = new TcpClient())
    await dropped.ConnectAsync("127.0.0.1", await ready.Task, timeout.Token);
using (var invalid = new TcpClient())
{
    await invalid.ConnectAsync("127.0.0.1", await ready.Task, timeout.Token);
    await invalid.GetStream().WriteAsync(new byte[4], timeout.Token);
}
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
