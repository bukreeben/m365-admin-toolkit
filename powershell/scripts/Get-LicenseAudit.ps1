<#
.SYNOPSIS
    Audits Microsoft 365 licences: purchased vs assigned, licences held by disabled accounts, estimated waste.

.DESCRIPTION
    READ-ONLY: this script never changes the tenant.

    It lists every licence product with the units purchased, assigned and
    unassigned, then the disabled accounts that still hold a licence (people
    who left but whose licence is still paid for). If monthly prices are set in
    the configuration (LicensePrices + Currency), it estimates the monthly and
    yearly cost of the waste: unassigned licences plus licences held by disabled
    accounts. Free and trial products (10,000 units or more, such as
    Power Automate Free) are shown for information but left out of the totals.

    Output: a one-page HTML dashboard and one CSV per table in the reports
    folder, plus a summary object.

    Use -Demo to run it without any tenant, on the fictitious data of
    samples/demo-tenant.json.

.PARAMETER Demo
    Uses the fictitious tenant of samples/demo-tenant.json instead of Microsoft Graph.

.PARAMETER DemoDataPath
    Other demo data file. Default: samples/demo-tenant.json.

.PARAMETER ConfigPath
    Configuration file. Default: powershell/config/config.psd1 (optional with -Demo).

.EXAMPLE
    ./Get-LicenseAudit.ps1 -Demo
    Builds the report from the fictitious demo tenant: no account needed.

.EXAMPLE
    ./Get-LicenseAudit.ps1
    Audits the tenant of the configuration file and writes the report to reports/.
#>
#Requires -Version 7.2
# (#Requires must come after the help block, otherwise Get-Help ignores the help.)

[CmdletBinding()]
param(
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

function Format-Money {
    param([decimal] $Amount, [string] $Currency)
    $format = if ($Amount -eq [math]::Truncate($Amount)) { '{0:N0} {1}' } else { '{0:N2} {1}' }
    return [string]::Format([cultureinfo]::InvariantCulture, $format, $Amount, $Currency)
}

# --- Configuration -----------------------------------------------------------
$root = [System.IO.Path]::GetFullPath((Join-Path -Path $PSScriptRoot -ChildPath '../..'))
$defaultConfig = Join-Path -Path $root -ChildPath 'powershell/config/config.psd1'
$config = if ($ConfigPath) {
    Get-ToolkitConfig -Path $ConfigPath
}
elseif ($Demo -and -not (Test-Path -Path $defaultConfig)) {
    [pscustomobject]@{
        LicensePrices   = $null
        Currency        = $null
        LogDirectory    = Join-Path -Path $root -ChildPath 'logs'
        ReportDirectory = Join-Path -Path $root -ChildPath 'reports'
    }
}
else {
    Get-ToolkitConfig
}
$log = @{ LogDirectory = $config.LogDirectory }
$notices = [System.Collections.Generic.List[object]]::new()

# --- Data: one shape, whether it comes from Graph or from the demo file -------
if ($Demo) {
    $data = Get-Content -Path $DemoDataPath -Raw -Encoding utf8 | ConvertFrom-Json -AsHashtable
    $tenantLabel = $data.tenant
    $skus = foreach ($s in $data.skus) {
        [pscustomobject]@{ SkuId = $s.skuId; SkuPartNumber = $s.skuPartNumber; Enabled = [int] $s.enabled; Consumed = [int] $s.consumed }
    }
    $disabled = foreach ($u in $data.users | Where-Object { -not $_.accountEnabled -and $_.skus.Count }) {
        [pscustomobject]@{ DisplayName = $u.displayName; UserPrincipalName = $u.userPrincipalName; SkuPartNumbers = @($u.skus) }
    }
    $prices = if ($config.LicensePrices) { $config.LicensePrices } else { $data.licensePrices }
    $currency = if ($config.Currency) { $config.Currency } else { $data.currency }
    $notices.Add(@{ Status = 'info'; Text = 'Demo data: fictitious tenant and prices (samples/demo-tenant.json).' })
}
else {
    $session = Connect-AdminToolkit -Config $config
    $tenantLabel = "Tenant $($session.TenantId)"
    $skus = foreach ($s in @(Get-MgSubscribedSku -All)) {
        [pscustomobject]@{ SkuId = [string] $s.SkuId; SkuPartNumber = $s.SkuPartNumber; Enabled = [int] $s.PrepaidUnits.Enabled; Consumed = [int] $s.ConsumedUnits }
    }
    $partById = @{}
    foreach ($s in $skus) { $partById[$s.SkuId] = $s.SkuPartNumber }
    $disabledUsers = @(Get-MgUser -All -Filter 'accountEnabled eq false' -Property 'Id,DisplayName,UserPrincipalName,AccountEnabled,AssignedLicenses')
    $disabled = foreach ($u in $disabledUsers | Where-Object { @($_.AssignedLicenses).Count }) {
        [pscustomobject]@{
            DisplayName       = $u.DisplayName
            UserPrincipalName = $u.UserPrincipalName
            SkuPartNumbers    = @($u.AssignedLicenses | ForEach-Object { $id = [string] $_.SkuId; if ($partById.ContainsKey($id)) { $partById[$id] } else { $id } })
        }
    }
    $prices = $config.LicensePrices
    $currency = $config.Currency
}
$skus = @($skus)
$disabled = @($disabled)
$hasPrices = [bool] ($prices -and $prices.Count)

Write-ToolkitLog -Message "Licence audit of $tenantLabel started ($($skus.Count) product(s))." @log

# --- Licences by product ------------------------------------------------------
$freeProducts = [System.Collections.Generic.List[string]]::new()
$unpriced = [System.Collections.Generic.HashSet[string]]::new()
$purchased = 0; $assigned = 0; $unassigned = 0; $wasteUnassigned = [decimal] 0

$productRows = foreach ($s in $skus | Sort-Object -Property SkuPartNumber) {
    $isFree = $s.Enabled -ge 10000
    $free = [math]::Max($s.Enabled - $s.Consumed, 0)
    $price = if ($hasPrices -and $prices.Contains($s.SkuPartNumber)) { [decimal] $prices[$s.SkuPartNumber] } else { $null }

    $status = if ($isFree) { 'Info' } elseif ($s.Consumed -gt $s.Enabled) { 'Critical' } elseif ($free -gt 0) { 'Warning' } else { 'OK' }
    if ($isFree) {
        $freeProducts.Add((Get-ToolkitSkuDisplayName -SkuPartNumber $s.SkuPartNumber))
    }
    else {
        $purchased += $s.Enabled; $assigned += $s.Consumed; $unassigned += $free
        if ($free -gt 0) {
            if ($null -ne $price) { $wasteUnassigned += $free * $price } elseif ($hasPrices) { $null = $unpriced.Add($s.SkuPartNumber) }
        }
    }

    $row = [ordered]@{
        Product    = Get-ToolkitSkuDisplayName -SkuPartNumber $s.SkuPartNumber
        SKU        = $s.SkuPartNumber
        Purchased  = $s.Enabled
        Assigned   = $s.Consumed
        Unassigned = if ($isFree) { '-' } else { $free }
    }
    if ($hasPrices) {
        $row['Price / month'] = if ($isFree) { 'free' } elseif ($null -ne $price) { Format-Money $price $currency } else { 'not set' }
        $row['Unassigned / month'] = if ($null -ne $price -and -not $isFree) { Format-Money ($free * $price) $currency } else { '' }
    }
    $row['Status'] = $status
    [pscustomobject]$row
}

# --- Disabled accounts still holding a licence -------------------------------
$wasteDisabled = [decimal] 0
$disabledRows = foreach ($u in $disabled | Sort-Object -Property DisplayName) {
    $row = [ordered]@{
        Name     = $u.DisplayName
        Account  = $u.UserPrincipalName
        Licences = ($u.SkuPartNumbers | ForEach-Object { Get-ToolkitSkuDisplayName -SkuPartNumber $_ }) -join ', '
    }
    if ($hasPrices) {
        $cost = [decimal] 0
        foreach ($part in $u.SkuPartNumbers) {
            if ($prices.Contains($part)) { $cost += [decimal] $prices[$part] } else { $null = $unpriced.Add($part) }
        }
        $wasteDisabled += $cost
        $row['Cost / month'] = Format-Money $cost $currency
    }
    $row['Status'] = 'Critical'
    [pscustomobject]$row
}
$productRows = @($productRows)
$disabledRows = @($disabledRows)

# --- Key figures --------------------------------------------------------------
$kpis = [System.Collections.Generic.List[object]]::new()
$kpis.Add(@{ Label = 'Paid licences'; Value = $purchased; Status = 'info'; Hint = "$assigned assigned" })
$kpis.Add(@{
        Label = 'Unassigned licences'; Value = $unassigned
        Status = if ($unassigned) { 'warning' } else { 'ok' }
        Hint = 'Paid for, used by nobody'
    })
$kpis.Add(@{
        Label = 'Disabled accounts still licensed'; Value = $disabledRows.Count
        Status = if ($disabledRows.Count) { 'critical' } else { 'ok' }
        Hint = 'Licences to reclaim'
    })
$waste = $wasteUnassigned + $wasteDisabled
if ($hasPrices) {
    $kpis.Add(@{
            Label = 'Estimated waste per month'; Value = Format-Money $waste $currency
            Status = if ($waste -gt 0) { 'critical' } else { 'ok' }
            Hint = "About $(Format-Money ($waste * 12) $currency) per year"
        })
}
else {
    $kpis.Add(@{ Label = 'Estimated waste per month'; Value = 'N/A'; Status = 'na'; Hint = 'Set LicensePrices and Currency in the config to estimate it' })
}

if ($unpriced.Count) {
    $notices.Add(@{ Status = 'info'; Text = "No price set for $((@($unpriced) | Sort-Object) -join ', '): left out of the cost estimate." })
}
if ($freeProducts.Count) {
    $notices.Add(@{ Status = 'info'; Text = "Free or trial products left out of the totals: $($freeProducts -join ', ')." })
}

$worst = {
    param($rows)
    $s = @($rows | Select-Object -ExpandProperty Status)
    if ('Critical' -in $s) { 'critical' } elseif ('Warning' -in $s) { 'warning' } else { 'ok' }
}

$sections = @(
    @{
        Title       = 'Licences by product'
        Description = 'Units purchased and assigned per product. Warning: licences paid for but assigned to nobody.'
        Status      = & $worst $productRows
        Rows        = $productRows
        EmptyText   = 'No licence found in this tenant.'
    }
    @{
        Title       = 'Disabled accounts still holding a licence'
        Description = 'Usually former employees: remove the licence (after converting the mailbox if needed) to stop paying for it.'
        Status      = if ($disabledRows.Count) { 'critical' } else { 'ok' }
        Rows        = $disabledRows
        EmptyText   = 'No disabled account holds a licence.'
    }
)

$files = Export-ToolkitDashboard -Name 'license-audit' -Title 'Microsoft 365 licence audit' -Subtitle $tenantLabel `
    -Kpi $kpis -Notice $notices -Section $sections -OutputDirectory $config.ReportDirectory `
    -Footer 'm365-admin-toolkit - read-only report: nothing was changed in the tenant.'
$html = $files | Where-Object Extension -EQ '.html'

Write-ToolkitLog -Message "Licence audit finished: $purchased paid, $unassigned unassigned, $($disabledRows.Count) disabled account(s) licensed. Report: $($html.FullName)" @log

[pscustomobject]@{
    Tenant                    = $tenantLabel
    PaidLicences              = $purchased
    AssignedLicences          = $assigned
    UnassignedLicences        = $unassigned
    DisabledAccountsLicensed  = $disabledRows.Count
    EstimatedMonthlyWaste     = if ($hasPrices) { $waste } else { $null }
    Currency                  = if ($hasPrices) { $currency } else { $null }
    Report                    = $html.FullName
}
