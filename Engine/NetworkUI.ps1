# Network Doctor: inspect -> measure -> review a scoped change.
$script:NetworkSnapshot=$null;$script:NetworkReport=$null;$script:NetworkDnsReport=$null
$netSP.Children.Clear()
[void]$netSP.Children.Add((New-ExperienceTitle (Get-Locale 'N_TITLE') 28))
[void]$netSP.Children.Add((New-WorkflowText (Get-Locale 'N_SUB') 13 $Palette.TextDim '0,8,0,20'))
$networkActions=New-Object Windows.Controls.WrapPanel
$script:NetworkRefreshButton=New-ExperienceAction (Get-Locale 'N_REFRESH') {Start-UIEngineOperation 'network-scan'} -Primary -Width 210
[void]$networkActions.Children.Add($script:NetworkRefreshButton)
[void]$networkActions.Children.Add((New-ExperienceAction (Get-Locale 'N_EXPORT') {
    if(-not $script:NetworkReport){$script:NetworkStatus.Text=Get-Locale 'NET_REPORT_MISSING';return}
    $picker=New-Object Microsoft.Win32.SaveFileDialog;$picker.Filter='JSON (*.json)|*.json';$picker.FileName='ISOMETRY-network.json'
    if($picker.ShowDialog() -eq $true){try{Export-NetworkReport $script:NetworkReport $picker.FileName;$script:NetworkStatus.Text=Get-Locale 'N_EXPORTED'}catch{$script:NetworkStatus.Text=$_.Exception.Message}}
} -Width 190))
[void]$netSP.Children.Add($networkActions)
$script:NetworkStatus=New-WorkflowText (Get-Locale 'N_INITIAL') 12 $Palette.Accent '0,6,0,18';[void]$netSP.Children.Add($script:NetworkStatus)
$script:NetworkAdapterPicker=New-Object Windows.Controls.ComboBox;$script:NetworkAdapterPicker.Margin='0,0,0,12';$script:NetworkAdapterPicker.MaxWidth=650;$script:NetworkAdapterPicker.HorizontalAlignment='Left';$script:NetworkAdapterPicker.MinWidth=320
[void]$netSP.Children.Add($script:NetworkAdapterPicker)
$networkConfigCard=New-ExperienceCard;$networkConfigCard.Padding='18'
$script:NetworkConfigText=New-WorkflowText (Get-Locale 'N_INITIAL') 12 $Palette.TextDim '0';$networkConfigCard.Child=$script:NetworkConfigText;[void]$netSP.Children.Add($networkConfigCard)
$script:NetworkAdapterPicker.Add_SelectionChanged({
    $item=$script:NetworkAdapterPicker.SelectedItem
    if($item){
        $a=$item.Tag;$unknown=Get-Locale 'N_UNKNOWN'
        $mtu=if($null -ne $a.MTU){$a.MTU}else{$unknown};$rss=if($null -ne $a.RSS){[string]$a.RSS}else{$unknown};$auto=if($script:NetworkSnapshot.AutoTuning){$script:NetworkSnapshot.AutoTuning}else{$unknown}
        $script:NetworkConfigText.Text=(Get-Locale 'N_CONFIG') -f $a.Description,$a.LinkSpeed,($a.DNS -join ', '),$mtu,$rss,$auto
    }
    $script:NetworkDnsApply.IsEnabled=$false
    $script:NetworkDnsButton.IsEnabled=$null -ne $item
})
[void]$netSP.Children.Add((New-ExperienceTitle (Get-Locale 'N_PATH_TITLE') 21))
[void]$netSP.Children.Add((New-WorkflowText (Get-Locale 'N_PATH_SUB') 12))
$pathActions=New-Object Windows.Controls.WrapPanel
$script:NetworkTarget=New-Object Windows.Controls.TextBox;$script:NetworkTarget.Text='1.1.1.1';$script:NetworkTarget.Width=230;$script:NetworkTarget.MaxLength=15;$script:NetworkTarget.MinHeight=42;$script:NetworkTarget.Padding='12,10';$script:NetworkTarget.Background=B $Palette.Panel;$script:NetworkTarget.BorderBrush=B $Palette.Divider;$script:NetworkTarget.BorderThickness=1;$script:NetworkTarget.Margin='0,0,14,10'
[void]$pathActions.Children.Add($script:NetworkTarget)
$script:NetworkDiagnoseButton=New-ExperienceAction (Get-Locale 'N_DIAGNOSE') {
    $target=$script:NetworkTarget.Text.Trim()
    if(-not (Test-NetworkIPv4 $target)){$script:NetworkStatus.Text=Get-Locale 'NET_PARAMS';return}
    Start-UIEngineOperation 'network-diagnose' @{Target=$target}
} -Primary -Width 230
[void]$pathActions.Children.Add($script:NetworkDiagnoseButton);[void]$netSP.Children.Add($pathActions)
$script:NetworkPathResults=New-Object Windows.Controls.StackPanel;[void]$netSP.Children.Add($script:NetworkPathResults)
[void]$netSP.Children.Add((New-ExperienceTitle (Get-Locale 'N_DNS_TITLE') 21))
[void]$netSP.Children.Add((New-WorkflowText (Get-Locale 'N_DNS_SUB') 12))
$script:NetworkDnsButton=New-ExperienceAction (Get-Locale 'N_DNS_TEST') {
    if(-not $script:NetworkAdapterPicker.SelectedItem){$script:NetworkStatus.Text=Get-Locale 'NET_ADAPTER_GONE';return}
    Start-UIEngineOperation 'network-dns' @{InterfaceIndex=$script:NetworkAdapterPicker.SelectedItem.Tag.Index}
} -Width 240
$script:NetworkDnsButton.HorizontalAlignment='Left';$script:NetworkDnsButton.IsEnabled=$false
[void]$netSP.Children.Add($script:NetworkDnsButton)
$script:NetworkDnsResults=New-Object Windows.Controls.StackPanel;[void]$netSP.Children.Add($script:NetworkDnsResults)
$dnsChoiceBar=New-Object Windows.Controls.WrapPanel;$dnsChoiceBar.Margin='0,10,0,18'
$script:NetworkDnsPicker=New-Object Windows.Controls.ComboBox;$script:NetworkDnsPicker.Width=300;$script:NetworkDnsPicker.IsEnabled=$false;$script:NetworkDnsPicker.Margin='0,0,14,10';[void]$dnsChoiceBar.Children.Add($script:NetworkDnsPicker)
$script:NetworkDnsApply=New-ExperienceAction (Get-Locale 'N_DNS_APPLY') {
    $item=$script:NetworkDnsPicker.SelectedItem;$adapter=$script:NetworkAdapterPicker.SelectedItem
    if(-not $item -or -not $item.Tag.Eligible -or -not $adapter -or $script:NetworkDnsReport.InterfaceIndex -ne $adapter.Tag.Index){return}
    $message=(Get-Locale 'N_DNS_CONFIRM') -f $adapter.Tag.Name,($item.Tag.Servers -join ', ')
    if(Show-ThemedConfirm (Get-Locale 'N_DNS_APPLY') $message (Get-Locale 'UI_ACCEPT') (Get-Locale 'UI_MSG_REVERT_SEL_CANCEL')){
        Start-UIEngineOperation 'dns' @{InterfaceIndex=$adapter.Tag.Index;Servers=@($item.Tag.Servers)}
    }
} -Width 220
$script:NetworkDnsApply.IsEnabled=$false;[void]$dnsChoiceBar.Children.Add($script:NetworkDnsApply);[void]$netSP.Children.Add($dnsChoiceBar)
$script:NetworkDnsPicker.Add_SelectionChanged({
    $item=$script:NetworkDnsPicker.SelectedItem;$adapter=$script:NetworkAdapterPicker.SelectedItem
    $script:NetworkDnsApply.IsEnabled=($null -ne $item -and $item.Tag.Eligible -and $null -ne $adapter -and $script:NetworkDnsReport.InterfaceIndex -eq $adapter.Tag.Index)
})
[void]$netSP.Children.Add((New-ExperienceTitle (Get-Locale 'N_TUNING_TITLE') 21))
[void]$netSP.Children.Add((New-WorkflowText (Get-Locale 'N_TUNING_SUB') 12))
$tuningActions=New-Object Windows.Controls.WrapPanel
$script:NetworkNormalButton=New-ExperienceAction (Get-Locale 'N_TCP_NORMAL') {Review-NetworkTweak 'net-autotuning-normal'} -Width 240
$script:NetworkNormalButton.IsEnabled=$false;[void]$tuningActions.Children.Add($script:NetworkNormalButton)
[void]$tuningActions.Children.Add((New-ExperienceAction (Get-Locale 'N_CATALOG') {Set-CategoryFilter 'Conectividad'} -Width 230))
[void]$tuningActions.Children.Add((New-ExperienceAction (Get-Locale 'N_DNS_RESTORE') {Start-UIEngineOperation 'revert-selected' @{Ids=@('util-dns-benchmark')}} -Width 230))
[void]$netSP.Children.Add($tuningActions)
$advanced=New-Object Windows.Controls.Expander;$advanced.Header=Get-Locale 'N_ADVANCED';$advanced.Foreground=B $Palette.TextDim;$advanced.Margin='0,18,0,12';$advanced.Content=$rescueCard
[void]$netSP.Children.Add($advanced)
function Review-NetworkTweak([string]$Id){
    if($script:OperationBusy){return};foreach($check in $checkboxes.Values){$check.IsChecked=$false}
    Set-CategoryFilter 'Conectividad'
    if($checkboxes.ContainsKey($Id) -and $checkboxes[$Id].IsEnabled){$checkboxes[$Id].IsChecked=$true;Update-Status;$bApply.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))}
}
function Update-NetworkSnapshot($Snapshot){
    $script:NetworkSnapshot=$Snapshot;$previous=if($script:NetworkAdapterPicker.SelectedItem){$script:NetworkAdapterPicker.SelectedItem.Tag.Index}else{$Snapshot.DefaultIndex}
    $script:NetworkAdapterPicker.Items.Clear()
    foreach($adapter in $Snapshot.Interfaces){$entry=New-Object Windows.Controls.ComboBoxItem;$entry.Content=$adapter.Name+' · '+$adapter.LinkSpeed;$entry.Tag=$adapter;[void]$script:NetworkAdapterPicker.Items.Add($entry);if($adapter.Index -eq $previous){$script:NetworkAdapterPicker.SelectedItem=$entry}}
    if(-not $script:NetworkAdapterPicker.SelectedItem -and $script:NetworkAdapterPicker.Items.Count){$script:NetworkAdapterPicker.SelectedIndex=0}
    if(-not $Snapshot.Interfaces.Count){$script:NetworkConfigText.Text=Get-Locale 'NET_ADAPTER_GONE'}
    $script:NetworkStatus.Text=Get-Locale 'N_SCANNED'
    $script:NetworkNormalButton.IsEnabled=($Snapshot.AutoTuning -in @('disabled','highlyrestricted','restricted','experimental'))
}
function Format-NetworkMetric($Value,[string]$Unit=' ms'){if($null -eq $Value){return '—'};return ('{0:0.##}' -f $Value)+$Unit}
function Render-NetworkPath($Report){
    $script:NetworkPathResults.Children.Clear()
    foreach($def in @(@{Label='N_GATEWAY';Data=$Report.Gateway},@{Label='N_REMOTE';Data=$Report.Remote})){
        if(-not $def.Data){continue};$card=New-ExperienceCard;$card.Padding='16';$stack=New-Object Windows.Controls.StackPanel
        [void]$stack.Children.Add((New-ExperienceTitle ((Get-Locale $def.Label)+' · '+$def.Data.Address) 15))
        $m=$def.Data.Metrics;$line=(Get-Locale 'N_METRICS') -f (Format-NetworkMetric $m.MedianMs),(Format-NetworkMetric $m.P95Ms),(Format-NetworkMetric $m.JitterMs),(Format-NetworkMetric $m.NoReplyPercent ' %'),$m.Received,$m.Sent
        [void]$stack.Children.Add((New-WorkflowText $line 12));$card.Child=$stack;[void]$script:NetworkPathResults.Children.Add($card)
    }
    foreach($finding in $Report.Findings){[void]$script:NetworkPathResults.Children.Add((New-WorkflowText (Get-Locale $finding) 12 $Palette.Accent))}
}
function Render-NetworkDns($Report){
    $script:NetworkDnsReport=$Report;$script:NetworkDnsPicker.Items.Clear();$script:NetworkDnsResults.Children.Clear()
    foreach($row in @($Report.Results | Sort-Object -Property {$_.Metrics.Received -eq 0},{$_.Metrics.MedianMs})){
        $label=if($row.Name -eq 'Current'){Get-Locale 'N_CURRENT'}else{$row.Name}
        $line=$label+' · '+$row.Servers[0]+'   '+((Get-Locale 'N_DNS_METRIC') -f (Format-NetworkMetric $row.Metrics.MedianMs),$row.Metrics.Received,$row.Metrics.Sent)
        [void]$script:NetworkDnsResults.Children.Add((New-WorkflowText $line 12 $Palette.Text))
        if($row.Eligible){$entry=New-Object Windows.Controls.ComboBoxItem;$entry.Content=$label;$entry.Tag=$row;[void]$script:NetworkDnsPicker.Items.Add($entry)}
    }
    # Explicit choice: no DNS is silently selected or applied.
    $script:NetworkDnsPicker.SelectedIndex=-1;$script:NetworkDnsPicker.IsEnabled=$script:NetworkDnsPicker.Items.Count -gt 0;$script:NetworkDnsApply.IsEnabled=$false
}
function Complete-NetworkOperation($Result){
    if($Result.Error){$script:NetworkStatus.Text=Get-Locale $Result.Error;return}
    switch($Result.Kind){
        'network-scan' {Update-NetworkSnapshot $Result.Data.Network;$script:NetworkStatus.Text=Get-Locale 'N_SCANNED'}
        'network-diagnose' {$script:NetworkReport=$Result.Data.Network;Update-NetworkSnapshot $Result.Data.Network.Snapshot;Render-NetworkPath $Result.Data.Network;$script:NetworkStatus.Text=Get-Locale $(if($Result.Cancelled){'N_CANCELLED'}else{'N_DONE'})}
        'network-dns' {$script:NetworkReport=$Result.Data.Network;Render-NetworkDns $Result.Data.Network;$script:NetworkStatus.Text=Get-Locale $(if($Result.Cancelled){'N_CANCELLED'}else{'N_DNS_DONE'})}
        'dns' {$script:NetworkStatus.Text=Get-Locale 'N_DNS_APPLIED';$script:NetworkDnsApply.IsEnabled=$false;$script:NetworkDnsReport=$null}
    }
}
# Windows performance settings supported by the operating system.
$script:WindowsSettingsTargets=@{GameMode='ms-settings:gaming-gamemode';Graphics='ms-settings:display-advancedgraphics';Display='ms-settings:display';Startup='ms-settings:startupapps';Power='ms-settings:powersleep';Downloads='ms-settings:delivery-optimization-advanced'}
function Open-WindowsPerformanceSetting([string]$Key){
    if(-not $script:WindowsSettingsTargets.ContainsKey($Key)){throw 'WINDOWS_SETTINGS_INVALID'}
    Start-Process -FilePath $script:WindowsSettingsTargets[$Key] -ErrorAction Stop | Out-Null
}
$windowsHeading=New-ExperienceTitle (Get-Locale 'W_TITLE') 21
$windowsSub=New-WorkflowText (Get-Locale 'W_SUB') 12
$windowsCards=New-Object Windows.Controls.WrapPanel;$windowsCards.Margin='0,6,0,6'
foreach($key in @('Graphics','Display','Startup','Downloads','GameMode','Power')){
    $card=New-ExperienceCard;$card.Width=300;$card.Padding='16';$content=New-Object Windows.Controls.StackPanel
    [void]$content.Children.Add((New-ExperienceTitle (Get-Locale ('W_'+$key.ToUpperInvariant())) 16))
    $description=New-WorkflowText (Get-Locale ('W_'+$key.ToUpperInvariant()+'_SUB')) 12;$description.MinHeight=58
    [void]$content.Children.Add($description)
    $button=New-ExperienceAction (Get-Locale 'W_OPEN') {try{Open-WindowsPerformanceSetting $args[0].Tag.Setting}catch{Set-ExperienceMessage $_.Exception.Message}} -Width 240
    $button.Tag.Setting=$key;[void]$content.Children.Add($button);$card.Child=$content;[void]$windowsCards.Children.Add($card)
}
$homeSP.Children.Clear()
foreach($section in @($xpHero,$bentoGrid,$metricGrid,$windowsHeading,$windowsSub,$windowsCards,$goalBar,$xpGamesHeading,$script:ExperienceHomeLibrary,$xpRecommendationsHeading,$script:ExperienceRecommendations)){[void]$homeSP.Children.Add($section)}
# Keep analysis on a separate button; the primary action now opens Windows adjustments.
$heroActions.Children.Clear()
[void]$heroActions.Children.Add((New-ExperienceAction (Get-Locale 'W_OPTIMIZE') {Set-CategoryFilter '__all'} -Primary -Width 210))
[void]$heroActions.Children.Add((New-ExperienceAction (Get-Locale 'XP_SCAN') {Refresh-Experience} -Width 210))
[void]$heroActions.Children.Add((New-ExperienceAction (Get-Locale 'XP_LIBRARY') {Set-CategoryFilter '__library'} -Width 170))

function Test-NetworkUI {
    $saved=(Get-Item Function:Start-UIEngineOperation).ScriptBlock
    $confirm=(Get-Item Function:Show-ThemedConfirm).ScriptBlock
    $snapshot=$script:NetworkSnapshot
    try{
        Set-Item Function:Start-UIEngineOperation {param($Kind,$Payload) $script:NetworkTestRequest=@{Kind=$Kind;Payload=$Payload}}
        Set-Item Function:Show-ThemedConfirm {return $true}
        function Start-Process {param($FilePath) $script:NetworkTestSettings=$FilePath}
        if($script:TunerSubmenu.Children[0].Tag.Key -ne '__favorites' -or $script:TunerSubmenu.Children[1].Tag.Key -ne '__all'){throw 'UI network: favorites order incorrect'}
        if($navMap['__favorites'].Tag.Name.FontSize -ne $navMap['__all'].Tag.Name.FontSize -or $navMap['__all'].Tag.Name.FontSize -ne $navMap['__home'].Tag.Name.FontSize){throw 'UI network: sidebar typography inconsistent'}
        Set-CategoryFilter '__network'
        if($networkPanel.Visibility -ne 'Visible'){throw 'UI network: page not reachable'}
        $script:NetworkRefreshButton.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
        if($script:NetworkTestRequest.Kind -ne 'network-scan'){throw 'UI network: read action not wired'}
        $fixture=[pscustomobject]@{AutoTuning='disabled';DefaultIndex=7;Interfaces=@([pscustomobject]@{Index=7;Name='Fixture';DNS=@('192.0.2.53');Description='Fixture NIC';LinkSpeed='1 Gbps';MTU=1500;RSS=$true})}
        Update-NetworkSnapshot $fixture
        if(-not $script:NetworkNormalButton.IsEnabled -or $script:NetworkAdapterPicker.SelectedItem.Tag.Index -ne 7){throw 'UI network: structured state not displayed'}
        $script:NetworkTarget.Text='192.0.2.5';$script:NetworkDiagnoseButton.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
        if($script:NetworkTestRequest.Kind -ne 'network-diagnose' -or $script:NetworkTestRequest.Payload.Target -ne '192.0.2.5'){throw 'UI network: diagnose target lost'}
        $script:NetworkTestRequest=$null;$script:NetworkTarget.Text='invalid;cmd';$script:NetworkDiagnoseButton.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
        if($script:NetworkTestRequest){throw 'UI network: invalid target dispatched'}
        $metrics=Get-NetworkSampleMetrics @(12,13,14,15)
        Render-NetworkDns ([pscustomobject]@{InterfaceIndex=7;Results=@([pscustomobject]@{Name='Fixture DNS';Servers=@('192.0.2.53','192.0.2.54');Metrics=$metrics;Eligible=$true})})
        if($script:NetworkDnsApply.IsEnabled -or $script:NetworkDnsPicker.SelectedIndex -ne -1){throw 'UI network: DNS selected without user choice'}
        $script:NetworkDnsPicker.SelectedIndex=0
        $script:NetworkDnsApply.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
        if($script:NetworkTestRequest.Kind -ne 'dns' -or $script:NetworkTestRequest.Payload.InterfaceIndex -ne 7 -or $script:NetworkTestRequest.Payload.Servers.Count -ne 2){throw 'UI network: DNS not scoped to selected adapter'}
        Open-WindowsPerformanceSetting 'Graphics'
        if($script:NetworkTestSettings -ne 'ms-settings:display-advancedgraphics'){throw 'UI Windows: graphics setting target wrong'}
        $rejected=$false;try{Open-WindowsPerformanceSetting 'powershell.exe'}catch{$rejected=$true};if(-not $rejected){throw 'UI Windows: arbitrary setting target accepted'}
        Write-Host 'UI NETWORK: typography, favorites first, read, target validation, explicit DNS choice, adapter scope and Windows setting targets OK (fake operations)'
    }finally{
        Set-Item Function:Start-UIEngineOperation $saved;Set-Item Function:Show-ThemedConfirm $confirm
        $script:NetworkTarget.Text='1.1.1.1';$script:NetworkDnsPicker.Items.Clear();$script:NetworkDnsResults.Children.Clear();$script:NetworkDnsReport=$null
        $script:NetworkSnapshot=$snapshot;$script:NetworkAdapterPicker.Items.Clear();$script:NetworkStatus.Text=Get-Locale 'N_INITIAL'
    }
}
