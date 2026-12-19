BeforeAll {
    # Microsoft.Graph is not installed in CI: stub the two cmdlets so Pester can mock them.
    if (-not (Get-Command -Name 'Connect-MgGraph' -ErrorAction SilentlyContinue)) {
        function global:Connect-MgGraph {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Stub for Pester mocks')]
            param($TenantId, $ClientId, $CertificateThumbprint, [switch] $NoWelcome)
        }
        function global:Get-MgContext { }
        $script:CreatedStubs = $true
    }

    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '../modules/AdminToolkit/AdminToolkit.psd1') -Force

    $script:Config = [pscustomobject]@{
        TenantId              = '11111111-2222-3333-4444-555555555555'
        ClientId              = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'
        CertificateThumbprint = '0123456789ABCDEF0123456789ABCDEF01234567'
        LogDirectory          = Join-Path -Path $TestDrive -ChildPath 'logs'
        ReportDirectory       = Join-Path -Path $TestDrive -ChildPath 'reports'
    }
}

AfterAll {
    Remove-Module -Name AdminToolkit -ErrorAction SilentlyContinue
    if ($script:CreatedStubs) {
        Remove-Item -Path 'Function:\global:Connect-MgGraph', 'Function:\global:Get-MgContext' -ErrorAction SilentlyContinue
    }
}

Describe 'Connect-AdminToolkit' {
    BeforeEach {
        Mock -ModuleName AdminToolkit -CommandName Connect-MgGraph -MockWith { }
        Mock -ModuleName AdminToolkit -CommandName Get-MgContext -MockWith {
            [pscustomobject]@{
                TenantId = '11111111-2222-3333-4444-555555555555'
                ClientId = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'
                AppName  = 'AdminToolkit (test)'
                AuthType = 'AppOnly'
            }
        }
    }

    It 'connects with the certificate from the configuration, never a secret' {
        $script:Config | Connect-AdminToolkit | Out-Null
        Should -Invoke -ModuleName AdminToolkit -CommandName Connect-MgGraph -Times 1 -Exactly -ParameterFilter {
            $TenantId -eq '11111111-2222-3333-4444-555555555555' -and
            $ClientId -eq 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee' -and
            $CertificateThumbprint -eq '0123456789ABCDEF0123456789ABCDEF01234567' -and
            $NoWelcome
        }
    }

    It 'returns the session details and logs the connection' {
        $session = Connect-AdminToolkit -Config $script:Config
        $session.AuthType | Should -Be 'AppOnly'
        $session.AppName | Should -Be 'AdminToolkit (test)'
        Get-ChildItem -Path $script:Config.LogDirectory | Get-Content -Raw | Should -Match 'Connected to Microsoft Graph'
    }

    It 'refuses a delegated (user) session' {
        Mock -ModuleName AdminToolkit -CommandName Get-MgContext -MockWith {
            [pscustomobject]@{ TenantId = '11111111-2222-3333-4444-555555555555'; AuthType = 'Delegated' }
        }
        { Connect-AdminToolkit -Config $script:Config } | Should -Throw -ExpectedMessage '*app-only*'
    }

    It 'refuses a session on another tenant' {
        Mock -ModuleName AdminToolkit -CommandName Get-MgContext -MockWith {
            [pscustomobject]@{ TenantId = '99999999-9999-9999-9999-999999999999'; AuthType = 'AppOnly' }
        }
        { Connect-AdminToolkit -Config $script:Config } | Should -Throw -ExpectedMessage '*instead of the configured tenant*'
    }

    It 'logs and rethrows a failed connection' {
        Mock -ModuleName AdminToolkit -CommandName Connect-MgGraph -MockWith { throw 'Certificate not found' }
        { Connect-AdminToolkit -Config $script:Config } | Should -Throw -ExpectedMessage '*Certificate not found*'
        Get-ChildItem -Path $script:Config.LogDirectory | Get-Content -Raw | Should -Match '\[ERROR\] Graph connection failed'
    }
}
