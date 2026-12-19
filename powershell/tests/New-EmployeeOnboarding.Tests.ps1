BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'TestHelpers.ps1')
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '../modules/AdminToolkit/AdminToolkit.psd1') -Force
    $script:Script = Join-Path -Path $PSScriptRoot -ChildPath '../scripts/New-EmployeeOnboarding.ps1'
    $script:SampleCsv = Join-Path -Path $PSScriptRoot -ChildPath '../../samples/users.example.csv'

    function Write-TestCsv {
        param([string[]] $Lines)
        $path = Join-Path -Path $TestDrive -ChildPath ('people-{0}.csv' -f [guid]::NewGuid())
        Set-Content -Path $path -Value (@('FirstName,LastName,Department,JobTitle,UsageLocation,License,Groups') + $Lines) -Encoding utf8
        return $path
    }
}

Describe 'New-EmployeeOnboarding.ps1' {
    BeforeEach {
        $script:Root = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid())
        $script:Config = Write-TestToolkitConfig -Root (New-Item -Path $script:Root -ItemType Directory).FullName

        Mock Connect-AdminToolkit { }
        Mock Get-ToolkitRandomPassword { 'Tmp#Pass-4242xyz' }
        Mock Get-MgSubscribedSku {
            [pscustomobject]@{ SkuPartNumber = 'O365_BUSINESS_PREMIUM'; SkuId = 'sku-standard'; ConsumedUnits = 8; PrepaidUnits = [pscustomobject]@{ Enabled = 10 } }
            [pscustomobject]@{ SkuPartNumber = 'SPB'; SkuId = 'sku-premium'; ConsumedUnits = 5; PrepaidUnits = [pscustomobject]@{ Enabled = 5 } }
        }
        Mock Get-MgUser { }
        Mock New-MgUser { [pscustomobject]@{ Id = "id-$UserPrincipalName"; UserPrincipalName = $UserPrincipalName } }
        Mock Set-MgUserLicense { }
        Mock Get-MgGroup { [pscustomobject]@{ Id = 'group-1'; DisplayName = 'Finance' } }
        Mock New-MgGroupMember { }
    }

    Context 'simulation (default)' {
        It 'reads the tenant but changes nothing' {
            $results = & $script:Script -CsvPath $script:SampleCsv -Domain 'contoso.example' -ConfigPath $script:Config 6>$null

            Should -Invoke Get-MgUser -Times 10 -Exactly
            Should -Invoke New-MgUser -Times 0 -Exactly
            Should -Invoke Set-MgUserLicense -Times 0 -Exactly
            Should -Invoke New-MgGroupMember -Times 0 -Exactly
            $results | Should -HaveCount 10
            $results[0].Status | Should -Be 'Simulated'
        }

        It 'tags the log lines [SIMULATION] and writes a report' {
            & $script:Script -CsvPath $script:SampleCsv -Domain 'contoso.example' -ConfigPath $script:Config 6>$null | Out-Null

            Get-ChildItem -Path "$script:Root/logs" | Get-Content -Raw | Should -Match '\[SIMULATION\] aicha\.zoungrana@contoso\.example : user created'
            Get-ChildItem -Path "$script:Root/reports" -Filter 'onboarding-*.html' | Get-Content -Raw | Should -Match 'Employee onboarding \(simulation\)'
        }

        It 'builds addresses without accents' {
            $results = & $script:Script -CsvPath $script:SampleCsv -Domain 'contoso.example' -ConfigPath $script:Config 6>$null
            $results.UserPrincipalName | Should -Contain 'grace.nikiema-sorgho@contoso.example'
            $results.UserPrincipalName | Should -Contain 'jean-marie.some@contoso.example'
        }
    }

    Context 'with -Apply' {
        It 'creates the user with a temporary password to change at first sign-in' {
            $csv = Write-TestCsv 'Aïcha,Zoungrana,Finance,Comptable,bf,O365_BUSINESS_PREMIUM,Finance'
            & $script:Script -CsvPath $csv -Domain 'contoso.example' -ConfigPath $script:Config -Apply -Confirm:$false 6>$null | Out-Null

            Should -Invoke New-MgUser -Times 1 -Exactly -ParameterFilter {
                $UserPrincipalName -eq 'aicha.zoungrana@contoso.example' -and
                $DisplayName -eq 'Aïcha Zoungrana' -and
                $UsageLocation -eq 'BF' -and
                $PasswordProfile.Password -eq 'Tmp#Pass-4242xyz' -and
                $PasswordProfile.ForceChangePasswordNextSignIn
            }
        }

        It 'assigns the licence and the groups' {
            $csv = Write-TestCsv 'Aïcha,Zoungrana,Finance,Comptable,BF,O365_BUSINESS_PREMIUM,Finance'
            $results = & $script:Script -CsvPath $csv -Domain 'contoso.example' -ConfigPath $script:Config -Apply -Confirm:$false 6>$null

            Should -Invoke Set-MgUserLicense -Times 1 -Exactly -ParameterFilter {
                $UserId -eq 'id-aicha.zoungrana@contoso.example' -and $AddLicenses[0].SkuId -eq 'sku-standard'
            }
            Should -Invoke New-MgGroupMember -Times 1 -Exactly -ParameterFilter { $GroupId -eq 'group-1' }
            $results.Status | Should -Be 'Created'
        }

        It 'never writes the temporary password to the output, the log or the report' {
            $csv = Write-TestCsv 'Aïcha,Zoungrana,Finance,Comptable,BF,O365_BUSINESS_PREMIUM,Finance'
            $results = & $script:Script -CsvPath $csv -Domain 'contoso.example' -ConfigPath $script:Config -Apply -Confirm:$false 6>$null

            ($results | ConvertTo-Json) | Should -Not -Match 'Tmp#Pass-4242xyz'
            Get-ChildItem -Path $script:Root -Recurse -File | Get-Content -Raw | Should -Not -Match 'Tmp#Pass-4242xyz'
        }

        It 'skips people who already have an account' {
            Mock Get-MgUser { [pscustomobject]@{ Id = 'existing' } }
            $csv = Write-TestCsv 'Boris,Ilboudo,Informatique,Technicien,BF,SPB,'
            $results = & $script:Script -CsvPath $csv -Domain 'contoso.example' -ConfigPath $script:Config -Apply -Confirm:$false 6>$null

            Should -Invoke New-MgUser -Times 0 -Exactly
            $results.Status | Should -Be 'Skipped'
        }

        It 'creates the user without a licence when none is left, and says so' {
            $csv = Write-TestCsv 'Boris,Ilboudo,Informatique,Technicien,BF,SPB,'
            $results = & $script:Script -CsvPath $csv -Domain 'contoso.example' -ConfigPath $script:Config -Apply -Confirm:$false 6>$null -WarningAction SilentlyContinue

            Should -Invoke New-MgUser -Times 1 -Exactly
            Should -Invoke Set-MgUserLicense -Times 0 -Exactly
            $results.Notes | Should -Match 'No SPB licence left'
        }

        It 'counts the licences it uses during the run' {
            $csv = Write-TestCsv 'Awa,Ouedraogo,Finance,Comptable,BF,O365_BUSINESS_PREMIUM,', 'Paul,Kabore,Finance,Comptable,BF,O365_BUSINESS_PREMIUM,', 'Rose,Zida,Finance,Comptable,BF,O365_BUSINESS_PREMIUM,'
            $results = & $script:Script -CsvPath $csv -Domain 'contoso.example' -ConfigPath $script:Config -Apply -Confirm:$false 6>$null -WarningAction SilentlyContinue

            Should -Invoke Set-MgUserLicense -Times 2 -Exactly
            $results[2].Notes | Should -Match 'No O365_BUSINESS_PREMIUM licence left'
        }

        It 'reports an unknown group without stopping' {
            Mock Get-MgGroup { }
            $csv = Write-TestCsv 'Awa,Ouedraogo,Finance,Comptable,BF,,Ghost group'
            $results = & $script:Script -CsvPath $csv -Domain 'contoso.example' -ConfigPath $script:Config -Apply -Confirm:$false 6>$null -WarningAction SilentlyContinue

            $results.Status | Should -Be 'Created'
            $results.Notes | Should -Match "Group 'Ghost group': group not found"
        }

        It 'marks a failed row and carries on with the next one' {
            Mock New-MgUser { throw 'Graph error 400' } -ParameterFilter { $GivenName -eq 'Awa' }
            $csv = Write-TestCsv 'Awa,Ouedraogo,Finance,Comptable,BF,,', 'Paul,Kabore,Finance,Comptable,BF,,'
            $results = & $script:Script -CsvPath $csv -Domain 'contoso.example' -ConfigPath $script:Config -Apply -Confirm:$false 6>$null

            $results[0].Status | Should -Be 'Failed'
            $results[0].Notes | Should -Match 'Graph error 400'
            $results[1].Status | Should -Be 'Created'
        }
    }

    It 'rejects a CSV without the expected columns' {
        $csv = Join-Path -Path $TestDrive -ChildPath 'bad.csv'
        Set-Content -Path $csv -Value "Name,Mail`nAwa,awa@x.example" -Encoding utf8
        { & $script:Script -CsvPath $csv -Domain 'contoso.example' -ConfigPath $script:Config } |
            Should -Throw -ExpectedMessage '*lacks these columns*FirstName*'
    }

    It 'has help with a synopsis and examples' {
        $help = Get-Help -Name $script:Script -Full
        $help.Synopsis | Should -Not -BeNullOrEmpty
        @($help.Examples.Example).Count | Should -BeGreaterOrEqual 2
    }
}

AfterAll {
    Remove-Module -Name AdminToolkit -ErrorAction SilentlyContinue
}
