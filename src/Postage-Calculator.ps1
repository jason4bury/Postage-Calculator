<#
.SYNOPSIS
    Postage Calculator - Work out the cheapest way to post a letter or parcel with Royal Mail.

.DESCRIPTION
    PowerShell/WPF tool for working out UK Royal Mail postage prices.

    Type the weight (and the size, if you know it), pick where it's going (the UK or a country)
    and whether you're buying at the Post Office (or with stamps) or online. It works out which
    Royal Mail size it is (letter, large letter, small or medium parcel; abroad: letter, large
    letter or parcel), says plainly if it's too big or too heavy and why, and lists every service
    that takes it, cheapest first, with the speed and compensation cover. Click a row to copy the
    price. The Prices tab shows the full price lists. No internet needed.

    Project layout (house style):
        <project>\Source\               the git repo (this script is in Source\src\)
        <project>\Source\src\           this script, Postage-Prices.ps1 (the sums) and prices.json
        <project>\Source\assets\        icon (.ico) and logo (.png)
        <project>\Source\tools\         Make-Icon.ps1 and Test-Prices.ps1 (not part of the release)
        <project>\Builds\               "Postage Calculator v<version>\" release folders, their zips and
                                        "Postage Calculator.lnk", made by Build.cmd (no exe)
    Settings: %APPDATA%\Postage Calculator. A prices.json there is used instead of the built-in one.

.NOTES
    Author:    Jason Rhodes
    Copyright: (c) 2026 Jason Rhodes - MIT licence (see LICENSE)
    Prices:    Royal Mail's published prices, typed into prices.json. Not connected with Royal Mail.
    Version:   see $script:AppVersion below and CHANGELOG.md
    Runs in Windows PowerShell 5.1 on an STA thread (WPF needs it).
#>

#Requires -Version 5.1

$ErrorActionPreference = 'Stop'

# The version lives here and in CHANGELOG.md; Build.cmd stops if they disagree.
# Two-digit minor: 1.00, 1.01 ... 1.10. The release folder is "Postage Calculator v<version>".
$script:AppName     = 'Postage Calculator'
$script:AppVersion  = '1.04'
$script:Description = 'PowerShell/WPF tool for working out UK Royal Mail postage prices'
$script:Copyright   = 'Copyright (c) 2026 Jason Rhodes'
$script:RepoUrl     = 'https://github.com/jason4bury/Postage-Calculator'
$script:IsPrivate   = $false   # private tools keep their data in <project>\Data, inside the vault
$script:AppId       = 'jason4bury.Postage-Calculator'   # taskbar ID; the shortcut made by New-PostageCalculatorShortcut.ps1 uses the same one

# The app's one colour, fixed at build time (no colour setting in the app). Change it here only;
# the light and dark shades are worked out from it. tools\Make-Icon.ps1 -Colour draws the icon to match.
$script:AccentColour = '#C8102E'   # Pillar-box red (chosen at build time; no colour setting in the app)
if ($env:PC_PREVIEW_ACCENT -match '^#[0-9A-Fa-f]{6}$') { $script:AccentColour = $env:PC_PREVIEW_ACCENT }   # only for making colour previews

# ---------------------------------------------------------------------------
#  Where is everything? No exe: this script runs from Source\src\ (while
#  developing) or from a release folder, Builds\Postage Calculator v<version>\ (or
#  wherever the release zip was unpacked), with assets\ beside it.
# ---------------------------------------------------------------------------
# WPF needs an STA thread. Started any other way, restart in Windows PowerShell with -STA.
if ([Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') {
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    Start-Process -FilePath $ps -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-WindowStyle', 'Hidden', '-File', "`"$PSCommandPath`"")
    return
}

# One taskbar button with the tool's own icon (not PowerShell's), and pinning it pins the tool.
try {
    Add-Type -Namespace 'HomeTool' -Name 'Shell' -MemberDefinition '[DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string appId);'
    [void][HomeTool.Shell]::SetCurrentProcessExplicitAppUserModelID($script:AppId)
} catch { Write-Verbose "No taskbar ID: $($_.Exception.Message)" }

$script:ProgramDir = Split-Path -Parent $PSCommandPath
function Find-Beside([string]$Name) {
    <# A folder beside the script (release folder) or one up from it (Source\src while developing). #>
    $hit = @((Join-Path $script:ProgramDir $Name), (Join-Path (Split-Path -Parent $script:ProgramDir) $Name)) |
        Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if ($hit) { return $hit }
    return (Join-Path $script:ProgramDir $Name)
}
$script:AssetsDir = Find-Beside 'assets'

function Get-DataDir {
    <# Public tools: %APPDATA%\<App Name>. Never inside Source\ (keeps personal data out of git) or a
       release folder (each version has its own). PC_DATA_DIR overrides it (for tests). #>
    if ($env:PC_DATA_DIR) { return $env:PC_DATA_DIR }
    if (-not $script:IsPrivate) { return (Join-Path $env:APPDATA $script:AppName) }
    $up = Split-Path -Parent $script:ProgramDir
    if (@('Source', 'Builds') -contains (Split-Path -Leaf $up)) { return (Join-Path (Split-Path -Parent $up) 'Data') }
    return (Join-Path $script:ProgramDir 'Data')
}
$script:DataDir      = Get-DataDir
$script:SettingsPath = Join-Path $script:DataDir 'settings.json'
$script:LogPath      = Join-Path $script:DataDir "$($script:AppName).log"
if (-not (Test-Path -LiteralPath $script:DataDir)) { New-Item -ItemType Directory -Path $script:DataDir -Force | Out-Null }

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml, System.Windows.Forms

# ---------------------------------------------------------------------------
#  Small helpers
# ---------------------------------------------------------------------------
function Write-AppLog {
    param([string]$Message)
    try { Add-Content -LiteralPath $script:LogPath -Value ('{0}  {1}' -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'), $Message) -Encoding UTF8 }
    catch { Write-Verbose "Couldn't write the log: $($_.Exception.Message)" }
}

function Get-AssetImage {
    <# A frozen image for a WPF Image or window Icon, or $null if the asset is missing. #>
    param([string]$Name)
    $path = Join-Path $script:AssetsDir $Name
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    if ($Name -like '*.ico') { return [Windows.Media.Imaging.BitmapFrame]::Create((New-Object IO.MemoryStream (, [IO.File]::ReadAllBytes($path))), 'None', 'OnLoad') }   # every size of the .ico, so the taskbar and title bar get a sharp, full-size icon
    $img = New-Object Windows.Media.Imaging.BitmapImage
    $img.BeginInit()
    $img.StreamSource = New-Object IO.MemoryStream (, [IO.File]::ReadAllBytes($path))
    $img.CacheOption = 'OnLoad'
    $img.EndInit(); $img.Freeze()
    return $img
}


function Get-AppSetting {
    <# Settings from settings.json in the data folder, with the defaults for anything unset. #>
    $s = [ordered]@{
        Look        = 'System'           # Light, Dark or System (the same as Windows)
        Destination = 'United Kingdom'   # where it was going last time
        BuyAt       = 'PostOffice'       # PostOffice (or stamps) or Online
        Unit        = 'g'                # g or kg for the weight
        Window      = ''                 # where the window was last: left,top,width,height,maximised
    }
    if (Test-Path -LiteralPath $script:SettingsPath) {
        try {
            $j = Get-Content -LiteralPath $script:SettingsPath -Raw -Encoding UTF8 | ConvertFrom-Json
            foreach ($p in $j.PSObject.Properties) { if ($s.Contains($p.Name)) { $s[$p.Name] = [string]$p.Value } }
        } catch { Write-AppLog "settings.json couldn't be read: $($_.Exception.Message)" }
    }
    if ($s.BuyAt -notin 'PostOffice', 'Online') { $s.BuyAt = 'PostOffice' }
    if ($s.Unit -notin 'g', 'kg') { $s.Unit = 'g' }
    return $s
}

function Save-AppSetting {
    try { ConvertTo-Json -InputObject ([pscustomobject]$script:Settings) -Depth 3 | Set-Content -LiteralPath $script:SettingsPath -Encoding UTF8 }
    catch { Write-AppLog "settings.json couldn't be saved: $($_.Exception.Message)" }
}

# ---------------------------------------------------------------------------
#  Look: Light, Dark or System (follow Windows, the default), used from the next start.
#  The colour is $script:AccentColour at the top; there is no colour setting.
# ---------------------------------------------------------------------------
$script:Settings = Get-AppSetting
function Test-DarkLook {
    switch ($script:Settings.Look) {
        'Dark' { return $true }
        'Light' { return $false }
        default {
            try { return ([int](Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name AppsUseLightTheme -ErrorAction Stop).AppsUseLightTheme -eq 0) }
            catch { return $false }  # deliberate: the Windows light/dark setting cannot be read, so the light look
        }
    }
}
$script:Dark = Test-DarkLook
function Get-Mix([string]$A, [string]$B, [double]$Part) {
    <# Colour A mixed with colour B: Part 0 is all B, 1 is all A. #>
    $ca = [Windows.Media.ColorConverter]::ConvertFromString($A); $cb = [Windows.Media.ColorConverter]::ConvertFromString($B)
    $m = { param($x, $y) [byte][Math]::Round($x * $Part + $y * (1 - $Part)) }
    return '#{0:X2}{1:X2}{2:X2}' -f (& $m $ca.R $cb.R), (& $m $ca.G $cb.G), (& $m $ca.B $cb.B)
}
$tint = if ($script:Dark) {
    @{ Accent = (Get-Mix $script:AccentColour '#FFFFFF' 0.55); Select = (Get-Mix $script:AccentColour '#121418' 0.45); Hover = (Get-Mix $script:AccentColour '#121418' 0.22); Band = (Get-Mix $script:AccentColour '#121418' 0.16) }
} else {
    @{ Accent = $script:AccentColour; Select = (Get-Mix $script:AccentColour '#FFFFFF' 0.16); Hover = (Get-Mix $script:AccentColour '#FFFFFF' 0.07); Band = (Get-Mix $script:AccentColour '#FFFFFF' 0.12) }
}
$script:Palette = if ($script:Dark) {
    @{ Page = '#121418'; Card = '#1A1D23'; Line = '#2C313A'; ScrollThumb = '#2C313A'; Ink = '#E6E9EF'; Soft = '#9AA2B1'; AccentInk = '#FFFFFF'
       Field = '#101216'; Good = '#4CC38A'; Warn = '#E8A93E'; Bad = '#F07178'; Gold = '#F2B33D' }
} else {
    @{ Page = '#F4F5F8'; Card = '#FFFFFF'; Line = '#D9DCE4'; ScrollThumb = '#868C99'; Ink = '#1B1F27'; Soft = '#5A6170'; AccentInk = '#FFFFFF'
       Field = '#FFFFFF'; Good = '#1E8A57'; Warn = '#9A5B00'; Bad = '#B3261E'; Gold = '#B7791F' }
}
foreach ($k in $tint.Keys) { $script:Palette[$k] = $tint[$k] }
$script:Palette['Fill'] = $script:AccentColour   # buttons and ticks: the full colour in both looks, so white text on it stays readable
$script:BrushConv = New-Object Windows.Media.BrushConverter
function Get-Brush([string]$Key) { return $script:BrushConv.ConvertFromString($script:Palette[$Key]) }

function Set-TitleBar([Windows.Window]$Window) {
    <# A dark title bar in the dark look (Windows 10 20H1 and later; older Windows ignores it). #>
    if (-not $script:Dark) { return }
    try {
        if (-not ('PcDwm' -as [type])) { Add-Type -Namespace '' -Name 'PcDwm' -MemberDefinition '[DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(System.IntPtr h, int a, ref int v, int s);' }
        $h = (New-Object Windows.Interop.WindowInteropHelper $Window).EnsureHandle()
        $on = 1; [void][PcDwm]::DwmSetWindowAttribute($h, 20, [ref]$on, 4)
    } catch { Write-Verbose 'no dark title bar' }
}

function Expand-Xaml([string]$Xaml) {
    <# Puts the look's colours into a window's XAML ({Page}, {Ink} ...) and the shared styles in place of STYLES. #>
    $Xaml = $Xaml.Replace('STYLES', $script:Styles)
    foreach ($k in $script:Palette.Keys) { $Xaml = $Xaml.Replace("{$k}", $script:Palette[$k]) }
    return $Xaml
}

function New-XamlWindow {
    param([Parameter(Mandatory)][string]$Xaml, [Windows.Window]$Owner)
    $w = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml](Expand-Xaml $Xaml))))
    if ($Owner) { $w.Owner = $Owner; $w.Icon = $Owner.Icon; $w.Topmost = $Owner.Topmost }
    elseif ($script:AppIcon) { $w.Icon = $script:AppIcon }
    $w.Add_SourceInitialized({ Set-TitleBar $this })
    return $w
}
$script:AppIcon = Get-AssetImage 'Postage-Calculator.ico'

# Shared styles: rounded buttons (normal and accent), slim scroll bars (as the Home Launcher's), text
# boxes, tick boxes, round choice buttons, drop-down lists, list rows and menus.
$script:Styles = @'
    <Style TargetType="Button">
      <Setter Property="Foreground" Value="{Ink}"/><Setter Property="Background" Value="{Card}"/><Setter Property="BorderBrush" Value="{Line}"/>
      <Setter Property="Padding" Value="14,6"/><Setter Property="Margin" Value="0,0,8,0"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Border x:Name="B" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="6" Padding="{TemplateBinding Padding}" RenderTransformOrigin="0.5,0.5">
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="{Hover}"/></Trigger>
          <Trigger Property="IsPressed" Value="True">
            <Setter TargetName="B" Property="Background" Value="{Select}"/><Setter TargetName="B" Property="BorderBrush" Value="{Accent}"/>
            <Setter TargetName="B" Property="RenderTransform"><Setter.Value><ScaleTransform ScaleX="0.96" ScaleY="0.96"/></Setter.Value></Setter>
          </Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Opacity" Value="0.5"/></Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Accent" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
      <Setter Property="Background" Value="{Fill}"/><Setter Property="Foreground" Value="{AccentInk}"/><Setter Property="BorderBrush" Value="{Fill}"/><Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Border x:Name="B" Background="{TemplateBinding Background}" BorderThickness="0" CornerRadius="6" Padding="{TemplateBinding Padding}" RenderTransformOrigin="0.5,0.5">
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Opacity" Value="0.88"/></Trigger>
          <Trigger Property="IsPressed" Value="True">
            <Setter TargetName="B" Property="Opacity" Value="0.7"/>
            <Setter TargetName="B" Property="RenderTransform"><Setter.Value><ScaleTransform ScaleX="0.96" ScaleY="0.96"/></Setter.Value></Setter>
          </Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Opacity" Value="0.45"/></Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Small" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
      <Setter Property="Padding" Value="9,4"/><Setter Property="Margin" Value="0,0,6,0"/><Setter Property="FontSize" Value="13"/>
    </Style>
    <Style x:Key="BuThumb" TargetType="Thumb">
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Thumb">
        <Border x:Name="T" CornerRadius="4" Background="{ScrollThumb}"/>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="T" Property="Background" Value="{Soft}"/></Trigger>
          <Trigger Property="IsDragging" Value="True"><Setter TargetName="T" Property="Background" Value="{Accent}"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="BuPage" TargetType="RepeatButton">
      <Setter Property="Focusable" Value="False"/><Setter Property="IsTabStop" Value="False"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RepeatButton"><Border Background="Transparent"/></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="ScrollBar">
      <Setter Property="Background" Value="Transparent"/>
      <Style.Triggers>
        <Trigger Property="Orientation" Value="Vertical">
          <Setter Property="Width" Value="12"/><Setter Property="MinWidth" Value="12"/>
          <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ScrollBar">
            <Grid Background="Transparent">
              <Track x:Name="PART_Track" IsDirectionReversed="True" Width="6" HorizontalAlignment="Center" Margin="0,3">
                <Track.DecreaseRepeatButton><RepeatButton Style="{StaticResource BuPage}" Command="ScrollBar.PageUpCommand"/></Track.DecreaseRepeatButton>
                <Track.Thumb><Thumb Style="{StaticResource BuThumb}"/></Track.Thumb>
                <Track.IncreaseRepeatButton><RepeatButton Style="{StaticResource BuPage}" Command="ScrollBar.PageDownCommand"/></Track.IncreaseRepeatButton>
              </Track>
            </Grid>
            <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="PART_Track" Property="Width" Value="9"/></Trigger></ControlTemplate.Triggers>
          </ControlTemplate></Setter.Value></Setter>
        </Trigger>
        <Trigger Property="Orientation" Value="Horizontal">
          <Setter Property="Height" Value="12"/><Setter Property="MinHeight" Value="12"/>
          <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ScrollBar">
            <Grid Background="Transparent">
              <Track x:Name="PART_Track" Height="6" VerticalAlignment="Center" Margin="3,0">
                <Track.DecreaseRepeatButton><RepeatButton Style="{StaticResource BuPage}" Command="ScrollBar.PageLeftCommand"/></Track.DecreaseRepeatButton>
                <Track.Thumb><Thumb Style="{StaticResource BuThumb}"/></Track.Thumb>
                <Track.IncreaseRepeatButton><RepeatButton Style="{StaticResource BuPage}" Command="ScrollBar.PageRightCommand"/></Track.IncreaseRepeatButton>
              </Track>
            </Grid>
            <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="PART_Track" Property="Height" Value="9"/></Trigger></ControlTemplate.Triggers>
          </ControlTemplate></Setter.Value></Setter>
        </Trigger>
      </Style.Triggers>
    </Style>
    <Style TargetType="TextBox">
      <Setter Property="Background" Value="{Field}"/><Setter Property="Foreground" Value="{Ink}"/><Setter Property="BorderBrush" Value="{Line}"/>
      <Setter Property="CaretBrush" Value="{Ink}"/><Setter Property="Padding" Value="8,0"/><Setter Property="VerticalContentAlignment" Value="Center"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="TextBox">
        <Border x:Name="B" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="6">
          <ScrollViewer x:Name="PART_ContentHost" Margin="{TemplateBinding Padding}" VerticalAlignment="{TemplateBinding VerticalContentAlignment}"/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="{Accent}"/></Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Opacity" Value="0.5"/></Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="CheckBox">
      <Setter Property="Foreground" Value="{Ink}"/><Setter Property="Margin" Value="0,8,0,0"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="CheckBox">
        <StackPanel Orientation="Horizontal" Background="Transparent">
          <Border x:Name="Box" Width="18" Height="18" CornerRadius="4" Background="{Field}" BorderBrush="{Line}" BorderThickness="1" VerticalAlignment="Center">
            <TextBlock x:Name="Tick" Text="&#xE73E;" FontFamily="Segoe MDL2 Assets" FontSize="11" Foreground="{AccentInk}" HorizontalAlignment="Center" VerticalAlignment="Center" Visibility="Collapsed"/>
          </Border>
          <ContentPresenter Margin="10,0,0,0" VerticalAlignment="Center"/>
        </StackPanel>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Box" Property="BorderBrush" Value="{Accent}"/></Trigger>
          <Trigger Property="IsChecked" Value="True">
            <Setter TargetName="Box" Property="Background" Value="{Fill}"/><Setter TargetName="Box" Property="BorderBrush" Value="{Fill}"/>
            <Setter TargetName="Tick" Property="Visibility" Value="Visible"/>
          </Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.5"/></Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="ComboToggle" TargetType="ToggleButton">
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ToggleButton">
        <Border x:Name="B" Background="{Field}" BorderBrush="{Line}" BorderThickness="1" CornerRadius="6">
          <TextBlock Text="&#xE70D;" FontFamily="Segoe MDL2 Assets" FontSize="10" Foreground="{Soft}" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,12,0"/>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="{Accent}"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="ComboBox">
      <Setter Property="Foreground" Value="{Ink}"/><Setter Property="Height" Value="32"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ComboBox">
        <Grid>
          <ToggleButton Style="{StaticResource ComboToggle}" Focusable="False" ClickMode="Press"
                        IsChecked="{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}"/>
          <ContentPresenter Content="{TemplateBinding SelectionBoxItem}" Margin="10,0,32,0" VerticalAlignment="Center" IsHitTestVisible="False"/>
          <Popup IsOpen="{TemplateBinding IsDropDownOpen}" Placement="Bottom" AllowsTransparency="True" Focusable="False" PopupAnimation="Fade">
            <Border Background="{Card}" BorderBrush="{Line}" BorderThickness="1" CornerRadius="6" Padding="4" Margin="0,4,0,0"
                    MinWidth="{Binding ActualWidth, RelativeSource={RelativeSource TemplatedParent}}">
              <ScrollViewer MaxHeight="420" VerticalScrollBarVisibility="Auto"><ItemsPresenter/></ScrollViewer>
            </Border>
          </Popup>
        </Grid>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="ComboBoxItem">
      <Setter Property="Foreground" Value="{Ink}"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ComboBoxItem">
        <Border x:Name="B" Background="Transparent" Padding="10,7" CornerRadius="4"><ContentPresenter/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsHighlighted" Value="True"><Setter TargetName="B" Property="Background" Value="{Hover}"/></Trigger>
          <Trigger Property="IsSelected" Value="True"><Setter TargetName="B" Property="Background" Value="{Select}"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="ListBoxItem">
      <Setter Property="Padding" Value="0"/><Setter Property="HorizontalContentAlignment" Value="Stretch"/><Setter Property="Foreground" Value="{Ink}"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ListBoxItem">
        <Border x:Name="B" Background="Transparent" Padding="10,6" CornerRadius="6" Margin="0,0,0,2"><ContentPresenter/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="{Hover}"/></Trigger>
          <Trigger Property="IsSelected" Value="True"><Setter TargetName="B" Property="Background" Value="{Select}"/></Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="ContextMenu">
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ContextMenu">
        <Border Background="{Card}" BorderBrush="{Line}" BorderThickness="1" CornerRadius="6" Padding="4"><StackPanel IsItemsHost="True"/></Border>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="MenuItem">
      <Setter Property="Foreground" Value="{Ink}"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="MenuItem">
        <Border x:Name="B" Background="Transparent" Padding="12,7" CornerRadius="4"><ContentPresenter ContentSource="Header"/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsHighlighted" Value="True"><Setter TargetName="B" Property="Background" Value="{Hover}"/></Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.5"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Card" TargetType="Border">
      <Setter Property="Background" Value="{Card}"/><Setter Property="BorderBrush" Value="{Line}"/><Setter Property="BorderThickness" Value="1"/><Setter Property="CornerRadius" Value="8"/>
    </Style>
    <Style TargetType="RadioButton">
      <Setter Property="Foreground" Value="{Ink}"/><Setter Property="Margin" Value="0,8,0,0"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RadioButton">
        <StackPanel Orientation="Horizontal" Background="Transparent">
          <Border x:Name="Ring" Width="18" Height="18" CornerRadius="9" Background="{Field}" BorderBrush="{Line}" BorderThickness="1" VerticalAlignment="Center">
            <Ellipse x:Name="Dot" Width="8" Height="8" Fill="{AccentInk}" Visibility="Collapsed"/>
          </Border>
          <ContentPresenter Margin="10,0,0,0" VerticalAlignment="Center"/>
        </StackPanel>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Ring" Property="BorderBrush" Value="{Accent}"/></Trigger>
          <Trigger Property="IsChecked" Value="True">
            <Setter TargetName="Ring" Property="Background" Value="{Fill}"/><Setter TargetName="Ring" Property="BorderBrush" Value="{Fill}"/>
            <Setter TargetName="Dot" Property="Visibility" Value="Visible"/>
          </Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Section" TargetType="TextBlock">
      <Setter Property="FontSize" Value="13"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Foreground" Value="{Accent}"/><Setter Property="Margin" Value="0,18,0,6"/>
    </Style>
'@

#region MESSAGES
# ---------------------------------------------------------------------------
#  Messages and questions in the app's own look (not Windows' grey MessageBox)
# ---------------------------------------------------------------------------
$script:MessageXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        SizeToContent="Height" Width="500" ResizeMode="NoResize" ShowInTaskbar="False" WindowStartupLocation="CenterOwner"
        FontFamily="Segoe UI" FontSize="14" Background="{Card}" Foreground="{Ink}">
  <Window.Resources>
STYLES
  </Window.Resources>
  <StackPanel Margin="22,18,22,16">
    <TextBlock x:Name="MsgText" TextWrapping="Wrap" LineHeight="21"/>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,18,0,0">
      <Button x:Name="MsgYes" Style="{StaticResource Accent}" MinWidth="84" IsDefault="True"/>
      <Button x:Name="MsgNo" MinWidth="84" Margin="0" IsCancel="True"/>
    </StackPanel>
  </StackPanel>
</Window>
'@

function Show-AppMessage {
    <# A message, or a question (with -NoText: $true for the first button). #>
    param([Parameter(Mandatory)][string]$Text, [string]$Title = $script:AppName, [string]$YesText = 'OK', [string]$NoText,
          [Windows.Window]$Owner = $script:Window)
    $w = New-XamlWindow $script:MessageXaml $Owner
    if (-not $Owner) { $w.WindowStartupLocation = 'CenterScreen' }
    $w.Title = $Title
    $w.FindName('MsgText').Text = $Text
    $yes = $w.FindName('MsgYes'); $no = $w.FindName('MsgNo')
    $yes.Content = $YesText
    if ($NoText) { $no.Content = $NoText } else { $no.Visibility = 'Collapsed'; $yes.Margin = '0'; $yes.IsCancel = $true }
    $script:MsgAnswer = $false
    $yes.Add_Click({ $script:MsgAnswer = $true; [Windows.Window]::GetWindow($this).Close() })
    $no.Add_Click({ [Windows.Window]::GetWindow($this).Close() })
    [void]$w.ShowDialog()
    return $script:MsgAnswer
}
#endregion MESSAGES

# The sums live in Postage-Prices.ps1 beside this script (tools\Test-Prices.ps1 checks them).
. (Join-Path $script:ProgramDir 'Postage-Prices.ps1')

$script:PriceCredit = 'Prices and zones are Royal Mail''s published ones, typed into prices.json. Postage Calculator isn''t connected with or endorsed by Royal Mail: check with Royal Mail before you rely on a price.'

#region ABOUT-BOX
# ---------------------------------------------------------------------------
#  About box (house style): logo, name, version, the one-line description,
#  the copyright and MIT licence, the repo link and where settings live.
# ---------------------------------------------------------------------------
$script:AboutXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        SizeToContent="WidthAndHeight" ResizeMode="NoResize" ShowInTaskbar="False" WindowStartupLocation="CenterOwner"
        FontFamily="Segoe UI" FontSize="13" Background="{Card}" Foreground="{Ink}">
  <Window.Resources>
STYLES
  </Window.Resources>
  <StackPanel Margin="22" MaxWidth="480">
    <StackPanel Orientation="Horizontal">
      <Image x:Name="AboutLogo" Width="64" Height="64" Margin="0,0,16,0" RenderOptions.BitmapScalingMode="HighQuality"/>
      <StackPanel VerticalAlignment="Center">
        <TextBlock x:Name="AboutName" FontSize="20" FontWeight="SemiBold" TextWrapping="Wrap"/>
        <TextBlock x:Name="AboutVersion" Foreground="{Soft}"/>
      </StackPanel>
    </StackPanel>
    <TextBlock x:Name="AboutDescription" TextWrapping="Wrap" Margin="0,14,0,0"/>
    <TextBlock x:Name="AboutList" TextWrapping="Wrap" Margin="0,10,0,0" Foreground="{Soft}"/>
    <TextBlock x:Name="AboutData" TextWrapping="Wrap" Margin="0,10,0,0" Foreground="{Soft}"/>
    <TextBlock Margin="0,10,0,0"><Hyperlink x:Name="AboutRepo" Foreground="{Accent}"><Run x:Name="AboutRepoText"/></Hyperlink></TextBlock>
    <TextBlock x:Name="AboutCopyright" Margin="0,4,0,0" Foreground="{Soft}"/>
    <Button x:Name="AboutClose" Content="Close" HorizontalAlignment="Right" MinWidth="80" Margin="0,16,0,0" IsDefault="True" IsCancel="True"/>
  </StackPanel>
</Window>
'@

function Show-About {
    param([Windows.Window]$Owner)
    $w = New-XamlWindow $script:AboutXaml $Owner
    $w.Title = "About $script:AppName"
    $w.FindName('AboutLogo').Source       = Get-AssetImage 'Postage-Calculator.png'
    $w.FindName('AboutName').Text         = $script:AppName
    $w.FindName('AboutVersion').Text      = "Version $script:AppVersion  " + [char]0x00B7 + "  prices from $($script:Prices.pricesFrom)"
    $w.FindName('AboutDescription').Text  = $script:Description
    $w.FindName('AboutList').Text         = $script:PriceCredit
    $w.FindName('AboutData').Text         = "Your settings (and your own prices file, if you make one): $script:DataDir"
    $w.FindName('AboutRepoText').Text     = $script:RepoUrl
    $w.FindName('AboutRepo').NavigateUri  = [Uri]$script:RepoUrl
    $w.FindName('AboutRepo').Add_RequestNavigate({ param($s, $e) Start-Process $e.Uri.AbsoluteUri; $e.Handled = $true })
    $w.FindName('AboutCopyright').Text    = "$script:Copyright  " + [char]0x00B7 + '  MIT licence'
    $w.FindName('AboutClose').Add_Click({ [Windows.Window]::GetWindow($this).Close() })
    [void]$w.ShowDialog()
}
#endregion ABOUT-BOX

# ---------------------------------------------------------------------------
#  Help
# ---------------------------------------------------------------------------
$script:HelpText = @'
=== Getting started
## What it does
Postage Calculator works out what it costs to post a letter or parcel with Royal Mail, in the UK or abroad. Type the weight, and the size if you know it, and pick where it's going. It tells you which Royal Mail size it is, and lists every service that takes it, cheapest first, with how fast it is and how much compensation cover comes with it. Nothing is needed from the internet.
The Work it out tab (the one it opens on) is where you put in the letter or parcel; the Prices tab has the price lists.
## Please note
The prices are Royal Mail's published ones, typed in by hand. Postage Calculator isn't connected with Royal Mail, so check with Royal Mail or the Post Office before you rely on a price.

=== Working it out
## Weight
Type the weight and pick g or kg beside it. You can also type the unit, such as 1.5kg or 300g. Weigh it in its packaging: Royal Mail prices go by the weight of the whole thing.
## Size
Length, width and depth in cm are optional, but they decide the size:
- a letter up to 24 x 16.5 x 0.5 cm,
- a large letter up to 35.3 x 25 x 2.5 cm,
- a small parcel up to 45 x 35 x 16 cm,
- and a medium parcel up to 61 x 46 x 46 cm.
Type them any way round: the app turns it to fit. With no size, it's priced as the smallest size that takes the weight, so add the size to be sure. A box left empty counts as 0 cm. Clear weight and size empties the weight and size boxes, ready for the next one, and keeps where it's going.
If it's too big or too heavy for every Royal Mail size, it says so and why, for example "70 cm long is over 61 cm".
## Where it's going
Type in the Where to? box to find a country, then click it. Everyday names work too, such as US or America for the USA, Ireland, Holland or Czechia; the list shows Royal Mail's own names. The United Kingdom is at the top; Jersey, Guernsey, Alderney, Sark and the Isle of Man are priced as the UK too.
Abroad, Royal Mail puts each country in a zone (Europe 1, 2 or 3, or World 1, 2 or 3), and the zone sets the price. The zone for each country comes from Royal Mail's zone list as it stood when these prices were put in; if Royal Mail's own website says otherwise, Royal Mail is right.
Abroad, the app prices International Standard: a letter up to 100 g, a large letter up to 750 g, or a parcel up to 2 kg with no side over 60 cm and length + width + depth no more than 90 cm.
## Post Office or online
Pick At the Post Office or with stamps if you'll buy the postage over the counter or with stamps, or Online if you'll buy it on Royal Mail's website or Click & Drop and print the label. Many parcel prices are cheaper online. Bought online, Tracked 24 and Tracked 48 take large letters up to 1 kg (750 g at the Post Office).
## The answer
At the top of the answer is the size it is, with the size's limits and why it isn't a smaller size. Under that is the cheapest service, and the cheapest one with tracking.
- The list shows every service that takes it: the price, the size Royal Mail treats it as (tracked services take letters as large letters), how fast it is, and the compensation cover.
- Special Delivery with more cover (£1,000 or £2,500) has rows of its own, and so do Tracked 24 and Tracked 48 with a signature.
- Click a row to copy its price, ready to paste anywhere. Ctrl+C copies the row you're on, too.

=== Prices
## The Prices tab
Prices shows every price list in full: each UK service by size and weight, International Standard by zone (Post Office and online), and which countries are in which zone. It says the date the prices are from.
Royal Mail usually changes its prices in April and October, so once the next 1 April or 1 October after that date has come, a short note in red above the answer and on the Prices tab says the prices may be out of date, with a How to update link to this part of Help. Nothing pops up.
## Updating the prices
The prices are in a file called prices.json. When a new version of Postage Calculator comes out with Royal Mail's new prices, the simplest way is to download it. To change them without waiting for a new version:
1. Open Settings and click Open prices file: the first time, this puts a copy of the built-in prices in %APPDATA%\Postage Calculator\prices.json and opens it in Notepad.
2. Change the prices there, save it, then click Reload prices (or start the app again). Your copy is used instead of the built-in prices from then on.
Use the built-in prices puts yours aside (it's renamed, not deleted) and goes back to the ones that came with the app.
Each price is written as [top of the weight band in grams, Post Office price, Online price]. When you put in new prices, change pricesFrom (such as 1 April 2027) and pricesFromDate (such as 2027-04-01) at the top of the file too: the out-of-date note goes by pricesFromDate. If your file can't be read, the app says so and uses the built-in prices.

=== More
## Settings
Settings has the look: Light, Dark or the same as Windows (the start setting), used from the next start, and the prices file buttons. Settings stays open after Save; Close shuts it.
## Where your settings are kept
Your settings (the look, where it was going last, Post Office or online, g or kg, and the window's size and place) are kept on this PC in %APPDATA%\Postage Calculator\settings.json. About shows the full path. Nothing is sent anywhere.
'@

function Show-Help {
    <# Help, one page per topic (buttons along the top). -Topic opens a page, such as More. #>
    param([string]$Topic = 'Getting started', $Owner = $script:Window)
    $x = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="1100" Height="880" ShowInTaskbar="False" WindowStartupLocation="CenterOwner"
        FontFamily="Segoe UI" FontSize="14.5" Background="{Card}" Foreground="{Ink}">
  <Window.Resources>
STYLES
  </Window.Resources>
  <DockPanel Margin="24,18,24,16">
    <WrapPanel x:Name="HelpTabs" DockPanel.Dock="Top" Margin="0,0,0,14"/>
    <Button x:Name="HelpClose" DockPanel.Dock="Bottom" Content="Close" HorizontalAlignment="Right" MinWidth="80" Margin="0,14,0,0" IsCancel="True" IsDefault="True"/>
    <Border BorderBrush="{Line}" BorderThickness="0,1,0,0" Padding="0,10,0,0">
      <ScrollViewer x:Name="HelpScroll" VerticalScrollBarVisibility="Auto"><StackPanel x:Name="HelpHost" Margin="0,0,14,0" MaxWidth="880" HorizontalAlignment="Left"/></ScrollViewer>
    </Border>
  </DockPanel>
</Window>
'@
    $w = New-XamlWindow $x $Owner
    $w.Title = "$script:AppName Help"
    $pages = [ordered]@{}
    $name = ''
    foreach ($line in ($script:HelpText -split "`r?`n")) {
        if ($line -match '^=== (.+)$') { $name = $Matches[1]; $pages[$name] = New-Object System.Collections.Generic.List[string]; continue }
        if ($name) { $pages[$name].Add($line) }
    }
    $state = @{ Window = $w; Pages = $pages; Host = $w.FindName('HelpHost'); Scroll = $w.FindName('HelpScroll'); Tabs = $w.FindName('HelpTabs'); Buttons = @{} }
    $state.Show = {
        param($st, [string]$Page)
        $hostPanel = $st.Host
        $hostPanel.Children.Clear()
        foreach ($k in $st.Buttons.Keys) {
            $b = $st.Buttons[$k]
            if ($k -eq $Page) { $b.Style = $st.Window.FindResource('Accent') } else { $b.ClearValue([Windows.FrameworkElement]::StyleProperty) }
        }
        $title = New-Object Windows.Controls.TextBlock
        $title.Text = $Page; $title.FontSize = 22; $title.FontWeight = 'SemiBold'; $title.Margin = '0,0,0,4'
        [void]$hostPanel.Children.Add($title)
        foreach ($line in $st.Pages[$Page]) {
            if (-not $line.Trim()) { continue }
            $tb = New-Object Windows.Controls.TextBlock
            $tb.TextWrapping = 'Wrap'; $tb.LineHeight = 22
            if ($line -match '^## (.+)$') {
                $tb.Text = $Matches[1]; $tb.FontWeight = 'SemiBold'; $tb.FontSize = 16; $tb.Foreground = Get-Brush 'Accent'; $tb.Margin = '0,16,0,6'
                [void]$hostPanel.Children.Add($tb); continue
            }
            $mark = ''
            if ($line -match '^(\d+)\. (.+)$') { $mark = "$($Matches[1])."; $line = $Matches[2] }
            elseif ($line -match '^- (.+)$') { $mark = [string][char]0x2022; $line = $Matches[1] }
            if ($mark) {
                $row = New-Object Windows.Controls.DockPanel
                $row.Margin = '6,2,0,4'
                $m = New-Object Windows.Controls.TextBlock
                $m.Text = $mark; $m.Width = 26; $m.Foreground = Get-Brush 'Accent'; $m.FontWeight = 'SemiBold'; $m.LineHeight = 22
                [Windows.Controls.DockPanel]::SetDock($m, 'Left')
                $tb.Text = $line
                [void]$row.Children.Add($m); [void]$row.Children.Add($tb)
                [void]$hostPanel.Children.Add($row); continue
            }
            $tb.Text = $line; $tb.Margin = '0,0,0,6'
            [void]$hostPanel.Children.Add($tb)
        }
        $st.Scroll.ScrollToTop()
    }
    foreach ($p in $pages.Keys) {
        $b = New-Object Windows.Controls.Button
        $b.Content = $p; $b.Margin = '0,0,8,8'; $b.MinWidth = 90; $b.Tag = @{ St = $state; Page = $p }
        $b.Add_Click({ & $this.Tag.St.Show $this.Tag.St $this.Tag.Page })
        $state.Buttons[$p] = $b
        [void]$state.Tabs.Children.Add($b)
    }
    if (-not $pages.Contains($Topic)) { $Topic = @($pages.Keys)[0] }
    & $state.Show $state $Topic
    $w.FindName('HelpClose').Add_Click({ [Windows.Window]::GetWindow($this).Close() })
    [void]$w.ShowDialog()
}

#region PRICES-FILE
# ---------------------------------------------------------------------------
#  The prices: prices.json beside this script, unless %APPDATA%\Postage Calculator\prices.json
#  exists, which is used instead (so prices can be updated without a new version).
# ---------------------------------------------------------------------------
$script:BuiltInPricesPath = Join-Path $script:ProgramDir 'prices.json'
$script:OwnPricesPath     = Join-Path $script:DataDir 'prices.json'

function Import-Prices {
    <# Loads the prices: the user's own file if there is one and it reads, else the built-in one.
       Returns a warning to show, or $null. #>
    $script:BuiltInPrices = Read-PostagePrices $script:BuiltInPricesPath
    $script:Prices = $script:BuiltInPrices
    $script:UsingOwnPrices = $false
    if (-not (Test-Path -LiteralPath $script:OwnPricesPath)) { return $null }
    try {
        $script:Prices = Read-PostagePrices $script:OwnPricesPath
        $script:UsingOwnPrices = $true
        Write-AppLog "Using your own prices file: $script:OwnPricesPath"
        return $null
    } catch {
        Write-AppLog "Your prices file couldn't be used: $($_.Exception.Message)"
        return "Your prices file couldn't be read, so the built-in prices are used. $($_.Exception.Message)"
    }
}

function Get-PricesInfo {
    $from = $script:Prices.pricesFrom
    if (-not $script:UsingOwnPrices) { return "Using the built-in prices, from $from." }
    $t = "Using your own prices file, prices from $from ($script:OwnPricesPath)."
    if ($script:BuiltInPrices.pricesFrom -ne $from) { $t += " The prices built into this version are from $($script:BuiltInPrices.pricesFrom)." }
    return $t
}

function Format-CheckedDate([string]$Iso) {
    try { return ([datetime]::ParseExact($Iso, 'yyyy-MM-dd', $script:Inv)).ToString('d MMM yyyy', $script:Inv) } catch { return $Iso }  # deliberate: not a date we know, so it is shown as written
}
#endregion PRICES-FILE

#region FORMS
$script:SettingsXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="560" SizeToContent="Height" ResizeMode="NoResize" ShowInTaskbar="False" WindowStartupLocation="CenterOwner"
        FontFamily="Segoe UI" FontSize="14" Background="{Card}" Foreground="{Ink}">
  <Window.Resources>
STYLES
  </Window.Resources>
  <StackPanel Margin="22,8,22,16">
    <TextBlock Text="Look" Style="{StaticResource Section}"/>
    <StackPanel Orientation="Horizontal">
      <RadioButton x:Name="StLight" Content="Light" GroupName="Look" Margin="0,4,22,0"/>
      <RadioButton x:Name="StDark" Content="Dark" GroupName="Look" Margin="0,4,22,0"/>
      <RadioButton x:Name="StSystem" Content="The same as Windows" GroupName="Look" Margin="0,4,0,0"/>
    </StackPanel>
    <TextBlock Text="The look is used the next time the app starts." Foreground="{Soft}" FontSize="12" Margin="0,10,0,0"/>
    <TextBlock Text="Prices" Style="{StaticResource Section}"/>
    <TextBlock x:Name="StPricesInfo" TextWrapping="Wrap" Foreground="{Soft}" FontSize="12.5"/>
    <WrapPanel Margin="0,10,0,0">
      <Button x:Name="BtnOpenPrices" Content="Open prices file" Style="{StaticResource Small}" Margin="0,0,6,6" ToolTip="Open your own copy of the prices in Notepad (made from the built-in prices the first time)"/>
      <Button x:Name="BtnReload" Content="Reload prices" Style="{StaticResource Small}" Margin="0,0,6,6" ToolTip="Read the prices file again after you've changed it"/>
      <Button x:Name="BtnBuiltIn" Content="Use the built-in prices" Style="{StaticResource Small}" Margin="0,0,6,6" ToolTip="Put your own prices file aside (renamed, not deleted)"/>
    </WrapPanel>
    <DockPanel Margin="0,18,0,0">
      <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
        <Button x:Name="BtnSave" Content="Save" Style="{StaticResource Accent}" MinWidth="90" IsDefault="True"/>
        <Button x:Name="BtnClose" Content="Close" MinWidth="90" Margin="0" IsCancel="True"/>
      </StackPanel>
      <TextBlock x:Name="StMessage" VerticalAlignment="Center" TextWrapping="Wrap" Margin="0,0,12,0"/>
    </DockPanel>
  </StackPanel>
</Window>
'@

function Show-Settings {
    <# Settings: stays open after Save (house rule); Close shuts it. #>
    $w = New-XamlWindow $script:SettingsXaml $script:Window
    $w.Title = 'Settings'
    $f = @{}
    foreach ($n in 'StLight', 'StDark', 'StSystem', 'StMessage', 'StPricesInfo', 'BtnSave', 'BtnClose', 'BtnOpenPrices', 'BtnReload', 'BtnBuiltIn') { $f[$n] = $w.FindName($n) }
    switch ($script:Settings.Look) { 'Dark' { $f.StDark.IsChecked = $true } 'Light' { $f.StLight.IsChecked = $true } default { $f.StSystem.IsChecked = $true } }
    $showInfo = {
        $f.StPricesInfo.Text = Get-PricesInfo
        $f.BtnBuiltIn.IsEnabled = (Test-Path -LiteralPath $script:OwnPricesPath)
    }
    & $showInfo
    $say = { param([string]$Text, [string]$Tone = 'Good') $f.StMessage.Foreground = Get-Brush $Tone; $f.StMessage.Text = $Text }
    foreach ($b in $f.StLight, $f.StDark, $f.StSystem) { $b.Add_Click({ $f.StMessage.Text = '' }) }
    $f.BtnClose.Add_Click({ $w.Close() })
    $f.BtnOpenPrices.Add_Click({
            Invoke-Safely {
                $made = $false
                if (-not (Test-Path -LiteralPath $script:OwnPricesPath)) { Copy-Item -LiteralPath $script:BuiltInPricesPath -Destination $script:OwnPricesPath; $made = $true }
                Start-Process -FilePath (Join-Path $env:SystemRoot 'notepad.exe') -ArgumentList "`"$script:OwnPricesPath`""
                & $say $(if ($made) { 'Made your own copy of the prices and opened it. Save it in Notepad, then click Reload prices.' } else { 'Opened your prices file. Save it in Notepad, then click Reload prices.' })
                & $showInfo
            }
        })
    $f.BtnReload.Add_Click({
            Invoke-Safely {
                $warn = Import-Prices
                Update-PriceViews
                & $showInfo
                if ($warn) { & $say $warn 'Bad' } else { & $say "Prices reloaded (from $($script:Prices.pricesFrom))." }
            }
        })
    $f.BtnBuiltIn.Add_Click({
            Invoke-Safely {
                if (-not (Test-Path -LiteralPath $script:OwnPricesPath)) { return }
                $aside = Join-Path $script:DataDir ('prices (not used {0}).json' -f (Get-Date).ToString('yyyy-MM-dd HHmmss'))
                Move-Item -LiteralPath $script:OwnPricesPath -Destination $aside
                [void](Import-Prices)
                Update-PriceViews
                & $showInfo
                & $say "Using the built-in prices. Yours is kept as $(Split-Path -Leaf $aside)."
            }
        })
    $f.BtnSave.Add_Click({
            $script:Settings.Look = if ($f.StDark.IsChecked) { 'Dark' } elseif ($f.StLight.IsChecked) { 'Light' } else { 'System' }
            Save-AppSetting
            & $say $(if ($script:Settings.Look -ne $script:StartLook) { 'Saved. The new look is used the next time the app starts.' } else { 'Saved.' })
        })
    [void]$w.ShowDialog()
}
#endregion FORMS

#region SCREEN
# ---------------------------------------------------------------------------
#  Main window: "Work it out" and "Prices"
# ---------------------------------------------------------------------------
$mainXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="1440" Height="960" MinWidth="960" MinHeight="600" WindowStartupLocation="CenterScreen"
        FontFamily="Segoe UI" FontSize="14" Background="{Page}" Foreground="{Ink}">
  <Window.Resources>
STYLES
    <Style x:Key="TabPill" TargetType="RadioButton">
      <Setter Property="Foreground" Value="{Ink}"/><Setter Property="Cursor" Value="Hand"/><Setter Property="Margin" Value="0,0,6,0"/><Setter Property="FontSize" Value="14"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RadioButton">
        <Border x:Name="B" Background="Transparent" BorderBrush="{Line}" BorderThickness="1" CornerRadius="16" Padding="16,6"><ContentPresenter VerticalAlignment="Center"/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="{Hover}"/></Trigger>
          <Trigger Property="IsChecked" Value="True">
            <Setter TargetName="B" Property="Background" Value="{Fill}"/><Setter TargetName="B" Property="BorderBrush" Value="{Fill}"/>
            <Setter Property="Foreground" Value="{AccentInk}"/>
          </Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Label" TargetType="TextBlock"><Setter Property="VerticalAlignment" Value="Center"/><Setter Property="Foreground" Value="{Soft}"/><Setter Property="Width" Value="62"/></Style>
    <Style x:Key="Head" TargetType="TextBlock"><Setter Property="Foreground" Value="{Soft}"/><Setter Property="FontSize" Value="12"/></Style>
  </Window.Resources>
  <DockPanel x:Name="Root">
    <Border DockPanel.Dock="Top" Background="{Card}" BorderBrush="{Line}" BorderThickness="0,0,0,1" Padding="18,12">
      <DockPanel>
        <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
          <RadioButton x:Name="TabWork" Style="{StaticResource TabPill}" GroupName="Tabs" Content="Work it out" IsChecked="True" ToolTip="Work out the postage for one letter or parcel"/>
          <RadioButton x:Name="TabPrices" Style="{StaticResource TabPill}" GroupName="Tabs" Content="Prices" Margin="0" ToolTip="Every price list in full, and which countries are in which zone"/>
        </StackPanel>
        <StackPanel Orientation="Horizontal">
          <Image x:Name="ImgLogo" Width="34" Height="34" Margin="0,0,12,0" RenderOptions.BitmapScalingMode="HighQuality"/>
          <StackPanel VerticalAlignment="Center">
            <TextBlock Text="Postage Calculator" FontSize="20" FontWeight="SemiBold"/>
            <TextBlock x:Name="TxtSummary" Foreground="{Soft}" FontSize="12"/>
          </StackPanel>
        </StackPanel>
      </DockPanel>
    </Border>
    <Border DockPanel.Dock="Bottom" Background="{Card}" BorderBrush="{Line}" BorderThickness="0,1,0,0" Padding="18,10">
      <DockPanel VerticalAlignment="Center">
        <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
          <Button x:Name="BtnSettings" Content="Settings" Style="{StaticResource Small}"/>
          <Button x:Name="BtnHelp" Content="Help" Style="{StaticResource Small}"/>
          <Button x:Name="BtnAbout" Content="About" Style="{StaticResource Small}" Margin="0"/>
        </StackPanel>
        <TextBlock x:Name="TxtStatus" VerticalAlignment="Center" TextTrimming="CharacterEllipsis" Foreground="{Soft}" Margin="0,0,16,0"/>
      </DockPanel>
    </Border>
    <Grid>
      <!-- Work it out -->
      <Grid x:Name="PageWork" Margin="16,14,16,14">
        <Grid.ColumnDefinitions><ColumnDefinition Width="350"/><ColumnDefinition Width="14"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
        <Border Style="{StaticResource Card}">
          <ScrollViewer VerticalScrollBarVisibility="Auto">
            <StackPanel Margin="18,4,14,16">
              <TextBlock Text="Weight" Style="{StaticResource Section}"/>
              <DockPanel>
                <Button x:Name="BtnClearWeight" DockPanel.Dock="Right" Content="Clear" Style="{StaticResource Small}" Margin="8,0,0,0" IsEnabled="False" ToolTip="Empty the weight box"/>
                <ComboBox x:Name="CmbUnit" DockPanel.Dock="Right" Width="68" Margin="8,0,0,0" ToolTip="Grams or kilograms">
                  <ComboBoxItem Content="g" Tag="g"/><ComboBoxItem Content="kg" Tag="kg"/>
                </ComboBox>
                <TextBox x:Name="TxtWeight" Height="32" ToolTip="The weight in its packaging, such as 300 or 1.5kg"/>
              </DockPanel>
              <TextBlock Text="Size in cm (if you know it)" Style="{StaticResource Section}"/>
              <DockPanel Margin="0,0,0,6">
                <TextBlock Text="Length" Style="{StaticResource Label}"/>
                <Button x:Name="BtnClearLength" DockPanel.Dock="Right" Content="Clear" Style="{StaticResource Small}" Margin="8,0,0,0" IsEnabled="False" ToolTip="Empty the length box"/>
                <TextBox x:Name="TxtLength" Height="32"/>
              </DockPanel>
              <DockPanel Margin="0,0,0,6">
                <TextBlock Text="Width" Style="{StaticResource Label}"/>
                <Button x:Name="BtnClearWidth" DockPanel.Dock="Right" Content="Clear" Style="{StaticResource Small}" Margin="8,0,0,0" IsEnabled="False" ToolTip="Empty the width box"/>
                <TextBox x:Name="TxtWidth" Height="32"/>
              </DockPanel>
              <DockPanel>
                <TextBlock Text="Depth" Style="{StaticResource Label}"/>
                <Button x:Name="BtnClearDepth" DockPanel.Dock="Right" Content="Clear" Style="{StaticResource Small}" Margin="8,0,0,0" IsEnabled="False" ToolTip="Empty the depth box"/>
                <TextBox x:Name="TxtDepth" Height="32" ToolTip="How thick it is"/>
              </DockPanel>
              <TextBlock Text="Any way round: it's turned to fit." Foreground="{Soft}" FontSize="12" Margin="62,6,0,0"/>
              <TextBlock Text="Where to?" Style="{StaticResource Section}"/>
              <DockPanel>
                <Button x:Name="BtnClearCountry" DockPanel.Dock="Right" Content="Clear" Style="{StaticResource Small}" Margin="8,0,0,0" IsEnabled="False" ToolTip="Empty the box and show every country"/>
                <Grid>
                  <TextBox x:Name="TxtCountry" Height="32" ToolTip="Type part of a country's name, then click it in the list"/>
                  <StackPanel x:Name="TxtCountryHint" Orientation="Horizontal" Margin="11,0,0,0" VerticalAlignment="Center" IsHitTestVisible="False">
                    <TextBlock Text="&#xE721;" FontFamily="Segoe MDL2 Assets" FontSize="12" Foreground="{Soft}" VerticalAlignment="Center" Margin="0,1,8,0"/>
                    <TextBlock Text="Find a country" Foreground="{Soft}" VerticalAlignment="Center"/>
                  </StackPanel>
                </Grid>
              </DockPanel>
              <Border BorderBrush="{Line}" BorderThickness="1" CornerRadius="6" Margin="0,6,0,0" Padding="3">
                <ListBox x:Name="LstPlaces" Height="124" BorderThickness="0" Background="Transparent" ScrollViewer.HorizontalScrollBarVisibility="Disabled">
                  <ListBox.ItemTemplate><DataTemplate>
                    <DockPanel>
                      <TextBlock DockPanel.Dock="Right" Text="{Binding ZoneText}" Foreground="{Soft}" FontSize="12" VerticalAlignment="Center" Margin="8,0,0,0"/>
                      <TextBlock Text="{Binding Name}" TextTrimming="CharacterEllipsis" VerticalAlignment="Center"/>
                    </DockPanel>
                  </DataTemplate></ListBox.ItemTemplate>
                </ListBox>
              </Border>
              <TextBlock x:Name="TxtPicked" TextWrapping="Wrap" Margin="0,8,0,0" FontWeight="SemiBold"/>
              <TextBlock Text="Buying the postage" Style="{StaticResource Section}"/>
              <RadioButton x:Name="RbPostOffice" Content="At the Post Office or with stamps" GroupName="BuyAt" Margin="0,2,0,0"/>
              <RadioButton x:Name="RbOnline" Content="Online (Royal Mail website, Click &amp; Drop)" GroupName="BuyAt"/>
              <Button x:Name="BtnClearAll" Content="Clear weight and size" Style="{StaticResource Small}" HorizontalAlignment="Left" Margin="0,18,0,0" ToolTip="Empty the weight and size boxes (keeps where it's going)"/>
            </StackPanel>
          </ScrollViewer>
        </Border>

        <Border Grid.Column="2" Style="{StaticResource Card}">
          <DockPanel Margin="20,16,16,14">
            <StackPanel DockPanel.Dock="Top">
              <TextBlock x:Name="TxtOld" TextWrapping="Wrap" Margin="0,0,0,10" Visibility="Collapsed"/>
              <TextBlock x:Name="TxtFormat" FontSize="24" FontWeight="SemiBold" TextWrapping="Wrap"/>
              <TextBlock x:Name="TxtFormatSub" Foreground="{Soft}" TextWrapping="Wrap" Margin="0,2,0,0"/>
              <TextBlock x:Name="TxtWhyNot" Foreground="{Soft}" FontSize="12.5" TextWrapping="Wrap" Margin="0,4,0,0"/>
              <Border x:Name="BoxProblem" CornerRadius="8" BorderBrush="{Bad}" BorderThickness="1" Padding="14,10" Margin="0,12,0,0" Visibility="Collapsed">
                <TextBlock x:Name="TxtProblem" TextWrapping="Wrap" Foreground="{Bad}" FontWeight="SemiBold"/>
              </Border>
              <Border x:Name="BoxBest" CornerRadius="8" Background="{Band}" Padding="14,10" Margin="0,12,0,0">
                <StackPanel>
                  <TextBlock x:Name="TxtCheapest" FontSize="16" TextWrapping="Wrap"/>
                  <TextBlock x:Name="TxtCheapestTracked" TextWrapping="Wrap" Margin="0,4,0,0"/>
                </StackPanel>
              </Border>
              <Grid x:Name="RowHead" Margin="10,14,24,4">
                <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="120"/><ColumnDefinition Width="256"/><ColumnDefinition Width="64"/><ColumnDefinition Width="76"/></Grid.ColumnDefinitions>
                <TextBlock Text="Service" Style="{StaticResource Head}"/>
                <TextBlock Grid.Column="1" Text="Goes as" Style="{StaticResource Head}"/>
                <TextBlock Grid.Column="2" Text="How fast" Style="{StaticResource Head}"/>
                <TextBlock Grid.Column="3" Text="Cover" Style="{StaticResource Head}"/>
                <TextBlock Grid.Column="4" Text="Price" Style="{StaticResource Head}" HorizontalAlignment="Right"/>
              </Grid>
            </StackPanel>
            <TextBlock x:Name="TxtNotes" DockPanel.Dock="Bottom" Foreground="{Soft}" FontSize="12.5" TextWrapping="Wrap" Margin="0,8,0,0"/>
            <Grid>
              <TextBlock x:Name="TxtEmpty" Foreground="{Soft}" TextWrapping="Wrap" Margin="10,6,10,0" Visibility="Collapsed"/>
              <ListBox x:Name="LstRows" BorderThickness="0" Background="Transparent" ScrollViewer.HorizontalScrollBarVisibility="Disabled" ToolTip="Click a row to copy its price">
                <ListBox.ItemTemplate><DataTemplate>
                  <Grid Margin="0,2,10,2">
                    <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="120"/><ColumnDefinition Width="256"/><ColumnDefinition Width="64"/><ColumnDefinition Width="76"/></Grid.ColumnDefinitions>
                    <StackPanel Margin="0,0,10,0">
                      <WrapPanel>
                        <TextBlock Text="{Binding Service}" FontWeight="{Binding Weight}" TextWrapping="Wrap" Margin="0,0,8,0"/>
                        <Border Background="{Fill}" CornerRadius="9" Padding="8,1" Margin="0,1,0,1" VerticalAlignment="Center" Visibility="{Binding BadgeShow}">
                          <TextBlock Text="{Binding Tag}" Foreground="{AccentInk}" FontSize="11.5" FontWeight="SemiBold"/>
                        </Border>
                      </WrapPanel>
                      <TextBlock Text="{Binding Band}" Foreground="{Soft}" FontSize="12"/>
                    </StackPanel>
                    <TextBlock Grid.Column="1" Text="{Binding GoesAs}" TextWrapping="Wrap" Margin="0,0,8,0"/>
                    <TextBlock Grid.Column="2" Text="{Binding Speed}" TextWrapping="Wrap" Margin="0,0,8,0"/>
                    <TextBlock Grid.Column="3" Text="{Binding Cover}"/>
                    <TextBlock Grid.Column="4" Text="{Binding PriceText}" FontWeight="SemiBold" FontSize="15" HorizontalAlignment="Right"/>
                  </Grid>
                </DataTemplate></ListBox.ItemTemplate>
              </ListBox>
            </Grid>
          </DockPanel>
        </Border>
      </Grid>

      <!-- Prices -->
      <Grid x:Name="PagePrices" Margin="16,14,16,14" Visibility="Collapsed">
        <Border Style="{StaticResource Card}">
          <ScrollViewer x:Name="PricesScroll" VerticalScrollBarVisibility="Auto">
            <StackPanel x:Name="PricesHost" Margin="20,8,16,20"/>
          </ScrollViewer>
        </Border>
      </Grid>
    </Grid>
  </DockPanel>
</Window>
'@

function Set-Status([string]$Text, [string]$Tone = 'Soft') {
    $ui = $script:UI
    if (-not $ui) { return }
    $ui.TxtStatus.Text = $Text
    $ui.TxtStatus.Foreground = Get-Brush $Tone
}

function Invoke-Safely([scriptblock]$Action) {
    try { & $Action }
    catch {
        Write-AppLog "Error: $($_.Exception.Message) $($_.InvocationInfo.PositionMessage)"
        [void](Show-AppMessage "Something went wrong:`n`n$($_.Exception.Message)")
    }
}

function Set-ClipText([string]$Text) {
    <# The clipboard can be busy for a moment if another program is using it: try a few times. #>
    for ($n = 0; $n -lt 10; $n++) {
        try { [Windows.Clipboard]::SetDataObject($Text, $false) } catch { Write-Verbose "clipboard busy: $($_.Exception.Message)" }
        try { if ([Windows.Clipboard]::GetText() -ceq $Text) { return $true } } catch { Write-Verbose 'clipboard busy' }
        Start-Sleep -Milliseconds 40
    }
    Set-Status "Couldn't copy: another program is using the clipboard. Try again." 'Bad'
    return $false
}

function Get-SizeText($Format) {
    <# "up to 35.3 x 25 x 2.5 cm and 750 g" for a format from prices.json. #>
    $w = Format-Weight ([double]$Format.maxG)
    if ($Format.size) { return ('Up to {0} cm and {1}' -f ((@($Format.size) | ForEach-Object { ([double]$_).ToString('0.#', $script:Inv) }) -join ' x '), $w) }
    return ('Up to {0}, no side over {1} cm, length + width + depth up to {2} cm' -f $w, $Format.longestCm, $Format.totalCm)
}

function Update-Quote {
    <# Works it out again from what's in the boxes and shows the answer. #>
    $ui = $script:UI
    if (-not $ui -or $script:Loading) { return }
    $ui.TxtNotes.Text = ''
    $ui.TxtWhyNot.Text = ''
    $ui.BoxProblem.Visibility = 'Collapsed'
    $ui.LstRows.ItemsSource = $null
    $showEmpty = {
        param([string]$Head, [string]$Text, [string]$Tone = 'Ink')
        $ui.TxtFormat.Text = $Head; $ui.TxtFormat.Foreground = Get-Brush $Tone
        $ui.TxtFormatSub.Text = ''
        $ui.BoxBest.Visibility = 'Collapsed'; $ui.RowHead.Visibility = 'Collapsed'
        $ui.TxtEmpty.Text = $Text; $ui.TxtEmpty.Visibility = 'Visible'
    }
    $unit = [string]$ui.CmbUnit.SelectedItem.Tag
    $w = ConvertTo-Grams $ui.TxtWeight.Text $unit
    if ($w.Error) { & $showEmpty 'Check the weight' $w.Error 'Bad'; return }
    if ($null -eq $w.Grams) { & $showEmpty 'Type the weight' 'Type the weight on the left (and the size, if you know it) to see what it costs to post.'; return }
    $d = ConvertTo-Dimensions $ui.TxtLength.Text $ui.TxtWidth.Text $ui.TxtDepth.Text
    if ($d.Error) { & $showEmpty 'Check the size' $d.Error 'Bad'; return }
    $online = [bool]$ui.RbOnline.IsChecked
    $q = Get-PostageQuote -Prices $script:Prices -Grams $w.Grams -Dims $d.Dims -Destination $script:Destination -Online:$online
    $script:Quote = $q
    $ui.TxtEmpty.Visibility = 'Collapsed'
    $ui.TxtWhyNot.Text = ($q.WhyNot -join ' ')
    if ($q.Format) {
        $fmts = if ($q.Zone -eq 'UK') { $script:Prices.formats } else { $script:Prices.international.formats }
        $ui.TxtFormat.Text = $q.Format; $ui.TxtFormat.Foreground = Get-Brush 'Accent'
        $where = if ($q.Zone -eq 'UK') { 'in the UK' } else { "to $script:Destination ($($q.Zone))" }
        $ui.TxtFormatSub.Text = "$(Format-Weight $w.Grams) $where. $(Get-SizeText $fmts.($q.FormatKey))."
    } else {
        $ui.TxtFormat.Text = if ($q.Problem -like 'Too heavy*') { 'Too heavy' } elseif ($q.Problem -like 'Too big*') { 'Too big' } else { 'No price' }
        $ui.TxtFormat.Foreground = Get-Brush 'Bad'
        $ui.TxtFormatSub.Text = "$(Format-Weight $w.Grams)" + $(if ($d.Dims) { ', ' + (($d.Dims | ForEach-Object { $_.ToString('0.##', $script:Inv) }) -join ' x ') + ' cm' } else { '' })
    }
    if ($q.Problem) { $ui.TxtProblem.Text = $q.Problem; $ui.BoxProblem.Visibility = 'Visible' }
    if ($q.Cheapest) {
        $ui.BoxBest.Visibility = 'Visible'; $ui.RowHead.Visibility = 'Visible'
        $ui.TxtCheapest.Text = "Cheapest: $($q.Cheapest.Service), $($q.Cheapest.PriceText)"
        $ui.TxtCheapestTracked.Text = if ($q.CheapestTracked) {
            "Cheapest with tracking: $($q.CheapestTracked.Service), $($q.CheapestTracked.PriceText)"
        } elseif ($q.Zone -ne 'UK') {
            'International Standard has no tracking. Royal Mail''s International Tracked services aren''t in this price list.'
        } else { 'No tracked service takes this one.' }
        $rows = foreach ($r in $q.Rows) {
            [pscustomobject]@{
                Service = $r.Service; Band = $r.Band; GoesAs = $r.GoesAs; Speed = $r.Speed; Cover = $r.Cover; PriceText = $r.PriceText
                Tag = $r.Tag; BadgeShow = $(if ($r.Tag) { 'Visible' } else { 'Collapsed' }); Weight = $(if ($r.Cheapest) { 'SemiBold' } else { 'Normal' })
            }
        }
        $ui.LstRows.ItemsSource = @($rows)
    } else {
        $ui.BoxBest.Visibility = 'Collapsed'; $ui.RowHead.Visibility = 'Collapsed'
    }
    $notes = @($q.Notes)
    if ($d.Note) { $notes += $d.Note }
    $notes += ('Prices bought {0}, from {1}. Click a row to copy its price.' -f $(if ($online) { 'online' } else { 'at the Post Office or with stamps' }), $script:Prices.pricesFrom)
    $ui.TxtNotes.Text = ($notes -join ' ')
}

function Copy-Row($Row) {
    if (-not $Row) { return }
    if (Set-ClipText $Row.PriceText) { Set-Status "Copied $($Row.PriceText)  ($($Row.Service))" 'Good' }
}

function Update-Places {
    <# The Where to? list, filtered by what's typed, with the picked place selected. #>
    $ui = $script:UI
    $t = $ui.TxtCountry.Text.Trim()
    $items = Find-Destinations $script:Prices $script:Places $t   # Royal Mail's names and everyday ones (Holland, US ...)
    $script:PlacesLoading = $true
    try {
        $ui.LstPlaces.ItemsSource = @($items)
        $hit = @($items) | Where-Object { $_.Name -eq $script:Destination } | Select-Object -First 1
        if ($hit) { $ui.LstPlaces.SelectedItem = $hit; $ui.LstPlaces.ScrollIntoView($hit) }
    } finally { $script:PlacesLoading = $false }
}

function Set-Destination([string]$Name) {
    $ui = $script:UI
    $place = $script:Places | Where-Object { $_.Name -eq $Name } | Select-Object -First 1
    if (-not $place) { $place = $script:Places[0] }
    $script:Destination = $place.Name
    $script:Settings.Destination = $place.Name
    $ui.TxtPicked.Text = if ($place.Zone -eq 'UK') {
        if ($place.Name -eq 'United Kingdom') { 'Sending in the UK' } else { "Sending to $($place.Name) (UK prices)" }
    } else { "Sending to $($place.Name) ($($place.Zone))" }
    Update-Quote
}

function Get-Today {
    <# Today, or PC_TODAY (yyyy-MM-dd) for tests of the out-of-date note. #>
    $d = [datetime]::MinValue
    if ($env:PC_TODAY -and [datetime]::TryParseExact($env:PC_TODAY, 'yyyy-MM-dd', $script:Inv, [Globalization.DateTimeStyles]::None, [ref]$d)) { return $d }
    return (Get-Date)
}

function Set-OldNote([Windows.Controls.TextBlock]$Tb) {
    <# A calm one-line note when the prices may be out of date, with a "How to update" link to Help. No pop-up. #>
    $Tb.Inlines.Clear()
    $age = Get-PricesAge -Prices $script:Prices -Today (Get-Today)
    if (-not $age.MaybeOld) { $Tb.Visibility = 'Collapsed'; return }
    $run = New-Object Windows.Documents.Run ("These prices are from {0}. Royal Mail usually changes prices in April and October, so they may be out of date. " -f $age.From.ToString('d MMMM yyyy', $script:Inv))
    $run.Foreground = Get-Brush 'Accent'
    $Tb.Inlines.Add($run)
    $link = New-Object Windows.Documents.Hyperlink (New-Object Windows.Documents.Run 'How to update')
    $link.Foreground = Get-Brush 'Accent'; $link.FontWeight = 'SemiBold'
    $link.Add_Click({ Show-Help 'Prices' })
    $Tb.Inlines.Add($link)
    $Tb.Visibility = 'Visible'
}

function Update-PriceViews {
    <# After the prices are (re)loaded: the places list, the heading, the Prices tab and the answer. #>
    $ui = $script:UI
    $script:Places = @(Get-Destinations $script:Prices | ForEach-Object {
            [pscustomobject]@{ Name = $_.Name; Zone = $_.Zone; ZoneText = $(if ($_.Zone -eq 'UK') { 'UK prices' } else { $_.Zone }) }
        })
    $ui.TxtSummary.Text = "Royal Mail prices from $($script:Prices.pricesFrom)" + $(if ($script:UsingOwnPrices) { ' (your own prices file)' } else { '' })
    Update-Places
    Update-PricesPage
    Set-OldNote $ui.TxtOld
    Set-Destination $script:Destination
}

#region PRICES-PAGE
function New-Text([string]$Text, [string]$Tone = 'Ink', [double]$Size = 13.5, [string]$Weight = 'Normal') {
    $t = New-Object Windows.Controls.TextBlock
    $t.Text = $Text; $t.Foreground = Get-Brush $Tone; $t.FontSize = $Size; $t.FontWeight = $Weight; $t.TextWrapping = 'Wrap'
    return $t
}

function New-Table {
    <# A simple table: a header row, then rows with every other one shaded. Columns after the first
       are right-aligned (they're prices). #>
    param([string[]]$Head, [object[]]$Rows, [double[]]$Widths)
    $g = New-Object Windows.Controls.Grid
    $g.HorizontalAlignment = 'Left'
    foreach ($w in $Widths) { $c = New-Object Windows.Controls.ColumnDefinition; $c.Width = New-Object Windows.GridLength $w; $g.ColumnDefinitions.Add($c) }
    $all = @(, $Head) + @($Rows)
    for ($r = 0; $r -lt $all.Count; $r++) {
        $g.RowDefinitions.Add((New-Object Windows.Controls.RowDefinition))
        if ($r -gt 0 -and $r % 2 -eq 0) {
            $band = New-Object Windows.Controls.Border
            $band.Background = Get-Brush 'Band'; $band.CornerRadius = 4
            [Windows.Controls.Grid]::SetRow($band, $r); [Windows.Controls.Grid]::SetColumnSpan($band, $Widths.Count)
            [void]$g.Children.Add($band)
        }
        $cells = @($all[$r])
        for ($c = 0; $c -lt $cells.Count; $c++) {
            $t = if ($r -eq 0) { New-Text $cells[$c] 'Soft' 12 } else { New-Text $cells[$c] }
            $t.Margin = '8,4,8,4'
            if ($c -gt 0) { $t.TextAlignment = 'Right' }
            [Windows.Controls.Grid]::SetRow($t, $r); [Windows.Controls.Grid]::SetColumn($t, $c)
            [void]$g.Children.Add($t)
        }
    }
    return $g
}

function New-PriceCard([string]$Title, [string]$Sub, [Windows.UIElement[]]$Body) {
    $b = New-Object Windows.Controls.Border
    $b.BorderBrush = Get-Brush 'Line'; $b.BorderThickness = 1; $b.CornerRadius = 8; $b.Padding = '14,10,14,12'; $b.Margin = '0,0,12,12'
    $sp = New-Object Windows.Controls.StackPanel
    [void]$sp.Children.Add((New-Text $Title 'Accent' 15 'SemiBold'))
    if ($Sub) { $s = New-Text $Sub 'Soft' 12.5; $s.Margin = '0,1,0,6'; [void]$sp.Children.Add($s) }
    foreach ($x in $Body) { [void]$sp.Children.Add($x) }
    $b.Child = $sp
    return $b
}

function Update-PricesPage {
    $host_ = $script:UI.PricesHost
    $host_.Children.Clear()
    $p = $script:Prices
    $m = { param($v) Format-Money ([double]$v) }
    $head = New-Text "Royal Mail prices from $($p.pricesFrom) (checked $(Format-CheckedDate $p.checked))" 'Ink' 18 'SemiBold'
    $head.Margin = '0,10,0,2'
    [void]$host_.Children.Add($head)
    $old = New-Object Windows.Controls.TextBlock
    $old.TextWrapping = 'Wrap'; $old.Margin = '0,2,0,4'; $old.FontSize = 13.5
    Set-OldNote $old
    if ($old.Visibility -eq 'Visible') { [void]$host_.Children.Add($old) }
    $info = New-Text ("Royal Mail usually changes its prices in April and October. $(Get-PricesInfo) Help says how to update them.") 'Soft' 12.5
    $info.Margin = '0,0,0,6'
    [void]$host_.Children.Add($info)

    # UK: one card per service.
    $sec = New-Text 'In the UK' 'Accent' 16 'SemiBold'; $sec.Margin = '0,14,0,8'
    [void]$host_.Children.Add($sec)
    $wrap = New-Object Windows.Controls.WrapPanel
    foreach ($s in @($p.uk)) {
        $rows = @()
        if ($s.any) {
            foreach ($b in @($s.any)) { $rows += , @('Any size up to a medium parcel', (Format-Weight ([double]$b[0])), (& $m $b[1]), (& $m $b[2])) }
        } else {
            foreach ($fk in $script:UkFormatOrder) {
                if ($null -eq $s.$fk) { continue }
                foreach ($b in @($s.$fk)) { $rows += , @($p.formats.$fk.name, (Format-Weight ([double]$b[0])), (& $m $b[1]), (& $m $b[2])) }
            }
        }
        $sub = "$($s.speed). Cover $($s.cover)."
        if ($s.onlineMaxG -and $s.onlineMaxG.largeLetter) { $sub += " Online, large letters up to $(Format-Weight ([double]$s.onlineMaxG.largeLetter))." }
        foreach ($x in @($s.extraCover)) { if ($x) { $sub += " $($x.cover) cover: add $(& $m $x.add)." } }
        $t = New-Table -Head @('Size', 'Up to', 'Post Office', 'Online') -Rows $rows -Widths @(190, 70, 92, 70)
        [void]$wrap.Children.Add((New-PriceCard $s.service $sub $t))
    }
    [void]$host_.Children.Add($wrap)
    $sizes = ($script:UkFormatOrder | ForEach-Object { "$($p.formats.$_.name): $((Get-SizeText $p.formats.$_).ToLowerInvariant())" }) -join '.  '
    $st = New-Text "Sizes: $sizes." 'Soft' 12.5; $st.Margin = '0,0,0,6'
    [void]$host_.Children.Add($st)

    # Abroad: International Standard, one card per size, Post Office then online.
    $i = $p.international
    $sec = New-Text "Abroad: $($i.service)" 'Accent' 16 'SemiBold'; $sec.Margin = '0,18,0,2'
    [void]$host_.Children.Add($sec)
    $sub = New-Text "Europe $($i.speed.Europe), rest of the world $($i.speed.World). Cover $($i.cover). No tracking." 'Soft' 12.5; $sub.Margin = '0,0,0,8'
    [void]$host_.Children.Add($sub)
    $wrap = New-Object Windows.Controls.WrapPanel
    $zones = [string[]]@($i.zones)
    foreach ($fk in $script:IntlFormatOrder) {
        $f = $i.formats.$fk
        $bodies = @()
        foreach ($col in 1, 2) {
            $rows = foreach ($b in @($i.$fk)) { , (@(Format-Weight ([double]$b[0])) + @(@($b[$col]) | ForEach-Object { & $m $_ })) }
            $lbl = New-Text $(if ($col -eq 1) { 'At the Post Office or with stamps' } else { 'Online' }) 'Ink' 12.5 'SemiBold'
            $lbl.Margin = '0,6,0,2'
            $bodies += $lbl
            $bodies += New-Table -Head (@('Up to') + $zones) -Rows @($rows) -Widths (@(70) + @(1..$zones.Count | ForEach-Object { 74 }))
        }
        [void]$wrap.Children.Add((New-PriceCard $f.name ((Get-SizeText $f) + '.') $bodies))
    }
    [void]$host_.Children.Add($wrap)

    # Which country is in which zone.
    $zl = @()
    $ukList = New-Text ("UK prices: " + (@($p.ukPriced) -join ', ') + '.') 'Ink' 13
    $ukList.Margin = '0,2,0,8'
    $zl += $ukList
    foreach ($z in $p.countries.PSObject.Properties) {
        $tb = New-Object Windows.Controls.TextBlock
        $tb.TextWrapping = 'Wrap'; $tb.Margin = '0,2,0,8'; $tb.Foreground = Get-Brush 'Ink'; $tb.FontSize = 13
        $run = New-Object Windows.Documents.Run "$($z.Name): "; $run.FontWeight = 'SemiBold'
        $tb.Inlines.Add($run)
        $tb.Inlines.Add((New-Object Windows.Documents.Run ((@($z.Value) | Sort-Object) -join ', ')))
        $zl += $tb
    }
    $card = New-PriceCard 'Which countries are in which zone' 'From Royal Mail''s zone list. If Royal Mail''s website says otherwise, Royal Mail is right.' $zl
    $card.Margin = '0,6,12,0'
    [void]$host_.Children.Add($card)
}
#endregion PRICES-PAGE
#endregion SCREEN

# ---------------------------------------------------------------------------
#  Start
# ---------------------------------------------------------------------------
$script:StartLook = $script:Settings.Look
$script:Destination = $script:Settings.Destination
try {
    $startWarning = Import-Prices
    $window = New-XamlWindow $mainXaml
    $script:Window = $window
    $window.Title = "$script:AppName v$script:AppVersion"   # name and version, so the title bar always shows which build is running
    $area = [Windows.SystemParameters]::WorkArea
    $script:StartWidth = 1440; $script:StartHeight = 960   # the window's size the first time (and when the saved size is smaller)
    $window.Width  = [Math]::Min($area.Width, $script:StartWidth)
    $window.Height = [Math]::Min($area.Height, $script:StartHeight)
    $saved = @("$($script:Settings.Window)" -split ',' | Where-Object { $_ -ne '' })
    if ($saved.Count -ge 4) {
        $l = [double]$saved[0]; $tp = [double]$saved[1]; $wd = [double]$saved[2]; $ht = [double]$saved[3]
        $vs = [Windows.SystemParameters]::VirtualScreenWidth; $vh = [Windows.SystemParameters]::VirtualScreenHeight
        $vl = [Windows.SystemParameters]::VirtualScreenLeft; $vt = [Windows.SystemParameters]::VirtualScreenTop
        # A saved size smaller than the start size (such as an older version's start size) gives way to the start size, centred.
        $small = ($wd -lt [Math]::Min($area.Width, $script:StartWidth) - 1) -or ($ht -lt [Math]::Min($area.Height, $script:StartHeight) - 1)
        if (-not $small -and $wd -ge 800 -and $ht -ge 500 -and $l -ge $vl - 50 -and $tp -ge $vt - 50 -and $l + 200 -le $vl + $vs -and $tp + 100 -le $vt + $vh) {
            $window.WindowStartupLocation = 'Manual'; $window.Left = $l; $window.Top = $tp; $window.Width = $wd; $window.Height = $ht
            if ($saved.Count -ge 5 -and $saved[4] -eq '1') { $window.WindowState = 'Maximized' }
        }
    }
    if ($script:AppIcon) { $window.Icon = $script:AppIcon }
    $ui = @{}
    foreach ($n in 'ImgLogo', 'TxtSummary', 'TabWork', 'TabPrices', 'PageWork', 'PagePrices', 'PricesHost', 'PricesScroll', 'BtnSettings', 'BtnHelp', 'BtnAbout', 'TxtStatus',
                   'TxtWeight', 'CmbUnit', 'BtnClearWeight', 'TxtLength', 'TxtWidth', 'TxtDepth', 'BtnClearLength', 'BtnClearWidth', 'BtnClearDepth',
                   'TxtCountry', 'TxtCountryHint', 'BtnClearCountry', 'LstPlaces', 'TxtPicked', 'RbPostOffice', 'RbOnline', 'BtnClearAll',
                   'TxtFormat', 'TxtFormatSub', 'TxtWhyNot', 'BoxProblem', 'TxtProblem', 'BoxBest', 'TxtCheapest', 'TxtCheapestTracked', 'RowHead', 'TxtNotes', 'TxtEmpty', 'LstRows', 'TxtOld') { $ui[$n] = $window.FindName($n) }
    $script:UI = $ui
    $ui.ImgLogo.Source = Get-AssetImage 'Postage-Calculator.png'

    $script:Loading = $true
    $ui.CmbUnit.SelectedIndex = if ($script:Settings.Unit -eq 'kg') { 1 } else { 0 }
    if ($script:Settings.BuyAt -eq 'Online') { $ui.RbOnline.IsChecked = $true } else { $ui.RbPostOffice.IsChecked = $true }
    $script:Loading = $false

    # Tabs
    $ui.TabWork.Add_Checked({ $ui.PageWork.Visibility = 'Visible'; $ui.PagePrices.Visibility = 'Collapsed' })
    $ui.TabPrices.Add_Checked({ $ui.PageWork.Visibility = 'Collapsed'; $ui.PagePrices.Visibility = 'Visible' })

    # Every type-in box has a Clear button beside it, on only when there's something to clear.
    foreach ($pair in @(@('TxtWeight', 'BtnClearWeight'), @('TxtLength', 'BtnClearLength'), @('TxtWidth', 'BtnClearWidth'), @('TxtDepth', 'BtnClearDepth'))) {
        $box = $ui[$pair[0]]; $btn = $ui[$pair[1]]
        $box.Add_TextChanged({ $ui[($this.Name -replace '^Txt', 'BtnClear')].IsEnabled = [bool]$this.Text; Invoke-Safely { Update-Quote } })
        $btn.Add_Click({ $b = $ui[($this.Name -replace '^BtnClear', 'Txt')]; $b.Clear(); [void]$b.Focus() })
    }
    $ui.CmbUnit.Add_SelectionChanged({
            if ($script:Loading -or -not $ui.CmbUnit.SelectedItem) { return }
            $script:Settings.Unit = [string]$ui.CmbUnit.SelectedItem.Tag
            Invoke-Safely { Update-Quote }
        })
    $ui.BtnClearAll.Add_Click({
            foreach ($n in 'TxtWeight', 'TxtLength', 'TxtWidth', 'TxtDepth') { $ui[$n].Clear() }
            [void]$ui.TxtWeight.Focus()
            Set-Status 'Weight and size cleared.'
        })
    foreach ($rb in $ui.RbPostOffice, $ui.RbOnline) {
        $rb.Add_Checked({
                if ($script:Loading) { return }
                $script:Settings.BuyAt = if ($ui.RbOnline.IsChecked) { 'Online' } else { 'PostOffice' }
                Invoke-Safely { Update-Quote }
            })
    }

    # Where to?
    $ui.TxtCountry.Add_TextChanged({
            $ui.BtnClearCountry.IsEnabled = [bool]$ui.TxtCountry.Text
            $ui.TxtCountryHint.Visibility = if ($ui.TxtCountry.Text) { 'Collapsed' } else { 'Visible' }
            Invoke-Safely { Update-Places }
        })
    $ui.BtnClearCountry.Add_Click({ $ui.TxtCountry.Clear(); [void]$ui.TxtCountry.Focus() })
    $ui.TxtCountry.Add_PreviewKeyDown({
            param($s, $e)
            $items = @($ui.LstPlaces.ItemsSource)
            if ($e.Key -eq 'Enter' -and $items.Count) { $e.Handled = $true; Invoke-Safely { Set-Destination $items[0].Name; Update-Places }; Set-Status "Sending to $($items[0].Name)." }
            elseif ($e.Key -eq 'Escape' -and $ui.TxtCountry.Text) { $e.Handled = $true; $ui.TxtCountry.Clear() }
            elseif ($e.Key -eq 'Down' -and $items.Count) { $e.Handled = $true; $ui.LstPlaces.Focus() | Out-Null }
        })
    $ui.LstPlaces.Add_SelectionChanged({
            if ($script:PlacesLoading -or -not $ui.LstPlaces.SelectedItem) { return }
            Invoke-Safely { Set-Destination $ui.LstPlaces.SelectedItem.Name }
        })

    # The answer: click a row to copy its price; Ctrl+C or Enter copies the row you're on.
    $ui.LstRows.Add_PreviewMouseLeftButtonUp({
            param($s, $e)
            $o = $e.OriginalSource
            while ($o -and -not ($o -is [Windows.Controls.ListBoxItem])) { $o = [Windows.Media.VisualTreeHelper]::GetParent($o) }
            if ($o) { Copy-Row $o.DataContext }
        })
    $ui.LstRows.Add_PreviewKeyDown({
            param($s, $e)
            $ctrl = [Windows.Input.Keyboard]::Modifiers -band [Windows.Input.ModifierKeys]::Control
            if (($e.Key -eq 'Enter' -or ($ctrl -and $e.Key -eq 'C')) -and $ui.LstRows.SelectedItem) { $e.Handled = $true; Copy-Row $ui.LstRows.SelectedItem }
        })

    $ui.BtnSettings.Add_Click({ Invoke-Safely { Show-Settings } })
    $ui.BtnHelp.Add_Click({ Show-Help })
    $ui.BtnAbout.Add_Click({ Show-About -Owner $window })
    $window.Add_PreviewKeyDown({
            param($s, $e)
            if ($e.Key -eq 'F1') { $e.Handled = $true; Show-Help }
        })

    $window.Add_ContentRendered({
            Invoke-Safely {
                Update-PriceViews
                if ($startWarning) { Set-Status $startWarning 'Bad' }
                [void]$ui.TxtWeight.Focus()
                if ($env:PC_TEST_HOOK) { . $env:PC_TEST_HOOK }
            }
        })
    $window.Add_Closing({
            $b = $window.RestoreBounds
            if ($b.Width -gt 0 -and $b.Height -gt 0) {
                $script:Settings.Window = '{0},{1},{2},{3},{4}' -f [int]$b.Left, [int]$b.Top, [int]$b.Width, [int]$b.Height, $(if ($window.WindowState -eq 'Maximized') { 1 } else { 0 })
            }
            Save-AppSetting
        })
    Write-AppLog "Started v$script:AppVersion from $script:ProgramDir"
    [void]$window.ShowDialog()
} catch {
    $inner = $_.Exception.InnerException
    $where = if ($inner -and $inner.ErrorRecord) { $inner.ErrorRecord.InvocationInfo.PositionMessage + ' ' + $inner.ErrorRecord.ScriptStackTrace } else { $_.InvocationInfo.PositionMessage }
    Write-AppLog "Error: $($_.Exception.Message) $where"
    [void](Show-AppMessage "$script:AppName couldn't start:`n`n$($_.Exception.Message)`n`nDetails are in $script:LogPath" -Owner $null)
    exit 1
}
