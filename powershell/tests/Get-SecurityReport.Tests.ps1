BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'TestHelpers.ps1')
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '../modules/AdminToolkit/AdminToolkit.psd1') -Force
    $script:Script = Join-Path -Path $PSScriptRoot -ChildPath '../scripts/Get-SecurityReport.ps1'

    function Get-FakeUser {
        param(
            [string] $Id, [string] $Upn, [bool] $Enabled = $true, [string] $Type = 'Member',
            [int] $CreatedDaysAgo = 400, $LastSignInDaysAgo = 5, [string] $State
        )
        $now = Get-Date
        [pscustomobject]@{
            Id                = $Id
            DisplayName       = $Upn.Split('@')[0]
            UserPrincipalName = $Upn
            AccountEnabled    = $Enabled
            UserType          = $Type
            CreatedDateTime   = $now.AddDays(-$CreatedDaysAgo)
            ExternalUserState = $State
            SignInActivity    = [pscustomobject]@{
                LastSignInDateTime               = if ($null -ne $LastSignInDaysAgo) { $now.AddDays(-$LastSignInDaysAgo) } else { $null }
                LastNonInteractiveSignInDateTime = $null
            }
        }
    }

    function Get-FakeSku {
        param([string[]] $Plans)
        [pscustomobject]@{
            SkuPartNumber = 'TEST'
            PrepaidUnits  = [pscustomobject]@{ Enabled = 10 }
            ServicePlans  = @($Plans | ForEach-Object { [pscustomobject]@{ ServicePlanName = $_ } })
        }
    }

    function Get-Kpi {
        # Value and status of the card whose label starts with $Label.
        param([string] $Html, [string] $Label)
        $pattern = '<div class="kpi s-(\w+)"><div class="value">([^<]*)</div><div class="label">' + [regex]::Escape($Label)
        if ($Html -match $pattern) { [pscustomobject]@{ Status = $Matches[1]; Value = $Matches[2] } }
    }
}

Describe 'Get-SecurityReport.ps1' {
    BeforeEach {
        $script:Root = (New-Item -Path (Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid())) -ItemType Directory).FullName
        $script:Config = Write-TestToolkitConfig -Root $script:Root

        Mock Connect-AdminToolkit { [pscustomobject]@{ TenantId = '11111111-2222-3333-4444-555555555555' } }
        Mock Get-MgSubscribedSku { Get-FakeSku -Plans 'EXCHANGE_S_STANDARD', 'AAD_PREMIUM' }
        Mock Get-MgUser {
            Get-FakeUser -Id 'a1' -Upn 'admin.one@contoso.example' -LastSignInDaysAgo 1
            Get-FakeUser -Id 'a2' -Upn 'admin.two@contoso.example' -LastSignInDaysAgo 2
            Get-FakeUser -Id 'u1' -Upn 'active@contoso.example' -LastSignInDaysAgo 3
            Get-FakeUser -Id 'u2' -Upn 'sleeping@contoso.example' -LastSignInDaysAgo 120
            Get-FakeUser -Id 'u3' -Upn 'never@contoso.example' -LastSignInDaysAgo $null -CreatedDaysAgo 200
            Get-FakeUser -Id 'u4' -Upn 'newcomer@contoso.example' -LastSignInDaysAgo $null -CreatedDaysAgo 3
            Get-FakeUser -Id 'u5' -Upn 'left@contoso.example' -Enabled $false -LastSignInDaysAgo 300
            Get-FakeUser -Id 'g1' -Upn 'partner_ext#EXT#@contoso.example' -Type 'Guest' -State 'Accepted' -LastSignInDaysAgo 10
            Get-FakeUser -Id 'g2' -Upn 'pending_ext#EXT#@contoso.example' -Type 'Guest' -State 'PendingAcceptance' -CreatedDaysAgo 45 -LastSignInDaysAgo $null
        }
        Mock Get-MgReportAuthenticationMethodUserRegistrationDetail {
            foreach ($upn in 'admin.one', 'admin.two', 'active', 'newcomer') {
                [pscustomobject]@{ UserPrincipalName = "$upn@contoso.example"; IsMfaRegistered = $true }
            }
            [pscustomobject]@{ UserPrincipalName = 'sleeping@contoso.example'; IsMfaRegistered = $false }
        }
        Mock Get-MgDirectoryRole { [pscustomobject]@{ Id = 'role-ga' } }
        Mock Get-MgDirectoryRoleMember { [pscustomobject]@{ Id = 'a1' }; [pscustomobject]@{ Id = 'a2' } }
        foreach ($write in 'New-MgUser', 'Update-MgUser', 'Set-MgUserLicense', 'Revoke-MgUserSignInSession', 'New-MgGroupMember', 'Set-Mailbox') {
            Mock $write { throw 'A read-only report must not change the tenant' }
        }
    }

    Context 'tenant with Entra ID P1' {
        It 'reports accounts without MFA among enabled members only' {
            $result = & $script:Script -ConfigPath $script:Config

            $result.EntraIdPremium | Should -BeTrue
            # sleeping (registered: false) and never (absent from the report); the disabled account and guests are left out.
            $result.AccountsWithoutMfa | Should -Be 2
        }

        It 'reports inactive accounts, including old accounts that never signed in' {
            $result = & $script:Script -ConfigPath $script:Config

            # sleeping (120 days) and never (created 200 days ago); newcomer is too recent.
            $result.InactiveAccounts | Should -Be 2
            Should -Invoke Get-MgUser -Times 1 -Exactly -ParameterFilter { $Property -match 'SignInActivity' }
        }

        It 'honours -InactiveDays' {
            $result = & $script:Script -ConfigPath $script:Config -InactiveDays 150

            $result.InactiveAccounts | Should -Be 1
            Get-Content -Path $result.Report -Raw | Should -Match 'inactivity threshold: 150 days'
        }

        It 'rejects an out-of-range -InactiveDays' {
            { & $script:Script -ConfigPath $script:Config -InactiveDays 0 } | Should -Throw
        }

        It 'counts global administrators and guests' {
            $result = & $script:Script -ConfigPath $script:Config

            $result.GlobalAdmins | Should -Be 2
            $result.Guests | Should -Be 2
            Should -Invoke Get-MgDirectoryRole -Times 1 -Exactly -ParameterFilter { $Filter -match '62e90394-69f5-4237-9190-012177145e10' }
        }

        It 'flags an invitation pending for more than 30 days' {
            $result = & $script:Script -ConfigPath $script:Config
            $csv = Get-ChildItem -Path (Join-Path $script:Root 'reports') -Filter '*guest*.csv'
            $rows = @(Import-Csv -Path $csv.FullName)

            ($rows | Where-Object Account -Like 'pending*').Status | Should -Be 'Warning'
            ($rows | Where-Object Account -Like 'partner*').Status | Should -Be 'OK'
            Get-Content -Path $result.Report -Raw | Should -Match '1 to review'
        }

        It 'never calls a cmdlet that changes the tenant' {
            $null = & $script:Script -ConfigPath $script:Config
            foreach ($write in 'New-MgUser', 'Update-MgUser', 'Set-MgUserLicense', 'Revoke-MgUserSignInSession', 'New-MgGroupMember', 'Set-Mailbox') {
                Should -Invoke $write -Times 0 -Exactly
            }
        }
    }

    Context 'global administrator thresholds' {
        It 'is critical above 4 global administrators' {
            Mock Get-MgDirectoryRoleMember { 1..5 | ForEach-Object { [pscustomobject]@{ Id = "ext-$_"; AdditionalProperties = @{ userPrincipalName = "ga$_@contoso.example" } } } }
            $result = & $script:Script -ConfigPath $script:Config
            $html = Get-Content -Path $result.Report -Raw

            $result.GlobalAdmins | Should -Be 5
            (Get-Kpi -Html $html -Label 'Global administrators').Status | Should -Be 'critical'
            $html | Should -Match 'ga5@contoso.example'
        }

        It 'is OK with 4 and a warning with only 1' {
            Mock Get-MgDirectoryRoleMember { 1..4 | ForEach-Object { [pscustomobject]@{ Id = "ext-$_"; AdditionalProperties = @{ userPrincipalName = "ga$_@contoso.example" } } } }
            $html = Get-Content -Path (& $script:Script -ConfigPath $script:Config).Report -Raw
            (Get-Kpi -Html $html -Label 'Global administrators').Status | Should -Be 'ok'

            Mock Get-MgDirectoryRoleMember { [pscustomobject]@{ Id = 'a1' } }
            $html = Get-Content -Path (& $script:Script -ConfigPath $script:Config).Report -Raw
            (Get-Kpi -Html $html -Label 'Global administrators').Status | Should -Be 'warning'
        }
    }

    Context 'tenant without Entra ID P1 or P2' {
        BeforeEach {
            Mock Get-MgSubscribedSku { Get-FakeSku -Plans 'EXCHANGE_S_STANDARD', 'MCOSTANDARD' }
        }

        It 'says so at the top of the report and marks MFA and inactivity N/A' {
            $result = & $script:Script -ConfigPath $script:Config
            $html = Get-Content -Path $result.Report -Raw

            $result.EntraIdPremium | Should -BeFalse
            $result.AccountsWithoutMfa | Should -BeNullOrEmpty
            $result.InactiveAccounts | Should -BeNullOrEmpty
            $result.Notices[0] | Should -Match 'no Microsoft Entra ID P1 or P2 licence'
            $html | Should -Match 'no Microsoft Entra ID P1 or P2 licence'
            (Get-Kpi -Html $html -Label 'Accounts without MFA').Value | Should -Be 'N/A'
            (Get-Kpi -Html $html -Label 'Inactive for').Value | Should -Be 'N/A'
            $html | Should -Match 'Requires Microsoft Entra ID P1 or P2'
        }

        It 'does not even ask for the premium-only data' {
            $null = & $script:Script -ConfigPath $script:Config

            Should -Invoke Get-MgReportAuthenticationMethodUserRegistrationDetail -Times 0 -Exactly
            Should -Invoke Get-MgUser -Times 0 -Exactly -ParameterFilter { $Property -match 'SignInActivity' }
            Should -Invoke Get-MgUser -Times 1 -Exactly
        }

        It 'still reports global administrators and guests' {
            $result = & $script:Script -ConfigPath $script:Config

            $result.GlobalAdmins | Should -Be 2
            $result.Guests | Should -Be 2
            (Get-Kpi -Html (Get-Content -Path $result.Report -Raw) -Label 'Global administrators').Value | Should -Be '2'
        }
    }

    Context 'a source is refused (missing permission, 403)' {
        It 'falls back without sign-in activity' {
            Mock Get-MgUser -ParameterFilter { $Property -match 'SignInActivity' } { throw 'Forbidden' }
            $result = & $script:Script -ConfigPath $script:Config

            $result.InactiveAccounts | Should -BeNullOrEmpty
            $result.AccountsWithoutMfa | Should -Be 2
            $result.Notices -join ' ' | Should -Match 'Sign-in activity is unavailable'
        }

        It 'carries on without MFA details' {
            Mock Get-MgReportAuthenticationMethodUserRegistrationDetail { throw 'Forbidden' }
            $result = & $script:Script -ConfigPath $script:Config

            $result.AccountsWithoutMfa | Should -BeNullOrEmpty
            $result.InactiveAccounts | Should -Be 2
            $result.Notices -join ' ' | Should -Match 'MFA registration details are unavailable'
        }

        It 'carries on without the global administrators' {
            Mock Get-MgDirectoryRole { throw 'Forbidden' }
            $result = & $script:Script -ConfigPath $script:Config

            $result.GlobalAdmins | Should -BeNullOrEmpty
            $result.Guests | Should -Be 2
            $result.Notices -join ' ' | Should -Match 'global administrators is unavailable'
        }

        It 'still produces a report when the subscriptions cannot be read' {
            Mock Get-MgSubscribedSku { throw 'Forbidden' }
            $result = & $script:Script -ConfigPath $script:Config

            $result.EntraIdPremium | Should -BeNullOrEmpty
            $result.AccountsWithoutMfa | Should -Be 2
            Test-Path -Path $result.Report | Should -BeTrue
        }
    }

    Context 'demo mode' {
        It 'runs on the fictitious tenant without calling Graph' {
            $result = & $script:Script -Demo -ConfigPath $script:Config

            Should -Invoke Connect-AdminToolkit -Times 0 -Exactly
            Should -Invoke Get-MgUser -Times 0 -Exactly
            $result.AccountsWithoutMfa | Should -Be 4
            $result.InactiveAccounts | Should -Be 3
            $result.GlobalAdmins | Should -Be 5
            $result.Guests | Should -Be 3
        }
    }

    Context 'help' {
        It 'has a synopsis, the InactiveDays parameter and examples' {
            $help = Get-Help -Name $script:Script -Full
            $help.Synopsis | Should -Match 'security weak points'
            ($help.parameters.parameter | Where-Object Name -EQ 'InactiveDays').description.Text | Should -Match 'Default: 90'
            @($help.examples.example).Count | Should -BeGreaterOrEqual 2
        }
    }
}
