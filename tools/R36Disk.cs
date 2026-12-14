// Raw-disk helpers for Write-R36Card.ps1 (compiled by PowerShell's Add-Type).
// The copy/hash logic works on plain Streams so it can be tested on ordinary
// files (tools/tests/Test-R36Disk.ps1) without touching any disk.
using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using Microsoft.Win32.SafeHandles;

public static class R36Disk {
  [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
  static extern SafeFileHandle CreateFile(string name, uint access, uint share, IntPtr sa, uint disp, uint flags, IntPtr tmpl);
  [DllImport("kernel32.dll", SetLastError=true)]
  static extern bool DeviceIoControl(SafeFileHandle h, uint code, IntPtr inBuf, int inSize, byte[] outBuf, int outSize, out int ret, IntPtr ov);
  const uint GENERIC_READ = 0x80000000, GENERIC_WRITE = 0x40000000, SHARE_RW = 3, OPEN_EXISTING = 3, WRITE_THROUGH = 0x80000000;
  const uint FSCTL_LOCK_VOLUME = 0x00090018, FSCTL_DISMOUNT_VOLUME = 0x00090020;
  const uint IOCTL_DISK_GET_LENGTH_INFO = 0x0007405C, IOCTL_DISK_UPDATE_PROPERTIES = 0x00070140;
  public const int Chunk = 4 * 1024 * 1024;

  // ---------------- pure stream logic (unit-tested) ----------------

  // Copies src to dst in sector-multiple writes. Sector 0 (the partition
  // table) is written LAST, so Windows does not see a half-written card as a
  // valid new disk while the copy is running. The tail is zero-padded to 512.
  public static long CopyImage(Stream src, Stream dst, Action<long> progress) {
    long len = src.Length;
    if (len < 512) throw new IOException("Image too short");
    var first = new byte[512];
    ReadFull(src, first, 512);
    var buf = new byte[Chunk];
    long pos = 512;
    dst.Seek(512, SeekOrigin.Begin);
    while (pos < len) {
      int want = (int)Math.Min(Chunk, len - pos);
      int got = ReadFull(src, buf, want);
      if (got != want) throw new IOException("Short read from image at " + pos);
      int padded = (got + 511) / 512 * 512;
      if (padded > got) Array.Clear(buf, got, padded - got);
      dst.Write(buf, 0, padded);
      pos += got;
      if (progress != null) progress(pos);
    }
    dst.Flush();
    dst.Seek(0, SeekOrigin.Begin);
    dst.Write(first, 0, 512);
    dst.Flush();
    return pos;
  }

  // SHA-256 of the first len bytes of s, reading in sector-multiple blocks.
  public static string HashPrefix(Stream s, long len, Action<long> progress) {
    using (var sha = SHA256.Create()) {
      var buf = new byte[Chunk]; long pos = 0;
      s.Seek(0, SeekOrigin.Begin);
      while (pos < len) {
        int want = (int)Math.Min(Chunk, (len - pos + 511) / 512 * 512);
        int got = ReadFull(s, buf, want);
        int use = (int)Math.Min(got, len - pos);
        if (use <= 0) break;
        sha.TransformBlock(buf, 0, use, null, 0);
        pos += use;
        if (progress != null) progress(pos);
        if (got < want) break;
      }
      sha.TransformFinalBlock(new byte[0], 0, 0);
      if (pos != len) throw new IOException("Read back only " + pos + " of " + len + " bytes");
      return BitConverter.ToString(sha.Hash).Replace("-", "").ToLowerInvariant();
    }
  }

  // SHA-256 of bytes [offset, offset+len) of s. offset must be a multiple of 512.
  public static string HashRange(Stream s, long offset, long len) {
    if (offset % 512 != 0) throw new ArgumentException("offset must be sector aligned");
    using (var sha = SHA256.Create()) {
      var buf = new byte[Chunk]; long pos = 0;
      s.Seek(offset, SeekOrigin.Begin);
      while (pos < len) {
        int want = (int)Math.Min(Chunk, (len - pos + 511) / 512 * 512);
        int got = ReadFull(s, buf, want);
        int use = (int)Math.Min(got, len - pos);
        if (use <= 0) break;
        sha.TransformBlock(buf, 0, use, null, 0);
        pos += use;
        if (got < want) break;
      }
      sha.TransformFinalBlock(new byte[0], 0, 0);
      if (pos != len) throw new IOException("Read only " + pos + " of " + len + " bytes at offset " + offset);
      return BitConverter.ToString(sha.Hash).Replace("-", "").ToLowerInvariant();
    }
  }

  public static string DiskRangeSha256(int n, long offset, long len) {
    using (var h = OpenDisk(n, false))
    using (var s = new FileStream(h, FileAccess.Read, 4096, false)) {
      return HashRange(s, offset, len);
    }
  }

  static int ReadFull(Stream s, byte[] buf, int want) {
    int got = 0;
    while (got < want) { int k = s.Read(buf, got, want - got); if (k <= 0) break; got += k; }
    return got;
  }

  // ---------------- Windows disk access ----------------

  public static SafeFileHandle LockVolume(string volumeId) {
    string path = volumeId.TrimEnd('\\');
    var h = CreateFile(path, GENERIC_READ | GENERIC_WRITE, SHARE_RW, IntPtr.Zero, OPEN_EXISTING, 0, IntPtr.Zero);
    if (h.IsInvalid) throw new IOException("Cannot open volume " + path + " (error " + Marshal.GetLastWin32Error() + ")");
    int r; bool locked = false;
    for (int i = 0; i < 20 && !locked; i++) {
      locked = DeviceIoControl(h, FSCTL_LOCK_VOLUME, IntPtr.Zero, 0, null, 0, out r, IntPtr.Zero);
      if (!locked) System.Threading.Thread.Sleep(500);
    }
    if (!locked) { h.Dispose(); throw new IOException("Cannot lock volume " + path + " - close any Explorer window or program using the card."); }
    if (!DeviceIoControl(h, FSCTL_DISMOUNT_VOLUME, IntPtr.Zero, 0, null, 0, out r, IntPtr.Zero)) {
      h.Dispose(); throw new IOException("Cannot dismount " + path);
    }
    return h;
  }

  static SafeFileHandle OpenDisk(int n, bool write) {
    uint acc = write ? (GENERIC_READ | GENERIC_WRITE) : GENERIC_READ;
    var h = CreateFile(@"\\.\PhysicalDrive" + n, acc, SHARE_RW, IntPtr.Zero, OPEN_EXISTING, write ? WRITE_THROUGH : 0, IntPtr.Zero);
    if (h.IsInvalid) throw new IOException("Cannot open PhysicalDrive" + n + " (error " + Marshal.GetLastWin32Error() + ")");
    return h;
  }

  public static long DiskLength(int n) {
    using (var h = OpenDisk(n, false)) {
      var buf = new byte[8]; int r;
      if (!DeviceIoControl(h, IOCTL_DISK_GET_LENGTH_INFO, IntPtr.Zero, 0, buf, 8, out r, IntPtr.Zero))
        throw new IOException("Cannot read disk length");
      return BitConverter.ToInt64(buf, 0);
    }
  }

  public static void Write(int n, long expectedSize, string image, Action<long> progress) {
    if (n == 0) throw new IOException("Refusing disk 0");
    if (DiskLength(n) != expectedSize) throw new IOException("Disk length is not " + expectedSize + " - refusing to write");
    using (var src = new FileStream(image, FileMode.Open, FileAccess.Read, FileShare.Read, Chunk))
    using (var h = OpenDisk(n, true))
    using (var dst = new FileStream(h, FileAccess.ReadWrite, 4096, false)) {
      if (src.Length > expectedSize) throw new IOException("Image larger than disk");
      CopyImage(src, dst, progress);
      int r;
      DeviceIoControl(h, IOCTL_DISK_UPDATE_PROPERTIES, IntPtr.Zero, 0, null, 0, out r, IntPtr.Zero);
    }
  }

  public static string ReadBackSha256(int n, long len, Action<long> progress) {
    using (var h = OpenDisk(n, false))
    using (var s = new FileStream(h, FileAccess.Read, 4096, false)) {
      return HashPrefix(s, len, progress);
    }
  }
}
