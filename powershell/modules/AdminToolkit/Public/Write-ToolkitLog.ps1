function Write-ToolkitLog {
    <#
    .SYNOPSIS
        Writes a timestamped line to the toolkit's daily log file.

    .DESCRIPTION
        Appends "<ISO 8601 timestamp> [LEVEL] message" to logs/toolkit-YYYYMMDD.log.
        Lines written during a -WhatIf run are tagged [SIMULATION] so a dry run
        can never be mistaken for a real change when reading the log later.
        WARN lines are also shown as warnings; other lines go to the information
        stream (visible with -InformationAction Continue).

    .PARAMETER Message
        Text to log.

    .PARAMETER Level
        INFO (default), WARN or ERROR.

    .PARAMETER Simulation
        Tags the line [SIMULATION]. Scripts pass $WhatIfPreference here.

    .PARAMETER LogDirectory
        Folder for the log files. Default: <repository>/logs.

    .EXAMPLE
        Write-ToolkitLog -Message 'Licence removed from jdoe@contoso.example' -Simulation:$WhatIfPreference
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [Parameter(Mandatory, Position = 0)]
        [ValidateNotNullOrEmpty()]
        [string] $Message,

        [Parameter()]
        [ValidateSet('INFO', 'WARN', 'ERROR')]
        [string] $Level = 'INFO',

        [Parameter()]
        [switch] $Simulation,

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string] $LogDirectory = (Join-Path -Path (Get-ToolkitRoot) -ChildPath 'logs')
    )

    if (-not (Test-Path -Path $LogDirectory -PathType Container)) {
        $null = New-Item -Path $LogDirectory -ItemType Directory -Force -WhatIf:$false
    }

    $now = [DateTimeOffset]::Now
    $tag = if ($Simulation) { ' [SIMULATION]' } else { '' }
    $line = '{0} [{1}]{2} {3}' -f $now.ToString('yyyy-MM-ddTHH:mm:ss.fffzzz'), $Level, $tag, $Message
    $file = Join-Path -Path $LogDirectory -ChildPath ('toolkit-{0}.log' -f $now.ToString('yyyyMMdd'))

    Add-Content -Path $file -Value $line -Encoding utf8 -WhatIf:$false

    if ($Level -eq 'WARN') {
        Write-Warning -Message $Message
    }
    else {
        Write-Information -MessageData $line -Tags 'AdminToolkit', $Level
    }
}
