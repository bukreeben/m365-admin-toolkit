function Get-ToolkitUserPrincipalName {
    <#
    .SYNOPSIS
        Builds a user principal name (firstname.lastname@domain) from a person's names.

    .DESCRIPTION
        Removes accents (é -> e), lowercases, and replaces any character that is
        not a letter or a digit with a hyphen, so names such as "Aïcha Zoungrana"
        or "Jean-Marie Kaboré Ouédraogo" give valid, predictable addresses.

    .PARAMETER FirstName
        Given name.

    .PARAMETER LastName
        Surname.

    .PARAMETER Domain
        Verified domain of the tenant, for example contoso.example.

    .EXAMPLE
        Get-ToolkitUserPrincipalName -FirstName 'Aïcha' -LastName 'Zoungrana' -Domain 'contoso.example'
        Returns aicha.zoungrana@contoso.example
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $FirstName,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $LastName,

        [Parameter(Mandatory)]
        [ValidatePattern('^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$')]
        [string] $Domain
    )

    $parts = foreach ($name in $FirstName, $LastName) {
        $decomposed = $name.Normalize([System.Text.NormalizationForm]::FormD)
        $plain = -join ($decomposed.ToCharArray() | Where-Object {
                [System.Globalization.CharUnicodeInfo]::GetUnicodeCategory($_) -ne [System.Globalization.UnicodeCategory]::NonSpacingMark
            })
        $slug = ($plain.ToLowerInvariant() -replace '[^a-z0-9]+', '-').Trim('-')
        if (-not $slug) {
            throw "Cannot build an address from the name '$name'."
        }
        $slug
    }

    return '{0}.{1}@{2}' -f $parts[0], $parts[1], $Domain.ToLowerInvariant()
}
