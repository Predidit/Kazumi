# Windows PowerShell 5.1 may run without a console. Use the redirected pipe directly.
$ErrorActionPreference = 'Stop'
$reply = [IO.StreamWriter]::new([Console]::OpenStandardOutput(), [Text.UTF8Encoding]::new($false))
$reply.AutoFlush = $true

function Assert-RegularPath([string]$path) {
    if ([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint) {
        throw ('更新路径包含文件系统链接：' + $path)
    }
}

$root = [IO.Path]::GetDirectoryName($env:KAZUMI_UPDATE_EXE)
$files = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::OrdinalIgnoreCase)
$confirmed = $false
$applied = $false
$message = $null
try {
    Add-Type -AssemblyName System.IO.Compression
    # Keep every staged file, directory and replacement in the same transaction.
    # Closing its last handle without committing (including process death) aborts it.
    Add-Type -TypeDefinition @"
using System;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

public static class KazumiUpdateFiles {
    [DllImport("KtmW32", SetLastError=true)]
    private static extern SafeFileHandle CreateTransaction(IntPtr security, IntPtr id,
        int options, int isolation, int flags, int timeout, IntPtr description);
    [DllImport("KtmW32", SetLastError=true)]
    private static extern bool CommitTransaction(SafeFileHandle transaction);
    [DllImport("kernel32", CharSet=CharSet.Unicode, SetLastError=true)]
    private static extern SafeFileHandle CreateFileTransactedW(string path, uint access,
        int share, IntPtr security, int disposition, int flags, IntPtr template,
        SafeFileHandle transaction, IntPtr miniVersion, IntPtr reserved);
    [DllImport("kernel32", CharSet=CharSet.Unicode, SetLastError=true)]
    private static extern bool CreateDirectoryTransactedW(IntPtr template, string path,
        IntPtr security, SafeFileHandle transaction);
    [DllImport("kernel32", CharSet=CharSet.Unicode, SetLastError=true)]
    private static extern bool MoveFileTransactedW(string from, string to, IntPtr progress,
        IntPtr data, int flags, SafeFileHandle transaction);

    public static SafeFileHandle Begin() {
        var tx = CreateTransaction(IntPtr.Zero, IntPtr.Zero, 0, 0, 0, 0, IntPtr.Zero);
        if (tx.IsInvalid) throw new Win32Exception(Marshal.GetLastWin32Error());
        return tx;
    }

    public static FileStream CreateFile(string path, SafeFileHandle tx) {
        // GENERIC_WRITE, CREATE_NEW, FILE_ATTRIBUTE_NORMAL.
        var file = CreateFileTransactedW(path, 0x40000000, 0, IntPtr.Zero, 1, 0x80,
            IntPtr.Zero, tx, IntPtr.Zero, IntPtr.Zero);
        if (file.IsInvalid) throw new Win32Exception(Marshal.GetLastWin32Error());
        return new FileStream(file, FileAccess.Write);
    }

    public static void CreateDirectory(string path, SafeFileHandle tx) {
        if (!CreateDirectoryTransactedW(IntPtr.Zero, path, IntPtr.Zero, tx)) {
            throw new Win32Exception(Marshal.GetLastWin32Error());
        }
    }

    public static void Replace(string source, string target, SafeFileHandle tx) {
        if (!MoveFileTransactedW(source, target, IntPtr.Zero, IntPtr.Zero, 1, tx)) {
            throw new Win32Exception(Marshal.GetLastWin32Error());
        }
    }

    public static void Commit(SafeFileHandle tx) {
        if (!CommitTransaction(tx)) throw new Win32Exception(Marshal.GetLastWin32Error());
    }
}
"@
    $parent = [Diagnostics.Process]::GetProcessById([int]$env:KAZUMI_UPDATE_PID)
    [void]$parent.Handle
    $session = $env:KAZUMI_UPDATE_SESSION
    Assert-RegularPath $session
    if ([IO.Directory]::GetFileSystemEntries($session).Length -ne 0) { throw '更新会话无效。' }
    $marker = [IO.Path]::Combine($session, 'apply')
    Assert-RegularPath $root
    Assert-RegularPath $env:KAZUMI_UPDATE_EXE
    if ([IO.Path]::GetFileName($env:KAZUMI_UPDATE_EXE) -ine 'kazumi.exe') {
        throw '当前程序的文件名不是 kazumi.exe。'
    }
    $lock = [IO.FileStream]::new([IO.Path]::Combine($root, '.kazumi-update.lock'),
        [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None,
        4096, [IO.FileOptions]::DeleteOnClose)
    $stream = [IO.File]::OpenRead($env:KAZUMI_UPDATE_ZIP)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $digest = [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '') }
    finally { $sha.Dispose() }
    if ($digest -ine $env:KAZUMI_UPDATE_SHA256) { throw 'ZIP 校验失败。' }
    $stream.Position = 0
    $tx = [KazumiUpdateFiles]::Begin()
    $dirs = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $zip = [IO.Compression.ZipArchive]::new($stream, [IO.Compression.ZipArchiveMode]::Read, $true)
    try {
        foreach ($entry in $zip.Entries) {
            if (!$entry.Name) { continue }
            $name = $entry.FullName.Replace('/', '\')
            $parts = $name.Split('\')
            if ($parts[0] -like '.kazumi-update*') { throw 'ZIP 使用了保留路径。' }
            $target = $root
            for ($i = 0; $i -lt $parts.Count; $i++) {
                $part = $parts[$i]
                if (!$part -or $part.EndsWith('.') -or $part.EndsWith(' ') -or
                    $part.IndexOfAny([IO.Path]::GetInvalidFileNameChars()) -ge 0 -or
                    $part -match '^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\.|$)') {
                    throw ('ZIP 文件路径无效：' + $name)
                }
                $target = [IO.Path]::Combine($target, $part)
                if (Test-Path -LiteralPath $target) { Assert-RegularPath $target }
                if ($i -lt $parts.Count - 1 -and $dirs.Add($target) -and ![IO.Directory]::Exists($target)) {
                    [KazumiUpdateFiles]::CreateDirectory($target, $tx)
                }
            }
            $temp = [IO.Path]::Combine($root, '.kazumi-update-' + [guid]::NewGuid().ToString('N'))
            $out = [KazumiUpdateFiles]::CreateFile($temp, $tx)
            try {
                $source = $entry.Open()
                try { $source.CopyTo($out) } finally { $source.Dispose() }
            } finally { $out.Dispose() }
            $files.Add($name, $temp)
        }
    } finally { $zip.Dispose() }
    foreach ($required in @('kazumi.exe', 'data\app.so', 'flutter_windows.dll')) {
        if (!$files.ContainsKey($required)) { throw ('ZIP 缺少必需文件：' + $required) }
    }

    if ($parent.HasExited) { throw 'Kazumi 已退出，更新取消。' }
    $reply.WriteLine('READY')
    $exited = $parent.WaitForExit(60000)
    $confirmed = [IO.File]::Exists($marker)
    if (!$confirmed) { throw '已取消更新。' }
    if (!$exited) { throw '等待 Kazumi 退出超时。' }
    foreach ($name in $files.Keys) {
        [KazumiUpdateFiles]::Replace($files[$name], [IO.Path]::Combine($root, $name), $tx)
    }
    [KazumiUpdateFiles]::Commit($tx)
    $applied = $true
} catch {
    $message = $_.Exception.GetBaseException().Message
} finally {
    if ($tx) { $tx.Dispose() }
    if ($stream) { $stream.Dispose() }
    if ($applied) {
        # A reader can still hold the ZIP. Cleanup must not undo a completed update.
        try { [IO.File]::Delete($env:KAZUMI_UPDATE_ZIP) } catch [IO.IOException] { } catch [UnauthorizedAccessException] { }
    }
    if ($lock) { $lock.Dispose() }
    if ($marker) {
        try { [IO.File]::Delete($marker); [IO.Directory]::Delete($session) } catch [IO.IOException] { } catch [UnauthorizedAccessException] { }
    }
}

if ($confirmed -and $env:KAZUMI_UPDATE_NOTIFY -eq '1') {
    Add-Type -AssemblyName System.Windows.Forms
    if ($applied) {
        [void][Windows.Forms.MessageBox]::Show('更新完成，可以用原快捷方式启动新版。', 'Kazumi 更新')
    } else {
        [void][Windows.Forms.MessageBox]::Show(('原版本已保留。' + [Environment]::NewLine + $message), 'Kazumi 更新失败')
    }
} elseif ($message) {
    $reply.WriteLine(('ERROR ' + $message.Replace([Environment]::NewLine, ' ')))
}
if (!$applied) { exit 1 }
