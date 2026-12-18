#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeAll {
    $script:ManifestPath = Join-Path -Path $PSScriptRoot -ChildPath '../modules/AdminToolkit/AdminToolkit.psd1'
}

Describe 'AdminToolkit module' {
    It 'has a valid manifest' {
        { Test-ModuleManifest -Path $script:ManifestPath -ErrorAction Stop } | Should -Not -Throw
    }

    It 'imports without error' {
        { Import-Module -Name $script:ManifestPath -Force -ErrorAction Stop } | Should -Not -Throw
    }

    AfterAll {
        Remove-Module -Name AdminToolkit -ErrorAction SilentlyContinue
    }
}
