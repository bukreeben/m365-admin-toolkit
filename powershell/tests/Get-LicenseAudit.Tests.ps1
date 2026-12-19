BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'TestHelpers.ps1')
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '../modules/AdminToolkit/AdminToolkit.psd1') -Force
    $script:Script = Join-Path -Path $PSScriptRoot -ChildPath '../scripts/Get-LicenseAudit.ps1'

    function Get-FakeSku {
        param([string] $Id, [string] $Part, [int] $Enabled, [int] $Consumed)
        [pscustomobject]@{ SkuId = $Id; SkuPartNumber = $Part; ConsumedUnits = $Consumed; PrepaidUnits = [pscustomobject]@{ Enabled = $Enabled } }
    }
}

Describe 'Get-LicenseAudit.ps1' {
    BeforeEach {
        $script:Root = (New-Item -Path (Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid())) -ItemType Directory).FullName
        $script:Config = Write-TestToolkitConfig -Root $script:Root

        Mock Connect-AdminToolkit { [pscustomobject]@{ TenantId = '11111111-2222-3333-4444-555555555555' } }
        Mock Get-MgSubscribedSku {
            Get-FakeSku -Id 'sku-std' -Part 'O365_BUSINESS_PREMIUM' -Enabled 10 -Consumed 7
            Get-FakeSku -Id 'sku-spb' -Part 'SPB' -Enabled 2 -Consumed 2
            Get-FakeSku -Id 'sku-flow' -Part 'FLOW_FREE' -Enabled 10000 -Consumed 4
        }
        Mock Get-MgUser {
            [pscustomobject]@{ Id = 'u1'; DisplayName = 'Awa Former'; UserPrincipalName = 'awa.former@contoso.example'; AccountEnabled = $false; AssignedLicenses = @([pscustomobject]@{ SkuId = 'sku-spb' }) }
            [pscustomobject]@{ Id = 'u2'; DisplayName = 'Blaise Unlicensed'; UserPrincipalName = 'blaise@contoso.example'; AccountEnabled = $false; AssignedLicenses = @() }
        }
        foreach ($write in 'New-MgUser', 'Update-MgUser', 'Set-MgUserLicense', 'Revoke-MgUserSignInSession', 'New-MgGroupMember', 'Set-Mailbox') {
            Mock $write { throw 'A read-only report must not change the tenant' }
        }
    }

    Context 'without prices' {
        It 'counts purchased, assigned and unassigned licences, leaving free products out' {
            $result = & $script:Script -ConfigPath $script:Config

            $result.PaidLicences | Should -Be 12
            $result.AssignedLicences | Should -Be 9
            $result.UnassignedLicences | Should -Be 3
            $result.EstimatedMonthlyWaste | Should -BeNullOrEmpty
        }

        It 'lists only the disabled accounts that still hold a licence' {
            $result = & $script:Script -ConfigPath $script:Config

            $result.DisabledAccountsLicensed | Should -Be 1
            Should -Invoke Get-MgUser -Times 1 -Exactly -ParameterFilter { $Filter -eq 'accountEnabled eq false' -and $Property -match 'AssignedLicenses' }
            $csv = Get-ChildItem -Path (Join-Path $script:Root 'reports') -Filter '*disabled*.csv'
            $rows = @(Import-Csv -Path $csv.FullName)
            $rows | Should -HaveCount 1
            $rows[0].Account | Should -Be 'awa.former@contoso.example'
            $rows[0].Licences | Should -Be 'Microsoft 365 Business Premium'
        }

        It 'shows the waste as N/A and explains how to get it' {
            $result = & $script:Script -ConfigPath $script:Config
            $html = Get-Content -Path $result.Report -Raw

            $html | Should -Match 'Estimated waste per month'
            $html | Should -Match 'N/A'
            $html | Should -Match 'Set LicensePrices and Currency'
            $html | Should -Match 'Power Automate \(free\)'
        }

        It 'never calls a cmdlet that changes the tenant' {
            $null = & $script:Script -ConfigPath $script:Config
            foreach ($write in 'New-MgUser', 'Update-MgUser', 'Set-MgUserLicense', 'Revoke-MgUserSignInSession', 'New-MgGroupMember', 'Set-Mailbox') {
                Should -Invoke $write -Times 0 -Exactly
            }
        }
    }

    Context 'with prices' {
        It 'adds unassigned licences and licences of disabled accounts' {
            $config = Write-TestToolkitConfig -Root $script:Root -Extra "LicensePrices = @{ 'O365_BUSINESS_PREMIUM' = 8200; 'SPB' = 14400 }`n    Currency = 'XOF'"
            $result = & $script:Script -ConfigPath $config

            # 3 unassigned Standard x 8200 + 1 Business Premium held by a disabled account.
            $result.EstimatedMonthlyWaste | Should -Be (3 * 8200 + 14400)
            $result.Currency | Should -Be 'XOF'
            Get-Content -Path $result.Report -Raw | Should -Match '39,000 XOF'
        }

        It 'reports products without a price instead of guessing' {
            $config = Write-TestToolkitConfig -Root $script:Root -Extra "LicensePrices = @{ 'SPB' = 14400 }`n    Currency = 'EUR'"
            $result = & $script:Script -ConfigPath $config

            $result.EstimatedMonthlyWaste | Should -Be 14400
            Get-Content -Path $result.Report -Raw | Should -Match 'No price set for O365_BUSINESS_PREMIUM'
        }
    }

    Context 'over-assigned product' {
        It 'flags a product with more units consumed than purchased as critical' {
            Mock Get-MgSubscribedSku { Get-FakeSku -Id 'sku-spb' -Part 'SPB' -Enabled 2 -Consumed 3 }
            $result = & $script:Script -ConfigPath $script:Config

            $result.UnassignedLicences | Should -Be 0
            $csv = Get-ChildItem -Path (Join-Path $script:Root 'reports') -Filter '*product*.csv'
            (Import-Csv -Path $csv.FullName)[0].Status | Should -Be 'Critical'
        }
    }

    Context 'demo mode' {
        It 'runs on the fictitious tenant without calling Graph' {
            $result = & $script:Script -Demo -ConfigPath $script:Config

            Should -Invoke Connect-AdminToolkit -Times 0 -Exactly
            Should -Invoke Get-MgSubscribedSku -Times 0 -Exactly
            $result.PaidLicences | Should -Be 24
            $result.UnassignedLicences | Should -Be 8
            $result.DisabledAccountsLicensed | Should -Be 2
            $result.EstimatedMonthlyWaste | Should -Be 65200
            Test-Path -Path $result.Report | Should -BeTrue
        }
    }

    Context 'help' {
        It 'has a synopsis, a description and examples' {
            $help = Get-Help -Name $script:Script -Full
            $help.Synopsis | Should -Match 'Audits Microsoft 365 licences'
            ($help.description | Out-String) | Should -Match 'READ-ONLY'
            @($help.examples.example).Count | Should -BeGreaterOrEqual 2
        }
    }
}
