function Connect-AdminToolkitExchange {
    <#
    .SYNOPSIS
        Connects to Exchange Online with the toolkit's app registration and certificate.

    .DESCRIPTION
        Needed only for mailbox operations (for example converting a leaver's
        mailbox to a shared mailbox). Uses the same app registration and
        certificate as Microsoft Graph, plus the ExchangeOrganization value of the
        configuration (the tenant's .onmicrosoft.com domain). Requires the
        ExchangeOnlineManagement module.

    .PARAMETER Config
        Object returned by Get-ToolkitConfig. Default: Get-ToolkitConfig with its default path.

    .EXAMPLE
        Connect-AdminToolkitExchange
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [Parameter(ValueFromPipeline)]
        [ValidateNotNull()]
        [pscustomobject] $Config
    )

    process {
        if (-not $Config) {
            $Config = Get-ToolkitConfig
        }

        if (-not $Config.ExchangeOrganization) {
            throw 'ExchangeOrganization is not set in the configuration (for example contoso.onmicrosoft.com).'
        }

        if (-not (Get-Command -Name 'Connect-ExchangeOnline' -ErrorAction SilentlyContinue)) {
            throw 'Exchange Online PowerShell is not installed. Run: Install-Module ExchangeOnlineManagement -Scope CurrentUser'
        }

        try {
            Connect-ExchangeOnline -AppId $Config.ClientId -CertificateThumbprint $Config.CertificateThumbprint `
                -Organization $Config.ExchangeOrganization -ShowBanner:$false -ErrorAction Stop
        }
        catch {
            Write-ToolkitLog -Message "Exchange Online connection failed for $($Config.ExchangeOrganization): $($_.Exception.Message)" -Level ERROR -LogDirectory $Config.LogDirectory
            throw
        }

        Write-ToolkitLog -Message "Connected to Exchange Online for $($Config.ExchangeOrganization)." -LogDirectory $Config.LogDirectory
    }
}
