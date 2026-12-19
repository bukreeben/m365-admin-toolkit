function Get-ToolkitConfig {
    <#
    .SYNOPSIS
        Reads and validates the toolkit configuration file.

    .DESCRIPTION
        Loads a PowerShell data file (.psd1) holding the tenant ID, the app
        registration (client) ID and the certificate thumbprint used to connect
        to Microsoft Graph. Every problem found is reported at once, in a single
        error, so the file can be fixed in one go.

    .PARAMETER Path
        Path to the configuration file. Default: powershell/config/config.psd1.

    .EXAMPLE
        $config = Get-ToolkitConfig
        Loads powershell/config/config.psd1 and returns a validated object.

    .EXAMPLE
        Get-ToolkitConfig -Path ./config/tenant-test.psd1
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string] $Path = (Join-Path -Path (Get-ToolkitRoot) -ChildPath 'powershell/config/config.psd1')
    )

    if (-not (Test-Path -Path $Path -PathType Leaf)) {
        throw "Configuration file not found: '$Path'. Copy powershell/config/config.example.psd1 to config.psd1 and fill in your values."
    }

    try {
        $data = Import-PowerShellDataFile -Path $Path -ErrorAction Stop
    }
    catch {
        throw "Configuration file '$Path' is not a valid PowerShell data file: $($_.Exception.Message)"
    }

    $guidPattern = '^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$'
    $rules = [ordered]@{
        TenantId              = @{ Pattern = $guidPattern; Hint = 'a GUID (Directory ID)' }
        ClientId              = @{ Pattern = $guidPattern; Hint = 'a GUID (Application ID)' }
        CertificateThumbprint = @{ Pattern = '^[0-9a-fA-F]{40}$'; Hint = '40 hexadecimal characters' }
    }

    $problems = [System.Collections.Generic.List[string]]::new()
    foreach ($key in $rules.Keys) {
        $value = $data[$key]
        if ([string]::IsNullOrWhiteSpace([string] $value)) {
            $problems.Add("$key is missing")
        }
        elseif ([string] $value -notmatch $rules[$key].Pattern) {
            $problems.Add("$key must be $($rules[$key].Hint)")
        }
    }

    $exchangeOrganization = [string] $data['ExchangeOrganization']
    if ($exchangeOrganization -and $exchangeOrganization -notmatch '^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$') {
        $problems.Add('ExchangeOrganization must be a domain such as contoso.onmicrosoft.com')
    }

    # Optional monthly price per licence, used to estimate the cost of wasted licences.
    $prices = $data['LicensePrices']
    $currency = ([string] $data['Currency']).Trim().ToUpperInvariant()
    $licensePrices = $null
    if ($null -ne $prices) {
        if ($prices -isnot [System.Collections.IDictionary]) {
            $problems.Add("LicensePrices must be a table such as @{ 'SPB' = 14400 }")
        }
        else {
            $licensePrices = @{}
            foreach ($sku in $prices.Keys) {
                $price = $prices[$sku] -as [decimal]
                if ($null -eq $price -or $price -lt 0) {
                    $problems.Add("LicensePrices['$sku'] must be a positive number")
                }
                else {
                    $licensePrices[[string] $sku] = $price
                }
            }
            if (-not $currency) {
                $problems.Add('Currency is required when LicensePrices is set (for example XOF or EUR)')
            }
        }
    }
    if ($currency -and $currency -notmatch '^[A-Z]{3}$') {
        $problems.Add('Currency must be a three-letter ISO code such as XOF or EUR')
    }

    if ($problems.Count) {
        throw "Invalid configuration in '$Path': $($problems -join '; ')."
    }

    $root = Get-ToolkitRoot
    [pscustomobject]@{
        TenantId              = [string] $data['TenantId']
        ClientId              = [string] $data['ClientId']
        CertificateThumbprint = ([string] $data['CertificateThumbprint']).ToUpperInvariant()
        ExchangeOrganization  = if ($exchangeOrganization) { $exchangeOrganization } else { $null }
        LicensePrices         = $licensePrices
        Currency              = if ($currency) { $currency } else { $null }
        LogDirectory          = if ($data['LogDirectory']) { [string] $data['LogDirectory'] } else { Join-Path -Path $root -ChildPath 'logs' }
        ReportDirectory       = if ($data['ReportDirectory']) { [string] $data['ReportDirectory'] } else { Join-Path -Path $root -ChildPath 'reports' }
        Path                  = (Resolve-Path -Path $Path).Path
    }
}
