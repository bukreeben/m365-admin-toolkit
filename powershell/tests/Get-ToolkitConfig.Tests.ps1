BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '../modules/AdminToolkit/AdminToolkit.psd1') -Force

    function Write-TestConfig {
        param([string] $Content)
        $path = Join-Path -Path $TestDrive -ChildPath ('config-{0}.psd1' -f [guid]::NewGuid())
        Set-Content -Path $path -Value $Content -Encoding utf8
        return $path
    }

    $script:ValidContent = @'
@{
    TenantId              = '11111111-2222-3333-4444-555555555555'
    ClientId              = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'
    CertificateThumbprint = '0123456789abcdef0123456789abcdef01234567'
}
'@
}

AfterAll {
    Remove-Module -Name AdminToolkit -ErrorAction SilentlyContinue
}

Describe 'Get-ToolkitConfig' {
    It 'loads a valid file and normalises the thumbprint' {
        $config = Get-ToolkitConfig -Path (Write-TestConfig $script:ValidContent)
        $config.TenantId | Should -Be '11111111-2222-3333-4444-555555555555'
        $config.CertificateThumbprint | Should -Be '0123456789ABCDEF0123456789ABCDEF01234567'
    }

    It 'defaults the log and report folders to the repository' {
        $config = Get-ToolkitConfig -Path (Write-TestConfig $script:ValidContent)
        $config.LogDirectory | Should -BeLike '*logs'
        $config.ReportDirectory | Should -BeLike '*reports'
    }

    It 'keeps custom log and report folders' {
        $content = $script:ValidContent -replace '}\s*$', "    LogDirectory = '/var/log/toolkit'`n    ReportDirectory = '/srv/reports'`n}"
        $config = Get-ToolkitConfig -Path (Write-TestConfig $content)
        $config.LogDirectory | Should -Be '/var/log/toolkit'
        $config.ReportDirectory | Should -Be '/srv/reports'
    }

    It 'explains how to create a missing file' {
        { Get-ToolkitConfig -Path (Join-Path -Path $TestDrive -ChildPath 'absent.psd1') } |
            Should -Throw -ExpectedMessage '*config.example.psd1*'
    }

    It 'rejects a file that is not a data file' {
        { Get-ToolkitConfig -Path (Write-TestConfig 'this is not a hashtable') } |
            Should -Throw -ExpectedMessage '*not a valid PowerShell data file*'
    }

    It 'lists every problem in a single error' {
        $content = "@{ TenantId = 'not-a-guid'; CertificateThumbprint = 'XYZ' }"
        $err = { Get-ToolkitConfig -Path (Write-TestConfig $content) } | Should -Throw -PassThru
        $err.Exception.Message | Should -BeLike '*TenantId must be a GUID*'
        $err.Exception.Message | Should -BeLike '*ClientId is missing*'
        $err.Exception.Message | Should -BeLike '*CertificateThumbprint must be 40 hexadecimal characters*'
    }

    It 'reads the optional Exchange organisation' {
        $content = $script:ValidContent -replace '}\s*$', "    ExchangeOrganization = 'contoso.onmicrosoft.com'`n}"
        (Get-ToolkitConfig -Path (Write-TestConfig $content)).ExchangeOrganization | Should -Be 'contoso.onmicrosoft.com'
    }

    It 'leaves the Exchange organisation empty when it is not set' {
        (Get-ToolkitConfig -Path (Write-TestConfig $script:ValidContent)).ExchangeOrganization | Should -BeNullOrEmpty
    }

    It 'rejects an Exchange organisation that is not a domain' {
        $content = $script:ValidContent -replace '}\s*$', "    ExchangeOrganization = 'contoso'`n}"
        { Get-ToolkitConfig -Path (Write-TestConfig $content) } | Should -Throw -ExpectedMessage '*ExchangeOrganization must be a domain*'
    }

    It 'accepts the shipped example file' {
        $example = Join-Path -Path $PSScriptRoot -ChildPath '../config/config.example.psd1'
        { Get-ToolkitConfig -Path $example } | Should -Not -Throw
    }
}
