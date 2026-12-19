# Copy this file to config.psd1 (never committed) and fill in your own values.
# The app registration needs Microsoft Graph *application* permissions
# (for example User.ReadWrite.All, Group.ReadWrite.All, Directory.Read.All)
# and authenticates with a certificate: no client secret, no password.
@{
    # Directory (tenant) ID of your Microsoft Entra tenant.
    TenantId              = '00000000-0000-0000-0000-000000000000'

    # Application (client) ID of the app registration used by the toolkit.
    ClientId              = '00000000-0000-0000-0000-000000000000'

    # Thumbprint (40 hex characters) of the certificate installed in the
    # current user's certificate store and uploaded to the app registration.
    CertificateThumbprint = '0000000000000000000000000000000000000000'

    # Optional. Needed only to convert leavers' mailboxes to shared mailboxes
    # (Exchange Online). Grant the app the Exchange.ManageAsApp permission and
    # an Exchange administrator role.
    # ExchangeOrganization = 'contoso.onmicrosoft.com'

    # Optional. Monthly price of one licence, by SKU part number, to estimate the
    # cost of wasted licences in Get-LicenseAudit.ps1. Currency is then required.
    # LicensePrices        = @{ 'O365_BUSINESS_PREMIUM' = 8200; 'SPB' = 14400 }
    # Currency             = 'XOF'

    # Optional. Default: <repository>/logs and <repository>/reports
    # LogDirectory        = 'C:\AdminToolkit\logs'
    # ReportDirectory     = 'C:\AdminToolkit\reports'
}
