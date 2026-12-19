function Connect-AdminToolkit {
    <#
    .SYNOPSIS
        Connects to Microsoft Graph as the toolkit's app registration, with a certificate.

    .DESCRIPTION
        App-only authentication: the tenant ID, client ID and certificate
        thumbprint come from the configuration file, never from a password or
        a client secret. Requires the Microsoft.Graph.Authentication module.
        After connecting, the function checks that the session really is
        app-only and bound to the expected tenant.

    .PARAMETER Config
        Object returned by Get-ToolkitConfig. Default: Get-ToolkitConfig with its default path.

    .EXAMPLE
        Connect-AdminToolkit

    .EXAMPLE
        Get-ToolkitConfig -Path ./config/tenant-test.psd1 | Connect-AdminToolkit
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(ValueFromPipeline)]
        [ValidateNotNull()]
        [pscustomobject] $Config
    )

    process {
        if (-not $Config) {
            $Config = Get-ToolkitConfig
        }

        if (-not (Get-Command -Name 'Connect-MgGraph' -ErrorAction SilentlyContinue)) {
            throw 'Microsoft Graph PowerShell is not installed. Run: Install-Module Microsoft.Graph.Authentication -Scope CurrentUser'
        }

        $connectParams = @{
            TenantId              = $Config.TenantId
            ClientId              = $Config.ClientId
            CertificateThumbprint = $Config.CertificateThumbprint
            NoWelcome             = $true
            ErrorAction           = 'Stop'
        }

        try {
            Connect-MgGraph @connectParams
        }
        catch {
            Write-ToolkitLog -Message "Graph connection failed for tenant $($Config.TenantId): $($_.Exception.Message)" -Level ERROR -LogDirectory $Config.LogDirectory
            throw
        }

        $context = Get-MgContext
        if (-not $context -or $context.AuthType -ne 'AppOnly') {
            throw 'Connected, but not with app-only authentication. Check the app registration and the certificate.'
        }
        if ($context.TenantId -ne $Config.TenantId) {
            throw "Connected to tenant $($context.TenantId) instead of the configured tenant $($Config.TenantId)."
        }

        Write-ToolkitLog -Message "Connected to Microsoft Graph as app $($Config.ClientId) on tenant $($Config.TenantId)." -LogDirectory $Config.LogDirectory

        [pscustomobject]@{
            TenantId = $context.TenantId
            ClientId = $context.ClientId
            AppName  = $context.AppName
            AuthType = $context.AuthType
        }
    }
}
