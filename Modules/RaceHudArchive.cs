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
        int node;
        if (!ReadFileNodes(archive).TryGetValue(ItemWindow, out node))
            throw new InvalidDataException("The race archive has no Pulsar item-box settings.");
        if (ReadInt(archive, node + 8) != ControllerSize)
            throw new InvalidDataException("Unexpected item-box settings size.");
        return ReadInt(archive, node + 4);
    }

    private static Dictionary<string, int> ReadFileNodes(byte[] archive)
    {
        var files = new Dictionary<string, int>(StringComparer.Ordinal);
        if (archive.Length < 32 || ReadInt(archive, 0) != 0x55AA382D)
            throw new InvalidDataException("The archive is missing its U8 header.");
        int root = ReadInt(archive, 4);
        if (root < 32 || root > archive.Length - 12)
            throw new InvalidDataException("Invalid U8 root entry.");
        int count = ReadInt(archive, root + 8);
        int dataStart = ReadInt(archive, 12);
        if (count < 1 || dataStart > archive.Length || dataStart < root + 12 || count > (dataStart - root) / 12)
            throw new InvalidDataException("Invalid U8 entry table.");
        int names = root + count * 12;
        var folders = new Stack<KeyValuePair<string, int>>();
        for (int index = 1; index < count; index++)
        {
            while (folders.Count != 0 && index >= folders.Peek().Value)
                folders.Pop();
            int entry = root + index * 12;
            int name = names + (ReadInt(archive, entry) & 0xFFFFFF);
            if (name < names || name >= dataStart)
                throw new InvalidDataException("Invalid U8 filename offset.");
            int end = Array.IndexOf(archive, (byte)0, name, dataStart - name);
            if (end < 0)
                throw new InvalidDataException("Invalid U8 filename.");
            string part = Encoding.ASCII.GetString(archive, name, end - name);
            string path = folders.Count == 0 ? part : folders.Peek().Key + "/" + part;
            // Some disc archives wrap the whole tree in an extra "." directory.
            if (path.StartsWith("./", StringComparison.Ordinal))
                path = path.Substring(2);
            if (archive[entry] == 1)
            {
                folders.Push(new KeyValuePair<string, int>(path, ReadInt(archive, entry + 8)));
                continue;
            }
            int offset = ReadInt(archive, entry + 4);
            int size = ReadInt(archive, entry + 8);
            if (archive[entry] != 0 || size < 0 || offset < dataStart || offset > archive.Length - size)
                throw new InvalidDataException("Invalid U8 file range: " + path);
            files.Add(path, entry);
        }
        return files;
    }

    // 6.14.3 stores the same HUD in every language, with different race text.
    // The verified pack supplies the larger U8 tree, including the extra glyphs.
    public sealed class ClassicHud
    {
        private const string StockHud = "A00FF62015FA50D8898DC0BC467129B0E601E7411764CA78BE8F66CEFEE58B45";
        private readonly byte[] theme;
        private readonly Dictionary<string, int> entries;

        public ClassicHud(string path)
        {
            byte[] file = File.ReadAllBytes(path);
            using (var sha = SHA256.Create())
            {
                if (BitConverter.ToString(sha.ComputeHash(file)).Replace("-", "") !=
                    "6E6853964F1F482A09BF15F2C332D3A4C23F54A7757D6A0E41255A545DD12080")
                    throw new InvalidDataException("Expected the original bundled MKDD HUD. Extract the full pack again.");
            }
            theme = Decode(file);
            entries = ReadFileNodes(theme);
        }

        private static bool IsHud(string path)
        {
            return path.StartsWith("game_image/", StringComparison.Ordinal);
        }

        private static string HudDigest(byte[] data, Dictionary<string, int> nodes)
        {
            using (var sha = SHA256.Create())
            using (var signature = new MemoryStream())
            {
                foreach (string path in nodes.Keys.Where(IsHud).OrderBy(k => k, StringComparer.Ordinal))
                {
                    int node = nodes[path];
                    byte[] name = Encoding.ASCII.GetBytes(path);
                    signature.Write(name, 0, name.Length);
                    signature.WriteByte(0);
                    byte[] digest = sha.ComputeHash(data, ReadInt(data, node + 4), ReadInt(data, node + 8));
                    signature.Write(digest, 0, digest.Length);
                }
                return BitConverter.ToString(sha.ComputeHash(signature.ToArray())).Replace("-", "");
            }
        }

        public bool WriteOverlay(string source, string destination)
        {
            byte[] current = Decode(File.ReadAllBytes(source));
            var nodes = ReadFileNodes(current);
            if (HudDigest(current, nodes) != StockHud || nodes.Keys.Except(entries.Keys).Any() ||
                entries.Keys.Any(path => !IsHud(path) && !nodes.ContainsKey(path)))
                return false;

            // Keep every installed non-HUD file, including both localized BMGs.
            // Recompute offsets since the translated messages vary in size.
            int header = ReadInt(theme, 12);
            byte[] output;
            using (var stream = new MemoryStream())
            {
                stream.Write(theme, 0, header);
                foreach (var pair in entries.OrderBy(item => ReadInt(theme, item.Value + 4)))
                {
                    bool useTheme = IsHud(pair.Key);
                    byte[] data = useTheme ? theme : current;
                    int node = useTheme ? pair.Value : nodes[pair.Key];
                    int length = ReadInt(data, node + 8);
                    stream.Position = (stream.Position + 31) & ~31L;
                    int start = checked((int)stream.Position);
                    stream.Write(data, ReadInt(data, node + 4), length);
                    stream.Position = pair.Value + 4;
                    WriteInt(stream, start);
                    WriteInt(stream, length);
                    stream.Position = start + length;
                }
                stream.SetLength((stream.Length + 31) & ~31L);
                output = stream.ToArray();
            }
            byte[] encoded = Encode(output);
            if (!Decode(encoded).SequenceEqual(output))
                throw new InvalidDataException("MKDD HUD archive verification failed.");
            File.WriteAllBytes(destination, encoded);
            return true;
        }

        private static void WriteInt(Stream stream, int number)
        {
            for (int shift = 24; shift >= 0; shift -= 8)
                stream.WriteByte((byte)(number >> shift));
        }
    }

    public sealed class DialogTheme
    {
        private static readonly string[] Messages = {
            "message_window/blyt/black_down.brlyt",
            "message_window/blyt/common_w017_message.brlyt",
            "message_window/blyt/common_w022_message_half.brlyt",
            "message_window/blyt/common_w079_message_quarter.brlyt",
            "message_window/blyt/common_w127_yes_no_message_window.brlyt",
            "message_window/timg/tt_fukidashi_window_kado_common.tpl",
            "message_window/timg/tt_pattern_chek_alpha_nasi_32x32.tpl"
        };
        // SHA-256 of the concatenated uppercase file digests, in each group's listed order.
        private const string Stock = "995AFE1BEB165D78FEF6FEEF87431E46800C799AA1A5E81D1390992FDBF6AB3F";
        private const string StockBackdrop = "E45631E08BB33A1A68944C25FC38CEA1C72F5E692A75101B2621C9643518218B";
        private const string Themed = "FFE93849402C11E8018F79575B2F0FA30EC163A0E96274ED7249C6B5BA66ABF7";
        private static readonly string[] Connect = {
            "pad_recognize/blyt/common_w056_message_connect_window.brlyt",
            "pad_recognize/timg/tt_fukidashi_window_kado_common.tpl",
            "pad_recognize/timg/tt_pattern_chek_alpha_nasi_32x32.tpl"
        };
        private const string WiiConnect = "B727C45F7CCCEBB94763E1977A2BB7DC09AB1532CEF80D6276E26C7979BB38EB";
        private const string MixedConnect = "9BFE69FE2B1EB3E727587EF50A9D93798E727E436C438D7F0C68907757B4C897";
        private const string ThemedConnect = "7D069A6217887AB38009F773F85C4D05DF563CFA743E23C60DB626E109E79E73";
        private readonly byte[] donor;
        private readonly Dictionary<string, int> donorNodes;

        private static string Signature(byte[] data, Dictionary<string, int> nodes, string[] paths)
        {
            using (var sha = SHA256.Create())
            {
                var hashes = new StringBuilder();
                foreach (string path in paths)
                {
                    int node;
                    if (!nodes.TryGetValue(path, out node))
                        return null;
                    byte[] hash = sha.ComputeHash(data, ReadInt(data, node + 4), ReadInt(data, node + 8));
                    hashes.Append(BitConverter.ToString(hash).Replace("-", ""));
                }
                return BitConverter.ToString(sha.ComputeHash(Encoding.ASCII.GetBytes(hashes.ToString()))).Replace("-", "");
            }
        }

        public DialogTheme(string globePath)
        {
            donor = Decode(File.ReadAllBytes(globePath));
            donorNodes = ReadFileNodes(donor);
            if (Signature(donor, donorNodes, Messages) != Themed ||
                Signature(donor, donorNodes, Connect) != MixedConnect)
                throw new InvalidDataException("The bundled Globe dialog theme failed verification.");
        }

        private static void PutInt(byte[] data, int index, int value)
        {
            for (int i = 0; i < 4; i++)
                data[index + i] = (byte)(value >> (24 - 8 * i));
        }

        public bool WriteOverlay(string source, string destination)
        {
            byte[] data = Decode(File.ReadAllBytes(source));
            var nodes = ReadFileNodes(data);
            string messages = Signature(data, nodes, Messages);
            string connect = Signature(data, nodes, Connect);

            // Match the corresponding MKDD archive. Multiplayer keeps its own
            // backdrop. Other Darky variants and unknown combinations pass through.
            string target = Themed;
            var replacements = new Dictionary<string, int>();
            switch (Path.GetFileName(source).ToLowerInvariant())
            {
                case "race.szs":
                case "title.szs":
                    if (messages != Stock || connect != WiiConnect)
                        return false;
                    foreach (string path in Messages)
                        replacements.Add(path, donorNodes[path]);
                    break;
                case "menumulti.szs":
                    if (messages != StockBackdrop || connect != MixedConnect)
                        return false;
                    target = StockBackdrop;
                    break;
                case "channel.szs":
                case "event.szs":
                case "globe.szs":
                case "menuother.szs":
                case "menusingle.szs":
                    if (messages != Themed || connect != MixedConnect)
                        return false;
                    break;
                default:
                    return false;
            }

            // Globe has the MKDD W056 layout. Its two verified matching textures
            // live in message_window. W055 (controller picture) has its own art.
            replacements.Add(Connect[0], donorNodes[Connect[0]]);
            foreach (string path in Connect.Skip(1))
                replacements.Add(path, donorNodes["message_window" + path.Substring("pad_recognize".Length)]);

            // Each Wii checker grows by 1024 bytes. Copy gaps and trailing data
            // verbatim, adjusting offsets for both independent texture groups.
            int end = ReadInt(data, 12);
            byte[] output;
            using (var stream = new MemoryStream())
            {
                stream.Write(data, 0, end);
                foreach (var file in nodes.OrderBy(pair => ReadInt(data, pair.Value + 4)))
                {
                    int node = file.Value;
                    int start = ReadInt(data, node + 4);
                    int size = ReadInt(data, node + 8);
                    if (start < end)
                        throw new InvalidDataException("Overlapping UI files.");
                    stream.Write(data, end, start - end);
                    PutInt(data, node + 4, checked((int)stream.Position));
                    int from;
                    if (replacements.TryGetValue(file.Key, out from))
                    {
                        int length = ReadInt(donor, from + 8);
                        int growth = file.Key == Messages.Last() || file.Key == Connect.Last() ? 1024 : 0;
                        if (length != size + growth)
                            throw new InvalidDataException("Unexpected dialog file size: " + file.Key);
                        PutInt(data, node + 8, length);
                        stream.Write(donor, ReadInt(donor, from + 4), length);
                    }
                    else
                        stream.Write(data, start, size);
                    end = start + size;
                }
                stream.Write(data, end, data.Length - end);
                stream.Position = 0;
                stream.Write(data, 0, ReadInt(data, 12));
                output = stream.ToArray();
            }
            var encoded = Encode(output);
            var result = ReadFileNodes(output);
            if (!Decode(encoded).SequenceEqual(output) || Signature(output, result, Messages) != target ||
                Signature(output, result, Connect) != ThemedConnect)
                throw new InvalidDataException("GCN dialog overlay failed verification.");
            File.WriteAllBytes(destination, encoded);
            return true;
        }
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
