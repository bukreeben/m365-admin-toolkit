# Shared by the script tests: stubs for Microsoft Graph and Exchange Online
# cmdlets (not installed in CI) so Pester can mock them, and a test config.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Stubs only exist to be mocked')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingPlainTextForPassword', '', Justification = 'Mirrors the New-MgUser signature (PasswordProfile is a hashtable)')]
param()

$stubs = @{
    'Get-MgSubscribedSku'        = { param([switch] $All) }
    'Get-MgUser'                 = { param([switch] $All, $Filter, $UserId, $Property) }
    'Get-MgReportAuthenticationMethodUserRegistrationDetail' = { param([switch] $All) }
    'Get-MgDirectoryRole'        = { param($Filter) }
    'Get-MgDirectoryRoleMember'  = { param($DirectoryRoleId, [switch] $All) }
    'New-MgUser'                 = { param([switch] $AccountEnabled, $DisplayName, $GivenName, $Surname, $UserPrincipalName, $MailNickname, $UsageLocation, $Department, $JobTitle, $PasswordProfile) }
    'Update-MgUser'              = { param($UserId, [switch] $AccountEnabled) }
    'Set-MgUserLicense'          = { param($UserId, $AddLicenses, $RemoveLicenses) }
    'Get-MgUserLicenseDetail'    = { param($UserId) }
    'Revoke-MgUserSignInSession' = { param($UserId) }
    'Get-MgGroup'                = { param($Filter) }
    'New-MgGroupMember'          = { param($GroupId, $DirectoryObjectId) }
    'Connect-ExchangeOnline'     = { param($AppId, $CertificateThumbprint, $Organization, [switch] $ShowBanner) }
    'Get-EXOMailbox'             = { param($Identity, $Properties) }
    'Set-Mailbox'                = { param($Identity, $Type) }
}

foreach ($name in $stubs.Keys) {
    if (-not (Get-Command -Name $name -ErrorAction SilentlyContinue)) {
        Set-Item -Path "Function:\global:$name" -Value $stubs[$name]
    }
}

function Write-TestToolkitConfig {
    <#
    .SYNOPSIS
        Writes a valid configuration file whose logs and reports go to $Root.
    #>
    param(
        [Parameter(Mandatory)] [string] $Root,
        # Extra psd1 lines, for example "LicensePrices = @{ SPB = 100 }".
        [string] $Extra = ''
    )

    $path = Join-Path -Path $Root -ChildPath 'config.psd1'
    $content = @"
@{
    TenantId              = '11111111-2222-3333-4444-555555555555'
    ClientId              = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'
    CertificateThumbprint = '0123456789ABCDEF0123456789ABCDEF01234567'
    ExchangeOrganization  = 'contoso.onmicrosoft.com'
    LogDirectory          = '$(Join-Path -Path $Root -ChildPath 'logs')'
    ReportDirectory       = '$(Join-Path -Path $Root -ChildPath 'reports')'
    $Extra
}
"@
    Set-Content -Path $path -Value $content -Encoding utf8
    return $path
}
