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

    It 'exports exactly the public functions' {
        Import-Module -Name $script:ManifestPath -Force
        $exported = (Get-Command -Module AdminToolkit).Name | Sort-Object
        $exported | Should -Be @('Connect-AdminToolkit', 'Connect-AdminToolkitExchange', 'Export-ToolkitDashboard', 'Export-ToolkitReport', 'Get-ToolkitConfig', 'Get-ToolkitRandomPassword', 'Get-ToolkitSkuDisplayName', 'Get-ToolkitUserPrincipalName', 'Write-ToolkitLog')
    }

    It 'gives every public function a synopsis and an example' {
        Import-Module -Name $script:ManifestPath -Force
        foreach ($command in Get-Command -Module AdminToolkit) {
            $help = Get-Help -Name $command.Name -Full
            $help.Synopsis | Should -Not -BeNullOrEmpty -Because "$($command.Name) needs a synopsis"
            @($help.Examples.Example).Count | Should -BeGreaterThan 0 -Because "$($command.Name) needs an example"
        }
    }

    AfterAll {
        Remove-Module -Name AdminToolkit -ErrorAction SilentlyContinue
    }
}
