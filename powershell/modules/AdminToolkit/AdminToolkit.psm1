#Requires -Version 7.2
Set-StrictMode -Version Latest

# Load private helpers first, then public functions (one function per file).
foreach ($folder in 'Private', 'Public') {
    $path = Join-Path -Path $PSScriptRoot -ChildPath $folder
    if (Test-Path -Path $path) {
        Get-ChildItem -Path $path -Filter '*.ps1' -File | ForEach-Object { . $_.FullName }
    }
}

$public = Join-Path -Path $PSScriptRoot -ChildPath 'Public'
if (Test-Path -Path $public) {
    $names = Get-ChildItem -Path $public -Filter '*.ps1' -File | ForEach-Object BaseName
    if ($names) { Export-ModuleMember -Function $names }
}
