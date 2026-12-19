<#
.SYNOPSIS
    Reports the security weak points of a Microsoft 365 tenant: MFA, inactive accounts, global admins, guests.

.DESCRIPTION
    READ-ONLY: this script never changes the tenant.

    It checks:
      - enabled member accounts with no MFA method registered;
      - member accounts with no sign-in for -InactiveDays days (or never, if
        created more than -InactiveDays days ago);
      - the number of global administrators (Microsoft recommends 2 to 4:
        more than 4 is flagged critical, fewer than 2 as a warning);
      - guest accounts, with invitations still pending after 30 days and
        guests inactive for -InactiveDays days.

    MFA registration details and sign-in activity require a Microsoft Entra ID
    P1 or P2 licence. Without one, the report says so clearly at the top, marks
    these figures N/A and still produces everything else. Any other read that
    fails (missing permission, 403) is handled the same way: the report never
    stops halfway because one source is unavailable.

    Use -Demo to run it without any tenant, on the fictitious data of
    samples/demo-tenant.json.

.PARAMETER InactiveDays
    Number of days without sign-in after which an account is reported as inactive. Default: 90.

.PARAMETER Demo
    Uses the fictitious tenant of samples/demo-tenant.json instead of Microsoft Graph.

.PARAMETER DemoDataPath
    Other demo data file. Default: samples/demo-tenant.json.

.PARAMETER ConfigPath
    Configuration file. Default: powershell/config/config.psd1 (optional with -Demo).

.EXAMPLE
    ./Get-SecurityReport.ps1 -Demo
    Builds the report from the fictitious demo tenant: no account needed.

.EXAMPLE
    ./Get-SecurityReport.ps1 -InactiveDays 60
    Reports on the configured tenant, flagging accounts without sign-in for 60 days.
#>
#Requires -Version 7.2
# (#Requires must come after the help block, otherwise Get-Help ignores the help.)

[CmdletBinding()]
param(
    [Parameter()]
    [ValidateRange(1, 3650)]
    [int] $InactiveDays = 90,

    [Parameter()]
    [switch] $Demo,

    [Parameter()]
    [string] $DemoDataPath = (Join-Path -Path $PSScriptRoot -ChildPath '../../samples/demo-tenant.json'),

    [Parameter()]
    [string] $ConfigPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '../modules/AdminToolkit/AdminToolkit.psd1')

$GlobalAdminRoleTemplateId = '62e90394-69f5-4237-9190-012177145e10'
$PremiumPlans = 'AAD_PREMIUM', 'AAD_PREMIUM_P2'
$PendingInvitationDays = 30
$now = Get-Date

function Get-Field {
    param($InputObject, [string] $Name)
    if ($null -eq $InputObject) { return $null }
    if ($InputObject -is [System.Collections.IDictionary]) { return $InputObject[$Name] }
    $p = $InputObject.PSObject.Properties[$Name]
    if ($p) { $p.Value } else { $null }
}

function Format-Date {
    param($Date)
    if ($null -eq $Date) { 'never' } else { ([datetime] $Date).ToString('yyyy-MM-dd') }
}

# --- Configuration -----------------------------------------------------------
$root = [System.IO.Path]::GetFullPath((Join-Path -Path $PSScriptRoot -ChildPath '../..'))
$defaultConfig = Join-Path -Path $root -ChildPath 'powershell/config/config.psd1'
$config = if ($ConfigPath) {
    Get-ToolkitConfig -Path $ConfigPath
}
elseif ($Demo -and -not (Test-Path -Path $defaultConfig)) {
    [pscustomobject]@{
        LogDirectory    = Join-Path -Path $root -ChildPath 'logs'
        ReportDirectory = Join-Path -Path $root -ChildPath 'reports'
    }
}
else {
    Get-ToolkitConfig
}
$log = @{ LogDirectory = $config.LogDirectory }
$notices = [System.Collections.Generic.List[object]]::new()

# Data, in one shape whatever the source:
#   $users   : DisplayName, UserPrincipalName, Id, Enabled, IsGuest, Created, LastSignIn, InvitationState
#   $mfa     : hashtable UPN -> $true/$false, or $null when unavailable
#   $admins  : list of UPNs, or $null when unavailable
#   $signInAvailable : whether LastSignIn can be trusted
$hasPremium = $null
$signInAvailable = $false
$mfa = $null
$admins = $null

if ($Demo) {
    $data = Get-Content -Path $DemoDataPath -Raw -Encoding utf8 | ConvertFrom-Json -AsHashtable
    $tenantLabel = $data['tenant']
    $hasPremium = [bool] @($data['skus'] | Where-Object { @($_['servicePlans'] | Where-Object { $_ -in $PremiumPlans }).Count }).Count
    $users = foreach ($u in $data['users']) {
        [pscustomobject]@{
            Id                = $u['userPrincipalName']
            DisplayName       = $u['displayName']
            UserPrincipalName = $u['userPrincipalName']
            Enabled           = [bool] $u['accountEnabled']
            IsGuest           = $u['userType'] -eq 'Guest'
            Created           = $now.AddDays( - [int] $u['createdDaysAgo'])
            LastSignIn        = if ($null -ne $u['lastSignInDaysAgo']) { $now.AddDays( - [int] $u['lastSignInDaysAgo']) } else { $null }
            InvitationState   = $u['externalUserState']
        }
    }
    if ($hasPremium) {
        $signInAvailable = $true
        $mfa = @{}
        foreach ($u in $data['users']) { $mfa[$u['userPrincipalName']] = [bool] $u['mfaRegistered'] }
    }
    $admins = @($data['globalAdmins'])
    $notices.Add(@{ Status = 'info'; Text = 'Demo data: fictitious tenant (samples/demo-tenant.json).' })
}
else {
    $session = Connect-AdminToolkit -Config $config
    $tenantLabel = "Tenant $($session.TenantId)"

    try {
        $skus = @(Get-MgSubscribedSku -All)
        $hasPremium = [bool] @($skus | Where-Object {
                [int] $_.PrepaidUnits.Enabled -gt 0 -and
                @($_.ServicePlans | Where-Object { $_.ServicePlanName -in $PremiumPlans }).Count
            }).Count
    }
    catch {
        $notices.Add(@{ Status = 'warning'; Text = "Could not read the subscriptions to check for Entra ID P1/P2 ($($_.Exception.Message)). Trying anyway." })
    }

    $baseProperties = 'Id,DisplayName,UserPrincipalName,AccountEnabled,UserType,CreatedDateTime,ExternalUserState'
    $rawUsers = $null
    if ($hasPremium -ne $false) {
        try {
            $rawUsers = @(Get-MgUser -All -Property "$baseProperties,SignInActivity")
            $signInAvailable = $true
        }
        catch {
            $notices.Add(@{ Status = 'warning'; Text = "Sign-in activity is unavailable ($($_.Exception.Message)): inactive accounts cannot be checked." })
        }
    }
    if ($null -eq $rawUsers) {
        $rawUsers = @(Get-MgUser -All -Property $baseProperties)
    }

    $users = foreach ($u in $rawUsers) {
        $last = $null
        if ($signInAvailable) {
            $activity = Get-Field $u 'SignInActivity'
            $dates = @((Get-Field $activity 'LastSignInDateTime'), (Get-Field $activity 'LastNonInteractiveSignInDateTime') | Where-Object { $_ })
            if ($dates.Count) { $last = ($dates | Sort-Object -Descending)[0] }
        }
        [pscustomobject]@{
            Id                = $u.Id
            DisplayName       = $u.DisplayName
            UserPrincipalName = $u.UserPrincipalName
            Enabled           = [bool] $u.AccountEnabled
            IsGuest           = $u.UserType -eq 'Guest'
            Created           = Get-Field $u 'CreatedDateTime'
            LastSignIn        = $last
            InvitationState   = Get-Field $u 'ExternalUserState'
        }
    }

    if ($hasPremium -ne $false) {
        try {
            $mfa = @{}
            foreach ($r in @(Get-MgReportAuthenticationMethodUserRegistrationDetail -All)) {
                $mfa[$r.UserPrincipalName] = [bool] $r.IsMfaRegistered
            }
        }
        catch {
            $mfa = $null
            $notices.Add(@{ Status = 'warning'; Text = "MFA registration details are unavailable ($($_.Exception.Message))." })
        }
    }

    try {
        $role = Get-MgDirectoryRole -Filter "roleTemplateId eq '$GlobalAdminRoleTemplateId'"
        $byId = @{}
        foreach ($u in $users) { $byId[$u.Id] = $u.UserPrincipalName }
        $admins = @(if ($role) {
                foreach ($m in @(Get-MgDirectoryRoleMember -DirectoryRoleId $role.Id -All)) {
                    if ($byId.ContainsKey($m.Id)) { $byId[$m.Id] } else { [string] (Get-Field (Get-Field $m 'AdditionalProperties') 'userPrincipalName') }
                }
            })
    }
    catch {
        $admins = $null
        $notices.Add(@{ Status = 'warning'; Text = "The list of global administrators is unavailable ($($_.Exception.Message))." })
    }
}
$users = @($users)

if ($hasPremium -eq $false) {
    $notices.Insert(0, @{
            Status = 'warning'
            Text   = 'This tenant has no Microsoft Entra ID P1 or P2 licence: MFA registration and sign-in activity cannot be read, so these figures are marked N/A. Everything else in this report is complete.'
        })
}

Write-ToolkitLog -Message "Security report of $tenantLabel started ($($users.Count) account(s), Entra ID P1/P2: $(if ($null -eq $hasPremium) { 'unknown' } else { $hasPremium }))." @log

$members = @($users | Where-Object { $_.Enabled -and -not $_.IsGuest })
$guests = @($users | Where-Object { $_.IsGuest })
$threshold = $now.AddDays(-$InactiveDays)
$naHint = 'Requires Microsoft Entra ID P1 or P2'
$isAdmin = @{}
if ($null -ne $admins) { foreach ($a in $admins) { $isAdmin[$a] = $true } }

function Get-MfaLabel {
    param([string] $Upn)
    if ($null -eq $mfa) { 'Unknown' } elseif ($mfa[$Upn]) { 'Registered' } else { 'Not registered' }
}

$kpis = [System.Collections.Generic.List[object]]::new()
$sections = [System.Collections.Generic.List[object]]::new()

# --- MFA ------------------------------------------------------------------------
if ($null -ne $mfa) {
    $noMfa = @($members | Where-Object { -not $mfa[$_.UserPrincipalName] } | Sort-Object -Property DisplayName)
    $rows = foreach ($u in $noMfa) {
        $admin = [bool] $isAdmin[$u.UserPrincipalName]
        [pscustomobject]([ordered]@{
                Name           = $u.DisplayName
                Account        = $u.UserPrincipalName
                'Global admin' = if ($admin) { 'Yes' } else { 'No' }
                'Last sign-in' = if ($signInAvailable) { Format-Date $u.LastSignIn } else { 'N/A' }
                Status         = if ($admin) { 'Critical' } else { 'Warning' }
            })
    }
    $kpis.Add(@{
            Label = 'Accounts without MFA'; Value = "$($noMfa.Count) / $($members.Count)"
            Status = if ($noMfa.Count) { 'critical' } else { 'ok' }
            Hint = 'Enabled member accounts with no MFA method registered'
        })
    $sections.Add(@{
            Title = 'Accounts without MFA'; Rows = @($rows)
            Status = if (@($rows | Where-Object Status -EQ 'Critical').Count) { 'critical' } elseif ($noMfa.Count) { 'warning' } else { 'ok' }
            Description = 'A stolen password is enough to take over these accounts. Critical: the account is a global administrator.'
            EmptyText = 'Every enabled member account has MFA registered.'
        })
}
else {
    $kpis.Add(@{ Label = 'Accounts without MFA'; Value = 'N/A'; Status = 'na'; Hint = $naHint })
    $sections.Add(@{ Title = 'Accounts without MFA'; Status = 'na'; Rows = @(); EmptyText = "Not available: $naHint." })
}

# --- Inactive accounts -------------------------------------------------------------
if ($signInAvailable) {
    $inactive = @($members | Where-Object {
            if ($_.LastSignIn) { [datetime] $_.LastSignIn -lt $threshold } else { $_.Created -and [datetime] $_.Created -lt $threshold }
        } | Sort-Object -Property LastSignIn)
    $rows = foreach ($u in $inactive) {
        [pscustomobject]([ordered]@{
                Name           = $u.DisplayName
                Account        = $u.UserPrincipalName
                'Last sign-in' = Format-Date $u.LastSignIn
                'Days'         = if ($u.LastSignIn) { [int] ($now - [datetime] $u.LastSignIn).TotalDays } else { '-' }
                Created        = Format-Date $u.Created
                Status         = if ($isAdmin[$u.UserPrincipalName]) { 'Critical' } else { 'Warning' }
            })
    }
    $kpis.Add(@{
            Label = "Inactive for $InactiveDays+ days"; Value = $inactive.Count
            Status = if ($inactive.Count) { 'warning' } else { 'ok' }
            Hint = 'Enabled accounts nobody uses: disable or remove them'
        })
    $sections.Add(@{
            Title = "Accounts inactive for $InactiveDays days or more"; Rows = @($rows)
            Status = if (@($rows | Where-Object Status -EQ 'Critical').Count) { 'critical' } elseif ($inactive.Count) { 'warning' } else { 'ok' }
            Description = 'Forgotten accounts are a favourite entry point. Critical: the account is a global administrator.'
            EmptyText = "No enabled member account has been inactive for $InactiveDays days."
        })
}
else {
    $kpis.Add(@{ Label = "Inactive for $InactiveDays+ days"; Value = 'N/A'; Status = 'na'; Hint = $naHint })
    $sections.Add(@{ Title = "Accounts inactive for $InactiveDays days or more"; Status = 'na'; Rows = @(); EmptyText = "Not available: $naHint." })
}

# --- Global administrators ---------------------------------------------------------
if ($null -ne $admins) {
    $count = $admins.Count
    $adminStatus = if ($count -gt 4) { 'critical' } elseif ($count -lt 2) { 'warning' } else { 'ok' }
    $rows = foreach ($upn in $admins | Sort-Object) {
        $u = $users | Where-Object UserPrincipalName -EQ $upn | Select-Object -First 1
        $mfaLabel = Get-MfaLabel $upn
        [pscustomobject]([ordered]@{
                Name           = if ($u) { $u.DisplayName } else { $upn }
                Account        = $upn
                MFA            = $mfaLabel
                'Last sign-in' = if ($signInAvailable -and $u) { Format-Date $u.LastSignIn } else { 'N/A' }
                Status         = if ($mfaLabel -eq 'Not registered') { 'Critical' } elseif ($u -and -not $u.Enabled) { 'Warning' } else { 'OK' }
            })
    }
    $rows = @($rows)
    $kpis.Add(@{ Label = 'Global administrators'; Value = $count; Status = $adminStatus; Hint = 'Microsoft recommends 2 to 4' })
    $sections.Add(@{
            Title = 'Global administrators'; Rows = $rows
            Status = if ($adminStatus -eq 'critical' -or @($rows | Where-Object Status -EQ 'Critical').Count) { 'critical' } else { $adminStatus }
            Description = "$count account(s) can do anything in the tenant. Keep 2 to 4, all with MFA; use narrower roles for everyday work."
            EmptyText = 'No global administrator found.'
        })
}
else {
    $kpis.Add(@{ Label = 'Global administrators'; Value = 'N/A'; Status = 'na'; Hint = 'Could not be read' })
    $sections.Add(@{ Title = 'Global administrators'; Status = 'na'; Rows = @(); EmptyText = 'Not available: see the warning above.' })
}

# --- Guests ----------------------------------------------------------------------------
$pendingLimit = $now.AddDays(-$PendingInvitationDays)
$rows = foreach ($g in $guests | Sort-Object -Property DisplayName) {
    $pending = $g.InvitationState -eq 'PendingAcceptance'
    $status = 'OK'
    $reason = ''
    if ($pending -and $g.Created -and [datetime] $g.Created -lt $pendingLimit) {
        $status = 'Warning'; $reason = "Invitation pending for more than $PendingInvitationDays days"
    }
    elseif ($signInAvailable -and -not $pending -and $g.LastSignIn -and [datetime] $g.LastSignIn -lt $threshold) {
        $status = 'Warning'; $reason = "No sign-in for $InactiveDays+ days"
    }
    [pscustomobject]([ordered]@{
            Name           = $g.DisplayName
            Account        = $g.UserPrincipalName
            Invitation     = if ($g.InvitationState) { $g.InvitationState } else { 'Unknown' }
            Invited        = Format-Date $g.Created
            'Last sign-in' = if ($signInAvailable) { Format-Date $g.LastSignIn } else { 'N/A' }
            Note           = $reason
            Status         = $status
        })
}
$rows = @($rows)
$guestWarnings = @($rows | Where-Object Status -EQ 'Warning').Count
$kpis.Add(@{
        Label = 'Guest accounts'; Value = $guests.Count
        Status = if ($guestWarnings) { 'warning' } else { 'info' }
        Hint = if ($guestWarnings) { "$guestWarnings to review" } else { 'External people with access' }
    })
$sections.Add(@{
        Title = 'Guest accounts'; Rows = $rows
        Status = if ($guestWarnings) { 'warning' } else { 'ok' }
        Description = 'External people (partners, suppliers) with access to your data. Remove the ones who no longer need it.'
        EmptyText = 'No guest account.'
    })

$subtitle = "$tenantLabel - inactivity threshold: $InactiveDays days"
$files = Export-ToolkitDashboard -Name 'security-report' -Title 'Microsoft 365 security report' -Subtitle $subtitle `
    -Kpi $kpis -Notice $notices -Section $sections -OutputDirectory $config.ReportDirectory `
    -Footer 'm365-admin-toolkit - read-only report: nothing was changed in the tenant.'
$html = $files | Where-Object Extension -EQ '.html'

Write-ToolkitLog -Message "Security report finished. Report: $($html.FullName)" @log

[pscustomobject]@{
    Tenant              = $tenantLabel
    EntraIdPremium      = $hasPremium
    AccountsWithoutMfa  = if ($null -ne $mfa) { @($members | Where-Object { -not $mfa[$_.UserPrincipalName] }).Count } else { $null }
    InactiveAccounts    = if ($signInAvailable) { @($members | Where-Object { if ($_.LastSignIn) { [datetime] $_.LastSignIn -lt $threshold } else { $_.Created -and [datetime] $_.Created -lt $threshold } }).Count } else { $null }
    GlobalAdmins        = if ($null -ne $admins) { $admins.Count } else { $null }
    Guests              = $guests.Count
    Notices             = @($notices | ForEach-Object { $_.Text })
    Report              = $html.FullName
}
