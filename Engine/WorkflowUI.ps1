# Guided workflows; imported only after the main WPF controls are constructed.
function New-WorkflowText([string]$Text,[double]$Size=12,[string]$Color=$Palette.TextDim,[string]$Margin='0,0,0,12'){
    $tx=New-Object Windows.Controls.TextBlock;$tx.Text=$Text;$tx.FontSize=$Size;$tx.Foreground=B $Color;$tx.TextWrapping='Wrap';$tx.LineHeight=$Size*1.55;$tx.Margin=$Margin
    return $tx
}
function New-WorkflowPage([string]$Title,[string]$Description){
    $panel=New-Panel
    $scrollView=New-Object Windows.Controls.ScrollViewer;$scrollView.VerticalScrollBarVisibility='Auto';$scrollView.HorizontalScrollBarVisibility='Disabled';$scrollView.Margin='22,20,18,20'
    $stack=New-Object Windows.Controls.StackPanel;$scrollView.Content=$stack;[void]$panel.Children.Add($scrollView)
    [void]$stack.Children.Add((New-WorkflowText $Title 26 $Palette.Text))
    [void]$stack.Children.Add((New-WorkflowText $Description 12 $Palette.TextDim '0,0,0,24'))
    return @{Panel=$panel;Stack=$stack}
}
function New-PlanDialog($Plan){
    $dialog=New-Object Windows.Window;$dialog.Title=Get-Locale 'UI_PLAN_TITLE';$dialog.Width=920;$dialog.Height=740;$dialog.MinWidth=640;$dialog.MinHeight=440;$dialog.Owner=$win;$dialog.WindowStartupLocation='CenterOwner'
    $area=[Windows.SystemParameters]::WorkArea;$dialog.MaxHeight=[math]::Max(400,$area.Height-32);$dialog.MaxWidth=[math]::Max(640,$area.Width-32)
    $dialog.Background=B $Palette.Bg;$dialog.FontFamily='Segoe UI';$dialog.Resources=$win.Resources;Apply-DarkThemeToWindow $dialog
    $grid=New-Object Windows.Controls.Grid;$grid.Margin='24'
    foreach($height in @('Auto','*','Auto')){$row=New-Object Windows.Controls.RowDefinition;$row.Height=[Windows.GridLengthConverter]::new().ConvertFromString($height);$grid.RowDefinitions.Add($row)}
    $heading=New-Object Windows.Controls.StackPanel
    [void]$heading.Children.Add((New-WorkflowText (Get-Locale 'UI_PLAN_TITLE') 26 $Palette.Text))
    [void]$heading.Children.Add((New-WorkflowText ((Get-Locale 'UI_PLAN_COUNT') -f $Plan.Items.Count,$Plan.Blocked,$Plan.Context.Build,$Plan.Context.Power) 12 $Palette.Accent))
    [void]$heading.Children.Add((New-WorkflowText (Get-Locale 'UI_PLAN_SUB')))
    [void]$grid.Children.Add($heading)
    $body=New-Object Windows.Controls.StackPanel
    [void]$body.Children.Add((New-WorkflowText (Get-Locale 'POLICY_UNMEASURED') 12 $RiskColor.Medium))
    [void]$body.Children.Add((New-WorkflowText (Get-Locale 'UI_PLAN_PROTECTED') 11))
    foreach($conflict in $Plan.Conflicts){[void]$body.Children.Add((New-WorkflowText (Get-Locale $conflict) 13 $RiskColor.Danger))}
    if($Plan.Overlaps.Count){[void]$body.Children.Add((New-WorkflowText (Get-Locale 'UI_PLAN_OVERLAP') 12 $RiskColor.Medium))}
    foreach($item in $Plan.Items){
        $card=New-Object Windows.Controls.Border;$card.Background=B $Palette.Card;$card.BorderBrush=B $Palette.Divider;$card.BorderThickness=1;$card.CornerRadius=12;$card.Padding='18';$card.Margin='0,0,0,12'
        $stack=New-Object Windows.Controls.StackPanel
        [void]$stack.Children.Add((New-WorkflowText (Get-TweakLabel $item.Tweak) 16 $Palette.Text '0,0,0,8'))
        [void]$stack.Children.Add((New-WorkflowText ((Get-Locale ('UI_RISK_'+$item.Tweak.Risk.ToUpperInvariant()))) 10 $RiskColor[$item.Tweak.Risk] '0,0,0,10'))
        foreach($reason in $item.Eligibility.Reasons){[void]$stack.Children.Add((New-WorkflowText (Get-Locale $reason) 12 $RiskColor.Danger))}
        if($item.Restart){[void]$stack.Children.Add((New-WorkflowText (Get-Locale 'UI_PLAN_RESTART') 11 $RiskColor.Medium))}
        foreach($resource in $item.Resources){
            $target=$resource.Target
            if($resource.Kind -eq 'action'){
                $translated=Get-Locale ('PLAN_ACTION_'+$resource.Target)
                if($translated -notlike 'PLAN_ACTION_*'){$target=$translated}else{$target=Get-TweakLabel $item.Tweak}
            }
            [void]$stack.Children.Add((New-WorkflowText $target 11 $Palette.TextDim '0,5,0,2'))
            $before=if(-not $resource.Readable){Get-Locale 'UI_PLAN_UNKNOWN'}elseif($resource.Kind -eq 'reg' -and -not $resource.Existed){Get-Locale 'UI_PLAN_ABSENT'}else{Format-BAValue $resource.Before}
            $after=if($resource.Exact){Format-BAValue $resource.After}else{Get-Locale 'UI_PLAN_DYNAMIC'}
            [void]$stack.Children.Add((New-WorkflowText ("$before  →  $after") 12 $Palette.Text '0,0,0,8'))
        }
        $card.Child=$stack;[void]$body.Children.Add($card)
    }
    $scroller=New-Object Windows.Controls.ScrollViewer;$scroller.Content=$body;$scroller.VerticalScrollBarVisibility='Auto';$scroller.HorizontalScrollBarVisibility='Disabled';$scroller.Margin='0,4,0,14'
    [Windows.Controls.Grid]::SetRow($scroller,1);[void]$grid.Children.Add($scroller)
    $footer=New-Object Windows.Controls.StackPanel
    if(-not $Plan.CanApply){[void]$footer.Children.Add((New-WorkflowText (Get-Locale 'UI_PLAN_BLOCKED') 12 $RiskColor.Danger))}
    $bar=New-Object Windows.Controls.WrapPanel
    $backup=New-ChButton -Text (Get-Locale 'UI_PLAN_BACKUP') -W 200
    $cancel=New-ChButton -Text (Get-Locale 'UI_MSG_REVERT_SEL_CANCEL') -W 110;$cancel.IsCancel=$true
    $apply=New-ChButton -Text (Get-Locale 'UI_BTN_APPLY') -W 200 -Primary;$apply.IsEnabled=$Plan.CanApply
    foreach($button in @($backup,$cancel,$apply)){$button.Tag.Window=$dialog;[void]$bar.Children.Add($button)}
    $apply.Tag.CanApply=$Plan.CanApply
    $backup.Add_Click({$script:PlanDecision='backup';$args[0].Tag.Window.Close()})
    $cancel.Add_Click({$script:PlanDecision='cancel';$args[0].Tag.Window.Close()})
    $apply.Add_Click({if($args[0].Tag.CanApply){$script:PlanDecision='apply';$args[0].Tag.Window.Close()}})
    [void]$footer.Children.Add($bar);[Windows.Controls.Grid]::SetRow($footer,2);[void]$grid.Children.Add($footer)
    $dialog.Content=$grid;$dialog.Tag=@{Apply=$apply;Plan=$Plan}
    return $dialog
}
function Show-OptimizationPlan($Plan){
    $script:PlanDecision='cancel';$dialog=New-PlanDialog $Plan
    [void]$dialog.ShowDialog()
    if($script:PlanDecision -eq 'backup'){Start-UIEngineOperation 'backup';return $false}
    return ($script:PlanDecision -eq 'apply' -and $Plan.CanApply)
}
# Guided status on the home page.
$guided=New-WorkflowText (Get-Locale 'UI_GUIDED_FLOW') 12 $Palette.Accent '0,0,0,18'
$homeSP.Children.Insert(1,$guided)
# Measurement page.
$page=New-WorkflowPage (Get-Locale 'UI_MEASURE_TITLE') (Get-Locale 'UI_MEASURE_SUB')
$measurePanel=$page.Panel;$measurePanel.Visibility='Collapsed';$measureSP=$page.Stack;[void]$hostGrid.Children.Add($measurePanel)
$script:MeasurementBaseline=New-Object 'System.Collections.Generic.List[object]'
$script:MeasurementAfter=New-Object 'System.Collections.Generic.List[object]'
$script:MeasurementReport=$null
$script:MeasurementInputs=@{}
foreach($field in @(@{Key='Game';Locale='UI_MEASURE_GAME'},@{Key='Scenario';Locale='UI_MEASURE_SCENE'},@{Key='Settings';Locale='UI_MEASURE_SETTINGS'})){
    [void]$measureSP.Children.Add((New-WorkflowText (Get-Locale $field.Locale) 11 $Palette.TextDim '0,0,0,6'))
    $box=New-Object Windows.Controls.TextBox;$box.Background=B $Palette.Panel;$box.Foreground=B $Palette.Text;$box.BorderBrush=B $Palette.Divider;$box.BorderThickness=1;$box.Padding='12,10';$box.Margin='0,0,0,14';$box.MaxLength=240
    [Windows.Automation.AutomationProperties]::SetName($box,(Get-Locale $field.Locale))
    $script:MeasurementInputs[$field.Key]=$box;[void]$measureSP.Children.Add($box)
}
$measureBar=New-Object Windows.Controls.WrapPanel
foreach($group in @('Baseline','After')){
    $button=New-ChButton -Text (Get-Locale $(if($group -eq 'Baseline'){'UI_MEASURE_BASE'}else{'UI_MEASURE_AFTER'})) -W 210
    $button.Tag.Group=$group;$button.Add_Click({Import-MeasurementFiles $args[0].Tag.Group});[void]$measureBar.Children.Add($button)
}
$compare=New-ChButton -Text (Get-Locale 'UI_MEASURE_COMPARE') -W 185 -Primary
$reset=New-ChButton -Text (Get-Locale 'UI_MEASURE_RESET') -W 175
$export=New-ChButton -Text (Get-Locale 'UI_MEASURE_EXPORT') -W 200
foreach($button in @($compare,$reset,$export)){[void]$measureBar.Children.Add($button)}
[void]$measureSP.Children.Add($measureBar)
$script:MeasurementCount=New-WorkflowText '' 12 $Palette.Accent '0,12,0,14';[void]$measureSP.Children.Add($script:MeasurementCount)
$measureResultCard=New-Object Windows.Controls.Border;$measureResultCard.Background=B $Palette.Card;$measureResultCard.BorderBrush=B $Palette.Divider;$measureResultCard.BorderThickness=1;$measureResultCard.CornerRadius=12;$measureResultCard.Padding='22'
$script:MeasurementResult=New-WorkflowText (Get-Locale 'UI_MEASURE_EMPTY') 14 $Palette.Text '0'
$measureResultCard.Child=$script:MeasurementResult;[void]$measureSP.Children.Add($measureResultCard)
function Update-MeasurementView {
    $script:MeasurementCount.Text=(Get-Locale 'UI_MEASURE_COUNTS') -f $script:MeasurementBaseline.Count,$script:MeasurementAfter.Count
    $compare.IsEnabled=($script:MeasurementBaseline.Count -gt 0 -and $script:MeasurementAfter.Count -gt 0)
    $export.IsEnabled=($null -ne $script:MeasurementReport)
    if(-not $script:MeasurementReport -and ($script:MeasurementBaseline.Count+$script:MeasurementAfter.Count) -gt 0){$script:MeasurementResult.Text=Get-Locale 'UI_MEASURE_READY'}
    foreach($input in $script:MeasurementInputs.Values){$input.IsEnabled=($script:MeasurementBaseline.Count+$script:MeasurementAfter.Count -eq 0)}
}
function Get-MeasurementConditions {
    $identity="$($hw.CPU)|$($hw.GPUs -join '|')|$($hw.RamGB)|$($hw.Build)|$(Get-AcPowerState)"
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$machine=[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($identity))).Replace('-','')}finally{$sha.Dispose()}
    return @{Game=$script:MeasurementInputs.Game.Text;Scenario=$script:MeasurementInputs.Scenario.Text;Settings=$script:MeasurementInputs.Settings.Text;Machine=$machine}
}
function Import-MeasurementFiles([string]$Group){
    if($script:OperationBusy){return}
    $conditions=Get-MeasurementConditions
    foreach($key in @('Game','Scenario','Settings')){if([string]::IsNullOrWhiteSpace($conditions[$key])){Show-ThemedMessage (Get-Locale 'UI_MEASURE_TITLE') (Get-Locale 'MEASURE_CONDITIONS');return}}
    $picker=New-Object Microsoft.Win32.OpenFileDialog;$picker.Filter='PresentMon CSV (*.csv)|*.csv';$picker.Multiselect=$true
    if($picker.ShowDialog() -ne $true){return}
    Start-UIEngineOperation 'measure-import' @{Files=@($picker.FileNames);Group=$Group;Conditions=$conditions}
}
function Show-CaptureStreamChoice($Choice){
    $dialog=New-Object Windows.Window;$dialog.Title=Get-Locale 'UI_STREAM_TITLE';$dialog.Width=700;$dialog.Height=260;$dialog.Owner=$win;$dialog.WindowStartupLocation='CenterOwner';$dialog.Background=B $Palette.Bg;$dialog.Resources=$win.Resources;Apply-DarkThemeToWindow $dialog
    $stack=New-Object Windows.Controls.StackPanel;$stack.Margin='22'
    [void]$stack.Children.Add((New-WorkflowText ((Get-Locale 'UI_STREAM_DESC') -f $Choice.FileName) 13 $Palette.Text))
    $selector=New-Object Windows.Controls.ComboBox;$selector.Margin='0,4,0,20';$selector.Padding='8';$selector.MaxDropDownHeight=260
    foreach($stream in $Choice.Streams){$entry=New-Object Windows.Controls.ComboBoxItem;$entry.Content="$($stream.Application) / PID $($stream.PID) / $($stream.SwapChain) / $($stream.Frames) frames";$entry.Tag=$stream.Key;[void]$selector.Items.Add($entry)}
    $selector.SelectedIndex=0;[void]$stack.Children.Add($selector)
    $button=New-ChButton -Text (Get-Locale 'UI_STREAM_CONFIRM') -W 240 -Primary;$button.Tag.Window=$dialog;$button.Tag.Selector=$selector
    $script:ChosenCaptureStream=$null
    $button.Add_Click({$script:ChosenCaptureStream=$args[0].Tag.Selector.SelectedItem.Tag;$args[0].Tag.Window.Close()})
    [void]$stack.Children.Add($button);$dialog.Content=$stack;[void]$dialog.ShowDialog()
    return $script:ChosenCaptureStream
}
function Complete-MeasurementImport($Result){
    if($Result.Data.Choices -and @($Result.Data.Choices).Count -gt 0){
        $request=$Result.Data.Request
        if(-not $request.StreamSelections){$request.StreamSelections=@{}}
        foreach($choice in $Result.Data.Choices){
            $chosen=Show-CaptureStreamChoice $choice
            if(-not $chosen){return}
            $request.StreamSelections[$choice.SourceHash]=$chosen
        }
        # Enqueue after the current operation has disposed its runspace and restored controls.
        $script:PendingMeasurementRequest=$request
        [void]$win.Dispatcher.BeginInvoke([Action]{
            if($script:PendingMeasurementRequest){$request=$script:PendingMeasurementRequest;$script:PendingMeasurementRequest=$null;Start-UIEngineOperation 'measure-import' $request}
        })
        return
    }
    if(@($Result.Data.Captures).Count -eq 0){return}
    $existing=@{};foreach($capture in @($script:MeasurementBaseline.ToArray())+@($script:MeasurementAfter.ToArray())){$existing[$capture.SourceHash]=$true}
    foreach($capture in @($Result.Data.Captures)){
        if($existing.ContainsKey($capture.SourceHash)){Show-ThemedMessage (Get-Locale 'UI_MEASURE_TITLE') (Get-Locale 'MEASURE_DUPLICATE');return}
        $existing[$capture.SourceHash]=$true
    }
    foreach($capture in @($Result.Data.Captures)){
        if($Result.Data.Group -eq 'Baseline'){$script:MeasurementBaseline.Add($capture)}else{$script:MeasurementAfter.Add($capture)}
    }
    $script:MeasurementReport=$null;$script:MeasurementResult.Text=Get-Locale 'UI_MEASURE_EMPTY';Update-MeasurementView
}
$compare.Add_Click({
    try{
        $report=Compare-FrameCaptures -Baseline $script:MeasurementBaseline.ToArray() -After $script:MeasurementAfter.ToArray()
        $script:MeasurementReport=$report
        $script:MeasurementResult.Text=(Get-Locale 'UI_MEASURE_RESULT') -f $report.Baseline.AverageFPS,$report.After.AverageFPS,$report.FPSDeltaPercent,$report.Baseline.Low1FPS,$report.After.Low1FPS,$report.Baseline.P99Ms,$report.After.P99Ms,(Get-Locale $report.Conclusion),$report.Metric
        Update-MeasurementView
    }catch{Show-ThemedMessage (Get-Locale 'UI_MEASURE_TITLE') (Get-Locale $_.Exception.Message)}
})
$reset.Add_Click({$script:MeasurementBaseline.Clear();$script:MeasurementAfter.Clear();$script:MeasurementReport=$null;$script:MeasurementResult.Text=Get-Locale 'UI_MEASURE_EMPTY';Update-MeasurementView})
$export.Add_Click({
    if(-not $script:MeasurementReport){return}
    $picker=New-Object Microsoft.Win32.SaveFileDialog;$picker.Filter='JSON (*.json)|*.json';$picker.FileName='ISOMETRY-measurement.json'
    if($picker.ShowDialog() -eq $true){$script:MeasurementReport | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $picker.FileName -Encoding UTF8;Write-Console (Get-Locale 'UI_MEASURE_EXPORT_DONE')}
})
Update-MeasurementView
# Game profiles contain executable basenames and selected IDs; no game is launched.
$page=New-WorkflowPage (Get-Locale 'UI_GAMES_TITLE') (Get-Locale 'UI_GAMES_SUB')
$gamesPanel=$page.Panel;$gamesPanel.Visibility='Collapsed';$gamesSP=$page.Stack;[void]$hostGrid.Children.Add($gamesPanel)
$script:GameProfileFile=Join-Path $script:ProfDir 'game_profiles.json'
$saveGame=New-ChButton -Text (Get-Locale 'UI_GAMES_SAVE') -W 310 -Primary;[void]$gamesSP.Children.Add($saveGame)
$script:GameProfileList=New-Object Windows.Controls.StackPanel;[void]$gamesSP.Children.Add($script:GameProfileList)
function Update-GameProfilesView {
    $script:GameProfileList.Children.Clear()
    try{$profiles=@(Read-GameProfiles $script:GameProfileFile)}catch{[void]$script:GameProfileList.Children.Add((New-WorkflowText $_.Exception.Message 12 $RiskColor.Medium));return}
    if($profiles.Count -eq 0){[void]$script:GameProfileList.Children.Add((New-WorkflowText (Get-Locale 'UI_GAMES_EMPTY') 13));return}
    foreach($profile in $profiles){
        $button=New-ChButton -Text ("$($profile.Executable) · $($profile.Ids.Count) / "+(Get-Locale 'UI_GAMES_LOAD')) -H 46
        $button.HorizontalAlignment='Stretch';$button.Tag.Profile=$profile
        $button.Add_Click({
            Update-CompatibilityControls
            $profile=$args[0].Tag.Profile
            foreach($cb in $checkboxes.Values){$cb.IsChecked=$false}
            foreach($id in $profile.Ids){if($checkboxes.ContainsKey($id) -and (Get-TweakEligibility $script:TweakById[$id] $script:Compatibility).Allowed){$checkboxes[$id].IsChecked=$true}}
            $script:ActiveProfileLabel=$profile.Executable;Update-Status;Set-CategoryFilter '__all'
        })
        [void]$script:GameProfileList.Children.Add($button)
    }
}
$saveGame.Add_Click({
    $ids=@(Get-SelectedIds)
    if($ids.Count -eq 0){Show-ThemedMessage (Get-Locale 'UI_GAMES_TITLE') (Get-Locale 'UI_GAMES_NEED_SELECTION');return}
    $picker=New-Object Microsoft.Win32.OpenFileDialog;$picker.Filter='Game executable (*.exe)|*.exe'
    if($picker.ShowDialog() -eq $true){
        try{
            $exe=[IO.Path]::GetFileName($picker.FileName)
            Save-GameProfile -Path $script:GameProfileFile -Executable $exe -Ids $ids
            Update-GameProfilesView;Write-Console ((Get-Locale 'UI_GAMES_SAVED') -f $exe)
        }catch{Show-ThemedMessage (Get-Locale 'UI_GAMES_TITLE') $_.Exception.Message}
    }
})
Update-GameProfilesView
foreach($entry in @(@{Key='__measure';Icon=[char]0xE9D9;Locale='UI_MEASURE_NAV'},@{Key='__games';Icon=[char]0xE7FC;Locale='UI_GAMES_NAV'})){
    $navMap[$entry.Key]=New-NavItem $entry.Key ([string]$entry.Icon) (Get-Locale $entry.Locale)
    [void]$side.Children.Add($navMap[$entry.Key])
}
[void]$menuSP.Children.Add((New-MenuItem (Get-Locale 'UI_SUPPORT') {
    $picker=New-Object Microsoft.Win32.SaveFileDialog;$picker.Filter='JSON (*.json)|*.json';$picker.FileName='ISOMETRY-diagnostic.json'
    if($picker.ShowDialog() -eq $true){
        $diagnostic=New-SupportDiagnostic -Context $script:Compatibility -SelectedIds @(Get-SelectedIds) -Records $script:UiRecords
        $diagnostic | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $picker.FileName -Encoding UTF8
        Write-Console (Get-Locale 'UI_SUPPORT_DESC')
    }
}))
