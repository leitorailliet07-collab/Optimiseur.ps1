# Remplacez par l'adresse "Raw" de votre fichier sur GitHub
$url = 'https://raw.githubusercontent.com/LXITO/optimiseur/main/Optimiseur.ps1'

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
}

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Optimiseur" Width="820" Height="600" Background="#15161C" WindowStartupLocation="CenterScreen">
  <Window.Resources>
    <Style TargetType="Button"><Setter Property="Background" Value="#E5484D"/><Setter Property="Foreground" Value="White"/>
      <Setter Property="Padding" Value="14,8"/><Setter Property="Margin" Value="0,0,8,8"/><Setter Property="BorderThickness" Value="0"/></Style>
    <Style TargetType="CheckBox"><Setter Property="Foreground" Value="#EEE"/><Setter Property="Margin" Value="0,6"/></Style>
  </Window.Resources>
  <DockPanel Margin="20">
    <StackPanel DockPanel.Dock="Top">
      <TextBlock Text="OPTIMISEUR" FontSize="30" FontWeight="Bold" Foreground="#E5484D"/>
      <TextBlock x:Name="infos" Foreground="#999" Margin="0,4,0,16" TextWrapping="Wrap"/>
      <UniformGrid x:Name="liste" Columns="2" Margin="0,0,0,12"/>
      <WrapPanel>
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
$os = Get-CimInstance Win32_OperatingSystem
$win.FindName('infos').Text = "$($os.Caption)  |  $((Get-CimInstance Win32_Processor | Select-Object -First 1).Name)  |  $((Get-CimInstance Win32_VideoController).Name -join ', ')  |  $([math]::Round($os.TotalVisibleMemorySize / 1MB)) Go"
foreach ($nom in $taches.Keys) {
    $liste.AddChild((New-Object Windows.Controls.CheckBox -Property @{ Content = $nom; Tag = $nom }))
}

$win.FindName('appliquer').Add_Click({
    $choix = @($liste.Children | Where-Object { $_.IsChecked })
    if (-not $choix) { Journal 'Cochez au moins un reglage.'; return }
    try {
        Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction Stop
        Checkpoint-Computer -Description 'Optimiseur' -RestorePointType MODIFY_SETTINGS -ErrorAction Stop -WarningVariable w
        if ($w -and -not (Confirmer 'Pas de nouveau point de restauration (un par 24 h). Continuer ?')) { return }
    } catch { if (-not (Confirmer "Point de restauration impossible. Continuer ?")) { return } }
    foreach ($c in $choix) {
        Journal "--- $($c.Tag)"
        try { & $taches[$c.Tag] } catch { Journal "ECHEC $_" }
    }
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
$win.ShowDialog() | Out-Null
