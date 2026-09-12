<#
  ============================================================
   ISOMETRY Protocol v2.0  -  Optimizador de latencia gaming
   GUI: sistema de diseño "Editorial ISO" (dark / dorado premium)
   Cards en cuadrícula 2 col · consola colapsable · animaciones
   Motor PowerShell + reversión universal via journal
  ============================================================
  Uso: doble click en "Isometry Protocol (WPF).cmd"  (eleva admin)
  o:   powershell -ExecutionPolicy Bypass -File IsometryProtocol.ps1
#>

. "$PSScriptRoot\Engine\Core.ps1"
. "$PSScriptRoot\Engine\Catalog.ps1"

if (-not (Test-Admin) -and $env:ISOMETRIA_NOSHOW -ne '1' -and -not $env:ISOMETRIA_RENDER) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo 'powershell'
    $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    $psi.Verb = 'runas'
    try { [System.Diagnostics.Process]::Start($psi) | Out-Null } catch { Write-Host 'Necesita admin.' }
    exit
}

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
Add-Type -AssemblyName System.Windows.Forms, System.Drawing   # NotifyIcon (bandeja)

try {
    $dwmCode = @"
using System;
using System.Runtime.InteropServices;
public class IsometryDWM {
    [DllImport("dwmapi.dll", PreserveSig = true)]
    public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);
}
"@
    Add-Type -TypeDefinition $dwmCode -Language CSharp -ErrorAction SilentlyContinue
} catch {}

function Apply-DarkThemeToWindow($w) {
    $apply = {
        try {
            $helper = New-Object System.Windows.Interop.WindowInteropHelper($w)
            $hwnd = $helper.Handle
            if ($hwnd -ne [IntPtr]::Zero) {
                [int]$dark = 1
                [IsometryDWM]::DwmSetWindowAttribute($hwnd, 19, [ref]$dark, 4) | Out-Null
                [IsometryDWM]::DwmSetWindowAttribute($hwnd, 20, [ref]$dark, 4) | Out-Null
                # Win11 22000+: barra de titulo con la paleta de la app (COLORREF = 0x00BBGGRR)
                $caption = 0x00070909   # fondo  #090907
                $text    = 0x00D8E8EF   # texto  #EFE8D8
                $border  = 0x0020323A   # borde  #3A3220
                [IsometryDWM]::DwmSetWindowAttribute($hwnd, 35, [ref]$caption, 4) | Out-Null
                [IsometryDWM]::DwmSetWindowAttribute($hwnd, 36, [ref]$text, 4) | Out-Null
                [IsometryDWM]::DwmSetWindowAttribute($hwnd, 34, [ref]$border, 4) | Out-Null
            }
        } catch {}
    }
    try {
        # Suscribir a eventos clave del ciclo de vida para contrarrestar recreación de handles en WPF
        $w.Add_SourceInitialized({ & $apply })
        $w.Add_Loaded({ & $apply })
        $w.Add_Activated({ & $apply })
        
        # Forzar creación de handle inicial y aplicar inmediatamente
        $helper = New-Object System.Windows.Interop.WindowInteropHelper($w)
        $hwnd = $helper.EnsureHandle()
        & $apply
    } catch {}
}

# ============================================================
#  Paleta "Editorial ISO"
# ============================================================
$Palette = @{
    Bg='#090907'; Panel='#14120E'; Card='#1A1711'
    Accent='#D7BE75'; AccentHi='#E6D28E'; Accent2='#8F7C4A'
    Text='#EFE8D8'; TextDim='#9B9385'; TextFaint='#6F685B'
    Hover='#211E16'; Fill1='#14120E'; Divider='#3A3220'; HoverCard='#211E16'
}
$RiskColor = @{ Safe='#789065'; Medium='#B49754'; High='#9A7157'; Danger='#8E4E4A' }
$script:IconFontFamily = New-Object Windows.Media.FontFamily 'Segoe MDL2 Assets'
function B([string]$hex){ New-Object Windows.Media.SolidColorBrush ([Windows.Media.ColorConverter]::ConvertFromString($hex)) }

# ============================================================
#  Geometría: paneles y botones squircle
# ============================================================
function New-Panel {
    param([string]$Fill='#00000000',[string]$Stroke=$Palette.Divider,[double]$C=0)
    $grid=New-Object Windows.Controls.Grid
    $path=New-Object Windows.Shapes.Rectangle; $path.Fill=B $Fill; $path.Stroke=B $Stroke; $path.StrokeThickness=1; $path.SnapsToDevicePixels=$true
    if($C -gt 0){ $path.RadiusX=$C; $path.RadiusY=$C }
    [void]$grid.Children.Add($path)
    return $grid
}
function New-ChButton {
    param([string]$Text,[double]$W,[double]$H=34,[double]$FS=12,[switch]$Primary,[string]$Stroke=$Palette.Accent)
    $base=if($Primary){$Palette.Fill1}else{'#00000000'}
    $grid=New-Object Windows.Controls.Grid; $grid.Width=$W; $grid.Height=$H; $grid.Cursor='Hand'; $grid.Margin='0,0,8,8'
    $path=New-Object Windows.Shapes.Rectangle; $path.Stroke=B $Stroke; $path.StrokeThickness=1; $path.Fill=B $base; $path.SnapsToDevicePixels=$true; $path.RadiusX=8; $path.RadiusY=8
    [void]$grid.Children.Add($path)
    $tb=New-Object Windows.Controls.TextBlock; $tb.Text=$Text; $tb.HorizontalAlignment='Center'; $tb.VerticalAlignment='Center'; $tb.FontSize=$FS
    $tb.Foreground=if($Primary){B $Palette.Accent}else{B $Palette.Text}; $tb.FontWeight='Bold'; $tb.FontFamily='Segoe UI'
    [void]$grid.Children.Add($tb)
    $grid.Tag=@{ Path=$path; Base=$base; Stroke=$Stroke; Hover=$Palette.Hover; StrokeHi=$Palette.AccentHi }
    $grid.Add_MouseEnter({ $g=$args[0]; $g.Tag.Path.Fill=(B $g.Tag.Hover); $g.Tag.Path.Stroke=(B $g.Tag.StrokeHi) })
    $grid.Add_MouseLeave({ $g=$args[0]; $g.Tag.Path.Fill=(B $g.Tag.Base); $g.Tag.Path.Stroke=(B $g.Tag.Stroke) })
    return $grid
}

function Show-ThemedMessage([string]$Title, [string]$Message, [string]$Icon = "$([char]0xE73E)", [bool]$IsWarning = $false){
    $dlg = New-Object Windows.Window
    $dlg.Title = $Title; $dlg.Width = 480; $dlg.Height = 220; $dlg.ResizeMode = 'NoResize'
    $dlg.WindowStartupLocation = 'CenterOwner'; $dlg.Owner = $win
    $dlg.Background = B $Palette.Bg; $dlg.FontFamily = 'Segoe UI'
    Apply-DarkThemeToWindow $dlg
    
    $root = New-Object Windows.Controls.Grid; $root.Margin = '20'
    $root.RowDefinitions.Add((New-Object Windows.Controls.RowDefinition -Property @{Height=[Windows.GridLength]::new(1, [Windows.GridUnitType]::Star)}))
    $root.RowDefinitions.Add((New-Object Windows.Controls.RowDefinition -Property @{Height=[Windows.GridLength]::Auto}))

    $topGrid = New-Object Windows.Controls.Grid
    $topGrid.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{Width=[Windows.GridLength]::Auto}))
    $topGrid.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{Width=[Windows.GridLength]::new(1, [Windows.GridUnitType]::Star)}))

    $ic = New-Object Windows.Controls.TextBlock
    $ic.Text = $Icon; $ic.FontSize = 28; $ic.FontFamily = $script:IconFontFamily
    $ic.Foreground = if($IsWarning){ B $RiskColor.Medium } else { B $Palette.Accent }
    $ic.Margin = '0,0,16,0'; $ic.VerticalAlignment = 'Top'
    [Windows.Controls.Grid]::SetColumn($ic, 0); [void]$topGrid.Children.Add($ic)

    $sp = New-Object Windows.Controls.StackPanel
    $t = New-Object Windows.Controls.TextBlock
    $t.Text = $Title; $t.Foreground = B $Palette.Accent; $t.FontSize = 15; $t.FontWeight = 'Bold'; $t.Margin = '0,0,0,6'
    $m = New-Object Windows.Controls.TextBlock
    $m.Text = $Message; $m.Foreground = B $Palette.Text; $m.FontSize = 12; $m.TextWrapping = 'Wrap'
    [void]$sp.Children.Add($t); [void]$sp.Children.Add($m)
    [Windows.Controls.Grid]::SetColumn($sp, 1); [void]$topGrid.Children.Add($sp)

    [Windows.Controls.Grid]::SetRow($topGrid, 0); [void]$root.Children.Add($topGrid)

    $bar = New-Object Windows.Controls.StackPanel; $bar.Orientation = 'Horizontal'; $bar.HorizontalAlignment = 'Right'; $bar.Margin = '0,14,0,0'
    $okBtn = New-ChButton -Text 'Aceptar' -W 110 -H 32 -FS 10.5 -Primary
    $okBtn.Add_MouseLeftButtonUp({ $dlg.Close() })
    [void]$bar.Children.Add($okBtn)
    [Windows.Controls.Grid]::SetRow($bar, 1); [void]$root.Children.Add($bar)

    $dlg.Content = $root
    [void]$dlg.ShowDialog()
}

function Show-ThemedConfirm([string]$Title, [string]$Message, [string]$ConfirmText = 'Aceptar', [string]$CancelText = 'Cancelar', [bool]$IsDanger = $false){
    $dlg = New-Object Windows.Window
    $dlg.Title = $Title; $dlg.Width = 480; $dlg.Height = 230; $dlg.ResizeMode = 'NoResize'
    $dlg.WindowStartupLocation = 'CenterOwner'; $dlg.Owner = $win
    $dlg.Background = B $Palette.Bg; $dlg.FontFamily = 'Segoe UI'
    Apply-DarkThemeToWindow $dlg
    
    $root = New-Object Windows.Controls.Grid; $root.Margin = '20'
    $root.RowDefinitions.Add((New-Object Windows.Controls.RowDefinition -Property @{Height=[Windows.GridLength]::new(1, [Windows.GridUnitType]::Star)}))
    $root.RowDefinitions.Add((New-Object Windows.Controls.RowDefinition -Property @{Height=[Windows.GridLength]::Auto}))

    $topGrid = New-Object Windows.Controls.Grid
    $topGrid.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{Width=[Windows.GridLength]::Auto}))
    $topGrid.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{Width=[Windows.GridLength]::new(1, [Windows.GridUnitType]::Star)}))

    $ic = New-Object Windows.Controls.TextBlock
    $ic.Text = "$([char]0xE7BA)"; $ic.FontSize = 28; $ic.FontFamily = $script:IconFontFamily
    $ic.Foreground = if($IsDanger){ B $RiskColor.Danger } else { B $RiskColor.Medium }
    $ic.Margin = '0,0,16,0'; $ic.VerticalAlignment = 'Top'
    [Windows.Controls.Grid]::SetColumn($ic, 0); [void]$topGrid.Children.Add($ic)

    $sp = New-Object Windows.Controls.StackPanel
    $t = New-Object Windows.Controls.TextBlock
    $t.Text = $Title; $t.Foreground = B $Palette.Accent; $t.FontSize = 15; $t.FontWeight = 'Bold'; $t.Margin = '0,0,0,6'
    $m = New-Object Windows.Controls.TextBlock
    $m.Text = $Message; $m.Foreground = B $Palette.Text; $m.FontSize = 12; $m.TextWrapping = 'Wrap'
    [void]$sp.Children.Add($t); [void]$sp.Children.Add($m)
    [Windows.Controls.Grid]::SetColumn($sp, 1); [void]$topGrid.Children.Add($sp)

    [Windows.Controls.Grid]::SetRow($topGrid, 0); [void]$root.Children.Add($topGrid)

    $bar = New-Object Windows.Controls.StackPanel; $bar.Orientation = 'Horizontal'; $bar.HorizontalAlignment = 'Right'; $bar.Margin = '0,14,0,0'
    $cancel = New-ChButton -Text $CancelText -W 100 -H 32 -FS 10 -Stroke $Palette.Divider
    $confirm = New-ChButton -Text $ConfirmText -W 140 -H 32 -FS 10 -Primary
    $script:ThemedConfirmResult = $false
    $cancel.Add_MouseLeftButtonUp({ $script:ThemedConfirmResult = $false; $dlg.Close() })
    $confirm.Add_MouseLeftButtonUp({ $script:ThemedConfirmResult = $true; $dlg.Close() })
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
Write-Log "Inicio. $($hw.CPU) | RAM $($hw.RamGB)GB | Laptop=$($hw.IsLaptop) | NVIDIA=$($hw.HasNvidia) | build $($hw.Build)" 'INFO'
function Test-HardwareMatch { param($t)
    switch ($t.Hardware) {
        'NVIDIA'{return $hw.HasNvidia};'AMDGpu'{return $hw.HasAMDGpu};'Intel'{return $hw.IsIntel}
        'AMD'{return $hw.IsAMD};'Laptop'{return $hw.IsLaptop};default{return $true} }
}
$tweaks=@(Get-Catalog | Where-Object { Test-HardwareMatch $_ })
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
$journalIds=@{}; $script:JournalCount=0
foreach($e in @(Get-Journal)){
    $script:JournalCount++
    if($e.TweakId){ $journalIds[$e.TweakId]=$true }
}

# Hashtable sincronizado para tareas en segundo plano (ping, DNS)
$script:Async=[hashtable]::Synchronized(@{})

# ============================================================
#  XAML (estilos: toggle animado, scrollbar minimal, tooltips)
# ============================================================
[xml]$xaml=@"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="ISOMETRY Protocol" Height="772" Width="1420" MinHeight="660" MinWidth="1260"
        WindowStartupLocation="CenterScreen" WindowStyle="SingleBorderWindow" ResizeMode="CanResize"
        Background="#090907" FontFamily="Segoe UI" UseLayoutRounding="True" TextOptions.TextFormattingMode="Display">
  <Window.Resources>
    <!-- Toggle Switch: thumb deslizante animado -->
    <Style TargetType="CheckBox">
      <Setter Property="Foreground" Value="#EFE8D8"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="CheckBox">
          <StackPanel Orientation="Horizontal" Background="Transparent">
            <Border x:Name="track" Width="38" Height="20" CornerRadius="10" Background="Transparent"
                    BorderBrush="#3A3220" BorderThickness="1" VerticalAlignment="Center">
              <Ellipse x:Name="thumb" Width="12" Height="12" Fill="#6F685B" HorizontalAlignment="Left" Margin="3,0,0,0">
                <Ellipse.RenderTransform>
                  <TranslateTransform x:Name="thumbT" X="0"/>
                </Ellipse.RenderTransform>
              </Ellipse>
            </Border>
            <ContentPresenter Margin="12,0,0,0" VerticalAlignment="Center"/>
          </StackPanel>
          <ControlTemplate.Triggers>
            <Trigger Property="IsChecked" Value="True">
              <Setter TargetName="track" Property="BorderBrush" Value="#D7BE75"/>
              <Setter TargetName="track" Property="Background" Value="#1A1711"/>
              <Setter TargetName="thumb" Property="Fill" Value="#D7BE75"/>
              <Trigger.EnterActions>
                <BeginStoryboard><Storyboard>
                  <DoubleAnimation Storyboard.TargetName="thumbT" Storyboard.TargetProperty="X" To="18" Duration="0:0:0.15">
                    <DoubleAnimation.EasingFunction><CubicEase EasingMode="EaseOut"/></DoubleAnimation.EasingFunction>
                  </DoubleAnimation>
                </Storyboard></BeginStoryboard>
              </Trigger.EnterActions>
              <Trigger.ExitActions>
                <BeginStoryboard><Storyboard>
                  <DoubleAnimation Storyboard.TargetName="thumbT" Storyboard.TargetProperty="X" To="0" Duration="0:0:0.15">
                    <DoubleAnimation.EasingFunction><CubicEase EasingMode="EaseOut"/></DoubleAnimation.EasingFunction>
                  </DoubleAnimation>
                </Storyboard></BeginStoryboard>
              </Trigger.ExitActions>
            </Trigger>
            <Trigger Property="IsMouseOver" Value="True">
              <Setter TargetName="track" Property="BorderBrush" Value="#E6D28E"/>
            </Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>
    <Style TargetType="TextBox">
      <Setter Property="Background" Value="Transparent"/><Setter Property="Foreground" Value="#EFE8D8"/>
      <Setter Property="CaretBrush" Value="#D7BE75"/><Setter Property="SelectionBrush" Value="#D7BE75"/><Setter Property="BorderThickness" Value="0"/>
    </Style>
    <Style TargetType="ToolTip">
      <Setter Property="Background" Value="#14120E"/><Setter Property="Foreground" Value="#EFE8D8"/>
      <Setter Property="BorderBrush" Value="#3A3220"/><Setter Property="BorderThickness" Value="1"/>
      <Setter Property="Padding" Value="12,10"/><Setter Property="HasDropShadow" Value="False"/>
      <Setter Property="FontFamily" Value="Segoe UI"/>
    </Style>
    <Style TargetType="ProgressBar">
      <Setter Property="Background" Value="Transparent"/><Setter Property="Foreground" Value="#D7BE75"/>
      <Setter Property="BorderBrush" Value="#3A3220"/><Setter Property="BorderThickness" Value="1"/>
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
                      <Border x:Name="tb" Background="#3A3220" CornerRadius="4" Margin="1"/>
                      <ControlTemplate.Triggers>
                        <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="tb" Property="Background" Value="#D7BE75"/></Trigger>
                        <Trigger Property="IsDragging" Value="True"><Setter TargetName="tb" Property="Background" Value="#E6D28E"/></Trigger>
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
      <Grid Grid.Row="0" Margin="0,0,0,20">
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="Auto"/>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="Auto"/>
          <ColumnDefinition Width="100"/>
        </Grid.ColumnDefinitions>

        <ContentControl x:Name="BrandHost" Grid.Column="0" VerticalAlignment="Center"/>

        <Border x:Name="SearchBorder" Grid.Column="2" Width="190" Height="30" CornerRadius="8" BorderBrush="#3A3220" BorderThickness="1" VerticalAlignment="Center" Margin="0,0,16,0">
          <Grid>
            <TextBlock x:Name="SearchHint" Foreground="#6F685B" FontSize="11" FontFamily="Segoe UI" FontWeight="SemiBold" VerticalAlignment="Center" Margin="10,0,0,0" IsHitTestVisible="False"/>
            <TextBox x:Name="SearchBox" FontSize="12" FontFamily="Segoe UI" VerticalAlignment="Center" Margin="8,0,8,0"
                     Background="Transparent" Foreground="#EFE8D8" BorderThickness="0" CaretBrush="#D7BE75"/>
          </Grid>
        </Border>

        <StackPanel Grid.Column="3" Orientation="Vertical" HorizontalAlignment="Right" VerticalAlignment="Center">
          <TextBlock x:Name="LangToggle" Text="[ ES | EN ]" Background="Transparent" Foreground="#D7BE75" FontSize="11" FontFamily="Segoe UI" FontWeight="Bold" Cursor="Hand" HorizontalAlignment="Right" Margin="0,0,0,4"/>
          <TextBlock Text="v2.1" Foreground="#6F685B" FontSize="11" FontFamily="Segoe UI" FontWeight="SemiBold" HorizontalAlignment="Right"/>
        </StackPanel>
      </Grid>

      <!-- Main Layout -->
      <Grid Grid.Row="1">
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="215"/>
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

        <ProgressBar x:Name="Prog" Grid.Column="1" Grid.ColumnSpan="2" Grid.Row="1" Height="6" Margin="2,12,2,0" Minimum="0" Visibility="Collapsed"/>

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
      <Grid Grid.Row="2" Margin="0,12,0,0">
        <TextBlock x:Name="StatusPing" Foreground="#6F685B" FontSize="11" FontFamily="Segoe UI" FontWeight="SemiBold" VerticalAlignment="Center" HorizontalAlignment="Left"/>
        <TextBlock x:Name="StatusR" Foreground="#6F685B" FontSize="11" FontFamily="Segoe UI" FontWeight="SemiBold" VerticalAlignment="Center" HorizontalAlignment="Right"/>
      </Grid>
    </Grid>
  </Grid>
</Window>
"@
$win=[Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
Apply-DarkThemeToWindow $win

$win.Add_Closed({ $script:Async.Run=$false; [Environment]::Exit(0) })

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
$sideBd.Background=B $Palette.Fill1; $sideBd.BorderBrush=B $Palette.Divider; $sideBd.BorderThickness=1; $sideBd.CornerRadius=12; $sideBd.Padding='8'
$side = New-Object Windows.Controls.StackPanel; $side.Orientation='Vertical'; $side.VerticalAlignment='Stretch'
$sideBd.Child=$side
$navMap=@{}
$catOrder = @($tweaks | Group-Object Category | ForEach-Object { $_.Name })

function New-NavItem($key,$icon,$label){
    $b=New-Object Windows.Controls.Border; $b.Padding='10,8,10,8'; $b.Margin='0,0,0,2'; $b.Cursor='Hand'; $b.Background=B '#00000000'; $b.CornerRadius=8
    $dp=New-Object Windows.Controls.StackPanel; $dp.Orientation='Horizontal'
    $ix=New-Object Windows.Controls.TextBlock; $ix.Text=$icon; $ix.Foreground=B $Palette.TextFaint; $ix.FontSize=14; $ix.FontFamily=$script:IconFontFamily; $ix.FontWeight='SemiBold'; $ix.Width=24; $ix.Margin='0,0,8,0'; $ix.VerticalAlignment='Center'; $ix.TextAlignment='Center'
    $nm=New-Object Windows.Controls.TextBlock; $nm.Text=$label; $nm.Foreground=B $Palette.TextDim; $nm.FontSize=11.5; $nm.FontFamily='Segoe UI'; $nm.FontWeight='Bold'; $nm.VerticalAlignment='Center'; $nm.TextWrapping='NoWrap'
    [void]$dp.Children.Add($ix); [void]$dp.Children.Add($nm)
    $b.Child=$dp; $b.Tag=@{ Key=$key; Name=$nm; Index=$ix }
    $b.Add_MouseEnter({ if($script:ActiveCat -ne $args[0].Tag.Key){ $args[0].Background=(B $Palette.HoverCard) } })
    $b.Add_MouseLeave({ if($script:ActiveCat -ne $args[0].Tag.Key){ $args[0].Background=(B '#00000000') } })
    $b.Add_MouseLeftButtonUp({ Set-CategoryFilter $args[0].Tag.Key })
    return $b
}

function New-SubNavItem($key, $label){
    $b=New-Object Windows.Controls.Border; $b.Padding='28,6,8,6'; $b.Margin='0,0,0,1'; $b.Cursor='Hand'; $b.Background=B '#00000000'; $b.CornerRadius=6
    $dp=New-Object Windows.Controls.StackPanel; $dp.Orientation='Horizontal'
    $bullet=New-Object Windows.Controls.TextBlock; $bullet.Text="$([char]0x2022)"; $bullet.Foreground=B $Palette.TextFaint; $bullet.FontSize=11; $bullet.Width=14; $bullet.VerticalAlignment='Center'
    $nm=New-Object Windows.Controls.TextBlock; $nm.Text=$label; $nm.Foreground=B $Palette.TextDim; $nm.FontSize=10.5; $nm.FontFamily='Segoe UI'; $nm.FontWeight='SemiBold'; $nm.VerticalAlignment='Center'
    [void]$dp.Children.Add($bullet); [void]$dp.Children.Add($nm)
    $b.Child=$dp; $b.Tag=@{ Key=$key; Name=$nm; Bullet=$bullet }
    $b.Add_MouseEnter({ if($script:ActiveCat -ne $args[0].Tag.Key){ $args[0].Background=(B $Palette.HoverCard) } })
    $b.Add_MouseLeave({ if($script:ActiveCat -ne $args[0].Tag.Key){ $args[0].Background=(B '#00000000') } })
    $b.Add_MouseLeftButtonUp({ Set-CategoryFilter $args[0].Tag.Key })
    return $b
}

# 1. Centro de Control
$navMap['__home'] = New-NavItem '__home' "$([char]0xE80F)" (Get-Locale 'UI_NAV_CONTROL')
[void]$side.Children.Add($navMap['__home'])

# 2. Catálogo de Tweaks (Expandible)
$script:TunerSubmenu = New-Object Windows.Controls.StackPanel; $script:TunerSubmenu.Visibility = 'Collapsed'; $script:TunerSubmenu.Margin = '0,0,0,3'

$bTuner = New-Object Windows.Controls.Border; $bTuner.Padding='10,8,10,8'; $bTuner.Margin='0,0,0,1'; $bTuner.Cursor='Hand'; $bTuner.Background=B '#00000000'; $bTuner.CornerRadius=8
$tunerGrid = New-Object Windows.Controls.Grid
$tunerGrid.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{Width=[Windows.GridLength]::Auto}))
$tunerGrid.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{Width=[Windows.GridLength]::new(1, [Windows.GridUnitType]::Star)}))
$tunerGrid.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{Width=[Windows.GridLength]::Auto}))

$tunerIcon = New-Object Windows.Controls.TextBlock; $tunerIcon.Text="$([char]0xEC4A)"; $tunerIcon.Foreground=B $Palette.TextFaint; $tunerIcon.FontSize=14; $tunerIcon.FontFamily=$script:IconFontFamily; $tunerIcon.FontWeight='SemiBold'; $tunerIcon.Width=24; $tunerIcon.Margin='0,0,8,0'; $tunerIcon.VerticalAlignment='Center'; $tunerIcon.TextAlignment='Center'
[void]$tunerGrid.Children.Add($tunerIcon)

$tunerName = New-Object Windows.Controls.TextBlock; $tunerName.Text=(Get-Locale 'UI_NAV_TUNER'); $tunerName.Foreground=B $Palette.TextDim; $tunerName.FontSize=11.5; $tunerName.FontFamily='Segoe UI'; $tunerName.FontWeight='Bold'; $tunerName.VerticalAlignment='Center'
[Windows.Controls.Grid]::SetColumn($tunerName, 1); [void]$tunerGrid.Children.Add($tunerName)

$tunerArrow = New-Object Windows.Controls.TextBlock; $tunerArrow.Text="$([char]0x25B8)"; $tunerArrow.Foreground=B $Palette.TextFaint; $tunerArrow.FontSize=10; $tunerArrow.VerticalAlignment='Center'; $tunerArrow.Margin='0,0,4,0'
[Windows.Controls.Grid]::SetColumn($tunerArrow, 2); [void]$tunerGrid.Children.Add($tunerArrow)

$bTuner.Child = $tunerGrid
$bTuner.Tag = @{ Key = ''; Name = $tunerName; Index = $tunerIcon; Arrow = $tunerArrow; Submenu = $script:TunerSubmenu }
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
$navMap['__all'] = New-SubNavItem '' (Get-Locale 'UI_NAV_ALL_TWEAKS')
[void]$script:TunerSubmenu.Children.Add($navMap['__all'])

$navMap['__favorites'] = New-SubNavItem '__favorites' (Get-Locale 'UI_FAVORITES')
[void]$script:TunerSubmenu.Children.Add($navMap['__favorites'])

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
$navMap['Perfiles'] = New-NavItem 'Perfiles' "$([char]0xE7FC)" (Get-Locale 'UI_NAV_GAMES')
[void]$side.Children.Add($navMap['Perfiles'])

# 4. Doctor de Red
$navMap['__network'] = New-NavItem '__network' "$([char]0xE704)" (Get-Locale 'UI_NAV_NETWORK')
[void]$side.Children.Add($navMap['__network'])

# 5. Herramientas en Vivo
$navMap['__live'] = New-NavItem '__live' "$([char]0xE950)" (Get-Locale 'UI_NAV_LIVE')
[void]$side.Children.Add($navMap['__live'])

# 6. Mantenimiento
$navMap['__cleaner'] = New-NavItem '__cleaner' "$([char]0xE90F)" (Get-Locale 'UI_NAV_MAINT')
[void]$side.Children.Add($navMap['__cleaner'])

# 7. Historial
$navMap['__history'] = New-NavItem '__history' "$([char]0xE81C)" (Get-Locale 'UI_HISTORY_TITLE')
[void]$side.Children.Add($navMap['__history'])

$win.FindName('SideHost').Content=$sideBd

# ============================================================
#  LISTA: cards compactas en cuadrícula adaptativa de 2 columnas
# ============================================================
$listPanel=New-Panel
$scroll=New-Object Windows.Controls.ScrollViewer; $scroll.Margin='20,16,12,16'; $scroll.VerticalScrollBarVisibility='Auto'
$listSP=New-Object Windows.Controls.StackPanel; $scroll.Content=$listSP
[void]$listPanel.Children.Add($scroll)
# ListHost aloja paneles principales: Home, Tuner, Red, Mantenimiento
$homePanel=New-Panel
$homeScroll=New-Object Windows.Controls.ScrollViewer; $homeScroll.Margin='22,18,18,18'; $homeScroll.VerticalScrollBarVisibility='Auto'
$homeSP=New-Object Windows.Controls.StackPanel; $homeScroll.Content=$homeSP
[void]$homePanel.Children.Add($homeScroll)

$homeTitle=New-Object Windows.Controls.TextBlock; $homeTitle.Text=(Get-Locale 'UI_HOME_TITLE'); $homeTitle.Foreground=B $Palette.Text; $homeTitle.FontSize=26; $homeTitle.FontWeight='SemiBold'; $homeTitle.Margin='0,0,0,4'
$homeSub=New-Object Windows.Controls.TextBlock; $homeSub.Text=(Get-Locale 'UI_HOME_SUBTITLE'); $homeSub.Foreground=B $Palette.TextDim; $homeSub.FontSize=12; $homeSub.Margin='0,0,0,18'
[void]$homeSP.Children.Add($homeTitle); [void]$homeSP.Children.Add($homeSub)

$dashWrap=New-Object Windows.Controls.WrapPanel
[void]$homeSP.Children.Add($dashWrap)
function New-DashCard([string]$Icon,[string]$Title,[string]$Value){
    $bd=New-Object Windows.Controls.Border; $bd.Width=250; $bd.MinHeight=128; $bd.Margin='0,0,12,12'; $bd.Padding='16'; $bd.CornerRadius=12
    $bd.Background=B $Palette.Card; $bd.BorderBrush=B $Palette.Divider; $bd.BorderThickness=1
    $sp=New-Object Windows.Controls.StackPanel
    $top=New-Object Windows.Controls.StackPanel; $top.Orientation='Horizontal'
    $ic=New-Object Windows.Controls.TextBlock; $ic.Text=$Icon; $ic.FontFamily=$script:IconFontFamily; $ic.FontSize=18; $ic.Foreground=B $Palette.Accent; $ic.Width=30
    $tt=New-Object Windows.Controls.TextBlock; $tt.Text=$Title; $tt.FontSize=11; $tt.FontWeight='Bold'; $tt.Foreground=B $Palette.TextDim; $tt.VerticalAlignment='Center'
    [void]$top.Children.Add($ic); [void]$top.Children.Add($tt)
    $val=New-Object Windows.Controls.TextBlock; $val.Text=$Value; $val.FontSize=18; $val.FontWeight='SemiBold'; $val.Foreground=B $Palette.Text; $val.TextWrapping='Wrap'; $val.Margin='0,12,0,0'
    $sub=New-Object Windows.Controls.TextBlock; $sub.Text=''; $sub.FontSize=10.5; $sub.Foreground=B $Palette.TextDim; $sub.TextWrapping='Wrap'; $sub.Margin='0,7,0,0'
    [void]$sp.Children.Add($top); [void]$sp.Children.Add($val); [void]$sp.Children.Add($sub)
    $bd.Child=$sp; [void]$dashWrap.Children.Add($bd)
    return @{ Value=$val; Sub=$sub }
}
$script:HomeHealth=New-DashCard "$([char]0xE9D9)" (Get-Locale 'UI_HOME_HEALTH') ''
$script:HomeSelection=New-DashCard "$([char]0xE8CB)" (Get-Locale 'UI_HOME_SELECTION') ''
$script:HomeDevice=New-DashCard "$([char]0xE7F8)" (Get-Locale 'UI_HOME_DETAIL_HARDWARE') ''
$script:HomeLast=New-DashCard "$([char]0xE81C)" (Get-Locale 'UI_HOME_LAST') ''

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

$presetGrid = New-Object Windows.Controls.WrapPanel
[void]$homeSP.Children.Add($presetGrid)

function New-HeroPresetCard([string]$Icon, [string]$Badge, [string]$Title, [string]$Subtitle, [string]$Description, [string]$File, [string]$AccentColor=$Palette.Accent){
    $bd = New-Object Windows.Controls.Border
    $bd.Width = 250; $bd.MinHeight = 190; $bd.Margin = '0,0,12,12'; $bd.Padding = '14'; $bd.CornerRadius = 10
    $bd.Background = B $Palette.Card; $bd.BorderBrush = B $Palette.Divider; $bd.BorderThickness = 1
    
    $sp = New-Object Windows.Controls.StackPanel
    
    $top = New-Object Windows.Controls.Grid
    $top.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{Width=[Windows.GridLength]::Auto}))
    $top.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{Width=[Windows.GridLength]::new(1, [Windows.GridUnitType]::Star)}))
    
    $ic = New-Object Windows.Controls.TextBlock; $ic.Text = $Icon; $ic.FontSize = 18; $ic.Foreground = B $AccentColor; $ic.FontFamily = $script:IconFontFamily
    [void]$top.Children.Add($ic)
    
    $badgeBd = New-Object Windows.Controls.Border; $badgeBd.CornerRadius = 3; $badgeBd.Padding = '6,2,6,2'; $badgeBd.BorderThickness = 1
    $badgeBd.BorderBrush = B $AccentColor; $badgeBd.HorizontalAlignment = 'Right'
    $badgeTx = New-Object Windows.Controls.TextBlock; $badgeTx.Text = $Badge; $badgeTx.FontSize = 8.5; $badgeTx.FontWeight = 'Bold'; $badgeTx.Foreground = B $AccentColor
    $badgeBd.Child = $badgeTx
    [Windows.Controls.Grid]::SetColumn($badgeBd, 1); [void]$top.Children.Add($badgeBd)
    
    [void]$sp.Children.Add($top)
    
    $tTx = New-Object Windows.Controls.TextBlock; $tTx.Text = $Title; $tTx.FontSize = 14; $tTx.FontWeight = 'Bold'; $tTx.Foreground = B $Palette.Text; $tTx.Margin = '0,8,0,2'
    $sTx = New-Object Windows.Controls.TextBlock; $sTx.Text = $Subtitle; $sTx.FontSize = 9.5; $sTx.Foreground = B $Palette.TextFaint; $sTx.Margin = '0,0,0,6'
    $dTx = New-Object Windows.Controls.TextBlock; $dTx.Text = $Description; $dTx.FontSize = 10.5; $dTx.Foreground = B $Palette.TextDim; $dTx.TextWrapping = 'Wrap'; $dTx.Height = 44
    [void]$sp.Children.Add($tTx); [void]$sp.Children.Add($sTx); [void]$sp.Children.Add($dTx)
    
    $btn = New-ChButton -Text (Get-Locale 'UI_HERO_BTN_APPLY_PRESET') -W 220 -H 28 -FS 10 -Primary
    $btn.Margin = '0,10,0,0'
    $btn.Add_MouseLeftButtonUp({
        Import-Preset $File $Title
        Set-CategoryFilter ''
    })
    [void]$sp.Children.Add($btn)
    
    $bd.Child = $sp
    $bd.Add_MouseEnter({ $args[0].Background = (B $Palette.HoverCard) })
    $bd.Add_MouseLeave({ $args[0].Background = (B $Palette.Card) })
    [void]$presetGrid.Children.Add($bd)
}

New-HeroPresetCard "$([char]0xEC4A)" 'FPS MÁXIMO' (Get-Locale 'UI_HERO_PRESET_COMP_TITLE') 'gaming_competitivo.json' (Get-Locale 'UI_HERO_PRESET_COMP_DESC') 'gaming_competitivo.json' $Palette.Accent
New-HeroPresetCard "$([char]0xE774)" 'DIARIO & ESTABLE' (Get-Locale 'UI_HERO_PRESET_SAFE_TITLE') 'uso_general.json' (Get-Locale 'UI_HERO_PRESET_SAFE_DESC') 'uso_general.json' '#C5A059'
New-HeroPresetCard "$([char]0xE767)" 'OBS & AUDIO' (Get-Locale 'UI_HERO_PRESET_STREAM_TITLE') 'streaming.json' (Get-Locale 'UI_HERO_PRESET_STREAM_DESC') 'streaming.json' '#D99B43'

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
$script:DriftCount=0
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
        $cardBrush=B $Palette.Divider
        $card=New-Object Windows.Controls.Border
        $card.Background=B $Palette.Card; $card.BorderBrush=$cardBrush; $card.BorderThickness=1
        $card.CornerRadius=8; $card.Margin='0,0,10,10'; $card.Padding='14,10,14,10'; $card.MinHeight=56
        $card.Width=$script:CardWidth
        $card.Tag=$t
        $card.Add_MouseEnter({ $args[0].Background=(B $Palette.HoverCard); Show-TweakDetail $args[0].Tag })
        $card.Add_MouseLeave({ $args[0].Background=(B $Palette.Card) })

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
        $nameTx.FontFamily='Segoe UI'; $nameTx.TextWrapping='Wrap'; $nameTx.MaxHeight=38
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
        [void]$info.Children.Add($badgeRow)
        $info.Tag=$t
        $info.Cursor='Arrow'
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
        $cb.IsChecked = ($journalIds.ContainsKey($t.Id)) -or ([bool]$t.Default -and $t.Risk -notin @('High','Danger'))
        $cb.Tag=@{ Id=$t.Id; Brush=$cardBrush }
        $cb.Add_Click({
            $tg=$args[0].Tag
            $ca=New-Object Windows.Media.Animation.ColorAnimation
            $ca.From=[Windows.Media.ColorConverter]::ConvertFromString($Palette.Accent)
            $ca.To=[Windows.Media.ColorConverter]::ConvertFromString($Palette.Card)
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
$scroll.Add_SizeChanged({
    $w=$args[0].ActualWidth - 26
    if($w -lt 1){ return }
    $cw = if($w -lt 760){ [math]::Max(320,$w) } else { [math]::Floor($w/2)-12 }
    foreach($c in $script:AllCards){ $c.Width=$cw }
})

# ============================================================
#  FILTRO (categoría + búsqueda) con fade-in
# ============================================================
$script:ActiveCat=''
$script:SearchText=''
$doFilter={
    $q = $script:SearchText.ToLower().Trim()
    foreach($cat in $headerMap.Keys){
        $catOk = ($script:ActiveCat -eq '') -or 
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
            $ok = $catOk -and $favOk -and (($q -eq '') -or $rowMap[$id].Text.Contains($q))
            $rowMap[$id].Row.Visibility=if($ok){'Visible'}else{'Collapsed'}
            if($ok){ $any=$true }
        }
        $headerMap[$cat].El.Visibility=if($any){'Visible'}else{'Collapsed'}
    }
}
function Get-ActionLabel([string]$Action){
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
function Add-HomeStatusRow($Parent,[string]$Label,[string]$Value){
    $sp=New-Object Windows.Controls.StackPanel; $sp.Margin='0,0,0,5'
    $l=New-Object Windows.Controls.TextBlock
    $l.Text=$Label; $l.Foreground=B $Palette.TextFaint; $l.FontSize=9.2; $l.FontWeight='Bold'; $l.FontFamily='Segoe UI'
    $v=New-Object Windows.Controls.TextBlock
    $v.Text=$Value; $v.Foreground=B $Palette.Text; $v.FontSize=11.2; $v.FontWeight='SemiBold'; $v.FontFamily='Segoe UI'; $v.TextWrapping='Wrap'; $v.Margin='0,2,0,0'
    [void]$sp.Children.Add($l); [void]$sp.Children.Add($v); [void]$Parent.Children.Add($sp)
}
function Add-InspectorSection($Parent,[string]$Title){
    $tx=New-Object Windows.Controls.TextBlock
    $tx.Text=$Title; $tx.Foreground=B $Palette.Accent; $tx.FontSize=10; $tx.FontWeight='Bold'; $tx.FontFamily='Segoe UI'; $tx.Margin='0,8,0,5'
    [void]$Parent.Children.Add($tx)
}
function Get-DisplayOrUnknown($Value){
    if($null -eq $Value){ return (Get-Locale 'UI_HOME_DETAIL_UNKNOWN') }
    $s=($Value -join ', ').Trim()
    if([string]::IsNullOrWhiteSpace($s)){ return (Get-Locale 'UI_HOME_DETAIL_UNKNOWN') }
    return $s
}
function Test-PendingRestart {
    try {
        if(Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending'){ return $true }
        if(Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired'){ return $true }
        $v=Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -Name 'PendingFileRenameOperations' -ErrorAction SilentlyContinue
        return ($null -ne $v.PendingFileRenameOperations)
    } catch { return $false }
}
function Show-HomeDetail {
    $state = if($script:DriftCount -gt 0){ "$(Get-Locale 'UI_STATUS_DRIFT') $($script:DriftCount)" } else { (Get-Locale 'UI_STATUS_HEALTH_OK') }
    $type = if($hw.IsLaptop){(Get-Locale 'UI_STATUS_LAPTOP')}else{(Get-Locale 'UI_STATUS_DESKTOP')}
    $cpu = Get-DisplayOrUnknown $hw.CPU
    $gpu = Get-DisplayOrUnknown $hw.GPUs
    $ram = if($hw.RamGB){ "$($hw.RamGB) GB" } else { (Get-Locale 'UI_HOME_DETAIL_UNKNOWN') }
    $revertAvailable = if($script:JournalCount -gt 0){ (Get-Locale 'UI_HOME_DETAIL_YES') } else { (Get-Locale 'UI_HOME_DETAIL_NO') }
    $pendingReboot = if(Test-PendingRestart){ (Get-Locale 'UI_HOME_DETAIL_YES') } else { (Get-Locale 'UI_HOME_DETAIL_NO') }
    $external = if($script:DriftCount -gt 0){ "$($script:DriftCount) $(Get-Locale 'UI_STATUS_CHANGES')" } else { (Get-Locale 'UI_HOME_DETAIL_NONE') }
    $rec = if($script:DriftCount -gt 0){ (Get-Locale 'UI_HOME_DETAIL_REC_DRIFT') } elseif($hw.IsLaptop){ (Get-Locale 'UI_HOME_DETAIL_REC_LAPTOP') } else { (Get-Locale 'UI_HOME_DETAIL_REC_OK') }

    $bd=New-Object Windows.Controls.Border
    $bd.Background=B $Palette.Panel; $bd.BorderBrush=B $Palette.Divider; $bd.BorderThickness=1
    $bd.CornerRadius=8; $bd.Padding='14,14,14,14'; $bd.VerticalAlignment='Top'
    $sp=New-Object Windows.Controls.StackPanel
    $ti=New-Object Windows.Controls.TextBlock
    $ti.Text=(Get-Locale 'UI_HOME_DETAIL_TITLE'); $ti.Foreground=B $Palette.Accent; $ti.FontSize=12.5; $ti.FontWeight='SemiBold'; $ti.TextWrapping='Wrap'
    [void]$sp.Children.Add($ti)
    $su=New-Object Windows.Controls.TextBlock
    $su.Text='Inspector tecnico y contextual.'; $su.Foreground=B $Palette.TextFaint; $su.FontSize=9.5; $su.TextWrapping='Wrap'; $su.Margin='0,2,0,2'
    [void]$sp.Children.Add($su)
    Add-InspectorSection $sp (Get-Locale 'UI_HOME_DETAIL_HARDWARE')
    Add-HomeStatusRow $sp (Get-Locale 'UI_HOME_DETAIL_DEVICE') $type
    Add-HomeStatusRow $sp (Get-Locale 'UI_HOME_DETAIL_CPU') $cpu
    Add-HomeStatusRow $sp (Get-Locale 'UI_HOME_DETAIL_GPU') $gpu
    Add-HomeStatusRow $sp (Get-Locale 'UI_HOME_DETAIL_RAM') $ram
    Add-InspectorSection $sp (Get-Locale 'UI_HOME_DETAIL_PROTECTION')
    Add-HomeStatusRow $sp (Get-Locale 'UI_HOME_DETAIL_REVERT_AVAILABLE') $revertAvailable
    Add-HomeStatusRow $sp (Get-Locale 'UI_HOME_DETAIL_PROTECTED_RECORDS') "$($script:JournalCount)"
    Add-HomeStatusRow $sp (Get-Locale 'UI_HOME_DETAIL_REVIEW') (Get-Locale 'UI_HOME_DETAIL_REVIEW_NOW')
    Add-InspectorSection $sp (Get-Locale 'UI_HOME_DETAIL_SYSTEM_BLOCK')
    Add-HomeStatusRow $sp (Get-Locale 'UI_HOME_DETAIL_REBOOT') $pendingReboot
    Add-HomeStatusRow $sp (Get-Locale 'UI_HOME_DETAIL_EXTERNAL') $external
    Add-HomeStatusRow $sp (Get-Locale 'UI_HOME_DETAIL_STATE') $state
    Add-InspectorSection $sp (Get-Locale 'UI_HOME_DETAIL_RECOMMENDATION')
    Add-HomeStatusRow $sp '' $rec
    $bd.Child=$sp
    $scroll=New-Object Windows.Controls.ScrollViewer
    $scroll.VerticalScrollBarVisibility='Auto'; $scroll.HorizontalScrollBarVisibility='Disabled'
    $scroll.Content=$bd
    $win.FindName('DetailHost').Content=$scroll
}
function Update-HomeDashboard {
    if(-not $script:HomeHealth){ return }
    $sel=@($checkboxes.GetEnumerator() | Where-Object { $_.Value.IsChecked }).Count
    $script:HomeHealth.Value.Text=if($script:DriftCount -gt 0){ (Get-Locale 'UI_HOME_HEALTH_DRIFT_VALUE') } else { (Get-Locale 'UI_HOME_HEALTH_OK_VALUE') }
    $script:HomeHealth.Sub.Text=if($script:DriftCount -gt 0){ (Get-Locale 'UI_HOME_HEALTH_DRIFT_SUB') } else { (Get-Locale 'UI_HOME_HEALTH_OK_SUB') }
    $script:HomeSelection.Value.Text=$script:ActiveProfileLabel
    $script:HomeSelection.Sub.Text=((Get-Locale 'UI_HOME_SELECTION_VALUE') -f $sel)
    if($script:HomeDevice){
        $type = if($hw.IsLaptop){(Get-Locale 'UI_STATUS_LAPTOP')}else{(Get-Locale 'UI_STATUS_DESKTOP')}
        $script:HomeDevice.Value.Text=$type
        $script:HomeDevice.Sub.Text="$($hw.CPU) | $($hw.RamGB) GB RAM"
    }

    $last=@(Get-HistoryEntries 1)
    if($last.Count -gt 0){
        $time = ([datetime]$last[-1].Timestamp).ToString("HH:mm")
        $act = Get-ActionLabel $last[-1].Action
        $script:HomeLast.Value.Text=$act
        $script:HomeLast.Sub.Text=$time
    } else {
        $script:HomeLast.Value.Text=(Get-Locale 'UI_HOME_LAST_EMPTY')
        $script:HomeLast.Sub.Text=''
    }
    if($script:ActiveCat -eq '__home'){ Show-HomeDetail }
}
function Set-CategoryFilter($key){
    if($key -eq '__history'){
        Show-HistoryWindow
        return
    }
    $script:ActiveCat=$key
    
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
            if($b.Tag.Index){ $b.Tag.Index.Foreground=(B $Palette.Accent) }
            if($b.Tag.Bullet){ $b.Tag.Bullet.Foreground=(B $Palette.Accent) }
        } else { 
            $b.Background=(B '#00000000')
            if($b.Tag.Name){ $b.Tag.Name.Foreground=(B $Palette.TextDim) }
            if($b.Tag.Index){ $b.Tag.Index.Foreground=(B $Palette.TextFaint) }
            if($b.Tag.Bullet){ $b.Tag.Bullet.Foreground=(B $Palette.TextFaint) }
        }
    }
    
    $detailCol = $win.FindName('DetailCol')
    $detailHost = $win.FindName('DetailHost')
    
    if($key -eq '__home'){
        $homePanel.Visibility='Visible'; $listPanel.Visibility='Collapsed'; $cleanerPanel.Visibility='Collapsed'; $networkPanel.Visibility='Collapsed'; $livePanel.Visibility='Collapsed'
        if($detailCol){ $detailCol.Width = [Windows.GridLength]::new(0) }
        if($detailHost){ $detailHost.Visibility = 'Collapsed' }
        Update-HomeDashboard
        Show-HomeDetail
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
        if($detailHost){ $detailHost.Visibility = 'Visible' }
        & $doFilter
    }
    $fade=New-Object Windows.Media.Animation.DoubleAnimation(0.2,1,(New-Object Windows.Duration([TimeSpan]::FromMilliseconds(240))))
    $hostGrid.BeginAnimation([Windows.UIElement]::OpacityProperty,$fade)
}
$script:InitialCat = if($env:ISOMETRIA_INITIAL_CAT){ $env:ISOMETRIA_INITIAL_CAT } else { '__home' }
Set-CategoryFilter $script:InitialCat
function Get-SelectedIds { $checkboxes.GetEnumerator() | Where-Object { $_.Value.IsChecked } | ForEach-Object { $_.Key } }

# ============================================================
#  BUSCADOR
# ============================================================
$SearchBox=$win.FindName('SearchBox'); $SearchHint=$win.FindName('SearchHint'); $SearchBorder=$win.FindName('SearchBorder')
$SearchHint.Text=Get-Locale 'UI_SEARCH'
$SearchBox.Add_GotFocus({ $SearchBorder.BorderBrush=(B $Palette.Accent) })
$SearchBox.Add_LostFocus({ $SearchBorder.BorderBrush=(B $Palette.Divider) })
$SearchBox.Add_TextChanged({
    $script:SearchText=$SearchBox.Text
    $SearchHint.Visibility=if($SearchBox.Text){'Collapsed'}else{'Visible'}
    if($script:ActiveCat -eq '__cleaner'){ Set-CategoryFilter '' } else { & $doFilter }
})

# ============================================================
#  CONSOLA (colapsable, cerrada por defecto)
# ============================================================
$ConsoleWrap=$win.FindName('ConsoleWrap')
$consolePanel=New-Panel -C 8
$consolePanel.Margin='0,10,0,0'
$ConsoleBox=New-Object Windows.Controls.TextBox; $ConsoleBox.Margin='14,10,10,10'; $ConsoleBox.IsReadOnly=$true; $ConsoleBox.FontFamily='Segoe UI'; $ConsoleBox.FontSize=11; $ConsoleBox.FontWeight='SemiBold'
$ConsoleBox.Foreground=B $Palette.Accent; $ConsoleBox.VerticalScrollBarVisibility='Auto'; $ConsoleBox.TextWrapping='NoWrap'
[void]$consolePanel.Children.Add($ConsoleBox); $win.FindName('ConsoleHost').Content=$consolePanel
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
$script:ConsoleBtnText=$bConsole.Children[1]
$bConsole.Add_MouseLeftButtonUp({ Set-ConsoleOpen (-not $script:ConsoleOpen) })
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
    $mine=@(Get-Journal | Where-Object { $_.TweakId -eq $t.Id })
    $bd=New-Object Windows.Controls.Border; $bd.Background=B $Palette.Panel; $bd.BorderBrush=B $Palette.Divider; $bd.BorderThickness=1
    $bd.CornerRadius=8; $bd.Padding='16,16,16,16'; $bd.VerticalAlignment='Top'
    $sp=New-Object Windows.Controls.StackPanel
    $ti=New-Object Windows.Controls.TextBlock; $ti.Text=(Get-TweakName $t); $ti.Foreground=B $Palette.Accent; $ti.FontSize=12.5; $ti.FontWeight='SemiBold'; $ti.TextWrapping='Wrap'
    [void]$sp.Children.Add($ti)
    $su=New-Object Windows.Controls.TextBlock; $su.Text=(Get-Locale 'UI_GUIDE_TITLE'); $su.Foreground=B $Palette.TextFaint; $su.FontSize=10; $su.Margin='0,2,0,8'
    [void]$sp.Children.Add($su)
    $guide=New-Object Windows.Controls.TextBlock
    $guide.Text=(Get-TweakGuideText $t)
    $guide.Foreground=B $Palette.Text; $guide.FontSize=11; $guide.TextWrapping='Wrap'; $guide.Margin='0,0,0,10'
    [void]$sp.Children.Add($guide)
    if($mine.Count -gt 0){
        $sep=New-Object Windows.Controls.TextBlock; $sep.Text=(Get-Locale 'UI_BA_TITLE'); $sep.Foreground=B $Palette.Accent; $sep.FontSize=10.5; $sep.FontWeight='SemiBold'; $sep.Margin='0,4,0,4'
        [void]$sp.Children.Add($sep)
        foreach($e in ($mine | Select-Object -First 10)){
            switch($e.Kind){
                'reg' {
                    $p1=New-Object Windows.Controls.TextBlock; $p1.Text="$($e.Path)\$($e.Name)"; $p1.Foreground=B $Palette.TextFaint; $p1.FontSize=9.5; $p1.TextWrapping='Wrap'; $p1.Margin='0,4,0,1'
                    [void]$sp.Children.Add($p1)
                    $cur=Format-BAValue (Get-RegValue $e.Path $e.Name)
                    $old=Format-BAValue $e.OldValue ([bool]$e.Existed)
                    $p2=New-Object Windows.Controls.TextBlock; $p2.Text="$(Get-Locale 'UI_BA_ORIG'): $old   ->   $(Get-Locale 'UI_BA_NOW'): $cur"
                    $p2.Foreground=B $Palette.Text; $p2.FontSize=11; $p2.TextWrapping='Wrap'
                    [void]$sp.Children.Add($p2)
                }
                'service' {
                    $now=(Get-Service -Name $e.Name -ErrorAction SilentlyContinue).StartType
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
    $win.FindName('DetailHost').Content=$bd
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

$bCleanAll.Add_MouseLeftButtonUp({
    $allOn = -not ($cleanerChecks.Values | Where-Object { -not $_.IsChecked })
    foreach($cb in $cleanerChecks.Values){ $cb.IsChecked = -not $allOn }
})
$bCleanAnalyze.Add_MouseLeftButtonUp({
    $items=@(Get-SelectedCleanerItems); if($items.Count -eq 0){ Write-Console (Get-Locale 'UI_LOG_NO_SEL'); return }
    $sw=[Diagnostics.Stopwatch]::StartNew()
    Write-Console (Get-Locale 'UI_CLEAN_ANALYZING'); Flush-UI
    $bytes=Get-CleanerAnalysis $items
    $sw.Stop()
    $cleanSize.Text=(Get-Locale 'UI_CLEAN_SIZE') + (Format-Bytes $bytes)
    Write-Console ((Get-Locale 'UI_CLEAN_SIZE') + (Format-Bytes $bytes))
    Add-HistoryEntry 'cleaner-analyze' 'OK' "$($items -join ', ') | $(Format-Bytes $bytes)" ([int]$sw.ElapsedMilliseconds)
})
$bCleanRun.Add_MouseLeftButtonUp({
    $items=@(Get-SelectedCleanerItems); if($items.Count -eq 0){ Write-Console (Get-Locale 'UI_LOG_NO_SEL'); return }
    $sw=[Diagnostics.Stopwatch]::StartNew()
    Write-Console (Get-Locale 'UI_CLEAN_RUNNING'); Flush-UI
    try {
        Invoke-Cleaner $items | Out-Null
        $sw.Stop()
        Add-HistoryEntry 'cleaner-run' 'OK' ($items -join ', ') ([int]$sw.ElapsedMilliseconds)
    } catch {
        $sw.Stop()
        Add-HistoryEntry 'cleaner-run' 'ERROR' $_.Exception.Message ([int]$sw.ElapsedMilliseconds)
        throw
    }
    $cleanSize.Text=''
    Write-Console (Get-Locale 'UI_CLEAN_DONE')
    Write-Log "Cleaner ejecutado: $($items -join ', ')" 'OK'
})

# --- MANTENIMIENTO DE LA PROPIA APP (logs y backups > 30 dias) ---
[void]$cleanSP.Children.Add((New-SectionHeader '02' (Get-Locale 'UI_MAINT')))
$maintDesc=New-Object Windows.Controls.TextBlock; $maintDesc.Text=(Get-Locale 'UI_MAINT_DESC'); $maintDesc.Foreground=B $Palette.TextDim; $maintDesc.FontSize=11.5; $maintDesc.TextWrapping='Wrap'; $maintDesc.Margin='0,0,0,10'
[void]$cleanSP.Children.Add($maintDesc)
$maintBar=New-Object Windows.Controls.WrapPanel
$bMaint=New-ChButton -Text (Get-Locale 'UI_MAINT_RUN') -W 150
[void]$maintBar.Children.Add($bMaint)
[void]$cleanSP.Children.Add($maintBar)
$bMaint.Add_MouseLeftButtonUp({
    $r=Invoke-AppMaintenance -Days 30
    Write-Console ((Get-Locale 'UI_MAINT_DONE') -f $r.Items,(Format-Bytes $r.Bytes))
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

$ramBarBg = New-Object Windows.Controls.Border; $ramBarBg.Background = B '#1A1813'; $ramBarBg.Height = 8; $ramBarBg.CornerRadius = 4; $ramBarBg.HorizontalAlignment = 'Stretch'
$ramBarFill = New-Object Windows.Controls.Border; $ramBarFill.Background = B $Palette.Accent; $ramBarFill.Height = 8; $ramBarFill.CornerRadius = 4; $ramBarFill.HorizontalAlignment = 'Left'
$ramBarFill.Width = [math]::Max(10, [math]::Min(500, [int]($ramStats.PctUsed * 5)))
$ramBarBg.Child = $ramBarFill
[void]$ramSP.Children.Add($ramBarBg)

# Auto-Purge Controls
$ramAutoRow = New-Object Windows.Controls.WrapPanel; $ramAutoRow.Margin = '0,14,0,0'
$cbAutoRam = New-Object Windows.Controls.CheckBox; Use-CheckStyle $cbAutoRam
$cbAutoRam.Content = (Get-Locale 'UI_RAM_AUTO_LABEL')
$cbAutoRam.VerticalAlignment = 'Center'
$cbAutoRam.IsChecked = $true

$ramLastPurgeText = New-Object Windows.Controls.TextBlock
$ramLastPurgeText.Text = ((Get-Locale 'UI_RAM_LAST_PURGE') -f (Get-Date -Format 'HH:mm'), 0)
$ramLastPurgeText.Foreground = B $Palette.TextDim; $ramLastPurgeText.FontSize = 11; $ramLastPurgeText.VerticalAlignment = 'Center'; $ramLastPurgeText.Margin = '24,0,0,0'

[void]$ramAutoRow.Children.Add($cbAutoRam); [void]$ramAutoRow.Children.Add($ramLastPurgeText)
[void]$ramSP.Children.Add($ramAutoRow)

$ramCard.Child = $ramSP
[void]$liveSP.Children.Add($ramCard)

function Update-RamLiveUI {
    $st = Get-RamStats
    $ramLiveText.Text = ((Get-Locale 'UI_RAM_LIVE_STATS') -f $st.UsedGB, $st.TotalGB, $st.PctUsed)
    $ramBarFill.Width = [math]::Max(10, [math]::Min(500, [int]($st.PctUsed * 5)))
    if($st.PctUsed -gt 85){ $ramBarFill.Background = B '#E57373' }
    elseif($st.PctUsed -gt 70){ $ramBarFill.Background = B '#FFB74D' }
    else { $ramBarFill.Background = B $Palette.Accent }
}

$bPurgeRam.Add_MouseLeftButtonUp({
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $res = Clear-StandbyMemory
    $sw.Stop()
    Update-RamLiveUI
    $ramLastPurgeText.Text = ((Get-Locale 'UI_RAM_LAST_PURGE') -f (Get-Date -Format 'HH:mm:ss'), $res.FreedMB)
    $msg = ((Get-Locale 'UI_RAM_FREED_MSG') -f $res.FreedMB, $res.FreeGB)
    Write-Console $msg
    Add-HistoryEntry 'ram-purge' 'OK' "Freed: $($res.FreedMB) MB | Free RAM: $($res.FreeGB) GB" ([int]$sw.ElapsedMilliseconds)
    Show-ThemedMessage 'ISOMETRY Live Boost' $msg "$([char]0xE7FC)"
})

# Background Dispatcher Timer (every 5 seconds) for Live RAM stats and Auto-Purge (30 min)
$script:LastAutoPurgeTime = [DateTime]::Now
$script:LiveTimer = New-Object Windows.Threading.DispatcherTimer
$script:LiveTimer.Interval = [TimeSpan]::FromSeconds(5)
$script:LiveTimer.Add_Tick({
    Update-RamLiveUI
    if($cbAutoRam.IsChecked -and ([DateTime]::Now - $script:LastAutoPurgeTime).TotalMinutes -ge 30){
        $script:LastAutoPurgeTime = [DateTime]::Now
        $res = Clear-StandbyMemory
        Update-RamLiveUI
        $ramLastPurgeText.Text = ((Get-Locale 'UI_RAM_LAST_PURGE') -f (Get-Date -Format 'HH:mm:ss'), $res.FreedMB)
        Write-Console ((Get-Locale 'UI_RAM_FREED_MSG') -f $res.FreedMB, $res.FreeGB)
        Add-HistoryEntry 'ram-auto-purge' 'OK' "Freed: $($res.FreedMB) MB | Free RAM: $($res.FreeGB) GB" 0
    }
})
$script:LiveTimer.Start()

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

$bTestTimer.Add_MouseLeftButtonUp({
    $timerTestResult.Text = 'Midiendo...'
    Flush-UI
    $ms = Test-TimerPrecision
    $timerTestResult.Text = ((Get-Locale 'UI_TIMER_TEST_RESULT') -f $ms)
    Write-Console "Timer precision: $ms ms"
})

# ============================================================
#  DOCTOR DE RED & DIAGNÓSTICO ($networkPanel)
# ============================================================
$netScroll=New-Object Windows.Controls.ScrollViewer; $netScroll.Margin='20,16,12,16'; $netScroll.VerticalScrollBarVisibility='Auto'
$netSP=New-Object Windows.Controls.StackPanel; $netScroll.Content=$netSP
[void]$networkPanel.Children.Add($netScroll)

# --- 1-CLICK TOTAL NETWORK RESCUE CARD ---
[void]$netSP.Children.Add((New-SectionHeader '01' (Get-Locale 'UI_NET_RESCUE_TITLE')))
$rescueCard = New-Object Windows.Controls.Border
$rescueCard.Background = B '#14120D'; $rescueCard.BorderBrush = B $Palette.Accent; $rescueCard.BorderThickness = 1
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
$bRescue.Add_MouseLeftButtonUp({
    Write-Console (Get-Locale 'UI_NET_RESCUE_RUNNING')
    Flush-UI
    $rescueTweaks = @('net-ncsi-repair', 'net-mtu-1420', 'net-ntp-sync', 'net-root-ca-update')
    $okCount=0; $failCount=0
    foreach($tid in $rescueTweaks){
        $twk = $tweaks | Where-Object Id -eq $tid
        if($twk){
            # Cada ajuste del rescue es su propia transaccion: si falla a
            # mitad, se compensan solo los cambios de esa llamada.
            $res = Invoke-TweakTransaction -TweakId $tid -Apply $twk.Apply -ApplyArgs @($tid)
            if($res.Ok){ $okCount++ } else { $failCount++; Write-Console "  [ERR] ${tid}: $($res.Error)" }
        }
    }
    # Reseteo de red no reversible: queda registrado como tal en el journal.
    try { Invoke-TweakCmd -TweakId 'util-network-rescue' -Action 'net.winsock-reset' -ApplyParams @{} -NoRevert }
    catch { $failCount++; Write-Console "  [ERR] winsock reset: $($_.Exception.Message)" }
    Add-HistoryEntry 'network-rescue' $(if($failCount -eq 0){'OK'}else{'WARN'}) "ok $okCount | fail $failCount"
    Write-Console (Get-Locale 'UI_NET_RESCUE_DONE')
    Update-Status -RefreshJournal
    Show-ThemedMessage 'ISOMETRY Network Doctor' (Get-Locale 'UI_NET_RESCUE_DONE') "$([char]0xE704)" ($failCount -gt 0)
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
$bDnsTest.Add_MouseLeftButtonUp({
    if($script:DnsBusy){ return }
    $script:DnsBusy=$true
    $dnsRows.Children.Clear()
    $dnsStatus.Text=(Get-Locale 'UI_DNS_TESTING')
    Write-Console (Get-Locale 'UI_DNS_TESTING')
    Start-BackgroundTask $script:DnsBenchmarkScript $script:Async
})
$bDnsApply.Add_MouseLeftButtonUp({
    if(-not $script:DnsFastest){ Write-Console (Get-Locale 'UI_DNS_NORES'); return }
    $f=$script:DnsFastest
    if(-not $f.IP){ Write-Console (Get-Locale 'UI_DNS_CURRENT_NOOP'); return }
    $sw=[Diagnostics.Stopwatch]::StartNew()
    try {
        $map=Get-DnsRevertMap
        if($map.Count -eq 0){ throw 'No hay adaptadores activos' }
        $dnsApply={
            param($servers, $revert)
            Invoke-TweakCmd -TweakId 'util-dns-benchmark' -Action 'dns.set-servers' -ApplyParams @{ Servers=@($servers); Adapters=@($revert.Map.Keys) } -RevertParams $revert
        }
        $tx=Invoke-TweakTransaction -TweakId 'util-dns-benchmark' -Apply $dnsApply -ApplyArgs @(@($f.IP), @{ Map=$map })
        if(-not $tx.Ok){ throw $tx.Error }
        $sw.Stop()
        Add-HistoryEntry 'dns-apply' 'OK' "$($f.Name) $($f.IP) | adapters $(@($map.Keys).Count)" ([int]$sw.ElapsedMilliseconds)
        Write-Console ((Get-Locale 'UI_DNS_APPLIED') -f $f.Name,$f.IP)
    } catch {
        $sw.Stop()
        Add-HistoryEntry 'dns-apply' 'ERROR' $_.Exception.Message ([int]$sw.ElapsedMilliseconds)
        Write-Console "DNS: $($_.Exception.Message)"
    }
    Update-Status -RefreshJournal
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
$bImpBase.Add_MouseLeftButtonUp({
    if($script:ImpactBusy){ return }
    $script:ImpactBusy=$true; $script:ImpactMode='base'
    $impactRows.Children.Clear()
    $impStatus.Text="$(Get-Locale 'UI_IMPACT_MEASURING') (~2.5s)"
    Write-Console "$(Get-Locale 'UI_IMPACT_MEASURING') (~2.5s)"
    Start-BackgroundTask $script:ImpactScript $script:Async
})
$bImpComp.Add_MouseLeftButtonUp({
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
    if($RefreshJournal){
        $script:JournalCount=@(Get-Journal).Count
        $script:DriftCount=@(Get-TweakDrift | Where-Object { $checkboxes.ContainsKey($_) }).Count
    }
    $sel=@(Get-SelectedIds).Count
    $type = if($hw.IsLaptop){(Get-Locale 'UI_STATUS_LAPTOP')}else{(Get-Locale 'UI_STATUS_DESKTOP')}
    $health = if($script:DriftCount -gt 0){ "$(Get-Locale 'UI_STATUS_DRIFT') $($script:DriftCount)" } else { (Get-Locale 'UI_STATUS_HEALTH_OK') }
    $StatusR.Text = "$(Get-Locale 'UI_STATUS_SEL') $sel   |   $(Get-Locale 'UI_STATUS_JOURNAL') $($script:JournalCount) $(Get-Locale 'UI_STATUS_CHANGES')   |   $health   |   $type"
    Update-HomeDashboard
}

# ============================================================
#  BOTONES: esenciales + menú "..."
# ============================================================
$btnBar=New-Object Windows.Controls.WrapPanel
$bApply=New-ChButton -Text (Get-Locale 'UI_HOME_APPLY') -W 160 -Primary
$bRestore=New-ChButton -Text (Get-Locale 'UI_BTN_RESTORE') -W 108 -Stroke $Palette.Divider
$bRevert=New-ChButton -Text (Get-Locale 'UI_BTN_REVERT_SEL') -W 132 -Stroke $Palette.Divider
$bMore=New-ChButton -Text '...' -W 36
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
    $openLog.Add_MouseLeftButtonUp({ if(Test-Path $script:LogFile){ Start-Process notepad.exe $script:LogFile } })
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
        foreach($id in $ids){ if($checkboxes.ContainsKey($id)){ $checkboxes[$id].IsChecked=$true } }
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
            foreach($id in $ids){ if($checkboxes.ContainsKey($id)){ $checkboxes[$id].IsChecked=$true; $n++ } }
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
[void]$menuSP.Children.Add((New-MenuItem (Get-Locale 'UI_MENU_IMPORT') { Import-FullConfig }))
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
    if(-not (Show-ThemedConfirm (Get-Locale 'UI_MSG_TITLE_REV') (Get-Locale 'UI_MSG_REV_ALL') (Get-Locale 'UI_MSG_REVERT_SEL_CONFIRM') (Get-Locale 'UI_MSG_REVERT_SEL_CANCEL') $true)){ return }
    $sw=[Diagnostics.Stopwatch]::StartNew()
    $ids=@(Get-Journal | Select-Object -ExpandProperty TweakId -Unique)
    $okCount=0; $failCount=0
    foreach($id in $ids){
        $res=Restore-Tweak -TweakId $id
        if($res.Failed -gt 0){ $failCount++; Write-Console "$((Get-Locale 'UI_LOG_REVERTED')) $id  [$(Get-Locale 'UI_LOG_FAILED')]" }
        else{ $okCount++ }
    }
    $sw.Stop()
    Write-Console (Get-Locale 'UI_LOG_REVALL_DONE'); Update-Status -RefreshJournal
    $result=if($failCount -eq 0){'OK'}else{'WARN'}
    Add-HistoryEntry 'revert-all' $result "ok $okCount | fail $failCount | total $($ids.Count)" ([int]$sw.ElapsedMilliseconds)
    if($failCount -gt 0){
        Show-ThemedMessage (Get-Locale 'UI_MSG_TITLE_REV') ((Get-Locale 'UI_REVERT_PARTIAL') -f $okCount,$failCount) "$([char]0xE7BA)" $true
    }
} $RiskColor.Danger))
$bMore.Add_MouseLeftButtonUp({ $menuPopup.IsOpen=$true })

# --- Presets ---
function Import-Preset([string]$File,[string]$Label){
    $path=Join-Path $script:ProfDir $File
    $ids = $null
    if(Test-Path $path){
        $ids=Get-Content $path -Raw | ConvertFrom-Json
    } elseif ($script:EmbeddedPresets -and $script:EmbeddedPresets.ContainsKey($File)) {
        $ids = $script:EmbeddedPresets[$File]
    }
    if($null -eq $ids){ Write-Console ((Get-Locale 'UI_PRESET_MISSING') -f $Label); return }
    $checkboxes.Values|ForEach-Object{ $_.IsChecked=$false }
    $n=0
    foreach($id in $ids){ if($checkboxes.ContainsKey($id)){ $checkboxes[$id].IsChecked=$true; $n++ } }
    $script:ActiveProfileLabel=$Label
    Write-Console ((Get-Locale 'UI_PRESET_LOADED') -f $Label,$n); Update-Status
}
function Get-TweakLabel($t){
    if($script:Lang -eq 'EN' -and $t.Name_EN){ return $t.Name_EN }
    return $t.Name
}
function Show-ApplySummary([array]$Ids){
    $selected=@($tweaks | Where-Object { $_.Id -in $Ids })
    $safe=@($selected | Where-Object Risk -eq 'Safe').Count
    $medium=@($selected | Where-Object Risk -eq 'Medium').Count
    $high=@($selected | Where-Object Risk -eq 'High').Count
    $danger=@($selected | Where-Object Risk -eq 'Danger').Count
    $reboot=@($selected | Where-Object {
        (($_.Why + ' ' + $_.Why_EN) -match '(?i)reinicio|reboot')
    })
    $risky=@($selected | Where-Object { $_.Risk -in @('High','Danger') })

    $lines=New-Object System.Collections.Generic.List[string]
    [void]$lines.Add(((Get-Locale 'UI_APPLY_SUMMARY_TOTAL') -f $selected.Count))
    [void]$lines.Add(((Get-Locale 'UI_APPLY_SUMMARY_RISKS') -f $safe,$medium,$high,$danger))
    if($reboot.Count -gt 0){ [void]$lines.Add(((Get-Locale 'UI_APPLY_SUMMARY_REBOOT') -f $reboot.Count)) }
    if($risky.Count -gt 0){
        [void]$lines.Add('')
        [void]$lines.Add((Get-Locale 'UI_APPLY_SUMMARY_HIGH'))
        foreach($t in ($risky | Select-Object -First 8)){ [void]$lines.Add(" - $(Get-TweakLabel $t)") }
        if($risky.Count -gt 8){ [void]$lines.Add(" - ... (+$($risky.Count-8))") }
    }
    [void]$lines.Add('')
    [void]$lines.Add((Get-Locale 'UI_APPLY_SUMMARY_QUESTION'))
    $msg=($lines -join [Environment]::NewLine)
    return (Show-ThemedConfirm (Get-Locale 'UI_APPLY_SUMMARY_TITLE') $msg (Get-Locale 'UI_BTN_APPLY') (Get-Locale 'UI_MSG_REVERT_SEL_CANCEL') ($risky.Count -gt 0))
}
function Show-ApplyResultSummary([array]$Ids,[int]$OkCount,[int]$FailCount,[int]$DurationMs,[array]$FailIds=@()){
    $selected=@($tweaks | Where-Object { $_.Id -in $Ids })
    $reboot=@($selected | Where-Object { Test-TweakNeedsRestart $_ })
    $lines=New-Object System.Collections.Generic.List[string]
    [void]$lines.Add(((Get-Locale 'UI_APPLY_RESULT_OK') -f $OkCount))
    [void]$lines.Add(((Get-Locale 'UI_APPLY_RESULT_FAIL') -f $FailCount))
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
    $cancel.Add_MouseLeftButtonUp({ $script:RevertConfirmResult=$false; $dlg.Close() })
    $confirm.Add_MouseLeftButtonUp({ $script:RevertConfirmResult=$true; $dlg.Close() })
    [void]$bar.Children.Add($cancel); [void]$bar.Children.Add($confirm)
    [Windows.Controls.Grid]::SetRow($bar,1); [void]$root.Children.Add($bar)
    $dlg.Content=$root
    [void]$dlg.ShowDialog()
    return [bool]$script:RevertConfirmResult
}

# --- Acciones principales ---
$bRestore.Add_MouseLeftButtonUp({
    $sw=[Diagnostics.Stopwatch]::StartNew()
    Write-Console (Get-Locale 'UI_LOG_RESTORE_START'); Flush-UI
    $ok=New-RestorePointSafe -Description 'ISOMETRIA Tuner (manual)'; Backup-RegistryHives | Out-Null
    $sw.Stop()
    Write-Console $(if($ok){(Get-Locale 'UI_LOG_RESTORE_OK')}else{(Get-Locale 'UI_LOG_RESTORE_FAIL')}); Update-Status
    Add-HistoryEntry 'restore-point-backup' $(if($ok){'OK'}else{'WARN'}) 'manual' ([int]$sw.ElapsedMilliseconds)
})
$bApply.Add_MouseLeftButtonUp({
    $ids=@(Get-SelectedIds); if($ids.Count -eq 0){ Write-Console (Get-Locale 'UI_LOG_NO_SEL'); return }
    if(-not (Show-ApplySummary $ids)){ Write-Console (Get-Locale 'UI_LOG_CANCELLED'); return }
    $sw=[Diagnostics.Stopwatch]::StartNew()
    Set-ConsoleOpen $true
    $Prog.Visibility='Visible'; $Prog.Maximum=$ids.Count; $Prog.Value=0
    Write-Console ((Get-Locale 'UI_LOG_APPLYING') -f $ids.Count)
    $okCount=0; $failCount=0; $failIds=@()
    foreach($id in $ids){ $t=$tweaks | Where-Object Id -eq $id
        # Toda mutacion pasa por la transaccion por tweak: si un paso falla, se
        # compensan los cambios creados en ESTA llamada.
        $tx = Invoke-TweakTransaction -TweakId $id -Apply $t.Apply -ApplyArgs @($t.Id)
        if($tx.Ok){ $okCount++; Write-Console "  [OK]  $($t.Name)" }
        else {
            $failCount++; $failIds+=$id; Write-Console "  [ERR] $($t.Name): $($tx.Error)"
            if($tx.RollbackFailed -gt 0){ Write-Console "  [WARN] $($t.Name): rollback incompleto; revisa el historial." }
            else { Write-Console "  [ROLLBACK] $($t.Name): cambios de esta ejecucion deshechos." }
        }
        $Prog.Value+=1; Flush-UI }
    $sw.Stop()
    Write-Console (Get-Locale 'UI_LOG_DONE'); Update-Status -RefreshJournal
    $result=if($failCount -eq 0){'OK'}else{'WARN'}
    Add-HistoryEntry 'apply-tweaks' $result "ok $okCount | fail $failCount | selected $($ids.Count)" ([int]$sw.ElapsedMilliseconds)
    Show-ApplyResultSummary $ids $okCount $failCount ([int]$sw.ElapsedMilliseconds) $failIds
    Start-Sleep -Milliseconds 400; $Prog.Visibility='Collapsed'
})
$bRevert.Add_MouseLeftButtonUp({
    $ids=@(Get-SelectedIds); if($ids.Count -eq 0){ Write-Console (Get-Locale 'UI_LOG_NO_SEL'); return }
    $records=@(Get-Journal | Where-Object { $_.TweakId -in $ids })
    if($records.Count -eq 0){ Write-Console (Get-Locale 'UI_MSG_REVERT_SEL_NONE'); return }
    if(-not (Confirm-RevertSelection $ids.Count $records.Count)){ Write-Console (Get-Locale 'UI_LOG_CANCELLED'); return }
    $sw=[Diagnostics.Stopwatch]::StartNew()
    Set-ConsoleOpen $true
    $okCount=0; $failCount=0
    foreach($id in $ids){
        $res=Restore-Tweak -TweakId $id
        if($res.Failed -gt 0){ $failCount++; Write-Console "$((Get-Locale 'UI_LOG_REVERTED')) $id  [$(Get-Locale 'UI_LOG_FAILED')]" }
        elseif($res.NotFound){ Write-Console "$((Get-Locale 'UI_LOG_REVERTED')) $id  [$(Get-Locale 'UI_MSG_REVERT_SEL_NONE')]" }
        else{ $okCount++; Write-Console "$((Get-Locale 'UI_LOG_REVERTED')) $id" }
    }
    $sw.Stop()
    Write-Console (Get-Locale 'UI_LOG_REVERT_DONE'); Update-Status -RefreshJournal
    $result=if($failCount -eq 0){'OK'}else{'WARN'}
    Add-HistoryEntry 'revert-selected' $result "ok $okCount | fail $failCount | selected $($ids.Count)" ([int]$sw.ElapsedMilliseconds)
    if($failCount -gt 0){
        Show-ThemedMessage (Get-Locale 'UI_MSG_REVERT_SEL_TITLE') ((Get-Locale 'UI_REVERT_PARTIAL') -f $okCount,$failCount) "$([char]0xE7BA)" $true
    }
})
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
$script:Async.Run=$true
Start-BackgroundTask $script:PingMonitorScript $script:Async
$uiTimer.Start()

if ($env:ISOMETRIA_NOSHOW -eq '1') {
    $selfTestLine = "SELFTEST: Checkboxes=$($checkboxes.Count) Filas=$($rowMap.Count) Categorias=$($catOrder.Count) Nav=$($navMap.Count)"
    Write-Host $selfTestLine
    if ($env:ISOMETRIA_SELFTEST_FILE) {
        try { Set-Content -Path $env:ISOMETRIA_SELFTEST_FILE -Value $selfTestLine -Encoding ASCII } catch {}
    }
    $win.Close()
    [Environment]::Exit(0)
}

if ($env:ISOMETRIA_RENDER) {
    $rootEl=$win.Content
    $win.Content=$null
    $rootEl.Background=(B $Palette.Bg)
    $W=[int]$win.Width
    $H=[int]$win.Height
    $rootEl.Measure([Windows.Size]::new($W,$H))
    $rootEl.Arrange([Windows.Rect]::new(0,0,$W,$H))
    $rootEl.UpdateLayout()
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
