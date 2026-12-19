function Get-ToolkitRandomPassword {
    <#
    .SYNOPSIS
        Generates a strong temporary password with a cryptographic random generator.

    .DESCRIPTION
        The password always contains at least one uppercase letter, one lowercase
        letter, one digit and one symbol, avoids look-alike characters (0/O, 1/l/I)
        so it can be read over the phone, and is shuffled so the guaranteed
        characters are not always at the start. Meets the Microsoft Entra ID
        password rules.

    .PARAMETER Length
        Number of characters, 12 to 64. Default: 16.

    .EXAMPLE
        Get-ToolkitRandomPassword
        Returns a 16-character password such as 'q7Rk#vT2m@Ws9hEz'.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()]
        [ValidateRange(12, 64)]
        [int] $Length = 16
    )

    $sets = @(
        'ABCDEFGHJKLMNPQRSTUVWXYZ'
        'abcdefghijkmnopqrstuvwxyz'
        '23456789'
        '!@#$%&*?-+='
    )
    $all = -join $sets
    $rng = [System.Security.Cryptography.RandomNumberGenerator]

    $chars = [System.Collections.Generic.List[char]]::new()
    foreach ($set in $sets) {
        $chars.Add($set[$rng::GetInt32($set.Length)])
    }
    while ($chars.Count -lt $Length) {
        $chars.Add($all[$rng::GetInt32($all.Length)])
    }

    # Fisher-Yates shuffle with the same cryptographic generator.
    for ($i = $chars.Count - 1; $i -gt 0; $i--) {
        $j = $rng::GetInt32($i + 1)
        $chars[$i], $chars[$j] = $chars[$j], $chars[$i]
    }

    return -join $chars
}
