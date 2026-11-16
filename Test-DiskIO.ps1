<#
.SYNOPSIS
    Measures sequential read and write speeds (MB/s) bypassing Windows disk cache.
.PARAMETER Path
    The directory where the temporary test file will be created. Defaults to the current directory.
.PARAMETER SizeMB
    The size of the test file in Megabytes. Defaults to 1024 MB (1 GB).
#>
param (
    [string]$Path = ".",
    [int]$SizeMB = 1024
)

# Resolve full path and define temporary test file
$ResolvedPath = (Resolve-Path $Path).Path
$TestFile = Join-Path $ResolvedPath "DiskIO_Benchmark_$([guid]::NewGuid().ToString().Substring(0,8)).tmp"

# 1 MB buffer size (Must be a multiple of the physical disk sector size, typically 4096 bytes, for NoBuffering)
$BufferSize = 1MB 
$Buffer = New-Object byte[] $BufferSize

# Fill buffer with random data to prevent drive-level compression (e.g., on NVMe controllers) from skewing results
(New-Object Random).NextBytes($Buffer)

# FileOptions flags: 0x20000000 = NoBuffering, 0x80000000 = WriteThrough
$FileOptions = [System.IO.FileOptions](0x20000000 -bor 0x80000000)

Write-Host "Starting Disk I/O Benchmark..." -ForegroundColor Cyan
Write-Host "Target Directory : $ResolvedPath"
Write-Host "Test File Size   : $SizeMB MB`n"

try {
    # --- SEQUENTIAL WRITE TEST ---
    Write-Host "Running Sequential Write Test..." -NoNewline
    $WriteStream = New-Object System.IO.FileStream(
        $TestFile, 
        [System.IO.FileMode]::Create, 
        [System.IO.FileAccess]::Write, 
        [System.IO.FileShare]::None, 
        $BufferSize, 
        $FileOptions
    )

    $Stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    for ($i = 0; $i -lt $SizeMB; $i++) {
        $WriteStream.Write($Buffer, 0, $BufferSize)
    }
    $WriteStream.Flush()
    $Stopwatch.Stop()
    $WriteStream.Close()

    $WriteSeconds = $Stopwatch.Elapsed.TotalSeconds
    $WriteSpeedMBs = [math]::Round($SizeMB / $WriteSeconds, 2)
    Write-Host " Done! ($WriteSpeedMBs MB/s)" -ForegroundColor Green

    # Brief pause to let drive controller settle
    Start-Sleep -Seconds 2

    # --- SEQUENTIAL READ TEST ---
    Write-Host "Running Sequential Read Test..." -NoNewline
    $ReadStream = New-Object System.IO.FileStream(
        $TestFile, 
        [System.IO.FileMode]::Open, 
        [System.IO.FileAccess]::Read, 
        [System.IO.FileShare]::None, 
        $BufferSize, 
        $FileOptions
    )

    $Stopwatch.Restart()
    while ($ReadStream.Read($Buffer, 0, $BufferSize) -gt 0) {
        # Reading directly into buffer
    }
    $Stopwatch.Stop()
    $ReadStream.Close()

    $ReadSeconds = $Stopwatch.Elapsed.TotalSeconds
    $ReadSpeedMBs = [math]::Round($SizeMB / $ReadSeconds, 2)
    Write-Host " Done! ($ReadSpeedMBs MB/s)" -ForegroundColor Green

    # --- SUMMARY ---
    [PSCustomObject]@{
        TargetPath   = $ResolvedPath
        TestSize_MB  = $SizeMB
        Write_MBps   = $WriteSpeedMBs
        Read_MBps    = $ReadSpeedMBs
        WriteTime_s  = [math]::Round($WriteSeconds, 2)
        ReadTime_s   = [math]::Round($ReadSeconds, 2)
    } | Format-Table -AutoSize

}
catch {
    Write-Error "An error occurred during the benchmark: $_"
}
finally {
    # Ensure streams are closed and clean up the temporary file
    if ($WriteStream) { $WriteStream.Dispose() }
    if ($ReadStream) { $ReadStream.Dispose() }
    if (Test-Path $TestFile) {
        Remove-Item $TestFile -Force
        Write-Host "Temporary test file cleaned up." -ForegroundColor DarkGray
    }
}