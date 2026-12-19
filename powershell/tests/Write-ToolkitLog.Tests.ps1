BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '../modules/AdminToolkit/AdminToolkit.psd1') -Force
}

AfterAll {
    Remove-Module -Name AdminToolkit -ErrorAction SilentlyContinue
}

Describe 'Write-ToolkitLog' {
    BeforeEach {
        $script:LogDir = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid())
    }

    It 'creates the folder and a daily file with a timestamped line' {
        Write-ToolkitLog -Message 'User created' -LogDirectory $script:LogDir
        $file = Join-Path -Path $script:LogDir -ChildPath ('toolkit-{0}.log' -f (Get-Date -Format 'yyyyMMdd'))
        $file | Should -Exist
        Get-Content -Path $file | Should -Match '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}[+-]\d{2}:\d{2} \[INFO\] User created$'
    }

    It 'appends instead of overwriting' {
        Write-ToolkitLog -Message 'first' -LogDirectory $script:LogDir
        Write-ToolkitLog -Message 'second' -LogDirectory $script:LogDir
        (Get-ChildItem -Path $script:LogDir | Get-Content).Count | Should -Be 2
    }

    It 'tags dry runs with [SIMULATION]' {
        Write-ToolkitLog -Message 'Licence removed' -Simulation -LogDirectory $script:LogDir
        Get-ChildItem -Path $script:LogDir | Get-Content | Should -Match '\[INFO\] \[SIMULATION\] Licence removed$'
    }

    It 'still writes the log when the caller runs with -WhatIf' {
        $WhatIfPreference = $true
        Write-ToolkitLog -Message 'dry run' -Simulation -LogDirectory $script:LogDir
        Get-ChildItem -Path $script:LogDir | Should -HaveCount 1
    }

    It 'shows WARN lines as warnings' {
        Write-ToolkitLog -Message 'P1 licence missing' -Level WARN -LogDirectory $script:LogDir -WarningVariable warnings -WarningAction SilentlyContinue
        $warnings | Should -HaveCount 1
        Get-ChildItem -Path $script:LogDir | Get-Content | Should -Match '\[WARN\] P1 licence missing$'
    }

    It 'rejects an unknown level' {
        { Write-ToolkitLog -Message 'x' -Level DEBUG -LogDirectory $script:LogDir } | Should -Throw
    }
}
