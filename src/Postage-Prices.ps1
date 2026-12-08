<#
.SYNOPSIS
    Postage Calculator's price logic: reads prices.json and works out which size a letter or parcel
    is and what every Royal Mail service costs for it. No windows here, so tools\Test-Prices.ps1
    can check the sums on its own.

.NOTES
    Copyright (c) 2026 Jason Rhodes - MIT licence (see LICENSE)
    Plain ASCII on purpose: the pound sign is [char]0x00A3, so Windows PowerShell 5.1 reads this
    file the same way whatever its code page.
#>

#Requires -Version 5.1

$script:Pound = [string][char]0x00A3
$script:Inv   = [Globalization.CultureInfo]::InvariantCulture
$script:UkFormatOrder   = @('letter', 'largeLetter', 'smallParcel', 'mediumParcel')
$script:IntlFormatOrder = @('letter', 'largeLetter', 'parcel')

function Read-PostagePrices {
    <# The price list from a prices.json file. Throws a plain message if it can't be used. #>
    param([Parameter(Mandatory)][string]$Path)
    $raw = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
    try { $p = $raw | ConvertFrom-Json }
    catch { throw "$Path isn't valid JSON: $($_.Exception.Message)" }
    foreach ($k in 'formats', 'uk', 'international', 'countries', 'ukPriced') {
        if ($null -eq $p.$k) { throw "$Path has no ""$k"" section." }
    }
    return $p
}

function Get-PricesAge {
    <# Whether the prices may be out of date. Royal Mail usually changes its prices in April and October,
       so once the first 1 April or 1 October after "pricesFromDate" (or "pricesFrom") has come, they may be old.
       Returns @{ From (date or $null); NextChange (date or $null); MaybeOld (bool) }. #>
    param([Parameter(Mandatory)]$Prices, [datetime]$Today = (Get-Date))
    $from = [datetime]::MinValue
    $text = if ($Prices.pricesFromDate) { "$($Prices.pricesFromDate)" } else { "$($Prices.pricesFrom)" }   # pricesFromDate (yyyy-MM-dd) is the one meant for this
    $ok = [datetime]::TryParseExact($text.Trim(), [string[]]@('yyyy-MM-dd', 'd MMMM yyyy', 'd MMM yyyy'), $script:Inv, [Globalization.DateTimeStyles]::None, [ref]$from)
    if (-not $ok) { return @{ From = $null; NextChange = $null; MaybeOld = $false } }
    $next = if ($from.Month -lt 4) { New-Object DateTime $from.Year, 4, 1 } elseif ($from.Month -lt 10) { New-Object DateTime $from.Year, 10, 1 } else { New-Object DateTime ($from.Year + 1), 4, 1 }
    $next = $next.Date
    return @{ From = $from; NextChange = $next; MaybeOld = ($Today.Date -ge $next) }
}

function Format-Money([double]$Amount) { return $script:Pound + $Amount.ToString('0.00', $script:Inv) }

function Format-Weight([double]$Grams) {
    if ($Grams -lt 1000) { return ('{0} g' -f [Math]::Round($Grams, 1).ToString('0.#', $script:Inv)) }
    return ('{0} kg' -f ($Grams / 1000).ToString('0.###', $script:Inv))
}

function Format-Cm([double]$Cm) { return ('{0} cm' -f $Cm.ToString('0.##', $script:Inv)) }

function ConvertTo-Number([string]$Text) {
    <# A number typed by a person: 1.5, 1,500, .5 and so on. $null if it isn't one. #>
    $t = ($Text -replace '\s', '')
    if (-not $t) { return $null }
    $v = 0.0
    if ([double]::TryParse($t, [Globalization.NumberStyles]::Float, $script:Inv, [ref]$v)) { return $v }
    return $null
}

function ConvertTo-Grams {
    <# The weight in grams from what was typed and the unit picked (g or kg). "1.5kg" or "300g" typed
       in the box wins over the unit. Returns @{ Grams; Error } (Grams $null when nothing typed). #>
    param([string]$Text, [string]$Unit = 'g')
    $t = ("$Text".Trim()).ToLowerInvariant() -replace '\s', ''
    if (-not $t) { return @{ Grams = $null; Error = $null } }
    if ($t -match '^(.*?)(kg|kilos?|g|grams?)$') { $t = $Matches[1]; $Unit = if ($Matches[2] -like 'k*') { 'kg' } else { 'g' } }
    if ($Unit -eq 'kg') { $t = $t -replace ',', '.' } else { $t = $t -replace ',(?=\d{3}(\D|$))', '' -replace ',', '.' }
    $v = ConvertTo-Number $t
    if ($null -eq $v -or $v -lt 0) { return @{ Grams = $null; Error = "The weight ""$Text"" isn't a number." } }
    if ($v -eq 0) { return @{ Grams = $null; Error = 'The weight needs to be more than 0.' } }
    $g = if ($Unit -eq 'kg') { $v * 1000 } else { $v }
    return @{ Grams = $g; Error = $null }
}

function ConvertTo-Dimensions {
    <# Length, width and depth in cm from three boxes (any may be blank). Returns @{ Dims; Error; Note }:
       Dims is $null when all three are blank, else the three sizes, largest first (so it can be
       turned any way round to fit). Blank ones count as 0, with a note saying so. #>
    param([string]$Length, [string]$Width, [string]$Depth)
    $names = 'length', 'width', 'depth'
    $vals = @($Length, $Width, $Depth)
    if (-not (($vals | ForEach-Object { "$_".Trim() }) -join '')) { return @{ Dims = $null; Error = $null; Note = $null } }
    $out = @(); $blank = @()
    for ($i = 0; $i -lt 3; $i++) {
        $t = "$($vals[$i])".Trim() -replace ',', '.'
        if (-not $t) { $out += 0.0; $blank += $names[$i]; continue }
        $v = ConvertTo-Number $t
        if ($null -eq $v -or $v -lt 0) { return @{ Dims = $null; Error = "The $($names[$i]) ""$($vals[$i])"" isn't a number of cm."; Note = $null } }
        $out += [double]$v
    }
    $note = if ($blank.Count) { "No $($blank -join ' or ') given, so it counts as 0 cm." } else { $null }
    return @{ Dims = [double[]]@($out | Sort-Object -Descending); Error = $null; Note = $note }
}

function Get-SizeProblem {
    <# Why something of these sizes (largest first) won't fit a box of these limits, or $null if it fits. #>
    param([double[]]$Dims, [double[]]$Limit)
    if (-not $Dims) { return $null }
    $lim = [double[]]@($Limit | Sort-Object -Descending)
    $words = 'long', 'wide', 'deep'
    for ($i = 0; $i -lt 3; $i++) {
        if ($Dims[$i] -gt $lim[$i] + 1e-9) { return ('{0} {1} is over {2}' -f (Format-Cm $Dims[$i]), $words[$i], (Format-Cm $lim[$i])) }
    }
    return $null
}

function Get-FormatProblem {
    <# Why it isn't this format (too heavy or too big), or $null if it fits. #>
    param($Format, [double]$Grams, [double[]]$Dims, [double]$MaxG = 0)
    if (-not $MaxG) { $MaxG = [double]$Format.maxG }
    if ($Grams -gt $MaxG + 1e-9) { return ('{0} is over {1}' -f (Format-Weight $Grams), (Format-Weight $MaxG)) }
    if ($Format.size) { return (Get-SizeProblem $Dims ([double[]]@($Format.size))) }
    if ($Dims -and $Format.longestCm -and $Dims[0] -gt [double]$Format.longestCm + 1e-9) {
        return ('the longest side ({0}) is over {1}' -f (Format-Cm $Dims[0]), (Format-Cm ([double]$Format.longestCm)))
    }
    if ($Dims -and $Format.totalCm) {
        $sum = ($Dims | Measure-Object -Sum).Sum
        if ($sum -gt [double]$Format.totalCm + 1e-9) { return ('length + width + depth ({0}) is over {1}' -f (Format-Cm $sum), (Format-Cm ([double]$Format.totalCm))) }
    }
    return $null
}

function Find-Band {
    <# The first weight band whose top is at or above the weight, or $null. #>
    param($Bands, [double]$Grams)
    foreach ($b in @($Bands)) { if ($Grams -le [double]$b[0] + 1e-9) { return , $b } }
    return $null
}

function Get-Zone {
    <# 'UK' for UK-priced places, the Royal Mail zone name for a country, or $null if it isn't listed. #>
    param($Prices, [string]$Destination)
    if (-not $Destination) { return 'UK' }
    if (@($Prices.ukPriced) -contains $Destination) { return 'UK' }
    foreach ($z in $Prices.countries.PSObject.Properties) { if (@($z.Value) -contains $Destination) { return $z.Name } }
    return $null
}

function Get-Destinations {
    <# Every place in the list, as objects with Name and Zone: UK-priced places first, then countries A-Z. #>
    param($Prices)
    $uk = foreach ($n in @($Prices.ukPriced)) { [pscustomobject]@{ Name = $n; Zone = 'UK' } }
    $rest = foreach ($z in $Prices.countries.PSObject.Properties) { foreach ($n in @($z.Value)) { [pscustomobject]@{ Name = $n; Zone = $z.Name } } }
    return @($uk) + @($rest | Sort-Object Name)
}

function Find-Destinations {
    <# The places whose Royal Mail name or everyday name ("otherNames" in prices.json, e.g. Holland for
       Netherlands, US for USA) matches what was typed. Best first: an exact name, then names that start
       with it, then names that have it anywhere. Returns the objects from $Places (with a Name property). #>
    param($Prices, [object[]]$Places, [string]$Text)
    $t = "$Text".Trim()
    if (-not $t) { return $Places }
    $other = @{}
    if ($Prices.otherNames) { foreach ($o in $Prices.otherNames.PSObject.Properties) { $other[$o.Name] = @($o.Value) } }
    $i = 0
    $ranked = foreach ($pl in $Places) {
        $i++
        $names = @($pl.Name) + @($other[$pl.Name] | Where-Object { $_ })
        $best = 9
        foreach ($n in $names) {
            $r = if ($n -eq $t) { 0 } elseif ($n -like "$t*") { 1 } elseif ($n -like "* $t*" -or $n -like "*($t*") { 2 } elseif ($n -like "*$t*") { 3 } else { 9 }
            if ($r -lt $best) { $best = $r }
        }
        if ($best -lt 9) { [pscustomobject]@{ Place = $pl; Rank = $best; Index = $i } }
    }
    return @($ranked | Sort-Object Rank, Index | ForEach-Object { $_.Place })
}

function New-QuoteRow {
    param([string]$Service, [double]$Price, [string]$Speed, [string]$Cover, [string]$GoesAs, [bool]$Tracked, [bool]$Signature, [string]$Band, [int]$Order)
    return [pscustomobject]@{
        Service = $Service; Price = [Math]::Round($Price, 2); PriceText = (Format-Money $Price); Speed = $Speed; Cover = $Cover
        GoesAs = $GoesAs; Band = $Band; Tracked = $Tracked; Signature = $Signature; Order = $Order; Cheapest = $false; Tag = ''
    }
}

function Get-PostageQuote {
    <# Everything the main window shows for one letter or parcel:
         Zone, Format (the smallest size it fits, e.g. "Large letter"), WhyNot (why not a smaller size),
         Problem (why nothing takes it, or $null), Rows (every service that takes it, cheapest first),
         Cheapest, CheapestTracked and Notes. #>
    param(
        [Parameter(Mandatory)]$Prices,
        [Parameter(Mandatory)][double]$Grams,
        [double[]]$Dims,
        [string]$Destination = 'United Kingdom',
        [switch]$Online
    )
    $col = if ($Online) { 2 } else { 1 }
    $q = [pscustomobject]@{ Zone = $null; Format = $null; FormatKey = $null; WhyNot = @(); Problem = $null; Rows = @(); Cheapest = $null; CheapestTracked = $null; Notes = @() }
    $q.Zone = Get-Zone $Prices $Destination
    if (-not $q.Zone) { $q.Problem = """$Destination"" isn't in the country list."; return $q }
    if (-not $Dims) { $q.Notes += 'No size given, so this is the smallest size that takes the weight. Add the size to be sure.' }
    $rows = New-Object Collections.Generic.List[object]

    if ($q.Zone -eq 'UK') {
        # The size it is: the first format it fits by size and weight.
        foreach ($fk in $script:UkFormatOrder) {
            $f = $Prices.formats.$fk
            $why = Get-FormatProblem $f $Grams $Dims
            if (-not $why) { $q.Format = $f.name; $q.FormatKey = $fk; break }
            $q.WhyNot += ('Not a {0}: {1}.' -f $f.name.ToLowerInvariant(), $why)
        }
        $n = 0
        foreach ($s in @($Prices.uk)) {
            $n++
            if ($s.any) {
                # Special Delivery: one price list for every size up to a medium parcel.
                $big = $Prices.formats.mediumParcel
                if (Get-FormatProblem $big $Grams $Dims) { continue }
                $b = Find-Band $s.any $Grams
                if (-not $b) { continue }
                $as = if ($q.Format) { $q.Format } else { $big.name }
                $band = 'up to ' + (Format-Weight ([double]$b[0]))
                $rows.Add((New-QuoteRow $s.service ([double]$b[$col]) $s.speed $s.cover $as ([bool]$s.tracked) ([bool]$s.signature) $band ($n * 10)))
                $k = 0
                foreach ($x in @($s.extraCover)) {
                    $k++
                    $rows.Add((New-QuoteRow "$($s.service), $($x.cover) cover" ([double]$b[$col] + [double]$x.add) $s.speed $x.cover $as ([bool]$s.tracked) ([bool]$s.signature) $band ($n * 10 + $k)))
                }
                continue
            }
            foreach ($fk in $script:UkFormatOrder) {
                if ($null -eq $s.$fk) { continue }
                $f = $Prices.formats.$fk
                $max = [double]$f.maxG
                if ($Online -and $s.onlineMaxG -and $s.onlineMaxG.$fk) { $max = [double]$s.onlineMaxG.$fk }
                if (Get-FormatProblem $f $Grams $Dims $max) { continue }
                $b = Find-Band $s.$fk $Grams
                if (-not $b) { $b = @($s.$fk)[-1] }   # past the top band but under this service's own limit (Tracked large letters online, up to 1 kg)
                $band = 'up to ' + (Format-Weight $(if ($Grams -gt [double]$b[0]) { $max } else { [double]$b[0] }))
                $rows.Add((New-QuoteRow $s.service ([double]$b[$col]) $s.speed $s.cover $f.name ([bool]$s.tracked) ([bool]$s.signature) $band ($n * 10)))
                break
            }
        }
        if (-not $q.Format) {
            $big = $Prices.formats.mediumParcel
            $why = Get-FormatProblem $big $Grams $Dims
            $q.Problem = if ($Grams -gt [double]$big.maxG) {
                "Too heavy: $why, the most Royal Mail takes in the UK. A courier or Parcelforce Worldwide can take it."
            } else {
                "Too big: $why. The biggest Royal Mail size is a medium parcel, $((@($big.size) | ForEach-Object { ([double]$_).ToString('0.#', $script:Inv) }) -join ' x ') cm. A courier or Parcelforce Worldwide can take it."
            }
        }
        if ($Online -and $q.FormatKey -eq 'smallParcel' -and $Grams -le 1000 -and -not (Get-SizeProblem $Dims ([double[]]@($Prices.formats.largeLetter.size)))) {
            $q.Notes += 'Tracked 24 and Tracked 48 take large letters up to 1 kg when bought online.'
        }
    }
    else {
        $intl = $Prices.international
        $zi = [Array]::IndexOf([string[]]@($intl.zones), $q.Zone)
        if ($zi -lt 0) { $q.Problem = "The zone ""$($q.Zone)"" has no prices in prices.json."; return $q }
        foreach ($fk in $script:IntlFormatOrder) {
            $f = $intl.formats.$fk
            $why = Get-FormatProblem $f $Grams $Dims
            if (-not $why) { $q.Format = $f.name; $q.FormatKey = $fk; break }
            $q.WhyNot += ('Not a {0}: {1}.' -f $f.name.ToLowerInvariant(), $why)
        }
        if ($q.Format) {
            $b = Find-Band $intl.($q.FormatKey) $Grams
            $speed = if ($q.Zone -like 'Europe*') { $intl.speed.Europe } else { $intl.speed.World }
            $price = [double]@($b[$col])[$zi]
            $band = 'up to ' + (Format-Weight ([double]$b[0]))
            $rows.Add((New-QuoteRow $intl.service $price $speed $intl.cover $q.Format ([bool]$intl.tracked) $false $band 10))
        } else {
            $p = $intl.formats.parcel
            $why = Get-FormatProblem $p $Grams $Dims
            $q.Problem = if ($Grams -gt [double]$p.maxG) {
                "Too heavy for International Standard: $why. Royal Mail's International Tracked services or Parcelforce Worldwide can take heavier parcels; this app doesn't price those."
            } else {
                "Too big for International Standard: $why. Parcelforce Worldwide or a courier can take it; this app doesn't price those."
            }
        }
        $q.Notes += "$Destination is in Royal Mail's $($q.Zone) zone."
    }

    $sorted = @($rows | Sort-Object Price, Order)
    if ($sorted.Count) {
        $sorted[0].Cheapest = $true; $sorted[0].Tag = 'Cheapest'
        $q.Cheapest = $sorted[0]
        $q.CheapestTracked = $sorted | Where-Object Tracked | Select-Object -First 1
        if ($q.CheapestTracked -and -not $q.CheapestTracked.Cheapest) { $q.CheapestTracked.Tag = 'Cheapest tracked' }
    }
    $q.Rows = $sorted
    return $q
}
