<#
.SYNOPSIS
    Closes the Microsoft 365 access of employees who leave, without losing their mail.

.DESCRIPTION
    For each address, in this order:
      1. blocks sign-in;
      2. revokes every open session (phones, browsers, Outlook);
      3. converts the mailbox to a shared mailbox (Exchange Online), so the
         manager keeps access to the mail and no licence is needed for it;
      4. removes all licences, which can then be given to someone else.
    The order matters: removing the licence before converting the mailbox would
    start the deletion of the mailbox. If the conversion fails, the licences
    are kept and the person is marked as failed.

    SIMULATION BY DEFAULT: without -Apply nothing is changed. The script still
    connects and reads, so the dry run shows exactly what -Apply would do.
    With -Apply, every change asks for confirmation unless -Confirm:$false is added.
    Every step is written to the log; a CSV + HTML summary goes to the reports folder.

.PARAMETER UserPrincipalName
    Address(es) of the people leaving. Accepts pipeline input.

.PARAMETER SkipMailboxConversion
    Does not touch the mailbox (for tenants without Exchange Online).

.PARAMETER Apply
    Really makes the changes. Without it the script only simulates.

.PARAMETER ConfigPath
    Configuration file. Default: powershell/config/config.psd1.

.EXAMPLE
    ./Invoke-EmployeeOffboarding.ps1 -UserPrincipalName boris.ilboudo@contoso.example
    Dry run for one person.

.EXAMPLE
    Get-Content ./leavers.txt | ./Invoke-EmployeeOffboarding.ps1 -Apply
    Offboards everyone listed in the file, asking for confirmation before each change.
#>
#Requires -Version 7.2
# (#Requires must come after the help block, otherwise Get-Help ignores the help.)

[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
param(
    [Parameter(Mandatory, ValueFromPipeline)]
    [ValidatePattern('^[^@\s]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$')]
    [string[]] $UserPrincipalName,

    [Parameter()]
    [switch] $SkipMailboxConversion,

    [Parameter()]
    [switch] $Apply,

    [Parameter()]
    [string] $ConfigPath
)

begin {
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '../modules/AdminToolkit/AdminToolkit.psd1')

    if (-not $Apply) {
        $WhatIfPreference = $true
    }
    $simulation = [bool] $WhatIfPreference

    $config = if ($ConfigPath) { Get-ToolkitConfig -Path $ConfigPath } else { Get-ToolkitConfig }
    $log = @{ LogDirectory = $config.LogDirectory; Simulation = $simulation }

    Write-ToolkitLog -Message 'Offboarding started.' @log
    $null = Connect-AdminToolkit -Config $config
    if (-not $SkipMailboxConversion) {
        Connect-AdminToolkitExchange -Config $config
    }

    $results = [System.Collections.Generic.List[object]]::new()
}

process {
    foreach ($upn in $UserPrincipalName) {
        $steps = [System.Collections.Generic.List[string]]::new()
        $status = 'Failed'
        $displayName = $null

        try {
            $user = Get-MgUser -UserId $upn -Property 'Id,DisplayName,UserPrincipalName,AccountEnabled' -ErrorAction SilentlyContinue
            if (-not $user) {
                throw 'Account not found.'
            }
            $displayName = $user.DisplayName

            # 1. Block sign-in.
            if ($PSCmdlet.ShouldProcess($upn, 'Block sign-in')) {
                Update-MgUser -UserId $user.Id -AccountEnabled:$false
            }
            $steps.Add('Sign-in blocked')
            Write-ToolkitLog -Message "$upn : sign-in blocked." @log

            # 2. Revoke sessions.
            if ($PSCmdlet.ShouldProcess($upn, 'Revoke all sign-in sessions')) {
                $null = Revoke-MgUserSignInSession -UserId $user.Id
            }
            $steps.Add('Sessions revoked')
            Write-ToolkitLog -Message "$upn : sessions revoked." @log

            # 3. Mailbox to shared mailbox, before touching licences.
            if ($SkipMailboxConversion) {
                $steps.Add('Mailbox left unchanged')
            }
            else {
                $mailbox = Get-EXOMailbox -Identity $upn -Properties RecipientTypeDetails -ErrorAction SilentlyContinue
                if (-not $mailbox) {
                    $steps.Add('No mailbox')
                    Write-ToolkitLog -Message "$upn : no mailbox found." -Level WARN @log
                }
                elseif ($mailbox.RecipientTypeDetails -eq 'SharedMailbox') {
                    $steps.Add('Mailbox already shared')
                }
                else {
                    if ($PSCmdlet.ShouldProcess($upn, 'Convert mailbox to a shared mailbox')) {
                        try {
                            Set-Mailbox -Identity $upn -Type Shared
                        }
                        catch {
                            throw "Mailbox conversion failed, licences kept: $($_.Exception.Message)"
                        }
                    }
                    $steps.Add('Mailbox converted to shared')
                    Write-ToolkitLog -Message "$upn : mailbox converted to a shared mailbox." @log
                }
            }

            # 4. Remove licences.
            # Select-Object, not ForEach-Object -MemberName: the latter honours -WhatIf and
            # would return nothing during a simulation.
            $skuIds = @(Get-MgUserLicenseDetail -UserId $user.Id | Select-Object -ExpandProperty SkuId)
            if ($skuIds.Count) {
                if ($PSCmdlet.ShouldProcess($upn, "Remove $($skuIds.Count) licence(s)")) {
                    $null = Set-MgUserLicense -UserId $user.Id -AddLicenses @() -RemoveLicenses $skuIds
                }
                $steps.Add("$($skuIds.Count) licence(s) removed")
                Write-ToolkitLog -Message "$upn : $($skuIds.Count) licence(s) removed." @log
            }
            else {
                $steps.Add('No licence to remove')
            }

            $status = if ($simulation) { 'Simulated' } else { 'Done' }
        }
        catch {
            $steps.Add($_.Exception.Message)
            Write-ToolkitLog -Message "$upn : $($_.Exception.Message)" -Level ERROR @log
        }
        finally {
            $results.Add([pscustomobject]@{
                    UserPrincipalName = $upn
                    DisplayName       = $displayName
                    Status            = $status
                    Steps             = $steps -join '; '
                })
        }
    }
}

end {
    $summary = [ordered]@{ Mode = if ($simulation) { 'Simulation' } else { 'Applied' } }
    foreach ($state in 'Done', 'Simulated', 'Failed') {
        $summary[$state] = @($results | Where-Object Status -EQ $state).Count
    }
    $title = 'Employee offboarding' + $(if ($simulation) { ' (simulation)' } else { '' })
    $reports = $results | Export-ToolkitReport -Name 'offboarding' -Title $title -Summary $summary -OutputDirectory $config.ReportDirectory
    Write-ToolkitLog -Message "Offboarding finished. Report: $($reports.FullName -join ', ')" @log
    $results
}
