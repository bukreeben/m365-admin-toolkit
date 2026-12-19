@{
    RootModule           = 'AdminToolkit.psm1'
    ModuleVersion        = '0.3.0'
    GUID                 = '6b1f3c1e-4d2a-4f8e-9c55-2a7d0e8b9f41'
    Author               = 'Boukari NIKIEMA'
    Copyright            = '(c) 2026 Boukari NIKIEMA. MIT License.'
    Description          = 'Shared helpers for the m365-admin-toolkit scripts: certificate-based Microsoft Graph and Exchange Online connections, timestamped logging, CSV/HTML export, user name and temporary password generation.'
    PowerShellVersion    = '7.2'
    CompatiblePSEditions = @('Core')
    FunctionsToExport    = @(
        'Connect-AdminToolkit'
        'Connect-AdminToolkitExchange'
        'Export-ToolkitDashboard'
        'Export-ToolkitReport'
        'Get-ToolkitConfig'
        'Get-ToolkitRandomPassword'
        'Get-ToolkitSkuDisplayName'
        'Get-ToolkitUserPrincipalName'
        'Write-ToolkitLog'
    )
    CmdletsToExport      = @()
    VariablesToExport    = @()
    AliasesToExport      = @()
    PrivateData          = @{
        PSData = @{
            Tags       = @('Microsoft365', 'MicrosoftGraph', 'Administration')
            LicenseUri = 'https://github.com/bukreeben/m365-admin-toolkit/blob/main/LICENSE'
            ProjectUri = 'https://github.com/bukreeben/m365-admin-toolkit'
        }
    }
}
