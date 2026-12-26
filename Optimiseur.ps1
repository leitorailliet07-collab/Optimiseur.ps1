# Remplacez par l'adresse "Raw" de votre fichier sur GitHub
$url = 'https://raw.githubusercontent.com/leitorailliet07-collab/optimiseur/main/Optimiseur.ps1'

$moi = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
if (-not $moi.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -or $PSVersionTable.PSEdition -eq 'Core') {
    $cmd = if ($PSCommandPath) { "-File `"$PSCommandPath`"" } else { "-Command `"irm '$url' | iex`"" }
    try { Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass $cmd" -ErrorAction Stop }
    catch { Write-Host 'Autorisation administrateur refusee.' }
    return
}
Add-Type -AssemblyName PresentationFramework
$dir = "$env:ProgramData\Optimiseur"
$file = "$dir\sauvegarde.json"
New-Item $dir -ItemType Directory -Force | Out-Null

function Journal($t) {
    $log.AppendText("$(Get-Date -f HH:mm:ss)  $t`r`n"); $log.ScrollToEnd()
    $win.Dispatcher.Invoke([action]{}, 'Background')
}
function Confirmer($q) { [Windows.MessageBox]::Show($q, 'Optimiseur', 'YesNo', 'Question') -eq 'Yes' }

function Lire { if (Test-Path $file) { $d = Get-Content $file -Raw | ConvertFrom-Json; @($d) } }

function Noter($entree) {
    $b = @(Lire)
    if ($b | Where-Object { $_.Id -eq $entree.Id }) { return }
    ConvertTo-Json -InputObject @($b + $entree) | Set-Content $file -ErrorAction Stop
}

function Regler($path, $name, $value, $type = 'DWord') {
    try {
        $key = Get-Item $path -ErrorAction SilentlyContinue
        $existe = $key -and ($key.GetValueNames() -contains $name)
        $old = $null; $oldType = $type
        if ($existe) { $old = $key.GetValue($name); $oldType = "$($key.GetValueKind($name))" }
        Noter ([pscustomobject]@{ Id = "$path|$name"; Kind = 'reg'; Path = $path; Name = $name; Exists = [bool]$existe; Value = $old; Type = $oldType })
        if (-not (Test-Path $path)) { New-Item $path -Force -ErrorAction Stop | Out-Null }
        New-ItemProperty $path -Name $name -Value $value -PropertyType $type -Force -ErrorAction Stop | Out-Null
        Journal "OK    $name = $value"
    } catch { Journal "ECHEC $name : $_" }
}

function Service {
    $s = Get-Service DiagTrack -ErrorAction SilentlyContinue
    if (-not $s) { return }
    try {
        Noter ([pscustomobject]@{ Id = 'svc|DiagTrack'; Kind = 'svc'; Start = "$($s.StartType)"; Running = ($s.Status -eq 'Running') })
        Stop-Service DiagTrack -Force -ErrorAction Stop
        Set-Service DiagTrack -StartupType Disabled -ErrorAction Stop
        Journal 'OK    DiagTrack desactive'; 
    } catch { Journal "ECHEC DiagTrack : $_" }
}

function Alimentation {
    if ((powercfg /getactivescheme) -match '[0-9a-f-]{36}') {
        Noter ([pscustomobject]@{ Id = 'power'; Kind = 'power'; Guid = $Matches[0] })
        powercfg /setactive SCHEME_MIN
        if ($LASTEXITCODE) { Journal 'ECHEC mode performances indisponible' }
        else { Journal 'OK    mode performances' }
    }
}

function Annuler {
    $b = @(Lire)
    if (-not $b) { Journal 'Rien a annuler.'; return }
    $reste = @()
    foreach ($e in $b) {
        try {
            switch ($e.Kind) {
                'reg' {
                    if ($e.Exists) { New-ItemProperty $e.Path -Name $e.Name -Value $e.Value -PropertyType $e.Type -Force -ErrorAction Stop | Out-Null }
                    else { Remove-ItemProperty $e.Path -Name $e.Name -ErrorAction Stop }
                }
                'svc' {
                    Set-Service DiagTrack -StartupType $e.Start -ErrorAction Stop
                    if ($e.Running) { Start-Service DiagTrack -ErrorAction Stop }
                }
                'power' {
                    powercfg /setactive $e.Guid
                    if ($LASTEXITCODE) { throw 'powercfg a echoue' }
                }
            }
        } catch { $reste += $e; Journal "ECHEC $($e.Id) : $_" }
    }
    if ($reste) { ConvertTo-Json -InputObject @($reste) | Set-Content $file }
    else { Remove-Item $file }
    Journal 'Annulation terminee. Redemarrez.'
}


$taches = [ordered]@{
    'Desactiver la telemetrie' = { Regler 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'AllowTelemetry' 0; Service }
    'Desactiver la publicite' = { Regler 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' 'Enabled' 0 }
    'Desactiver les captures Game DVR' = {
        Regler 'HKCU:\System\GameConfigStore' 'GameDVR_Enabled' 0
        Regler 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' 'AppCaptureEnabled' 0 }
    'Activer le mode jeu' = { Regler 'HKCU:\Software\Microsoft\GameBar' 'AutoGameModeEnabled' 1 }
    'Souris sans acceleration' = { foreach ($m in 'MouseSpeed', 'MouseThreshold1', 'MouseThreshold2') { Regler 'HKCU:\Control Panel\Mouse' $m '0' 'String' } }
    'Alimentation hautes performances' = { Alimentation }
    'Desactiver les suggestions Windows' = { foreach ($n in 'SubscribedContent-338389Enabled', 'SubscribedContent-338388Enabled', 'SilentInstalledAppsEnabled') { Regler 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' $n 0 } }
    'Desactiver Bing dans la recherche' = { Regler 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' 'DisableSearchBoxSuggestions' 1 }
    'Desactiver Copilot (strategie)' = { Regler 'HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot' 'TurnOffWindowsCopilot' 1 }
    'Priorite multimedia aux jeux' = { Regler 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' 'SystemResponsiveness' 10 }
    'Planification GPU materielle' = { Regler 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'HwSchMode' 2 }
    'Desactiver la transparence' = { Regler 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'EnableTransparency' 0 }
    'Afficher les extensions de fichiers' = { Regler 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'HideFileExt' 0 }
    'Priorite CPU/GPU des jeux (MMCSS)' = { $p = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games'; Regler $p 'GPU Priority' 8; Regler $p 'Priority' 6; Regler $p 'Scheduling Category' 'High' 'String' }
    'Reseau : sans bridage multimedia' = { Regler 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' 'NetworkThrottlingIndex' (-1) }
    'NTFS : moins d ecritures disque' = { Regler 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' 'NtfsDisableLastAccessUpdate' (-2147483647) }
    'Desactiver le bridage energie' = { Regler 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling' 'PowerThrottlingOff' 1 }
    'Desactiver le demarrage rapide' = { Regler 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' 'HiberbootEnabled' 0 }
    'Menus instantanes' = { Regler 'HKCU:\Control Panel\Desktop' 'MenuShowDelay' '0' 'String' }
    'Demarrage des applis sans delai' = { Regler 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Serialize' 'StartupDelayInMSec' 0 }
    'Desactiver l historique d activite' = { Regler 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' 'EnableActivityFeed' 0; Regler 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' 'PublishUserActivities' 0 }
    'Mises a jour : sans partage P2P' = { Regler 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization' 'DODownloadMode' 0 }
}

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="OPTIMISEUR" Width="1040" Height="820" FontFamily="Consolas" Background="#15161C" WindowStartupLocation="CenterScreen">
  <Window.Resources>
    <Style TargetType="Button"><Setter Property="Foreground" Value="White"/><Setter Property="Margin" Value="0,0,8,8"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Border x:Name="b" Background="#E5484D" CornerRadius="0" BorderBrush="#FF9A6B" BorderThickness="0,0,4,4" Padding="16,9" RenderTransformOrigin="0.5,0.5">
          <Border.RenderTransform><ScaleTransform x:Name="z"/></Border.RenderTransform>
          <ContentPresenter HorizontalAlignment="Center"/></Border>
        <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True">
          <Trigger.EnterActions><BeginStoryboard><Storyboard>
            <DoubleAnimation Storyboard.TargetName="z" Storyboard.TargetProperty="ScaleX" To="1.06" Duration="0:0:0.15"/>
            <DoubleAnimation Storyboard.TargetName="z" Storyboard.TargetProperty="ScaleY" To="1.06" Duration="0:0:0.15"/></Storyboard></BeginStoryboard></Trigger.EnterActions>
          <Trigger.ExitActions><BeginStoryboard><Storyboard>
            <DoubleAnimation Storyboard.TargetName="z" Storyboard.TargetProperty="ScaleX" To="1" Duration="0:0:0.15"/>
            <DoubleAnimation Storyboard.TargetName="z" Storyboard.TargetProperty="ScaleY" To="1" Duration="0:0:0.15"/></Storyboard></BeginStoryboard></Trigger.ExitActions>
        </Trigger><Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.4"/></Trigger></ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter></Style>
    <Style TargetType="CheckBox"><Setter Property="Foreground" Value="#EEE"/><Setter Property="Margin" Value="0,6"/></Style>
  </Window.Resources>
  <DockPanel Margin="20">
    <DockPanel.Triggers><EventTrigger RoutedEvent="FrameworkElement.Loaded"><BeginStoryboard><Storyboard>
      <DoubleAnimation Storyboard.TargetProperty="Opacity" From="0" To="1" Duration="0:0:0.8"/></Storyboard></BeginStoryboard></EventTrigger></DockPanel.Triggers>
    <StackPanel DockPanel.Dock="Top">
      <Canvas x:Name="titre" Width="580" Height="70"/>
      <TextBlock x:Name="infos" Foreground="#999" Margin="0,4,0,16" TextWrapping="Wrap"/>
      <UniformGrid x:Name="liste" Columns="3" Margin="0,0,0,12"/>
      <ProgressBar x:Name="barre" Height="16" Margin="0,0,0,12" Foreground="#E5484D" Background="#2A2C35" BorderThickness="0"/>
      <WrapPanel x:Name="boutons">
        <Button x:Name="tout" Content="Tout cocher"/>
        <Button x:Name="appliquer" Content="Appliquer la selection"/>
        <Button x:Name="annuler" Content="Annuler les reglages"/>
        <Button x:Name="nettoyer" Content="Nettoyage"/>
        <Button x:Name="reparer" Content="Reparation (DISM + SFC)"/>
      </WrapPanel>
    </StackPanel>
    <TextBox x:Name="log" IsReadOnly="True" Background="#0D0E12" Foreground="#7CE38B" FontFamily="Consolas" BorderThickness="0" Padding="8" VerticalScrollBarVisibility="Auto"/>
  </DockPanel>
</Window>
'@
$win = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
$log = $win.FindName('log'); $liste = $win.FindName('liste')
# Titre en pixels anime
$lettres = @{
    O = '01110','10001','10001','10001','01110'; P = '11110','10001','11110','10000','10000'
    T = '11111','00100','00100','00100','00100'; I = '111','010','010','010','111'
    M = '10001','11011','10101','10001','10001'; S = '01111','10000','01110','00001','11110'
    E = '11111','10000','11110','10000','11111'; U = '10001','10001','10001','10001','01110'
    R = '11110','10001','11110','10010','10001'
}
$titre = $win.FindName('titre'); $x = 0
foreach ($l in [char[]]'OPTIMISEUR') {
    $g = $lettres["$l"]
    for ($r = 0; $r -lt 5; $r++) {
        for ($k = 0; $k -lt $g[0].Length; $k++) {
            if ($g[$r][$k] -ne '1') { continue }
            $px = New-Object Windows.Shapes.Rectangle -Property @{ Width = 9; Height = 9; Fill = $(if ($r -lt 2) { '#FF3B4E' } elseif ($r -lt 4) { '#FF6A45' } else { '#FF9A6B' }) }
            [Windows.Controls.Canvas]::SetLeft($px, ($x + $k) * 10)
            [Windows.Controls.Canvas]::SetTop($px, $r * 10)
            $a = New-Object Windows.Media.Animation.DoubleAnimation(1, 0.35, [Windows.Duration][TimeSpan]::FromSeconds(0.7))
            $a.AutoReverse = $true
            $a.RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever
            $a.BeginTime = [TimeSpan]::FromMilliseconds(($x + $k) * 35)
            $px.BeginAnimation([Windows.UIElement]::OpacityProperty, $a)
            [void]$titre.Children.Add($px)
        }
    }
    $x += $g[0].Length + 1
}
$os = Get-CimInstance Win32_OperatingSystem
$win.FindName('infos').Text = "$($os.Caption)  |  $((Get-CimInstance Win32_Processor | Select-Object -First 1).Name)  |  $((Get-CimInstance Win32_VideoController).Name -join ', ')  |  $([math]::Round($os.TotalVisibleMemorySize / 1MB)) Go"
foreach ($nom in $taches.Keys) {
    $liste.AddChild((New-Object Windows.Controls.CheckBox -Property @{ Content = (New-Object Windows.Controls.TextBlock -Property @{ Text = $nom; TextWrapping = 'Wrap' }); Tag = $nom }))
}

$win.FindName('appliquer').Add_Click({
    $choix = @($liste.Children | Where-Object { $_.IsChecked })
    if (-not $choix) { Journal 'Cochez au moins un reglage.'; return }
    try {
        Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction Stop
        Checkpoint-Computer -Description 'Optimiseur' -RestorePointType MODIFY_SETTINGS -ErrorAction Stop -WarningVariable w
        if ($w -and -not (Confirmer 'Pas de nouveau point de restauration (un par 24 h). Continuer ?')) { return }
    } catch { if (-not (Confirmer "Point de restauration impossible. Continuer ?")) { return } }
    $boutons = $win.FindName('boutons'); $barre = $win.FindName('barre')
    $boutons.IsEnabled = $false; $liste.IsEnabled = $false; $barre.Value = 0; $i = 0
    foreach ($c in $choix) {
        Journal "--- $($c.Tag)"
        try { & $taches[$c.Tag] } catch { Journal "ECHEC $_" }
        $i++
        $anim = New-Object Windows.Media.Animation.DoubleAnimation((100 * $i / $choix.Count), [Windows.Duration][TimeSpan]::FromMilliseconds(300))
        $barre.BeginAnimation([Windows.Controls.Primitives.RangeBase]::ValueProperty, $anim)
        $chrono = [Diagnostics.Stopwatch]::StartNew()
        while ($chrono.ElapsedMilliseconds -lt 350) { $win.Dispatcher.Invoke([action]{}, 'Background'); Start-Sleep -Milliseconds 15 }
    }
    $boutons.IsEnabled = $true; $liste.IsEnabled = $true
    Journal 'Termine. Redemarrez le PC.'
})
$win.FindName('annuler').Add_Click({ Annuler })
$win.FindName('nettoyer').Add_Click({
    if (-not (Confirmer 'Supprimer les fichiers temporaires (definitif) ?')) { return }
    Journal 'Nettoyage en cours...'
    foreach ($p in $env:TEMP, "$env:windir\Temp") {
        Get-ChildItem $p -Force -ErrorAction SilentlyContinue |
            Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-1) } |
            Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    }
    Journal 'Nettoyage termine.'
})
$win.FindName('reparer').Add_Click({
    Start-Process cmd.exe -ArgumentList '/k DISM /Online /Cleanup-Image /RestoreHealth & sfc /scannow'
})
$win.FindName('tout').Add_Click({ foreach ($c in $liste.Children) { $c.IsChecked = $true } })
$win.ShowDialog() | Out-Null
