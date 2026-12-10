# Run by the Windows updater. All inputs are passed as data in the environment.
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
Add-Type -AssemblyName System.IO.Compression

function Assert-RegularPath([string]$path) {
    if ([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint) {
        throw ('Cannot update through a filesystem link: ' + $path)
    }
}

$root = [IO.Path]::GetDirectoryName($env:KAZUMI_UPDATE_EXE)
$work = [IO.Path]::Combine($root, '.kazumi-update-' + [guid]::NewGuid().ToString('N'))
$staged = [IO.Path]::Combine($work, 'new')
$backup = [IO.Path]::Combine($work, 'old')
$files = New-Object 'System.Collections.Generic.List[string]'
$saved = New-Object 'System.Collections.Generic.List[string]'
$installed = New-Object 'System.Collections.Generic.List[string]'
$createdDirs = New-Object 'System.Collections.Generic.Stack[string]'
$ready = $false
$keepBackup = $false
$applied = $false
try {
    if ($env:KAZUMI_UPDATE_PID) {
        $parent = [Diagnostics.Process]::GetProcessById([int]$env:KAZUMI_UPDATE_PID)
        [void]$parent.Handle
    }
    Assert-RegularPath $root
    Assert-RegularPath $env:KAZUMI_UPDATE_EXE
    $exeName = [IO.Path]::GetFileName($env:KAZUMI_UPDATE_EXE)
    if ($exeName -ine 'kazumi.exe') { throw 'Unexpected application executable' }
    # CreateNew + DeleteOnClose also releases the lock if this process is killed.
    $lock = [IO.FileStream]::new([IO.Path]::Combine($root, '.kazumi-update.lock'),
        [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None,
        4096, [IO.FileOptions]::DeleteOnClose)
    [void][IO.Directory]::CreateDirectory($staged)
    [void][IO.Directory]::CreateDirectory($backup)
    $stream = [IO.File]::OpenRead($env:KAZUMI_UPDATE_ZIP)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $digest = [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '') }
    finally { $sha.Dispose() }
    if ($digest -ine $env:KAZUMI_UPDATE_SHA256) { throw 'ZIP checksum mismatch' }
    $stream.Position = 0
    $zip = [IO.Compression.ZipArchive]::new($stream, [IO.Compression.ZipArchiveMode]::Read, $true)
    try {
        foreach ($entry in $zip.Entries) {
            $name = $entry.FullName.Replace('/', '\')
            if (!$entry.Name) { continue }
            $parts = $name.Split('\')
            if ($parts[0] -like '.kazumi-update*') { throw 'Reserved update path' }
            $target = $root
            foreach ($part in $parts) {
                if (!$part -or $part.EndsWith('.') -or $part.EndsWith(' ') -or
                    $part.IndexOfAny([IO.Path]::GetInvalidFileNameChars()) -ge 0 -or
                    $part -match '^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\.|$)') {
                    throw ('Invalid ZIP entry: ' + $name)
                }
                $target = [IO.Path]::Combine($target, $part)
                if (Test-Path -LiteralPath $target) { Assert-RegularPath $target }
            }
            $path = [IO.Path]::Combine($staged, $name)
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
            $out = [IO.File]::Open($path, [IO.FileMode]::CreateNew)
            try {
                $inputStream = $entry.Open()
                try { $inputStream.CopyTo($out) } finally { $inputStream.Dispose() }
            } finally { $out.Dispose() }
            $files.Add($name)
        }
    } finally { $zip.Dispose() }
    foreach ($required in @($exeName, 'data\app.so', 'flutter_windows.dll')) {
        if ($files -notcontains $required) { throw ('Incomplete Kazumi ZIP: ' + $required) }
    }

    [Console]::WriteLine('READY')
    if ([Console]::ReadLine() -cne 'APPLY') { throw 'Update cancelled' }
    $ready = $true
    if ($parent -and !$parent.WaitForExit(60000)) { throw 'Kazumi did not exit in time' }

    # Withdraw the entry point first and publish it last. Unrelated files are untouched.
    [IO.File]::Move($env:KAZUMI_UPDATE_EXE, [IO.Path]::Combine($backup, $exeName))
    $saved.Add($exeName)
    foreach ($name in $files) {
        if ($name -ieq $exeName) { continue }
        $target = [IO.Path]::Combine($root, $name)
        if ([IO.File]::Exists($target)) {
            $old = [IO.Path]::Combine($backup, $name)
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($old))
            [IO.File]::Move($target, $old)
            $saved.Add($name)
        }
        $missing = New-Object 'System.Collections.Generic.Stack[string]'
        $dir = [IO.Path]::GetDirectoryName($target)
        while (![IO.Directory]::Exists($dir)) {
            $missing.Push($dir)
            $dir = [IO.Path]::GetDirectoryName($dir)
        }
        while ($missing.Count) {
            $dir = $missing.Pop()
            [void][IO.Directory]::CreateDirectory($dir)
            $createdDirs.Push($dir)
        }
        [IO.File]::Move([IO.Path]::Combine($staged, $name), $target)
        $installed.Add($name)
    }
    [IO.File]::Move([IO.Path]::Combine($staged, $exeName), $env:KAZUMI_UPDATE_EXE)
    $applied = $true
} catch {
    $message = $_.Exception.Message
    try {
        $installed.Reverse()
        foreach ($name in $installed) { [IO.File]::Delete([IO.Path]::Combine($root, $name)) }
        $saved.Reverse()
        foreach ($name in $saved) {
            [IO.File]::Move([IO.Path]::Combine($backup, $name), [IO.Path]::Combine($root, $name))
        }
        foreach ($dir in $createdDirs) {
            if ([IO.Directory]::GetFileSystemEntries($dir).Length -eq 0) {
                [IO.Directory]::Delete($dir)
            }
        }
    } catch {
        $keepBackup = $true
        $message += [Environment]::NewLine + 'Backup: ' + $backup
    }
    if ($ready -and $env:KAZUMI_UPDATE_NOTIFY -eq '1') {
        Add-Type -AssemblyName System.Windows.Forms
        [void][Windows.Forms.MessageBox]::Show($message, 'Kazumi - Update failed')
    } else {
        [Console]::WriteLine(('ERROR ' + $message.Replace([Environment]::NewLine, ' ')))
    }
    exit 1
} finally {
    # Keep the verified archive locked until installation or rollback is complete.
    if ($stream) { $stream.Dispose() }
    if ($applied) {
        # A reader or antivirus can still hold the ZIP. Cleanup is best effort.
        try { [IO.File]::Delete($env:KAZUMI_UPDATE_ZIP) } catch [IO.IOException] { } catch [UnauthorizedAccessException] { }
    }
    if (!$keepBackup -and [IO.Directory]::Exists($work)) {
        try { [IO.Directory]::Delete($work, $true) } catch { }
    }
    if ($lock) { $lock.Dispose() }
}
