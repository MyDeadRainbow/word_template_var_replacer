Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$projectRoot = Split-Path -Parent $PSScriptRoot
$dartPath = (Get-Command dart -ErrorAction Stop).Source
$outputDirectory = Join-Path $projectRoot 'build'
$outputPath = Join-Path $outputDirectory 'word_template_var_replacer.exe'

Push-Location $projectRoot
try {
    & $dartPath pub get
    if ($LASTEXITCODE -ne 0) {
        throw 'Dart dependency resolution failed.'
    }

    New-Item -ItemType Directory -Path $outputDirectory -Force | Out-Null
    & $dartPath compile exe `
        (Join-Path $projectRoot 'bin\word_template_var_replacer.dart') `
        -o $outputPath
    if ($LASTEXITCODE -ne 0) {
        throw 'Dart compilation failed.'
    }

    Write-Output "Built $outputPath"
}
finally {
    Pop-Location
}
