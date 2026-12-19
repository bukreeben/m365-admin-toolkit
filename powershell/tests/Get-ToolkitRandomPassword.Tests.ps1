BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '../modules/AdminToolkit/AdminToolkit.psd1') -Force
}

AfterAll {
    Remove-Module -Name AdminToolkit -ErrorAction SilentlyContinue
}

Describe 'Get-ToolkitRandomPassword' {
    It 'is 16 characters long by default' {
        (Get-ToolkitRandomPassword).Length | Should -Be 16
    }

    It 'honours the requested length' {
        (Get-ToolkitRandomPassword -Length 24).Length | Should -Be 24
    }

    It 'always mixes upper case, lower case, digits and symbols' {
        foreach ($i in 1..200) {
            $password = Get-ToolkitRandomPassword -Length 12
            $password | Should -MatchExactly '[A-Z]'
            $password | Should -MatchExactly '[a-z]'
            $password | Should -Match '[0-9]'
            $password | Should -Match '[^A-Za-z0-9]'
        }
    }

    It 'never uses look-alike characters' {
        -join (1..100 | ForEach-Object { Get-ToolkitRandomPassword }) | Should -Not -MatchExactly '[0O1lI]'
    }

    It 'does not repeat itself' {
        $passwords = 1..500 | ForEach-Object { Get-ToolkitRandomPassword }
        ($passwords | Sort-Object -Unique).Count | Should -Be 500
    }

    It 'refuses lengths below 12' {
        { Get-ToolkitRandomPassword -Length 8 } | Should -Throw
    }
}
