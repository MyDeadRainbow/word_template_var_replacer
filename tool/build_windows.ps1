# Catch misspelled variables and invalid property access instead of building
# with unintended values.
Set-StrictMode -Version Latest
# Make failed PowerShell commands stop the script so a broken build is reported.
$ErrorActionPreference = 'Stop'

# Resolve paths from this script's location so it can be run from any working
# directory.
$projectRoot = Split-Path -Parent $PSScriptRoot
# Require the Dart SDK up front; it is needed to compile, but not to run the EXE.
$dartPath = (Get-Command dart -ErrorAction Stop).Source
$outputDirectory = Join-Path $projectRoot 'build'
$outputPath = Join-Path $outputDirectory 'word_template_var_replacer.exe'

# Run package commands from the project root so pub uses this project's
# pubspec.yaml and lockfile. Always restore the caller's working directory.
Push-Location $projectRoot
try {
    # Fetch the declared dependencies before compiling, and stop if resolution
    # fails rather than producing a misleading build result.
    & $dartPath pub get
    if ($LASTEXITCODE -ne 0) {
        throw 'Dart dependency resolution failed.'
    }

    # Create the output folder when needed; -Force makes repeat builds safe.
    New-Item -ItemType Directory -Path $outputDirectory -Force | Out-Null
    # Compile an executable that includes the Dart runtime, so end users do not
    # need to install Dart just to run the command-line tool.
    & $dartPath compile exe `
        (Join-Path $projectRoot 'bin\word_template_var_replacer.dart') `
        -o $outputPath
    if ($LASTEXITCODE -ne 0) {
        throw 'Dart compilation failed.'
    }

    # Print the absolute path so the caller can locate or add the binary to PATH.
    Write-Output "Built $outputPath"
}
finally {
    Pop-Location
}
