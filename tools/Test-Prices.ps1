<#
.SYNOPSIS
    Checks Postage Calculator's price logic against known answers (no windows are opened).

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Test-Prices.ps1

.NOTES
    Copyright (c) 2026 Jason Rhodes - MIT licence (see LICENSE)
    The answers are for the prices from 5 October 2026 in src\prices.json.
#>

#Requires -Version 5.1
[CmdletBinding()]
param([string]$PricesPath)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
if (-not $PricesPath) { $PricesPath = Join-Path $repo 'src\prices.json' }
. (Join-Path $repo 'src\Postage-Prices.ps1')
$p = Read-PostagePrices $PricesPath
$script:Pass = 0; $script:Fail = 0

function Test-It([string]$Name, [scriptblock]$Check) {
    try { $ok = & $Check } catch { $ok = $false; $Name += "  (error: $($_.Exception.Message))" }
    if ($ok) { $script:Pass++; Write-Host "  pass  $Name" -ForegroundColor Green }
    else { $script:Fail++; Write-Host "  FAIL  $Name" -ForegroundColor Red }
}
function Get-Row($Quote, [string]$Service) { return $Quote.Rows | Where-Object Service -EQ $Service | Select-Object -First 1 }
function Q([double]$G, $Dims, [string]$To = 'United Kingdom', [switch]$Online) {
    $d = if ($Dims) { [double[]]@($Dims | Sort-Object -Descending) } else { $null }
    return (Get-PostageQuote -Prices $p -Grams $G -Dims $d -Destination $To -Online:$Online)
}

Write-Host 'The five checks in the brief' -ForegroundColor Cyan
$a = Q 80 $null
Test-It '80 g letter, UK: Letter, 2nd Class 0.91, cheapest' { $a.Format -eq 'Letter' -and (Get-Row $a '2nd Class').Price -eq 0.91 -and $a.Cheapest.Service -eq '2nd Class' }
$b = Q 300 @(30, 20, 2)
Test-It '300 g 30x20x2: Large letter, 2nd Class 2.40' { $b.Format -eq 'Large letter' -and (Get-Row $b '2nd Class').Price -eq 2.40 }
$c = Q 1500 @(40, 30, 10)
Test-It '1.5 kg 40x30x10: Small parcel, 2nd Class 4.60' { $c.Format -eq 'Small parcel' -and (Get-Row $c '2nd Class').Price -eq 4.60 }
$d = Q 5000 @(50, 40, 30)
Test-It '5 kg 50x40x30: Medium parcel, 2nd Class 9.50' { $d.Format -eq 'Medium parcel' -and (Get-Row $d '2nd Class').Price -eq 9.50 }
$e = Q 300 @(30, 20, 2) 'France'
Test-It '300 g large letter to France: Europe 1, 7.65 Post Office' { $e.Zone -eq 'Europe 1' -and $e.Format -eq 'Large letter' -and $e.Rows[0].Price -eq 7.65 }

Write-Host 'More checks' -ForegroundColor Cyan
$x = Q 80 $null -Online
Test-It '80 g letter online: Tracked 48 goes as a large letter at 2.90' { (Get-Row $x 'Tracked 48').Price -eq 2.90 -and (Get-Row $x 'Tracked 48').GoesAs -eq 'Large letter' }
Test-It '80 g letter: cheapest tracked is Tracked 48' { $x.CheapestTracked.Service -eq 'Tracked 48' }
$x = Q 900 @(30, 20, 2)
Test-It '900 g large-letter size, Post Office: small parcel, no tracked large letter' { $x.Format -eq 'Small parcel' -and (Get-Row $x 'Tracked 48').GoesAs -eq 'Small parcel' -and (Get-Row $x 'Tracked 48').Price -eq 4.70 }
$x = Q 900 @(30, 20, 2) -Online
Test-It '900 g large-letter size, online: Tracked 48 large letter 2.90 (1 kg online)' { (Get-Row $x 'Tracked 48').GoesAs -eq 'Large letter' -and (Get-Row $x 'Tracked 48').Price -eq 2.90 }
Test-It '900 g online: 2nd Class is a small parcel 4.40' { (Get-Row $x '2nd Class').Price -eq 4.40 -and (Get-Row $x '2nd Class').GoesAs -eq 'Small parcel' }
$x = Q 1500 @(40, 30, 10)
Test-It 'Special Delivery 1.5 kg 16.55, with 1,000 cover 19.55, 2,500 cover 26.55' {
    $sd = $x.Rows | Where-Object Service -Like 'Special Delivery*'
    $sd.Count -eq 3 -and ($sd | Where-Object Service -NotLike '*cover*').Price -eq 16.55 -and ($sd | Where-Object Service -Like '*1,000*').Price -eq 19.55 -and ($sd | Where-Object Service -Like '*2,500*').Price -eq 26.55
}
Test-It 'Tracked 48 with signature small parcel 6.30' { (Get-Row $x 'Tracked 48 with signature').Price -eq 6.30 }
Test-It 'Rows are cheapest first' { $prices = @($x.Rows.Price); (($prices | Sort-Object) -join ',') -eq ($prices -join ',') }
$x = Q 20000 @(60, 45, 45)
Test-It '20 kg 60x45x45: medium parcel 2nd Class 14.20' { $x.Format -eq 'Medium parcel' -and (Get-Row $x '2nd Class').Price -eq 14.20 }
$x = Q 20001 $null
Test-It '20.001 kg: too heavy, no rows' { $x.Problem -like 'Too heavy*' -and $x.Rows.Count -eq 0 }
$x = Q 3000 @(70, 30, 30)
Test-It '70 cm long: too big, says 70 cm long is over 61 cm' { $x.Problem -like 'Too big*70 cm long is over 61 cm*' }
$x = Q 50 @(25, 10, 0.3)
Test-It '25 cm letter: not a letter (25 cm long over 24 cm), large letter' { $x.Format -eq 'Large letter' -and ($x.WhyNot -join ' ') -like '*25 cm long is over 24 cm*' }
$x = Q 300 @(30, 20, 3)
Test-It '3 cm deep: small parcel, not a large letter (3 cm deep over 2.5 cm)' { $x.Format -eq 'Small parcel' -and ($x.WhyNot -join ' ') -like '*3 cm deep is over 2.5 cm*' }
$x = Q 300 @(2, 30, 20)
Test-It 'Sizes in any order (2 x 30 x 20) are turned to fit' { $x.Format -eq 'Large letter' }
$x = Q 100 $null 'USA'
Test-It '100 g letter to USA: World 3, 3.60' { $x.Zone -eq 'World 3' -and $x.Rows[0].Price -eq 3.60 }
$x = Q 90 @(20, 15, 5) 'Australia'
Test-It '90 g parcel to Australia: World 2, parcel 100 g band 16.25 PO' { $x.Format -eq 'Parcel' -and $x.Rows[0].Price -eq 16.25 }
$x = Q 90 @(20, 15, 5) 'Australia' -Online
Test-It '90 g parcel to Australia online: 10.80' { $x.Rows[0].Price -eq 10.80 }
$x = Q 90 @(20, 15, 5) 'Spain'
Test-It '90 g parcel to Spain: Europe 2, same as 250 g (9.80)' { $x.Zone -eq 'Europe 2' -and $x.Rows[0].Price -eq 9.80 }
$x = Q 1800 @(40, 30, 10) 'Canada' -Online
Test-It '1.8 kg parcel to Canada online: World 1, 29.45' { $x.Zone -eq 'World 1' -and $x.Rows[0].Price -eq 29.45 }
$x = Q 1000 @(50, 30, 20) 'Germany'
Test-It '50+30+20 = 100 cm: too big for International Standard' { $x.Problem -like 'Too big for International Standard*100 cm*' }
$x = Q 2500 $null 'Germany'
Test-It '2.5 kg abroad: too heavy for International Standard' { $x.Problem -like 'Too heavy for International Standard*' }
$x = Q 500 @(30, 20, 2) 'Jersey'
Test-It 'Jersey is priced as the UK' { $x.Zone -eq 'UK' -and (Get-Row $x '2nd Class').Price -eq 2.40 }
Test-It 'International has no tracked service' { (Q 300 $null 'France').CheapestTracked -eq $null }

Write-Host 'Typing' -ForegroundColor Cyan
Test-It '"1.5" kg is 1500 g' { (ConvertTo-Grams '1.5' 'kg').Grams -eq 1500 }
Test-It '"1,500" g is 1500 g' { (ConvertTo-Grams '1,500' 'g').Grams -eq 1500 }
Test-It '"2kg" typed in the g box is 2000 g' { (ConvertTo-Grams '2kg' 'g').Grams -eq 2000 }
Test-It '"abc" is an error' { [bool](ConvertTo-Grams 'abc' 'g').Error }
Test-It 'Blank sizes give no sizes' { $null -eq (ConvertTo-Dimensions '' ' ' '').Dims }
Test-It 'One blank size counts as 0 with a note' { $r = ConvertTo-Dimensions '30' '20' ''; $r.Dims[2] -eq 0 -and $r.Note -like '*depth*' }

Write-Host 'The country list' -ForegroundColor Cyan
Test-It 'No country is in two zones' {
    $all = foreach ($z in $p.countries.PSObject.Properties) { @($z.Value) }
    $dupes = $all | Group-Object | Where-Object Count -GT 1
    if ($dupes) { Write-Host "    in two zones: $($dupes.Name -join ', ')" }
    -not $dupes
}
Test-It 'Every zone has prices' { @($p.countries.PSObject.Properties.Name | Where-Object { @($p.international.zones) -notcontains $_ }).Count -eq 0 }

Test-It 'Zones: Spain Europe 2, Norway Europe 3, Singapore World 2, Canada World 1, USA World 3' {
    (Get-Zone $p 'Spain') -eq 'Europe 2' -and (Get-Zone $p 'Norway (incl. Spitzbergen)') -eq 'Europe 3' -and (Get-Zone $p 'Singapore') -eq 'World 2' -and
    (Get-Zone $p 'Canada') -eq 'World 1' -and (Get-Zone $p 'USA') -eq 'World 3'
}
Test-It 'Zones: Ireland and Corsica Europe 1, Canary Islands Europe 2, Laos and Macao World 2, Vanuatu World 1' {
    (Get-Zone $p 'Republic of Ireland') -eq 'Europe 1' -and (Get-Zone $p 'Corsica') -eq 'Europe 1' -and (Get-Zone $p 'Canary Islands') -eq 'Europe 2' -and
    (Get-Zone $p 'Laos') -eq 'World 2' -and (Get-Zone $p 'Macao') -eq 'World 2' -and (Get-Zone $p 'Vanuatu') -eq 'World 1'
}
Test-It 'Every name in Europe 1-3, World 2 and World 3 is Royal Mail''s count (6, 27, 29, 30, 1)' {
    @($p.countries.'Europe 1').Count -eq 6 -and @($p.countries.'Europe 2').Count -eq 27 -and @($p.countries.'Europe 3').Count -eq 29 -and @($p.countries.'World 2').Count -eq 30 -and @($p.countries.'World 3').Count -eq 1
}

Test-It 'Everyday names: US, America, United States find USA; Ireland, Holland, Czechia, Palau, Vatican find Royal Mail''s names' {
    $pl = Get-Destinations $p
    $first = { param($q) @(Find-Destinations $p $pl $q)[0].Name }
    (& $first 'US') -eq 'USA' -and (& $first 'America') -eq 'USA' -and (& $first 'United States') -eq 'USA' -and (& $first 'Ireland') -eq 'Republic of Ireland' -and
    (& $first 'Holland') -eq 'Netherlands' -and (& $first 'Czechia') -eq 'Czech Republic' -and (& $first 'Palau') -eq 'Belau (Palau)' -and (& $first 'Vatican') -eq 'Vatican City State' -and
    (& $first 'fra') -eq 'France' -and (& $first 'United Kingdom') -eq 'United Kingdom'
}
Test-It 'Every everyday name belongs to a place in the list' {
    $all = @($p.ukPriced) + @(foreach ($z in $p.countries.PSObject.Properties) { @($z.Value) })
    @($p.otherNames.PSObject.Properties.Name | Where-Object { $all -notcontains $_ }).Count -eq 0
}
Write-Host 'Out-of-date note' -ForegroundColor Cyan
Test-It 'Prices from 2026-10-05: no note on 2026-12-08' { -not (Get-PricesAge $p ([datetime]'2026-12-08')).MaybeOld }
Test-It 'Prices from 2026-10-05: no note on 2027-03-31' { -not (Get-PricesAge $p ([datetime]'2027-03-31')).MaybeOld }
Test-It 'Prices from 2026-10-05: note from 2027-04-01 (and on 2027-04-02)' { (Get-PricesAge $p ([datetime]'2027-04-01')).MaybeOld -and (Get-PricesAge $p ([datetime]'2027-04-02')).MaybeOld }
Test-It 'Prices from 1 April 2027: no note until 1 October 2027' {
    $q = [pscustomobject]@{ pricesFrom = '1 April 2027'; pricesFromDate = '2027-04-01' }
    -not (Get-PricesAge $q ([datetime]'2027-09-30')).MaybeOld -and (Get-PricesAge $q ([datetime]'2027-10-01')).MaybeOld
}
Test-It 'No pricesFromDate: pricesFrom text is read instead' { $q = [pscustomobject]@{ pricesFrom = '5 October 2026' }; (Get-PricesAge $q ([datetime]'2027-04-02')).MaybeOld }
Test-It 'A date it cannot read gives no note' { $q = [pscustomobject]@{ pricesFrom = 'autumn' }; -not (Get-PricesAge $q ([datetime]'2030-01-01')).MaybeOld }
Write-Host ''
Write-Host ("{0} passed, {1} failed" -f $script:Pass, $script:Fail) -ForegroundColor $(if ($script:Fail) { 'Red' } else { 'Green' })
exit $script:Fail
