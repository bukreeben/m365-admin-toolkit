function Get-ToolkitRoot {
    <#
    .SYNOPSIS
        Returns the repository root folder (three levels above the module).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    $root = Join-Path -Path $PSScriptRoot -ChildPath '../../../..'
    return [System.IO.Path]::GetFullPath($root)
}
