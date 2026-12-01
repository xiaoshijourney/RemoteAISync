[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$SourceDirectory,

    [Parameter(Mandatory = $true)]
    [string]$DestinationPath
)

$ErrorActionPreference = 'Stop'
$source = Get-Item -LiteralPath $SourceDirectory
if (-not ($source -is [IO.DirectoryInfo])) {
    throw "ZIP source is not a directory: $SourceDirectory"
}

$destination = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($DestinationPath)
$sourcePrefix = $source.FullName.TrimEnd([char[]]'\/') + [IO.Path]::DirectorySeparatorChar
if ($destination.StartsWith($sourcePrefix, [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Write the ZIP outside its source directory.'
}
if ([IO.Path]::GetExtension($destination) -ne '.zip') {
    throw 'The destination must have a .zip extension.'
}

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$temporary = Join-Path (Split-Path -Parent $destination) ('.ras-' + [guid]::NewGuid().ToString('N') + '.zip')
try {
    $archive = [IO.Compression.ZipFile]::Open($temporary, [IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($item in Get-ChildItem -LiteralPath $source.FullName -Recurse -Force) {
            # Use ZIP path separators even under Windows PowerShell 5.1.
            $name = $item.FullName.Substring($sourcePrefix.Length).Replace('\', '/')
            if ($item.PSIsContainer) {
                $null = $archive.CreateEntry($name + '/')
            } else {
                $null = [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, $item.FullName, $name, [IO.Compression.CompressionLevel]::Optimal)
            }
        }
    } finally {
        $archive.Dispose()
    }
    if ([IO.File]::Exists($destination)) {
        [IO.File]::Replace($temporary, $destination, [NullString]::Value)
    } else {
        [IO.File]::Move($temporary, $destination)
    }
} finally {
    [IO.File]::Delete($temporary)
}
