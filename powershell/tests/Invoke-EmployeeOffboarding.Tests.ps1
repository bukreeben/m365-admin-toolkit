[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'Mocks run in the script scope of the tested script: a global list is the simple way to record the call order')]
param()

BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'TestHelpers.ps1')
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '../modules/AdminToolkit/AdminToolkit.psd1') -Force
    $script:Script = Join-Path -Path $PSScriptRoot -ChildPath '../scripts/Invoke-EmployeeOffboarding.ps1'
    $script:Upn = 'boris.ilboudo@contoso.example'
}

Describe 'Invoke-EmployeeOffboarding.ps1' {
    BeforeEach {
        $script:Root = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid())
        $script:Config = Write-TestToolkitConfig -Root (New-Item -Path $script:Root -ItemType Directory).FullName
        $global:OffboardingCalls = [System.Collections.Generic.List[string]]::new()

        Mock Connect-AdminToolkit { }
        Mock Connect-AdminToolkitExchange { }
        Mock Get-MgUser { [pscustomobject]@{ Id = 'user-1'; DisplayName = 'Boris Ilboudo'; UserPrincipalName = $UserId; AccountEnabled = $true } }
        Mock Update-MgUser { $global:OffboardingCalls.Add('block') }
        Mock Revoke-MgUserSignInSession { $global:OffboardingCalls.Add('revoke') }
        Mock Get-EXOMailbox { [pscustomobject]@{ RecipientTypeDetails = 'UserMailbox' } }
        Mock Set-Mailbox { $global:OffboardingCalls.Add('shared') }
        Mock Get-MgUserLicenseDetail { [pscustomobject]@{ SkuId = 'sku-premium' }; [pscustomobject]@{ SkuId = 'sku-addon' } }
        Mock Set-MgUserLicense { $global:OffboardingCalls.Add('licences') }
    }

    Context 'simulation (default)' {
        It 'reads the tenant but changes nothing' {
            $result = & $script:Script -UserPrincipalName $script:Upn -ConfigPath $script:Config

            Should -Invoke Get-MgUser -Times 1 -Exactly
            Should -Invoke Get-EXOMailbox -Times 1 -Exactly
            Should -Invoke Get-MgUserLicenseDetail -Times 1 -Exactly
            $global:OffboardingCalls | Should -HaveCount 0
            $result.Status | Should -Be 'Simulated'
            $result.Steps | Should -Match 'Mailbox converted to shared; 2 licence\(s\) removed'
        }

        It 'tags every step [SIMULATION] in the log' {
            & $script:Script -UserPrincipalName $script:Upn -ConfigPath $script:Config | Out-Null
            $log = Get-ChildItem -Path "$script:Root/logs" | Get-Content
            @($log | Where-Object { $_ -match 'boris\.ilboudo' -and $_ -notmatch '\[SIMULATION\]' }) | Should -HaveCount 0
        }
    }

    Context 'with -Apply' {
        It 'runs the four steps in the safe order' {
            $result = & $script:Script -UserPrincipalName $script:Upn -ConfigPath $script:Config -Apply -Confirm:$false

            $global:OffboardingCalls | Should -Be @('block', 'revoke', 'shared', 'licences')
            $result.Status | Should -Be 'Done'
        }

        It 'blocks sign-in and removes every licence' {
            & $script:Script -UserPrincipalName $script:Upn -ConfigPath $script:Config -Apply -Confirm:$false | Out-Null

            Should -Invoke Update-MgUser -Times 1 -Exactly -ParameterFilter { $UserId -eq 'user-1' -and -not $AccountEnabled }
            Should -Invoke Set-MgUserLicense -Times 1 -Exactly -ParameterFilter {
                (Compare-Object -ReferenceObject @('sku-premium', 'sku-addon') -DifferenceObject @($RemoveLicenses)) -eq $null -and @($AddLicenses).Count -eq 0
            }
        }

        It 'keeps the licences when the mailbox conversion fails' {
            Mock Set-Mailbox { throw 'Exchange is unavailable' }
            $result = & $script:Script -UserPrincipalName $script:Upn -ConfigPath $script:Config -Apply -Confirm:$false

            Should -Invoke Set-MgUserLicense -Times 0 -Exactly
            $result.Status | Should -Be 'Failed'
            $result.Steps | Should -Match 'licences kept'
        }

        It 'does not convert a mailbox that is already shared' {
            Mock Get-EXOMailbox { [pscustomobject]@{ RecipientTypeDetails = 'SharedMailbox' } }
            $result = & $script:Script -UserPrincipalName $script:Upn -ConfigPath $script:Config -Apply -Confirm:$false

            Should -Invoke Set-Mailbox -Times 0 -Exactly
            $result.Steps | Should -Match 'Mailbox already shared'
        }

        It 'can leave the mailbox alone and skip Exchange entirely' {
            & $script:Script -UserPrincipalName $script:Upn -ConfigPath $script:Config -Apply -Confirm:$false -SkipMailboxConversion | Out-Null

            Should -Invoke Connect-AdminToolkitExchange -Times 0 -Exactly
            Should -Invoke Get-EXOMailbox -Times 0 -Exactly
            $global:OffboardingCalls | Should -Be @('block', 'revoke', 'licences')
        }

        It 'reports an unknown account and carries on with the next one' {
            Mock Get-MgUser { } -ParameterFilter { $UserId -eq 'ghost@contoso.example' }
            $results = 'ghost@contoso.example', $script:Upn | & $script:Script -ConfigPath $script:Config -Apply -Confirm:$false

            $results[0].Status | Should -Be 'Failed'
            $results[0].Steps | Should -Match 'Account not found'
            $results[1].Status | Should -Be 'Done'
        }
    }

    It 'rejects something that is not an address' {
        { & $script:Script -UserPrincipalName 'not an address' -ConfigPath $script:Config } | Should -Throw
    }

    It 'has help with a synopsis and examples' {
        $help = Get-Help -Name $script:Script -Full
        $help.Synopsis | Should -Not -BeNullOrEmpty
        @($help.Examples.Example).Count | Should -BeGreaterOrEqual 2
    }
}

AfterAll {
    Remove-Variable -Name OffboardingCalls -Scope Global -ErrorAction SilentlyContinue
    Remove-Module -Name AdminToolkit -ErrorAction SilentlyContinue
}
