<#
.SYNOPSIS
    Creates Microsoft 365 accounts for new employees from a CSV file.

.DESCRIPTION
    For each row of the CSV: builds the address (firstname.lastname@domain),
    skips people who already have an account, creates the user with a strong
    temporary password that must be changed at first sign-in, assigns the
    licence (after checking that one is still free) and adds the user to the
    listed groups. Ends with a CSV + HTML summary in the reports folder.

    SIMULATION BY DEFAULT: without -Apply nothing is changed in the tenant.
    The script still connects and reads (existing accounts, licences, groups),
    so the dry run shows exactly what -Apply would do. With -Apply, every change
    asks for confirmation unless -Confirm:$false is added.

    Temporary passwords are shown once on screen at the end of an -Apply run.
    They are never written to the summary, the logs or the pipeline output.

    Expected CSV columns: FirstName, LastName, Department, JobTitle,
    UsageLocation (two-letter country code), License (SKU part number such as
    O365_BUSINESS_PREMIUM), Groups (group names separated by ';').

.PARAMETER CsvPath
    CSV file of the people to create. See samples/users.example.csv.

.PARAMETER Domain
    Verified domain used for the new addresses, for example contoso.example.

.PARAMETER Apply
    Really makes the changes. Without it the script only simulates.

.PARAMETER ConfigPath
    Configuration file. Default: powershell/config/config.psd1.

.EXAMPLE
    ./New-EmployeeOnboarding.ps1 -CsvPath ../../samples/users.example.csv -Domain contoso.example
    Dry run: shows what would be created, changes nothing.

.EXAMPLE
    ./New-EmployeeOnboarding.ps1 -CsvPath ./arrivals-january.csv -Domain contoso.example -Apply
    Creates the accounts, asking for confirmation before each change.
#>
#Requires -Version 7.2
# (#Requires must come after the help block, otherwise Get-Help ignores the help.)

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Temporary passwords go to the screen only, never to a stream that could be redirected to a file.')]
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
param(
    [Parameter(Mandatory)]
    [ValidateScript({ Test-Path -Path $_ -PathType Leaf })]
    [string] $CsvPath,

    [Parameter(Mandatory)]
    [ValidatePattern('^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$')]
    [string] $Domain,

    [Parameter()]
    [switch] $Apply,

    [Parameter()]
    [string] $ConfigPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '../modules/AdminToolkit/AdminToolkit.psd1')

if (-not $Apply) {
    $WhatIfPreference = $true
}
$simulation = [bool] $WhatIfPreference

$config = if ($ConfigPath) { Get-ToolkitConfig -Path $ConfigPath } else { Get-ToolkitConfig }
$log = @{ LogDirectory = $config.LogDirectory; Simulation = $simulation }

$people = @(Import-Csv -Path $CsvPath -Encoding utf8)
$required = 'FirstName', 'LastName', 'Department', 'JobTitle', 'UsageLocation', 'License', 'Groups'
$columns = if ($people.Count) { @($people[0].PSObject.Properties.Name) } else { @() }
$missing = @($required | Where-Object { $_ -notin $columns })
if ($missing.Count) {
    throw "The CSV file '$CsvPath' lacks these columns: $($missing -join ', ')."
}

Write-ToolkitLog -Message "Onboarding started for $($people.Count) person(s) from $CsvPath." @log
$null = Connect-AdminToolkit -Config $config

# Licence stock, read once. Units reserved in this run are subtracted as we go.
$skus = @{}
foreach ($sku in @(Get-MgSubscribedSku -All)) {
    $skus[$sku.SkuPartNumber] = [pscustomobject]@{
        SkuId     = $sku.SkuId
        Available = [int] $sku.PrepaidUnits.Enabled - [int] $sku.ConsumedUnits
    }
}
$groupCache = @{}

$results = [System.Collections.Generic.List[object]]::new()
$passwords = [System.Collections.Generic.List[object]]::new()

foreach ($person in $people) {
    $notes = [System.Collections.Generic.List[string]]::new()
    $upn = $null
    $status = 'Failed'

    try {
        foreach ($field in 'FirstName', 'LastName', 'UsageLocation') {
            if ([string]::IsNullOrWhiteSpace($person.$field)) {
                throw "$field is empty."
            }
        }

        $upn = Get-ToolkitUserPrincipalName -FirstName $person.FirstName -LastName $person.LastName -Domain $Domain
        $displayName = '{0} {1}' -f $person.FirstName.Trim(), $person.LastName.Trim()

        if (Get-MgUser -Filter "userPrincipalName eq '$upn'" -ErrorAction SilentlyContinue) {
            $status = 'Skipped'
            $notes.Add('Account already exists')
            Write-ToolkitLog -Message "$upn already exists: skipped." -Level WARN @log
            continue
        }

        # Licence: check before creating anything.
        $licence = $null
        $licenceName = ([string] $person.License).Trim()
        if ($licenceName) {
            if (-not $skus.ContainsKey($licenceName)) {
                $notes.Add("Licence $licenceName not found in the tenant")
                Write-ToolkitLog -Message "$upn : licence $licenceName is not subscribed; user created without it." -Level WARN @log
            }
            elseif ($skus[$licenceName].Available -le 0) {
                $notes.Add("No $licenceName licence left")
                Write-ToolkitLog -Message "$upn : no $licenceName licence left; user created without it." -Level WARN @log
            }
            else {
                $licence = $skus[$licenceName]
            }
        }

        $mailNickname = $upn.Split('@')[0]
        $user = $null
        if ($PSCmdlet.ShouldProcess($upn, "Create user '$displayName'")) {
            $password = Get-ToolkitRandomPassword
            $user = New-MgUser -AccountEnabled -DisplayName $displayName -GivenName $person.FirstName.Trim() `
                -Surname $person.LastName.Trim() -UserPrincipalName $upn -MailNickname $mailNickname `
                -UsageLocation $person.UsageLocation.Trim().ToUpperInvariant() -Department $person.Department `
                -JobTitle $person.JobTitle -PasswordProfile @{ Password = $password; ForceChangePasswordNextSignIn = $true }
            $passwords.Add([pscustomobject]@{ UserPrincipalName = $upn; TemporaryPassword = $password })
        }
        Write-ToolkitLog -Message "$upn : user created ($displayName, $($person.Department))." @log

        if ($licence) {
            if ($PSCmdlet.ShouldProcess($upn, "Assign licence $licenceName")) {
                $null = Set-MgUserLicense -UserId $user.Id -AddLicenses @(@{ SkuId = $licence.SkuId }) -RemoveLicenses @()
            }
            $licence.Available--
            Write-ToolkitLog -Message "$upn : licence $licenceName assigned." @log
        }

        $groupNames = @(([string] $person.Groups) -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        foreach ($groupName in $groupNames) {
            if (-not $groupCache.ContainsKey($groupName)) {
                $safeName = $groupName.Replace("'", "''")
                $groupCache[$groupName] = @(Get-MgGroup -Filter "displayName eq '$safeName'")
            }
            $found = $groupCache[$groupName]
            if ($found.Count -ne 1) {
                $problem = if ($found.Count) { 'several groups have this name' } else { 'group not found' }
                $notes.Add("Group '$groupName': $problem")
                Write-ToolkitLog -Message "$upn : group '$groupName' skipped ($problem)." -Level WARN @log
                continue
            }
            if ($PSCmdlet.ShouldProcess($upn, "Add to group '$groupName'")) {
                New-MgGroupMember -GroupId $found[0].Id -DirectoryObjectId $user.Id
            }
            Write-ToolkitLog -Message "$upn : added to group '$groupName'." @log
        }

        $status = if ($simulation) { 'Simulated' } else { 'Created' }
    }
    catch {
        $status = 'Failed'
        $notes.Add($_.Exception.Message)
        Write-ToolkitLog -Message "$(if ($upn) { $upn } else { "$($person.FirstName) $($person.LastName)" }) : $($_.Exception.Message)" -Level ERROR @log
    }
    finally {
        $results.Add([pscustomobject]@{
                UserPrincipalName = $upn
                DisplayName       = ('{0} {1}' -f $person.FirstName, $person.LastName)
                Department        = $person.Department
                License           = $person.License
                Groups            = $person.Groups
                Status            = $status
                Notes             = $notes -join '; '
            })
    }
}

$summary = [ordered]@{ Mode = if ($simulation) { 'Simulation' } else { 'Applied' } }
foreach ($state in 'Created', 'Simulated', 'Skipped', 'Failed') {
    $summary[$state] = @($results | Where-Object Status -EQ $state).Count
}
$title = 'Employee onboarding' + $(if ($simulation) { ' (simulation)' } else { '' })
$reports = $results | Export-ToolkitReport -Name 'onboarding' -Title $title -Summary $summary -OutputDirectory $config.ReportDirectory
Write-ToolkitLog -Message ("Onboarding finished: {0}. Report: {1}" -f (($summary.GetEnumerator() | ForEach-Object { "$($_.Key) $($_.Value)" }) -join ', '), ($reports.FullName -join ', ')) @log

if ($passwords.Count) {
    Write-Host ''
    Write-Host 'Temporary passwords (shown once, change required at first sign-in; hand them over in person):' -ForegroundColor Yellow
    $passwords | Format-Table -AutoSize | Out-String | Write-Host
}

$results
