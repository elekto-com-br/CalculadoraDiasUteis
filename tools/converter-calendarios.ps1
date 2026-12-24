<#
.SYNOPSIS
    Converte os calendários exportados em JSON para os arquivos de texto distribuídos com a aplicação.

.DESCRIPTION
    Os calendários da Elekto são mantidos numa base única, que os exporta em JSON, um arquivo por calendário. Este script
    confere cada arquivo e o grava no formato "0000.calendar.código.txt", o mesmo da 1.x e da 2.x: a descrição do
    calendário na primeira linha e um "yyyyMMdd;descrição" por feriado, em UTF-8 com BOM e fim de linha CRLF.

    Nada é gravado se algum arquivo falhar na conferência: contagem, primeira e última data, ordem, data repetida,
    feriado sem nome ou com ";", e fim de semana diferente de sábado e domingo, que os arquivos de texto não expressam.

.PARAMETER Source
    A pasta com os arquivos .json exportados.

.PARAMETER Destination
    A pasta dos calendários da aplicação.

.EXAMPLE
    .\tools\converter-calendarios.ps1 D:\exportados .\src\Elekto.Calendars\Calendars
#>
param(
    [Parameter(Mandatory, Position = 0)][string]$Source,
    [Parameter(Mandatory, Position = 1)][string]$Destination
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# O número dá a ordem na tela. Calendário novo entra no fim, para não renomear os que já estão instalados.
$prefixes = @{
    'br-BC' = '0010'; 'br-SP' = '0020'; 'us-NYC' = '0030'; 'gb-LND' = '0040'; 'ar-BA' = '0050'
    'py-ASU' = '0060'; 'uy-MVD' = '0070'; 'us-NYC-Fed' = '0080'; 'us-ICE-Agr' = '0090'
}

if (-not (Test-Path -LiteralPath $Destination -PathType Container)) { throw "A pasta $Destination não existe." }
$Destination = (Resolve-Path -LiteralPath $Destination).ProviderPath

$files = @(Get-ChildItem -LiteralPath $Source -Filter '*.json' | Sort-Object Name)
if (-not $files.Count) { throw "Nenhum .json em $Source." }

$converted = foreach ($file in $files) {
    # como texto: o ConvertFrom-Json do PowerShell 7 transformaria algumas datas em DateTime
    $document = [Text.Json.JsonDocument]::Parse([IO.File]::ReadAllText($file.FullName))
    $root = $document.RootElement
    $code = $root.GetProperty('code').GetString()
    if (-not $prefixes.ContainsKey($code)) { throw "$($file.Name): calendário $code sem número; inclua-o na tabela." }

    $name = $root.GetProperty('name').GetString()
    if ([string]::IsNullOrWhiteSpace($name) -or $name.Length -gt 50) { throw "${code}: descrição vazia ou com mais de 50 caracteres." }

    $weekend = @($root.GetProperty('nonWorkWeekDays').EnumerateArray() | ForEach-Object { $_.GetString() } | Sort-Object)
    if (($weekend -join ' ') -ne 'Saturday Sunday') { throw "${code}: fim de semana $($weekend -join ' ')." }

    $lines = [Collections.Generic.List[string]]::new()
    $previous = [datetime]::MinValue
    foreach ($holiday in $root.GetProperty('holidays').EnumerateArray()) {
        $text = $holiday.GetProperty('date').GetString()
        $date = [datetime]::ParseExact($text, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
        if ($date -le $previous) { throw "${code}: $text fora de ordem ou repetida." }
        $description = $holiday.GetProperty('name').GetString()
        if ([string]::IsNullOrWhiteSpace($description) -or $description -ne $description.Trim() -or $description -match '[;\r\n\t]') {
            throw "${code}: descrição inválida em $text."
        }
        if (-not $lines.Count) { $first = $text }
        $lines.Add($date.ToString('yyyyMMdd', [Globalization.CultureInfo]::InvariantCulture) + ';' + $description)
        $previous = $date
        $last = $text
    }
    if ($lines.Count -ne $root.GetProperty('count').GetInt32()) { throw "${code}: a contagem não bate." }
    if ($first -ne $root.GetProperty('firstDate').GetString() -or $last -ne $root.GetProperty('lastDate').GetString()) {
        throw "${code}: a primeira ou a última data não bate."
    }

    [pscustomobject]@{ Arquivo = "$($prefixes[$code]).calendar.$code.txt"; Nome = $name; De = $first; Até = $last; Datas = $lines.Count; Linhas = $lines }
}

foreach ($calendar in $converted) {
    $content = (@($calendar.Nome) + $calendar.Linhas -join "`r`n") + "`r`n"
    [IO.File]::WriteAllText((Join-Path $Destination $calendar.Arquivo), $content, [Text.UTF8Encoding]::new($true))
}

$converted | Sort-Object Arquivo | Format-Table Arquivo, Nome, De, Até, Datas -AutoSize
