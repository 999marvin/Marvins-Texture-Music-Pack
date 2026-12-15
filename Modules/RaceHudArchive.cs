using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using System.Text;

// U8 and Yaz0 handling adapted from the pack's earlier UiArchive tool.
public static class MarvinRaceHudArchive
{
    private const string ItemWindow = "game_image/ctrl/item_window_PUL.brctr";
    private const string OriginalController = "DBC4322E68D9941C548691C9DF4B3DB6CB6D715AC70BFFC0C23169D28F766788";
    private const string SavedController = "6A10E9B8766547DDAADBD8E3A639CF9F3F79E3E759702789F9384B562002DF4B";
    private const int ControllerSize = 724;

    public static byte[] ReadSavedController(string source)
    {
        var archive = Decode(File.ReadAllBytes(source));
        var controller = new byte[ControllerSize];
        Buffer.BlockCopy(archive, FindController(archive), controller, 0, controller.Length);
        if (Hash(controller, 0) != SavedController)
            throw new InvalidDataException("The saved item-box settings failed verification.");
        return controller;
    }

    public static bool WriteFixedArchive(string source, string destination, byte[] controller)
    {
        var compressed = File.ReadAllBytes(source);
        var archive = Decode(compressed);
        int offset = FindController(archive);
        string currentHash = Hash(archive, offset);
        if (currentHash == SavedController)
        {
            File.WriteAllBytes(destination, compressed);
            return true;
        }
        if (currentHash != OriginalController)
            return false;

        Buffer.BlockCopy(controller, 0, archive, offset, controller.Length);
        byte[] encoded = Encode(archive);
        if (!Decode(encoded).SequenceEqual(archive))
            throw new InvalidDataException("The patched race archive failed Yaz0 round-trip verification.");
        File.WriteAllBytes(destination, encoded);
        return true;
    }

    private static string Hash(byte[] bytes, int offset)
    {
        using (var sha = SHA256.Create())
            return BitConverter.ToString(sha.ComputeHash(bytes, offset, ControllerSize)).Replace("-", "");
    }

    private static int ReadInt(byte[] bytes, int offset)
    {
        return (bytes[offset] << 24) | (bytes[offset + 1] << 16) | (bytes[offset + 2] << 8) | bytes[offset + 3];
    }

    private static int FindController(byte[] archive)
    {
        if (archive.Length < 32 || ReadInt(archive, 0) != 0x55AA382D)
            throw new InvalidDataException("The race archive is missing its U8 header.");
        int root = ReadInt(archive, 4);
        if (root < 32 || root > archive.Length - 12)
            throw new InvalidDataException("Invalid U8 root entry.");
        int count = ReadInt(archive, root + 8);
        int dataStart = ReadInt(archive, 12);
        if (count < 1 || dataStart > archive.Length || dataStart < root || count > (dataStart - root) / 12)
            throw new InvalidDataException("Invalid U8 entry table.");
        int names = root + count * 12;
        var folders = new Stack<KeyValuePair<string, int>>();
        for (int index = 1; index < count; index++)
        {
            while (folders.Count != 0 && index >= folders.Peek().Value)
                folders.Pop();
            int entry = root + index * 12;
            int name = names + (ReadInt(archive, entry) & 0xFFFFFF);
            if (name >= dataStart)
                throw new InvalidDataException("Invalid U8 filename offset.");
            int end = Array.IndexOf(archive, (byte)0, name, dataStart - name);
            if (end < 0)
                throw new InvalidDataException("Invalid U8 filename.");
            string part = Encoding.ASCII.GetString(archive, name, end - name);
            string path = folders.Count == 0 ? part : folders.Peek().Key + "/" + part;
            if (archive[entry] == 1)
            {
                folders.Push(new KeyValuePair<string, int>(path, ReadInt(archive, entry + 8)));
                continue;
            }
            if (path != ItemWindow)
                continue;
            int offset = ReadInt(archive, entry + 4);
            if (offset >= dataStart && offset <= archive.Length - ControllerSize &&
                ReadInt(archive, entry + 8) == ControllerSize)
                return offset;
            throw new InvalidDataException("Unexpected item-box settings size.");
        }
        throw new InvalidDataException("The race archive has no Pulsar item-box settings.");
    }

    private static byte[] Decode(byte[] source)
    {
        if (source.Length < 16 || ReadInt(source, 0) != 0x59617A30)
            throw new InvalidDataException("The race archive is missing its Yaz0 header.");
        int length = ReadInt(source, 4);
        if (length < 32 || length > 16 * 1024 * 1024)
            throw new InvalidDataException("Unexpected Yaz0 archive size.");
        var output = new byte[length];
        int input = 16;
        int written = 0;
        while (written < length)
        {
            int flags = source[input++];
            for (int bit = 128; bit != 0 && written < length; bit >>= 1)
            {
                if ((flags & bit) != 0)
                {
                    output[written++] = source[input++];
                    continue;
                }
                int first = source[input++];
                int distance = ((first & 15) << 8 | source[input++]) + 1;
                int count = first >> 4;
                count = count == 0 ? source[input++] + 18 : count + 2;
                if (distance > written || count > length - written)
                    throw new InvalidDataException("Invalid Yaz0 reference.");
                for (int i = 0; i < count; i++, written++)
                    output[written] = output[written - distance];
            }
        }
        return output;
    }

    private static int MatchKey(byte[] source, int index)
    {
        return ((source[index] << 8) ^ (source[index + 1] << 4) ^ source[index + 2]) & 65535;
    }

    private static byte[] Encode(byte[] source)
    {
        var heads = new int[65536];
        var previous = new int[source.Length];
        for (int i = 0; i < heads.Length; i++)
            heads[i] = -1;
        using (var stream = new MemoryStream())
        {
            var header = new byte[16];
            Encoding.ASCII.GetBytes("Yaz0").CopyTo(header, 0);
            for (int i = 0; i < 4; i++)
                header[4 + i] = (byte)(source.Length >> (24 - 8 * i));
            stream.Write(header, 0, header.Length);
            int position = 0;
            while (position < source.Length)
            {
                long flagsOffset = stream.Position;
                stream.WriteByte(0);
                int flags = 0;
                for (int bit = 128; bit != 0 && position < source.Length; bit >>= 1)
                {
                    int best = 2;
                    int distance = 0;
                    int limit = Math.Min(273, source.Length - position);
                    if (limit >= 3)
                    {
                        int examined = 0;
                        int candidate = heads[MatchKey(source, position)];
                        while (candidate >= 0 && position - candidate <= 4096 && examined++ < 128)
                        {
                            int length = 0;
                            while (length < limit && source[candidate + length] == source[position + length])
                                length++;
                            if (length > best)
                            {
                                best = length;
                                distance = position - candidate - 1;
                                if (best == limit)
                                    break;
                            }
                            candidate = previous[candidate];
                        }
                    }
                    int advance = 1;
                    if (best >= 3)
                    {
                        if (best >= 18)
                        {
                            stream.WriteByte((byte)(distance >> 8));
                            stream.WriteByte((byte)distance);
                            stream.WriteByte((byte)(best - 18));
                        }
                        else
                        {
                            stream.WriteByte((byte)(((best - 2) << 4) | (distance >> 8)));
                            stream.WriteByte((byte)distance);
                        }
                        advance = best;
                    }
                    else
                    {
                        flags |= bit;
                        stream.WriteByte(source[position]);
                    }
                    int next = position + advance;
                    for (; position < next && position + 2 < source.Length; position++)
                    {
                        int key = MatchKey(source, position);
                        previous[position] = heads[key];
                        heads[key] = position;
                    }
                    position = next;
                }
                long end = stream.Position;
                stream.Position = flagsOffset;
                stream.WriteByte((byte)flags);
                stream.Position = end;
            }
            while ((stream.Length & 31) != 0)
                stream.WriteByte(0);
            return stream.ToArray();
        }
    }
}
