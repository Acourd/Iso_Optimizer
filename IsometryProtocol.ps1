<#
  ============================================================
   ISOMETRY Protocol v3.1  -  Optimizador de latencia gaming
   GUI: sistema de diseño "Editorial ISO" (dark / dorado premium)
   Cards en cuadrícula 2 col · consola colapsable · animaciones
   Motor PowerShell + reversión universal via journal
  ============================================================
  Uso: doble click en "Isometry Protocol (WPF).cmd"  (eleva admin)
  o:   powershell -ExecutionPolicy Bypass -File IsometryProtocol.ps1
#>

if ($env:ISOMETRIA_NOSHOW -eq '1' -or $env:ISOMETRIA_RENDER) { $ErrorActionPreference='Stop' }
. "$PSScriptRoot\Engine\Core.ps1"
if ($env:ISOMETRIA_NOSHOW -eq '1' -and $env:ISOMETRIA_TEST_JOURNAL) { $script:Journal = $env:ISOMETRIA_TEST_JOURNAL }
. "$PSScriptRoot\Engine\Catalog.ps1"
. "$PSScriptRoot\Engine\Operations.ps1"
. "$PSScriptRoot\Engine\Planning.ps1"
. "$PSScriptRoot\Engine\Measurements.ps1"
. "$PSScriptRoot\Engine\GameSession.ps1"
. "$PSScriptRoot\Engine\GameConfig.ps1"
. "$PSScriptRoot\Engine\Gaming.ps1"
. "$PSScriptRoot\Engine\Capture.ps1"
. "$PSScriptRoot\Engine\Network.ps1"
if($env:ISOMETRIA_RENDER -and $env:ISOMETRIA_RENDER_LANG -in @('ES','EN')){$script:Lang=$env:ISOMETRIA_RENDER_LANG}

if (-not (Test-Admin) -and $env:ISOMETRIA_NOSHOW -ne '1' -and -not $env:ISOMETRIA_RENDER) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo 'powershell'
    $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    $psi.Verb = 'runas'
    try { [System.Diagnostics.Process]::Start($psi) | Out-Null } catch { Write-Host 'Necesita admin.' }
    exit
}

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
Add-Type -AssemblyName System.Windows.Forms, System.Drawing   # NotifyIcon (bandeja)
. "$PSScriptRoot\Engine\Presentation.ps1"

try {
    $dwmCode = @"
using System;
using System.Runtime.InteropServices;
[StructLayout(LayoutKind.Sequential)]
public struct ISOMETRY_MARGINS { public int Left, Right, Top, Bottom; }
public class IsometryDWM {
    [DllImport("dwmapi.dll", PreserveSig = true)]
    public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);
    [DllImport("dwmapi.dll", PreserveSig = true)]
    public static extern int DwmExtendFrameIntoClientArea(IntPtr hwnd, ref ISOMETRY_MARGINS margins);
}
"@
    Add-Type -TypeDefinition $dwmCode -Language CSharp -ErrorAction SilentlyContinue
} catch {}

function Convert-HexToColorRef([string]$Hex){
    $h=$Hex.TrimStart('#')
    if($h.Length -eq 8){ $h=$h.Substring(2,6) }
    if($h.Length -ne 6){return 0x00140F0B}
    $r=[Convert]::ToInt32($h.Substring(0,2),16)
    $g=[Convert]::ToInt32($h.Substring(2,2),16)
    $b=[Convert]::ToInt32($h.Substring(4,2),16)
    return (($b -shl 16) -bor ($g -shl 8) -bor $r)
}
function Set-WindowTheme($Window){
    try {
        $handle=(New-Object Windows.Interop.WindowInteropHelper($Window)).EnsureHandle()
        [int]$dark = if($Palette.IsLight){ 0 } else { 1 }
        [void][IsometryDWM]::DwmSetWindowAttribute($handle,20,[ref]$dark,4)
        [int]$caption = Convert-HexToColorRef $Palette.Bg
        [int]$text    = Convert-HexToColorRef $Palette.Text
        [int]$border  = Convert-HexToColorRef $Palette.Divider
        [void][IsometryDWM]::DwmSetWindowAttribute($handle,35,[ref]$caption,4)
        [void][IsometryDWM]::DwmSetWindowAttribute($handle,36,[ref]$text,4)
        [void][IsometryDWM]::DwmSetWindowAttribute($handle,34,[ref]$border,4)
        [int]$round = 2
        [void][IsometryDWM]::DwmSetWindowAttribute($handle,33,[ref]$round,4)
        if($Palette.UseBackdrop){
            [int]$backdrop = if($script:ActiveThemeName -eq 'FluentGlass'){ 3 } else { 2 }
            [void][IsometryDWM]::DwmSetWindowAttribute($handle,38,[ref]$backdrop,4)
        }
    } catch {}
}
function Apply-DarkThemeToWindow($Window){
    $Window.Add_SourceInitialized({Set-WindowTheme $args[0]})
    $Window.Add_Activated({Set-WindowTheme $args[0]})
    Set-WindowTheme $Window
}

# ============================================================
#  Paleta dinámica (IsoGold / Win11Dark / Win11Light)
# ============================================================
$script:ActiveThemeName = Get-ActiveThemeName
$Palette = Get-ThemePalette $script:ActiveThemeName
$RiskColor = if($Palette.IsLight){
    @{ Safe='#107C41'; Medium='#B76E00'; High='#C45100'; Danger='#C42B1C' }
} else {
    @{ Safe='#82CAA8'; Medium='#E4BE75'; High='#E4A07D'; Danger='#E48D96' }
}
$script:IconFontFamily = New-Object Windows.Media.FontFamily 'Segoe MDL2 Assets'
function B([string]$hex){ Get-UiBrush $hex }

# ============================================================
#  Geometría: paneles y botones squircle
# ============================================================
function New-Panel {
    param([string]$Fill='#00000000',[string]$Stroke=$Palette.Divider,[double]$C=14)
    $grid=New-Object Windows.Controls.Grid
    $path=New-Object Windows.Shapes.Rectangle; $path.Fill=B $Fill; $path.Stroke=B $Stroke; $path.StrokeThickness=1; $path.SnapsToDevicePixels=$true
    if($C -gt 0){ $path.RadiusX=$C; $path.RadiusY=$C }
    [void]$grid.Children.Add($path)
    return $grid
}
function New-ChButton {
    param([string]$Text,[double]$W=[double]::NaN,[double]$H=38,[double]$FS=11.5,[switch]$Primary,[string]$Stroke=$Palette.Divider)
    $button=New-Object Windows.Controls.Button
    $button.Width=$W;$button.Height=$H;$button.Margin='0,0,8,8';$button.Padding='14,0';$button.Cursor='Hand'
    $button.Style=$win.FindResource('IsoButton')
    $button.BorderBrush=B $Stroke;$button.Background=B $Palette.Panel;$button.Foreground=B $Palette.Text
    if($Primary){$button.Background=B $Palette.Accent;$button.BorderBrush=B $Palette.Accent;$button.Foreground=B $Palette.Bg}
    $textBlock=New-Object Windows.Controls.TextBlock
    $textBlock.Text=$Text;$textBlock.FontSize=$FS;$textBlock.FontWeight='SemiBold';$textBlock.VerticalAlignment='Center';$textBlock.HorizontalAlignment='Center';$textBlock.TextTrimming='CharacterEllipsis'
    $button.Content=$textBlock;$button.Tag=@{Text=$textBlock}
    [Windows.Automation.AutomationProperties]::SetName($button,$Text)
    return $button
}

function Show-ThemedMessage([string]$Title, [string]$Message, [string]$Icon = "$([char]0xE73E)", [bool]$IsWarning = $false){
    $dlg = New-Object Windows.Window
    $dlg.Title = $Title; $dlg.Width = 560; $dlg.Height = 360; $dlg.MinHeight=260; $dlg.MaxHeight=[System.Windows.SystemParameters]::WorkArea.Height-40; $dlg.ResizeMode = 'CanResizeWithGrip'
    $dlg.WindowStartupLocation = 'CenterOwner'; $dlg.Owner = $win
    $dlg.Background = B $Palette.Bg; $dlg.FontFamily = 'Segoe UI'
    Apply-DarkThemeToWindow $dlg
    
    $root = New-Object Windows.Controls.Grid; $root.Margin = '20'
    $root.RowDefinitions.Add((New-Object Windows.Controls.RowDefinition -Property @{Height=[Windows.GridLength]::new(1, [Windows.GridUnitType]::Star)}))
    $root.RowDefinitions.Add((New-Object Windows.Controls.RowDefinition -Property @{Height=[Windows.GridLength]::Auto}))

    $topGrid = New-Object Windows.Controls.Grid
    $topGrid.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{Width=[Windows.GridLength]::Auto}))
    $topGrid.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{Width=[Windows.GridLength]::new(1, [Windows.GridUnitType]::Star)}))

    $icColor = if($IsWarning){ $RiskColor.Medium } else { $Palette.Accent }
    $ic = New-VectorIcon -Name $(if($IsWarning){'warning'}else{'check'}) -Size 28 -Color $icColor -StrokeThickness 2.0
    $ic.Margin = '0,0,16,0'; $ic.VerticalAlignment = 'Top'
    [Windows.Controls.Grid]::SetColumn($ic, 0); [void]$topGrid.Children.Add($ic)

    $sp = New-Object Windows.Controls.StackPanel
    $t = New-Object Windows.Controls.TextBlock
    $t.Text = $Title; $t.Foreground = B $Palette.Accent; $t.FontSize = 15; $t.FontWeight = 'Bold'; $t.Margin = '0,0,0,6'
    $m = New-Object Windows.Controls.TextBlock
    $m.Text = $Message; $m.Foreground = B $Palette.Text; $m.FontSize = 12; $m.TextWrapping = 'Wrap'
    [void]$sp.Children.Add($t); [void]$sp.Children.Add($m)
    [Windows.Controls.Grid]::SetColumn($sp, 1); [void]$topGrid.Children.Add($sp)

    $messageScroll=New-Object Windows.Controls.ScrollViewer;$messageScroll.Content=$topGrid;$messageScroll.VerticalScrollBarVisibility='Auto';$messageScroll.HorizontalScrollBarVisibility='Disabled'
    [Windows.Controls.Grid]::SetRow($messageScroll, 0); [void]$root.Children.Add($messageScroll)

    $bar = New-Object Windows.Controls.StackPanel; $bar.Orientation = 'Horizontal'; $bar.HorizontalAlignment = 'Right'; $bar.Margin = '0,14,0,0'
    $okBtn = New-ChButton -Text (Get-Locale 'UI_ACCEPT') -W 110 -H 32 -FS 10.5 -Primary
    $okBtn.IsDefault=$true;$okBtn.IsCancel=$true
    $okBtn.Add_Click({ $dlg.Close() })
    [void]$bar.Children.Add($okBtn)
    [Windows.Controls.Grid]::SetRow($bar, 1); [void]$root.Children.Add($bar)

    $dlg.Content = $root
    [void]$dlg.ShowDialog()
}

function Show-ThemedConfirm([string]$Title, [string]$Message, [string]$ConfirmText = 'Aceptar', [string]$CancelText = 'Cancelar', [bool]$IsDanger = $false){
    $dlg = New-Object Windows.Window
    $dlg.Title = $Title; $dlg.Width = 560; $dlg.Height = 400; $dlg.MinHeight=280; $dlg.MaxHeight=[System.Windows.SystemParameters]::WorkArea.Height-40; $dlg.ResizeMode = 'CanResizeWithGrip'
    $dlg.WindowStartupLocation = 'CenterOwner'; $dlg.Owner = $win
    $dlg.Background = B $Palette.Bg; $dlg.FontFamily = 'Segoe UI'
    Apply-DarkThemeToWindow $dlg
    
    $root = New-Object Windows.Controls.Grid; $root.Margin = '20'
    $root.RowDefinitions.Add((New-Object Windows.Controls.RowDefinition -Property @{Height=[Windows.GridLength]::new(1, [Windows.GridUnitType]::Star)}))
    $root.RowDefinitions.Add((New-Object Windows.Controls.RowDefinition -Property @{Height=[Windows.GridLength]::Auto}))

    $topGrid = New-Object Windows.Controls.Grid
    $topGrid.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{Width=[Windows.GridLength]::Auto}))
    $topGrid.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{Width=[Windows.GridLength]::new(1, [Windows.GridUnitType]::Star)}))

    $icColor = if($IsDanger){ $RiskColor.Danger } else { $RiskColor.Medium }
    $ic = New-VectorIcon -Name 'warning' -Size 28 -Color $icColor -StrokeThickness 2.0
    $ic.Margin = '0,0,16,0'; $ic.VerticalAlignment = 'Top'
    [Windows.Controls.Grid]::SetColumn($ic, 0); [void]$topGrid.Children.Add($ic)

    $sp = New-Object Windows.Controls.StackPanel
    $t = New-Object Windows.Controls.TextBlock
    $t.Text = $Title; $t.Foreground = B $Palette.Accent; $t.FontSize = 15; $t.FontWeight = 'Bold'; $t.Margin = '0,0,0,6'
    $m = New-Object Windows.Controls.TextBlock
    $m.Text = $Message; $m.Foreground = B $Palette.Text; $m.FontSize = 12; $m.TextWrapping = 'Wrap'
    [void]$sp.Children.Add($t); [void]$sp.Children.Add($m)
    [Windows.Controls.Grid]::SetColumn($sp, 1); [void]$topGrid.Children.Add($sp)

    $messageScroll=New-Object Windows.Controls.ScrollViewer;$messageScroll.Content=$topGrid;$messageScroll.VerticalScrollBarVisibility='Auto';$messageScroll.HorizontalScrollBarVisibility='Disabled'
    [Windows.Controls.Grid]::SetRow($messageScroll, 0); [void]$root.Children.Add($messageScroll)

    $bar = New-Object Windows.Controls.StackPanel; $bar.Orientation = 'Horizontal'; $bar.HorizontalAlignment = 'Right'; $bar.Margin = '0,14,0,0'
    $cancel = New-ChButton -Text $CancelText -W 100 -H 32 -FS 10 -Stroke $Palette.Divider
    $confirm = New-ChButton -Text $ConfirmText -W 140 -H 32 -FS 10 -Primary
    $script:ThemedConfirmResult = $false
    $cancel.IsCancel=$true
    $cancel.Add_Click({ $script:ThemedConfirmResult = $false; $dlg.Close() })
    $confirm.Add_Click({ $script:ThemedConfirmResult = $true; $dlg.Close() })
    [void]$bar.Children.Add($cancel); [void]$bar.Children.Add($confirm)
    [Windows.Controls.Grid]::SetRow($bar, 1); [void]$root.Children.Add($bar)

    $dlg.Content = $root
    [void]$dlg.ShowDialog()
    return [bool]$script:ThemedConfirmResult
}

# ============================================================
#  Hardware + filtro
# ============================================================
$hw=Get-HardwareInfo
$script:Compatibility=Get-CompatibilityContext -Hardware $hw
Write-Log "Inicio. $($hw.CPU) | RAM $($hw.RamGB)GB | Laptop=$($hw.IsLaptop) | NVIDIA=$($hw.HasNvidia) | build $($hw.Build)" 'INFO'
function Test-HardwareMatch { param($t)
    switch ($t.Hardware) {
        'NVIDIA'{return $hw.HasNvidia};'AMDGpu'{return $hw.HasAMDGpu};'Intel'{return $hw.IsIntel}
        'AMD'{return $hw.IsAMD};'Laptop'{return $hw.IsLaptop};default{return $true} }
}
$tweaks=@(Get-Catalog | Where-Object { Test-HardwareMatch $_ })
$script:TweakById=@{};foreach($t in $tweaks){$script:TweakById[$t.Id]=$t}
$script:FavoritesPath=Join-Path $script:ProfDir 'favorites.json'
$script:Favorites=@{}
function Load-Favorites {
    $script:Favorites=@{}
    if(Test-Path $script:FavoritesPath){
        try {
            foreach($id in @(Get-Content $script:FavoritesPath -Raw | ConvertFrom-Json)){
                if($id){ $script:Favorites[$id]=$true }
            }
        } catch {
            Write-Log "No se pudieron leer favoritos: $($_.Exception.Message)" 'WARN'
        }
    }
}
function Save-Favorites {
    try {
        $ids=@($script:Favorites.Keys | Sort-Object)
        if($ids.Count -eq 0){ '[]' | Set-Content $script:FavoritesPath -Encoding UTF8 }
        else{ $ids | ConvertTo-Json | Set-Content $script:FavoritesPath -Encoding UTF8 }
    } catch {
        Write-Log "No se pudieron guardar favoritos: $($_.Exception.Message)" 'WARN'
    }
}
function Test-Favorite([string]$Id){ return $script:Favorites.ContainsKey($Id) }
function Get-FavoriteGlyph([string]$Id){ if(Test-Favorite $Id){ return "$([char]0xE735)" } else { return "$([char]0xE734)" } }
Load-Favorites
$script:ActiveProfileLabel = Get-Locale 'UI_HOME_DETAIL_PROFILE_MANUAL'

# ============================================================
#  Cache del journal (1 sola lectura al arrancar)
# ============================================================
$script:TweakStateLabels=@{}
$script:UiRecords=@(Get-Journal)
$script:UiRecordIndex=New-UiRecordIndex $script:UiRecords
$script:UiRecordRevision=0;$script:UiCurrentValues=@{};$script:DetailTweakId='';$script:DetailRevision=-1
$script:UiLastActivity=Get-UiLastActivity @(Get-HistoryEntries 80)
$journalIds=@{};foreach($id in $script:UiRecordIndex.ByTweak.Keys){$journalIds[$id]=$true}
$script:JournalCount=$script:UiRecordIndex.Count

# Hashtable sincronizado para tareas en segundo plano (ping, DNS)
$script:Async=[hashtable]::Synchronized(@{})

# ============================================================
#  XAML (estilos: toggle animado, scrollbar minimal, tooltips)
# ============================================================
[xml]$xaml=@"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="ISOMETRY Protocol" Height="900" Width="1460" MinHeight="640" MinWidth="1000"
        WindowStartupLocation="CenterScreen" WindowStyle="SingleBorderWindow" ResizeMode="CanResize"
        Background="$($Palette.Bg)" FontFamily="Segoe UI Variable Text, Segoe UI" UseLayoutRounding="True" TextOptions.TextFormattingMode="Display">
  <Window.Resources>
    <Style x:Key="IsoButton" TargetType="Button">
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="Button">
          <Grid>
            <Border x:Name="FocusRing" BorderBrush="$($Palette.Accent)" BorderThickness="2" CornerRadius="11" Margin="-3" Visibility="Collapsed"/>
            <Border x:Name="Surface" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="8" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" RecognizesAccessKey="True"/>
            </Border>
          </Grid>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Surface" Property="BorderBrush" Value="$($Palette.AccentHi)"/></Trigger>
            <Trigger Property="IsPressed" Value="True"><Setter TargetName="Surface" Property="Opacity" Value="0.78"/></Trigger>
            <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="FocusRing" Property="Visibility" Value="Visible"/></Trigger>
            <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.4"/><Setter Property="Cursor" Value="Arrow"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>

    <!-- Toggle Switch: thumb deslizante animado -->
    <Style TargetType="CheckBox">
      <Setter Property="Foreground" Value="$($Palette.Text)"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="CheckBox">
          <StackPanel Orientation="Horizontal" Background="Transparent">
            <Border x:Name="Track" Width="38" Height="22" CornerRadius="11" Background="$($Palette.TrackOff)" BorderBrush="$($Palette.TrackBorder)" BorderThickness="1" Padding="3" VerticalAlignment="Center">
              <Ellipse x:Name="Thumb" Width="14" Height="14" Fill="$($Palette.TextDim)" HorizontalAlignment="Left"/>
            </Border>
            <ContentPresenter Margin="10,0,0,0" VerticalAlignment="Center"/>
          </StackPanel>
          <ControlTemplate.Triggers>
            <Trigger Property="IsChecked" Value="True"><Setter TargetName="Track" Property="Background" Value="$($Palette.Accent)"/><Setter TargetName="Track" Property="BorderBrush" Value="$($Palette.Accent)"/><Setter TargetName="Thumb" Property="Fill" Value="$($Palette.Bg)"/><Setter TargetName="Thumb" Property="HorizontalAlignment" Value="Right"/></Trigger>
            <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="Track" Property="BorderBrush" Value="$($Palette.AccentHi)"/><Setter TargetName="Track" Property="BorderThickness" Value="2"/></Trigger>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Track" Property="BorderBrush" Value="$($Palette.AccentHi)"/></Trigger>
            <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.4"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>
    <Style TargetType="TextBox">
      <Setter Property="Background" Value="Transparent"/><Setter Property="Foreground" Value="$($Palette.Text)"/>
      <Setter Property="CaretBrush" Value="$($Palette.Accent)"/><Setter Property="SelectionBrush" Value="$($Palette.Accent)"/><Setter Property="BorderThickness" Value="0"/>
    </Style>
    <Style TargetType="ComboBoxItem">
      <Setter Property="Foreground" Value="$($Palette.Text)"/><Setter Property="Padding" Value="12,10"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ComboBoxItem">
        <Border x:Name="ItemSurface" Background="Transparent" CornerRadius="5" Padding="{TemplateBinding Padding}"><ContentPresenter/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsHighlighted" Value="True"><Setter TargetName="ItemSurface" Property="Background" Value="$($Palette.ComboItemHover)"/></Trigger>
          <Trigger Property="IsSelected" Value="True"><Setter TargetName="ItemSurface" Property="Background" Value="$($Palette.ComboItemHover)"/><Setter Property="Foreground" Value="$($Palette.Accent)"/></Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.4"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="ComboBox">
      <Setter Property="Foreground" Value="$($Palette.Text)"/><Setter Property="Background" Value="$($Palette.Panel)"/><Setter Property="BorderBrush" Value="$($Palette.Divider)"/>
      <Setter Property="MinHeight" Value="42"/><Setter Property="MaxDropDownHeight" Value="260"/><Setter Property="ScrollViewer.CanContentScroll" Value="True"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ComboBox">
        <Grid>
          <Border x:Name="SelectSurface" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="8"/>
          <ToggleButton Focusable="False" IsTabStop="False" ClickMode="Press" IsChecked="{Binding IsDropDownOpen, RelativeSource={RelativeSource TemplatedParent}, Mode=TwoWay}">
            <ToggleButton.Template><ControlTemplate TargetType="ToggleButton"><Border Background="Transparent"/></ControlTemplate></ToggleButton.Template>
          </ToggleButton>
          <ContentPresenter IsHitTestVisible="False" Margin="12,0,38,0" VerticalAlignment="Center" Content="{TemplateBinding SelectionBoxItem}" ContentTemplate="{TemplateBinding SelectionBoxItemTemplate}"/>
          <Path IsHitTestVisible="False" Data="M 0 0 L 5 5 L 10 0" Stroke="$($Palette.Accent)" StrokeThickness="1.5" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,14,0"/>
          <Popup x:Name="PART_Popup" Placement="Bottom" IsOpen="{TemplateBinding IsDropDownOpen}" AllowsTransparency="True" Focusable="False" PopupAnimation="Fade">
            <Border MinWidth="{TemplateBinding ActualWidth}" Background="$($Palette.ComboPop)" BorderBrush="$($Palette.TrackBorder)" BorderThickness="1" CornerRadius="8" Padding="4" Margin="0,4,0,0">
              <ScrollViewer MaxHeight="{TemplateBinding MaxDropDownHeight}" CanContentScroll="True"><ItemsPresenter KeyboardNavigation.DirectionalNavigation="Contained"/></ScrollViewer>
            </Border>
          </Popup>
        </Grid>
        <ControlTemplate.Triggers>
          <Trigger Property="IsKeyboardFocusWithin" Value="True"><Setter TargetName="SelectSurface" Property="BorderBrush" Value="$($Palette.Accent)"/></Trigger>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="SelectSurface" Property="BorderBrush" Value="$($Palette.Accent)"/></Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.4"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="ToolTip">
      <Setter Property="Background" Value="$($Palette.Panel)"/><Setter Property="Foreground" Value="$($Palette.Text)"/>
      <Setter Property="BorderBrush" Value="$($Palette.Divider)"/><Setter Property="BorderThickness" Value="1"/>
      <Setter Property="Padding" Value="12,10"/><Setter Property="HasDropShadow" Value="False"/>
      <Setter Property="FontFamily" Value="Segoe UI"/>
    </Style>
    <Style TargetType="ProgressBar">
      <Setter Property="Background" Value="Transparent"/><Setter Property="Foreground" Value="$($Palette.Accent)"/>
      <Setter Property="BorderBrush" Value="$($Palette.Divider)"/><Setter Property="BorderThickness" Value="1"/>
    </Style>
    <!-- ScrollBar minimal: track invisible, thumb redondeado -->
    <Style TargetType="ScrollBar">
      <Setter Property="Width" Value="8"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="ScrollBar">
          <Grid Background="Transparent">
            <Track x:Name="PART_Track" Orientation="{TemplateBinding Orientation}" IsDirectionReversed="True">
              <Track.DecreaseRepeatButton>
                <RepeatButton Command="ScrollBar.PageUpCommand" Opacity="0" Focusable="False" IsTabStop="False"/>
              </Track.DecreaseRepeatButton>
              <Track.Thumb>
                <Thumb>
                  <Thumb.Template>
                    <ControlTemplate TargetType="Thumb">
                      <Border x:Name="tb" Background="$($Palette.Divider)" CornerRadius="4" Margin="1"/>
                      <ControlTemplate.Triggers>
                        <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="tb" Property="Background" Value="$($Palette.Accent)"/></Trigger>
                        <Trigger Property="IsDragging" Value="True"><Setter TargetName="tb" Property="Background" Value="$($Palette.AccentHi)"/></Trigger>
                      </ControlTemplate.Triggers>
                    </ControlTemplate>
                  </Thumb.Template>
                </Thumb>
              </Track.Thumb>
              <Track.IncreaseRepeatButton>
                <RepeatButton Command="ScrollBar.PageDownCommand" Opacity="0" Focusable="False" IsTabStop="False"/>
              </Track.IncreaseRepeatButton>
            </Track>
          </Grid>
          <ControlTemplate.Triggers>
            <Trigger Property="Orientation" Value="Horizontal">
              <Setter TargetName="PART_Track" Property="IsDirectionReversed" Value="False"/>
            </Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
      <Style.Triggers>
        <Trigger Property="Orientation" Value="Horizontal">
          <Setter Property="Width" Value="Auto"/>
          <Setter Property="Height" Value="8"/>
        </Trigger>
      </Style.Triggers>
    </Style>
  </Window.Resources>

  <Grid>
    <Grid x:Name="Root" Margin="24,16,24,16">
      <Grid.RowDefinitions>
        <RowDefinition Height="Auto"/> <!-- Top Bar -->
        <RowDefinition Height="*"/>    <!-- Main Layout -->
        <RowDefinition Height="Auto"/> <!-- Status Bar -->
      </Grid.RowDefinitions>

      <!-- Top Bar -->
      <Grid Grid.Row="0" Margin="0,0,0,22">
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="Auto"/>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="Auto"/>
          <ColumnDefinition Width="Auto"/>
          <ColumnDefinition Width="Auto"/>
        </Grid.ColumnDefinitions>

        <ContentControl x:Name="BrandHost" Grid.Column="0" VerticalAlignment="Center"/>

        <Border x:Name="SearchBorder" Grid.Column="2" Width="260" Height="36" CornerRadius="9" BorderBrush="$($Palette.Divider)" BorderThickness="1" VerticalAlignment="Center" Margin="0,0,16,0">
          <Grid>
            <TextBlock x:Name="SearchHint" Foreground="$($Palette.TextFaint)" FontSize="11" FontFamily="Segoe UI" FontWeight="SemiBold" VerticalAlignment="Center" Margin="10,0,0,0" IsHitTestVisible="False"/>
            <TextBox x:Name="SearchBox" FontSize="12" FontFamily="Segoe UI" VerticalAlignment="Center" Margin="8,0,8,0"
                     Background="Transparent" Foreground="$($Palette.Text)" BorderThickness="0" CaretBrush="$($Palette.Accent)"/>
          </Grid>
        </Border>

        <ContentControl x:Name="RefreshHost" Grid.Column="3" VerticalAlignment="Center" Margin="0,0,12,0"/>
        <StackPanel Grid.Column="4" Orientation="Vertical" HorizontalAlignment="Right" VerticalAlignment="Center">
          <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,0,0,4">
            <TextBlock x:Name="ThemeToggle" Text="[ $($Palette.Label) ]" Background="Transparent" Foreground="$($Palette.TextDim)" FontSize="11" FontFamily="Segoe UI" FontWeight="SemiBold" Cursor="Hand" Margin="0,0,10,0"/>
            <TextBlock x:Name="LangToggle" Text="[ ES | EN ]" Background="Transparent" Foreground="$($Palette.Accent)" FontSize="11" FontFamily="Segoe UI" FontWeight="Bold" Cursor="Hand"/>
          </StackPanel>
          <TextBlock Text="v3.1" Foreground="$($Palette.TextFaint)" FontSize="11" FontFamily="Segoe UI" FontWeight="SemiBold" HorizontalAlignment="Right"/>
        </StackPanel>
      </Grid>

      <!-- Main Layout -->
      <Grid Grid.Row="1">
        <Grid.ColumnDefinitions>
          <ColumnDefinition x:Name="SidebarCol" Width="74"/>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition x:Name="DetailCol" Width="310"/>
        </Grid.ColumnDefinitions>
        <Grid.RowDefinitions>
          <RowDefinition Height="*"/>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>

        <ContentControl x:Name="SideHost" Grid.Column="0" Grid.RowSpan="4" Margin="0,0,16,0"/>

        <ContentControl x:Name="ListHost" Grid.Column="1" Grid.Row="0"/>
        
        <ContentControl x:Name="DetailHost" Grid.Column="2" Grid.Row="0" Margin="16,0,0,0"/>

        <StackPanel x:Name="OperationStrip" Grid.Column="1" Grid.ColumnSpan="2" Grid.Row="1" Margin="2,12,2,0" Visibility="Collapsed">
          <DockPanel Margin="0,0,0,6">
            <Button x:Name="CancelOperation" DockPanel.Dock="Right" Padding="12,5" Margin="12,0,0,0" Background="#202B38" Foreground="#E4C37C" BorderBrush="#675B40" FontSize="11"/>
            <TextBlock x:Name="OperationText" Foreground="#E4C37C" FontSize="11" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
          </DockPanel>
          <ProgressBar x:Name="Prog" Height="6" Minimum="0" Foreground="#E4C37C" Background="#202B38" BorderThickness="0" Visibility="Collapsed"/>
        </StackPanel>

        <Grid Grid.Column="1" Grid.ColumnSpan="2" Grid.Row="2" Margin="0,14,0,0">
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="*"/>
            <ColumnDefinition Width="Auto"/>
          </Grid.ColumnDefinitions>
          <ContentControl x:Name="BtnHost" Grid.Column="0" VerticalAlignment="Center"/>
          <ContentControl x:Name="ConsoleBtnHost" Grid.Column="1" VerticalAlignment="Top"/>
        </Grid>

        <Border x:Name="ConsoleWrap" Grid.Column="1" Grid.ColumnSpan="2" Grid.Row="3" Height="0" ClipToBounds="True">
          <ContentControl x:Name="ConsoleHost"/>
        </Border>
      </Grid>

      <!-- Status Bar -->
      <Grid Grid.Row="2" Margin="0,10,0,0" MinHeight="20">
        <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
        <TextBlock x:Name="StatusPing" Foreground="#7D8B9C" FontSize="11" FontFamily="Segoe UI" FontWeight="SemiBold" VerticalAlignment="Center" HorizontalAlignment="Left"/>
        <TextBlock x:Name="StatusR" Grid.Column="1" TextTrimming="CharacterEllipsis" Margin="16,0,0,0" Foreground="#7D8B9C" FontSize="11" FontFamily="Segoe UI" FontWeight="SemiBold" VerticalAlignment="Center" HorizontalAlignment="Right"/>
      </Grid>
    </Grid>
  </Grid>
</Window>
"@
$win=[Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
Apply-DarkThemeToWindow $win
if(-not $env:ISOMETRIA_RENDER -and $env:ISOMETRIA_NOSHOW -ne '1'){
    $workArea=[Windows.SystemParameters]::WorkArea
    $win.MinWidth=[math]::Min(1000,[math]::Max(800,$workArea.Width-32))
    $win.MinHeight=[math]::Min(640,[math]::Max(480,$workArea.Height-32))
    $win.Width=[math]::Min(1460,$workArea.Width-32);$win.Height=[math]::Min(900,$workArea.Height-32)
}

$win.Add_Closing({
    if($script:GameSessionActive -and -not $script:OperationBusy){
        $args[1].Cancel=$true;$script:CloseAfterSession=$true
        Start-UIEngineOperation 'session-end'
        return
    }
    if($script:OperationBusy){
        if($script:GameSessionActive){$script:CloseAfterSession=$true;$script:SessionEndQueued=$true}
        $args[1].Cancel=$true
        [void](Request-EngineCancellation)
        if($win.FindName('OperationText')){$win.FindName('OperationText').Text=Get-Locale 'UI_OPERATION_CANCELLING'}
    }
})
$win.Add_Closed({
    $script:Async.Run=$false
    if($uiTimer){ $uiTimer.Stop() }
    if($script:OperationTimer){$script:OperationTimer.Stop()}
    if($script:LiveTimer){ $script:LiveTimer.Stop() }
    if($script:GameSessionTimer){$script:GameSessionTimer.Stop()}
    if($timerCb -and $timerCb.IsChecked){ Set-TimerResolutionMax $false | Out-Null }
    Stop-BackgroundTasks
})

$uiTimer = New-Object Windows.Threading.DispatcherTimer
$uiTimer.Interval = [TimeSpan]::FromMilliseconds(800)
$uiTimer.Add_Tick({
    if ($StatusPing -and ($script:Async.Ping -ne $null)) {
        $p = $script:Async.Ping
        $j = $script:Async.Jit
        $l = $script:Async.Loss
        if ($p -lt 0) {
            $StatusPing.Text = "Ping: Timeout | Jit: -- | Loss: $l%"
            $StatusPing.Foreground = B $RiskColor.Danger
        } else {
            $StatusPing.Text = "Ping: ${p}ms | Jit: ${j}ms | Loss: $l%"
            $StatusPing.Foreground = B $Palette.TextDim
        }
    }
    if ($script:ImpactBusy -and ($script:Async.ImpactResult -ne $null)) {
        $res = $script:Async.ImpactResult
        $script:Async.ImpactResult = $null
        Receive-ImpactResult $res
    }
    if ($timerLbl) {
        $timerLbl.Text = ((Get-Locale 'UI_TIMER_CUR') -f (Get-TimerResolution))
    }
})

function Use-CheckStyle($cb){
    try { $cb.Style = $win.FindResource([Windows.Controls.CheckBox]) } catch {}
}

$script:SelfPath = if($PSCommandPath){ $PSCommandPath } else { $MyInvocation.MyCommand.Path }
$themeT=$win.FindName('ThemeToggle')
if($themeT){
    $themeT.Add_MouseLeftButtonDown({
        $order = @('IsoGold','Win11Dark','FluentGlass','Win11Light')
        $idx = [array]::IndexOf($order, $script:ActiveThemeName)
        $next = $order[($idx + 1) % $order.Count]
        Set-ActiveThemeName $next
        $relaunched=$false
        try {
            if ($script:IsConsolidated) {
                $exe=[System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
                if ($exe -and (Test-Path $exe)) { Start-Process -FilePath $exe; $relaunched=$true }
            } elseif ($script:SelfPath -and (Test-Path $script:SelfPath)) {
                Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$($script:SelfPath)`""
                $relaunched=$true
            }
        } catch {}
        if (-not $relaunched) { Write-Console 'Theme saved. Reopen app to apply.' }
        $win.Close()
        [Environment]::Exit(0)
    })
}
$langT=$win.FindName('LangToggle')
$langT.Add_MouseLeftButtonDown({
    $newLang = if($script:Lang -eq 'ES') { 'EN' } else { 'ES' }
    Set-Language $newLang
    # Ya estamos elevados: relanzar hereda la elevacion (el .cmd dispararia un
    # segundo UAC). En modo EXE hay que relanzar el propio ejecutable: no hay
    # script en disco que powershell -File pueda abrir.
    $relaunched=$false
    try {
        if ($script:IsConsolidated) {
            $exe=[System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
            if ($exe -and (Test-Path $exe)) { Start-Process -FilePath $exe; $relaunched=$true }
        } elseif ($script:SelfPath -and (Test-Path $script:SelfPath)) {
            Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$($script:SelfPath)`""
            $relaunched=$true
        }
    } catch {}
    if (-not $relaunched) { Write-Console (Get-Locale 'UI_LANG_RESTART_FAIL') }
    $win.Close()
    [Environment]::Exit(0)
})

# ============================================================
#  BRAND + NAV
# ============================================================
$spBrand=New-Object Windows.Controls.StackPanel; $spBrand.Margin='-2,0,12,0'
$brand=New-Object Windows.Controls.TextBlock; $brand.Text='ISOMETRY'; $brand.Foreground=B $Palette.Text; $brand.FontFamily='Segoe UI'; $brand.FontWeight='Bold'; $brand.FontSize=24
$brand2=New-Object Windows.Controls.TextBlock; $brand2.Text='P R O T O C O L'; $brand2.Foreground=B $Palette.Accent; $brand2.FontSize=10; $brand2.FontFamily='Segoe UI'; $brand2.FontWeight='Bold'; $brand2.Margin='3,0,0,0'
[void]$spBrand.Children.Add($brand); [void]$spBrand.Children.Add($brand2)
$win.FindName('BrandHost').Content=$spBrand

$sideBd=New-Object Windows.Controls.Border
$sideBd.Background=B $Palette.Fill1; $sideBd.BorderBrush=B $Palette.Divider; $sideBd.BorderThickness=1; $sideBd.CornerRadius=14; $sideBd.Padding='6,10,6,10'
$side = New-Object Windows.Controls.StackPanel; $side.Orientation='Vertical'; $side.VerticalAlignment='Stretch'; $side.HorizontalAlignment='Center'
$sideScroll=New-Object Windows.Controls.ScrollViewer
$sideScroll.VerticalScrollBarVisibility='Auto';$sideScroll.HorizontalScrollBarVisibility='Disabled';$sideScroll.Content=$side
$sideBd.Child=$sideScroll
$navEyebrow=New-Object Windows.Controls.TextBlock;$navEyebrow.Text=Get-Locale 'UI_NAV_EYEBROW';$navEyebrow.FontSize=9;$navEyebrow.FontWeight='SemiBold';$navEyebrow.Foreground=B $Palette.TextFaint;$navEyebrow.Visibility='Collapsed'
[void]$side.Children.Add($navEyebrow)
$navMap=@{}
$catOrder = @($tweaks | Group-Object Category | ForEach-Object { $_.Name })

function New-NavItem($key,$icon,$label){
    $resolvedIcon = switch($key){
        '__library' { 'library' }
        '__session' { 'games' }
        '__measure' { 'chart' }
        '__games'   { 'bolt' }
        default     { $icon }
    }
    $b=New-Object Windows.Controls.Border; $b.Width=46; $b.Height=42; $b.Margin='0,0,0,6'; $b.Cursor='Hand'; $b.Background=B '#00000000'; $b.CornerRadius=10
    $b.ToolTip = $label
    $dp=New-Object Windows.Controls.Grid
    $ix=New-VectorIcon -Name $resolvedIcon -Size 18 -Color $Palette.TextFaint -StrokeThickness 1.8
    $ix.HorizontalAlignment='Center'; $ix.VerticalAlignment='Center'
    $ixPath = $ix.Child.Children[0]
    $nm=New-Object Windows.Controls.TextBlock; $nm.Text=$label; $nm.FontSize=12; $nm.FontFamily='Segoe UI'; $nm.FontWeight='SemiBold'; $nm.Visibility='Collapsed'
    [void]$dp.Children.Add($ix); [void]$dp.Children.Add($nm)
    $b.Child=$dp; $b.Tag=@{ Key=$key; Name=$nm; IconPath=$ixPath }
    $b.Add_MouseEnter({ if($script:ActiveCat -ne $args[0].Tag.Key){ $args[0].Background=(B $Palette.HoverCard) } })
    $b.Add_MouseLeave({ if($script:ActiveCat -ne $args[0].Tag.Key){ $args[0].Background=(B '#00000000') } })
    $b.Add_MouseLeftButtonUp({ Set-CategoryFilter $args[0].Tag.Key })
    return $b
}

function New-SubNavItem($key, $label){
    $subIcon = switch($key){
        '__favorites'  { 'star-on' }
        '__all'        { 'grid' }
        'Rendimiento'  { 'cpu' }
        'Sistema'      { 'sys' }
        'Gráficos'     { 'gpu' }
        'Conectividad' { 'network' }
        'Experimental' { 'flask' }
        default        { 'grid' }
    }
    $b=New-Object Windows.Controls.Border; $b.Width=44; $b.Height=34; $b.Margin='0,0,0,4'; $b.Cursor='Hand'; $b.Background=B '#00000000'; $b.CornerRadius=8
    $b.ToolTip = $label
    $g=New-Object Windows.Controls.Grid
    $ix=New-VectorIcon -Name $subIcon -Size 16 -Color $Palette.TextFaint -StrokeThickness 1.7
    $ix.HorizontalAlignment='Center'; $ix.VerticalAlignment='Center'
    $ixPath = $ix.Child.Children[0]
    $nm=New-Object Windows.Controls.TextBlock; $nm.Text=$label; $nm.FontSize=12; $nm.FontFamily='Segoe UI Variable Text, Segoe UI'; $nm.Visibility='Collapsed'
    [void]$g.Children.Add($ix); [void]$g.Children.Add($nm)
    $b.Child=$g; $b.Tag=@{ Key=$key; Name=$nm; IconPath=$ixPath }
    $b.Add_MouseEnter({ if($script:ActiveCat -ne $args[0].Tag.Key){ $args[0].Background=(B $Palette.HoverCard) } })
    $b.Add_MouseLeave({ if($script:ActiveCat -ne $args[0].Tag.Key){ $args[0].Background=(B '#00000000') } })
    $b.Add_MouseLeftButtonUp({ Set-CategoryFilter $args[0].Tag.Key })
    return $b
}

# 1. Centro de Control
$navMap['__home'] = New-NavItem '__home' 'home' (Get-Locale 'UI_NAV_CONTROL')
[void]$side.Children.Add($navMap['__home'])

# 2. Catálogo de Tweaks (Expandible)
$script:TunerSubmenu = New-Object Windows.Controls.StackPanel; $script:TunerSubmenu.Visibility = 'Collapsed'; $script:TunerSubmenu.Margin = '0,0,0,4'; $script:TunerSubmenu.HorizontalAlignment='Center'

$bTuner = New-Object Windows.Controls.Border; $bTuner.Width=46; $bTuner.Height=42; $bTuner.Margin='0,0,0,4'; $bTuner.Cursor='Hand'; $bTuner.Background=B '#00000000'; $bTuner.CornerRadius=10
$bTuner.ToolTip = (Get-Locale 'UI_NAV_TUNER')
$tunerGrid = New-Object Windows.Controls.Grid
$tunerIcon = New-VectorIcon -Name 'tuner' -Size 18 -Color $Palette.TextFaint -StrokeThickness 1.8
$tunerIcon.HorizontalAlignment='Center'; $tunerIcon.VerticalAlignment='Center'
$tunerIconPath = $tunerIcon.Child.Children[0]
[void]$tunerGrid.Children.Add($tunerIcon)
$tunerName = New-Object Windows.Controls.TextBlock; $tunerName.Text=(Get-Locale 'UI_NAV_TUNER'); $tunerName.FontSize=12; $tunerName.FontFamily='Segoe UI'; $tunerName.FontWeight='SemiBold'; $tunerName.Visibility='Collapsed'
$tunerArrow = New-Object Windows.Controls.TextBlock; $tunerArrow.Text="$([char]0x25B8)"; $tunerArrow.Visibility='Collapsed'
[void]$tunerGrid.Children.Add($tunerName); [void]$tunerGrid.Children.Add($tunerArrow)
$bTuner.Child = $tunerGrid
$bTuner.Tag = @{ Key = ''; Name = $tunerName; IconPath = $tunerIconPath; Arrow = $tunerArrow; Submenu = $script:TunerSubmenu }
$bTuner.Add_MouseEnter({ if($script:ActiveCat -ne $args[0].Tag.Key){ $args[0].Background=(B $Palette.HoverCard) } })
$bTuner.Add_MouseLeave({ if($script:ActiveCat -ne $args[0].Tag.Key){ $args[0].Background=(B '#00000000') } })
$bTuner.Add_MouseLeftButtonUp({ 
    $tg = $args[0].Tag
    $isOpen = ($tg.Submenu.Visibility -eq 'Visible')
    $isCurrentlyInTuner = ($script:ActiveCat -in @('', '__all', '__favorites', 'Rendimiento', 'Sistema', 'Gráficos', 'Conectividad', 'Experimental'))
    if($isOpen -and $isCurrentlyInTuner){
        $tg.Submenu.Visibility = 'Collapsed'
        $tg.Arrow.Text = "$([char]0x25B8)"
    } else {
        $tg.Submenu.Visibility = 'Visible'
        $tg.Arrow.Text = "$([char]0x25BE)"
        Set-CategoryFilter ''
    }
})
$navMap[''] = $bTuner
[void]$side.Children.Add($bTuner)

# Subcategorías dentro del Catálogo de Tweaks
$navMap['__favorites'] = New-SubNavItem '__favorites' (Get-Locale 'UI_FAVORITES')
[void]$script:TunerSubmenu.Children.Add($navMap['__favorites'])

$navMap['__all'] = New-SubNavItem '__all' (Get-Locale 'UI_NAV_ALL_TWEAKS')
[void]$script:TunerSubmenu.Children.Add($navMap['__all'])

$navMap['Rendimiento'] = New-SubNavItem 'Rendimiento' (Get-Locale 'UI_NAV_SUB_PERF')
[void]$script:TunerSubmenu.Children.Add($navMap['Rendimiento'])

$navMap['Sistema'] = New-SubNavItem 'Sistema' (Get-Locale 'UI_NAV_SUB_SYS')
[void]$script:TunerSubmenu.Children.Add($navMap['Sistema'])

$navMap['Gráficos'] = New-SubNavItem 'Gráficos' (Get-Locale 'UI_NAV_SUB_GFX')
[void]$script:TunerSubmenu.Children.Add($navMap['Gráficos'])

$navMap['Conectividad'] = New-SubNavItem 'Conectividad' (Get-Locale 'UI_NAV_SUB_NET')
[void]$script:TunerSubmenu.Children.Add($navMap['Conectividad'])

$navMap['Experimental'] = New-SubNavItem 'Experimental' (Get-Locale 'UI_NAV_SUB_EXP')
[void]$script:TunerSubmenu.Children.Add($navMap['Experimental'])

[void]$side.Children.Add($script:TunerSubmenu)

# 3. Perfiles de Juegos
$navMap['Perfiles'] = New-NavItem 'Perfiles' 'games' (Get-Locale 'UI_NAV_GAMES')
[void]$side.Children.Add($navMap['Perfiles'])

# 4. Doctor de Red
$navMap['__network'] = New-NavItem '__network' 'network' (Get-Locale 'UI_NAV_NETWORK')
[void]$side.Children.Add($navMap['__network'])

# 5. Herramientas en Vivo
$navMap['__live'] = New-NavItem '__live' 'live' (Get-Locale 'UI_NAV_LIVE')
[void]$side.Children.Add($navMap['__live'])

# 6. Mantenimiento
$navMap['__cleaner'] = New-NavItem '__cleaner' 'maint' (Get-Locale 'UI_NAV_MAINT')
[void]$side.Children.Add($navMap['__cleaner'])

# 7. Historial
$navMap['__history'] = New-NavItem '__history' 'history' (Get-Locale 'UI_HISTORY_TITLE')
[void]$side.Children.Add($navMap['__history'])

$win.FindName('SideHost').Content=$sideBd

# ============================================================
#  LISTA: cards compactas en cuadrícula adaptativa de 2 columnas
# ============================================================
$listPanel=New-Panel
$scroll=New-Object Windows.Controls.ScrollViewer; $scroll.Margin='20,16,12,16'; $scroll.VerticalScrollBarVisibility='Auto'
$listSP=New-Object Windows.Controls.StackPanel; $scroll.Content=$listSP
$catalogHeading=New-Object Windows.Controls.TextBlock;$catalogHeading.Text=Get-Locale 'UI_CATALOG_TITLE';$catalogHeading.FontSize=26;$catalogHeading.FontWeight='SemiBold';$catalogHeading.Foreground=B $Palette.Text
$catalogSub=New-Object Windows.Controls.TextBlock;$catalogSub.Text=Get-Locale 'UI_CATALOG_SUB';$catalogSub.Foreground=B $Palette.TextDim;$catalogSub.FontSize=12;$catalogSub.LineHeight=19;$catalogSub.TextWrapping='Wrap';$catalogSub.Margin='0,8,0,16'
$CatalogCount=New-Object Windows.Controls.TextBlock;$CatalogCount.FontSize=11;$CatalogCount.Foreground=B $Palette.TextFaint;$CatalogCount.Margin='0,12,0,0'
$filterBar=New-Object Windows.Controls.WrapPanel
$script:CatalogFilter='all';$script:FilterButtons=@{}
foreach($filter in @('all','safe','selected','recorded')){
    $filterButton=New-ChButton -Text (Get-Locale ('UI_FILTER_'+$filter.ToUpperInvariant())) -H 30 -FS 10.5
    $filterButton.Tag.Filter=$filter
    $filterButton.Add_Click({
        $script:CatalogFilter=$args[0].Tag.Filter
        foreach($key in $script:FilterButtons.Keys){
            $active=$key -eq $script:CatalogFilter
            $script:FilterButtons[$key].BorderBrush=B $(if($active){$Palette.Accent}else{$Palette.Divider})
            $script:FilterButtons[$key].Foreground=B $(if($active){$Palette.Accent}else{$Palette.TextDim})
        }
        & $doFilter
    })
    $script:FilterButtons[$filter]=$filterButton
    [void]$filterBar.Children.Add($filterButton)
}
$script:FilterButtons.all.BorderBrush=B $Palette.Accent;$script:FilterButtons.all.Foreground=B $Palette.Accent
foreach($element in @($catalogHeading,$catalogSub,$filterBar,$CatalogCount)){[void]$listSP.Children.Add($element)}
$emptyState=New-Object Windows.Controls.StackPanel;$emptyState.Margin='0,64,0,48';$emptyState.Visibility='Collapsed'
$emptyTitle=New-Object Windows.Controls.TextBlock;$emptyTitle.Text=Get-Locale 'UI_EMPTY_TITLE';$emptyTitle.FontSize=21;$emptyTitle.Foreground=B $Palette.Text;$emptyTitle.HorizontalAlignment='Center'
$emptySub=New-Object Windows.Controls.TextBlock;$emptySub.Text=Get-Locale 'UI_EMPTY_SUB';$emptySub.FontSize=12;$emptySub.Foreground=B $Palette.TextDim;$emptySub.TextWrapping='Wrap';$emptySub.TextAlignment='Center';$emptySub.Margin='20,10,20,0'
[void]$emptyState.Children.Add($emptyTitle);[void]$emptyState.Children.Add($emptySub);[void]$listSP.Children.Add($emptyState)
[void]$listPanel.Children.Add($scroll)
# ListHost aloja paneles principales: Home, Tuner, Red, Mantenimiento
$homePanel=New-Panel
$homeScroll=New-Object Windows.Controls.ScrollViewer; $homeScroll.Margin='22,18,18,18'; $homeScroll.VerticalScrollBarVisibility='Auto'
$homeSP=New-Object Windows.Controls.StackPanel; $homeScroll.Content=$homeSP
[void]$homePanel.Children.Add($homeScroll)

$hero=New-Object Windows.Controls.Border;$hero.CornerRadius=16;$hero.Padding='26';$hero.Margin='0,0,0,20';$hero.BorderBrush=B $Palette.Divider;$hero.BorderThickness=1
$gradient=New-Object Windows.Media.LinearGradientBrush
$gradient.StartPoint=[Windows.Point]::new(0,0);$gradient.EndPoint=[Windows.Point]::new(1,1)
$heroStart = if($Palette.IsLight){'#FFFFFF'}else{'#1E2D3C'}
$heroEnd   = if($Palette.IsLight){'#E6EFFA'}else{'#121A24'}
$gradient.GradientStops.Add([Windows.Media.GradientStop]::new(([Windows.Media.ColorConverter]::ConvertFromString($heroStart)),0))
$gradient.GradientStops.Add([Windows.Media.GradientStop]::new(([Windows.Media.ColorConverter]::ConvertFromString($heroEnd)),1));$gradient.Freeze();$hero.Background=$gradient
$heroGrid=New-Object Windows.Controls.Grid
$heroGrid.ColumnDefinitions.Add([Windows.Controls.ColumnDefinition]::new());$heroGrid.ColumnDefinitions[0].Width=[Windows.GridLength]::new(1,[Windows.GridUnitType]::Star)
$heroGrid.ColumnDefinitions.Add([Windows.Controls.ColumnDefinition]::new());$heroGrid.ColumnDefinitions[1].Width=[Windows.GridLength]::new(240)
$heroCopy=New-Object Windows.Controls.StackPanel;$heroCopy.Margin='0,0,24,0'
$heroEyebrow=New-Object Windows.Controls.TextBlock;$heroEyebrow.Text=Get-Locale 'UI_HERO_EYEBROW';$heroEyebrow.FontSize=10;$heroEyebrow.FontWeight='SemiBold';$heroEyebrow.Foreground=B $Palette.Accent;$heroEyebrow.Margin='0,0,0,12'
$homeTitle=New-Object Windows.Controls.TextBlock;$homeTitle.Text=Get-Locale 'UI_HERO_TITLE';$homeTitle.FontSize=32;$homeTitle.FontWeight='SemiBold';$homeTitle.Foreground=B $Palette.Text;$homeTitle.TextWrapping='Wrap'
$homeSub=New-Object Windows.Controls.TextBlock;$homeSub.Text=Get-Locale 'UI_HERO_SUBTITLE';$homeSub.FontSize=12.5;$homeSub.LineHeight=20;$homeSub.Foreground=B $Palette.TextDim;$homeSub.TextWrapping='Wrap';$homeSub.Margin='0,10,0,18'
$hardwareLine=New-Object Windows.Controls.TextBlock;$hardwareLine.Text="$($hw.CPU)  /  $($hw.RamGB) GB";$hardwareLine.Foreground=B '#C3CEDB';$hardwareLine.FontSize=11;$hardwareLine.TextWrapping='Wrap'
foreach($element in @($heroEyebrow,$homeTitle,$homeSub,$hardwareLine)){[void]$heroCopy.Children.Add($element)}
[void]$heroGrid.Children.Add($heroCopy)
$heroStats=New-Object Windows.Controls.Border;$heroStats.Background=B '#111922';$heroStats.BorderBrush=B '#344558';$heroStats.BorderThickness=1;$heroStats.Padding='20';$heroStats.CornerRadius=12
$heroStatStack=New-Object Windows.Controls.StackPanel
$heroStatTitle=New-Object Windows.Controls.TextBlock;$heroStatTitle.Text=Get-Locale 'UI_HERO_SELECTION';$heroStatTitle.FontSize=10;$heroStatTitle.Foreground=B $Palette.TextDim;$heroStatTitle.FontWeight='SemiBold'
$heroSelected=New-Object Windows.Controls.TextBlock;$heroSelected.FontSize=40;$heroSelected.FontWeight='SemiBold';$heroSelected.Foreground=B $Palette.Accent;$heroSelected.Margin='0,6,0,4'
$heroRecorded=New-Object Windows.Controls.TextBlock;$heroRecorded.FontSize=11;$heroRecorded.Foreground=B $Palette.TextDim;$heroRecorded.TextWrapping='Wrap'
foreach($element in @($heroStatTitle,$heroSelected,$heroRecorded)){[void]$heroStatStack.Children.Add($element)}
$heroStats.Child=$heroStatStack;[Windows.Controls.Grid]::SetColumn($heroStats,1);[void]$heroGrid.Children.Add($heroStats)
$hero.Child=$heroGrid;[void]$homeSP.Children.Add($hero)
$script:HomeOverview=@{Selected=$heroSelected;Recorded=$heroRecorded}

$dashWrap=New-Object Windows.Controls.Primitives.UniformGrid;$dashWrap.Columns=4
[void]$homeSP.Children.Add($dashWrap)
function New-DashCard([string]$Icon,[string]$Title,[string]$Value){
    $bd=New-Object Windows.Controls.Border; $bd.MinHeight=122; $bd.Margin='0,0,12,12'; $bd.Padding='18'; $bd.CornerRadius=12
    $bd.Background=B $Palette.Card; $bd.BorderBrush=B $Palette.Divider; $bd.BorderThickness=1
    $sp=New-Object Windows.Controls.StackPanel
    $top=New-Object Windows.Controls.StackPanel; $top.Orientation='Horizontal'
    $ic=New-VectorIcon -Name $Icon -Size 18 -Color $Palette.Accent -StrokeThickness 1.8
    $ic.Margin='0,0,10,0'; $ic.VerticalAlignment='Center'
    $tt=New-Object Windows.Controls.TextBlock; $tt.Text=$Title; $tt.FontSize=11; $tt.FontWeight='Bold'; $tt.Foreground=B $Palette.TextDim; $tt.VerticalAlignment='Center'
    [void]$top.Children.Add($ic); [void]$top.Children.Add($tt)
    $val=New-Object Windows.Controls.TextBlock; $val.Text=$Value; $val.FontSize=18; $val.FontWeight='SemiBold'; $val.Foreground=B $Palette.Text; $val.TextWrapping='Wrap'; $val.Margin='0,12,0,0'
    $sub=New-Object Windows.Controls.TextBlock; $sub.Text=''; $sub.FontSize=10.5; $sub.Foreground=B $Palette.TextDim; $sub.TextWrapping='Wrap'; $sub.Margin='0,7,0,0'
    [void]$sp.Children.Add($top); [void]$sp.Children.Add($val); [void]$sp.Children.Add($sub)
    $bd.Child=$sp; [void]$dashWrap.Children.Add($bd)
    return @{ Value=$val; Sub=$sub }
}
$script:HomeHealth=New-DashCard 'shield' (Get-Locale 'UI_HOME_HEALTH') ''
$script:HomeSelection=New-DashCard 'tuner' (Get-Locale 'UI_HOME_SELECTION') ''
$script:HomeDevice=New-DashCard 'gpu' (Get-Locale 'UI_HOME_DETAIL_HARDWARE') ''
$script:HomeLast=New-DashCard 'history' (Get-Locale 'UI_HOME_LAST') ''

# --- HERO PRESETS ON HOME PANEL ---
$presetHeaderGrid = New-Object Windows.Controls.Grid; $presetHeaderGrid.Margin = '0,14,0,12'
$phc0 = New-Object Windows.Controls.ColumnDefinition; $phc0.Width = 'Auto'
$phc1 = New-Object Windows.Controls.ColumnDefinition; $phc1.Width = '*'
$presetHeaderGrid.ColumnDefinitions.Add($phc0); $presetHeaderGrid.ColumnDefinitions.Add($phc1)
$phsp = New-Object Windows.Controls.StackPanel; $phsp.Orientation = 'Horizontal'
$phix = New-Object Windows.Controls.TextBlock; $phix.Text = '01'; $phix.Foreground = B $Palette.Accent2; $phix.FontSize = 12; $phix.FontFamily = 'Segoe UI'; $phix.FontWeight = 'Bold'; $phix.VerticalAlignment = 'Center'; $phix.Margin = '0,0,12,0'
$phtt = New-Object Windows.Controls.TextBlock; $phtt.Text = (Get-Locale 'UI_HERO_PRESETS_TITLE'); $phtt.Foreground = B $Palette.Text; $phtt.FontSize = 16; $phtt.FontFamily = 'Segoe UI'; $phtt.FontWeight = 'SemiBold'; $phtt.VerticalAlignment = 'Center'
[void]$phsp.Children.Add($phix); [void]$phsp.Children.Add($phtt)
$phline = New-Object Windows.Shapes.Rectangle; $phline.Height = 1; $phline.Fill = B $Palette.Divider; $phline.VerticalAlignment = 'Center'; $phline.Margin = '14,0,0,0'
[Windows.Controls.Grid]::SetColumn($phline, 1)
[void]$presetHeaderGrid.Children.Add($phsp); [void]$presetHeaderGrid.Children.Add($phline)
[void]$homeSP.Children.Add($presetHeaderGrid)

$presetGrid = New-Object Windows.Controls.Primitives.UniformGrid;$presetGrid.Columns=3
[void]$homeSP.Children.Add($presetGrid)

$script:HeroPresetButtons=@()
function New-HeroPresetCard([string]$Icon, [string]$Badge, [string]$Title, [string]$Subtitle, [string]$Description, [string]$File, [string]$AccentColor=$Palette.Accent){
    $bd = New-Object Windows.Controls.Border
    $bd.MinHeight = 226; $bd.Margin = '0,0,12,12'; $bd.Padding = '20'; $bd.CornerRadius = 12
    $bd.Background = B $Palette.Card; $bd.BorderBrush = B $Palette.Divider; $bd.BorderThickness = 1
    
    $sp = New-Object Windows.Controls.StackPanel
    
    $top = New-Object Windows.Controls.Grid
    $top.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{Width=[Windows.GridLength]::Auto}))
    $top.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{Width=[Windows.GridLength]::new(1, [Windows.GridUnitType]::Star)}))
    
    $ic = New-VectorIcon -Name $Icon -Size 18 -Color $AccentColor -StrokeThickness 1.8
    [void]$top.Children.Add($ic)
    
    $badgeBd = New-Object Windows.Controls.Border; $badgeBd.CornerRadius = 3; $badgeBd.Padding = '6,2,6,2'; $badgeBd.BorderThickness = 1
    $badgeBd.BorderBrush = B $AccentColor; $badgeBd.HorizontalAlignment = 'Right'
    $badgeTx = New-Object Windows.Controls.TextBlock; $badgeTx.Text = $Badge; $badgeTx.FontSize = 8.5; $badgeTx.FontWeight = 'Bold'; $badgeTx.Foreground = B $AccentColor
    $badgeBd.Child = $badgeTx
    [Windows.Controls.Grid]::SetColumn($badgeBd, 1); [void]$top.Children.Add($badgeBd)
    
    [void]$sp.Children.Add($top)
    
    $tTx = New-Object Windows.Controls.TextBlock; $tTx.Text = $Title; $tTx.FontSize = 18; $tTx.FontWeight = 'Bold'; $tTx.Foreground = B $Palette.Text; $tTx.Margin = '0,16,0,6'
    $sTx = New-Object Windows.Controls.TextBlock; $sTx.Text = $Subtitle; $sTx.FontSize = 9.5; $sTx.Foreground = B $Palette.TextFaint; $sTx.Margin = '0,0,0,6'
    $dTx = New-Object Windows.Controls.TextBlock; $dTx.Text = $Description; $dTx.FontSize = 12; $dTx.Foreground = B $Palette.TextDim; $dTx.TextWrapping = 'Wrap'; $dTx.MinHeight = 60; $dTx.LineHeight=18
    [void]$sp.Children.Add($tTx); [void]$sp.Children.Add($sTx); [void]$sp.Children.Add($dTx)
    
    $btn = New-ChButton -Text (Get-Locale 'UI_HERO_BTN_APPLY_PRESET') -H 36 -FS 11
    $btn.HorizontalAlignment='Stretch';$btn.BorderBrush=B $AccentColor
    $btn.Margin = '0,16,0,0'
    $btn.Tag.PresetFile=$File; $btn.Tag.PresetTitle=$Title
    $script:HeroPresetButtons+=,$btn
    $btn.Add_Click({
        Import-Preset $args[0].Tag.PresetFile $args[0].Tag.PresetTitle
        Set-CategoryFilter ''
    })
    [void]$sp.Children.Add($btn)
    
    $bd.Child = $sp
    $bd.Add_MouseEnter({ $args[0].Background = (B $Palette.HoverCard) })
    $bd.Add_MouseLeave({ $args[0].Background = (B $Palette.Card) })
    [void]$presetGrid.Children.Add($bd)
}

New-HeroPresetCard 'bolt' (Get-Locale 'UI_PRESET_COMP_BADGE') (Get-Locale 'UI_HERO_PRESET_COMP_TITLE') (Get-Locale 'UI_PRESET_COMP_SUB') (Get-Locale 'UI_HERO_PRESET_COMP_DESC') 'gaming_competitivo.json' $Palette.Accent
New-HeroPresetCard 'shield' (Get-Locale 'UI_PRESET_SAFE_BADGE') (Get-Locale 'UI_HERO_PRESET_SAFE_TITLE') (Get-Locale 'UI_PRESET_SAFE_SUB') (Get-Locale 'UI_HERO_PRESET_SAFE_DESC') 'uso_general.json' $RiskColor.Safe
New-HeroPresetCard 'live' 'OBS & AUDIO' (Get-Locale 'UI_HERO_PRESET_STREAM_TITLE') (Get-Locale 'UI_PRESET_STREAM_SUB') (Get-Locale 'UI_HERO_PRESET_STREAM_DESC') 'streaming.json' '#8EBCE8'

$homeScroll.Add_SizeChanged({
    $width=$args[0].ActualWidth-16
    $dashWrap.Columns=Get-UiColumns $width 250 4
    $presetGrid.Columns=Get-UiColumns $width 310 3
    $heroGrid.ColumnDefinitions[1].Width=[Windows.GridLength]::new($(if($width -lt 800){180}else{240}))
    $homeTitle.FontSize=if($width -lt 800){26}else{32}
})

$networkPanel=New-Panel; $networkPanel.Visibility='Collapsed'
$livePanel=New-Panel; $livePanel.Visibility='Collapsed'
$cleanerPanel=New-Panel; $cleanerPanel.Visibility='Collapsed'
$hostGrid=New-Object Windows.Controls.Grid
$listPanel.Visibility='Collapsed'
[void]$hostGrid.Children.Add($homePanel); [void]$hostGrid.Children.Add($listPanel); [void]$hostGrid.Children.Add($cleanerPanel); [void]$hostGrid.Children.Add($networkPanel); [void]$hostGrid.Children.Add($livePanel)
$win.FindName('ListHost').Content=$hostGrid

$checkboxes=@{}; $rowMap=@{}; $headerMap=@{}; $favoriteButtons=@{}
$script:AllCards=New-Object System.Collections.ArrayList
$script:CardWidth=520
$script:DriftCount=@(Get-TweakDrift -Entries $script:UiRecords).Count
function Test-TweakNeedsRestart($t){
    return (($t.Why + ' ' + $t.Why_EN) -match '(?i)reinicio|reboot')
}
function Get-TweakWhy($t){
    if($script:Lang -eq 'EN' -and $t.Why_EN){ return $t.Why_EN }
    return $t.Why
}
function Get-TweakName($t){
    if($script:Lang -eq 'EN' -and $t.Name_EN){ return $t.Name_EN }
    return $t.Name
}
function Get-TweakGuideText($t){
    $restart=if((($t.Why + ' ' + $t.Why_EN) -match '(?i)reinicio|reboot')){ (Get-Locale 'UI_GUIDE_RESTART_YES') } else { (Get-Locale 'UI_GUIDE_RESTART_NO') }
    return @(
        "$(Get-Locale 'UI_GUIDE_TOUCHES') $(Get-TweakWhy $t)",
        "$(Get-Locale 'UI_GUIDE_RISK') $(Get-Locale ('UI_RISK_' + $t.Risk.ToUpper()))",
        "$(Get-Locale 'UI_GUIDE_REVERT') $(Get-Locale 'UI_GUIDE_REVERT_TXT')",
        "$(Get-Locale 'UI_GUIDE_RESTART') $restart",
        '',
        (Get-Locale 'UI_GUIDE_CLICK')
    ) -join "`n"
}
$ci=0
$tweaks | Group-Object Category | ForEach-Object {
    $cat=$_.Name; $ci++
    $hg=New-Object Windows.Controls.Grid; $hg.Margin='0,20,0,12'
    $c0=New-Object Windows.Controls.ColumnDefinition; $c0.Width='Auto'
    $c1=New-Object Windows.Controls.ColumnDefinition; $c1.Width='*'
    $hg.ColumnDefinitions.Add($c0); $hg.ColumnDefinitions.Add($c1)
    $hsp=New-Object Windows.Controls.StackPanel; $hsp.Orientation='Horizontal'
    $ix=New-Object Windows.Controls.TextBlock; $ix.Text=('{0:00}' -f $ci); $ix.Foreground=B $Palette.Accent2; $ix.FontSize=12; $ix.FontFamily='Segoe UI'; $ix.FontWeight='Bold'; $ix.VerticalAlignment='Center'; $ix.Margin='0,0,12,0'
    $ht=New-Object Windows.Controls.TextBlock; $ht.Text=$cat.ToUpper(); $ht.Foreground=B $Palette.Text; $ht.FontSize=18; $ht.FontFamily='Segoe UI'; $ht.FontWeight='SemiBold'; $ht.VerticalAlignment='Center'
    [void]$hsp.Children.Add($ix); [void]$hsp.Children.Add($ht)
    $line=New-Object Windows.Shapes.Rectangle; $line.Height=1; $line.Fill=B $Palette.Divider; $line.VerticalAlignment='Center'; $line.Margin='14,0,0,0'
    [Windows.Controls.Grid]::SetColumn($line,1)
    [void]$hg.Children.Add($hsp); [void]$hg.Children.Add($line)
    [void]$listSP.Children.Add($hg)
    $wrap=New-Object Windows.Controls.WrapPanel
    [void]$listSP.Children.Add($wrap)
    $ids=@()
    $riskOrder = @{ 'Safe'=1; 'Medium'=2; 'High'=3; 'Danger'=4 }
    $sortedGroup = $_.Group | Sort-Object { $riskOrder[$_.Risk] }
    foreach($t in $sortedGroup){
        # --- Card ---
        $cardBrush=(B $Palette.Divider).Clone()
        $card=New-Object Windows.Controls.Border
        $card.Background=B $Palette.Card; $card.BorderBrush=$cardBrush; $card.BorderThickness=1
        $card.CornerRadius=10; $card.Margin='0,0,10,10'; $card.Padding='16,14,16,14'; $card.MinHeight=82
        $card.Width=$script:CardWidth
        $card.Tag=$t
        $card.Add_MouseEnter({ $args[0].Background=(B $Palette.HoverCard); Show-TweakDetail $args[0].Tag })
        $card.Add_MouseLeave({ $args[0].Background=(B $Palette.Card) })
        $card.Add_GotKeyboardFocus({Show-TweakDetail $args[0].Tag})

        $grid=New-Object Windows.Controls.Grid
        $grid.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{Width=[Windows.GridLength]::Auto}))
        $grid.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{Width=[Windows.GridLength]::new(1, [Windows.GridUnitType]::Star)}))
        $grid.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{Width=[Windows.GridLength]::Auto}))
        $grid.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{Width=[Windows.GridLength]::Auto}))

        # Barra lateral de riesgo
        $bar=New-Object Windows.Shapes.Rectangle; $bar.Width=3; $bar.RadiusX=1.5; $bar.RadiusY=1.5
        $bar.Fill=B $RiskColor[$t.Risk]; $bar.VerticalAlignment='Stretch'; $bar.Margin='0,2,12,2'
        [void]$grid.Children.Add($bar)

        # Nombre + badges
        $info=New-Object Windows.Controls.StackPanel; $info.VerticalAlignment='Center'; $info.Background=B '#00000000'
        $nameTx=New-Object Windows.Controls.TextBlock; $nameTx.Text=$t.Name; $nameTx.Foreground=B $Palette.Text; $nameTx.FontSize=13.5
        $nameTx.FontFamily='Segoe UI'; $nameTx.TextWrapping='Wrap'; $nameTx.LineHeight=19
        [void]$info.Children.Add($nameTx)
        $badgeRow=New-Object Windows.Controls.StackPanel; $badgeRow.Orientation='Horizontal'; $badgeRow.Margin='0,5,0,0'
        $rb=New-Object Windows.Controls.Border; $rb.CornerRadius=3; $rb.Padding='6,1,6,1'; $rb.BorderThickness=1
        $rb.BorderBrush=B $RiskColor[$t.Risk]; $rb.Background=B '#00000000'
        $rbTx=New-Object Windows.Controls.TextBlock; $rbTx.Text=(Get-Locale "UI_RISK_$($t.Risk.ToUpper())"); $rbTx.FontSize=8.5
        $rbTx.FontFamily='Segoe UI'; $rbTx.FontWeight='Bold'; $rbTx.Foreground=B $RiskColor[$t.Risk]
        $rb.Child=$rbTx; [void]$badgeRow.Children.Add($rb)
        if ($t.Id -like 'pack-*') {
            $packBd=New-Object Windows.Controls.Border; $packBd.CornerRadius=3; $packBd.Padding='6,1,6,1'; $packBd.Margin='6,0,0,0'; $packBd.BorderThickness=1
            $packBd.BorderBrush=B $Palette.Accent; $packBd.Background=B '#00000000'
            $packTx=New-Object Windows.Controls.TextBlock; $packTx.Text=(Get-Locale 'UI_MACRO'); $packTx.Foreground=B $Palette.Accent; $packTx.FontSize=8.5; $packTx.FontWeight='Bold'
            $packBd.Child=$packTx; [void]$badgeRow.Children.Add($packBd)
        }
        $stateTx=New-Object Windows.Controls.TextBlock
        $stateTx.FontSize=9; $stateTx.FontWeight='SemiBold'; $stateTx.Margin='8,1,0,0'; $stateTx.Foreground=B $Palette.TextDim
        $stateTx.Text=if($t.Informational){Get-Locale 'UI_TWEAK_INFO'}elseif($journalIds.ContainsKey($t.Id)){Get-Locale 'UI_TWEAK_RECORDED'}else{Get-Locale 'UI_TWEAK_NOT_APPLIED'}
        [void]$badgeRow.Children.Add($stateTx)
        $script:TweakStateLabels[$t.Id]=$stateTx
        [void]$info.Children.Add($badgeRow)
        $info.Tag=$t
        $info.Cursor='Hand';$info.Add_MouseLeftButtonUp({Show-TweakDetail $args[0].Tag})
        [Windows.Controls.Grid]::SetColumn($info,1); [void]$grid.Children.Add($info)

        # Favorito local (no aplica cambios, solo organiza la vista)
        $fav=New-Object Windows.Controls.Border
        $fav.Width=28; $fav.Height=28; $fav.Margin='10,0,2,0'; $fav.CornerRadius=6; $fav.Cursor='Hand'
        $fav.Background=B '#00000000'; $fav.BorderBrush=B '#00000000'; $fav.BorderThickness=1
        $favTx=New-Object Windows.Controls.TextBlock
        $favTx.FontFamily = $script:IconFontFamily
        $favTx.Text=(Get-FavoriteGlyph $t.Id); $favTx.Foreground=B $(if(Test-Favorite $t.Id){$Palette.Accent}else{$Palette.TextFaint})
        $favTx.FontSize=15; $favTx.FontWeight='Bold'; $favTx.HorizontalAlignment='Center'; $favTx.VerticalAlignment='Center'
        $fav.Child=$favTx; $fav.Tag=@{ Id=$t.Id; Text=$favTx }
        $fav.ToolTip=(Get-Locale 'UI_FAVORITE_TIP')
        $fav.Add_MouseEnter({ $args[0].Background=(B $Palette.HoverCard); $args[0].BorderBrush=(B $Palette.Divider) })
        $fav.Add_MouseLeave({ $args[0].Background=(B '#00000000'); $args[0].BorderBrush=(B '#00000000') })
        $fav.Add_MouseLeftButtonUp({
            $tg=$args[0].Tag
            if($script:Favorites.ContainsKey($tg.Id)){ $script:Favorites.Remove($tg.Id) }
            else{ $script:Favorites[$tg.Id]=$true }
            $tg.Text.Text=(Get-FavoriteGlyph $tg.Id)
            $tg.Text.Foreground=B $(if(Test-Favorite $tg.Id){$Palette.Accent}else{$Palette.TextFaint})
            Save-Favorites
            Add-HistoryEntry 'favorite-toggle' 'OK' "$($tg.Id) = $(Test-Favorite $tg.Id)"
            & $doFilter
        })
        [Windows.Controls.Grid]::SetColumn($fav,2); [void]$grid.Children.Add($fav)

        # Toggle (con flash dorado en el borde de la card al pulsar)
        $cb=New-Object Windows.Controls.CheckBox; Use-CheckStyle $cb; $cb.VerticalAlignment='Center'; $cb.Margin='12,0,0,0'
        $eligibility=Get-TweakEligibility $t $script:Compatibility
        $cb.IsChecked=$false
        $cb.IsEnabled=$eligibility.Allowed
        if(-not $eligibility.Allowed){$cb.ToolTip=(@($eligibility.Reasons | ForEach-Object {Get-Locale $_}) -join [Environment]::NewLine)}
        [Windows.Automation.AutomationProperties]::SetName($cb,$t.Name)
        $cb.Tag=@{ Id=$t.Id; Brush=$cardBrush }
        $cb.Add_Click({
            $tg=$args[0].Tag
            $ca=New-Object Windows.Media.Animation.ColorAnimation
            $ca.From=[Windows.Media.ColorConverter]::ConvertFromString($Palette.Accent)
            $ca.To=[Windows.Media.ColorConverter]::ConvertFromString($Palette.Divider)
            $ca.Duration=New-Object Windows.Duration([TimeSpan]::FromMilliseconds(280))
            $tg.Brush.BeginAnimation([Windows.Media.SolidColorBrush]::ColorProperty,$ca)
            Update-Status
        })
        [Windows.Controls.Grid]::SetColumn($cb,3); [void]$grid.Children.Add($cb)

        $card.Child=$grid
        [void]$wrap.Children.Add($card)
        [void]$script:AllCards.Add($card)
        $favoriteButtons[$t.Id]=$favTx
        $checkboxes[$t.Id]=$cb; $rowMap[$t.Id]=@{ Row=$card; Text=("$($t.Name) $($t.Category)").ToLower() }; $ids+=$t.Id
    }
    $headerMap[$cat]=@{ El=$hg; Ids=$ids }
}

# Ancho adaptativo: 2 columnas si cabe, 1 si la ventana es estrecha
function Update-CatalogLayout {
    $w=$scroll.ActualWidth-26
    if($w -lt 1){return}
    $cw=if($w -lt 760){[math]::Max(180,$w-10)}else{[math]::Floor($w/2)-10}
    foreach($card in $script:AllCards){if([math]::Abs($card.Width-$cw) -gt 1){$card.Width=$cw}}
}
$scroll.Add_SizeChanged({Update-CatalogLayout})
# ============================================================
#  FILTRO (categoría + búsqueda) con fade-in
# ============================================================
$script:ActiveCat=''
$script:SearchText=''
$doFilter={
    $q = $script:SearchText.ToLowerInvariant().Trim()
    $script:VisibleTweakCount=0
    foreach($cat in $headerMap.Keys){
        $catOk = ($script:ActiveCat -in @('','__all')) -or 
                 ($script:ActiveCat -eq $cat) -or 
                 ($script:ActiveCat -eq '__favorites') -or 
                 ($script:ActiveCat -in @('Perfiles','Profiles') -and $cat -in @('Perfiles','Profiles')) -or
                 ($script:ActiveCat -in @('Rendimiento','Performance') -and $cat -in @('Rendimiento','Performance')) -or
                 ($script:ActiveCat -in @('Sistema','System') -and $cat -in @('Sistema','System')) -or
                 ($script:ActiveCat -in @('Gráficos','Graphics') -and $cat -in @('Gráficos','Graphics')) -or
                 ($script:ActiveCat -in @('Conectividad','Connectivity') -and $cat -in @('Conectividad','Connectivity')) -or
                 ($script:ActiveCat -in @('Experimental') -and $cat -in @('Experimental'))
        $any=$false
        foreach($id in $headerMap[$cat].Ids){
            $favOk = ($script:ActiveCat -ne '__favorites') -or (Test-Favorite $id)
            $filterOk=switch($script:CatalogFilter){
                'safe' {$script:TweakById[$id].Risk -eq 'Safe'}
                'selected' {[bool]$checkboxes[$id].IsChecked}
                'recorded' {$script:UiRecordIndex.ByTweak.ContainsKey($id)}
                default {$true}
            }
            $ok = $catOk -and $favOk -and $filterOk -and (($q -eq '') -or $rowMap[$id].Text.Contains($q))
            $rowMap[$id].Row.Visibility=if($ok){'Visible'}else{'Collapsed'}
            if($ok){ $any=$true;$script:VisibleTweakCount++ }
        }
        $headerMap[$cat].El.Visibility=if($any){'Visible'}else{'Collapsed'}
    }
    $emptyState.Visibility=if($script:VisibleTweakCount -eq 0){'Visible'}else{'Collapsed'}
    $CatalogCount.Text=(Get-Locale 'UI_CATALOG_COUNT') -f $script:VisibleTweakCount,@(Get-SelectedIds).Count
}
function Get-ActionLabel([string]$Action){
    if($Action -in @('apply','revert-selected','revert-all','backup','clean-analyze','clean','rescue','dns','ram','maintenance')){return Get-Locale ('UI_OP_'+$Action.ToUpperInvariant().Replace('-','_'))}
    switch -Regex ($Action) {
        '^apply-tweaks$' { return (Get-Locale 'UI_ACTION_APPLY') }
        '^restore-point-backup$' { return (Get-Locale 'UI_ACTION_RESTORE') }
        '^revert-' { return (Get-Locale 'UI_ACTION_REVERT') }
        '^profile-' { return (Get-Locale 'UI_ACTION_PROFILE') }
        '^config-' { return (Get-Locale 'UI_ACTION_CONFIG') }
        '^cleaner-' { return (Get-Locale 'UI_ACTION_CLEANER') }
        '^dns-' { return (Get-Locale 'UI_ACTION_DNS') }
        '^impact-' { return (Get-Locale 'UI_ACTION_IMPACT') }
        '^maintenance|^maint' { return (Get-Locale 'UI_ACTION_MAINT') }
        default { return (Get-Locale 'UI_ACTION_DEFAULT') }
    }
}
function Update-HomeDashboard {
    param([int]$SelectedCount=-1)
    if(-not $script:HomeHealth){ return }
    $sel=if($SelectedCount -ge 0){$SelectedCount}else{@(Get-SelectedIds).Count}
    $script:HomeOverview.Selected.Text=[string]$sel
    $script:HomeOverview.Recorded.Text=(Get-Locale 'UI_HERO_RECORDED') -f $script:UiRecordIndex.TweakCount
    $script:HomeHealth.Value.Text=if($script:DriftCount -gt 0){ (Get-Locale 'UI_HOME_HEALTH_DRIFT_VALUE') } else { (Get-Locale 'UI_HOME_HEALTH_OK_VALUE') }
    $script:HomeHealth.Sub.Text=if($script:DriftCount -gt 0){ (Get-Locale 'UI_HOME_HEALTH_DRIFT_SUB') } else { (Get-Locale 'UI_HOME_HEALTH_OK_SUB') }
    if($script:JournalCount -eq 0){
        $script:HomeHealth.Value.Text=Get-Locale 'UI_HEALTH_EMPTY'
        $script:HomeHealth.Sub.Text=Get-Locale 'UI_HEALTH_EMPTY_SUB'
    }
    if($script:JournalIntegrityFailed -or $script:JournalKeyUnavailable){
        $script:HomeHealth.Value.Text=Get-Locale 'UI_JOURNAL_BLOCKED'
        $script:HomeHealth.Sub.Text=Get-Locale 'UI_JOURNAL_BLOCKED_DETAIL'
    }
    $script:HomeSelection.Value.Text=$script:ActiveProfileLabel
    $script:HomeSelection.Sub.Text=((Get-Locale 'UI_HOME_SELECTION_VALUE') -f $sel)
    if($script:HomeDevice){
        $type = if($hw.IsLaptop){(Get-Locale 'UI_STATUS_LAPTOP')}else{(Get-Locale 'UI_STATUS_DESKTOP')}
        $script:HomeDevice.Value.Text=$type
        $script:HomeDevice.Sub.Text="$($hw.CPU) | $($hw.RamGB) GB RAM"
    }

    $last=$script:UiLastActivity
    if($last){
        $script:HomeLast.Value.Text=Get-ActionLabel $last.Action
        $script:HomeLast.Sub.Text=$last.Time
    } else {
        $script:HomeLast.Value.Text=Get-Locale 'UI_HOME_LAST_EMPTY'
        $script:HomeLast.Sub.Text=Get-Locale 'UI_HOME_LAST_HINT'
    }

}
function Set-CategoryFilter($key){
    if($key -eq '__history'){
        Show-HistoryWindow
        return
    }
    $script:ActiveCat=$key
    if($script:ExperienceActive){$win.FindName('BtnHost').Parent.Visibility=if($key -in @('__home','__library','__session','__network')){'Collapsed'}else{'Visible'};$win.FindName('StatusR').Visibility=if($key -in @('__home','__library','__session','__network')){'Collapsed'}else{'Visible'}}
    if($experienceLibrary){$experienceLibrary.Visibility='Collapsed'}
    if($experienceSession){$experienceSession.Visibility='Collapsed'}
    if($key -in @('__library','__session')){Show-ExperiencePage $key;return}
    $script:DetailRevision=-1
    
    $isTunerSub = ($key -in @('', '__all', '__favorites', 'Rendimiento', 'Sistema', 'Gráficos', 'Conectividad', 'Experimental'))
    if($isTunerSub){
        if($script:TunerSubmenu){ $script:TunerSubmenu.Visibility = 'Visible' }
        if($bTuner -and $bTuner.Tag.Arrow){ $bTuner.Tag.Arrow.Text = "$([char]0x25BE)" }
    } else {
        if($script:TunerSubmenu){ $script:TunerSubmenu.Visibility = 'Collapsed' }
        if($bTuner -and $bTuner.Tag.Arrow){ $bTuner.Tag.Arrow.Text = "$([char]0x25B8)" }
    }
    
    foreach($k in $navMap.Keys){ $b=$navMap[$k]
        $isActive = ($k -eq $key)
        if($isActive){ 
            $b.Background=(B $Palette.Card)
            if($b.Tag.Name){ $b.Tag.Name.Foreground=(B $Palette.Accent) }
            if($b.Tag.IconPath){ $b.Tag.IconPath.Stroke=(B $Palette.Accent) }
            elseif($b.Tag.Index){ $b.Tag.Index.Foreground=(B $Palette.Accent) }
            if($b.Tag.Bullet){ $b.Tag.Bullet.Foreground=(B $Palette.Accent) }
        } else { 
            $b.Background=(B '#00000000')
            if($b.Tag.Name){ $b.Tag.Name.Foreground=(B $Palette.TextDim) }
            if($b.Tag.IconPath){ $b.Tag.IconPath.Stroke=(B $Palette.TextFaint) }
            elseif($b.Tag.Index){ $b.Tag.Index.Foreground=(B $Palette.TextFaint) }
            if($b.Tag.Bullet){ $b.Tag.Bullet.Foreground=(B $Palette.TextFaint) }
        }
    }
    
    if($measurePanel){$measurePanel.Visibility='Collapsed'};if($gamesPanel){$gamesPanel.Visibility='Collapsed'}
    $detailCol = $win.FindName('DetailCol')
    $detailHost = $win.FindName('DetailHost')
    
    if($key -in @('__measure','__games')){
        foreach($panel in @($homePanel,$listPanel,$cleanerPanel,$networkPanel,$livePanel)){$panel.Visibility='Collapsed'}
        if($key -eq '__measure'){$measurePanel.Visibility='Visible'}else{$gamesPanel.Visibility='Visible'}
        if($detailCol){$detailCol.Width=[Windows.GridLength]::new(0)}
        if($detailHost){$detailHost.Visibility='Collapsed'}
    } elseif($key -eq '__home'){
        $homePanel.Visibility='Visible'; $listPanel.Visibility='Collapsed'; $cleanerPanel.Visibility='Collapsed'; $networkPanel.Visibility='Collapsed'; $livePanel.Visibility='Collapsed'
        if($detailCol){ $detailCol.Width = [Windows.GridLength]::new(0) }
        if($detailHost){ $detailHost.Visibility = 'Collapsed' }
        Update-HomeDashboard
        # Home uses its own overview; no hidden inspector is rebuilt.
    } elseif($key -eq '__network'){
        $homePanel.Visibility='Collapsed'; $listPanel.Visibility='Collapsed'; $cleanerPanel.Visibility='Collapsed'; $livePanel.Visibility='Collapsed'; $networkPanel.Visibility='Visible'
        if($detailCol){ $detailCol.Width = [Windows.GridLength]::new(0) }
        if($detailHost){ $detailHost.Visibility = 'Collapsed' }
    } elseif($key -eq '__live'){
        $homePanel.Visibility='Collapsed'; $listPanel.Visibility='Collapsed'; $cleanerPanel.Visibility='Collapsed'; $networkPanel.Visibility='Collapsed'; $livePanel.Visibility='Visible'
        if($detailCol){ $detailCol.Width = [Windows.GridLength]::new(0) }
        if($detailHost){ $detailHost.Visibility = 'Collapsed' }
    } elseif($key -eq '__cleaner' -or $key -eq '__maint'){
        $homePanel.Visibility='Collapsed'; $listPanel.Visibility='Collapsed'; $networkPanel.Visibility='Collapsed'; $livePanel.Visibility='Collapsed'; $cleanerPanel.Visibility='Visible'
        if($detailCol){ $detailCol.Width = [Windows.GridLength]::new(0) }
        if($detailHost){ $detailHost.Visibility = 'Collapsed' }
    } else {
        $homePanel.Visibility='Collapsed'; $cleanerPanel.Visibility='Collapsed'; $networkPanel.Visibility='Collapsed'; $livePanel.Visibility='Collapsed'; $listPanel.Visibility='Visible'
        if($detailCol){ $detailCol.Width = [Windows.GridLength]::new(310) }
        if($detailHost){
            $detailHost.Visibility = 'Visible'
            $hint=New-Object Windows.Controls.TextBlock
            $hint.Text=Get-Locale 'UI_INSPECTOR_HINT'; $hint.TextWrapping='Wrap'; $hint.Margin='16,20,16,0'; $hint.Foreground=B $Palette.TextDim
            $detailHost.Content=$hint
        }
        & $doFilter
    }
    $fade=New-Object Windows.Media.Animation.DoubleAnimation(0.2,1,(New-Object Windows.Duration([TimeSpan]::FromMilliseconds(240))))
    $hostGrid.BeginAnimation([Windows.UIElement]::OpacityProperty,$fade)
}
function Get-SelectedIds { $tweaks | Where-Object { -not $_.Informational -and $checkboxes[$_.Id].IsChecked } | ForEach-Object Id }
$script:InitialCat = if($env:ISOMETRIA_INITIAL_CAT){ $env:ISOMETRIA_INITIAL_CAT } else { '__home' }
Set-CategoryFilter $(if($script:InitialCat -in @('__measure','__games','__library','__session')){'__home'}else{$script:InitialCat})


# ============================================================
#  BUSCADOR
# ============================================================
$SearchBox=$win.FindName('SearchBox'); $SearchHint=$win.FindName('SearchHint'); $SearchBorder=$win.FindName('SearchBorder')
$SearchHint.Text=Get-Locale 'UI_SEARCH'
$SearchBox.Add_GotFocus({ $SearchBorder.BorderBrush=(B $Palette.Accent) })
$SearchBox.Add_LostFocus({ $SearchBorder.BorderBrush=(B $Palette.Divider) })
$script:SearchTimer=New-Object Windows.Threading.DispatcherTimer
$script:SearchTimer.Interval=[TimeSpan]::FromMilliseconds(160)
$script:SearchTimer.Add_Tick({
    $script:SearchTimer.Stop()
    $script:SearchText=$SearchBox.Text
    if($script:OperationBusy){return}
    if($script:ActiveCat -eq '__library'){Update-ExperienceLibrary;return}
    if($script:ActiveCat -in @('__home','__network','__live','__cleaner','__maint','__measure','__games')){Set-CategoryFilter '__all'}else{& $doFilter}
})
$SearchBox.Add_TextChanged({
    $SearchHint.Visibility=if($SearchBox.Text){'Collapsed'}else{'Visible'}
    $script:SearchTimer.Stop();$script:SearchTimer.Start()
})
$win.Add_Closed({$script:SearchTimer.Stop()})

# ============================================================
#  CONSOLA (colapsable, cerrada por defecto)
# ============================================================
$ConsoleWrap=$win.FindName('ConsoleWrap')
$consolePanel=New-Panel -C 8
$consolePanel.Margin='0,10,0,0'
$ConsoleBox=New-Object Windows.Controls.TextBox; $ConsoleBox.Margin='14,10,10,10'; $ConsoleBox.IsReadOnly=$true; $ConsoleBox.FontFamily='Segoe UI'; $ConsoleBox.FontSize=11; $ConsoleBox.FontWeight='SemiBold'
$ConsoleBox.Foreground=B $Palette.Accent; $ConsoleBox.VerticalScrollBarVisibility='Auto'; $ConsoleBox.TextWrapping='NoWrap'
[void]$consolePanel.Children.Add($ConsoleBox); $win.FindName('ConsoleHost').Content=$consolePanel
function Invoke-UIOperation {
    param([scriptblock]$Action)
    if($script:OperationBusy){ return }
    $script:OperationBusy=$true
    $previousCursor=$win.Cursor
    try {
        $win.Content.IsEnabled=$false
        $win.Cursor=[Windows.Input.Cursors]::Wait
        $ErrorActionPreference='Stop'
        & $Action
    } catch {
        Write-Log $_.Exception.Message 'ERROR'
        Write-Console $_.Exception.Message
        Add-HistoryEntry 'operation-error' 'ERROR' $_.Exception.Message
        Show-ThemedMessage (Get-Locale 'UI_OPERATION_ERROR') $_.Exception.Message "$([char]0xE7BA)" $true
    } finally {
        $script:OperationBusy=$false
        $win.Content.IsEnabled=$true
        $win.Cursor=$previousCursor
        if($Prog){ $Prog.Visibility='Collapsed' }
        try { Update-Status -RefreshJournal } catch { Write-Log $_.Exception.Message 'WARN' }
    }
}

function Set-OperationUIBusy([bool]$Busy){
    foreach($name in @('SideHost','ListHost','DetailHost','BtnHost','LangToggle','SearchBox','RefreshHost')){ $control=$win.FindName($name); if($control){$control.IsEnabled=-not $Busy} }
    $script:OperationBusy=$Busy
    $win.FindName('OperationStrip').Visibility=if($Busy){'Visible'}else{'Collapsed'}
    $Prog.Visibility=if($Busy){'Visible'}else{'Collapsed'}
}
function Get-OperationLabel([string]$Kind){ return Get-Locale ('UI_OP_'+$Kind.ToUpperInvariant().Replace('-','_')) }
function Start-UIEngineOperation([string]$Kind,[hashtable]$Payload=@{}){
    if($script:OperationBusy){return}
    try {
        $state=Start-EngineOperation -Kind $Kind -Payload $Payload
        Set-OperationUIBusy $true
        $Prog.IsIndeterminate=$true; $Prog.Value=0
        $win.FindName('CancelOperation').IsEnabled=$true
        $win.FindName('OperationText').Text=(Get-OperationLabel $Kind)
        if($Kind -notin @('product-scan','session-start','session-end','capture-native','network-scan','network-diagnose','network-dns')){Set-ConsoleOpen $true}
        $script:OperationTimer.Start()
    } catch {
        Set-OperationUIBusy $false
        Write-Console $_.Exception.Message
        Show-ThemedMessage (Get-Locale 'UI_OPERATION_ERROR') $_.Exception.Message "$([char]0xE7BA)" $true
    }
}
function Complete-UIEngineOperation($Result){
    $script:LastOperationResult=$Result
    if($Result.Kind -in @('network-scan','network-diagnose','network-dns','dns')){Complete-NetworkOperation $Result;return}
    if($Result.Kind -in @('product-scan','session-start','session-end','capture-native','game-config-apply','game-config-revert')){Complete-ExperienceOperation $Result;return}
    $cancelLine=(Get-Locale 'UI_OPERATION_CANCELLED') -f $Result.Completed,([math]::Max(0,$Result.Total-$Result.Completed))
    if($Result.Cancelled -and $Result.Completed -eq 0 -and $Result.OkCount -eq 0 -and $Result.Data.Count -eq 0){
        Write-Console (Get-Locale 'UI_OPERATION_CANCELLED_SIMPLE')
        return
    }
    if($Result.Error){
        $Result.Error=Get-Locale $Result.Error
        Write-Console $Result.Error
        Show-ThemedMessage (Get-Locale 'UI_OPERATION_ERROR') $Result.Error "$([char]0xE7BA)" $true
        return
    }
    switch($Result.Kind){
        'measure-import' {Complete-MeasurementImport $Result}
        'apply' {
            $script:LastAppliedIds=@($Result.SuccessIds)
            Show-ApplyResultSummary $Result.RequestedIds $Result.OkCount $Result.FailCount $Result.DurationMs $Result.FailIds $Result.SkipCount ([math]::Max(0,$Result.Total-$Result.Completed)) $Result.Cancelled
        }
        {$_ -in @('revert-selected','revert-all')} {
            $message=(Get-Locale 'UI_REVERT_RESULT') -f $Result.OkCount,$Result.FailCount
            if($Result.Cancelled){$message+=[Environment]::NewLine+$cancelLine}
            Write-Console $message
            Show-ThemedMessage (Get-OperationLabel $Result.Kind) $message "$([char]0xE73E)" ($Result.FailCount -gt 0)
        }
        'backup' {
            $message=if($Result.Data.RestorePoint){Get-Locale 'UI_LOG_RESTORE_OK'}else{Get-Locale 'UI_LOG_RESTORE_FAIL'}
            if($Result.Data.RegistryBackup){$message+=[Environment]::NewLine+$Result.Data.RegistryBackup}
            if($Result.Cancelled){$message+=[Environment]::NewLine+(Get-Locale 'UI_BACKUP_NOT_EXPORTED')}
            Write-Console $message
            Show-ThemedMessage (Get-OperationLabel $Result.Kind) $message "$([char]0xE73E)" (-not $Result.Data.RestorePoint)
        }
        'clean-analyze' { $cleanSize.Text=(Get-Locale 'UI_CLEAN_SIZE')+(Format-Bytes $Result.Data.Bytes); Write-Console $cleanSize.Text }
        'clean' {
            $r=$Result.Data.Cleaner; $cleanSize.Text=''
            $message=(Get-Locale 'UI_CLEAN_RESULT') -f $r.Deleted,(Format-Bytes $r.Bytes),$r.Failed
            if($Result.Cancelled){$message+=[Environment]::NewLine+(Get-Locale 'UI_OPERATION_CANCELLED_SIMPLE')}
            Write-Console $message
            Show-ThemedMessage (Get-Locale 'UI_CLEANER') $message "$([char]0xE73E)" (-not $r.Ok)
        }
        'rescue' {
            $message=(Get-Locale 'UI_NET_RESCUE_RESULT') -f $Result.OkCount,$Result.FailCount
            if($Result.Cancelled){$message+=[Environment]::NewLine+$cancelLine}
            Write-Console $message; Show-ThemedMessage (Get-Locale 'UI_NET_RESCUE_TITLE') $message "$([char]0xE704)" ($Result.FailCount -gt 0)
        }
        'dns' { Write-Console ((Get-Locale 'UI_DNS_APPLIED') -f 'DNS',($Result.Data.Servers -join ', ')) }
        'ram' {
            $r=$Result.Data.Ram; Update-RamLiveUI
            $ramLastPurgeText.Text=(Get-Locale 'UI_RAM_LAST_PURGE') -f (Get-Date -Format 'HH:mm:ss'),$r.FreedMB
            Write-Console ((Get-Locale 'UI_RAM_FREED_MSG') -f $r.FreedMB,$r.FreeGB)
        }
        'maintenance' { $r=$Result.Data.Maintenance; Write-Console ((Get-Locale 'UI_MAINT_RESULT') -f $r.Items,(Format-Bytes $r.Bytes),$r.Failed);if($Result.Cancelled){Write-Console (Get-Locale 'UI_OPERATION_CANCELLED_SIMPLE')} }
    }
}
$win.FindName('CancelOperation').Style=$win.FindResource('IsoButton')
$win.FindName('CancelOperation').Content=Get-Locale 'UI_OPERATION_CANCEL'
$win.FindName('CancelOperation').Add_Click({
    if(Request-EngineCancellation){
        $args[0].IsEnabled=$false
        $win.FindName('OperationText').Text=Get-Locale 'UI_OPERATION_CANCELLING'
    }
})
$script:OperationTimer=New-Object Windows.Threading.DispatcherTimer
$script:OperationTimer.Interval=[TimeSpan]::FromMilliseconds(150)
$script:OperationTimer.Add_Tick({
    if(-not $script:EngineOperation){$script:OperationTimer.Stop();return}
    $state=$script:EngineOperation.State; $event=$null
    while($state.Events.TryDequeue([ref]$event)){Write-Console "[$($event.Status)] $($event.Id): $($event.Message)"}
    if(-not $state.CancelRequested){
        $win.FindName('OperationText').Text=(Get-Locale 'UI_OPERATION_PROGRESS') -f (Get-OperationLabel $script:EngineOperation.Kind),$state.Completed,$state.Total,$state.CurrentId
    }
    $Prog.IsIndeterminate=($state.Total -le 0)
    if($state.Total -gt 0){$Prog.Maximum=$state.Total;$Prog.Value=[math]::Min($state.Completed,$state.Total)}
    if($script:EngineOperation.Handle.IsCompleted){
        $script:OperationTimer.Stop()
        try {
            $result=Receive-EngineOperation
            Set-OperationUIBusy $false
            Update-Status -RefreshJournal
            Complete-UIEngineOperation $result
        } catch {
            Set-OperationUIBusy $false
            Write-Console $_.Exception.Message
            Show-ThemedMessage (Get-Locale 'UI_OPERATION_ERROR') $_.Exception.Message "$([char]0xE7BA)" $true
        }
    }
})

function Write-Console { param([string]$m) $ConsoleBox.AppendText("$(Get-Date -Format HH:mm:ss)  $m`r`n"); $ConsoleBox.ScrollToEnd() }
$Prog=$win.FindName('Prog')
function Flush-UI { $win.Dispatcher.Invoke([action]{},[Windows.Threading.DispatcherPriority]::Render) }

$script:ConsoleOpen=$false
function Set-ConsoleOpen([bool]$open){
    $script:ConsoleOpen=$open
    $to=if($open){120}else{0}
    $a=New-Object Windows.Media.Animation.DoubleAnimation($to,(New-Object Windows.Duration([TimeSpan]::FromMilliseconds(220))))
    $a.EasingFunction=(New-Object Windows.Media.Animation.CubicEase)
    $ConsoleWrap.BeginAnimation([Windows.FrameworkElement]::HeightProperty,$a)
    $script:ConsoleBtnText.Text=(Get-Locale 'UI_CONSOLE') + $(if($open){" $([char]0x25B4)"}else{" $([char]0x25BE)"})
}
$bConsole=New-ChButton -Text ((Get-Locale 'UI_CONSOLE')+" $([char]0x25BE)") -W 110 -H 28 -FS 10
$script:ConsoleBtnText=$bConsole.Tag.Text
$bConsole.Add_Click({ Set-ConsoleOpen (-not $script:ConsoleOpen) })
$win.FindName('ConsoleBtnHost').Content=$bConsole

# ============================================================
#  ANTES / DESPUÉS (popup sobre datos del journal)
# ============================================================
$baPopup=New-Object Windows.Controls.Primitives.Popup
$baPopup.AllowsTransparency=$true; $baPopup.StaysOpen=$false; $baPopup.Placement='Mouse'
function Format-BAValue($v,$existed=$true){
    if((-not $existed) -or ($null -eq $v)){ return (Get-Locale 'UI_BA_NONE') }
    if($v -is [System.Array]){ return ($v -join ', ') }
    return "$v"
}
function Show-TweakDetail($t){
    if($script:DetailTweakId -eq $t.Id -and $script:DetailRevision -eq $script:UiRecordRevision){return}
    $script:DetailTweakId=$t.Id;$script:DetailRevision=$script:UiRecordRevision
    $mine=if($script:UiRecordIndex.ByTweak.ContainsKey($t.Id)){@($script:UiRecordIndex.ByTweak[$t.Id].ToArray())}else{@()}
    $bd=New-Object Windows.Controls.Border; $bd.Background=B $Palette.Panel; $bd.BorderBrush=B $Palette.Divider; $bd.BorderThickness=1
    $bd.CornerRadius=14; $bd.Padding='20'; $bd.VerticalAlignment='Top'
    $sp=New-Object Windows.Controls.StackPanel
    $ti=New-Object Windows.Controls.TextBlock; $ti.Text=(Get-TweakName $t); $ti.Foreground=B $Palette.Accent; $ti.FontSize=17; $ti.FontWeight='SemiBold'; $ti.TextWrapping='Wrap'
    [void]$sp.Children.Add($ti)
    $su=New-Object Windows.Controls.TextBlock; $su.Text=(Get-Locale 'UI_GUIDE_TITLE'); $su.Foreground=B $Palette.TextFaint; $su.FontSize=10; $su.Margin='0,2,0,8'
    [void]$sp.Children.Add($su)
    $guide=New-Object Windows.Controls.TextBlock
    $eligibility=Get-TweakEligibility $t $script:Compatibility
    $guide.Text=(Get-TweakGuideText $t)+[Environment]::NewLine+[Environment]::NewLine+(Get-Locale 'POLICY_UNMEASURED')
    if(-not $eligibility.Allowed){$guide.Text += [Environment]::NewLine+(@($eligibility.Reasons | ForEach-Object {Get-Locale $_}) -join [Environment]::NewLine)}
    $guide.Foreground=B $Palette.Text; $guide.FontSize=12; $guide.LineHeight=19; $guide.TextWrapping='Wrap'; $guide.Margin='0,0,0,10'
    [void]$sp.Children.Add($guide)
    if($mine.Count -gt 0){
        $sep=New-Object Windows.Controls.TextBlock; $sep.Text=(Get-Locale 'UI_BA_TITLE'); $sep.Foreground=B $Palette.Accent; $sep.FontSize=10.5; $sep.FontWeight='SemiBold'; $sep.Margin='0,4,0,4'
        [void]$sp.Children.Add($sep)
        foreach($e in ($mine | Select-Object -First 10)){
            switch($e.Kind){
                'reg' {
                    $p1=New-Object Windows.Controls.TextBlock; $p1.Text="$($e.Path)\$($e.Name)"; $p1.Foreground=B $Palette.TextFaint; $p1.FontSize=9.5; $p1.TextWrapping='Wrap'; $p1.Margin='0,4,0,1'
                    [void]$sp.Children.Add($p1)
                    if(-not $script:UiCurrentValues.ContainsKey($e.Id)){$script:UiCurrentValues[$e.Id]=Get-RegValue $e.Path $e.Name}
                    $cur=Format-BAValue $script:UiCurrentValues[$e.Id]
                    $old=Format-BAValue $e.OldValue ([bool]$e.Existed)
                    $p2=New-Object Windows.Controls.TextBlock; $p2.Text="$(Get-Locale 'UI_BA_ORIG'): $old   ->   $(Get-Locale 'UI_BA_NOW'): $cur"
                    $p2.Foreground=B $Palette.Text; $p2.FontSize=11; $p2.TextWrapping='Wrap'
                    [void]$sp.Children.Add($p2)
                }
                'service' {
                    if(-not $script:UiCurrentValues.ContainsKey($e.Id)){$script:UiCurrentValues[$e.Id]=(Get-Service -Name $e.Name -ErrorAction SilentlyContinue).StartType}
                    $now=$script:UiCurrentValues[$e.Id]
                    $p2=New-Object Windows.Controls.TextBlock; $p2.Text="$($e.Name) - $(Get-Locale 'UI_BA_ORIG'): $($e.OldValue)   ->   $(Get-Locale 'UI_BA_NOW'): $now"
                    $p2.Foreground=B $Palette.Text; $p2.FontSize=11; $p2.TextWrapping='Wrap'; $p2.Margin='0,4,0,0'
                    [void]$sp.Children.Add($p2)
                }
                'cmd' {
                    $p2=New-Object Windows.Controls.TextBlock
                    $p2.Text= if($e.Reversible -eq $false){ "$(Get-Locale 'UI_BA_CMD') $($e.Action) ($(Get-Locale 'UI_BA_NOREVERT'))" } else { "$(Get-Locale 'UI_BA_CMD') $($e.Action)" }
                    $p2.Foreground=B $Palette.TextDim; $p2.FontSize=10; $p2.TextWrapping='Wrap'; $p2.Margin='0,4,0,0'
                    [void]$sp.Children.Add($p2)
                }
            }
        }
        if($mine.Count -gt 10){
            $more=New-Object Windows.Controls.TextBlock; $more.Text="... (+$($mine.Count-10))"; $more.Foreground=B $Palette.TextFaint; $more.FontSize=10; $more.Margin='0,6,0,0'
            [void]$sp.Children.Add($more)
        }
    } else {
        $none=New-Object Windows.Controls.TextBlock; $none.Text=(Get-Locale 'UI_GUIDE_NOT_APPLIED'); $none.Foreground=B $Palette.TextFaint; $none.FontSize=10.5; $none.TextWrapping='Wrap'; $none.Margin='0,4,0,0'
        [void]$sp.Children.Add($none)
    }
    $bd.Child=$sp
    $detailScroll=New-Object Windows.Controls.ScrollViewer
    $detailScroll.VerticalScrollBarVisibility='Auto'; $detailScroll.Content=$bd
    $win.FindName('DetailHost').Content=$detailScroll
}

# ============================================================
#  UTILIDADES: LIMPIADOR + DNS BENCHMARK
# ============================================================
function Format-Bytes($b){
    if($b -ge 1GB){ return ('{0:N2} GB' -f ($b/1GB)) }
    if($b -ge 1MB){ return ('{0:N1} MB' -f ($b/1MB)) }
    if($b -ge 1KB){ return ('{0:N0} KB' -f ($b/1KB)) }
    return "$b B"
}
function New-SectionHeader([string]$Index,[string]$Title){
    $hg=New-Object Windows.Controls.Grid; $hg.Margin='0,20,0,12'
    $c0=New-Object Windows.Controls.ColumnDefinition; $c0.Width='Auto'
    $c1=New-Object Windows.Controls.ColumnDefinition; $c1.Width='*'
    $hg.ColumnDefinitions.Add($c0); $hg.ColumnDefinitions.Add($c1)
    $hsp=New-Object Windows.Controls.StackPanel; $hsp.Orientation='Horizontal'
    $ix=New-Object Windows.Controls.TextBlock; $ix.Text=$Index; $ix.Foreground=B $Palette.Accent2; $ix.FontSize=12; $ix.FontFamily='Segoe UI'; $ix.FontWeight='Bold'; $ix.VerticalAlignment='Center'; $ix.Margin='0,0,12,0'
    $ht=New-Object Windows.Controls.TextBlock; $ht.Text=$Title; $ht.Foreground=B $Palette.Text; $ht.FontSize=18; $ht.FontFamily='Segoe UI'; $ht.FontWeight='SemiBold'; $ht.VerticalAlignment='Center'
    [void]$hsp.Children.Add($ix); [void]$hsp.Children.Add($ht)
    $line=New-Object Windows.Shapes.Rectangle; $line.Height=1; $line.Fill=B $Palette.Divider; $line.VerticalAlignment='Center'; $line.Margin='14,0,0,0'
    [Windows.Controls.Grid]::SetColumn($line,1)
    [void]$hg.Children.Add($hsp); [void]$hg.Children.Add($line)
    return $hg
}
$cleanerItems=[ordered]@{
    'win-temp'     = (Get-Locale 'UI_CLEAN_ITEM_WINTEMP')
    'win-prefetch' = (Get-Locale 'UI_CLEAN_ITEM_PREFETCH')
    'win-recycle'  = (Get-Locale 'UI_CLEAN_ITEM_RECYCLE')
    'chrome-cache' = (Get-Locale 'UI_CLEAN_ITEM_CHROME')
    'edge-cache'   = (Get-Locale 'UI_CLEAN_ITEM_EDGE')
    'firefox-cache'= (Get-Locale 'UI_CLEAN_ITEM_FIREFOX')
    'brave-cache'  = (Get-Locale 'UI_CLEAN_ITEM_BRAVE')
}
$cleanScroll=New-Object Windows.Controls.ScrollViewer; $cleanScroll.Margin='20,16,12,16'; $cleanScroll.VerticalScrollBarVisibility='Auto'
$cleanSP=New-Object Windows.Controls.StackPanel; $cleanScroll.Content=$cleanSP
[void]$cleanerPanel.Children.Add($cleanScroll)

# --- LIMPIADOR DE ALMACENAMIENTO ---
[void]$cleanSP.Children.Add((New-SectionHeader '01' (Get-Locale 'UI_CLEANER')))

$cleanerChecks=@{}
foreach($key in $cleanerItems.Keys){
    $rowBd=New-Object Windows.Controls.Border; $rowBd.Background=B '#00000000'
    $rowBd.BorderBrush=B $Palette.Divider; $rowBd.BorderThickness='0,0,0,1'; $rowBd.Padding='12,13,12,13'
    $rowBd.Add_MouseEnter({ $args[0].Background=(B $Palette.Hover) })
    $rowBd.Add_MouseLeave({ $args[0].Background=(B '#00000000') })
    $grid=New-Object Windows.Controls.Grid
    $grid.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{Width=[Windows.GridLength]::new(1, [Windows.GridUnitType]::Star)}))
    $grid.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{Width=[Windows.GridLength]::Auto}))
    $nameTx=New-Object Windows.Controls.TextBlock; $nameTx.Text=$cleanerItems[$key]; $nameTx.Foreground=B $Palette.Text; $nameTx.FontSize=14; $nameTx.FontFamily='Segoe UI'; $nameTx.VerticalAlignment='Center'
    [void]$grid.Children.Add($nameTx)
    $cb=New-Object Windows.Controls.CheckBox; Use-CheckStyle $cb; $cb.VerticalAlignment='Center'; $cb.Tag=$key
    [Windows.Controls.Grid]::SetColumn($cb,1); [void]$grid.Children.Add($cb)
    $rowBd.Child=$grid
    [void]$cleanSP.Children.Add($rowBd)
    $cleanerChecks[$key]=$cb
}
function Get-SelectedCleanerItems { $cleanerChecks.GetEnumerator() | Where-Object { $_.Value.IsChecked } | ForEach-Object { $_.Key } }

$cleanBar=New-Object Windows.Controls.WrapPanel; $cleanBar.Margin='0,16,0,0'
$bCleanAnalyze=New-ChButton -Text (Get-Locale 'UI_CLEAN_ANALYZE') -W 120 -Primary
$bCleanRun=New-ChButton -Text (Get-Locale 'UI_CLEAN_RUN') -W 120
$bCleanAll=New-ChButton -Text (Get-Locale 'UI_CLEAN_SELECTALL') -W 150
$cleanSize=New-Object Windows.Controls.TextBlock; $cleanSize.Text=''; $cleanSize.Foreground=B $Palette.Accent; $cleanSize.FontSize=12; $cleanSize.FontFamily='Segoe UI'; $cleanSize.FontWeight='SemiBold'; $cleanSize.VerticalAlignment='Center'; $cleanSize.Margin='12,0,0,8'
foreach($el in $bCleanAnalyze,$bCleanRun,$bCleanAll,$cleanSize){ [void]$cleanBar.Children.Add($el) }
[void]$cleanSP.Children.Add($cleanBar)

$bCleanAll.Add_Click({
    $allOn = -not ($cleanerChecks.Values | Where-Object { -not $_.IsChecked })
    foreach($cb in $cleanerChecks.Values){ $cb.IsChecked = -not $allOn }
})
$bCleanAnalyze.Add_Click({
    $items=@(Get-SelectedCleanerItems)
    if($items.Count -eq 0){Write-Console (Get-Locale 'UI_LOG_NO_SEL');return}
    Start-UIEngineOperation 'clean-analyze' @{Items=$items}

})
$bCleanRun.Add_Click({
    if($script:OperationBusy){return}
    $items=@(Get-SelectedCleanerItems)
    if($items.Count -eq 0){Write-Console (Get-Locale 'UI_LOG_NO_SEL');return}
    if(Show-ThemedConfirm (Get-Locale 'UI_CLEANER') (Get-Locale 'UI_CLEAN_CONFIRM') (Get-Locale 'UI_CLEAN_RUN') (Get-Locale 'UI_MSG_REVERT_SEL_CANCEL') $true){Start-UIEngineOperation 'clean' @{Items=$items}}

})

# --- MANTENIMIENTO DE LA PROPIA APP (logs y backups > 30 dias) ---
[void]$cleanSP.Children.Add((New-SectionHeader '02' (Get-Locale 'UI_MAINT')))
$maintDesc=New-Object Windows.Controls.TextBlock; $maintDesc.Text=(Get-Locale 'UI_MAINT_DESC'); $maintDesc.Foreground=B $Palette.TextDim; $maintDesc.FontSize=11.5; $maintDesc.TextWrapping='Wrap'; $maintDesc.Margin='0,0,0,10'
[void]$cleanSP.Children.Add($maintDesc)
$maintBar=New-Object Windows.Controls.WrapPanel
$bMaint=New-ChButton -Text (Get-Locale 'UI_MAINT_RUN') -W 150
[void]$maintBar.Children.Add($bMaint)
[void]$cleanSP.Children.Add($maintBar)
$bMaint.Add_Click({
    Start-UIEngineOperation 'maintenance'

})

# ============================================================
#  HERRAMIENTAS EN VIVO ($livePanel)
# ============================================================
$liveScroll=New-Object Windows.Controls.ScrollViewer; $liveScroll.Margin='20,16,12,16'; $liveScroll.VerticalScrollBarVisibility='Auto'
$liveSP=New-Object Windows.Controls.StackPanel; $liveScroll.Content=$liveSP
[void]$livePanel.Children.Add($liveScroll)

# --- LIMPIEZA DE MEMORIA RAM (STANDBY LIST) ---
[void]$liveSP.Children.Add((New-SectionHeader '01' (Get-Locale 'UI_RAM_TITLE')))
$ramCard = New-Object Windows.Controls.Border
$ramCard.Background = B $Palette.Card; $ramCard.BorderBrush = B $Palette.Divider; $ramCard.BorderThickness = 1
$ramCard.CornerRadius = 10; $ramCard.Padding = '18,16,18,16'; $ramCard.Margin = '0,4,0,16'

$ramSP = New-Object Windows.Controls.StackPanel

$ramTopGrid = New-Object Windows.Controls.Grid
$ramTopGrid.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{Width=[Windows.GridLength]::new(1, [Windows.GridUnitType]::Star)}))
$ramTopGrid.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{Width=[Windows.GridLength]::Auto}))

$ramInfo = New-Object Windows.Controls.StackPanel
$ramTitle = New-Object Windows.Controls.TextBlock; $ramTitle.Text = (Get-Locale 'UI_RAM_TITLE'); $ramTitle.Foreground = B $Palette.Accent; $ramTitle.FontSize = 13.5; $ramTitle.FontWeight = 'Bold'
$ramDesc = New-Object Windows.Controls.TextBlock; $ramDesc.Text = (Get-Locale 'UI_RAM_DESC'); $ramDesc.Foreground = B $Palette.Text; $ramDesc.FontSize = 11; $ramDesc.TextWrapping = 'Wrap'; $ramDesc.Margin = '0,4,0,0'
[void]$ramInfo.Children.Add($ramTitle); [void]$ramInfo.Children.Add($ramDesc)
[Windows.Controls.Grid]::SetColumn($ramInfo, 0); [void]$ramTopGrid.Children.Add($ramInfo)

$bPurgeRam = New-ChButton -Text (Get-Locale 'UI_RAM_BTN') -W 190 -H 36 -FS 10.5 -Primary
$bPurgeRam.Margin = '16,0,0,0'; $bPurgeRam.VerticalAlignment = 'Center'
[Windows.Controls.Grid]::SetColumn($bPurgeRam, 1); [void]$ramTopGrid.Children.Add($bPurgeRam)
[void]$ramSP.Children.Add($ramTopGrid)

# RAM Live Status & Progress Bar
$ramStats = Get-RamStats
$ramLiveText = New-Object Windows.Controls.TextBlock
$ramLiveText.Text = ((Get-Locale 'UI_RAM_LIVE_STATS') -f $ramStats.UsedGB, $ramStats.TotalGB, $ramStats.PctUsed)
$ramLiveText.Foreground = B $Palette.Accent; $ramLiveText.FontSize = 11.5; $ramLiveText.FontWeight = 'SemiBold'; $ramLiveText.Margin = '0,14,0,6'
[void]$ramSP.Children.Add($ramLiveText)

$ramBarBg = New-Object Windows.Controls.Border; $ramBarBg.Background = B $Palette.TrackOff; $ramBarBg.Height = 8; $ramBarBg.CornerRadius = 4; $ramBarBg.HorizontalAlignment = 'Stretch'
$ramBarFill = New-Object Windows.Controls.Border; $ramBarFill.Background = B $Palette.Accent; $ramBarFill.Height = 8; $ramBarFill.CornerRadius = 4; $ramBarFill.HorizontalAlignment = 'Left'
$ramBarBg.Tag=[double]$ramStats.PctUsed
$ramBarFill.Width=0
$ramBarBg.Child = $ramBarFill
function Update-RamGauge {
    $pct=[math]::Max(0,[math]::Min(100,[double]$ramBarBg.Tag))
    $ramBarFill.Width=[math]::Max(0,$ramBarBg.ActualWidth*$pct/100)
}
$ramBarBg.Add_SizeChanged({Update-RamGauge})
[void]$ramSP.Children.Add($ramBarBg)

# Auto-Purge Controls
$ramAutoRow = New-Object Windows.Controls.WrapPanel; $ramAutoRow.Margin = '0,14,0,0'
$cbAutoRam = New-Object Windows.Controls.CheckBox; Use-CheckStyle $cbAutoRam
$cbAutoRam.Content = (Get-Locale 'UI_RAM_AUTO_LABEL')
$cbAutoRam.VerticalAlignment = 'Center'
$cbAutoRam.IsChecked = $false

$ramLastPurgeText = New-Object Windows.Controls.TextBlock
$ramLastPurgeText.Text = Get-Locale 'UI_RAM_NOT_PURGED'
$ramLastPurgeText.Foreground = B $Palette.TextDim; $ramLastPurgeText.FontSize = 11; $ramLastPurgeText.VerticalAlignment = 'Center'; $ramLastPurgeText.Margin = '24,0,0,0'

[void]$ramAutoRow.Children.Add($cbAutoRam); [void]$ramAutoRow.Children.Add($ramLastPurgeText)
[void]$ramSP.Children.Add($ramAutoRow)

$ramCard.Child = $ramSP
[void]$liveSP.Children.Add($ramCard)

function Update-RamLiveUI {
    $st = Get-RamStats
    $ramLiveText.Text = ((Get-Locale 'UI_RAM_LIVE_STATS') -f $st.UsedGB, $st.TotalGB, $st.PctUsed)
    $ramBarBg.Tag=[double]$st.PctUsed;Update-RamGauge
    if($st.PctUsed -gt 85){ $ramBarFill.Background = B '#E57373' }
    elseif($st.PctUsed -gt 70){ $ramBarFill.Background = B '#FFB74D' }
    else { $ramBarFill.Background = B $Palette.Accent }
}

$bPurgeRam.Add_Click({
    Start-UIEngineOperation 'ram'

})

# Background Dispatcher Timer (every 5 seconds) for Live RAM stats and Auto-Purge (30 min)
$script:LastAutoPurgeTime = [DateTime]::Now
$script:LiveTimer = New-Object Windows.Threading.DispatcherTimer
$script:LiveTimer.Interval = [TimeSpan]::FromSeconds(5)
$script:LiveTimer.Add_Tick({
    if($script:OperationBusy -or $win.WindowState -eq 'Minimized' -or ($script:ActiveCat -ne '__live' -and -not $cbAutoRam.IsChecked)){return}
    Update-RamLiveUI
    if(-not $script:OperationBusy -and $cbAutoRam.IsChecked -and ([DateTime]::Now - $script:LastAutoPurgeTime).TotalMinutes -ge 30){
        $script:LastAutoPurgeTime = [DateTime]::Now
        Start-UIEngineOperation 'ram'
    }
})
if($env:ISOMETRIA_NOSHOW -ne '1' -and -not $env:ISOMETRIA_RENDER){$script:LiveTimer.Start()}

# --- TIMER RESOLUTION (holder 0.5 ms, estilo ISLC) ---
[void]$liveSP.Children.Add((New-SectionHeader '02' (Get-Locale 'UI_TIMER_TITLE')))
$timerDesc=New-Object Windows.Controls.TextBlock; $timerDesc.Text=(Get-Locale 'UI_TIMER_DESC'); $timerDesc.Foreground=B $Palette.TextDim; $timerDesc.FontSize=11.5; $timerDesc.TextWrapping='Wrap'; $timerDesc.Margin='0,0,0,10'
[void]$liveSP.Children.Add($timerDesc)
$timerRow=New-Object Windows.Controls.WrapPanel; $timerRow.Margin='0,4,0,0'
$timerCb=New-Object Windows.Controls.CheckBox; Use-CheckStyle $timerCb; $timerCb.Content=(Get-Locale 'UI_TIMER_HOLD'); $timerCb.VerticalAlignment='Center'
$timerLbl=New-Object Windows.Controls.TextBlock; $timerLbl.Foreground=B $Palette.Accent; $timerLbl.FontSize=11.5; $timerLbl.FontWeight='SemiBold'; $timerLbl.VerticalAlignment='Center'; $timerLbl.Margin='18,0,0,0'
$timerLbl.Text=((Get-Locale 'UI_TIMER_CUR') -f (Get-TimerResolution))

$bTestTimer=New-ChButton -Text (Get-Locale 'UI_TIMER_TEST_BTN') -W 190 -H 32 -FS 10
$bTestTimer.Margin='24,0,0,0'; $bTestTimer.VerticalAlignment='Center'

$timerTestResult=New-Object Windows.Controls.TextBlock; $timerTestResult.Foreground=B $Palette.Accent; $timerTestResult.FontSize=11.5; $timerTestResult.FontWeight='SemiBold'; $timerTestResult.VerticalAlignment='Center'; $timerTestResult.Margin='18,0,0,0'

[void]$timerRow.Children.Add($timerCb); [void]$timerRow.Children.Add($timerLbl); [void]$timerRow.Children.Add($bTestTimer); [void]$timerRow.Children.Add($timerTestResult)
[void]$liveSP.Children.Add($timerRow)

$timerCb.Add_Click({
    $ms=Set-TimerResolutionMax ([bool]$timerCb.IsChecked)
    $timerLbl.Text=((Get-Locale 'UI_TIMER_CUR') -f $ms)
    Write-Console ((Get-Locale 'UI_TIMER_CUR') -f $ms)
    Write-Log "Timer resolution holder: $($timerCb.IsChecked) -> $ms ms" 'INFO'
})

$bTestTimer.Add_Click({
    $timerTestResult.Text = 'Midiendo...'
    Flush-UI
    $ms = Test-TimerPrecision
    $timerTestResult.Text = ((Get-Locale 'UI_TIMER_TEST_RESULT') -f $ms)
    Write-Console "Timer precision: $ms ms"
})

# --- NVIDIA PROFILE INSPECTOR (.nip) ---
[void]$liveSP.Children.Add((New-SectionHeader '03' 'NVIDIA Profile Inspector (.nip)'))
$npiCard = New-Object Windows.Controls.Border
$npiCard.Background = B $Palette.Card; $npiCard.BorderBrush = B $Palette.Divider; $npiCard.BorderThickness = 1
$npiCard.CornerRadius = 10; $npiCard.Padding = '18,16,18,16'; $npiCard.Margin = '0,4,0,16'
$npiSP = New-Object Windows.Controls.StackPanel
$npiTop = New-Object Windows.Controls.StackPanel; $npiTop.Orientation = 'Horizontal'; $npiTop.Margin = '0,0,0,8'
$npiIc = New-VectorIcon -Name 'gpu' -Size 18 -Color $Palette.Accent -StrokeThickness 1.8
$npiIc.Margin = '0,0,10,0'; $npiIc.VerticalAlignment = 'Center'
$npiTitle = New-Object Windows.Controls.TextBlock
$npiTitle.Text = if($script:Lang -eq 'EN'){'Import .nip driver profiles'}else{'Importar perfiles .nip al driver NVIDIA'}
$npiTitle.Foreground = B $Palette.Accent; $npiTitle.FontSize = 13.5; $npiTitle.FontWeight = 'Bold'; $npiTitle.VerticalAlignment = 'Center'
[void]$npiTop.Children.Add($npiIc); [void]$npiTop.Children.Add($npiTitle)
[void]$npiSP.Children.Add($npiTop)

$npiDesc = New-Object Windows.Controls.TextBlock
$npiDesc.Text = if($script:Lang -eq 'EN'){'Select a curated .nip profile from Profiles\NIP or browse your own .nip file to apply silently with NVIDIA Profile Inspector.'}else{'Elige un perfil .nip de Profiles\NIP o selecciona un archivo .nip externo para importarlo con NVIDIA Profile Inspector.'}
$npiDesc.Foreground = B $Palette.TextDim; $npiDesc.FontSize = 11; $npiDesc.TextWrapping = 'Wrap'; $npiDesc.Margin = '0,0,0,12'
[void]$npiSP.Children.Add($npiDesc)

$npiRow = New-Object Windows.Controls.WrapPanel
$npiCombo = New-Object Windows.Controls.ComboBox; $npiCombo.Width = 260; $npiCombo.Margin = '0,0,10,8'; $npiCombo.VerticalAlignment = 'Center'
$npiBaseDir = if($script:IsConsolidated){ Split-Path -Parent ([System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName) } else { $PSScriptRoot }
$npiProfilesDir = Join-Path $npiBaseDir 'Profiles\NIP'
if(Test-Path -LiteralPath $npiProfilesDir){
    Get-ChildItem -LiteralPath $npiProfilesDir -Filter '*.nip' -ErrorAction SilentlyContinue | Sort-Object Name | ForEach-Object {
        [void]$npiCombo.Items.Add($_.Name)
    }
}
if($npiCombo.Items.Count -gt 0){ $npiCombo.SelectedIndex = 0 }

$bNipImport = New-ChButton -Text $(if($script:Lang -eq 'EN'){'Import .nip'}else{'Importar .nip'}) -W 140 -H 38 -FS 11 -Primary
$bNipBrowse = New-ChButton -Text $(if($script:Lang -eq 'EN'){'Browse .nip...'}else{'Elegir .nip...'}) -W 135 -H 38 -FS 11
$bNipOpen   = New-ChButton -Text $(if($script:Lang -eq 'EN'){'Open Inspector'}else{'Abrir Inspector'}) -W 140 -H 38 -FS 11
foreach($el in $npiCombo,$bNipImport,$bNipBrowse,$bNipOpen){ [void]$npiRow.Children.Add($el) }
[void]$npiSP.Children.Add($npiRow)

$npiStatus = New-Object Windows.Controls.TextBlock
$npiStatus.Foreground = B $Palette.TextDim; $npiStatus.FontSize = 11; $npiStatus.Margin = '0,6,0,0'
$npiStatus.Text = if($npiCombo.Items.Count -gt 0){ "Profiles\NIP: $($npiCombo.Items.Count) perfil(es) disponibles" } else { 'No se encontraron .nip en Profiles\NIP' }
[void]$npiSP.Children.Add($npiStatus)
$npiCard.Child = $npiSP
[void]$liveSP.Children.Add($npiCard)

function Invoke-NipProfile([string]$NipPath, [switch]$OpenOnly){
    $exePath = Join-Path $npiBaseDir 'tools\NvidiaProfileInspector\nvidiaProfileInspector.exe'
    if(-not (Test-Path -LiteralPath $exePath)){
        Show-ThemedMessage 'NVIDIA Profile Inspector' "No se encontro: $exePath" 'warning' $true
        return
    }
    if($OpenOnly){
        Start-Process -FilePath $exePath -WorkingDirectory (Split-Path -Parent $exePath)
        return
    }
    if(-not (Test-Path -LiteralPath $NipPath)){
        Show-ThemedMessage 'NVIDIA Profile Inspector' "No se encontro el perfil: $NipPath" 'warning' $true
        return
    }
    try {
        $proc = Start-Process -FilePath $exePath -ArgumentList "`"$NipPath`" -silentImport" -WorkingDirectory (Split-Path -Parent $exePath) -Wait -PassThru
        if($proc.ExitCode -eq 0){
            $npiStatus.Text = "Perfil importado: $(Split-Path -Leaf $NipPath)"
            $npiStatus.Foreground = B $RiskColor.Safe
            Write-Console "NVIDIA .nip importado: $NipPath"
        } else {
            $npiStatus.Text = "Finalizo con codigo $($proc.ExitCode)"
            $npiStatus.Foreground = B $RiskColor.Medium
        }
    } catch {
        Show-ThemedMessage 'NVIDIA Profile Inspector' $_.Exception.Message 'warning' $true
    }
}
$bNipImport.Add_Click({
    if(-not $npiCombo.SelectedItem){ return }
    $p = Join-Path $npiProfilesDir ([string]$npiCombo.SelectedItem)
    Invoke-NipProfile $p
})
$bNipBrowse.Add_Click({
    $ofd = New-Object Microsoft.Win32.OpenFileDialog
    $ofd.Filter = 'NVIDIA Profile (*.nip)|*.nip'
    $ofd.Title = 'Seleccionar perfil .nip'
    if($ofd.ShowDialog()){ Invoke-NipProfile $ofd.FileName }
})
$bNipOpen.Add_Click({ Invoke-NipProfile '' -OpenOnly })

# ============================================================
#  DOCTOR DE RED & DIAGNÓSTICO ($networkPanel)
# ============================================================
$netScroll=New-Object Windows.Controls.ScrollViewer; $netScroll.Margin='20,16,12,16'; $netScroll.VerticalScrollBarVisibility='Auto'
$netSP=New-Object Windows.Controls.StackPanel; $netScroll.Content=$netSP
[void]$networkPanel.Children.Add($netScroll)

# --- 1-CLICK TOTAL NETWORK RESCUE CARD ---
[void]$netSP.Children.Add((New-SectionHeader '01' (Get-Locale 'UI_NET_RESCUE_TITLE')))
$rescueCard = New-Object Windows.Controls.Border
$rescueCard.Background = B $Palette.Card; $rescueCard.BorderBrush = B $Palette.Accent; $rescueCard.BorderThickness = 1
$rescueCard.CornerRadius = 10; $rescueCard.Padding = '16,14,16,14'; $rescueCard.Margin = '0,4,0,16'

$rescueGrid = New-Object Windows.Controls.Grid
$rescueGrid.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{Width=[Windows.GridLength]::new(1, [Windows.GridUnitType]::Star)}))
$rescueGrid.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{Width=[Windows.GridLength]::Auto}))

$rescueInfo = New-Object Windows.Controls.StackPanel
$rTitle = New-Object Windows.Controls.TextBlock; $rTitle.Text = (Get-Locale 'UI_NET_RESCUE_TITLE'); $rTitle.Foreground = B $Palette.Accent; $rTitle.FontSize = 13.5; $rTitle.FontWeight = 'Bold'
$rDesc = New-Object Windows.Controls.TextBlock; $rDesc.Text = (Get-Locale 'UI_NET_RESCUE_DESC'); $rDesc.Foreground = B $Palette.Text; $rDesc.FontSize = 11; $rDesc.TextWrapping = 'Wrap'; $rDesc.Margin = '0,4,0,0'
[void]$rescueInfo.Children.Add($rTitle); [void]$rescueInfo.Children.Add($rDesc)
[Windows.Controls.Grid]::SetColumn($rescueInfo, 0); [void]$rescueGrid.Children.Add($rescueInfo)

$bRescue = New-ChButton -Text (Get-Locale 'UI_NET_RESCUE_BTN') -W 210 -H 34 -FS 10.5 -Primary
$bRescue.Margin = '16,0,0,0'; $bRescue.VerticalAlignment = 'Center'
$bRescue.Add_Click({
    if($script:OperationBusy){return}
    if(Show-ThemedConfirm (Get-Locale 'UI_NET_RESCUE_TITLE') (Get-Locale 'UI_NET_RESCUE_CONFIRM') (Get-Locale 'UI_NET_RESCUE_BTN') (Get-Locale 'UI_MSG_REVERT_SEL_CANCEL') $true){Start-UIEngineOperation 'rescue'}

})
[Windows.Controls.Grid]::SetColumn($bRescue, 1); [void]$rescueGrid.Children.Add($bRescue)
$rescueCard.Child = $rescueGrid
[void]$netSP.Children.Add($rescueCard)

# --- DNS BENCHMARK ---
[void]$netSP.Children.Add((New-SectionHeader '02' (Get-Locale 'UI_DNS_TITLE')))
$dnsDesc=New-Object Windows.Controls.TextBlock; $dnsDesc.Text=(Get-Locale 'UI_DNS_DESC'); $dnsDesc.Foreground=B $Palette.TextDim; $dnsDesc.FontSize=11.5; $dnsDesc.TextWrapping='Wrap'; $dnsDesc.Margin='0,0,0,10'
[void]$netSP.Children.Add($dnsDesc)
$dnsRows=New-Object Windows.Controls.StackPanel; $dnsRows.Margin='0,0,0,8'
[void]$netSP.Children.Add($dnsRows)
$dnsBar=New-Object Windows.Controls.WrapPanel
$bDnsTest=New-ChButton -Text (Get-Locale 'UI_DNS_TEST') -W 110 -Primary
$bDnsApply=New-ChButton -Text (Get-Locale 'UI_DNS_APPLY') -W 180
$dnsStatus=New-Object Windows.Controls.TextBlock; $dnsStatus.Text=''; $dnsStatus.Foreground=B $Palette.TextDim; $dnsStatus.FontSize=11.5; $dnsStatus.FontWeight='SemiBold'; $dnsStatus.VerticalAlignment='Center'; $dnsStatus.Margin='12,0,0,8'
foreach($el in $bDnsTest,$bDnsApply,$dnsStatus){ [void]$dnsBar.Children.Add($el) }
[void]$netSP.Children.Add($dnsBar)

$script:DnsBusy=$false
$script:DnsFastest=$null
function Render-DnsResults($res){
    $script:DnsBusy=$false
    $dnsStatus.Text=''
    $dnsRows.Children.Clear()
    $sorted = @($res | Sort-Object { if($_.Ms -lt 0){ [int]::MaxValue } else { $_.Ms } })
    $script:DnsFastest = $sorted | Where-Object { $_.IP -and $_.Ms -ge 0 } | Select-Object -First 1
    $first=$true
    foreach($r in $sorted){
        $row=New-Object Windows.Controls.StackPanel; $row.Orientation='Horizontal'; $row.Margin='12,3,0,3'
        $label = if($r.Name -eq '__current'){ (Get-Locale 'UI_DNS_CURRENT') } else { $r.Name }
        $n=New-Object Windows.Controls.TextBlock; $n.Text=$label; $n.Width=120; $n.FontSize=12; $n.FontWeight='SemiBold'; $n.Foreground=B $Palette.Text
        $i=New-Object Windows.Controls.TextBlock; $i.Text=$r.IP; $i.Width=100; $i.FontSize=11.5; $i.Foreground=B $Palette.TextFaint
        $msTx = if($r.Ms -ge 0){ "$($r.Ms) ms" } else { (Get-Locale 'UI_DNS_TIMEOUT') }
        $m=New-Object Windows.Controls.TextBlock; $m.Text=$msTx; $m.FontSize=12; $m.FontWeight='Bold'
        $m.Foreground = if($first -and $r.Ms -ge 0){ B $Palette.Accent } else { B $Palette.TextDim }
        [void]$row.Children.Add($n); [void]$row.Children.Add($i); [void]$row.Children.Add($m)
        [void]$dnsRows.Children.Add($row)
        $first=$false
    }
    if($script:DnsFastest){ Write-Console "DNS: $($script:DnsFastest.Name) $($script:DnsFastest.IP) -> $($script:DnsFastest.Ms) ms" }
}
$bDnsTest.Add_Click({
    if($script:DnsBusy){ return }
    $script:DnsBusy=$true
    $dnsRows.Children.Clear()
    $dnsStatus.Text=(Get-Locale 'UI_DNS_TESTING')
    Write-Console (Get-Locale 'UI_DNS_TESTING')
    Start-BackgroundTask $script:DnsBenchmarkScript $script:Async
})
$bDnsApply.Add_Click({
    if(-not $script:DnsFastest -or -not $script:DnsFastest.IP){Write-Console (Get-Locale 'UI_DNS_NORES');return}
    Start-UIEngineOperation 'dns' @{Servers=@($script:DnsFastest.IP)}

})

# --- INFORME DE IMPACTO (antes/despues de aplicar tweaks) ---
[void]$netSP.Children.Add((New-SectionHeader '03' (Get-Locale 'UI_IMPACT_TITLE')))
$impDesc=New-Object Windows.Controls.TextBlock; $impDesc.Text=(Get-Locale 'UI_IMPACT_DESC'); $impDesc.Foreground=B $Palette.TextDim; $impDesc.FontSize=11.5; $impDesc.TextWrapping='Wrap'; $impDesc.Margin='0,0,0,10'
[void]$netSP.Children.Add($impDesc)
$impactRows=New-Object Windows.Controls.StackPanel; $impactRows.Margin='0,0,0,8'
[void]$netSP.Children.Add($impactRows)
$impBar=New-Object Windows.Controls.WrapPanel
$bImpBase=New-ChButton -Text (Get-Locale 'UI_IMPACT_BASE') -W 130 -Primary
$bImpComp=New-ChButton -Text (Get-Locale 'UI_IMPACT_COMPARE') -W 120
$impStatus=New-Object Windows.Controls.TextBlock; $impStatus.Foreground=B $Palette.TextDim; $impStatus.FontSize=11.5; $impStatus.FontWeight='SemiBold'; $impStatus.VerticalAlignment='Center'; $impStatus.Margin='12,0,0,8'
foreach($el in $bImpBase,$bImpComp,$impStatus){ [void]$impBar.Children.Add($el) }
[void]$netSP.Children.Add($impBar)

# La base persiste en Profiles\impact_base.json para sobrevivir reinicios
$script:ImpactBaseFile=Join-Path $script:ProfDir 'impact_base.json'
$script:ImpactBase=$null
$script:ImpactMode=''
$script:ImpactBusy=$false
if(Test-Path $script:ImpactBaseFile){
    try{
        $o=Get-Content $script:ImpactBaseFile -Raw | ConvertFrom-Json
        $script:ImpactBase=@{ Ping=$o.Ping; Jitter=$o.Jitter; Loss=$o.Loss; Dns=$o.Dns; Date=$o.Date }
        $impStatus.Text=((Get-Locale 'UI_IMPACT_BASE_INFO') -f $o.Date)
    }catch{}
}
function Format-ImpactVal($v,$u){ if($v -lt 0){ return '--' } return "$v$u" }
function Receive-ImpactResult($r){
    $script:ImpactBusy=$false
    if($script:ImpactMode -eq 'base'){
        $r.Date=(Get-Date -Format 'yyyy-MM-dd HH:mm')
        $script:ImpactBase=$r
        $r | ConvertTo-Json -Compress | Set-Content $script:ImpactBaseFile -Encoding UTF8
        $impStatus.Text=((Get-Locale 'UI_IMPACT_BASE_INFO') -f $r.Date)
        Write-Console ((Get-Locale 'UI_IMPACT_BASE_SAVED') -f $r.Ping,$r.Jitter,$r.Loss,$r.Dns)
    } else {
        $impStatus.Text=''
        $impactRows.Children.Clear()
        $defs=@(
            @{K='Ping';   L=(Get-Locale 'UI_IMPACT_M_PING'); U=' ms'}
            @{K='Jitter'; L=(Get-Locale 'UI_IMPACT_M_JIT');  U=' ms'}
            @{K='Loss';   L=(Get-Locale 'UI_IMPACT_M_LOSS'); U=' %'}
            @{K='Dns';    L='DNS'; U=' ms'}
        )
        foreach($d in $defs){
            $bv=$script:ImpactBase[$d.K]; $nv=$r[$d.K]
            $row=New-Object Windows.Controls.StackPanel; $row.Orientation='Horizontal'; $row.Margin='12,3,0,3'
            $l=New-Object Windows.Controls.TextBlock; $l.Text=$d.L; $l.Width=110; $l.FontSize=12; $l.FontWeight='SemiBold'; $l.Foreground=B $Palette.Text
            $b1=New-Object Windows.Controls.TextBlock; $b1.Text=(Format-ImpactVal $bv $d.U); $b1.Width=85; $b1.FontSize=12; $b1.Foreground=B $Palette.TextDim
            $ar=New-Object Windows.Controls.TextBlock; $ar.Text='->'; $ar.Width=34; $ar.FontSize=12; $ar.Foreground=B $Palette.TextFaint
            $b2=New-Object Windows.Controls.TextBlock; $b2.Text=(Format-ImpactVal $nv $d.U); $b2.Width=85; $b2.FontSize=12; $b2.FontWeight='SemiBold'; $b2.Foreground=B $Palette.Text
            $delta=[math]::Round($nv-$bv,1)
            $dTx=if($delta -gt 0){"+$delta"}elseif($delta -lt 0){"$delta"}else{'='}
            # En todas estas metricas, menos = mejor
            $dCol=if($delta -lt 0){$RiskColor.Safe}elseif($delta -gt 0){$RiskColor.Danger}else{$Palette.TextFaint}
            $dl=New-Object Windows.Controls.TextBlock; $dl.Text=$dTx; $dl.FontSize=12; $dl.FontWeight='Bold'; $dl.Foreground=B $dCol
            foreach($x in $l,$b1,$ar,$b2,$dl){ [void]$row.Children.Add($x) }
            [void]$impactRows.Children.Add($row)
        }
        $compReport = @{
            Date = (Get-Date -Format 'yyyy-MM-dd HH:mm')
            Base = $script:ImpactBase
            Current = $r
        }
        $repFile = Join-Path $script:ProfDir 'informe_impacto.json'
        try { $compReport | ConvertTo-Json -Depth 4 | Set-Content $repFile -Encoding UTF8 } catch {}
        $impStatus.Text = "Guardado en Profiles\informe_impacto.json"
        Write-Console "(+) Informe guardado en: $repFile"
        Write-Console (Get-Locale 'UI_IMPACT_DONE')
    }
}
$bImpBase.Add_Click({
    if($script:ImpactBusy){ return }
    $script:ImpactBusy=$true; $script:ImpactMode='base'
    $impactRows.Children.Clear()
    $impStatus.Text="$(Get-Locale 'UI_IMPACT_MEASURING') (~2.5s)"
    Write-Console "$(Get-Locale 'UI_IMPACT_MEASURING') (~2.5s)"
    Start-BackgroundTask $script:ImpactScript $script:Async
})
$bImpComp.Add_Click({
    if($script:ImpactBusy){ return }
    if(-not $script:ImpactBase){ Write-Console (Get-Locale 'UI_IMPACT_NOBASE'); return }
    $script:ImpactBusy=$true; $script:ImpactMode='compare'
    $impStatus.Text="$(Get-Locale 'UI_IMPACT_MEASURING') (~2.5s)"
    Write-Console "$(Get-Locale 'UI_IMPACT_MEASURING') (~2.5s)"
    Start-BackgroundTask $script:ImpactScript $script:Async
})

# ============================================================
#  STATUS BAR (selección + journal + ping en vivo)
# ============================================================
$StatusR=$win.FindName('StatusR')
$StatusPing=$win.FindName('StatusPing')
function Update-Status {
    param([switch]$RefreshJournal)
    if($RefreshJournal -and -not $script:OperationBusy){
        $records=@(Get-Journal)
        $script:Compatibility=Get-CompatibilityContext -Hardware $hw
        $script:UiRecords=$records;$script:UiRecordIndex=New-UiRecordIndex $records
        $script:UiRecordRevision++;$script:UiCurrentValues=@{};$script:DetailRevision=-1
        $script:UiLastActivity=Get-UiLastActivity @(Get-HistoryEntries 80)
        $script:JournalCount=$records.Count
        $driftIds=@(Get-TweakDrift -Entries $records | Where-Object { $checkboxes.ContainsKey($_) })
        $script:DriftCount=$driftIds.Count
        foreach($t in $tweaks){
            $recorded=$script:UiRecordIndex.ByTweak.ContainsKey($t.Id)
            $eligibility=Get-TweakEligibility $t $script:Compatibility
            $checkboxes[$t.Id].IsEnabled=$eligibility.Allowed
            if(-not $eligibility.Allowed){$checkboxes[$t.Id].IsChecked=$false}
            $checkboxes[$t.Id].ToolTip=if($eligibility.Allowed){$null}else{@($eligibility.Reasons | ForEach-Object {Get-Locale $_}) -join [Environment]::NewLine}
            $label=$script:TweakStateLabels[$t.Id]
            if($label){
                $label.Text=if($t.Informational){Get-Locale 'UI_TWEAK_INFO'}elseif($t.Id -in $driftIds){Get-Locale 'UI_STATUS_DRIFT'}elseif($recorded){Get-Locale 'UI_TWEAK_RECORDED'}else{Get-Locale 'UI_TWEAK_NOT_APPLIED'}
                $label.Foreground=B $(if($t.Id -in $driftIds){$RiskColor.Medium}elseif($recorded){$Palette.Accent}else{$Palette.TextDim})
            }
        }
    }
    $sel=@(Get-SelectedIds).Count
    $type = if($hw.IsLaptop){(Get-Locale 'UI_STATUS_LAPTOP')}else{(Get-Locale 'UI_STATUS_DESKTOP')}
    $health = if($script:DriftCount -gt 0){ "$(Get-Locale 'UI_STATUS_DRIFT') $($script:DriftCount)" } else { (Get-Locale 'UI_STATUS_HEALTH_OK') }
    if($script:JournalIntegrityFailed -or $script:JournalKeyUnavailable){ $health=Get-Locale 'UI_JOURNAL_BLOCKED' }
    $StatusR.Text = "$(Get-Locale 'UI_STATUS_SEL') $sel   |   $(Get-Locale 'UI_STATUS_JOURNAL') $($script:JournalCount) $(Get-Locale 'UI_STATUS_CHANGES')   |   $health   |   $type"
    Update-HomeDashboard -SelectedCount $sel
    if($bApply){$bApply.IsEnabled=($sel -gt 0 -and -not $script:JournalIntegrityFailed -and -not $script:JournalKeyUnavailable)}
    if($CatalogCount){& $doFilter}
}

# ============================================================
#  BOTONES: esenciales + menú "..."
# ============================================================
$btnBar=New-Object Windows.Controls.WrapPanel
$bApply=New-ChButton -Text (Get-Locale 'UI_HOME_APPLY') -W 190 -Primary
$bRestore=New-ChButton -Text (Get-Locale 'UI_BTN_RESTORE') -W 140 -Stroke $Palette.Divider
$bRevert=New-ChButton -Text (Get-Locale 'UI_BTN_REVERT_SEL') -W 164 -Stroke $Palette.Divider
$bMore=New-ChButton -Text '...' -W 36
$bMore.Padding='0'
[void]$btnBar.Children.Add($bApply)
foreach($b in $bRestore,$bRevert,$bMore){ [void]$btnBar.Children.Add($b) }
$win.FindName('BtnHost').Content=$btnBar

# --- Menú "···" (popup) ---
$menuPopup=New-Object Windows.Controls.Primitives.Popup
$menuPopup.AllowsTransparency=$true; $menuPopup.StaysOpen=$false; $menuPopup.Placement='Top'; $menuPopup.PlacementTarget=$bMore; $menuPopup.VerticalOffset=-6
$menuBd=New-Object Windows.Controls.Border; $menuBd.Background=B $Palette.Panel; $menuBd.BorderBrush=B $Palette.Divider; $menuBd.BorderThickness=1; $menuBd.CornerRadius=8; $menuBd.Padding='6,6,6,6'
$menuSP=New-Object Windows.Controls.StackPanel; $menuSP.Width=210
$menuBd.Child=$menuSP; $menuPopup.Child=$menuBd
function New-MenuItem([string]$Label,[scriptblock]$OnClick,[string]$Color=$Palette.Text){
    $b=New-Object Windows.Controls.Border; $b.Padding='12,9,12,9'; $b.Cursor='Hand'; $b.CornerRadius=5; $b.Background=B '#00000000'
    $tx=New-Object Windows.Controls.TextBlock; $tx.Text=$Label; $tx.FontSize=11; $tx.FontWeight='Bold'; $tx.FontFamily='Segoe UI'; $tx.Foreground=B $Color
    $b.Child=$tx; $b.Tag=$OnClick
    $b.Add_MouseEnter({ $args[0].Background=(B $Palette.HoverCard) })
    $b.Add_MouseLeave({ $args[0].Background=(B '#00000000') })
    $b.Add_MouseLeftButtonUp({ $menuPopup.IsOpen=$false; & $args[0].Tag })
    return $b
}
function New-MenuSection([string]$Label){
    $tx=New-Object Windows.Controls.TextBlock
    $tx.Text=$Label; $tx.Foreground=B $Palette.Accent2; $tx.FontSize=9; $tx.FontWeight='Bold'
    $tx.FontFamily='Segoe UI'; $tx.Margin='12,10,12,4'
    return $tx
}
function New-MenuDivider {
    $line=New-Object Windows.Shapes.Rectangle
    $line.Height=1; $line.Fill=B $Palette.Divider; $line.Margin='8,6,8,2'
    return $line
}
function Show-HistoryWindow {
    $histWin=New-Object Windows.Window
    try { $histWin.Resources = $win.Resources } catch {}
    $histWin.Title=(Get-Locale 'UI_HISTORY_TITLE')
    $histWin.Width=760; $histWin.Height=520; $histWin.MinWidth=640; $histWin.MinHeight=420
    $histWin.WindowStartupLocation='CenterOwner'; $histWin.Owner=$win
    $histWin.Background=B $Palette.Bg; $histWin.FontFamily='Segoe UI'
    Apply-DarkThemeToWindow $histWin

    $root=New-Object Windows.Controls.DockPanel; $root.Margin='18'
    $title=New-Object Windows.Controls.TextBlock
    $title.Text=(Get-Locale 'UI_HISTORY_TITLE')
    $title.Foreground=B $Palette.Accent; $title.FontSize=19; $title.FontWeight='SemiBold'; $title.Margin='0,0,0,14'
    [Windows.Controls.DockPanel]::SetDock($title,'Top')
    [void]$root.Children.Add($title)

    $bar=New-Object Windows.Controls.WrapPanel; $bar.Margin='0,0,0,12'
    $openLog=New-ChButton -Text (Get-Locale 'UI_BTN_LOG') -W 110 -H 28 -FS 10
    $openLog.Add_Click({ if(Test-Path $script:LogFile){ Start-Process notepad.exe $script:LogFile } })
    [void]$bar.Children.Add($openLog)
    [Windows.Controls.DockPanel]::SetDock($bar,'Top')
    [void]$root.Children.Add($bar)

    $scroll=New-Object Windows.Controls.ScrollViewer; $scroll.VerticalScrollBarVisibility='Auto'
    $sp=New-Object Windows.Controls.StackPanel
    $scroll.Content=$sp
    $entries=@(Get-HistoryEntries 120)
    if($entries.Count -eq 0){
        $empty=New-Object Windows.Controls.TextBlock
        $empty.Text=(Get-Locale 'UI_HISTORY_EMPTY')
        $empty.Foreground=B $Palette.TextDim; $empty.FontSize=13; $empty.Margin='4,8,4,4'
        [void]$sp.Children.Add($empty)
    } else {
        foreach($e in ($entries | Select-Object -Last 120 | Sort-Object Timestamp -Descending)){
            $bd=New-Object Windows.Controls.Border
            $bd.Background=B $Palette.Fill1; $bd.BorderBrush=B $Palette.Divider; $bd.BorderThickness=1; $bd.CornerRadius=8; $bd.Padding='12'; $bd.Margin='0,0,0,8'
            $row=New-Object Windows.Controls.StackPanel
            $top=New-Object Windows.Controls.TextBlock
            $top.Foreground=B $Palette.Text; $top.FontSize=12.5; $top.FontWeight='SemiBold'; $top.TextWrapping='Wrap'
            $top.Text="$($e.Timestamp)   |   $($e.Result)   |   $($e.Action)"
            [void]$row.Children.Add($top)
            if($e.Detail){
                $detail=New-Object Windows.Controls.TextBlock
                $detail.Foreground=B $Palette.TextDim; $detail.FontSize=11; $detail.TextWrapping='Wrap'; $detail.Margin='0,4,0,0'
                $dur = if($e.DurationMs -ge 0){ "   |   $($e.DurationMs) ms" } else { '' }
                $detail.Text="$($e.Detail)$dur"
                [void]$row.Children.Add($detail)
            }
            $bd.Child=$row
            [void]$sp.Children.Add($bd)
        }
    }
    [void]$root.Children.Add($scroll)
    $histWin.Content=$root
    [void]$histWin.ShowDialog()
}
[void]$menuSP.Children.Add((New-MenuSection 'PERFILES'))
[void]$menuSP.Children.Add((New-MenuItem (Get-Locale 'UI_BTN_SAVE') {
    $dlg=New-Object Microsoft.Win32.SaveFileDialog; $dlg.InitialDirectory=$script:ProfDir; $dlg.Filter='Perfil (*.json)|*.json'; $dlg.FileName='mi_perfil.json'
    if($dlg.ShowDialog()){ @(Get-SelectedIds)|ConvertTo-Json|Set-Content $dlg.FileName -Encoding UTF8; Write-Console (Get-Locale 'UI_LOG_SAVE_OK'); Add-HistoryEntry 'profile-save' 'OK' $dlg.FileName }
}))
[void]$menuSP.Children.Add((New-MenuItem (Get-Locale 'UI_BTN_LOAD') {
    $dlg=New-Object Microsoft.Win32.OpenFileDialog; $dlg.InitialDirectory=$script:ProfDir; $dlg.Filter='Perfil (*.json)|*.json'
    if($dlg.ShowDialog()){ $ids=Get-Content $dlg.FileName -Raw|ConvertFrom-Json
        $checkboxes.Values|ForEach-Object{ $_.IsChecked=$false }
        foreach($id in $ids){ if($checkboxes.ContainsKey($id) -and $checkboxes[$id].IsEnabled){ $checkboxes[$id].IsChecked=$true } }
        $script:ActiveProfileLabel=(Split-Path $dlg.FileName -Leaf)
        Write-Console ((Get-Locale 'UI_LOG_LOAD_OK') -f @($ids).Count); Add-HistoryEntry 'profile-load' 'OK' "$($dlg.FileName) | $(@($ids).Count) tweaks"; Update-Status }
}))
[void]$menuSP.Children.Add((New-MenuItem (Get-Locale 'UI_PRESET_CREATOR') {
    Import-Preset 'streaming.json' (Get-Locale 'UI_PRESET_CREATOR')
}))
[void]$menuSP.Children.Add((New-MenuDivider))
# --- Exportar / importar configuracion completa (seleccion + journal + ultimo backup) ---
function Export-FullConfig {
    $dlg=New-Object Microsoft.Win32.SaveFileDialog; $dlg.InitialDirectory=$script:ProfDir; $dlg.Filter='ZIP (*.zip)|*.zip'; $dlg.FileName='isometry_config.zip'
    if(-not $dlg.ShowDialog()){ return }
    $sw=[Diagnostics.Stopwatch]::StartNew()
    $tmp=Join-Path $env:TEMP ("iso_export_{0}" -f (Get-Date -Format 'HHmmss'))
    New-Item -ItemType Directory -Path $tmp -Force | Out-Null
    @(Get-SelectedIds) | ConvertTo-Json | Set-Content (Join-Path $tmp 'seleccion.json') -Encoding UTF8
    if(Test-Path $script:Journal){ Copy-Item $script:Journal (Join-Path $tmp 'Journal.json') }
    $lastBk=Get-ChildItem $script:BackupDir -Directory -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if($lastBk){ Copy-Item $lastBk.FullName (Join-Path $tmp $lastBk.Name) -Recurse }
    if(Test-Path $dlg.FileName){ Remove-Item $dlg.FileName -Force }
    Compress-Archive -Path "$tmp\*" -DestinationPath $dlg.FileName -Force
    Remove-Item $tmp -Recurse -Force
    $sw.Stop()
    Write-Console (Get-Locale 'UI_EXPORT_OK')
    Write-Log "Config exportada a $($dlg.FileName)" 'OK'
    Add-HistoryEntry 'config-export' 'OK' $dlg.FileName ([int]$sw.ElapsedMilliseconds)
}
function Import-FullConfig {
    $dlg=New-Object Microsoft.Win32.OpenFileDialog; $dlg.InitialDirectory=$script:ProfDir; $dlg.Filter='ZIP (*.zip)|*.zip'
    if(-not $dlg.ShowDialog()){ return }
    $sw=[Diagnostics.Stopwatch]::StartNew()
    $tmp=Join-Path $env:TEMP ("iso_import_{0}" -f (Get-Date -Format 'HHmmss'))
    try {
        Expand-Archive -Path $dlg.FileName -DestinationPath $tmp -Force
        $jinfo=''
        $jp=Join-Path $tmp 'Journal.json'
        if(Test-Path $jp){
            $r=[Windows.MessageBox]::Show((Get-Locale 'UI_IMPORT_CONFIRM'),(Get-Locale 'UI_MENU_IMPORT'),'YesNo','Warning')
            if($r -eq 'Yes'){
                # Import-Journal valida el esquema de cada entrada: las no
                # confiables se rechazan y NUNCA se ejecutan.
                $imp=Import-Journal -Path $jp
                $jinfo=((Get-Locale 'UI_IMPORT_JOURNAL_RESULT') -f $imp.Imported,$imp.Rejected,$imp.Duplicates)
                Write-Console $jinfo
                Add-HistoryEntry 'config-import-journal' $(if($imp.Rejected -gt 0){'WARN'}else{'OK'}) $jinfo
            }
        }
        $sp=Join-Path $tmp 'seleccion.json'; $n=0
        if(Test-Path $sp){
            $ids=Get-Content $sp -Raw | ConvertFrom-Json
            $checkboxes.Values | ForEach-Object { $_.IsChecked=$false }
            foreach($id in $ids){ if($checkboxes.ContainsKey($id) -and $checkboxes[$id].IsEnabled){ $checkboxes[$id].IsChecked=$true; $n++ } }
        }
        $sw.Stop()
        Write-Console ((Get-Locale 'UI_IMPORT_OK') -f $n)
        $detail="$($dlg.FileName) | $n tweaks"
        if($jinfo){ $detail+=" | $jinfo" }
        Add-HistoryEntry 'config-import' 'OK' $detail ([int]$sw.ElapsedMilliseconds)
    } catch {
        Write-Console ((Get-Locale 'UI_IMPORT_ERROR') -f $_.Exception.Message)
        Write-Log "Error importando config: $($_.Exception.Message)" 'ERROR'
        Add-HistoryEntry 'config-import' 'ERROR' $_.Exception.Message
    } finally {
        Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
        Update-Status -RefreshJournal
    }
}
[void]$menuSP.Children.Add((New-MenuSection 'CONFIGURACION'))
[void]$menuSP.Children.Add((New-MenuItem (Get-Locale 'UI_MENU_EXPORT') { Export-FullConfig }))
[void]$menuSP.Children.Add((New-MenuItem (Get-Locale 'UI_MENU_IMPORT') { Invoke-UIOperation { Import-FullConfig } }))
[void]$menuSP.Children.Add((New-MenuDivider))
[void]$menuSP.Children.Add((New-MenuSection 'DIAGNOSTICO'))
[void]$menuSP.Children.Add((New-MenuItem (Get-Locale 'UI_HISTORY_TITLE') { Show-HistoryWindow }))
[void]$menuSP.Children.Add((New-MenuItem (Get-Locale 'UI_BTN_LOG') { Start-Process notepad.exe $script:LogFile }))
[void]$menuSP.Children.Add((New-MenuDivider))
[void]$menuSP.Children.Add((New-MenuSection 'APLICACION'))
$script:TrayEnabled=$false
$miTray=New-MenuItem (Get-Locale 'UI_TRAY_OFF') {
    $script:TrayEnabled = -not $script:TrayEnabled
    $script:TrayMenuText.Text = if($script:TrayEnabled){ (Get-Locale 'UI_TRAY_ON') } else { (Get-Locale 'UI_TRAY_OFF') }
    Write-Console $script:TrayMenuText.Text
}
$script:TrayMenuText=$miTray.Child
[void]$menuSP.Children.Add($miTray)
[void]$menuSP.Children.Add((New-MenuDivider))
[void]$menuSP.Children.Add((New-MenuSection 'PELIGRO'))
[void]$menuSP.Children.Add((New-MenuItem (Get-Locale 'UI_BTN_REVERT_ALL') {
    if($script:OperationBusy){return}
    if(Show-ThemedConfirm (Get-Locale 'UI_MSG_TITLE_REV') (Get-Locale 'UI_MSG_REV_ALL') (Get-Locale 'UI_MSG_REVERT_SEL_CONFIRM') (Get-Locale 'UI_MSG_REVERT_SEL_CANCEL') $true){Start-UIEngineOperation 'revert-all'}

} $RiskColor.Danger))
$bMore.Add_Click({ $menuPopup.IsOpen=$true })

# --- Presets ---
function Update-CompatibilityControls {
    $script:Compatibility=Get-CompatibilityContext -Hardware $hw
    foreach($t in $tweaks){
        $eligibility=Get-TweakEligibility $t $script:Compatibility
        $checkboxes[$t.Id].IsEnabled=$eligibility.Allowed
        if(-not $eligibility.Allowed){$checkboxes[$t.Id].IsChecked=$false}
        $checkboxes[$t.Id].ToolTip=if($eligibility.Allowed){$null}else{@($eligibility.Reasons | ForEach-Object {Get-Locale $_}) -join [Environment]::NewLine}
    }
}
function Import-Preset([string]$File,[string]$Label){
    Update-CompatibilityControls
    $path=Join-Path $script:ProfDir $File
    $ids = $null
    if(Test-Path $path){
        $ids=Get-Content $path -Raw | ConvertFrom-Json
    } elseif ($script:EmbeddedPresets -and $script:EmbeddedPresets.ContainsKey($File)) {
        $ids = $script:EmbeddedPresets[$File]
    }
    if($null -eq $ids){ Write-Console ((Get-Locale 'UI_PRESET_MISSING') -f $Label); return }
    $checkboxes.Values|ForEach-Object{ $_.IsChecked=$false }
    $n=0;$excluded=0
    foreach($id in $ids){
        if($checkboxes.ContainsKey($id) -and (Get-TweakEligibility $script:TweakById[$id] $script:Compatibility).Allowed){$checkboxes[$id].IsChecked=$true;$n++}else{$excluded++}
    }
    if($excluded){Write-Console ((Get-Locale 'UI_PROFILE_EXCLUDED') -f $excluded)}
    $script:ActiveProfileLabel=$Label
    Write-Console ((Get-Locale 'UI_PRESET_LOADED') -f $Label,$n); Update-Status
}
function Get-TweakLabel($t){
    if($script:Lang -eq 'EN' -and $t.Name_EN){ return $t.Name_EN }
    return $t.Name
}
function Show-ApplySummary([array]$Ids){
    $script:Compatibility=Get-CompatibilityContext -Hardware $hw
    return (Show-OptimizationPlan (New-OptimizationPlan -Ids $Ids -Context $script:Compatibility -ReadCurrent))
}
function Show-ApplyResultSummary([array]$Ids,[int]$OkCount,[int]$FailCount,[int]$DurationMs,[array]$FailIds=@(),[int]$SkipCount=0,[int]$NotRun=0,[bool]$Cancelled=$false){
    $selected=@($tweaks | Where-Object { $_.Id -in $Ids })
    $reboot=@($selected | Where-Object { $_.Id -notin $FailIds -and $_.Id -in $script:LastAppliedIds -and (Test-TweakNeedsRestart $_) })
    $lines=New-Object System.Collections.Generic.List[string]
    [void]$lines.Add(((Get-Locale 'UI_APPLY_RESULT_OK') -f $OkCount))
    [void]$lines.Add(((Get-Locale 'UI_APPLY_RESULT_FAIL') -f $FailCount))
    [void]$lines.Add(((Get-Locale 'UI_APPLY_RESULT_SKIPPED') -f $SkipCount))
    if($NotRun -gt 0){[void]$lines.Add(((Get-Locale 'UI_OPERATION_NOT_RUN') -f $NotRun))}
    if($Cancelled){[void]$lines.Add((Get-Locale 'UI_OPERATION_CANCELLED_SIMPLE'))}
    [void]$lines.Add(((Get-Locale 'UI_APPLY_RESULT_TIME') -f $DurationMs))
    if($FailCount -gt 0 -and $FailIds.Count -gt 0){
        [void]$lines.Add('')
        [void]$lines.Add((Get-Locale 'UI_APPLY_RESULT_FAILED_LIST'))
        foreach($t in ($selected | Where-Object { $_.Id -in $FailIds } | Select-Object -First 8)){ [void]$lines.Add(" - $(Get-TweakLabel $t)") }
    }
    if($reboot.Count -gt 0){
        [void]$lines.Add(((Get-Locale 'UI_APPLY_RESULT_REBOOT') -f $reboot.Count))
        foreach($t in ($reboot | Select-Object -First 6)){ [void]$lines.Add(" - $(Get-TweakLabel $t)") }
        if($reboot.Count -gt 6){ [void]$lines.Add(" - ... (+$($reboot.Count-6))") }
    }
    if($FailCount -gt 0){ [void]$lines.Add((Get-Locale 'UI_APPLY_RESULT_CHECK_LOG')) }
    Show-ThemedMessage (Get-Locale 'UI_APPLY_RESULT_TITLE') ($lines -join [Environment]::NewLine) "$([char]0xE73E)" ($FailCount -gt 0)
}
function Confirm-RevertSelection([int]$TweakCount,[int]$RecordCount){
    $dlg=New-Object Windows.Window
    try { $dlg.Resources = $win.Resources } catch {}
    $dlg.Title=(Get-Locale 'UI_MSG_REVERT_SEL_TITLE')
    $dlg.Width=440; $dlg.Height=292; $dlg.ResizeMode='NoResize'; $dlg.WindowStartupLocation='CenterOwner'; $dlg.Owner=$win
    $dlg.Background=B $Palette.Bg; $dlg.FontFamily='Segoe UI'
    Apply-DarkThemeToWindow $dlg
    $root=New-Object Windows.Controls.Grid; $root.Margin='18'
    $root.RowDefinitions.Add((New-Object Windows.Controls.RowDefinition -Property @{Height=[Windows.GridLength]::new(1, [Windows.GridUnitType]::Star)}))
    $root.RowDefinitions.Add((New-Object Windows.Controls.RowDefinition -Property @{Height=[Windows.GridLength]::Auto}))

    $sp=New-Object Windows.Controls.StackPanel
    $title=New-Object Windows.Controls.TextBlock
    $title.Text=(Get-Locale 'UI_MSG_REVERT_SEL_TITLE'); $title.Foreground=B $Palette.Accent; $title.FontSize=18; $title.FontWeight='SemiBold'; $title.Margin='0,0,0,10'
    $desc=New-Object Windows.Controls.TextBlock
    $desc.Text=(Get-Locale 'UI_MSG_REVERT_SEL_DESC'); $desc.Foreground=B $Palette.Text; $desc.FontSize=12; $desc.TextWrapping='Wrap'; $desc.Margin='0,0,0,14'
    $count=New-Object Windows.Controls.TextBlock
    $count.Text="$(Get-Locale 'UI_MSG_REVERT_SEL_TWEAKS') $TweakCount`n$(Get-Locale 'UI_MSG_REVERT_SEL_RECORDS') $RecordCount"
    $count.Foreground=B $Palette.TextDim; $count.FontSize=12; $count.FontWeight='SemiBold'; $count.Margin='0,0,0,14'
    $warn=New-Object Windows.Controls.TextBlock
    $warn.Text=(Get-Locale 'UI_MSG_REVERT_SEL_WARN'); $warn.Foreground=B $RiskColor.Medium; $warn.FontSize=12; $warn.TextWrapping='Wrap'
    foreach($el in $title,$desc,$count,$warn){ [void]$sp.Children.Add($el) }
    [Windows.Controls.Grid]::SetRow($sp,0); [void]$root.Children.Add($sp)

    $bar=New-Object Windows.Controls.StackPanel; $bar.Orientation='Horizontal'; $bar.HorizontalAlignment='Right'; $bar.Margin='0,14,0,0'
    $cancel=New-ChButton -Text (Get-Locale 'UI_MSG_REVERT_SEL_CANCEL') -W 96 -H 32 -FS 10 -Stroke $Palette.Divider
    $confirm=New-ChButton -Text (Get-Locale 'UI_MSG_REVERT_SEL_CONFIRM') -W 174 -H 32 -FS 10 -Primary
    $script:RevertConfirmResult=$false
    $cancel.IsCancel=$true
    $cancel.Add_Click({ $script:RevertConfirmResult=$false; $dlg.Close() })
    $confirm.Add_Click({ $script:RevertConfirmResult=$true; $dlg.Close() })
    [void]$bar.Children.Add($cancel); [void]$bar.Children.Add($confirm)
    [Windows.Controls.Grid]::SetRow($bar,1); [void]$root.Children.Add($bar)
    $dlg.Content=$root
    [void]$dlg.ShowDialog()
    return [bool]$script:RevertConfirmResult
}

# --- Acciones principales ---
$bRestore.Add_Click({
    Start-UIEngineOperation 'backup'

})
$bApply.Add_Click({
    if($script:OperationBusy){return}
    $ids=@(Get-SelectedIds)
    if($ids.Count -eq 0){Write-Console (Get-Locale 'UI_LOG_NO_SEL');return}
    if(Show-ApplySummary $ids){Start-UIEngineOperation 'apply' @{Ids=$ids}}

})
$bRevert.Add_Click({
    if($script:OperationBusy){return}
    $ids=@(Get-SelectedIds); $records=@(Get-Journal | Where-Object {$_.TweakId -in $ids})
    if($records.Count -eq 0){Write-Console (Get-Locale 'UI_MSG_REVERT_SEL_NONE');return}
    if(Confirm-RevertSelection $ids.Count $records.Count){Start-UIEngineOperation 'revert-selected' @{Ids=$ids}}

})
$refreshButton=New-ChButton -Text "$([char]0xE72C)" -W 36 -H 36 -FS 16
$refreshIcon=New-Object Windows.Shapes.Path
$refreshIcon.Data=[Windows.Media.Geometry]::Parse('M 3,11 A 9,9 0 1 1 5.5,17.5 M 3,3 L 3,11 L 11,11')
$refreshIcon.Width=17;$refreshIcon.Height=17;$refreshIcon.Stretch='Uniform';$refreshIcon.Stroke=B $Palette.Accent;$refreshIcon.StrokeThickness=1.5
$refreshButton.Content=$refreshIcon
$refreshButton.Padding='0';$refreshButton.Margin='0,0,12,0';$refreshButton.ToolTip=Get-Locale 'UI_REFRESH'
[Windows.Automation.AutomationProperties]::SetName($refreshButton,(Get-Locale 'UI_REFRESH'))
$refreshButton.Add_Click({if(-not $script:OperationBusy){Update-Status -RefreshJournal;Write-Console (Get-Locale 'UI_REFRESH_DONE')}})
$win.FindName('RefreshHost').Content=$refreshButton
$win.Add_PreviewKeyDown({
    if($script:OperationBusy){return}
    if($args[1].Key -eq 'F5'){$refreshButton.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent));$args[1].Handled=$true}
    elseif($args[1].Key -eq 'K' -and ([Windows.Input.Keyboard]::Modifiers -band [Windows.Input.ModifierKeys]::Control)){[void]$SearchBox.Focus();$SearchBox.SelectAll();$args[1].Handled=$true}
})
. "$PSScriptRoot\Engine\WorkflowUI.ps1"
. "$PSScriptRoot\Engine\ExperienceUI.ps1"
. "$PSScriptRoot\Engine\NetworkUI.ps1"
if($navMap.ContainsKey($script:InitialCat)){Set-CategoryFilter $script:InitialCat}else{Set-CategoryFilter '__home'}
# Icono de bandeja (solo activo si el usuario lo enciende en el menu "···")
try {
    $script:Tray=New-Object System.Windows.Forms.NotifyIcon
    try {
        if (Test-Path "$script:EngineDir\icon.png") {
            $bmp = New-Object System.Drawing.Bitmap "$script:EngineDir\icon.png"
            $script:Tray.Icon = [System.Drawing.Icon]::FromHandle($bmp.GetHicon())
            $iconUri = New-Object System.Uri "file:///$($script:EngineDir.Replace('\','/'))/icon.png"
            $win.Icon = [Windows.Media.Imaging.BitmapFrame]::Create($iconUri)
        } elseif ($script:EmbeddedIconBase64) {
            $bytes = [System.Convert]::FromBase64String($script:EmbeddedIconBase64)
            $ms = New-Object System.IO.MemoryStream -ArgumentList @(,$bytes)
            $bmp = New-Object System.Drawing.Bitmap $ms
            $script:Tray.Icon = [System.Drawing.Icon]::FromHandle($bmp.GetHicon())
            $ms.Position = 0
            $decoder = New-Object System.Windows.Media.Imaging.PngBitmapDecoder($ms, [System.Windows.Media.Imaging.BitmapCreateOptions]::PreservePixelFormat, [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad)
            $win.Icon = $decoder.Frames[0]
        } else {
            throw "No icon available"
        }
    } catch {
        $script:Tray.Icon=[System.Drawing.Icon]::ExtractAssociatedIcon("$PSHOME\powershell.exe")
    }
    $script:Tray.Text='ISOMETRY Protocol'
    $script:Tray.Visible=$false
    $script:Tray.add_MouseClick({
        if($args[1].Button -eq [System.Windows.Forms.MouseButtons]::Left){
            $script:Tray.Visible=$false
            $win.Show(); $win.WindowState='Normal'; $win.Activate()
        }
    })
    $win.Add_StateChanged({
        if($script:TrayEnabled -and $win.WindowState -eq 'Minimized'){
            $win.Hide(); $script:Tray.Visible=$true
        }
    })
    $win.Add_Closed({ if($script:Tray){ $script:Tray.Visible=$false; $script:Tray.Dispose() } })
} catch {}

# Monitor de ping en runspace de fondo (no bloquea la UI)
if($env:ISOMETRIA_NOSHOW -ne '1' -and -not $env:ISOMETRIA_RENDER){
    $script:Async.Run=$true
    Start-BackgroundTask $script:PingMonitorScript $script:Async
    $uiTimer.Start()
}

function Test-AsyncUIFlow {
    $savedWorker=(Get-Item Function:Get-EngineWorkerSource).ScriptBlock
    try {
        Set-Item -Path Function:Get-EngineWorkerSource -Value {
            return @'
param($Context,$Request,$State)
$State.Total=2
Start-Sleep -Milliseconds 350
$State.Completed=1
$State.Result=[pscustomobject]@{Kind='clean-analyze';RequestedIds=@();SuccessIds=@();FailIds=@();OkCount=1;FailCount=0;SkipCount=0;Completed=1;Total=2;Cancelled=[bool]$State.CancelRequested;Data=@{Bytes=0};Error='';DurationMs=350}
$State.Complete=$true
'@
        }
        Start-UIEngineOperation 'clean-analyze' @{Items=@()}
        if(-not $script:OperationBusy -or -not $script:EngineOperation){throw 'UI selftest: engine did not start'}
        if($win.FindName('BtnHost').IsEnabled -or -not $win.FindName('CancelOperation').IsEnabled){throw 'UI selftest: operation controls not protected'}
        $win.FindName('CancelOperation').RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
        if(-not $script:EngineOperation.State.CancelRequested){throw 'UI selftest: cancel button did not signal engine'}
        $script:UiTestFrame=New-Object Windows.Threading.DispatcherFrame
        $script:UiTestHeartbeats=0
        $watch=New-Object Windows.Threading.DispatcherTimer
        $watch.Interval=[TimeSpan]::FromMilliseconds(20)
        $watch.Add_Tick({
            $script:UiTestHeartbeats++
            if(-not $script:OperationBusy -or $script:UiTestHeartbeats -gt 400){$script:UiTestFrame.Continue=$false}
        })
        $watch.Start()
        [Windows.Threading.Dispatcher]::PushFrame($script:UiTestFrame)
        $watch.Stop()
        if($script:OperationBusy -or $script:EngineOperation -or $script:UiTestHeartbeats -lt 3){throw 'UI selftest: dispatcher blocked or operation not disposed'}
        if(-not $script:LastOperationResult.Cancelled -or -not $win.FindName('BtnHost').IsEnabled){throw 'UI selftest: completion did not restore controls'}
        Write-Host "UI ASYNC: dispatcher heartbeats=$script:UiTestHeartbeats; cancel/result/disposal OK"
    } finally {
        if($watch){$watch.Stop()}
        Set-Item -Path Function:Get-EngineWorkerSource -Value $savedWorker
    }
}

Update-Status

if ($env:ISOMETRIA_NOSHOW -eq '1') {
    if(@(Get-SelectedIds).Count -ne 0){throw 'UI selftest: first launch preselects changes'}
    Test-AsyncUIFlow
    # Exercise navigation and preset event handlers without applying system changes.
    Set-CategoryFilter '__all'
    $visible=@($rowMap.Values | Where-Object { $_.Row.Visibility -eq 'Visible' }).Count
    if($visible -ne $tweaks.Count){ throw "UI selftest: All Tweaks shows $visible / $($tweaks.Count)" }
    foreach($button in $script:HeroPresetButtons){
        $button.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
        $expectedIds=if(Test-Path (Join-Path $script:ProfDir $button.Tag.PresetFile)){Get-Content (Join-Path $script:ProfDir $button.Tag.PresetFile) -Raw | ConvertFrom-Json}else{$script:EmbeddedPresets[$button.Tag.PresetFile]}
        $expectedCount=@($expectedIds | Where-Object {$script:TweakById.ContainsKey($_) -and (Get-TweakEligibility $script:TweakById[$_] $script:Compatibility).Allowed}).Count
        if($script:ActiveProfileLabel -ne $button.Tag.PresetTitle -or @(Get-SelectedIds).Count -ne $expectedCount){ throw "UI selftest: preset failed $($button.Tag.PresetFile)" }
    }
    foreach($tab in @('__home','__network','__live','__cleaner','__measure','__games','__all')) { Set-CategoryFilter $tab }
    foreach($t in @($tweaks | Where-Object Informational)) { if($checkboxes[$t.Id].IsEnabled){ throw 'UI selftest: warning-only entry can be selected' } }
    Show-TweakDetail $tweaks[0]
    if(-not $win.FindName('DetailHost').Content){ throw 'UI selftest: inspector missing' }
    if($cbAutoRam.IsChecked){ throw 'UI selftest: automatic RAM purge enabled by default' }
    # Regression checks use only local UI state and a fake async worker.
    $script:FilterButtons.safe.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
    if($script:VisibleTweakCount -ne @($tweaks | Where-Object Risk -eq 'Safe').Count){throw 'UI selftest: low-risk filter mismatch'}
    $script:FilterButtons.selected.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
    if($script:VisibleTweakCount -ne @(Get-SelectedIds).Count){throw 'UI selftest: selected filter mismatch'}
    $script:FilterButtons.recorded.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
    if($script:VisibleTweakCount -ne @($tweaks | Where-Object {$script:UiRecordIndex.ByTweak.ContainsKey($_.Id)}).Count){throw 'UI selftest: recorded filter mismatch'}
    $script:FilterButtons.all.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
    $script:SearchText='__no_matching_adjustment__';& $doFilter
    if($script:VisibleTweakCount -ne 0 -or $emptyState.Visibility -ne 'Visible'){throw 'UI selftest: empty search state missing'}
    $script:SearchText='';& $doFilter
    $script:SearchTimer.Stop()
    # Repeated hover must not authenticate/read the journal or rebuild the detail.
    $savedJournalReader=(Get-Item Function:Get-Journal).ScriptBlock
    try{
        Set-Item Function:Get-Journal {throw 'Unexpected journal read during hover'}
        $script:DetailRevision=-1
        Show-TweakDetail $tweaks[0]
        $firstDetail=$win.FindName('DetailHost').Content
        Show-TweakDetail $tweaks[0]
        if(-not [object]::ReferenceEquals($firstDetail,$win.FindName('DetailHost').Content)){throw 'UI selftest: repeated hover rebuilt inspector'}
    }finally{Set-Item Function:Get-Journal $savedJournalReader}
    # Initial checked state must match the thumb before any mouse interaction.
    $checked=New-Object Windows.Controls.CheckBox;Use-CheckStyle $checked;$checked.IsChecked=$true
    [void]$checked.ApplyTemplate()
    if($checked.Template.FindName('Thumb',$checked).HorizontalAlignment -ne 'Right'){throw 'UI selftest: checked thumb starts on the wrong side'}
    if(-not $bApply.Focusable -or $bApply -isnot [Windows.Controls.Button]){throw 'UI selftest: primary action is not keyboard accessible'}
    if($StatusR.Text -notmatch '\d'){throw 'UI selftest: initial status is empty'}
    $blockedPlan=New-OptimizationPlan -Ids @('net-autotuning-off','net-autotuning-normal') -Context $script:Compatibility
    $planDialog=New-PlanDialog $blockedPlan
    if($planDialog.Tag.Apply.IsEnabled){throw 'UI selftest: blocked plan can be confirmed'}
    $script:PlanDecision='cancel'
    $planDialog.Tag.Apply.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
    if($script:PlanDecision -ne 'cancel'){throw 'UI selftest: disabled confirmation accepted a synthetic click'}
    $planDialog.Close()
    $fixtureConditions=[pscustomobject]@{Game='Fixture';Scenario='Route';Settings='1080p';Machine='fixture'}
    $fixtureMetrics=[pscustomobject]@{Frames=1200;DurationSeconds=20;AverageFPS=60;Low1FPS=50;P99Ms=20}
    $baseCapture=[pscustomobject]@{SourceHash='base-fixture';Application='fixture.exe';Metric='MsBetweenPresents';Conditions=$fixtureConditions;Metrics=$fixtureMetrics}
    $afterCapture=[pscustomobject]@{SourceHash='after-fixture';Application='fixture.exe';Metric='MsBetweenPresents';Conditions=$fixtureConditions;Metrics=$fixtureMetrics}
    Complete-MeasurementImport ([pscustomobject]@{Data=@{Group='Baseline';Captures=@($baseCapture)}})
    Complete-MeasurementImport ([pscustomobject]@{Data=@{Group='After';Captures=@($afterCapture)}})
    $compare.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
    if($script:MeasurementReport.Conclusion -ne 'MEASURE_EXPLORATORY' -or $script:MeasurementInputs.Game.IsEnabled -or -not $export.IsEnabled){throw 'UI selftest: measurement workflow failed'}
    $reset.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
    if($script:MeasurementBaseline.Count -ne 0 -or -not $script:MeasurementInputs.Game.IsEnabled -or $export.IsEnabled -or $compare.IsEnabled){throw 'UI selftest: measurement reset failed'}
    # Exercise the deferred stream-choice retry through the dispatcher with a fake worker.
    $savedChoice=(Get-Item Function:Show-CaptureStreamChoice).ScriptBlock
    $savedWorker=(Get-Item Function:Get-EngineWorkerSource).ScriptBlock
    try{
        Set-Item Function:Show-CaptureStreamChoice {param($Choice) return $Choice.Streams[0].Key}
        Set-Item Function:Get-EngineWorkerSource {
            return @'
param($Context,$Request,$State)
Start-Sleep -Milliseconds 100
$capture=[pscustomobject]@{SourceHash='choice-fixture';Metric='MsBetweenPresents';Application='fixture.exe';Conditions=$Request.Payload.Conditions;Metrics=[pscustomobject]@{Frames=1200;DurationSeconds=20;AverageFPS=60;Low1FPS=50;P99Ms=20}}
$State.Result=[pscustomobject]@{Kind='measure-import';RequestedIds=@();SuccessIds=@();FailIds=@();OkCount=1;FailCount=0;SkipCount=0;Completed=1;Total=1;Cancelled=$false;Data=@{Group='Baseline';Captures=@($capture);Choices=@()};Error='';DurationMs=100}
$State.Complete=$true
'@
        }
        Complete-MeasurementImport ([pscustomobject]@{Data=@{Choices=@([pscustomobject]@{SourceHash='choice-fixture';FileName='fixture.csv';Streams=@([pscustomobject]@{Key='fixture-stream'})});Request=@{Group='Baseline';Files=@('fixture.csv');Conditions=$fixtureConditions}}})
        $script:ChoiceFrame=New-Object Windows.Threading.DispatcherFrame;$script:ChoiceTicks=0
        $choiceWatch=New-Object Windows.Threading.DispatcherTimer;$choiceWatch.Interval=[TimeSpan]::FromMilliseconds(20)
        $choiceWatch.Add_Tick({
            $script:ChoiceTicks++
            if(($script:MeasurementBaseline.Count -eq 1 -and -not $script:OperationBusy) -or $script:ChoiceTicks -gt 300){$script:ChoiceFrame.Continue=$false}
        })
        $choiceWatch.Start();[Windows.Threading.Dispatcher]::PushFrame($script:ChoiceFrame);$choiceWatch.Stop()
        if($script:MeasurementBaseline.Count -ne 1 -or $script:EngineOperation -or $script:PendingMeasurementRequest){throw 'UI selftest: deferred stream retry failed'}
        $reset.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
    }finally{
        if($choiceWatch){$choiceWatch.Stop()}
        Set-Item Function:Show-CaptureStreamChoice $savedChoice
        Set-Item Function:Get-EngineWorkerSource $savedWorker
    }
    if(-not $measurePanel -or -not $gamesPanel -or $script:MeasurementInputs.Count -ne 3){throw 'UI selftest: new workflow pages missing'}
    Test-ExperienceUI
    Test-NetworkUI
    Write-Host 'UI CHECKS: navigation, native clicks, filters, empty search, cached hover, checked thumb, keyboard button, initial status, RAM defaults'
    $selfTestLine = "SELFTEST: Checkboxes=$($checkboxes.Count) Filas=$($rowMap.Count) Categorias=$($catOrder.Count) Nav=$($navMap.Count)"
    Write-Host $selfTestLine
    if ($env:ISOMETRIA_SELFTEST_FILE) {
        try { Set-Content -Path $env:ISOMETRIA_SELFTEST_FILE -Value $selfTestLine -Encoding ASCII } catch {}
    }
    $win.Close()
    [Environment]::Exit(0)
}

if ($env:ISOMETRIA_RENDER) {
    if($env:ISOMETRIA_RENDER_NETWORK -eq '1'){Update-NetworkSnapshot (Get-NetworkSnapshot);Set-CategoryFilter '__network'}
    if($env:ISOMETRIA_RENDER_PRODUCT -eq '1'){
        $script:GamingSnapshot=Get-GamingSnapshot $script:GamingGoal;Update-ExperienceHome
        if($script:GamingSnapshot.Library.Games.Count){Select-ExperienceGame $script:GamingSnapshot.Library.Games[0]}
    }
    if($env:ISOMETRIA_RENDER_OPERATION -eq '1'){
        Set-OperationUIBusy $true
        $Prog.IsIndeterminate=$false;$Prog.Maximum=5;$Prog.Value=2
        $win.FindName('OperationText').Text=(Get-Locale 'UI_OPERATION_PROGRESS') -f (Get-OperationLabel 'apply'),2,5,(Get-Locale 'UI_OP_BACKUP')
    }
    $hostGrid.BeginAnimation([Windows.UIElement]::OpacityProperty,$null)
    $hostGrid.Opacity=1
    if($env:ISOMETRIA_RENDER_PLAN -eq '1'){
        $preview=New-PlanDialog (New-OptimizationPlan -Ids @('game-mode-on','power-boost-aggressive') -Context $script:Compatibility -ReadCurrent)
        $previewContent=$preview.Content;$preview.Content=$null;$previewContent.Margin='0'
        $rootEl=New-Object Windows.Controls.Border;$rootEl.Background=B $Palette.Bg;$rootEl.Padding='24';$rootEl.Child=$previewContent;$rootEl.Resources=$win.Resources
        $W=[int]$preview.Width;$H=[int]$preview.Height
    }else{
        $rootEl=$win.Content
    }
    $rootEl.Resources=$win.Resources
    $win.Content=$null
    $rootEl.Background=(B $Palette.Bg)
    if($env:ISOMETRIA_RENDER_PLAN -ne '1'){
        $W=if($env:ISOMETRIA_RENDER_WIDTH){[int]$env:ISOMETRIA_RENDER_WIDTH}else{[int]$win.Width}
        $H=if($env:ISOMETRIA_RENDER_HEIGHT){[int]$env:ISOMETRIA_RENDER_HEIGHT}else{[int]$win.Height}
    }
    $rootEl.Measure([Windows.Size]::new($W,$H))
    $rootEl.Arrange([Windows.Rect]::new(0,0,$W,$H))
    $rootEl.UpdateLayout()
    Update-CatalogLayout
    $dashWrap.Columns=Get-UiColumns ($homeScroll.ActualWidth-16) 250 4
    $presetGrid.Columns=Get-UiColumns ($homeScroll.ActualWidth-16) 310 3
    if($homePanel.Visibility -eq 'Visible' -and $homeScroll.ActualWidth -lt 800){$heroGrid.ColumnDefinitions[1].Width=[Windows.GridLength]::new(180);$homeTitle.FontSize=26}
    if($env:ISOMETRIA_RENDER_DETAIL -eq '1' -and $listPanel.Visibility -eq 'Visible'){Show-TweakDetail $tweaks[0]}
    $rootEl.Measure([Windows.Size]::new($W,$H));$rootEl.Arrange([Windows.Rect]::new(0,0,$W,$H));$rootEl.UpdateLayout()
    $rtb=New-Object Windows.Media.Imaging.RenderTargetBitmap $W,$H,96,96,([Windows.Media.PixelFormats]::Pbgra32)
    $rtb.Render($rootEl)
    $enc=New-Object Windows.Media.Imaging.PngBitmapEncoder
    $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($rtb))
    $fs=[IO.File]::Create($env:ISOMETRIA_RENDER)
    $enc.Save($fs)
    $fs.Close()
    Write-Host "RENDER -> $env:ISOMETRIA_RENDER"
    [Environment]::Exit(0)
}

$win.WindowStartupLocation = 'CenterScreen'
$win.Add_Loaded({ $win.Activate() })
[void]$win.ShowDialog()
