function Get-ToolkitSkuDisplayName {
    <#
    .SYNOPSIS
        Turns a licence SKU part number (O365_BUSINESS_PREMIUM) into its commercial name.

    .DESCRIPTION
        Covers the licences most often seen in small and medium businesses.
        Unknown SKUs are returned unchanged, so a report never loses information.

    .PARAMETER SkuPartNumber
        SKU part number as returned by Get-MgSubscribedSku.

    .EXAMPLE
        Get-ToolkitSkuDisplayName -SkuPartNumber SPB
        Returns 'Microsoft 365 Business Premium'.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [AllowEmptyString()]
        [string] $SkuPartNumber
    )

    begin {
        $names = @{
            'O365_BUSINESS_ESSENTIALS' = 'Microsoft 365 Business Basic'
            'O365_BUSINESS_PREMIUM'    = 'Microsoft 365 Business Standard'
            'SPB'                      = 'Microsoft 365 Business Premium'
            'O365_BUSINESS'            = 'Microsoft 365 Apps for business'
            'OFFICESUBSCRIPTION'       = 'Microsoft 365 Apps for enterprise'
            'STANDARDPACK'             = 'Office 365 E1'
            'ENTERPRISEPACK'           = 'Office 365 E3'
            'ENTERPRISEPREMIUM'        = 'Office 365 E5'
            'SPE_E3'                   = 'Microsoft 365 E3'
            'SPE_E5'                   = 'Microsoft 365 E5'
            'SPE_F1'                   = 'Microsoft 365 F3'
            'EXCHANGESTANDARD'         = 'Exchange Online (Plan 1)'
            'EXCHANGEENTERPRISE'       = 'Exchange Online (Plan 2)'
            'AAD_PREMIUM'              = 'Microsoft Entra ID P1'
            'AAD_PREMIUM_P2'           = 'Microsoft Entra ID P2'
            'EMS'                      = 'Enterprise Mobility + Security E3'
            'POWER_BI_PRO'             = 'Power BI Pro'
            'POWER_BI_STANDARD'        = 'Power BI (free)'
            'FLOW_FREE'                = 'Power Automate (free)'
            'PROJECTPROFESSIONAL'      = 'Project Plan 3'
            'VISIOCLIENT'              = 'Visio Plan 2'
            'TEAMS_EXPLORATORY'        = 'Microsoft Teams Exploratory'
        }
    }

    process {
        if ($names.ContainsKey($SkuPartNumber)) { $names[$SkuPartNumber] } else { $SkuPartNumber }
    }
}
