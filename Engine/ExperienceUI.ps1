# Product workspace: discover -> prepare -> play -> capture -> restore.
$script:ExperienceActive=$true;$script:GamingGoal='Balanced';$script:GamingSnapshot=$null;$script:SelectedGame=$null
$script:GameSessionActive=$false;$script:SessionObserved=$false;$script:GameLastSeen=[datetime]::UtcNow;$script:SessionEndQueued=$false
$script:SessionBackgroundChecks=@{};$script:SessionStartData=$null;$script:SessionReports=New-Object 'System.Collections.Generic.List[object]'
function New-ExperienceCard([string]$Fill=$Palette.Card){
    $card=New-Object Windows.Controls.Border;$card.Background=B $Fill;$card.BorderBrush=B $Palette.Divider;$card.BorderThickness=1;$card.CornerRadius=16;$card.Padding='22';$card.Margin='0,0,14,14'
    return $card
}
function New-ExperienceTitle([string]$Text,[int]$Size=26){$textBlock=New-WorkflowText $Text $Size $Palette.Text;$textBlock.FontWeight='SemiBold';return $textBlock}
function New-ExperienceAction([string]$Text,[scriptblock]$Handler,[switch]$Primary,[double]$Width=200){
    $button=New-ChButton -Text $Text -W $Width -H 42 -FS 12 -Primary:$Primary;$button.Add_Click($Handler);return $button
}
function New-GameTile($Game,[bool]$Compact=$false){
    $card=New-ExperienceCard;$card.Width=if($Compact){300}else{320};$card.Padding='0';$card.Tag=$Game
    $stack=New-Object Windows.Controls.StackPanel
    $art=New-Object Windows.Controls.Border;$art.Height=if($Compact){112}else{152};$art.CornerRadius='16,16,0,0';$art.ClipToBounds=$true
    $gradient=New-Object Windows.Media.LinearGradientBrush;$gradient.StartPoint=[Windows.Point]::new(0,0);$gradient.EndPoint=[Windows.Point]::new(1,1)
    $gradient.GradientStops.Add([Windows.Media.GradientStop]::new(([Windows.Media.ColorConverter]::ConvertFromString('#293E59')),0));$gradient.GradientStops.Add([Windows.Media.GradientStop]::new(([Windows.Media.ColorConverter]::ConvertFromString('#11232B')),1));$art.Background=$gradient
    if($Game.ArtPath -and (Test-Path -LiteralPath $Game.ArtPath) -and (Get-Item -LiteralPath $Game.ArtPath).Length -lt 4MB){try{
        $bitmap=New-Object Windows.Media.Imaging.BitmapImage;$bitmap.BeginInit();$bitmap.CacheOption='OnLoad';$bitmap.UriSource=[uri]$Game.ArtPath;$bitmap.EndInit();$bitmap.Freeze();$image=New-Object Windows.Controls.Image;$image.Source=$bitmap;$image.Stretch='UniformToFill';$art.Child=$image
    }catch{}}
    if(-not $art.Child){$initial=New-Object Windows.Controls.TextBlock;$initial.Text=$Game.Name.Substring(0,1).ToUpperInvariant();$initial.FontSize=64;$initial.FontWeight='Light';$initial.Foreground=B '#A5C2D5';$initial.VerticalAlignment='Center';$initial.HorizontalAlignment='Center';$art.Child=$initial}
    [void]$stack.Children.Add($art)
    $copy=New-Object Windows.Controls.StackPanel;$copy.Margin='18,16,18,18'
    [void]$copy.Children.Add((New-WorkflowText ($Game.Platform.ToUpperInvariant()+'  /  '+(Get-Locale 'XP_INSTALLED')) 10 $Palette.Accent '0,0,0,7'))
    [void]$copy.Children.Add((New-ExperienceTitle $Game.Name 18))
    $button=New-ExperienceAction (Get-Locale 'XP_PREPARE_PLAY') {Select-ExperienceGame $args[0].Tag.Game;Set-CategoryFilter '__session'} -Primary -Width 240
    $button.Tag.Game=$Game;[void]$copy.Children.Add($button);[void]$stack.Children.Add($copy);$card.Child=$stack
    return $card
}
function Set-ExperienceNavigation([string]$Key){
    foreach($navKey in $navMap.Keys){$nav=$navMap[$navKey];$active=$navKey -eq $Key;$nav.Background=B $(if($active){$Palette.Card}else{'#00000000'});if($nav.Tag.Name){$nav.Tag.Name.Foreground=B $(if($active){$Palette.Accent}else{$Palette.TextDim})};if($nav.Tag.IconPath){$nav.Tag.IconPath.Stroke=B $(if($active){$Palette.Accent}else{$Palette.TextFaint})}elseif($nav.Tag.Index){$nav.Tag.Index.Foreground=B $(if($active){$Palette.Accent}else{$Palette.TextFaint})}}
}
function Show-ExperiencePage([string]$Key){
    foreach($panel in @($homePanel,$listPanel,$networkPanel,$cleanerPanel,$livePanel,$measurePanel,$gamesPanel,$experienceLibrary,$experienceSession)){$panel.Visibility='Collapsed'}
    if($Key -eq '__library'){$experienceLibrary.Visibility='Visible';Update-ExperienceLibrary}else{$experienceSession.Visibility='Visible';Update-ExperienceSession}
    $win.FindName('DetailCol').Width=[Windows.GridLength]::new(0);$win.FindName('DetailHost').Visibility='Collapsed'
    $win.FindName('BtnHost').Parent.Visibility='Collapsed';Set-ExperienceNavigation $Key
}
# Replace the old tweak-first landing page with a task-oriented workspace.
$homeSP.Children.Clear();$homeScroll.Margin='22,20,16,18'
$xpHero=New-ExperienceCard $(if($Palette.IsLight){$Palette.Card}else{'#162332'});$xpHero.Padding='24';$xpHero.Margin='0,0,0,18'
$heroLayout=New-Object Windows.Controls.Grid;$heroLayout.ColumnDefinitions.Add([Windows.Controls.ColumnDefinition]::new());$heroLayout.ColumnDefinitions.Add([Windows.Controls.ColumnDefinition]::new());$heroLayout.ColumnDefinitions[1].Width=[Windows.GridLength]::new(210)
$heroCopy=New-Object Windows.Controls.StackPanel;$heroCopy.Margin='0,0,24,0'
[void]$heroCopy.Children.Add((New-WorkflowText 'ISOMETRY / PERFORMANCE WORKSPACE' 10 $Palette.Accent '0,0,0,12'))
$script:ExperienceHeroTitle=New-ExperienceTitle (Get-Locale 'XP_HOME_TITLE') 32;[void]$heroCopy.Children.Add($script:ExperienceHeroTitle)
[void]$heroCopy.Children.Add((New-WorkflowText (Get-Locale 'XP_HOME_SUB') 13 $Palette.TextDim '0,4,0,18'))
$heroActions=New-Object Windows.Controls.WrapPanel
$script:ExperienceScanButton=New-ExperienceAction (Get-Locale 'XP_SCAN') {Refresh-Experience} -Primary -Width 210
[void]$heroActions.Children.Add($script:ExperienceScanButton)
[void]$heroActions.Children.Add((New-ExperienceAction (Get-Locale 'XP_LIBRARY') {Set-CategoryFilter '__library'} -Width 180))
[void]$heroCopy.Children.Add($heroActions);[void]$heroLayout.Children.Add($heroCopy)
$heroBadge=New-Object Windows.Controls.StackPanel;$heroBadge.VerticalAlignment='Center';[Windows.Controls.Grid]::SetColumn($heroBadge,1)
$gameGlyph=New-VectorIcon -Name 'games' -Size 58 -Color $Palette.Accent -StrokeThickness 1.6
$gameGlyph.HorizontalAlignment='Center';$gameGlyph.Margin='0,0,0,14'
[void]$heroBadge.Children.Add($gameGlyph)
$script:ExperienceHeroStatus=New-WorkflowText (Get-Locale 'XP_SCAN_HINT') 12 $Palette.TextDim '0';$script:ExperienceHeroStatus.TextAlignment='Center';[void]$heroBadge.Children.Add($script:ExperienceHeroStatus);[void]$heroLayout.Children.Add($heroBadge)
$xpHero.Add_SizeChanged({
    $narrow=$args[0].ActualWidth -lt 800
    $heroLayout.ColumnDefinitions[1].Width=[Windows.GridLength]::new($(if($narrow){0}else{210}))
    $heroBadge.Visibility=if($narrow){'Collapsed'}else{'Visible'}
    $script:ExperienceHeroTitle.FontSize=if($narrow){28}else{36}
})
$xpHero.Child=$heroLayout;[void]$homeSP.Children.Add($xpHero)
$metricGrid=New-Object Windows.Controls.Primitives.UniformGrid;$metricGrid.Columns=3
$script:ExperienceMetrics=@{}
foreach($key in @('CPU','RAM','GAMES')){
    $card=New-ExperienceCard;$stack=New-Object Windows.Controls.StackPanel
    [void]$stack.Children.Add((New-WorkflowText (Get-Locale ('XP_METRIC_'+$key)) 10 $Palette.TextDim '0,0,0,8'))
    $value=New-ExperienceTitle '—' 25;[void]$stack.Children.Add($value);$script:ExperienceMetrics[$key]=$value;$card.Child=$stack;[void]$metricGrid.Children.Add($card)
}
[void]$homeSP.Children.Add($metricGrid)

# --- BENTO QUICK-ACTION STRIP (RAM Standby, NVIDIA .nip, Dominios) ---
$bentoGrid=New-Object Windows.Controls.Primitives.UniformGrid;$bentoGrid.Columns=3;$bentoGrid.Margin='0,6,0,6'

# Bento 1: RAM Standby
$bRamCard=New-ExperienceCard
$bRamSP=New-Object Windows.Controls.StackPanel
$bRamTop=New-Object Windows.Controls.StackPanel;$bRamTop.Orientation='Horizontal';$bRamTop.Margin='0,0,0,8'
$bRamIc=New-VectorIcon -Name 'bolt' -Size 15 -Color $Palette.Accent -StrokeThickness 1.8;$bRamIc.Margin='0,0,8,0';$bRamIc.VerticalAlignment='Center'
[void]$bRamTop.Children.Add($bRamIc)
[void]$bRamTop.Children.Add((New-WorkflowText 'RAM STANDBY' 10 $Palette.TextDim '0'))
[void]$bRamSP.Children.Add($bRamTop)
$bRamSt=Get-RamStats
[void]$bRamSP.Children.Add((New-ExperienceTitle ("$($bRamSt.UsedGB) / $($bRamSt.TotalGB) GB") 18))
[void]$bRamSP.Children.Add((New-ExperienceAction $(if($script:Lang -eq 'EN'){'Purge Standby RAM'}else{'Purgar RAM Standby'}) { if(-not $script:OperationBusy){ Start-UIEngineOperation 'ram' } } -Primary -Width 175))
$bRamCard.Child=$bRamSP;[void]$bentoGrid.Children.Add($bRamCard)

# Bento 2: NVIDIA .nip
$bNipCard=New-ExperienceCard
$bNipSP=New-Object Windows.Controls.StackPanel
$bNipTop=New-Object Windows.Controls.StackPanel;$bNipTop.Orientation='Horizontal';$bNipTop.Margin='0,0,0,8'
$bNipIc=New-VectorIcon -Name 'gpu' -Size 15 -Color $Palette.Accent -StrokeThickness 1.8;$bNipIc.Margin='0,0,8,0';$bNipIc.VerticalAlignment='Center'
[void]$bNipTop.Children.Add($bNipIc)
[void]$bNipTop.Children.Add((New-WorkflowText 'NVIDIA PROFILE (.NIP)' 10 $Palette.TextDim '0'))
[void]$bNipSP.Children.Add($bNipTop)
$bNipBase = if($script:IsConsolidated){ Split-Path -Parent ([System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName) } else { Split-Path -Parent $PSScriptRoot }
$bNipDir = Join-Path $bNipBase 'Profiles\NIP'
$bNipCount = if(Test-Path -LiteralPath $bNipDir){ @(Get-ChildItem -LiteralPath $bNipDir -Filter '*.nip' -ErrorAction SilentlyContinue).Count } else { 0 }
[void]$bNipSP.Children.Add((New-ExperienceTitle ("$bNipCount " + $(if($script:Lang -eq 'EN'){'profiles ready'}else{'perfiles listos'})) 18))
[void]$bNipSP.Children.Add((New-ExperienceAction $(if($script:Lang -eq 'EN'){'Open .nip Tools'}else{'Abrir perfiles .nip'}) { Set-CategoryFilter '__live' } -Width 175))
$bNipCard.Child=$bNipSP;[void]$bentoGrid.Children.Add($bNipCard)

# Bento 3: Accesos por Dominio
$bDomCard=New-ExperienceCard
$bDomSP=New-Object Windows.Controls.StackPanel
$bDomTop=New-Object Windows.Controls.StackPanel;$bDomTop.Orientation='Horizontal';$bDomTop.Margin='0,0,0,8'
$bDomIc=New-VectorIcon -Name 'tuner' -Size 15 -Color $Palette.Accent -StrokeThickness 1.8;$bDomIc.Margin='0,0,8,0';$bDomIc.VerticalAlignment='Center'
[void]$bDomTop.Children.Add($bDomIc)
[void]$bDomTop.Children.Add((New-WorkflowText $(if($script:Lang -eq 'EN'){'QUICK DOMAINS'}else{'ACCESO POR DOMINIO'}) 10 $Palette.TextDim '0'))
[void]$bDomSP.Children.Add($bDomTop)
$bDomWrap=New-Object Windows.Controls.WrapPanel;$bDomWrap.Margin='0,4,0,0'
foreach($dom in @(
    @{Key='Gráficos';Label='GPU'},
    @{Key='Rendimiento';Label='CPU'},
    @{Key='Conectividad';Label=$(if($script:Lang -eq 'EN'){'Net'}else{'Red'})},
    @{Key='__cleaner';Label=$(if($script:Lang -eq 'EN'){'Clean'}else{'Limpiar'})}
)){
    $db=New-ChButton -Text $dom.Label -W 78 -H 32 -FS 10.5
    $db.Margin='0,0,6,6';$db.Tag.DomKey=$dom.Key
    $db.Add_Click({ Set-CategoryFilter $args[0].Tag.DomKey })
    [void]$bDomWrap.Children.Add($db)
}
[void]$bDomSP.Children.Add($bDomWrap)
$bDomCard.Child=$bDomSP;[void]$bentoGrid.Children.Add($bDomCard)

[void]$homeSP.Children.Add($bentoGrid)
$goalBar=New-Object Windows.Controls.WrapPanel;$goalBar.Margin='0,10,0,14';$script:ExperienceGoalButtons=@{}
foreach($goal in @('Balanced','Competitive','Streaming')){
    $button=New-ExperienceAction (Get-Locale ('XP_GOAL_'+$goal.ToUpperInvariant())) {if($script:GameSessionActive -or $script:OperationBusy){return};$script:GamingGoal=$args[0].Tag.Goal;Refresh-Experience} -Width 180
    $button.Tag.Goal=$goal;$script:ExperienceGoalButtons[$goal]=$button;[void]$goalBar.Children.Add($button)
}
[void]$homeSP.Children.Add($goalBar)
$xpRecommendationsHeading=New-ExperienceTitle (Get-Locale 'XP_RECOMMEND_TITLE') 21;[void]$homeSP.Children.Add($xpRecommendationsHeading)
$script:ExperienceRecommendations=New-Object Windows.Controls.StackPanel;[void]$homeSP.Children.Add($script:ExperienceRecommendations)
$script:ExperienceHomeLibrary=New-Object Windows.Controls.WrapPanel;$script:ExperienceHomeLibrary.Margin='0,8,0,0'
$xpGamesHeading=New-ExperienceTitle (Get-Locale 'XP_YOUR_GAMES') 21;[void]$homeSP.Children.Add($xpGamesHeading);[void]$homeSP.Children.Add($script:ExperienceHomeLibrary)
# Full game library.
$page=New-WorkflowPage (Get-Locale 'XP_LIBRARY') (Get-Locale 'XP_LIBRARY_SUB');$experienceLibrary=$page.Panel;$librarySP=$page.Stack;$experienceLibrary.Visibility='Collapsed';[void]$hostGrid.Children.Add($experienceLibrary)
$libraryBar=New-Object Windows.Controls.WrapPanel
[void]$libraryBar.Children.Add((New-ExperienceAction (Get-Locale 'XP_SCAN_LIBRARY') {Refresh-Experience} -Primary -Width 220))
[void]$libraryBar.Children.Add((New-ExperienceAction (Get-Locale 'XP_ADD_GAME') {
    $picker=New-Object Microsoft.Win32.OpenFileDialog;$picker.Filter='Game (*.exe)|*.exe'
    if($picker.ShowDialog() -eq $true){try{Save-ManualGame (Join-Path $script:ProfDir 'library_local.json') $picker.FileName;Refresh-Experience}catch{Set-ExperienceMessage (Get-Locale $_.Exception.Message)}}
} -Width 210))
[void]$librarySP.Children.Add($libraryBar)
$script:ExperienceLibraryTiles=New-Object Windows.Controls.WrapPanel;$script:ExperienceLibraryTiles.Margin='0,20,0,0';[void]$librarySP.Children.Add($script:ExperienceLibraryTiles)
# Session cockpit.
$page=New-WorkflowPage (Get-Locale 'XP_SESSION') (Get-Locale 'XP_SESSION_SUB');$experienceSession=$page.Panel;$sessionSP=$page.Stack;$experienceSession.Visibility='Collapsed';[void]$hostGrid.Children.Add($experienceSession)
$script:SessionGameTitle=New-ExperienceTitle (Get-Locale 'XP_SELECT_GAME') 30;[void]$sessionSP.Children.Add($script:SessionGameTitle)
$script:SessionStatusText=New-WorkflowText (Get-Locale 'XP_SESSION_IDLE') 13 $Palette.Accent;[void]$sessionSP.Children.Add($script:SessionStatusText)
$sessionActions=New-Object Windows.Controls.WrapPanel
$script:SessionPrepareButton=New-ExperienceAction (Get-Locale 'XP_START_SESSION') {Begin-ExperienceSession} -Primary -Width 240
$script:SessionLaunchButton=New-ExperienceAction (Get-Locale 'XP_LAUNCH') {Launch-ExperienceGame} -Width 180
$script:SessionStopButton=New-ExperienceAction (Get-Locale 'XP_END_SESSION') {Start-UIEngineOperation 'session-end'} -Width 220
foreach($button in @($script:SessionPrepareButton,$script:SessionLaunchButton,$script:SessionStopButton)){[void]$sessionActions.Children.Add($button)}
[void]$sessionSP.Children.Add($sessionActions)
[void]$sessionActions.Children.Add((New-ExperienceAction (Get-Locale 'XP_GAME_SETTINGS') {Show-GameGraphicsDialog} -Width 210))
[void]$sessionActions.Children.Add((New-ExperienceAction (Get-Locale 'XP_RESTORE_GRAPHICS') {Start-UIEngineOperation 'game-config-revert'} -Width 210))
$script:SessionPower=New-Object Windows.Controls.CheckBox;Use-CheckStyle $script:SessionPower;$script:SessionPower.Content=Get-Locale 'XP_POWER_OPTION';$script:SessionPower.Margin='0,18,0,8';$script:SessionPower.IsChecked=$false;[void]$sessionSP.Children.Add($script:SessionPower)
[void]$sessionSP.Children.Add((New-WorkflowText (Get-Locale 'XP_FOCUS_DESC') 12))
$script:SessionBackgroundList=New-Object Windows.Controls.WrapPanel;[void]$sessionSP.Children.Add($script:SessionBackgroundList)
[void]$sessionSP.Children.Add((New-ExperienceTitle (Get-Locale 'XP_CAPTURE_TITLE') 22))
[void]$sessionSP.Children.Add((New-WorkflowText (Get-Locale 'XP_CAPTURE_SUB') 12))
$script:SessionCaptureFields=@{}
foreach($field in @('Scenario','Settings')){
    [void]$sessionSP.Children.Add((New-WorkflowText (Get-Locale ('XP_CAPTURE_'+$field.ToUpperInvariant())) 11 $Palette.TextDim '0,0,0,6'))
    $inputBox=New-Object Windows.Controls.TextBox;$inputBox.Background=B $Palette.Panel;$inputBox.Foreground=B $Palette.Text;$inputBox.BorderBrush=B $Palette.Divider;$inputBox.BorderThickness=1;$inputBox.Padding='12,10';$inputBox.MaxLength=240;$inputBox.Margin='0,0,0,12'
    $script:SessionCaptureFields[$field]=$inputBox;[void]$sessionSP.Children.Add($inputBox)
}
[void]$sessionSP.Children.Add((New-WorkflowText (Get-Locale 'XP_CAPTURE_PROCESS') 11 $Palette.TextDim '0,0,0,6'))
$script:SessionProcessPicker=New-Object Windows.Controls.ComboBox;$script:SessionProcessPicker.MinHeight=34;$script:SessionProcessPicker.Margin='0,0,0,14';[void]$sessionSP.Children.Add($script:SessionProcessPicker)
$captureOptions=New-Object Windows.Controls.WrapPanel
$script:SessionDuration=New-Object Windows.Controls.ComboBox;$script:SessionDuration.Width=130;$script:SessionDuration.Margin='0,0,14,8';foreach($seconds in @(15,30,60,120)){[void]$script:SessionDuration.Items.Add($seconds)};$script:SessionDuration.SelectedItem=30;[void]$captureOptions.Children.Add($script:SessionDuration)
$script:CaptureBaseButton=New-ExperienceAction (Get-Locale 'XP_CAPTURE_BASE') {Start-ExperienceCapture 'Baseline'} -Width 210
$script:CaptureAfterButton=New-ExperienceAction (Get-Locale 'XP_CAPTURE_AFTER') {Start-ExperienceCapture 'After'} -Primary -Width 210
[void]$captureOptions.Children.Add($script:CaptureBaseButton);[void]$captureOptions.Children.Add($script:CaptureAfterButton)
[void]$captureOptions.Children.Add((New-ExperienceAction (Get-Locale 'XP_VIEW_RESULTS') {Set-CategoryFilter '__measure'} -Width 180));[void]$sessionSP.Children.Add($captureOptions)
$script:ExperienceMessage=New-WorkflowText '' 12 $RiskColor.Medium '0,14,0,10';[void]$sessionSP.Children.Add($script:ExperienceMessage)
function Set-ExperienceMessage([string]$Message){$script:ExperienceMessage.Text=$Message;$script:SessionStatusText.Text=$Message;Write-Console $Message}
function Select-ExperienceGame($Game){
    if($script:GameSessionActive -and $script:SelectedGame.Key -ne $Game.Key){Set-ExperienceMessage (Get-Locale 'SESSION_STOP_FIRST');return}
    if($script:SelectedGame -and $script:SelectedGame.Key -eq $Game.Key -and $script:GameSessionActive){return}
    $script:SelectedGame=$Game;$script:SessionObserved=$false
    $script:SessionStatusOverride=$null
    $preference=Read-GamePreparation (Join-Path $script:ProfDir 'preparation_local.json') $Game.Key
    if($preference){
        $script:GamingGoal=$preference.Goal
        if($script:GamingSnapshot){$script:GamingSnapshot.Recommendations=@(Get-GamingRecommendations $script:GamingSnapshot.Context $script:GamingGoal)}
        Update-ExperienceHome
        foreach($name in $script:SessionBackgroundChecks.Keys){$script:SessionBackgroundChecks[$name].IsChecked=$preference.Background -contains $name}
        $script:SessionPower.IsChecked=[bool]$preference.PowerBoost
    }
    if(-not $preference){Update-ExperienceBackground}
    if($script:ExperienceMonitor){$script:ExperienceMonitor.Game=$Game}
    Update-ExperienceSession
}
function Update-ExperienceLibrary {
    $script:ExperienceLibraryTiles.Children.Clear();$script:ExperienceHomeLibrary.Children.Clear()
    $games=if($script:GamingSnapshot){@($script:GamingSnapshot.Library.Games)}else{@()}
    $query=if($script:ActiveCat -eq '__library'){$script:SearchText.Trim()}else{''}
    foreach($game in $games){
        if(-not $query -or $game.Name.IndexOf($query,[StringComparison]::OrdinalIgnoreCase) -ge 0){[void]$script:ExperienceLibraryTiles.Children.Add((New-GameTile $game))}
    }
    foreach($game in @($games | Select-Object -First 3)){[void]$script:ExperienceHomeLibrary.Children.Add((New-GameTile $game $true))}
    $addCard=New-ExperienceCard $(if($Palette.IsLight){$Palette.Panel}else{'#111A24'});$addCard.Width=300;$addCard.MinHeight=210
    $addStack=New-Object Windows.Controls.StackPanel
    [void]$addStack.Children.Add((New-ExperienceTitle '+' 38))
    [void]$addStack.Children.Add((New-WorkflowText (Get-Locale 'XP_ADD_GAME_SUB') 12))
    [void]$addStack.Children.Add((New-ExperienceAction (Get-Locale 'XP_ADD_GAME') {Set-CategoryFilter '__library'} -Width 230))
    $addCard.Child=$addStack;[void]$script:ExperienceHomeLibrary.Children.Add($addCard)
    if($games.Count -eq 0){[void]$script:ExperienceLibraryTiles.Children.Add((New-WorkflowText (Get-Locale 'XP_LIBRARY_EMPTY') 14));[void]$script:ExperienceHomeLibrary.Children.Add((New-WorkflowText (Get-Locale 'XP_LIBRARY_EMPTY') 13))}
}
function Update-ExperienceHome {
    foreach($key in $script:ExperienceGoalButtons.Keys){$script:ExperienceGoalButtons[$key].BorderBrush=B $(if($key -eq $script:GamingGoal){$Palette.Accent}else{$Palette.Divider})}
    $script:ExperienceRecommendations.Children.Clear()
    $snapshot=$script:GamingSnapshot
    if(-not $snapshot){[void]$script:ExperienceRecommendations.Children.Add((New-WorkflowText (Get-Locale 'XP_SCAN_HINT') 13));return}
    $script:ExperienceMetrics.CPU.Text=if($null -ne $snapshot.CPUPercent){'{0:N0} %' -f $snapshot.CPUPercent}else{'—'}
    $script:ExperienceMetrics.RAM.Text=if($snapshot.Ram.TotalGB -gt 0){'{0:N0} % · {1:N1} GB' -f $snapshot.Ram.PctUsed,$snapshot.Ram.UsedGB}else{'—'}
    $script:ExperienceMetrics.GAMES.Text=[string]$snapshot.Library.Games.Count
    $opportunities=@($snapshot.Recommendations | Where-Object State -eq 'opportunity')
    $script:ExperienceHeroStatus.Text=(Get-Locale 'XP_HERO_STATUS') -f $snapshot.Library.Games.Count,$opportunities.Count
    foreach($recommendation in $snapshot.Recommendations){
        $card=New-ExperienceCard;$card.Padding='16';$card.Margin='0,0,0,10';$grid=New-Object Windows.Controls.Grid;$grid.ColumnDefinitions.Add([Windows.Controls.ColumnDefinition]::new());$grid.ColumnDefinitions.Add([Windows.Controls.ColumnDefinition]::new());$grid.ColumnDefinitions[1].Width=[Windows.GridLength]::new(170)
        $stack=New-Object Windows.Controls.StackPanel;[void]$stack.Children.Add((New-ExperienceTitle (Get-Locale $recommendation.TitleKey) 15));[void]$stack.Children.Add((New-WorkflowText (Get-Locale ('XP_STATE_'+$recommendation.State.ToUpperInvariant())) 11 $Palette.TextDim '0'))
        [void]$grid.Children.Add($stack)
        $button=New-ExperienceAction (Get-Locale 'XP_REVIEW') {
            foreach($cb in $checkboxes.Values){$cb.IsChecked=$false};$id=$args[0].Tag.TweakId
            if($checkboxes.ContainsKey($id) -and $checkboxes[$id].IsEnabled){$checkboxes[$id].IsChecked=$true;Update-Status;$bApply.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))}
        } -Width 150
        $button.Tag.TweakId=$recommendation.TweakId;$button.IsEnabled=$recommendation.State -eq 'opportunity';$button.VerticalAlignment='Center';[Windows.Controls.Grid]::SetColumn($button,1);[void]$grid.Children.Add($button);$card.Child=$grid;[void]$script:ExperienceRecommendations.Children.Add($card)
    }
    Update-ExperienceLibrary;Update-ExperienceBackground
    if(-not $script:GameSessionActive){$script:SessionPower.IsChecked=($script:GamingGoal -eq 'Competitive' -and $snapshot.PowerBoostAvailable -and (-not $snapshot.Context.Hardware.IsLaptop -or $snapshot.Context.Power -eq 'AC'))}
}
function Update-ExperienceBackground {
    $script:SessionBackgroundList.Children.Clear();$script:SessionBackgroundChecks=@{}
    $candidates=if($script:GamingSnapshot){@($script:GamingSnapshot.Background)}else{@()}
    foreach($candidate in $candidates){
        $check=New-Object Windows.Controls.CheckBox;Use-CheckStyle $check;$check.Content=($candidate.Name+' · '+$candidate.MemoryMB+' MB');$check.Margin='0,0,22,16';$check.IsChecked=if($script:GamingGoal -eq 'Streaming'){$false}elseif($script:GamingGoal -eq 'Competitive'){$candidate.Name -in @('chrome.exe','msedge.exe','firefox.exe','Spotify.exe','Teams.exe','ms-teams.exe')}else{$candidate.Name -in @('chrome.exe','msedge.exe','firefox.exe')}
        $script:SessionBackgroundChecks[$candidate.Name]=$check;[void]$script:SessionBackgroundList.Children.Add($check)
    }
    if($candidates.Count -eq 0){[void]$script:SessionBackgroundList.Children.Add((New-WorkflowText (Get-Locale 'XP_NO_BACKGROUND') 12))}
}
function Update-ExperienceSession {
    $pending=@($script:UiRecords | Where-Object TweakId -eq 'util-game-session').Count -gt 0
    $script:SessionGameTitle.Text=if($script:SelectedGame){$script:SelectedGame.Name}else{Get-Locale 'XP_SELECT_GAME'}
    $script:SessionPrepareButton.IsEnabled=($null -ne $script:SelectedGame -and -not $script:GameSessionActive -and -not $pending -and -not $script:JournalIntegrityFailed -and -not $script:JournalKeyUnavailable)
    $script:SessionLaunchButton.IsEnabled=($null -ne $script:SelectedGame)
    $script:SessionStopButton.IsEnabled=($script:GameSessionActive -or $pending)
    $script:SessionPower.IsEnabled=-not $script:GameSessionActive
    foreach($check in $script:SessionBackgroundChecks.Values){$check.IsEnabled=-not $script:GameSessionActive}
    if($pending -and -not $script:GameSessionActive){$script:SessionStatusText.Text=Get-Locale 'SESSION_RECOVERY_PENDING'}
    elseif(-not $script:GameSessionActive){$script:SessionStatusText.Text=if($script:SessionStatusOverride){$script:SessionStatusOverride}else{Get-Locale 'XP_SESSION_IDLE'}}
    $available=$script:SessionProcessPicker.Items.Count -gt 0
    $script:CaptureBaseButton.IsEnabled=$available;$script:CaptureAfterButton.IsEnabled=$available
}
function Refresh-Experience {
    if($script:OperationBusy){return}
    if($script:GameSessionActive){Set-ExperienceMessage (Get-Locale 'SESSION_STOP_FIRST');return}
    $script:ExperienceHeroStatus.Text = if($script:Lang -eq 'EN'){'Scanning system and games...'}else{'Analizando equipo y juegos...'}
    Start-UIEngineOperation 'product-scan' @{Goal=$script:GamingGoal}
}
function Launch-ExperienceGame {
    if(-not $script:SelectedGame){return}
    try{Start-GameFromLibrary $script:SelectedGame;Set-ExperienceMessage (Get-Locale 'XP_WAIT_GAME')}catch{Set-ExperienceMessage (Get-Locale $_.Exception.Message)}
}
function Begin-ExperienceSession {
    if(-not $script:SelectedGame -or $script:OperationBusy -or $script:GameSessionActive){return}
    $names=@($script:SessionBackgroundChecks.Keys | Where-Object {$script:SessionBackgroundChecks[$_].IsChecked})
    try{Save-GamePreparation (Join-Path $script:ProfDir 'preparation_local.json') $script:SelectedGame.Key $script:GamingGoal $names ([bool]$script:SessionPower.IsChecked)}catch{Set-ExperienceMessage (Get-Locale $_.Exception.Message);return}
    Start-UIEngineOperation 'session-start' @{Goal=$script:GamingGoal;BackgroundNames=$names;PowerBoost=[bool]$script:SessionPower.IsChecked}
}
function Start-ExperienceCapture([string]$Group){
    if($script:OperationBusy -or -not $script:SessionProcessPicker.SelectedItem){return}
    $selected=$script:SessionProcessPicker.SelectedItem.Tag
    foreach($field in @('Scenario','Settings')){
        if([string]::IsNullOrWhiteSpace($script:SessionCaptureFields[$field].Text)){Set-ExperienceMessage (Get-Locale 'MEASURE_CONDITIONS');[void]$script:SessionCaptureFields[$field].Focus();return}
    }
    if(($script:MeasurementBaseline.Count+$script:MeasurementAfter.Count) -gt 0 -and $script:MeasurementInputs.Game.Text -ne $script:SelectedGame.Name){Set-ExperienceMessage (Get-Locale 'MEASURE_MISMATCH');return}
    $script:MeasurementInputs.Game.Text=$script:SelectedGame.Name
    $script:MeasurementInputs.Scenario.Text=$script:SessionCaptureFields.Scenario.Text
    $script:MeasurementInputs.Settings.Text=$script:SessionCaptureFields.Settings.Text

    $conditions=Get-MeasurementConditions
    # Power is an experimental variable; keep machine identity limited to hardware/build.
    $conditions.Machine="$($hw.CPU)|$($hw.GPUs -join '|')|$($hw.Build)|$($hw.RamGB)"
    Start-UIEngineOperation 'capture-native' @{ProcessId=$selected.PID;StartTicks=$selected.StartTicks;Duration=[int]$script:SessionDuration.SelectedItem;Group=$Group;Conditions=$conditions}
}
function Complete-ExperienceOperation($Result){
    if($Result.Error){
        Set-ExperienceMessage (Get-Locale $Result.Error)
        $script:ExperienceHeroStatus.Text=Get-Locale $Result.Error
        if($Result.Kind -eq 'session-end'){$script:GameSessionActive=$false;$script:CloseAfterSession=$false;$script:SessionEndQueued=$false}
        Update-ExperienceSession;return
    }
    switch($Result.Kind){
        'product-scan' {$script:GamingSnapshot=$Result.Data.Snapshot;Update-ExperienceHome;if(-not $script:SelectedGame -and $script:GamingSnapshot.Library.Games.Count){Select-ExperienceGame $script:GamingSnapshot.Library.Games[0]}}
        'session-start' {
            $script:GameSessionActive=$true;$script:SessionStatusOverride=$null;$script:SessionObserved=$false;$script:GameLastSeen=[datetime]::UtcNow;$script:SessionStartData=$Result.Data.Session
            $script:SessionStatusText.Text=Get-Locale 'XP_SESSION_ACTIVE';Launch-ExperienceGame
        }
        'session-end' {
            $script:GameSessionActive=$false;$script:SessionEndQueued=$false
            $script:SessionStatusOverride=if($Result.FailCount){Get-Locale 'SESSION_RECOVERY_PENDING'}else{Get-Locale 'XP_SESSION_FINISHED'};$script:SessionStatusText.Text=$script:SessionStatusOverride
            $report=[ordered]@{Version=1;Game=$(if($script:SelectedGame){$script:SelectedGame.Name}else{''});Goal=$script:GamingGoal;Started=$script:SessionStartData;EndedUtc=[datetime]::UtcNow.ToString('o');Restored=$Result.Data.Recovery.Reverted;Pending=$Result.Data.Recovery.Failed;CausalPerformanceClaim=$false}
            $dir=Join-Path $script:ProfDir 'Sessions';New-Item -ItemType Directory -Path $dir -Force | Out-Null;$report | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $dir ([guid]::NewGuid().ToString('N')+'.json')) -Encoding UTF8
            $script:SessionReports.Add($report)
            if($script:CloseAfterSession -and -not $Result.FailCount){$script:CloseAfterSession=$false;$win.Close()}
        }
        'game-config-apply' {Set-ExperienceMessage (Get-Locale 'GAME_CONFIG_APPLIED')}
        'game-config-revert' {Set-ExperienceMessage (Get-Locale $(if($Result.FailCount){'SESSION_RECOVERY_PENDING'}else{'GAME_CONFIG_RESTORED'}))}
        'capture-native' {if($Result.Cancelled){Set-ExperienceMessage (Get-Locale 'XP_CAPTURE_CANCELLED')}else{Complete-MeasurementImport $Result;Set-ExperienceMessage (Get-Locale 'XP_CAPTURE_SAVED')}}
    }
    Update-ExperienceSession
}
# Read-only monitor runs outside WPF; timer only presents completed samples.
$script:ExperienceMonitor=[hashtable]::Synchronized(@{Run=$true;Game=$null;Sample=$null})
$script:ExperienceMonitorCode={param($store)
    while($store.Run){
        $game=$store.Game;$found=@();$memory=$null
        if($game){
            $session=[Diagnostics.Process]::GetCurrentProcess().SessionId;$root=([IO.Path]::GetFullPath($game.InstallDir)).TrimEnd('\')+'\'
            foreach($process in @(Get-Process -ErrorAction SilentlyContinue)){
                try{
                    if($process.SessionId -ne $session -or $process.ProcessName -match '(?i)crashreport|anticheat|easyanticheat|beservice|launcher|unins'){continue}
                    $file=$process.MainModule.FileName
                    $match=if($game.Executable){$file -ieq $game.Executable}else{$file.StartsWith($root,[StringComparison]::OrdinalIgnoreCase)}
                    if($match){$found+=,[pscustomobject]@{PID=$process.Id;StartTicks=$process.StartTime.ToUniversalTime().Ticks;Executable=[IO.Path]::GetFileName($file);MemoryMB=[math]::Round($process.WorkingSet64/1MB)}}
                }catch{}
            }
            $store.Sample=@{GameKey=$game.Key;Processes=@($found | Sort-Object MemoryMB -Descending);Captured=[datetime]::UtcNow}
        }
        Start-Sleep -Seconds 2
    }
}
$script:GameSessionTimer=New-Object Windows.Threading.DispatcherTimer;$script:GameSessionTimer.Interval=[TimeSpan]::FromSeconds(2)
$script:GameSessionTimer.Add_Tick({
    $sample=$script:ExperienceMonitor.Sample
    if($sample -and $script:SelectedGame -and $sample.GameKey -eq $script:SelectedGame.Key){
        $old=if($script:SessionProcessPicker.SelectedItem){$script:SessionProcessPicker.SelectedItem.Tag.PID}else{0}
        $script:SessionProcessPicker.Items.Clear()
        foreach($process in $sample.Processes){$entry=New-Object Windows.Controls.ComboBoxItem;$entry.Content=$process.Executable+' · PID '+$process.PID;$entry.Tag=$process;[void]$script:SessionProcessPicker.Items.Add($entry);if($process.PID -eq $old){$script:SessionProcessPicker.SelectedItem=$entry}}
        if(-not $script:SessionProcessPicker.SelectedItem -and $script:SessionProcessPicker.Items.Count){$script:SessionProcessPicker.SelectedIndex=0}
        if($script:GameSessionActive){
            if($sample.Processes.Count){$script:SessionObserved=$true;$script:GameLastSeen=[datetime]::UtcNow;$script:SessionStatusText.Text=(Get-Locale 'XP_PLAYING') -f $script:SelectedGame.Name}
            elseif($script:SessionObserved -and ([datetime]::UtcNow-$script:GameLastSeen).TotalSeconds -gt 30){$script:SessionEndQueued=$true}
        }
        Update-ExperienceSession
    }
    if($script:SessionEndQueued -and -not $script:OperationBusy){$script:SessionEndQueued=$false;Start-UIEngineOperation 'session-end'}
})
$win.Add_Loaded({
    if($env:ISOMETRIA_NOSHOW -ne '1' -and -not $env:ISOMETRIA_RENDER){Start-BackgroundTask $script:ExperienceMonitorCode $script:ExperienceMonitor;$script:GameSessionTimer.Start();Refresh-Experience}
})
$win.Add_Closed({$script:ExperienceMonitor.Run=$false})
$navMap['__library']=New-NavItem '__library' ([string][char]0xE8F1) (Get-Locale 'XP_LIBRARY')
$navMap['__session']=New-NavItem '__session' ([string][char]0xE7FC) (Get-Locale 'XP_SESSION')
$side.Children.Clear();[void]$side.Children.Add($navEyebrow)
foreach($key in @('__home','__library','__session','','__measure','__network','__cleaner','__history')){[void]$side.Children.Add($navMap[$key]);if($key -eq ''){[void]$side.Children.Add($script:TunerSubmenu)}}
# The old utility/profile pages remain available from the expert menu.
[void]$menuSP.Children.Add((New-MenuItem (Get-Locale 'UI_GAMES_NAV') {Set-CategoryFilter '__games'}))
$homeSP.Children.Clear()
foreach($section in @($xpHero,$goalBar,$xpGamesHeading,$script:ExperienceHomeLibrary,$metricGrid,$xpRecommendationsHeading,$script:ExperienceRecommendations)){[void]$homeSP.Children.Add($section)}
Update-ExperienceHome;Update-ExperienceLibrary;Update-ExperienceSession

function Show-GameGraphicsDialog {
    if(-not $script:SelectedGame -or $script:OperationBusy){return}
    $id=Get-GameConfigId $script:SelectedGame
    if(-not $id){Set-ExperienceMessage (Get-Locale 'GAME_CONFIG_UNSUPPORTED');return}
    if($script:GameSessionActive -or @(Get-GamingProcesses $script:SelectedGame).Count){Set-ExperienceMessage (Get-Locale 'GAME_CONFIG_RUNNING');return}
    $location=Find-GameConfig $id
    if(-not $location){Set-ExperienceMessage (Get-Locale 'GAME_CONFIG_MISSING');return}
    $dialog=New-Object Windows.Window;$dialog.Title=Get-Locale 'XP_GAME_SETTINGS';$dialog.Width=780;$dialog.Height=620;$dialog.Owner=$win;$dialog.WindowStartupLocation='CenterOwner';$dialog.Background=B $Palette.Bg;$dialog.Resources=$win.Resources;Apply-DarkThemeToWindow $dialog
    $grid=New-Object Windows.Controls.Grid;$grid.Margin='24';foreach($height in @('Auto','*','Auto')){$row=New-Object Windows.Controls.RowDefinition;$row.Height=[Windows.GridLengthConverter]::new().ConvertFromString($height);$grid.RowDefinitions.Add($row)}
    $heading=New-Object Windows.Controls.StackPanel
    [void]$heading.Children.Add((New-ExperienceTitle ($script:SelectedGame.Name+' / '+(Get-Locale 'XP_GAME_SETTINGS')) 24))
    [void]$heading.Children.Add((New-WorkflowText (Get-Locale 'XP_GAME_SETTINGS_DESC') 12))
    $bar=New-Object Windows.Controls.WrapPanel;$preset=New-Object Windows.Controls.ComboBox;$preset.Width=220;$preset.Margin='0,0,14,12';foreach($name in @('Competitive','Balanced','Quality')){[void]$preset.Items.Add($name)};$preset.SelectedIndex=1
    $cap=New-Object Windows.Controls.ComboBox;$cap.Width=140;$cap.Margin='0,0,14,12';foreach($fps in @(60,120,144,165,240,360)){$null=$cap.Items.Add($fps)};$cap.SelectedItem=144
    [void]$bar.Children.Add($preset);[void]$bar.Children.Add($cap)
    $review=New-ChButton -Text (Get-Locale 'XP_REVIEW') -W 160;[void]$bar.Children.Add($review);[void]$heading.Children.Add($bar);[void]$grid.Children.Add($heading)
    $details=New-Object Windows.Controls.StackPanel;$scroll=New-Object Windows.Controls.ScrollViewer;$scroll.Content=$details;$scroll.VerticalScrollBarVisibility='Auto';[Windows.Controls.Grid]::SetRow($scroll,1);[void]$grid.Children.Add($scroll)
    $apply=New-ChButton -Text (Get-Locale 'UI_BTN_APPLY') -W 210 -Primary;$apply.IsEnabled=$false;$apply.Tag.Window=$dialog;$apply.Tag.Details=$details
    $script:GraphicsPendingPlan=$null;$script:GraphicsConfirmed=$false
    $review.Tag=@{Preset=$preset;Cap=$cap;Details=$details;Apply=$apply;GameId=$id}
    $review.Add_Click({
        $data=$args[0].Tag;$data.Details.Children.Clear()
        try{
            $plan=New-GameConfigPlan $data.GameId ([string]$data.Preset.SelectedItem) ([int]$data.Cap.SelectedItem);$script:GraphicsPendingPlan=$plan
            foreach($entry in $plan.Rows){$name=($entry.Key -split '\|',2)[1];[void]$data.Details.Children.Add((New-WorkflowText ($name+': '+$(if($entry.Existed){$entry.Before}else{'—'})+'  →  '+$entry.After) 13 $Palette.Text))}
            $data.Apply.IsEnabled=$plan.Changes.Count -gt 0
        }catch{[void]$data.Details.Children.Add((New-WorkflowText (Get-Locale $_.Exception.Message) 12 $RiskColor.Medium));$data.Apply.IsEnabled=$false}
    })
    $preset.Tag=$apply;$cap.Tag=$apply;$preset.Add_SelectionChanged({$args[0].Tag.IsEnabled=$false});$cap.Add_SelectionChanged({$args[0].Tag.IsEnabled=$false})
    $apply.Add_Click({$script:GraphicsConfirmed=$true;$args[0].Tag.Window.Close()});[Windows.Controls.Grid]::SetRow($apply,2);[void]$grid.Children.Add($apply)
    $dialog.Content=$grid;$review.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent));[void]$dialog.ShowDialog()
    if($script:GraphicsConfirmed -and $script:GraphicsPendingPlan){$plan=$script:GraphicsPendingPlan;Start-UIEngineOperation 'game-config-apply' @{GameKey=$script:SelectedGame.Key;GameId=$plan.GameId;Preset=$plan.Preset;FrameCap=$plan.FrameCap;SourceHash=$plan.SourceHash}}
}

function Test-ExperienceUI {
    $savedStart=(Get-Item Function:Start-UIEngineOperation).ScriptBlock
    $savedLaunch=(Get-Item Function:Start-GameFromLibrary).ScriptBlock
    $savedPrefs=(Get-Item Function:Read-GamePreparation).ScriptBlock
    $savedSave=(Get-Item Function:Save-GamePreparation).ScriptBlock
    $oldSnapshot=$script:GamingSnapshot;$oldGame=$script:SelectedGame;$oldGoal=$script:GamingGoal
    try{
        Set-Item Function:Start-UIEngineOperation {param($Kind,$Payload) $script:ExperienceTestRequest=@{Kind=$Kind;Payload=$Payload}}
        Set-Item Function:Start-GameFromLibrary {param($Game) $script:ExperienceTestLaunch=$Game.Key}
        Set-Item Function:Read-GamePreparation {return $null}
        Set-Item Function:Save-GamePreparation {param($File,$GameKey,$Goal,$Background,$PowerBoost) $script:ExperienceTestSaved=$GameKey}
        $fixture=[pscustomobject]@{Key='steam:123';Name='UI fixture';Platform='Steam';PlatformId='123';LaunchTarget='steam://rungameid/123';InstallDir='C:\UIFixture';Executable='';ArtPath=''}
        $script:GamingSnapshot=[pscustomobject]@{Library=@{Games=@($fixture)};Recommendations=@();CPUPercent=25;Ram=@{TotalGB=16;UsedGB=8;PctUsed=50};Background=@(@{Name='chrome.exe';MemoryMB=100});PowerBoostAvailable=$true;Context=@{Power='AC';Hardware=@{IsLaptop=$false}}}
        Update-ExperienceHome
        Set-CategoryFilter '__library'
        if($experienceLibrary.Visibility -ne 'Visible' -or $script:ExperienceLibraryTiles.Children.Count -ne 1){throw 'UI product: library navigation failed'}
        Select-ExperienceGame $fixture;Set-CategoryFilter '__session'
        if($script:SessionGameTitle.Text -ne 'UI fixture' -or -not $script:SessionPrepareButton.IsEnabled){throw 'UI product: selection did not enable preparation'}
        $script:SessionPrepareButton.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
        if($script:ExperienceTestRequest.Kind -ne 'session-start' -or $script:ExperienceTestSaved -ne $fixture.Key -or $script:ExperienceTestRequest.Payload.BackgroundNames -notcontains 'chrome.exe'){throw 'UI product: prepare action not wired'}
        Complete-ExperienceOperation ([pscustomobject]@{Kind='session-start';Error='';Data=@{Session=@{Changes=1}};FailCount=0})
        if(-not $script:GameSessionActive -or $script:ExperienceTestLaunch -ne $fixture.Key -or $script:SessionPrepareButton.IsEnabled){throw 'UI product: prepared session did not launch through desktop broker'}
        $oldGoal=$script:GamingGoal
        $script:ExperienceGoalButtons.Streaming.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
        if($script:GamingGoal -ne $oldGoal){throw 'UI product: active session goal changed'}
        $script:SessionStopButton.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
        if($script:ExperienceTestRequest.Kind -ne 'session-end'){throw 'UI product: restoration action not wired'}
        $script:GameSessionActive=$false
        $entry=New-Object Windows.Controls.ComboBoxItem;$entry.Tag=@{PID=123;StartTicks=456};$entry.Content='fixture';[void]$script:SessionProcessPicker.Items.Add($entry);$script:SessionProcessPicker.SelectedItem=$entry
        $script:SessionCaptureFields.Scenario.Text='Repeatable route';$script:SessionCaptureFields.Settings.Text='1080p';Start-ExperienceCapture 'Baseline'
        if($script:ExperienceTestRequest.Kind -ne 'capture-native' -or $script:ExperienceTestRequest.Payload.ProcessId -ne 123 -or $script:ExperienceTestRequest.Payload.Conditions.Game -ne 'UI fixture'){throw 'UI product: capture action not wired'}
        $script:SearchText='__none__';Set-CategoryFilter '__library'
        if($script:ExperienceLibraryTiles.Children.Count -ne 0){throw 'UI product: game search mismatch'}
        Write-Host 'UI PRODUCT: library, selection, preparation, launch broker, active goal guard, restoration, capture conditions and search OK (fake operations)'
    }finally{
        Set-Item Function:Start-UIEngineOperation $savedStart;Set-Item Function:Start-GameFromLibrary $savedLaunch;Set-Item Function:Read-GamePreparation $savedPrefs;Set-Item Function:Save-GamePreparation $savedSave
        $script:GamingSnapshot=$oldSnapshot;$script:SelectedGame=$oldGame;$script:GamingGoal=$oldGoal;$script:GameSessionActive=$false
        $script:SessionProcessPicker.Items.Clear();$script:SearchText='';Update-ExperienceHome;Update-ExperienceSession
    }
}
