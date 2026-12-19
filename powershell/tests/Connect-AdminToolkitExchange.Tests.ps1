BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'TestHelpers.ps1')
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '../modules/AdminToolkit/AdminToolkit.psd1') -Force

    $script:Config = [pscustomobject]@{
        TenantId              = '11111111-2222-3333-4444-555555555555'
        ClientId              = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'
        CertificateThumbprint = '0123456789ABCDEF0123456789ABCDEF01234567'
        ExchangeOrganization  = 'contoso.onmicrosoft.com'
        LogDirectory          = Join-Path -Path $TestDrive -ChildPath 'logs'
        ReportDirectory       = Join-Path -Path $TestDrive -ChildPath 'reports'
    }
}

AfterAll {
    Remove-Module -Name AdminToolkit -ErrorAction SilentlyContinue
}

Describe 'Connect-AdminToolkitExchange' {
    BeforeEach {
        Mock -ModuleName AdminToolkit -CommandName Connect-ExchangeOnline -MockWith { }
    }

    It 'connects with the app registration and the certificate' {
        Connect-AdminToolkitExchange -Config $script:Config
        Should -Invoke -ModuleName AdminToolkit -CommandName Connect-ExchangeOnline -Times 1 -Exactly -ParameterFilter {
            $AppId -eq 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee' -and
            $CertificateThumbprint -eq '0123456789ABCDEF0123456789ABCDEF01234567' -and
            $Organization -eq 'contoso.onmicrosoft.com'
        }
    }

    It 'explains that ExchangeOrganization is required' {
        $config = $script:Config.PSObject.Copy()
        $config.ExchangeOrganization = $null
        { Connect-AdminToolkitExchange -Config $config } | Should -Throw -ExpectedMessage '*ExchangeOrganization is not set*'
    }

    It 'logs and rethrows a failed connection' {
        Mock -ModuleName AdminToolkit -CommandName Connect-ExchangeOnline -MockWith { throw 'AADSTS700027' }
        { Connect-AdminToolkitExchange -Config $script:Config } | Should -Throw -ExpectedMessage '*AADSTS700027*'
        Get-ChildItem -Path $script:Config.LogDirectory | Get-Content -Raw | Should -Match '\[ERROR\] Exchange Online connection failed'
    }
}
