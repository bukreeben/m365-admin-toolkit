function Export-ToolkitDashboard {
    <#
    .SYNOPSIS
        Writes a one-page HTML dashboard (key figures, alerts, detail tables) and one CSV per table.

    .DESCRIPTION
        Built to be read in 30 seconds by an IT manager:
          - notices at the top (for example "Entra ID P1 missing: MFA data unavailable");
          - key figures as cards, coloured by status;
          - detail sections below, each with a status, a one-line explanation and a table.
        Statuses: ok (green), warning (amber), critical (red), info (blue), na (grey).
        In tables, a column named Status is shown as a coloured badge.
        The page is self-contained (inline CSS, no script, no external resource)
        and every value is HTML-encoded.

        Each card, notice and section can be a hashtable or an object:
          Kpi:     Label, Value, Status, Hint
          Notice:  Status, Text
          Section: Title, Description, Status, Rows, EmptyText

    .PARAMETER Name
        File name prefix, for example 'security-report'.

    .PARAMETER Title
        Page title.

    .PARAMETER Subtitle
        Line under the title (tenant, mode, parameters).

    .PARAMETER Kpi
        Key figure cards.

    .PARAMETER Notice
        Banners shown above the cards.

    .PARAMETER Section
        Detail sections.

    .PARAMETER OutputDirectory
        Destination folder. Default: <repository>/reports.

    .PARAMETER Footer
        Text at the bottom of the page.

    .PARAMETER NoCsv
        Writes only the HTML page.

    .EXAMPLE
        Export-ToolkitDashboard -Name demo -Title 'Security report' `
            -Kpi @{ Label = 'Global admins'; Value = 6; Status = 'critical'; Hint = 'Recommended: 2 to 4' } `
            -Section @{ Title = 'Global admins'; Rows = $admins }
    #>
    [CmdletBinding()]
    [OutputType([System.IO.FileInfo])]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^[A-Za-z0-9._-]+$')]
        [string] $Name,

        [Parameter(Mandatory)]
        [string] $Title,

        [Parameter()]
        [string] $Subtitle,

        [Parameter()]
        [object[]] $Kpi = @(),

        [Parameter()]
        [object[]] $Notice = @(),

        [Parameter()]
        [object[]] $Section = @(),

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string] $OutputDirectory = (Join-Path -Path (Get-ToolkitRoot) -ChildPath 'reports'),

        [Parameter()]
        [string] $Footer = 'm365-admin-toolkit',

        [Parameter()]
        [switch] $NoCsv
    )

    $statuses = 'ok', 'warning', 'critical', 'info', 'na'
    $labels = @{ ok = 'OK'; warning = 'Warning'; critical = 'Critical'; info = 'Info'; na = 'N/A' }
    $enc = { param($value) [System.Net.WebUtility]::HtmlEncode([string] $value) }
    $statusOf = {
        param($value)
        $s = ([string] $value).Trim().ToLowerInvariant()
        if ($s -eq 'n/a') { $s = 'na' }
        if ($s -in $statuses) { $s } else { 'info' }
    }

    if (-not (Test-Path -Path $OutputDirectory -PathType Container)) {
        $null = New-Item -Path $OutputDirectory -ItemType Directory -Force -WhatIf:$false
    }
    $now = Get-Date
    $base = Join-Path -Path $OutputDirectory -ChildPath ('{0}-{1}' -f $Name, $now.ToString('yyyyMMdd-HHmmss'))

    $sb = [System.Text.StringBuilder]::new()
    $null = $sb.AppendLine('<!DOCTYPE html>')
    $null = $sb.AppendLine('<html lang="en"><head><meta charset="utf-8">')
    $null = $sb.AppendLine('<meta name="viewport" content="width=device-width, initial-scale=1">')
    $null = $sb.AppendLine("<title>$(& $enc $Title)</title>")
    $null = $sb.AppendLine(@'
<style>
:root{--ok:#1f7a4d;--ok-bg:#e6f4ec;--warning:#9c5d00;--warning-bg:#fdf3e1;--critical:#b42318;--critical-bg:#fdecea;--info:#1d5fa8;--info-bg:#e8f1fb;--na:#5f6b7a;--na-bg:#eef1f4;--text:#1f2933;--muted:#5f6b7a;--line:#e4e7eb}
*{box-sizing:border-box}body{font-family:"Segoe UI",Helvetica,Arial,sans-serif;color:var(--text);margin:0;background:#f7f8fa}
.page{max-width:1180px;margin:0 auto;padding:28px 32px 40px}
header h1{font-size:24px;margin:0}header p{color:var(--muted);margin:4px 0 0;font-size:13px}
.notice{border-left:4px solid;border-radius:4px;padding:10px 14px;margin:16px 0 0;font-size:14px}
.kpis{display:grid;grid-template-columns:repeat(auto-fill,minmax(200px,1fr));gap:12px;margin:20px 0 8px}
.kpi{background:#fff;border:1px solid var(--line);border-top:4px solid;border-radius:6px;padding:12px 14px}
.kpi .value{font-size:28px;font-weight:600;line-height:1.1}.kpi .label{font-size:13px;margin-top:4px}
.kpi .hint{font-size:12px;color:var(--muted);margin-top:6px}
section{background:#fff;border:1px solid var(--line);border-radius:6px;margin-top:16px;padding:14px 16px}
section h2{font-size:16px;margin:0;display:flex;align-items:center;gap:8px}
section p.desc{color:var(--muted);font-size:13px;margin:4px 0 10px}
table{border-collapse:collapse;width:100%;font-size:13px}th{text-align:left;background:#f3f5f8;font-weight:600;white-space:nowrap}
th,td{padding:6px 8px;border-bottom:1px solid var(--line);vertical-align:top}td.nw{white-space:nowrap}
.badge{display:inline-block;border-radius:10px;padding:1px 8px;font-size:11px;font-weight:600}
.empty{color:var(--muted);font-style:italic;font-size:13px}
footer{color:var(--muted);font-size:12px;margin-top:24px}
'@)
    foreach ($s in $statuses) {
        $null = $sb.AppendLine(".s-$s{border-color:var(--$s)}.kpi.s-$s .value{color:var(--$s)}.notice.s-$s{background:var(--$s-bg)}.badge.s-$s{background:var(--$s-bg);color:var(--$s)}")
    }
    $null = $sb.AppendLine('</style></head><body><div class="page">')
    $null = $sb.AppendLine("<header><h1>$(& $enc $Title)</h1>")
    $meta = @()
    if ($Subtitle) { $meta += (& $enc $Subtitle) }
    $meta += 'Generated ' + (& $enc $now.ToString('yyyy-MM-dd HH:mm'))
    $null = $sb.AppendLine("<p>$($meta -join ' &middot; ')</p></header>")

    foreach ($n in $Notice) {
        $s = & $statusOf (Get-ToolkitValue -InputObject $n -Name 'Status' -Default 'info')
        $null = $sb.AppendLine("<div class=""notice s-$s""><strong>$($labels[$s]):</strong> $(& $enc (Get-ToolkitValue -InputObject $n -Name 'Text'))</div>")
    }

    if ($Kpi.Count) {
        $null = $sb.AppendLine('<div class="kpis">')
        foreach ($k in $Kpi) {
            $s = & $statusOf (Get-ToolkitValue -InputObject $k -Name 'Status' -Default 'info')
            $hint = Get-ToolkitValue -InputObject $k -Name 'Hint'
            $null = $sb.Append("<div class=""kpi s-$s""><div class=""value"">$(& $enc (Get-ToolkitValue -InputObject $k -Name 'Value'))</div>")
            $null = $sb.Append("<div class=""label"">$(& $enc (Get-ToolkitValue -InputObject $k -Name 'Label'))</div>")
            if ($hint) { $null = $sb.Append("<div class=""hint"">$(& $enc $hint)</div>") }
            $null = $sb.AppendLine('</div>')
        }
        $null = $sb.AppendLine('</div>')
    }

    $files = [System.Collections.Generic.List[System.IO.FileInfo]]::new()
    $index = 0
    foreach ($sec in $Section) {
        $index++
        $secTitle = [string] (Get-ToolkitValue -InputObject $sec -Name 'Title' -Default "Section $index")
        $s = & $statusOf (Get-ToolkitValue -InputObject $sec -Name 'Status' -Default 'info')
        $rows = @(Get-ToolkitValue -InputObject $sec -Name 'Rows' -Default @() | Where-Object { $null -ne $_ })
        $desc = Get-ToolkitValue -InputObject $sec -Name 'Description'
        $emptyText = Get-ToolkitValue -InputObject $sec -Name 'EmptyText' -Default 'Nothing to report.'

        $null = $sb.AppendLine("<section class=""s-$s""><h2><span class=""badge s-$s"">$($labels[$s])</span>$(& $enc $secTitle)</h2>")
        if ($desc) { $null = $sb.AppendLine("<p class=""desc"">$(& $enc $desc)</p>") }

        if ($rows.Count) {
            $columns = @($rows[0].PSObject.Properties.Name)
            $null = $sb.Append('<table><thead><tr>')
            foreach ($c in $columns) { $null = $sb.Append("<th>$(& $enc $c)</th>") }
            $null = $sb.AppendLine('</tr></thead><tbody>')
            foreach ($row in $rows) {
                $null = $sb.Append('<tr>')
                foreach ($c in $columns) {
                    $value = Get-ToolkitValue -InputObject $row -Name $c -Default ''
                    if ($c -eq 'Status') {
                        $rs = & $statusOf $value
                        $null = $sb.Append("<td><span class=""badge s-$rs"">$(& $enc $value)</span></td>")
                    }
                    else {
                        # Short values (dates, counts, amounts) never wrap.
                        $class = if (([string] $value).Length -le 14) { ' class="nw"' } else { '' }
                        $null = $sb.Append("<td$class>$(& $enc $value)</td>")
                    }
                }
                $null = $sb.AppendLine('</tr>')
            }
            $null = $sb.AppendLine('</tbody></table>')

            if (-not $NoCsv) {
                $slug = ($secTitle.ToLowerInvariant() -replace '[^a-z0-9]+', '-').Trim('-')
                if (-not $slug) { $slug = "section-$index" }
                $csvPath = "$base-$slug.csv"
                $rows | Export-Csv -Path $csvPath -Encoding utf8 -WhatIf:$false
                $files.Add((Get-Item -Path $csvPath))
            }
        }
        else {
            $null = $sb.AppendLine("<p class=""empty"">$(& $enc $emptyText)</p>")
        }
        $null = $sb.AppendLine('</section>')
    }

    $null = $sb.AppendLine("<footer>$(& $enc $Footer)</footer>")
    $null = $sb.AppendLine('</div></body></html>')

    $htmlPath = "$base.html"
    Set-Content -Path $htmlPath -Value $sb.ToString() -Encoding utf8 -WhatIf:$false
    Get-Item -Path $htmlPath
    foreach ($csv in $files) { $csv }
}
