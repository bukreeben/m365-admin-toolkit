BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '../modules/AdminToolkit/AdminToolkit.psd1') -Force

    $script:Users = @(
        [pscustomobject]@{ DisplayName = 'Awa Ouedraogo'; UserPrincipalName = 'awa@contoso.example'; Licensed = $true }
        [pscustomobject]@{ DisplayName = 'Ibrahim Sawadogo'; UserPrincipalName = 'ibrahim@contoso.example'; Licensed = $false }
    )
}

AfterAll {
    Remove-Module -Name AdminToolkit -ErrorAction SilentlyContinue
}

Describe 'Export-ToolkitReport' {
    BeforeEach {
        $script:Out = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid())
    }

    It 'writes a CSV and an HTML file named after the report' {
        $files = $script:Users | Export-ToolkitReport -Name 'users' -OutputDirectory $script:Out
        $files | Should -HaveCount 2
        $files.Name | Should -Match '^users-\d{8}-\d{6}\.(csv|html)$'
    }

    It 'keeps every row and column in the CSV' {
        $csv = $script:Users | Export-ToolkitReport -Name 'users' -Format Csv -OutputDirectory $script:Out
        $rows = Import-Csv -Path $csv.FullName
        $rows | Should -HaveCount 2
        $rows[1].UserPrincipalName | Should -Be 'ibrahim@contoso.example'
        $rows[0].PSObject.Properties.Name | Should -Be @('DisplayName', 'UserPrincipalName', 'Licensed')
    }

    It 'renders the title, the key figures and the table in HTML' {
        $html = $script:Users | Export-ToolkitReport -Name 'users' -Title 'Licence audit' -Format Html `
            -Summary ([ordered]@{ 'Licensed users' = 1; 'Unlicensed users' = 1 }) -OutputDirectory $script:Out
        $content = Get-Content -Path $html.FullName -Raw
        $content | Should -Match '<title>Licence audit</title>'
        $content | Should -Match '<span>Unlicensed users</span>'
        $content | Should -Match '<td>ibrahim@contoso.example</td>'
        $content | Should -Match '2 row\(s\)'
    }

    It 'escapes HTML in values so a report cannot run scripts' {
        $evil = [pscustomobject]@{ DisplayName = '<script>alert(1)</script>' }
        $html = $evil | Export-ToolkitReport -Name 'evil' -Title '<b>x</b>' -Format Html -OutputDirectory $script:Out
        $content = Get-Content -Path $html.FullName -Raw
        $content | Should -Not -Match '<script>'
        $content | Should -Match '&lt;script&gt;alert\(1\)&lt;/script&gt;'
        $content | Should -Match '<title>&lt;b&gt;x&lt;/b&gt;</title>'
    }

    It 'leaves a cell empty when a row lacks a column' {
        $mixed = @([pscustomobject]@{ A = 1; B = 2 }, [pscustomobject]@{ A = 3 })
        $html = $mixed | Export-ToolkitReport -Name 'mixed' -Format Html -OutputDirectory $script:Out
        Get-Content -Path $html.FullName -Raw | Should -Match '<tr><td>3</td><td></td></tr>'
    }

    It 'produces readable files when there is no data' {
        $files = @() | Export-ToolkitReport -Name 'empty' -OutputDirectory $script:Out
        $files | Should -HaveCount 2
        Get-Content -Path ($files | Where-Object Extension -EQ '.html').FullName -Raw | Should -Match 'No data\.'
    }

    It 'rejects a name that could escape the report folder' {
        { $script:Users | Export-ToolkitReport -Name '../outside' -OutputDirectory $script:Out } | Should -Throw
    }
}
