function Export-ToolkitReport {
    <#
    .SYNOPSIS
        Exports objects to a CSV file and a self-contained HTML report.

    .DESCRIPTION
        Collects the objects sent through the pipeline and writes, in the report
        folder, <Name>-<yyyyMMdd-HHmmss>.csv and/or .html. The HTML page has no
        external dependency (inline CSS), escapes every value, and can show key
        figures above the table. It is meant to be opened by a manager or
        attached to an email as is.

    .PARAMETER InputObject
        Objects to export (pipeline). Column order follows the first object.

    .PARAMETER Name
        File name prefix, for example 'license-audit'.

    .PARAMETER Title
        Title shown at the top of the HTML report. Default: the name.

    .PARAMETER Summary
        Ordered dictionary of key figures shown above the table.

    .PARAMETER Format
        Csv, Html or both (default).

    .PARAMETER OutputDirectory
        Destination folder. Default: <repository>/reports.

    .EXAMPLE
        Get-MgUser -All | Select-Object DisplayName, UserPrincipalName |
            Export-ToolkitReport -Name users -Title 'User list' -Summary ([ordered]@{ Users = 42 })
    #>
    [CmdletBinding()]
    [OutputType([System.IO.FileInfo])]
    param(
        [Parameter(ValueFromPipeline)]
        [AllowNull()]
        [object] $InputObject,

        [Parameter(Mandatory)]
        [ValidatePattern('^[A-Za-z0-9._-]+$')]
        [string] $Name,

        [Parameter()]
        [string] $Title,

        [Parameter()]
        [System.Collections.IDictionary] $Summary,

        [Parameter()]
        [ValidateSet('Csv', 'Html')]
        [string[]] $Format = @('Csv', 'Html'),

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string] $OutputDirectory = (Join-Path -Path (Get-ToolkitRoot) -ChildPath 'reports')
    )

    begin {
        $rows = [System.Collections.Generic.List[object]]::new()
    }

    process {
        if ($null -ne $InputObject) {
            $rows.Add($InputObject)
        }
    }

    end {
        if (-not (Test-Path -Path $OutputDirectory -PathType Container)) {
            $null = New-Item -Path $OutputDirectory -ItemType Directory -Force -WhatIf:$false
        }

        $now = Get-Date
        $base = Join-Path -Path $OutputDirectory -ChildPath ('{0}-{1}' -f $Name, $now.ToString('yyyyMMdd-HHmmss'))
        if (-not $Title) { $Title = $Name }

        if ('Csv' -in $Format) {
            $csvPath = "$base.csv"
            if ($rows.Count) {
                $rows | Export-Csv -Path $csvPath -Encoding utf8 -WhatIf:$false
            }
            else {
                Set-Content -Path $csvPath -Value '' -Encoding utf8 -WhatIf:$false
            }
            Get-Item -Path $csvPath
        }

        if ('Html' -in $Format) {
            $htmlPath = "$base.html"
            $enc = { param($value) [System.Net.WebUtility]::HtmlEncode([string] $value) }
            $columns = if ($rows.Count) { @($rows[0].PSObject.Properties.Name) } else { @() }

            $sb = [System.Text.StringBuilder]::new()
            $null = $sb.AppendLine('<!DOCTYPE html>')
            $null = $sb.AppendLine('<html lang="en"><head><meta charset="utf-8">')
            $null = $sb.AppendLine('<meta name="viewport" content="width=device-width, initial-scale=1">')
            $null = $sb.AppendLine("<title>$(& $enc $Title)</title>")
            $null = $sb.AppendLine('<style>')
            $null = $sb.AppendLine('body{font-family:Segoe UI,Helvetica,Arial,sans-serif;color:#1f2933;margin:32px;max-width:1200px}')
            $null = $sb.AppendLine('h1{font-size:22px;margin:0 0 4px}.meta{color:#616e7c;font-size:13px;margin-bottom:20px}')
            $null = $sb.AppendLine('.kpis{display:flex;flex-wrap:wrap;gap:12px;margin-bottom:20px}')
            $null = $sb.AppendLine('.kpi{border:1px solid #d9e2ec;border-radius:6px;padding:10px 14px;min-width:140px}')
            $null = $sb.AppendLine('.kpi b{display:block;font-size:22px}.kpi span{color:#616e7c;font-size:12px}')
            $null = $sb.AppendLine('table{border-collapse:collapse;width:100%;font-size:13px}')
            $null = $sb.AppendLine('th{background:#f0f4f8;text-align:left}th,td{border-bottom:1px solid #e4e7eb;padding:6px 8px}')
            $null = $sb.AppendLine('.empty{color:#616e7c;font-style:italic}')
            $null = $sb.AppendLine('</style></head><body>')
            $null = $sb.AppendLine("<h1>$(& $enc $Title)</h1>")
            $null = $sb.AppendLine("<div class=""meta"">Generated $(& $enc $now.ToString('yyyy-MM-dd HH:mm')) &middot; $($rows.Count) row(s) &middot; m365-admin-toolkit</div>")

            if ($Summary -and $Summary.Count) {
                $null = $sb.AppendLine('<div class="kpis">')
                foreach ($key in $Summary.Keys) {
                    $null = $sb.AppendLine("<div class=""kpi""><b>$(& $enc $Summary[$key])</b><span>$(& $enc $key)</span></div>")
                }
                $null = $sb.AppendLine('</div>')
            }

            if ($rows.Count) {
                $null = $sb.AppendLine('<table><thead><tr>')
                foreach ($column in $columns) {
                    $null = $sb.Append("<th>$(& $enc $column)</th>")
                }
                $null = $sb.AppendLine('</tr></thead><tbody>')
                foreach ($row in $rows) {
                    $null = $sb.Append('<tr>')
                    foreach ($column in $columns) {
                        # Rows may not all share the first row's properties: missing cells stay empty.
                        $property = $row.PSObject.Properties[$column]
                        $value = if ($property) { $property.Value } else { '' }
                        $null = $sb.Append("<td>$(& $enc $value)</td>")
                    }
                    $null = $sb.AppendLine('</tr>')
                }
                $null = $sb.AppendLine('</tbody></table>')
            }
            else {
                $null = $sb.AppendLine('<p class="empty">No data.</p>')
            }

            $null = $sb.AppendLine('</body></html>')
            Set-Content -Path $htmlPath -Value $sb.ToString() -Encoding utf8 -WhatIf:$false
            Get-Item -Path $htmlPath
        }
    }
}
