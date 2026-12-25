using System.Buffers.Binary;
using System.Text;
using Snappier;

namespace GifRelay;

// Read the one Discord settings key from Chromium's live LevelDB files. Opening the
// database through LevelDB itself would require an exclusive lock on Discord's profile.
sealed class DiscordCache(string domain)
{
    readonly byte[] key = Encoding.UTF8.GetBytes($"_https://{domain}\0\u0001UserSettingsProtoStore-Cache");
    long newest = -1;
    byte[]? setting;

    public static byte[]? Read(string directory, string domain)
    {
        var cache = new DiscordCache(domain);
        foreach (var file in Directory.EnumerateFiles(directory))
        {
            var extension = Path.GetExtension(file);
            if (extension is not (".ldb" or ".log")) continue;
            using var input = File.Open(file, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
            if (input.Length > 64 * 1024 * 1024) throw new InvalidDataException();
            var bytes = new byte[input.Length];
            input.ReadExactly(bytes);
            if (extension == ".log") cache.Log(bytes);
            else cache.Table(bytes);
        }
        return cache.setting;
    }

    void Accept(long sequence, ReadOnlySpan<byte> data)
    {
        if (sequence <= newest) return;
        newest = sequence;
        setting = data.IsEmpty ? null : data.ToArray();
    }

    ref struct Cursor(ReadOnlySpan<byte> data)
    {
        public ReadOnlySpan<byte> Rest = data;
        public ReadOnlySpan<byte> Take(int count)
        {
            if ((uint)count > Rest.Length) throw new InvalidDataException();
            var part = Rest[..count];
            Rest = Rest[count..];
            return part;
        }

        public int Number()
        {
            int number = 0;
            for (int shift = 0; shift < 32; shift += 7)
            {
                byte b = Take(1)[0];
                if (shift == 28 && b > 7) throw new InvalidDataException();
                number |= (b & 127) << shift;
                if (b < 128) return number;
            }
            throw new InvalidDataException();
        }
        public ReadOnlySpan<byte> Blob() => Take(Number());
    }

    // Write batches may cross 32 KiB log blocks. Ignore an incomplete final write.
    void Log(ReadOnlySpan<byte> file)
    {
        using var record = new MemoryStream();
        while (!file.IsEmpty)
        {
            int length = Math.Min(file.Length, 32768);
            var block = new Cursor(file[..length]);
            file = file[length..];
            while (block.Rest.Length >= 7)
            {
                var header = block.Take(7);
                int size = BinaryPrimitives.ReadUInt16LittleEndian(header[4..]);
                byte kind = header[6];
                if (kind == 0 || size > block.Rest.Length) break;
                if (kind is 1 or 2) record.SetLength(0);
                record.Write(block.Take(size));
                if (kind is not (1 or 4)) continue;
                var batch = new Cursor(record.GetBuffer().AsSpan(0, (int)record.Length));
                long sequence = BinaryPrimitives.ReadInt64LittleEndian(batch.Take(8));
                int count = BinaryPrimitives.ReadInt32LittleEndian(batch.Take(4));
                for (int i = 0; i < count; i++)
                {
                    bool deleted = batch.Take(1)[0] == 0;
                    var name = batch.Blob();
                    var value = deleted ? default : batch.Blob();
                    if (name.SequenceEqual(key)) Accept(sequence + i, value);
                }
            }
        }
    }

    void Table(byte[] file)
    {
        if (file.Length < 48) throw new InvalidDataException();
        var footer = new Cursor(file.AsSpan(file.Length - 48));
        footer.Number(); // Skip metaindex offset and size.
        footer.Number();
        Entries(Block(file, footer.Rest), file, index: true);
    }

    static ReadOnlySpan<byte> Block(byte[] file, ReadOnlySpan<byte> handle)
    {
        var cursor = new Cursor(handle);
        int offset = cursor.Number(), size = cursor.Number();
        if (offset >= file.Length || size >= file.Length - offset) throw new InvalidDataException();
        var bytes = file.AsSpan(offset, size);
        return file[offset + size] switch
        {
            0 => bytes,
            1 when Snappy.GetUncompressedLength(bytes) <= 16 * 1024 * 1024 => Snappy.DecompressToArray(bytes),
            _ => throw new InvalidDataException()
        };
    }

    // Table keys share a prefix with the previous key. The final eight bytes
    // encode the sequence number and whether the value was deleted.
    void Entries(ReadOnlySpan<byte> block, byte[] file, bool index)
    {
        if (block.Length < 4) throw new InvalidDataException();
        int restarts = BinaryPrimitives.ReadInt32LittleEndian(block[^4..]);
        if (restarts < 0 || restarts > block.Length / 4 - 1) throw new InvalidDataException();
        var entries = new Cursor(block[..^(4 * (restarts + 1))]);
        var name = new byte[key.Length + 8];
        while (!entries.Rest.IsEmpty)
        {
            int shared = entries.Number(), suffix = entries.Number(), length = entries.Number();
            var tail = entries.Take(suffix);
            var value = entries.Take(length);
            if (index)
            {
                Entries(Block(file, value), file, index: false);
                continue;
            }
            if (shared > name.Length) continue;
            tail[..Math.Min(suffix, name.Length - shared)].CopyTo(name.AsSpan(shared));
            if (shared + suffix != name.Length || !name.AsSpan(0, key.Length).SequenceEqual(key)) continue;
            long trailer = BinaryPrimitives.ReadInt64LittleEndian(name.AsSpan(key.Length));
            Accept(trailer >> 8, (trailer & 255) == 1 ? value : default);
        }
    }
}
