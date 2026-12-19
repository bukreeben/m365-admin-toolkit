# The audit and security reports must never change the tenant: this checks the
# source itself, so a write cmdlet added later fails CI even if no test mocks it.
Describe 'Read-only report scripts' {
    It '<Name> calls no Microsoft Graph or Exchange command that writes' -ForEach @(
        @{ Name = 'Get-LicenseAudit.ps1' }
        @{ Name = 'Get-SecurityReport.ps1' }
    ) {
        $path = Join-Path -Path $PSScriptRoot -ChildPath "../scripts/$Name"
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($path, [ref] $null, [ref] $null)
        $commands = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true) |
            ForEach-Object { $_.GetCommandName() } | Where-Object { $_ }

        $writes = @($commands | Where-Object { $_ -match '^(New|Set|Update|Remove|Revoke|Add|Invoke|Restore|Reset|Enable|Disable|Confirm)-(Mg|Mailbox|EXO)' })
        $writes | Should -BeNullOrEmpty
        @($commands | Where-Object { $_ -match '^Get-Mg' }).Count | Should -BeGreaterThan 0
    }
}
