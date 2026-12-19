BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '../modules/AdminToolkit/AdminToolkit.psd1') -Force
}

AfterAll {
    Remove-Module -Name AdminToolkit -ErrorAction SilentlyContinue
}

Describe 'Export-ToolkitDashboard' {
    BeforeEach {
        $script:Out = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid())
        $script:Rows = @(
            [pscustomobject]@{ Account = 'ga1@contoso.example'; MFA = 'Not registered'; Status = 'Critical' }
            [pscustomobject]@{ Account = 'ga2@contoso.example'; MFA = 'Registered'; Status = 'OK' }
        )
    }

    It 'writes the HTML page first, then one CSV per non-empty section' {
        $files = Export-ToolkitDashboard -Name 'demo' -Title 'Demo' -OutputDirectory $script:Out -Section @(
            @{ Title = 'Global administrators'; Rows = $script:Rows }
            @{ Title = 'Guests'; Rows = @() }
        )
        $files | Should -HaveCount 2
        $files[0].Extension | Should -Be '.html'
        $files[1].Name | Should -Match '^demo-\d{8}-\d{6}-global-administrators\.csv$'
        @(Import-Csv -Path $files[1].FullName) | Should -HaveCount 2
    }

    It 'puts notices and key figures before the detail' {
        $html = Get-Content -Raw -Path (Export-ToolkitDashboard -Name 'demo' -Title 'Demo' -OutputDirectory $script:Out -NoCsv `
                -Notice @{ Status = 'warning'; Text = 'No Entra ID P1' } `
                -Kpi @{ Label = 'Global administrators'; Value = 6; Status = 'critical'; Hint = 'Keep 2 to 4' } `
                -Section @{ Title = 'Detail'; Rows = $script:Rows }).FullName

        $html.IndexOf('No Entra ID P1') | Should -BeLessThan $html.IndexOf('<section')
        $html.IndexOf('class="kpis"') | Should -BeLessThan $html.IndexOf('<section')
        $html | Should -Match '<div class="kpi s-critical"><div class="value">6</div><div class="label">Global administrators</div><div class="hint">Keep 2 to 4</div>'
        $html | Should -Match '<div class="notice s-warning"><strong>Warning:</strong> No Entra ID P1</div>'
    }

    It 'shows the Status column as a coloured badge' {
        $html = Get-Content -Raw -Path (Export-ToolkitDashboard -Name 'demo' -Title 'Demo' -OutputDirectory $script:Out -NoCsv -Section @{ Title = 'Detail'; Rows = $script:Rows }).FullName
        $html | Should -Match '<span class="badge s-critical">Critical</span>'
        $html | Should -Match '<span class="badge s-ok">OK</span>'
    }

    It 'treats an unknown status as info and N/A as na' {
        $html = Get-Content -Raw -Path (Export-ToolkitDashboard -Name 'demo' -Title 'Demo' -OutputDirectory $script:Out -NoCsv `
                -Kpi @(@{ Label = 'A'; Value = 1; Status = 'whatever' }, @{ Label = 'B'; Value = 'N/A'; Status = 'N/A' })).FullName
        $html | Should -Match 'kpi s-info"><div class="value">1<'
        $html | Should -Match 'kpi s-na"><div class="value">N/A<'
    }

    It 'shows the empty text of a section with no rows' {
        $html = Get-Content -Raw -Path (Export-ToolkitDashboard -Name 'demo' -Title 'Demo' -OutputDirectory $script:Out -NoCsv `
                -Section @{ Title = 'Guests'; Rows = @(); EmptyText = 'No guest account.' }).FullName
        $html | Should -Match '<p class="empty">No guest account.</p>'
    }

    It 'HTML-encodes every value' {
        $rows = @([pscustomobject]@{ Name = '<script>alert(1)</script>'; Status = 'OK' })
        $html = Get-Content -Raw -Path (Export-ToolkitDashboard -Name 'demo' -Title 'A & B' -OutputDirectory $script:Out -NoCsv -Section @{ Title = 'X'; Rows = $rows }).FullName
        $html | Should -Not -Match '<script>'
        $html | Should -Match '&lt;script&gt;'
        $html | Should -Match '<h1>A &amp; B</h1>'
    }

    It 'is self-contained: no external resource' {
        $html = Get-Content -Raw -Path (Export-ToolkitDashboard -Name 'demo' -Title 'Demo' -OutputDirectory $script:Out -NoCsv).FullName
        $html | Should -Not -Match '(src|href)='
    }

    It 'rejects a file name with a path in it' {
        { Export-ToolkitDashboard -Name '../evil' -Title 'Demo' -OutputDirectory $script:Out } | Should -Throw
    }
}

Describe 'Get-ToolkitSkuDisplayName' {
    It 'returns the commercial name of a known SKU' {
        Get-ToolkitSkuDisplayName -SkuPartNumber 'SPB' | Should -Be 'Microsoft 365 Business Premium'
        Get-ToolkitSkuDisplayName -SkuPartNumber 'O365_BUSINESS_PREMIUM' | Should -Be 'Microsoft 365 Business Standard'
    }

    It 'returns an unknown SKU unchanged' {
        Get-ToolkitSkuDisplayName -SkuPartNumber 'CONTOSO_CUSTOM_SKU' | Should -Be 'CONTOSO_CUSTOM_SKU'
    }

    It 'accepts pipeline input' {
        @('SPB', 'FLOW_FREE' | Get-ToolkitSkuDisplayName) | Should -Be @('Microsoft 365 Business Premium', 'Power Automate (free)')
    }
}
