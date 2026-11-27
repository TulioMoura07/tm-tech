#Requires -Version 5.1
<#
    TM TECH 2.9 PREMIUM - Central de Suporte TI
    Túlio Moura | TI - Suporte - Infraestrutura | @tuliomoura7 | (37) 99145-0502

    Windows 10/11 - Windows PowerShell 5.1 - Windows Forms
    Abrir:        atalho "TM TECH Premium" (pergunta o modo) ou Abrir.bat
    Parâmetros:   -Admin (modo técnico)  -Normal (modo consulta)
#>
param([switch]$Admin, [switch]$Normal, [switch]$Elevated, [switch]$Restart)

$ErrorActionPreference = 'Stop'
$AppVersion = '2.9'
$AppDir = $PSScriptRoot

$IsAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

try {
    Add-Type -Namespace TMTech -Name Native -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
[DllImport("kernel32.dll")] public static extern System.IntPtr GetConsoleWindow();
[DllImport("user32.dll")] public static extern bool ShowWindow(System.IntPtr hWnd, int nCmdShow);
[DllImport("user32.dll")] public static extern bool ShowWindowAsync(System.IntPtr hWnd, int nCmdShow);
[DllImport("user32.dll")] public static extern bool SetForegroundWindow(System.IntPtr hWnd);
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern System.IntPtr FindWindow(string lpClassName, string lpWindowName);
[DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string AppID);
'@
} catch { }
# esconde a janela azul do PowerShell e usa identidade própria na barra de tarefas (ícone do TM TECH)
try { [void][TMTech.Native]::ShowWindow([TMTech.Native]::GetConsoleWindow(), 0) } catch { }
try { [void][TMTech.Native]::SetCurrentProcessExplicitAppUserModelID('TulioMoura.TMTech.CentralSuporte') } catch { }

$LaunchArgs = '-NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File "{0}" -Elevated' -f $PSCommandPath
if ($Admin -and -not $IsAdmin) {
    try { Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -ArgumentList $LaunchArgs } catch { }
    return
}

Add-Type -AssemblyName System.Windows.Forms, System.Drawing, Microsoft.VisualBasic
try { [void][TMTech.Native]::SetProcessDPIAware() } catch { }
[Windows.Forms.Application]::EnableVisualStyles()

# ------------------------------------------------ uma única janela do TM TECH por vez
$MainTitle = "TM TECH $AppVersion - Central de Suporte TI"
$AppMutex = $null
$gotMutex = $false
try {
    $AppMutex = New-Object System.Threading.Mutex($false, 'Local\TMTech-CentralSuporte')
    try { $gotMutex = $AppMutex.WaitOne($(if ($Elevated -or $Restart) { 10000 } else { 0 })) } catch [System.Threading.AbandonedMutexException] { $gotMutex = $true }
} catch { $gotMutex = $false }
if (-not $gotMutex) {
    $hw = [IntPtr]::Zero
    try { $hw = [TMTech.Native]::FindWindow($null, $MainTitle) } catch { }
    if ($hw -ne [IntPtr]::Zero) { [void][TMTech.Native]::ShowWindowAsync($hw, 9); [void][TMTech.Native]::SetForegroundWindow($hw) }
    else { [void][Windows.Forms.MessageBox]::Show('O TM TECH já está aberto neste computador.', 'TM TECH', 'OK', 'Information') }
    return
}
function Exit-AppMutex { try { $AppMutex.ReleaseMutex() } catch { }; try { $AppMutex.Dispose() } catch { } }

# ---------------------------------------------------------------- pastas e log
$DataDir = Join-Path $env:ProgramData 'TM-Tech'
try {
    New-Item -ItemType Directory -Force -Path $DataDir | Out-Null
    if ($IsAdmin) { try { & icacls.exe $DataDir /grant '*S-1-5-32-545:(OI)(CI)M' /Q | Out-Null } catch { } }
    [IO.File]::AppendAllText((Join-Path $DataDir 'teste-escrita.tmp'), '')
    Remove-Item -LiteralPath (Join-Path $DataDir 'teste-escrita.tmp') -Force -ErrorAction SilentlyContinue
} catch {
    $DataDir = Join-Path $env:LOCALAPPDATA 'TM-Tech'
    New-Item -ItemType Directory -Force -Path $DataDir | Out-Null
}
$LogFile     = Join-Path $DataDir 'historico.log'
$ServersFile = Join-Path $DataDir 'servidores.txt'
$ReportDir   = Join-Path $DataDir 'Relatorios'
New-Item -ItemType Directory -Force -Path $ReportDir | Out-Null

# configurações (pasta dos atendimentos etc.)
$ConfigFile = Join-Path $DataDir 'config.json'
$Config = @{}
try {
    if (Test-Path -LiteralPath $ConfigFile) {
        $cfgObj = Get-Content -LiteralPath $ConfigFile -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($pp in $cfgObj.PSObject.Properties) { $Config[$pp.Name] = $pp.Value }
    }
} catch { }
function Save-Config { try { ($Config | ConvertTo-Json) | Set-Content -LiteralPath $ConfigFile -Encoding UTF8 } catch { } }
$AtendDir = Join-Path $DataDir 'Atendimentos'
if ($Config.AtendDir -and (Test-Path -LiteralPath $Config.AtendDir)) { $AtendDir = [string]$Config.AtendDir }
try { New-Item -ItemType Directory -Force -Path $AtendDir | Out-Null } catch { }
$UpdateBase = 'https://raw.githubusercontent.com/TulioMoura07/tm-tech/main/'
if (-not (Test-Path -LiteralPath $ServersFile)) {
    $exemplo = @(
        '# Lista de servidores do TM TECH  -  formato: Nome;Host ou IP;Porta',
        '# Linhas iniciadas com # são ignoradas. Edite e salve.',
        'Exemplo SQL Server;192.168.1.10;1433',
        'Exemplo Oracle (ERP);192.168.1.20;1521',
        'Internet (Microsoft);www.microsoft.com;443'
    )
    [IO.File]::WriteAllLines($ServersFile, $exemplo, [Text.Encoding]::UTF8)
}

function Write-Log([string]$Task, [string]$Status, [string]$Extra = '') {
    try {
        $line = '{0} | {1} | logado: {2} | executor: {3} | {4} | {5} {6}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $env:COMPUTERNAME, $Ctx.User, $Ctx.Runner, $Task, $Status, $Extra
        [IO.File]::AppendAllText($LogFile, $line.TrimEnd() + [Environment]::NewLine, [Text.Encoding]::UTF8)
    } catch { }
}

# ------------------------------------------- usuário logado (não o administrador)
function Get-LoggedUser {
    $user = $null
    # 1) dono do explorer.exe desta mesma sessão (correto em RDP/servidor com várias sessões)
    try {
        $mySession = (Get-Process -Id $PID).SessionId
        foreach ($ex in @(Get-CimInstance Win32_Process -Filter "Name='explorer.exe'")) {
            if ($ex.SessionId -ne $mySession) { continue }
            $o = Invoke-CimMethod -InputObject $ex -MethodName GetOwner
            if ($o.User) { $user = "$($o.Domain)\$($o.User)"; break }
        }
    } catch { }
    # 2) usuário do console
    if (-not $user) { try { $user = (Get-CimInstance Win32_ComputerSystem).UserName } catch { } }
    if (-not $user) { $user = "$env:USERDOMAIN\$env:USERNAME" }
    $profilePath = $null
    try {
        $sid = (New-Object Security.Principal.NTAccount($user)).Translate([Security.Principal.SecurityIdentifier]).Value
        $profilePath = (Get-CimInstance Win32_UserProfile -Filter "SID='$sid'").LocalPath
    } catch { }
    if (-not $profilePath -or -not (Test-Path -LiteralPath $profilePath)) { $profilePath = $env:USERPROFILE }
    [pscustomobject]@{ User = $user; Profile = $profilePath; Runner = "$env:USERDOMAIN\$env:USERNAME" }
}
$Ctx = Get-LoggedUser
$OsName = ''
try {
    $osInfo = Get-CimInstance Win32_OperatingSystem
    $rv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue
    $OsName = ('{0} {1}' -f ($osInfo.Caption -replace 'Microsoft ', ''), $rv.DisplayVersion).Trim()
} catch { }
$PcInfo = @{ Maker = ''; Model = ''; Serial = ''; Installed = $null; Build = ''; Cpu = ''; Ram = '' }
try {
    $cs0 = Get-CimInstance Win32_ComputerSystem
    $PcInfo.Maker = "$($cs0.Manufacturer)".Trim(); $PcInfo.Model = "$($cs0.Model)".Trim()
    $PcInfo.Ram = '{0:N0} GB' -f ($cs0.TotalPhysicalMemory / 1GB)
    if ($PcInfo.Maker -match 'LENOVO') { $ver = (Get-CimInstance Win32_ComputerSystemProduct).Version; if ($ver) { $PcInfo.Model = "$ver ($($PcInfo.Model))" } }
} catch { }
try { $PcInfo.Serial = "$((Get-CimInstance Win32_BIOS).SerialNumber)".Trim() } catch { }
try { $PcInfo.Installed = $osInfo.InstallDate; $PcInfo.Build = '{0}.{1}' -f $osInfo.BuildNumber, $rv.UBR } catch { }
try { $PcInfo.Cpu = "$((Get-CimInstance Win32_Processor | Select-Object -First 1).Name)".Trim() } catch { }

# ----------------------------------------- código compartilhado (painel e tarefas)
$Shared = @'
function Test-Tcp([string]$HostName, [int]$Port, [int]$Timeout = 3000) {
    $res = [ordered]@{ Ok = $false; Ms = $null; Ip = $null; Kind = ''; Msg = '' }
    try {
        $ips = [Net.Dns]::GetHostAddresses($HostName)
        $ip = $ips | Where-Object { $_.AddressFamily -eq 'InterNetwork' } | Select-Object -First 1
        if (-not $ip) { $ip = $ips | Select-Object -First 1 }
        $res.Ip = $ip.IPAddressToString
    } catch {
        $res.Kind = 'dns'
        $res.Msg = "O nome '$HostName' não foi encontrado no DNS. Confira o nome ou use o IP."
        return [pscustomobject]$res
    }
    $client = New-Object Net.Sockets.TcpClient($ip.AddressFamily)
    $sw = [Diagnostics.Stopwatch]::StartNew()
    try {
        $ar = $client.BeginConnect($ip, $Port, $null, $null)
        if ($ar.AsyncWaitHandle.WaitOne($Timeout)) {
            $client.EndConnect($ar)
            $res.Ok = $true; $res.Ms = $sw.ElapsedMilliseconds; $res.Kind = 'ok'
            $res.Msg = "O servidor está respondendo na porta $Port ($($res.Ms) ms)."
        } else { $res.Kind = 'timeout' }
    } catch {
        $ex = $_.Exception
        while ($ex.InnerException) { $ex = $ex.InnerException }
        if ($ex -is [Net.Sockets.SocketException] -and "$($ex.SocketErrorCode)" -eq 'ConnectionRefused') { $res.Kind = 'refused' }
        else { $res.Kind = 'erro'; $res.Msg = $ex.Message }
    } finally { $client.Close() }
    if (-not $res.Ok) {
        $pingOk = $false
        try { $pingOk = ((New-Object Net.NetworkInformation.Ping).Send($ip, 1000).Status -eq 'Success') } catch { }
        switch ($res.Kind) {
            'refused' { $res.Msg = "O servidor $($res.Ip) respondeu, mas recusou a porta $Port. Serviço parado ou porta errada (configuração)." }
            'timeout' {
                if ($pingOk) { $res.Msg = "O servidor $($res.Ip) responde ping, mas a porta $Port não respondeu. Provável firewall bloqueando ou serviço parado." }
                else { $res.Msg = "Sem resposta de $($res.Ip). Servidor desligado, fora da rede/VPN ou bloqueando a conexão (rede)." }
            }
            default { $res.Msg = "Falha ao conectar: $($res.Msg)" }
        }
    }
    [pscustomobject]$res
}

function Get-ServerList([string]$File) {
    if (-not (Test-Path -LiteralPath $File)) { return }
    foreach ($line in [IO.File]::ReadAllLines($File)) {
        $l = $line.Trim()
        if (-not $l -or $l.StartsWith('#')) { continue }
        $parts = $l.Split(';')
        if ($parts.Count -ge 3 -and $parts[2].Trim() -match '^\d{1,5}$') {
            [pscustomobject]@{ Name = $parts[0].Trim(); Host = $parts[1].Trim(); Port = [int]$parts[2].Trim() }
        }
    }
}

# ---- verificação de saúde (usada no painel inicial e na tarefa "Verificação geral do PC")
function New-Check([string]$Name, [string]$State, [string]$Detail, [string]$Fix = '') {
    [pscustomobject]@{ Name = $Name; State = $State; Detail = $Detail; Fix = $Fix }
}
function Get-HealthScore($Checks) {
    $nota = 100
    foreach ($k in @($Checks)) { if ($k.State -eq 'warn') { $nota -= 7 } elseif ($k.State -eq 'bad') { $nota -= 18 } }
    [Math]::Max(0, $nota)
}
function Get-Health {
    # Internet
    $t = Test-Tcp 'www.microsoft.com' 443 3000
    New-Check 'Internet' $(if ($t.Ok) { 'ok' } else { 'bad' }) $(if ($t.Ok) { "Conectada ($($t.Ms) ms)" } else { $t.Msg }) 'Testes de conectividade'

    # Espaço no disco do sistema
    try {
        $dk = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'" -ErrorAction Stop
        $livre = [Math]::Round(100 * $dk.FreeSpace / $dk.Size)
        $st = if ($livre -lt 10) { 'bad' } elseif ($livre -lt 20) { 'warn' } else { 'ok' }
        New-Check "Espaço no disco $env:SystemDrive" $st ('{0}% livre ({1:N0} GB de {2:N0} GB)' -f $livre, ($dk.FreeSpace / 1GB), ($dk.Size / 1GB)) 'Otimização rápida (1 clique)'
    } catch { }

    # Disco do sistema: SSD ou HD
    try {
        $num = (Get-Partition -DriveLetter $env:SystemDrive.Substring(0, 1) -ErrorAction Stop).DiskNumber
        $pd = Get-PhysicalDisk -ErrorAction Stop | Where-Object { "$($_.DeviceId)" -eq "$num" } | Select-Object -First 1
        if ($pd -and "$($pd.MediaType)" -eq 'HDD') { New-Check 'Tipo do disco do sistema' 'warn' 'HD mecânico (lento). Trocar por SSD deixa o PC muito mais rápido.' '' }
        elseif ($pd -and "$($pd.MediaType)" -eq 'SSD') { New-Check 'Tipo do disco do sistema' 'ok' "SSD ($($pd.BusType))" '' }
    } catch { }

    # Saúde física dos discos
    try {
        $ruins = @(Get-PhysicalDisk -ErrorAction Stop | Where-Object { "$($_.HealthStatus)" -ne 'Healthy' })
        if ($ruins.Count) { New-Check 'Saúde dos discos' 'bad' (($ruins | ForEach-Object { "$($_.FriendlyName): $($_.HealthStatus)" }) -join '; ') 'Saúde do disco (HD/SSD)' }
        else { New-Check 'Saúde dos discos' 'ok' 'Todos os discos saudáveis' 'Saúde do disco (HD/SSD)' }
    } catch { }

    # Memória RAM
    try {
        $ramGB = (Get-CimInstance Win32_ComputerSystem -ErrorAction Stop).TotalPhysicalMemory / 1GB
        $st = if ($ramGB -lt 3.5) { 'bad' } elseif ($ramGB -lt 7.5) { 'warn' } else { 'ok' }
        $txt = '{0:N0} GB instalados' -f $ramGB
        if ($st -ne 'ok') { $txt += '. Recomendado 8 GB ou mais para Windows 10/11.' }
        New-Check 'Memória RAM' $st $txt ''
    } catch { }

    # Tempo ligado e reinício pendente
    try {
        $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
        $up = (Get-Date) - $os.LastBootUpTime
        $st = if ($up.TotalDays -ge 14) { 'bad' } elseif ($up.TotalDays -ge 7) { 'warn' } else { 'ok' }
        $txt = if ($up.TotalDays -ge 1) { '{0} dia(s) sem reiniciar' -f [int][Math]::Floor($up.TotalDays) } else { '{0}h sem reiniciar' -f [int][Math]::Floor($up.TotalHours) }
        if ($st -ne 'ok') { $txt += '. Reinicie para liberar memória e aplicar atualizações.' }
        New-Check 'Tempo ligado' $st $txt ''
    } catch { }
    $pend = (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') -or
            (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired')
    New-Check 'Reinício pendente' $(if ($pend) { 'warn' } else { 'ok' }) $(if ($pend) { 'O Windows está aguardando reiniciar para concluir atualizações.' } else { 'Nenhum' }) ''

    # Antivírus
    $usarCentral = $false
    try {
        $mp = Get-MpComputerStatus -ErrorAction Stop
        if ($mp.AMRunningMode -and "$($mp.AMRunningMode)" -ne 'Normal') { $usarCentral = $true }
        elseif (-not $mp.RealTimeProtectionEnabled) { New-Check 'Antivírus (Defender)' 'bad' 'Proteção em tempo real DESLIGADA' 'Abrir Segurança do Windows' }
        else {
            $idade = ((Get-Date) - $mp.AntivirusSignatureLastUpdated).TotalDays
            $st = if ($idade -gt 7) { 'bad' } elseif ($idade -gt 3) { 'warn' } else { 'ok' }
            New-Check 'Antivírus (Defender)' $st ('Ativo. Assinaturas de {0:dd/MM/yyyy}' -f $mp.AntivirusSignatureLastUpdated) 'Atualizar assinaturas do Defender'
        }
    } catch { $usarCentral = $true }
    if ($usarCentral) {
        $av = @(Get-CimInstance -Namespace root\SecurityCenter2 -ClassName AntiVirusProduct -ErrorAction SilentlyContinue)
        if ($av.Count) { New-Check 'Antivírus' 'ok' ((@($av | ForEach-Object { $_.displayName }) | Select-Object -Unique) -join ', ') '' }
        else { New-Check 'Antivírus' 'bad' 'Nenhum antivírus identificado' 'Abrir Segurança do Windows' }
    }

    # Firewall
    try {
        $off = @(Get-NetFirewallProfile -ErrorAction Stop | Where-Object { "$($_.Enabled)" -eq 'False' } | ForEach-Object { $_.Name })
        if ($off.Count) { New-Check 'Firewall' 'warn' ('Desligado em: ' + ($off -join ', ')) 'Abrir Segurança do Windows' }
        else { New-Check 'Firewall' 'ok' 'Ativo em todos os perfis' '' }
    } catch { }

    # Windows Update
    try {
        $last = Get-HotFix -ErrorAction Stop | Where-Object { $_.InstalledOn } | Sort-Object InstalledOn -Descending | Select-Object -First 1
        if ($last) {
            $dias = [int]((Get-Date) - $last.InstalledOn).TotalDays
            $st = if ($dias -gt 60) { 'bad' } elseif ($dias -gt 35) { 'warn' } else { 'ok' }
            New-Check 'Windows Update' $st ('Última atualização instalada há {0} dia(s) ({1})' -f $dias, $last.HotFixID) 'Abrir Windows Update'
        }
    } catch { }

    # Ativação
    try {
        $lic = Get-CimInstance SoftwareLicensingProduct -Filter "PartialProductKey IS NOT NULL AND Name LIKE 'Windows%'" -ErrorAction Stop | Select-Object -First 1
        if ($lic) {
            $ok = ($lic.LicenseStatus -eq 1)
            New-Check 'Ativação do Windows' $(if ($ok) { 'ok' } else { 'warn' }) $(if ($ok) { 'Windows ativado' } else { 'Windows NÃO ativado' }) 'Status da ativação do Windows'
        }
    } catch { }

    # Dispositivos com erro
    try {
        $dev = @(Get-PnpDevice -PresentOnly -ErrorAction Stop | Where-Object { "$($_.Status)" -eq 'Error' })
        if ($dev.Count) { New-Check 'Dispositivos e drivers' 'warn' ('{0} com erro: {1}' -f $dev.Count, ((@($dev | Select-Object -First 2 | ForEach-Object { $_.FriendlyName })) -join ', ')) 'Dispositivos com erro' }
        else { New-Check 'Dispositivos e drivers' 'ok' 'Nenhum dispositivo com erro' '' }
    } catch { }

    # Erros críticos recentes
    $crit = @()
    try { $crit = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; Level = 1; StartTime = (Get-Date).AddDays(-3) } -MaxEvents 20 -ErrorAction Stop) } catch { }
    if ($crit.Count) { New-Check 'Erros críticos (3 dias)' 'warn' ('{0} evento(s). Último: {1} (ID {2}) em {3:dd/MM HH:mm}' -f $crit.Count, $crit[0].ProviderName, $crit[0].Id, $crit[0].TimeCreated) 'Erros críticos recentes' }
    else { New-Check 'Erros críticos (3 dias)' 'ok' 'Nenhum desligamento inesperado ou falha crítica' '' }

    # Temporários do usuário logado
    try {
        $tmp = Join-Path $P 'AppData\Local\Temp'
        $bytes = (Get-ChildItem -LiteralPath $tmp -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
        if (-not $bytes) { $bytes = 0 }
        $st = if ($bytes -gt 5GB) { 'bad' } elseif ($bytes -gt 1GB) { 'warn' } else { 'ok' }
        New-Check 'Arquivos temporários' $st ('{0:N2} GB na pasta Temp do usuário' -f ($bytes / 1GB)) 'Otimização rápida (1 clique)'
    } catch { }

    # Inicialização
    try {
        $n = @(Get-CimInstance Win32_StartupCommand -ErrorAction Stop).Count
        New-Check 'Programas na inicialização' $(if ($n -gt 15) { 'warn' } else { 'ok' }) ('{0} programa(s) abrem junto com o Windows' -f $n) 'Configurar inicialização'
    } catch { }

    # Bateria (notebooks)
    try {
        $cheia = @(Get-CimInstance -Namespace root\wmi -ClassName BatteryFullChargedCapacity -ErrorAction Stop)[0].FullChargedCapacity
        $projeto = @(Get-CimInstance -Namespace root\wmi -ClassName BatteryStaticData -ErrorAction Stop)[0].DesignedCapacity
        if ($cheia -and $projeto) {
            $saude = [Math]::Min(100, [Math]::Round(100 * $cheia / $projeto))
            $st = if ($saude -lt 50) { 'bad' } elseif ($saude -lt 70) { 'warn' } else { 'ok' }
            New-Check 'Bateria' $st ('Capacidade em {0}% da original' -f $saude) 'Relatório de bateria'
        }
    } catch { }
}
'@
. ([scriptblock]::Create($Shared))

# ------------------------------------------------ ajudantes usados pelas tarefas
# Variáveis disponíveis nas tarefas: $P (perfil do usuário logado), $U (usuário logado),
# $D (pasta de dados), $In (valor digitado). Evite usar $p/$u/$d/$in como variáveis locais.
$Prelude = @'
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }

function L([string]$k, $v) { '{0,-26}: {1}' -f $k, $v }
function Head([string]$t) { ''; ('=== ' + $t.ToUpper() + ' ' + ('=' * [Math]::Max(3, 56 - $t.Length))) }
function GB($b) { if ($b) { '{0:N1} GB' -f ([double]$b / 1GB) } else { '-' } }
function Mark([bool]$ok) { if ($ok) { '[OK]   ' } else { '[FALHA]' } }

function Invoke-Unicode([scriptblock]$Block) {
    $old = [Console]::OutputEncoding
    try { [Console]::OutputEncoding = [Text.Encoding]::Unicode } catch { }
    try { & $Block } finally { try { [Console]::OutputEncoding = $old } catch { } }
}

function Remove-OldFiles([string]$Root, [int]$Hours) {
    $r = [pscustomobject]@{ Count = 0; Bytes = [int64]0; Fail = 0 }
    if (-not (Test-Path -LiteralPath $Root)) { return $r }
    $limit = (Get-Date).AddHours(-$Hours)
    $stack = New-Object System.Collections.Stack
    $dirs = New-Object System.Collections.ArrayList
    $stack.Push((Get-Item -LiteralPath $Root -Force))
    while ($stack.Count -gt 0) {
        $dir = $stack.Pop()
        try { $items = $dir.GetFileSystemInfos() } catch { continue }
        foreach ($i in $items) {
            if ($i.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }   # nunca segue atalhos/junções
            if ($i -is [IO.DirectoryInfo]) { $stack.Push($i); [void]$dirs.Add($i); continue }
            if ($i.LastWriteTime -lt $limit) {
                try { $size = $i.Length; $i.Attributes = 'Normal'; $i.Delete(); $r.Count++; $r.Bytes += $size } catch { $r.Fail++ }
            }
        }
    }
    foreach ($dir in ($dirs | Sort-Object { $_.FullName.Length } -Descending)) {
        try { if (@($dir.GetFileSystemInfos()).Count -eq 0) { $dir.Delete() } } catch { }
    }
    $r
}

function Format-DriverVersion($v) {
    try { $n = [uint64]$v; '{0}.{1}.{2}.{3}' -f ($n -shr 48), (($n -shr 32) -band 0xFFFF), (($n -shr 16) -band 0xFFFF), ($n -band 0xFFFF) } catch { "$v" }
}
function Format-Span([TimeSpan]$t) {
    if ($t.TotalDays -ge 1) { '{0}d {1}h {2}min' -f $t.Days, $t.Hours, $t.Minutes } elseif ($t.TotalHours -ge 1) { '{0}h {1}min' -f $t.Hours, $t.Minutes } else { '{0}min' -f [int]$t.TotalMinutes }
}
function Get-ShutdownReport([int]$Dias = 30) {
    $ini = (Get-Date).AddDays(-$Dias)
    $ev = @()
    try { $ev = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; Id = 41, 1001, 1074, 6005, 6006, 6008; StartTime = $ini } -ErrorAction Stop) } catch { }
    $k41 = @($ev | Where-Object { $_.Id -eq 41 -and $_.ProviderName -eq 'Microsoft-Windows-Kernel-Power' })
    $bsod = @($ev | Where-Object { $_.Id -eq 1001 -and $_.ProviderName -match 'WER-SystemErrorReporting|BugCheck' })
    $plan = @($ev | Where-Object { $_.Id -eq 1074 })
    $liga = @($ev | Where-Object { $_.Id -eq 6005 })
    $whea = @()
    try { $whea = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WHEA-Logger'; StartTime = $ini } -MaxEvents 20 -ErrorAction Stop) } catch { }
    $semTelaAzul = @($k41 | Where-Object { -not $_.Properties -or [int64]$_.Properties[0].Value -eq 0 })

    Head "Resumo dos últimos $Dias dias"
    L 'Vezes que o PC ligou' $liga.Count
    L 'Desligou sem aviso (41)' $k41.Count
    L 'Telas azuis (BSOD)' $bsod.Count
    L 'Erros de hardware (WHEA)' $whea.Count
    L 'Desligamentos normais' $plan.Count
    $dumps = @(Get-ChildItem -LiteralPath "$env:windir\Minidump" -Filter *.dmp -ErrorAction SilentlyContinue)
    if ($dumps.Count) { L 'Arquivos de tela azul' "$($dumps.Count) em $env:windir\Minidump" }

    if ($k41.Count) {
        Head 'Desligamentos sem aviso'
        foreach ($ev1 in ($k41 | Select-Object -First 12)) {
            $bc = 0; try { $bc = [int64]$ev1.Properties[0].Value } catch { }
            $motivo = if ($bc -ne 0) { 'com tela azul (código 0x{0:X})' -f $bc } else { 'sem tela azul: energia cortada, bateria, superaquecimento ou botão de ligar pressionado' }
            '[FALHA] {0:dd/MM/yyyy HH:mm}  {1}' -f $ev1.TimeCreated, $motivo
        }
    }
    if ($bsod.Count) {
        Head 'Telas azuis'
        foreach ($ev1 in ($bsod | Select-Object -First 10)) { '[FALHA] {0:dd/MM/yyyy HH:mm}  {1}' -f $ev1.TimeCreated, (("$($ev1.Message)" -split "`n")[0].Trim()) }
    }
    if ($whea.Count) {
        Head 'Erros de hardware (WHEA)'
        foreach ($ev1 in ($whea | Select-Object -First 8)) { '[FALHA] {0:dd/MM/yyyy HH:mm}  {1}' -f $ev1.TimeCreated, (("$($ev1.Message)" -split "`n")[0].Trim()) }
    }
    if ($plan.Count) {
        Head 'Desligamentos e reinícios normais'
        foreach ($ev1 in ($plan | Select-Object -First 10)) {
            $pp = $ev1.Properties
            $proc = ''; try { $proc = Split-Path ([string]$pp[0].Value) -Leaf } catch { }
            '{0:dd/MM/yyyy HH:mm}  {1,-18} por {2} ({3})' -f $ev1.TimeCreated, ([string]$pp[4].Value), $proc, ([string]$pp[6].Value)
        }
    }

    Head 'Diagnóstico'
    if (-not ($k41.Count + $bsod.Count + $whea.Count)) { "[OK] Nenhum desligamento inesperado registrado nos últimos $Dias dias." }
    else {
        if ($bsod.Count -or ($k41.Count -gt $semTelaAzul.Count)) { '[AVISO] Houve tela azul. Causas comuns: driver com defeito, memória RAM ou disco. Rode "Dispositivos com erro", "Drivers antigos", "Teste de memória RAM" e "Reparo completo (DISM + SFC)".' }
        if ($semTelaAzul.Count) {
            '[AVISO] Desligou sem tela azul. Em notebook, as causas mais comuns são:'
            '        1) superaquecimento: saídas de ar sujas/obstruídas, cooler ou pasta térmica (use em superfície firme);'
            '        2) bateria ou carregador com defeito: veja "Relatório de bateria" e teste ligado só na tomada;'
            '        3) queda de energia ou botão de ligar segurado.'
        }
        if ($whea.Count) { '[FALHA] Erros de hardware (WHEA): possível problema em processador, memória ou placa-mãe. Faça o "Teste de memória RAM".' }
    }
}

function Measure-OldFiles([string]$Root, [int]$Hours) {
    $total = [int64]0
    if (-not $Root -or -not (Test-Path -LiteralPath $Root)) { return $total }
    $limit = (Get-Date).AddHours(-$Hours)
    $stack = New-Object System.Collections.Stack
    try { $stack.Push((Get-Item -LiteralPath $Root -Force)) } catch { return $total }
    while ($stack.Count -gt 0) {
        $dir = $stack.Pop()
        try { $items = $dir.GetFileSystemInfos() } catch { continue }
        foreach ($i in $items) {
            if ($i.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
            if ($i -is [IO.DirectoryInfo]) { $stack.Push($i); continue }
            if ($i.LastWriteTime -lt $limit) { $total += $i.Length }
        }
    }
    $total
}
function Get-CleanTargets {
    $nav = @()
    foreach ($root in @("$P\AppData\Local\Google\Chrome\User Data", "$P\AppData\Local\Microsoft\Edge\User Data")) {
        if (Test-Path -LiteralPath $root) {
            foreach ($perf in @(Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq 'Default' -or $_.Name -like 'Profile *' })) {
                foreach ($sub in 'Cache\Cache_Data', 'Code Cache', 'GPUCache', 'Service Worker\CacheStorage') { $nav += (Join-Path $perf.FullName $sub) }
            }
        }
    }
    [ordered]@{
        tempu     = @{ Nome = 'Arquivos temporários do usuário'; Dirs = @("$P\AppData\Local\Temp"); Admin = $false; Padrao = $true; Aviso = '' }
        inet      = @{ Nome = 'Cache de internet do Windows'; Dirs = @("$P\AppData\Local\Microsoft\Windows\INetCache"); Admin = $false; Padrao = $true; Aviso = '' }
        navegador = @{ Nome = 'Cache do Chrome e do Edge'; Dirs = $nav; Admin = $false; Padrao = $true; Aviso = 'não apaga senhas, favoritos nem histórico' }
        wer       = @{ Nome = 'Relatórios de erro do Windows'; Dirs = @("$P\AppData\Local\Microsoft\Windows\WER", "$P\AppData\Local\CrashDumps", "$env:ProgramData\Microsoft\Windows\WER"); Admin = $false; Padrao = $true; Aviso = '' }
        tempw     = @{ Nome = 'Temporários do Windows'; Dirs = @("$env:windir\Temp"); Admin = $true; Padrao = $true; Aviso = '' }
        wu        = @{ Nome = 'Downloads antigos do Windows Update'; Dirs = @("$env:windir\SoftwareDistribution\Download"); Admin = $true; Padrao = $true; Aviso = 'já instalados' }
        entrega   = @{ Nome = 'Cache da Otimização de Entrega'; Dirs = @("$env:windir\ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache"); Admin = $true; Padrao = $true; Aviso = '' }
        lixeira   = @{ Nome = 'Lixeira'; Dirs = @(); Admin = $false; Padrao = $false; Aviso = 'apaga de vez, não dá para recuperar' }
    }
}

function Invoke-Otimizacao {
    Head 'Otimização rápida'
    L 'Usuário logado' $U
    $admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    $alvos = @(
        "$P\AppData\Local\Temp",
        "$P\AppData\Local\Microsoft\Windows\INetCache",
        "$P\AppData\Local\CrashDumps",
        "$P\AppData\Local\Microsoft\Windows\WER",
        "$P\AppData\Local\D3DSCache"
    )
    if ($admin) { $alvos += "$env:windir\Temp"; $alvos += "$env:ProgramData\Microsoft\Windows\WER" }
    $tot = [int64]0; $qtd = 0; $falha = 0
    Head 'Limpeza'
    foreach ($a in $alvos) {
        $r = Remove-OldFiles $a 24
        if ($r.Count -or $r.Fail) { L (Split-Path $a -Leaf) ('{0} arquivo(s), {1:N1} MB' -f $r.Count, ($r.Bytes / 1MB)) }
        $tot += $r.Bytes; $qtd += $r.Count; $falha += $r.Fail
    }
    Head 'Rede'
    ipconfig.exe /flushdns | Where-Object { $_.Trim() } | Select-Object -Last 1
    ''
    '[OK] Total liberado: {0:N1} MB em {1} arquivo(s)' -f ($tot / 1MB), $qtd
    if ($falha) { L 'Em uso (mantidos)' $falha }
    if (-not $admin) { '[AVISO] Como administrador, a otimização também limpa os temporários do Windows.' }
}

function Get-IspInfo {
    try {
        $r = Invoke-RestMethod 'https://ipinfo.io/json' -TimeoutSec 15
        L 'IP público' $r.ip
        L 'Provedor' ($r.org -replace '^AS\d+\s+', '')
        L 'Cidade' "$($r.city) - $($r.region) ($($r.country))"
    } catch { '[AVISO] Não foi possível consultar o provedor: ' + $_.Exception.Message }
}

function Get-Ficha {
    $cs = Get-CimInstance Win32_ComputerSystem
    $os = Get-CimInstance Win32_OperatingSystem
    $bios = Get-CimInstance Win32_BIOS
    $bb = Get-CimInstance Win32_BaseBoard
    $rvk = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue
    $mem = @(Get-CimInstance Win32_PhysicalMemory)
    $arr = Get-CimInstance Win32_PhysicalMemoryArray | Select-Object -First 1

    Head 'Computador'
    L 'Nome' $env:COMPUTERNAME
    L 'Domínio / grupo' $cs.Domain
    L 'Fabricante' $cs.Manufacturer
    L 'Modelo' $cs.Model
    L 'Número de série' $bios.SerialNumber
    L 'Usuário logado' $U
    L 'Perfil do usuário' $P

    Head 'Windows'
    L 'Sistema' $os.Caption
    L 'Versão' ('{0} (build {1}.{2})' -f $rvk.DisplayVersion, $os.BuildNumber, $rvk.UBR)
    L 'Arquitetura' $os.OSArchitecture
    L 'Instalado em' ('{0:dd/MM/yyyy}' -f $os.InstallDate)
    $idade = (Get-Date) - $os.InstallDate
    L 'Windows instalado há' ('{0} ano(s) e {1} mês(es)' -f [int][Math]::Floor($idade.TotalDays / 365), [int][Math]::Floor(($idade.TotalDays % 365) / 30))
    L 'Último boot' $os.LastBootUpTime
    $up = (Get-Date) - $os.LastBootUpTime
    L 'Ligado há' ('{0} dia(s) {1}h {2}min' -f $up.Days, $up.Hours, $up.Minutes)

    Head 'Placa-mãe e BIOS'
    L 'Placa-mãe' "$($bb.Manufacturer) $($bb.Product)"
    L 'BIOS' "$($bios.Manufacturer) $($bios.SMBIOSBIOSVersion)"

    Head 'Processador'
    foreach ($c in Get-CimInstance Win32_Processor) {
        L 'Modelo' $c.Name.Trim()
        L 'Núcleos / threads' "$($c.NumberOfCores) / $($c.NumberOfLogicalProcessors)"
    }

    Head 'Memória RAM'
    L 'Total instalado' (GB $cs.TotalPhysicalMemory)
    if ($arr) { L 'Slots usados' ('{0} de {1}' -f $mem.Count, $arr.MemoryDevices) }
    foreach ($m in $mem) {
        L $m.DeviceLocator ('{0}  {1} MHz  {2}  {3}' -f (GB $m.Capacity), $m.Speed, $m.Manufacturer, ("$($m.PartNumber)").Trim())
    }

    Head 'Armazenamento'
    $pd = @(Get-PhysicalDisk -ErrorAction SilentlyContinue)
    if ($pd.Count) {
        foreach ($dk in $pd) { L $dk.FriendlyName ('{0}  {1}  {2}  Saúde: {3}' -f (GB $dk.Size), $dk.MediaType, $dk.BusType, $dk.HealthStatus) }
    } else {
        foreach ($dk in Get-CimInstance Win32_DiskDrive) { L $dk.Model (GB $dk.Size) }
    }
    foreach ($v in Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3') {
        if ($v.Size) { L "Unidade $($v.DeviceID)" ('{0} livres de {1} ({2}% usado)' -f (GB $v.FreeSpace), (GB $v.Size), [math]::Round(100 - 100 * $v.FreeSpace / $v.Size)) }
    }

    Head 'Vídeo e monitores'
    foreach ($g in Get-CimInstance Win32_VideoController) { L 'Placa de vídeo' ('{0} (driver {1})' -f $g.Name, $g.DriverVersion) }
    foreach ($mn in @(Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorID -ErrorAction SilentlyContinue)) {
        $nome = -join ($mn.UserFriendlyName | Where-Object { $_ } | ForEach-Object { [char]$_ })
        $serie = -join ($mn.SerialNumberID | Where-Object { $_ } | ForEach-Object { [char]$_ })
        L 'Monitor' "$nome (série $serie)"
    }

    Head 'Rede'
    foreach ($a in Get-CimInstance Win32_NetworkAdapterConfiguration -Filter 'IPEnabled=True') {
        L $a.Description ('IP {0}  MAC {1}' -f (($a.IPAddress | Where-Object { $_ -notmatch ':' }) -join ', '), $a.MACAddress)
    }
    $bat = Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($bat) { Head 'Bateria'; L 'Carga atual' "$($bat.EstimatedChargeRemaining)%" }
}
'@

$Suffix = @'

} 2>&1 | ForEach-Object { if ($_ -is [System.Management.Automation.ErrorRecord]) { '[!] ' + $_.Exception.Message } else { $_ } } | Out-String -Stream -Width 220
'@

# ------------------------------------------------------------------ tarefas
# Flags: A = exige administrador | C = pede confirmação | U = abre algo na tela (sem console) | P = gera PDF ao terminar
$Tasks = New-Object System.Collections.ArrayList
function T([string]$Sec, [string]$Name, [string]$Desc, [string]$Flags, [scriptblock]$Code, [scriptblock]$Ask = $null) {
    [void]$Tasks.Add([pscustomobject]@{
        Sec = $Sec; Name = $Name; Desc = $Desc; Code = $Code; Ask = $Ask
        Admin = $Flags.Contains('A'); Confirm = $Flags.Contains('C'); Ui = $Flags.Contains('U'); Pdf = $Flags.Contains('P')
    })
}

# ---- Sistema e hardware
T 'sistema' 'Verificação geral do PC' 'Analisa disco, memória, antivírus, firewall, atualizações, drivers, bateria e mais. Dá uma nota de 0 a 100.' '' {
    Head 'Verificação geral do PC'
    L 'Computador' $env:COMPUTERNAME
    L 'Usuário logado' $U
    ''
    $lista = @(Get-Health)
    foreach ($k in $lista) {
        $tag = switch ($k.State) { 'ok' { '[OK]   ' } 'warn' { '[AVISO]' } default { '[FALHA]' } }
        '{0} {1,-28} {2}' -f $tag, $k.Name, $k.Detail
    }
    $nota = Get-HealthScore $lista
    $avisos = @($lista | Where-Object { $_.State -ne 'ok' }).Count
    ''
    ">>> Nota de saúde: $nota / 100  ($avisos ponto(s) para melhorar)"
    if ($avisos) { 'Na tela Início, clique em "Resolver" ao lado de cada aviso.' }
}
T 'sistema' 'Procurar arquivos pelo nome' 'Procura arquivos neste PC, nas unidades de rede ou em outro computador da rede. Resultados ao vivo.' 'U' { Start-FileSearch '' }
T 'remoto' 'Procurar arquivos na rede' 'Procura um arquivo pelo nome nas pastas compartilhadas (e no C$) de um computador da rede.' 'U' { Start-FileSearch '' }
T 'oculto' 'Procurar arquivos (busca)' 'Busca de arquivos.' '' {
    $nome = [string]$In.Nome
    $padrao = if ($nome -match '[\*\?]') { $nome } else { "*$nome*" }
    $ignorar = '\\Windows\\(WinSxS|Installer|servicing|assembly)|\\\$Recycle\.Bin|\\System Volume Information|\\AppData\\Local\\(Temp|Packages|Microsoft\\Windows\\INetCache)|\\node_modules\\'
    $max = 1000
    $achados = 0; $pastas = 0
    $sw = [Diagnostics.Stopwatch]::StartNew()
    L 'Procurando por' $padrao
    L 'Onde' (@($In.Roots) -join '  |  ')
    ''
    '{0,-16}  {1,10}  {2}' -f 'Modificado', 'Tamanho', 'Caminho'
    foreach ($root in @($In.Roots)) {
        if ($achados -ge $max) { break }
        Head ("Procurando em " + $root)
        $stack = New-Object System.Collections.Stack
        try { $stack.Push([IO.DirectoryInfo]::new($root)) } catch { "[!] Não foi possível abrir $root"; continue }
        while ($stack.Count -gt 0 -and $achados -lt $max) {
            $dir = $stack.Pop()
            $pastas++
            try {
                foreach ($fi in $dir.EnumerateFiles($padrao)) {
                    $achados++
                    $tam = if ($fi.Length -ge 1MB) { '{0:N1} MB' -f ($fi.Length / 1MB) } else { '{0:N0} KB' -f [Math]::Ceiling($fi.Length / 1KB) }
                    '{0:dd/MM/yyyy HH:mm}  {1,10}  {2}' -f $fi.LastWriteTime, $tam, $fi.FullName
                    if ($achados -ge $max) { break }
                }
            } catch { }
            try {
                foreach ($sd in $dir.EnumerateDirectories()) {
                    if ($sd.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
                    if ($sd.FullName -match $ignorar) { continue }
                    $stack.Push($sd)
                }
            } catch { }
        }
    }
    ''
    if ($achados -ge $max) { "[AVISO] Mostrando os primeiros $max resultados. Use um nome mais específico." }
    if ($achados) { "[OK] $achados arquivo(s) encontrado(s) em $pastas pasta(s), em $([Math]::Round($sw.Elapsed.TotalSeconds)) s." } else { "[AVISO] Nenhum arquivo encontrado ($pastas pasta(s) verificadas)." }
    'Dica: selecione um caminho no console e copie (Ctrl+C) para abrir no Explorador.'
}
T 'sistema' 'Ficha completa do computador' 'Modelo, série, placa-mãe, CPU, memórias por slot, discos, vídeo, monitores e rede.' '' { Get-Ficha }
T 'sistema' 'Usuário logado e perfis' 'Quem está usando o PC agora e os perfis existentes na máquina.' '' {
    Head 'Sessão'
    L 'Usuário logado' $U
    L 'Perfil usado nas limpezas' $P
    L 'Painel executado por' "$env:USERDOMAIN\$env:USERNAME"
    Head 'Perfis no computador'
    Get-CimInstance Win32_UserProfile | Where-Object { -not $_.Special } | Sort-Object LastUseTime -Descending |
        Format-Table @{ n = 'Perfil'; e = { $_.LocalPath } }, @{ n = 'Último uso'; e = { $_.LastUseTime } }, @{ n = 'Carregado'; e = { $_.Loaded } } -AutoSize
}
T 'sistema' 'Processos (maior uso de CPU)' 'Os 25 processos que mais consumiram processador.' '' {
    Get-Process | Sort-Object CPU -Descending | Select-Object -First 25 |
        Format-Table Name, Id, @{ n = 'CPU (s)'; e = { [math]::Round($_.CPU, 1) } }, @{ n = 'Memória (MB)'; e = { [math]::Round($_.WorkingSet64 / 1MB) } } -AutoSize
}
T 'sistema' 'Programas instalados' 'Nome, versão, fabricante, data de instalação e tamanho de cada programa.' '' {
    $keys = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
    $apps = @(Get-ItemProperty $keys -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -and -not $_.SystemComponent -and -not $_.ParentKeyName } | Sort-Object DisplayName -Unique)
    L 'Total de programas' $apps.Count
    ''
    $apps | Select-Object @{ n = 'Programa'; e = { $_.DisplayName } }, @{ n = 'Versão'; e = { $_.DisplayVersion } }, @{ n = 'Fabricante'; e = { $_.Publisher } },
        @{ n = 'Instalado em'; e = { $dt = "$($_.InstallDate)"; if ($dt -match '^(\d{4})(\d{2})(\d{2})$') { '{0}/{1}/{2}' -f $Matches[3], $Matches[2], $Matches[1] } else { '' } } },
        @{ n = 'Tamanho'; e = { if ($_.EstimatedSize) { '{0:N0} MB' -f ($_.EstimatedSize / 1024) } } } | Format-Table -AutoSize
}
T 'sistema' 'Saúde do disco (HD/SSD)' 'Estado, tipo, temperatura e desgaste dos discos (detalhes completos como admin).' '' {
    Get-PhysicalDisk | Format-Table FriendlyName, MediaType, BusType, HealthStatus, OperationalStatus, @{ n = 'Tamanho'; e = { GB $_.Size } } -AutoSize
    $rel = Get-PhysicalDisk | Get-StorageReliabilityCounter -ErrorAction SilentlyContinue
    if ($rel) { $rel | Format-Table DeviceId, Temperature, Wear, PowerOnHours, ReadErrorsTotal, WriteErrorsTotal -AutoSize }
    else { 'Contadores de desgaste/temperatura exigem administrador ou não são suportados pelo disco.' }
}
T 'sistema' 'Relatório de bateria' 'Gera o relatório de saúde da bateria (notebooks) e abre no navegador.' '' {
    if (-not (Get-CimInstance Win32_Battery)) { 'Nenhuma bateria encontrada neste computador.'; return }
    $arq = Join-Path $D 'bateria.html'
    powercfg.exe /batteryreport /output "$arq"
    Start-Process $arq
}
T 'sistema' 'Gerenciador de tarefas' 'Abre o Gerenciador de Tarefas.' 'U' { Start-Process taskmgr.exe }
T 'sistema' 'Monitor de recursos' 'CPU, disco, rede e memória por processo em tempo real.' 'U' { Start-Process resmon.exe }
T 'sistema' 'Informações do sistema (msinfo32)' 'Abre o relatório completo do Windows.' 'U' { Start-Process msinfo32.exe }

# ---- Manutenção
T 'manut' 'Verificar arquivos do Windows (SFC)' 'Só verifica a integridade, sem alterar nada.' 'A' { Invoke-Unicode { sfc.exe /verifyonly } }
T 'manut' 'Reparar arquivos do Windows (SFC)' 'Verifica e corrige arquivos corrompidos do sistema. Pode levar 15 minutos.' 'AC' { Invoke-Unicode { sfc.exe /scannow } }
T 'manut' 'DISM - verificação rápida' 'Confere se a imagem do Windows está marcada como danificada.' 'A' { DISM.exe /Online /Cleanup-Image /CheckHealth }
T 'manut' 'DISM - verificação completa' 'Procura danos na imagem do Windows (vários minutos).' 'A' { DISM.exe /Online /Cleanup-Image /ScanHealth }
T 'manut' 'DISM - reparar imagem' 'Baixa e corrige componentes danificados. Rode antes do SFC quando o SFC falhar.' 'AC' { DISM.exe /Online /Cleanup-Image /RestoreHealth }
T 'manut' 'Reparo completo (DISM + SFC)' 'Repara a imagem do Windows e depois os arquivos do sistema, na ordem certa. Pode levar de 30 a 60 minutos.' 'AC' {
    Head 'Etapa 1 de 2 - DISM (imagem do Windows)'
    DISM.exe /Online /Cleanup-Image /RestoreHealth
    Head 'Etapa 2 de 2 - SFC (arquivos do sistema)'
    Invoke-Unicode { sfc.exe /scannow }
    ''
    '>>> Reinicie o computador se algum arquivo foi corrigido.'
}
T 'manut' 'Verificar o disco do sistema' 'CHKDSK on-line, sem reiniciar.' 'A' { chkdsk.exe $env:SystemDrive /scan }
T 'manut' 'Volumes e espaço' 'Espaço livre e saúde de cada unidade.' '' {
    Get-Volume | Where-Object DriveLetter | Sort-Object DriveLetter |
        Format-Table DriveLetter, FileSystemLabel, FileSystem, HealthStatus, @{ n = 'Livre'; e = { GB $_.SizeRemaining } }, @{ n = 'Total'; e = { GB $_.Size } } -AutoSize
}
T 'manut' 'Criar ponto de restauração' 'Recomendado antes de reparos. O Windows permite 1 por dia.' 'AC' {
    Checkpoint-Computer -Description ('TM-Tech ' + (Get-Date -Format 'dd/MM/yyyy HH:mm')) -RestorePointType MODIFY_SETTINGS
    'Ponto de restauração solicitado. Se a Proteção do Sistema estiver desativada, ative em sysdm.cpl > Proteção do Sistema.'
}
T 'manut' 'Erros críticos recentes' 'Eventos críticos e de erro do sistema nos últimos 2 dias.' '' {
    Get-WinEvent -FilterHashtable @{ LogName = 'System'; Level = 1, 2; StartTime = (Get-Date).AddDays(-2) } -MaxEvents 40 -ErrorAction SilentlyContinue |
        Format-List TimeCreated, Id, ProviderName, Message
}

# ---- Limpeza e otimização
T 'limpeza' 'Assistente de limpeza' 'Analisa o PC e mostra quanto pode ser limpo (temporários, navegadores, Windows Update, Lixeira). Você escolhe o que limpar.' 'U' { Start-CleanupAssistant $true }
T 'oculto' 'Limpeza completa (assistente)' 'Limpeza escolhida no assistente.' '' {
    $sel = @($In)
    $alvos = Get-CleanTargets
    $dk = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'"
    $antes = [double]$dk.FreeSpace
    Head 'Limpeza completa'
    L 'Usuário logado' $U
    L 'Espaço livre antes' ('{0:N2} GB' -f ($antes / 1GB))
    foreach ($id in $sel) {
        $item = $alvos[$id]
        if (-not $item) { continue }
        if ($id -eq 'lixeira') {
            try { Clear-RecycleBin -Force -ErrorAction Stop; '[OK] Lixeira esvaziada.' } catch { '[AVISO] Lixeira: ' + $_.Exception.Message }
            continue
        }
        if ($id -eq 'entrega') {
            try { Delete-DeliveryOptimizationCache -Force -ErrorAction Stop; '[OK] Cache da Otimização de Entrega limpo.'; continue } catch { }
        }
        $qtd = 0; $bytes = [int64]0; $falha = 0
        foreach ($d in $item.Dirs) { $r = Remove-OldFiles $d 24; $qtd += $r.Count; $bytes += $r.Bytes; $falha += $r.Fail }
        $extra = if ($falha) { "  ($falha em uso, mantidos)" } else { '' }
        '[OK] {0,-38} {1,6} arquivo(s)  {2,10:N1} MB{3}' -f $item.Nome, $qtd, ($bytes / 1MB), $extra
    }
    ipconfig.exe /flushdns | Out-Null
    '[OK] Cache de DNS limpo.'
    Start-Sleep -Seconds 2
    $depois = [double](Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'").FreeSpace
    ''
    L 'Espaço livre depois' ('{0:N2} GB' -f ($depois / 1GB))
    '>>> Espaço liberado: {0:N1} MB. A nota de saúde será recalculada.' -f ([Math]::Max(0, ($depois - $antes)) / 1MB)
}
T 'limpeza' 'Otimização rápida (1 clique)' 'Limpa temporários do usuário logado e do Windows, cache de internet, relatórios de erro e DNS. Só apaga arquivos com mais de 24h.' 'C' { Invoke-Otimizacao }
T 'limpeza' 'Antes e depois (otimização com relatório PDF)' 'Mede o PC, faz a otimização e mede de novo. Gera um PDF comparando nota, espaço, temporários e memória.' 'CP' {
    function Get-Foto {
        $os = Get-CimInstance Win32_OperatingSystem
        $dk = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'"
        $tu = (Get-ChildItem -LiteralPath (Join-Path $P 'AppData\Local\Temp') -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
        $tw = (Get-ChildItem -LiteralPath "$env:windir\Temp" -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
        $ck = @(Get-Health)
        [pscustomobject]@{ Nota = (Get-HealthScore $ck); Checks = $ck; Livre = [double]$dk.FreeSpace; TempU = [double]$tu; TempW = [double]$tw
            Ram = [int][Math]::Round(100 * (1 - $os.FreePhysicalMemory / $os.TotalVisibleMemorySize)); Proc = @(Get-Process).Count; Hora = (Get-Date -Format 'HH:mm:ss') }
    }
    Head 'Etapa 1 de 3 - medindo o computador (antes)'
    $antes = Get-Foto
    L 'Nota de saúde' "$($antes.Nota)/100"
    Invoke-Otimizacao
    Start-Sleep -Seconds 3
    Head 'Etapa 3 de 3 - medindo de novo (depois)'
    $depois = Get-Foto
    L 'Nota de saúde' "$($depois.Nota)/100"
    Head 'Comparação: antes x depois'
    $fmt = '{0} {1,-28} {2,14} {3,14} {4,16}'
    $fmt -f '       ', 'Item', "Antes $($antes.Hora)", "Depois $($depois.Hora)", 'Diferença'
    $itens = @(
        @{ N = 'Nota de saúde'; A = $antes.Nota; D = $depois.Nota; F = '{0:N0}'; Melhor = 'maior' },
        @{ N = "Espaço livre no $env:SystemDrive (GB)"; A = $antes.Livre / 1GB; D = $depois.Livre / 1GB; F = '{0:N2}'; Melhor = 'maior' },
        @{ N = 'Temporários do usuário (MB)'; A = $antes.TempU / 1MB; D = $depois.TempU / 1MB; F = '{0:N1}'; Melhor = 'menor' },
        @{ N = 'Temporários do Windows (MB)'; A = $antes.TempW / 1MB; D = $depois.TempW / 1MB; F = '{0:N1}'; Melhor = 'menor' },
        @{ N = 'Memória em uso (%)'; A = $antes.Ram; D = $depois.Ram; F = '{0:N0}'; Melhor = 'menor' },
        @{ N = 'Processos abertos'; A = $antes.Proc; D = $depois.Proc; F = '{0:N0}'; Melhor = 'menor' }
    )
    foreach ($it in $itens) {
        $dif = [double]$it.D - [double]$it.A
        $bom = if ($it.Melhor -eq 'maior') { $dif -gt 0.005 } else { $dif -lt -0.005 }
        $tag = if ($bom) { '[OK]   ' } else { '       ' }
        $sinal = if ($dif -gt 0) { '+' } else { '' }
        $fmt -f $tag, $it.N, ($it.F -f $it.A), ($it.F -f $it.D), ($sinal + ($it.F -f $dif))
    }
    Head 'Itens da verificação de saúde'
    $nomeEstado = @{ ok = 'OK'; warn = 'AVISO'; bad = 'FALHA' }
    foreach ($k in $depois.Checks) {
        $a0 = $antes.Checks | Where-Object { $_.Name -eq $k.Name } | Select-Object -First 1
        $ea = if ($a0) { $nomeEstado[[string]$a0.State] } else { '-' }
        $ed = $nomeEstado[[string]$k.State]
        $tag = if ($a0 -and $a0.State -ne 'ok' -and $k.State -eq 'ok') { '[OK]   ' } elseif ($k.State -eq 'bad') { '[FALHA]' } elseif ($k.State -eq 'warn') { '[AVISO]' } else { '       ' }
        '{0} {1,-28} {2,-6} -> {3,-6} {4}' -f $tag, $k.Name, $ea, $ed, $k.Detail
    }
    ''
    $lib = ($depois.Livre - $antes.Livre) / 1MB
    '>>> Resultado: nota {0} -> {1} ({2:+0;-0;0} pontos)  •  espaço liberado: {3:N1} MB' -f $antes.Nota, $depois.Nota, ($depois.Nota - $antes.Nota), [Math]::Max(0, $lib)
}
T 'limpeza' 'Limpar temporários do usuário logado' 'Apaga temporários e cache de internet com mais de 24h do perfil de quem está logado, não do admin.' 'C' {
    Head 'Limpeza de temporários'
    L 'Usuário' $U
    L 'Perfil' $P
    $alvos = @("$P\AppData\Local\Temp", "$P\AppData\Local\Microsoft\Windows\INetCache", "$P\AppData\Local\CrashDumps")
    $tot = 0; $qtd = 0; $falha = 0
    foreach ($a in $alvos) {
        $r = Remove-OldFiles $a 24
        L (Split-Path $a -Leaf) ('{0} arquivo(s), {1:N1} MB' -f $r.Count, ($r.Bytes / 1MB))
        $tot += $r.Bytes; $qtd += $r.Count; $falha += $r.Fail
    }
    ''
    L 'Total liberado' ('{0:N1} MB em {1} arquivo(s)' -f ($tot / 1MB), $qtd)
    if ($falha) { L 'Em uso (mantidos)' $falha }
}
T 'limpeza' 'Limpar temporários do Windows' 'Apaga arquivos com mais de 24h em C:\Windows\Temp.' 'AC' {
    $r = Remove-OldFiles "$env:windir\Temp" 24
    L 'Arquivos removidos' $r.Count
    L 'Liberado' ('{0:N1} MB' -f ($r.Bytes / 1MB))
    if ($r.Fail) { L 'Em uso (mantidos)' $r.Fail }
}
T 'limpeza' 'Limpeza de componentes do Windows' 'Remove versões antigas de atualizações (WinSxS). Pode demorar.' 'AC' { DISM.exe /Online /Cleanup-Image /StartComponentCleanup }
T 'limpeza' 'Limpeza de disco avançada' 'Abre a Limpeza de Disco do Windows na unidade do sistema.' 'U' { Start-Process cleanmgr.exe -ArgumentList ('/d ' + $env:SystemDrive.TrimEnd(':')) }
T 'limpeza' 'Sensor de armazenamento' 'Configurações de limpeza automática do Windows.' 'U' { Start-Process 'ms-settings:storagesense' }
T 'limpeza' 'Programas na inicialização' 'O que abre junto com o Windows e deixa o PC lento.' '' {
    Get-CimInstance Win32_StartupCommand | Sort-Object Name | Format-Table Name, User, Location, Command -AutoSize
}
T 'limpeza' 'Processos por memória' 'Os 20 processos que mais usam RAM.' '' {
    Get-Process | Sort-Object WorkingSet64 -Descending | Select-Object -First 20 |
        Format-Table Name, Id, @{ n = 'Memória (MB)'; e = { [math]::Round($_.WorkingSet64 / 1MB) } } -AutoSize
}
T 'limpeza' 'Configurar inicialização' 'Ligar/desligar apps que iniciam com o Windows.' 'U' { Start-Process 'ms-settings:startupapps' }
T 'limpeza' 'Otimizar unidades' 'Desfragmentação (HD) e TRIM (SSD).' 'U' { Start-Process dfrgui.exe }
T 'limpeza' 'Plano de energia' 'Mostra o plano de energia ativo e os disponíveis.' '' { powercfg.exe /list }
T 'limpeza' 'Opções de energia' 'Abre as opções de energia.' 'U' { Start-Process powercfg.cpl }

# ---- Rede
T 'rede' 'Informações de rede' 'IP, gateway, DNS, MAC e velocidade de cada adaptador.' '' {
    foreach ($c in Get-NetIPConfiguration | Where-Object { $_.IPv4Address }) {
        $ad = Get-NetAdapter -InterfaceIndex $c.InterfaceIndex -ErrorAction SilentlyContinue
        Head $c.InterfaceAlias
        L 'Descrição' $c.InterfaceDescription
        L 'Status / velocidade' "$($ad.Status) / $($ad.LinkSpeed)"
        L 'MAC' $ad.MacAddress
        L 'IPv4' (($c.IPv4Address | ForEach-Object { "$($_.IPAddress)/$($_.PrefixLength)" }) -join ', ')
        L 'Gateway' (($c.IPv4DefaultGateway | ForEach-Object NextHop) -join ', ')
        L 'DNS' (($c.DNSServer | Where-Object AddressFamily -eq 2 | ForEach-Object { $_.ServerAddresses }) -join ', ')
        L 'Rede' $c.NetProfile.Name
    }
}
T 'rede' 'Testes de conectividade' 'Gateway, DNS, internet e serviços do Microsoft 365, com diagnóstico.' '' {
    Head 'Rede local'
    $gw = (Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway } | Select-Object -First 1).IPv4DefaultGateway.NextHop
    if ($gw) {
        $ok = $false; try { $ok = ((New-Object Net.NetworkInformation.Ping).Send($gw, 1500).Status -eq 'Success') } catch { }
        (Mark $ok) + " Gateway $gw"
    } else { '[FALHA] Nenhum gateway configurado: cabo, Wi-Fi ou DHCP.' }
    Head 'DNS'
    try { $r = [Net.Dns]::GetHostAddresses('www.microsoft.com'); (Mark $true) + ' Resolução de nomes (' + $r[0].IPAddressToString + ')' }
    catch { (Mark $false) + ' DNS não respondeu: limpe o cache DNS ou verifique o servidor DNS.' }
    Head 'Internet e Microsoft 365'
    $alvos = @(
        @('Internet (HTTPS)', 'www.microsoft.com', 443),
        @('Login Microsoft 365', 'login.microsoftonline.com', 443),
        @('Outlook / Exchange', 'outlook.office365.com', 443),
        @('Teams', 'teams.microsoft.com', 443),
        @('OneDrive / SharePoint', 'www.office.com', 443),
        @('Windows Update', 'download.windowsupdate.com', 443)
    )
    foreach ($a in $alvos) {
        $t = Test-Tcp $a[1] $a[2] 3000
        if ($t.Ok) { (Mark $true) + (' {0,-24} {1} ms' -f $a[0], $t.Ms) } else { (Mark $false) + (' {0,-24} {1}' -f $a[0], $t.Msg) }
    }
}
T 'rede' 'Latência e perda de pacotes' '10 pings no gateway e na internet (1.1.1.1).' '' {
    $gw = (Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway } | Select-Object -First 1).IPv4DefaultGateway.NextHop
    if ($gw) { Head "Gateway $gw"; ping.exe -n 10 $gw }
    Head 'Internet 1.1.1.1'; ping.exe -n 10 1.1.1.1
}
T 'rede' 'Provedor e IP público' 'IP público, provedor de internet e cidade, mostrados aqui no painel.' '' { Get-IspInfo }
T 'rede' 'Teste de porta (servidor / ERP)' 'Testa se um servidor responde em uma porta TCP (SQL 1433, Oracle 1521...).' 'U' { Show-TcpDialog }
T 'rede' 'Teste de velocidade' 'Mede ping, download e upload aqui no painel, sem abrir o navegador (servidor Cloudflare).' '' {
    Head 'Provedor'
    Get-IspInfo
    Head 'Latência'
    $tempos = @()
    foreach ($i in 1..6) {
        $sw = [Diagnostics.Stopwatch]::StartNew()
        try { $cl = New-Object Net.Sockets.TcpClient; $cl.Connect('speed.cloudflare.com', 443); $cl.Close(); $tempos += $sw.Elapsed.TotalMilliseconds } catch { }
    }
    if ($tempos.Count -gt 1) {
        $tempos = @($tempos | Select-Object -Skip 1)
        $med = ($tempos | Measure-Object -Average).Average
        L 'Ping' ('{0:N0} ms   (variação {1:N0} ms)' -f $med, (($tempos | Measure-Object -Maximum).Maximum - ($tempos | Measure-Object -Minimum).Minimum))
    } else { '[FALHA] Sem resposta do servidor de teste.'; return }
    $wc = New-Object Net.WebClient
    Head 'Download'
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $dados = $wc.DownloadData('https://speed.cloudflare.com/__down?bytes=2000000')
    $mbps = ($dados.Length * 8 / 1e6) / [Math]::Max(0.05, $sw.Elapsed.TotalSeconds)
    $tam = [int][Math]::Min(60e6, [Math]::Max(5e6, $mbps * 1e6 / 8 * 8))
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $dados = $wc.DownloadData("https://speed.cloudflare.com/__down?bytes=$tam")
    $down = ($dados.Length * 8 / 1e6) / $sw.Elapsed.TotalSeconds
    L 'Download' ('{0:N1} Mbps   ({1:N0} MB em {2:N1} s)' -f $down, ($dados.Length / 1MB), $sw.Elapsed.TotalSeconds)
    Head 'Upload'
    $tamUp = [int][Math]::Min(25e6, [Math]::Max(2e6, $down * 1e6 / 8 * 3))
    $buf = New-Object byte[] $tamUp
    (New-Object Random).NextBytes($buf)
    $sw = [Diagnostics.Stopwatch]::StartNew()
    try {
        [void]$wc.UploadData('https://speed.cloudflare.com/__up', 'POST', $buf)
        $up = ($tamUp * 8 / 1e6) / $sw.Elapsed.TotalSeconds
        L 'Upload' ('{0:N1} Mbps   ({1:N0} MB em {2:N1} s)' -f $up, ($tamUp / 1MB), $sw.Elapsed.TotalSeconds)
    } catch { '[AVISO] Upload não medido: ' + $_.Exception.Message }
    Head 'Resultado'
    if ($down -ge 50) { '[OK] Internet boa para trabalho, vídeo e reuniões.' }
    elseif ($down -ge 10) { '[AVISO] Internet razoável. Reuniões com vídeo podem travar se várias pessoas usarem ao mesmo tempo.' }
    else { '[FALHA] Internet lenta. Teste perto do roteador ou no cabo; se continuar, acione o provedor com este resultado.' }
    'Dica: no Wi-Fi o resultado depende do sinal. Compare com o teste no cabo.'
}
T 'rede' 'Limpar cache de DNS' 'Resolve sites que não abrem após mudança de servidor.' 'A' { ipconfig.exe /flushdns }
T 'rede' 'Reset de rede (IP, Winsock e DNS)' 'Restaura a pilha de rede. Exige reiniciar. Em acesso remoto, a conexão pode cair após reiniciar.' 'AC' {
    Head 'Winsock'; netsh.exe winsock reset
    Head 'TCP/IP'; netsh.exe int ip reset
    Head 'DNS'; ipconfig.exe /flushdns; ipconfig.exe /registerdns
    ''
    '>>> Reinicie o computador para concluir o reset de rede.'
}
T 'rede' 'Renovar IP (DHCP)' 'Libera e pede novo IP. A conexão cai por alguns segundos (cuidado em acesso remoto).' 'AC' { ipconfig.exe /release; ipconfig.exe /renew }
T 'rede' 'Wi-Fi: sinal e rede' 'Rede conectada, sinal, canal e velocidade do Wi-Fi.' '' { netsh.exe wlan show interfaces }
T 'rede' 'Conexões TCP ativas' 'Conexões abertas com o nome do programa.' '' {
    $procs = @{}; Get-Process | ForEach-Object { $procs[$_.Id] = $_.Name }
    Get-NetTCPConnection -State Established | Sort-Object RemoteAddress | Select-Object -First 150 |
        Format-Table LocalPort, RemoteAddress, RemotePort, @{ n = 'Programa'; e = { $procs[[int]$_.OwningProcess] } } -AutoSize
}
T 'rede' 'Rotas' 'Tabela de rotas (útil com VPN).' '' { route.exe print -4 }
T 'rede' 'Abrir conexões de rede' 'Abre o painel de adaptadores de rede.' 'U' { Start-Process ncpa.cpl }

# ---- Impressoras
T 'impressoras' 'Listar impressoras' 'Fabricante, modelo, porta/IP, status, versão e data do driver e impressora padrão.' '' {
    $padrao = (Get-CimInstance Win32_Printer -Filter 'Default=True').Name
    $drv = @{}; Get-PrinterDriver -ErrorAction SilentlyContinue | ForEach-Object { $drv[$_.Name] = $_ }
    $portas = @{}; Get-PrinterPort -ErrorAction SilentlyContinue | ForEach-Object { $portas[$_.Name] = $_ }
    $lista = @(Get-Printer | Sort-Object Name)
    L 'Impressoras instaladas' $lista.Count
    L 'Impressora padrão' $padrao
    foreach ($pr in $lista) {
        $d = $drv[$pr.DriverName]; $po = $portas[$pr.PortName]
        Head $pr.Name
        L 'Fabricante' $(if ($d -and $d.Manufacturer) { $d.Manufacturer } else { '-' })
        L 'Modelo (driver)' $pr.DriverName
        if ($d) {
            L 'Versão do driver' (Format-DriverVersion $d.DriverVersion)
            if ($d.DriverDate) { L 'Data do driver' ('{0:dd/MM/yyyy}' -f $d.DriverDate) }
        }
        $ipTxt = if ($po -and $po.PrinterHostAddress) { "  (IP $($po.PrinterHostAddress))" } else { '' }
        L 'Porta' ("$($pr.PortName)" + $ipTxt)
        L 'Tipo' $(if ("$($pr.Type)" -eq 'Connection') { 'Conectada de um servidor' } elseif ($ipTxt) { 'Rede (IP)' } else { 'Local / virtual' })
        L 'Compartilhada' $(if ($pr.Shared) { "sim ($($pr.ShareName))" } else { 'não' })
        L 'Status' $pr.PrinterStatus
        L 'Padrão' $(if ($pr.Name -eq $padrao) { 'SIM' } else { 'não' })
    }
}
T 'impressoras' 'Filas de impressão' 'Trabalhos aguardando em cada impressora.' '' {
    $jobs = Get-Printer | ForEach-Object { Get-PrintJob -PrinterName $_.Name -ErrorAction SilentlyContinue }
    if ($jobs) { $jobs | Format-Table PrinterName, Id, DocumentName, UserName, JobStatus, SubmittedTime -AutoSize } else { 'Nenhum trabalho na fila.' }
}
T 'impressoras' 'Destravar fila de impressão' 'Para o spooler, apaga trabalhos travados e reinicia. Resolve "impressora não imprime".' 'AC' {
    Head 'Parando o spooler'
    Stop-Service Spooler -Force
    $pasta = Join-Path $env:windir 'System32\spool\PRINTERS'
    $arqs = @(Get-ChildItem -LiteralPath $pasta -File -Force -ErrorAction SilentlyContinue)
    $arqs | Remove-Item -Force -ErrorAction SilentlyContinue
    L 'Arquivos de fila removidos' $arqs.Count
    Head 'Iniciando o spooler'
    Start-Service Spooler
    L 'Spooler' (Get-Service Spooler).Status
    'Fila destravada. Peça ao usuário para imprimir de novo.'
}
T 'impressoras' 'Reiniciar spooler' 'Reinicia o serviço de impressão sem apagar a fila.' 'AC' { Restart-Service Spooler -Force; L 'Spooler' (Get-Service Spooler).Status }
T 'impressoras' 'Cancelar todos os trabalhos' 'Cancela todos os documentos de todas as filas.' 'AC' {
    $n = 0
    Get-Printer | ForEach-Object { Get-PrintJob -PrinterName $_.Name -ErrorAction SilentlyContinue } | ForEach-Object { $_ | Remove-PrintJob; $n++ }
    L 'Trabalhos cancelados' $n
}
T 'impressoras' 'Testar impressoras de rede' 'Verifica se cada impressora com IP responde (porta 9100/RAW).' '' {
    $portas = Get-PrinterPort | Where-Object { $_.PrinterHostAddress }
    if (-not $portas) { 'Nenhuma impressora de rede com IP encontrada.'; return }
    foreach ($pp in $portas) {
        $prt = (Get-Printer | Where-Object PortName -eq $pp.Name | Select-Object -First 1).Name
        $porta = if ($pp.PortNumber) { [int]$pp.PortNumber } else { 9100 }
        $t = Test-Tcp $pp.PrinterHostAddress $porta 2500
        (Mark $t.Ok) + (' {0,-35} {1}:{2}  {3}' -f $prt, $pp.PrinterHostAddress, $porta, $(if ($t.Ok) { "$($t.Ms) ms" } else { $t.Msg }))
    }
}
T 'impressoras' 'Drivers de impressão' 'Drivers instalados e versões.' '' { Get-PrinterDriver | Sort-Object Name | Format-Table Name, Manufacturer, DriverVersion -AutoSize }
T 'impressoras' 'Configurações de impressoras' 'Abre impressoras e scanners do Windows.' 'U' { Start-Process 'ms-settings:printers' }

# ---- Microsoft 365
T 'm365' 'Vínculo com a Microsoft (Entra/Intune)' 'Mostra se o PC está no Entra ID, no domínio e no Intune.' '' {
    $st = dsregcmd.exe /status
    Head 'Resumo'
    $st | Select-String 'AzureAdJoined|DomainJoined|WorkplaceJoined|EnterpriseJoined|TenantName|DeviceId|AzureAdPrt |MdmUrl|DomainName' | ForEach-Object { $_.Line.Trim() }
    Head 'Detalhes'
    $st
}
T 'm365' 'Sincronizar com o Intune' 'Força a sincronização de políticas e apps do Intune.' 'A' {
    $tk = Get-ScheduledTask -TaskName 'PushLaunch' -ErrorAction SilentlyContinue | Where-Object TaskPath -like '\Microsoft\Windows\EnterpriseMgmt\*'
    if ($tk) { $tk | Start-ScheduledTask; '[OK] Sincronização de políticas iniciada.' } else { 'Este PC não está registrado no Intune (tarefa PushLaunch não encontrada).' }
    if (Get-Service IntuneManagementExtension -ErrorAction SilentlyContinue) {
        Restart-Service IntuneManagementExtension -Force
        '[OK] Intune Management Extension reiniciado (apps e scripts).'
    }
}
T 'm365' 'Limpar cache do Teams' 'Fecha o Teams do usuário logado e apaga o cache (novo e clássico). Conversas não são perdidas.' 'C' {
    Head 'Fechando o Teams'
    foreach ($pr in Get-CimInstance Win32_Process -Filter "Name='ms-teams.exe' OR Name='Teams.exe'") {
        $o = Invoke-CimMethod -InputObject $pr -MethodName GetOwner
        if ("$($o.Domain)\$($o.User)" -eq $U -or $o.User -eq ($U -split '\\')[-1]) {
            Stop-Process -Id $pr.ProcessId -Force -ErrorAction SilentlyContinue; "Fechado: $($pr.Name) ($($pr.ProcessId))"
        }
    }
    Start-Sleep -Seconds 2
    Head 'Apagando cache'
    $novo = "$P\AppData\Local\Packages\MSTeams_8wekyb3d8bbwe\LocalCache\Microsoft\MSTeams"
    $classico = "$P\AppData\Roaming\Microsoft\Teams"
    $alvos = @($novo)
    foreach ($s in 'Cache', 'blob_storage', 'databases', 'GPUCache', 'IndexedDB', 'Local Storage', 'tmp', 'Code Cache', 'Service Worker') { $alvos += (Join-Path $classico $s) }
    $achou = $false
    foreach ($a in $alvos) {
        if (Test-Path -LiteralPath $a) { $achou = $true; Remove-Item -LiteralPath $a -Recurse -Force -ErrorAction SilentlyContinue; "Limpo: $a" }
    }
    if (-not $achou) { "Nenhum cache do Teams encontrado no perfil $P." } else { ''; 'Pronto. Peça ao usuário para abrir o Teams novamente.' }
}
T 'm365' 'Outlook e Teams em execução' 'Processos do Outlook e Teams com uso de memória.' '' {
    $x = Get-Process -Name outlook, ms-teams, Teams -ErrorAction SilentlyContinue
    if ($x) { $x | Format-Table Name, Id, @{ n = 'Memória (MB)'; e = { [math]::Round($_.WorkingSet64 / 1MB) } } -AutoSize } else { 'Outlook e Teams não estão abertos.' }
}
T 'm365' 'Acesso corporativo / Intune' 'Abre Contas > Acessar trabalho ou escola.' 'U' { Start-Process 'ms-settings:workplace' }
T 'm365' 'Reparar Office' 'Abre Programas e Recursos (Office > Alterar > Reparo rápido).' 'U' { Start-Process appwiz.cpl }

# ---- Segurança e drivers
T 'seguranca' 'Status do Defender' 'Antivírus, proteção em tempo real e data das assinaturas.' '' {
    Get-MpComputerStatus | Format-List AntivirusEnabled, RealTimeProtectionEnabled, AntivirusSignatureLastUpdated, QuickScanEndTime, FullScanEndTime
}
T 'seguranca' 'Abrir Segurança do Windows' 'Antivírus, firewall e proteção do dispositivo.' 'U' { Start-Process 'windowsdefender:' }
T 'seguranca' 'Status do firewall' 'Perfis de domínio, privado e público.' '' { Get-NetFirewallProfile | Format-Table Name, Enabled, DefaultInboundAction -AutoSize }
T 'seguranca' 'Atualizar assinaturas do Defender' 'Baixa as definições de vírus mais recentes.' 'A' { Update-MpSignature; '[OK] Assinaturas atualizadas.'; (Get-MpComputerStatus).AntivirusSignatureLastUpdated }
T 'seguranca' 'Verificação rápida do Defender' 'Varredura rápida de vírus (alguns minutos).' 'AC' { Start-MpScan -ScanType QuickScan; '[OK] Verificação rápida concluída.'; Get-MpThreatDetection | Select-Object -First 10 | Format-List }
T 'seguranca' 'Atualizações pendentes' 'Consulta o Windows Update (pode levar alguns minutos).' '' {
    $s = New-Object -ComObject Microsoft.Update.Session
    $r = $s.CreateUpdateSearcher().Search('IsInstalled=0 and IsHidden=0')
    if ($r.Updates.Count -eq 0) { '[OK] Nenhuma atualização pendente.' } else { foreach ($x in $r.Updates) { '- ' + $x.Title } }
}
T 'seguranca' 'Atualizações instaladas' 'Últimas 30 atualizações do Windows.' '' { Get-HotFix | Sort-Object InstalledOn -Descending | Select-Object -First 30 | Format-Table HotFixID, Description, InstalledOn -AutoSize }
T 'seguranca' 'Abrir Windows Update' 'Procurar e instalar atualizações e drivers.' 'U' { Start-Process 'ms-settings:windowsupdate' }
T 'seguranca' 'Dispositivos com erro' 'Hardware com problema, com o significado do código de erro e a dica do que fazer.' '' {
    $codigos = @{ 1 = 'não configurado corretamente'; 3 = 'driver corrompido ou falta de memória'; 10 = 'não pode iniciar'; 12 = 'recursos insuficientes'; 14 = 'reinicie o computador'; 18 = 'reinstale o driver'; 19 = 'registro corrompido'; 24 = 'não presente ou sem driver'; 28 = 'driver não instalado'; 29 = 'desativado na BIOS'; 31 = 'não funciona corretamente'; 32 = 'serviço do driver desativado'; 37 = 'falha ao iniciar o driver'; 39 = 'driver corrompido ou ausente'; 43 = 'parou por erro (comum em USB)'; 48 = 'driver bloqueado'; 52 = 'assinatura do driver inválida' }
    $x = @(Get-CimInstance Win32_PnPEntity | Where-Object { $_.ConfigManagerErrorCode -and $_.ConfigManagerErrorCode -ne 22 -and $_.ConfigManagerErrorCode -ne 45 })
    if (-not $x.Count) { '[OK] Nenhum dispositivo com erro.'; return }
    foreach ($d in $x) {
        $cod = [int]$d.ConfigManagerErrorCode
        '[FALHA] ' + $d.Name
        L '   Classe' $d.PNPClass
        L '   Código' ("$cod - " + $(if ($codigos.ContainsKey($cod)) { $codigos[$cod] } else { 'erro' }))
        L '   ID do hardware' $d.PNPDeviceID
    }
    ''
    'Dica: selecione o nome do dispositivo e clique em "Pesquisar erro", ou use "Procurar drivers no Windows Update".'
}
T 'seguranca' 'Drivers instalados' 'Drivers de terceiros com versão e data.' '' {
    Get-CimInstance Win32_PnPSignedDriver | Where-Object { $_.DeviceName -and $_.DriverProviderName -ne 'Microsoft' } | Sort-Object DeviceClass, DeviceName |
        Format-Table DeviceClass, DeviceName, DriverProviderName, DriverVersion, @{ n = 'Data'; e = { if ($_.DriverDate) { $_.DriverDate.ToString('dd/MM/yyyy') } } } -AutoSize
}
T 'seguranca' 'Backup dos drivers' 'Exporta todos os drivers de terceiros para a pasta de dados do TM TECH.' 'A' {
    $dest = Join-Path $D ('Drivers-' + $env:COMPUTERNAME + '-' + (Get-Date -Format 'yyyyMMdd-HHmm'))
    New-Item -ItemType Directory -Force -Path $dest | Out-Null
    pnputil.exe /export-driver * "$dest"
    ''; "Backup salvo em: $dest"
    Start-Process explorer.exe $dest
}
T 'seguranca' 'Gerenciador de dispositivos' 'Abre o Gerenciador de Dispositivos.' 'U' { Start-Process devmgmt.msc }

# ---- Servidores e ERP
T 'servidores' 'Testar conexão (SQL / ERP)' 'Janela de teste: informe IP e porta e veja se é rede, servidor ou configuração.' 'U' { Show-TcpDialog }
T 'servidores' 'Testar lista de servidores' 'Testa de uma vez todos os servidores cadastrados em servidores.txt.' '' {
    $lista = @(Get-ServerList (Join-Path $D 'servidores.txt'))
    if (-not $lista.Count) { 'Lista vazia. Use "Editar lista de servidores".'; return }
    foreach ($sv in $lista) {
        $t = Test-Tcp $sv.Host $sv.Port 3000
        (Mark $t.Ok) + (' {0,-28} {1}:{2}  {3}' -f $sv.Name, $sv.Host, $sv.Port, $(if ($t.Ok) { "$($t.Ms) ms" } else { $t.Msg }))
    }
}
T 'servidores' 'Editar lista de servidores' 'Abre servidores.txt no Bloco de Notas (Nome;Host;Porta).' 'U' { Start-Process notepad.exe -ArgumentList ('"{0}"' -f $ServersFile) }
T 'servidores' 'Unidades de rede mapeadas' 'Pastas de rede (ex.: servidor de arquivos) do usuário que executa o painel.' '' {
    $m = Get-SmbMapping -ErrorAction SilentlyContinue
    if ($m) { $m | Format-Table LocalPath, RemotePath, Status -AutoSize } else { net.exe use }
}
T 'servidores' 'Serviços automáticos parados' 'Serviços que deveriam estar rodando e não estão.' '' {
    $x = Get-CimInstance Win32_Service -Filter "StartMode='Auto' AND State<>'Running'" | Where-Object { $_.Name -notmatch '^(gupdate|edgeupdate|sppsvc|RemoteRegistry|MapsBroker|tiledatamodelsvc|WbioSrvc|CDPSvc)' }
    if ($x) { $x | Format-Table Name, DisplayName, State, ExitCode -AutoSize } else { '[OK] Todos os serviços automáticos estão rodando.' }
}
T 'servidores' 'Todos os serviços' 'Lista completa de serviços do Windows.' '' { Get-Service | Sort-Object Status, Name | Format-Table Status, Name, DisplayName -AutoSize }

# ---- Licenciamento (somente licenças válidas)
T 'licenca' 'Status da ativação do Windows' 'Mostra se o Windows está ativado e até quando.' '' { cscript.exe //Nologo "$env:windir\System32\slmgr.vbs" /xpr }
T 'licenca' 'Detalhes da licença do Windows' 'Canal, edição e chave parcial instalada.' '' { cscript.exe //Nologo "$env:windir\System32\slmgr.vbs" /dlv }
T 'licenca' 'Edição do Windows' 'Edição atual instalada.' 'A' { DISM.exe /Online /Get-CurrentEdition }
T 'licenca' 'Licenças instaladas (diagnóstico)' 'Produtos com chave e situação da licença.' '' {
    Get-CimInstance SoftwareLicensingProduct -Filter 'PartialProductKey IS NOT NULL' |
        Format-Table Name, @{ n = 'Situação'; e = { switch ($_.LicenseStatus) { 0 { 'Sem licença' } 1 { 'Ativado' } 2 { 'Período inicial' } 3 { 'Período extra' } 4 { 'Não original' } 5 { 'Notificação' } default { $_.LicenseStatus } } } }, PartialProductKey -AutoSize
}
T 'licenca' 'Inserir chave original do Windows' 'Abre Ativação nas configurações.' 'U' { Start-Process 'ms-settings:activation' }
T 'licenca' 'Ativar Windows com a licença instalada' 'Tenta ativar com a chave já instalada.' 'AC' { cscript.exe //Nologo "$env:windir\System32\slmgr.vbs" /ato }
T 'licenca' 'Status do Office (volume)' 'Licenças do Office por volume (OSPP).' '' {
    $base = @($env:ProgramFiles, ${env:ProgramFiles(x86)}) | Where-Object { $_ }
    $ospp = foreach ($b in $base) { foreach ($r in 'Microsoft Office\Office16\OSPP.VBS', 'Microsoft Office\root\Office16\OSPP.VBS', 'Microsoft Office\Office15\OSPP.VBS') { $f = Join-Path $b $r; if (Test-Path $f) { $f } } }
    $ospp = $ospp | Select-Object -First 1
    if (-not $ospp) { 'OSPP.VBS não encontrado. O Microsoft 365 é ativado pela conta do usuário (Arquivo > Conta).' } else { cscript.exe //Nologo "$ospp" /dstatus }
}
T 'licenca' 'Ativar Office (volume autorizado)' 'Ativa o Office por volume com a licença da empresa.' 'AC' {
    $base = @($env:ProgramFiles, ${env:ProgramFiles(x86)}) | Where-Object { $_ }
    $ospp = foreach ($b in $base) { foreach ($r in 'Microsoft Office\Office16\OSPP.VBS', 'Microsoft Office\root\Office16\OSPP.VBS', 'Microsoft Office\Office15\OSPP.VBS') { $f = Join-Path $b $r; if (Test-Path $f) { $f } } }
    $ospp = $ospp | Select-Object -First 1
    if (-not $ospp) { 'OSPP.VBS não encontrado. O Microsoft 365 é ativado pela conta do usuário.' } else { cscript.exe //Nologo "$ospp" /act }
}
T 'licenca' 'Definir servidor KMS da empresa' 'Somente o servidor KMS autorizado pela sua organização.' 'AC' {
    cscript.exe //Nologo "$env:windir\System32\slmgr.vbs" /skms $In
} {
    $v = [Microsoft.VisualBasic.Interaction]::InputBox('Informe somente o servidor KMS autorizado pela sua organização (ex.: kms.empresa.local)', 'KMS corporativo', '')
    if ($v -match '^[a-zA-Z0-9][a-zA-Z0-9.\-]*(:\d{1,5})?$') { $v } else { $null }
}
T 'licenca' 'Conta Microsoft 365' 'Abre a página de serviços e assinaturas da conta.' 'U' { Start-Process 'https://account.microsoft.com/services' }

# ---- Detalhes (abertos ao clicar nos indicadores do topo)
T 'sistema' 'Exame completo do PC (PDF)' 'Ficha, nota de saúde, desligamentos, discos, bateria, drivers e erros num relatório PDF profissional.' 'P' {
    Get-Ficha
    Head 'Saúde do computador'
    $lista = @(Get-Health)
    foreach ($k in $lista) {
        $tag = switch ($k.State) { 'ok' { '[OK]   ' } 'warn' { '[AVISO]' } default { '[FALHA]' } }
        '{0} {1,-28} {2}' -f $tag, $k.Name, $k.Detail
    }
    ''
    '>>> Nota de saúde: {0} / 100' -f (Get-HealthScore $lista)
    Get-ShutdownReport 30
    Head 'Discos: saúde e desgaste'
    Get-PhysicalDisk | Format-Table FriendlyName, MediaType, BusType, HealthStatus, @{ n = 'Tamanho'; e = { GB $_.Size } } -AutoSize | Out-String -Width 200
    $rel = Get-PhysicalDisk | Get-StorageReliabilityCounter -ErrorAction SilentlyContinue
    if ($rel) { $rel | Format-Table DeviceId, Temperature, Wear, PowerOnHours, ReadErrorsTotal, WriteErrorsTotal -AutoSize | Out-String -Width 200 }
    Head 'Dispositivos com erro'
    $x = @(Get-CimInstance Win32_PnPEntity | Where-Object { $_.ConfigManagerErrorCode -and $_.ConfigManagerErrorCode -ne 22 })
    if ($x.Count) { foreach ($d in $x) { '[FALHA] {0} (código {1})' -f $d.Name, $d.ConfigManagerErrorCode } } else { '[OK] Nenhum dispositivo com erro.' }
    Head 'Programas que iniciam com o Windows'
    Get-CimInstance Win32_StartupCommand | Sort-Object Name | Format-Table Name, Location -AutoSize | Out-String -Width 200
    ''
    '>>> Exame concluído. O PDF abre automaticamente.'
}
T 'sistema' 'Investigar desligamentos inesperados' 'Desligou ou reiniciou sozinho? Separa tela azul, falta de energia/bateria, superaquecimento e desligamento pelo Windows.' '' { Get-ShutdownReport 30 }
T 'sistema' 'Gerenciador de processos' 'Processos com CPU, memória, fabricante, versão e caminho. Filtrar, ordenar, finalizar e pesquisar.' 'U' { Show-ProcessManager }
T 'sistema' 'Dispositivos e drivers (lista completa)' 'Todos os dispositivos com fabricante, versão e data do driver. Erros aparecem primeiro.' 'U' { Show-DeviceList }
T 'sistema' 'Detalhes do processador' 'Modelo, núcleos, velocidade, cache, temperatura e processos que mais usam CPU agora.' '' {
    foreach ($p0 in @(Get-CimInstance Win32_Processor)) {
        Head 'Processador'
        L 'Modelo' $p0.Name.Trim()
        L 'Fabricante' $p0.Manufacturer
        L 'Núcleos / threads' "$($p0.NumberOfCores) / $($p0.NumberOfLogicalProcessors)"
        L 'Velocidade máxima' ('{0:N2} GHz' -f ($p0.MaxClockSpeed / 1000))
        L 'Velocidade atual' ('{0:N2} GHz' -f ($p0.CurrentClockSpeed / 1000))
        L 'Cache L2 / L3' ('{0:N0} KB / {1:N0} KB' -f $p0.L2CacheSize, $p0.L3CacheSize)
        L 'Uso agora' "$($p0.LoadPercentage)%"
        L 'Soquete' $p0.SocketDesignation
        L 'Virtualização na BIOS' $(if ($p0.VirtualizationFirmwareEnabled) { 'ativada' } else { 'desativada' })
    }
    Head 'Temperatura'
    try {
        $tz = @(Get-CimInstance -Namespace root\wmi -ClassName MSAcpi_ThermalZoneTemperature -ErrorAction Stop)
        foreach ($z in $tz) { L ($z.InstanceName -replace '^.*\\', '') ('{0:N0} °C' -f (($z.CurrentTemperature / 10) - 273.15)) }
    } catch { 'Sensor de temperatura não informado pelo Windows neste equipamento (no Modo Técnico alguns modelos mostram).' }
    Head 'Processos que mais usam CPU agora'
    $antes = @{}
    foreach ($pr in Get-Process) { try { $antes[$pr.Id] = $pr.TotalProcessorTime.TotalMilliseconds } catch { } }
    Start-Sleep -Milliseconds 1000
    $cores = [Environment]::ProcessorCount
    $lista = foreach ($pr in Get-Process) {
        if ($pr.Id -eq 0 -or -not $antes.ContainsKey($pr.Id)) { continue }
        $uso = 0.0; try { $uso = [Math]::Round(($pr.TotalProcessorTime.TotalMilliseconds - $antes[$pr.Id]) / 10 / $cores, 1) } catch { }
        $desc = ''; try { $desc = [string]$pr.Description } catch { }
        [pscustomobject]@{ Processo = $pr.ProcessName; PID = $pr.Id; 'CPU %' = $uso; 'Memória (MB)' = [Math]::Round($pr.WorkingSet64 / 1MB); Descrição = $desc }
    }
    $lista | Sort-Object 'CPU %' -Descending | Select-Object -First 15 | Format-Table -AutoSize
}
T 'sistema' 'Detalhes da memória RAM' 'Uso, cada pente de memória (marca, modelo, velocidade, tipo) e processos que mais usam RAM.' '' {
    $os = Get-CimInstance Win32_OperatingSystem
    $cs = Get-CimInstance Win32_ComputerSystem
    $usada = ($os.TotalVisibleMemorySize - $os.FreePhysicalMemory) * 1KB
    Head 'Uso da memória'
    L 'Total' (GB $cs.TotalPhysicalMemory)
    L 'Em uso' ('{0} ({1:N0}%)' -f (GB $usada), (100 * $usada / ($os.TotalVisibleMemorySize * 1KB)))
    L 'Livre' (GB ($os.FreePhysicalMemory * 1KB))
    L 'Memória virtual em uso' ('{0} de {1}' -f (GB (($os.TotalVirtualMemorySize - $os.FreeVirtualMemory) * 1KB)), (GB ($os.TotalVirtualMemorySize * 1KB)))
    Head 'Pentes de memória'
    $arr = Get-CimInstance Win32_PhysicalMemoryArray | Select-Object -First 1
    $mem = @(Get-CimInstance Win32_PhysicalMemory)
    if ($arr) {
        L 'Slots usados' ('{0} de {1}' -f $mem.Count, $arr.MemoryDevices)
        if ($arr.MaxCapacityEx) { L 'Máximo suportado' ('{0:N0} GB' -f ($arr.MaxCapacityEx / 1MB)) }
    }
    $tipos = @{ 20 = 'DDR'; 21 = 'DDR2'; 24 = 'DDR3'; 26 = 'DDR4'; 30 = 'LPDDR4'; 34 = 'DDR5'; 35 = 'LPDDR5' }
    foreach ($m in $mem) {
        $tipo = if ($tipos.ContainsKey([int]$m.SMBIOSMemoryType)) { $tipos[[int]$m.SMBIOSMemoryType] } else { '' }
        L $m.DeviceLocator ('{0} {1}  {2} MHz  marca {3}  modelo {4}  série {5}' -f (GB $m.Capacity), $tipo, $m.Speed, ("$($m.Manufacturer)").Trim(), ("$($m.PartNumber)").Trim(), ("$($m.SerialNumber)").Trim())
    }
    Head 'Processos que mais usam memória'
    Get-Process | Sort-Object WorkingSet64 -Descending | Select-Object -First 15 |
        Format-Table @{ n = 'Processo'; e = { $_.ProcessName } }, Id, @{ n = 'Memória (MB)'; e = { [Math]::Round($_.WorkingSet64 / 1MB) } }, @{ n = 'Descrição'; e = { $_.Description } } -AutoSize
}
T 'sistema' 'Detalhes dos discos' 'Modelo, tipo (SSD/HD), saúde, temperatura, desgaste, horas ligado e espaço de cada unidade.' '' {
    foreach ($dk in @(Get-PhysicalDisk)) {
        Head $dk.FriendlyName
        L 'Modelo' $dk.Model
        L 'Tipo / conexão' "$($dk.MediaType) / $($dk.BusType)"
        L 'Tamanho' (GB $dk.Size)
        L 'Saúde' $dk.HealthStatus
        L 'Firmware' $dk.FirmwareVersion
        L 'Número de série' ("$($dk.SerialNumber)").Trim()
        $rel = $dk | Get-StorageReliabilityCounter -ErrorAction SilentlyContinue
        if ($rel) {
            L 'Temperatura' $(if ($rel.Temperature) { "$($rel.Temperature) °C" } else { '-' })
            L 'Desgaste (SSD)' $(if ($null -ne $rel.Wear) { "$($rel.Wear)%" } else { '-' })
            L 'Horas ligado' $(if ($rel.PowerOnHours) { '{0:N0} h (cerca de {1:N0} dias)' -f $rel.PowerOnHours, ($rel.PowerOnHours / 24) } else { '-' })
            L 'Erros leitura / escrita' "$($rel.ReadErrorsTotal) / $($rel.WriteErrorsTotal)"
        } else { L 'Temperatura e desgaste' 'disponível no Modo Técnico' }
    }
    Head 'Unidades'
    Get-Volume | Where-Object DriveLetter | Sort-Object DriveLetter |
        Format-Table DriveLetter, FileSystemLabel, FileSystem, HealthStatus, @{ n = 'Livre'; e = { GB $_.SizeRemaining } }, @{ n = 'Total'; e = { GB $_.Size } }, @{ n = 'Uso'; e = { if ($_.Size) { '{0:N0}%' -f (100 - 100 * $_.SizeRemaining / $_.Size) } } } -AutoSize
}
T 'sistema' 'Detalhes da rede e provedor' 'Placa de rede (modelo, driver, velocidade), IP, Wi-Fi (sinal e canal) e provedor de internet.' '' {
    foreach ($ad in @(Get-NetAdapter | Where-Object Status -eq 'Up')) {
        Head $ad.Name
        L 'Modelo' $ad.InterfaceDescription
        L 'Driver' ('{0}  versão {1}  de {2}' -f $ad.DriverProvider, $ad.DriverVersion, $ad.DriverDate)
        L 'Velocidade' $ad.LinkSpeed
        L 'MAC' $ad.MacAddress
        $ipc = Get-NetIPConfiguration -InterfaceIndex $ad.ifIndex -ErrorAction SilentlyContinue
        if ($ipc) {
            L 'IPv4' (($ipc.IPv4Address | ForEach-Object { "$($_.IPAddress)/$($_.PrefixLength)" }) -join ', ')
            L 'Gateway' (($ipc.IPv4DefaultGateway | ForEach-Object NextHop) -join ', ')
            L 'DNS' (($ipc.DNSServer | Where-Object AddressFamily -eq 2 | ForEach-Object { $_.ServerAddresses }) -join ', ')
        }
    }
    $w = @(netsh.exe wlan show interfaces 2>$null)
    if ($w -match 'SSID') {
        Head 'Wi-Fi'
        $w | Where-Object { $_ -match '^\s+(SSID|Sinal|Signal|Canal|Channel|Tipo de r|Radio type|Taxa|Rate|Autentica|Authentication|Banda|Band)' } | ForEach-Object { $_.Trim() }
    }
    Head 'Provedor de internet'
    Get-IspInfo
}
T 'sistema' 'Tempo ligado e desligamentos' 'Último boot, inicialização rápida e histórico de quando o PC ligou, desligou, suspendeu e voltou.' '' {
    $os = Get-CimInstance Win32_OperatingSystem
    Head 'Agora'
    L 'Ligado desde' ('{0:dd/MM/yyyy HH:mm}' -f $os.LastBootUpTime)
    L 'Ligado há' (Format-Span ((Get-Date) - $os.LastBootUpTime))
    $hb = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' -ErrorAction SilentlyContinue).HiberbootEnabled
    if ($hb -eq 1) {
        '[AVISO] Inicialização rápida ATIVADA: ao "Desligar", o Windows hiberna e o contador "ligado há" NÃO zera.'
        '        Só "Reiniciar" zera o contador e limpa a memória. Por isso o tempo pode parecer alto.'
    } else { L 'Inicialização rápida' 'desativada (desligar zera o contador)' }
    Head 'Histórico dos últimos 14 dias'
    $ev = @()
    try { $ev = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; Id = 1, 41, 42, 1074, 6005, 6006, 6008, 27; StartTime = (Get-Date).AddDays(-14) } -MaxEvents 400 -ErrorAction Stop) } catch { }
    $linhas = 0
    foreach ($ev1 in $ev) {
        $txt = $null
        switch ($ev1.Id) {
            6005 { $txt = '        Ligou (Windows iniciado)' }
            6006 { $txt = '        Desligou normalmente' }
            6008 { $txt = '[FALHA] Desligamento inesperado (sem desligar pelo Windows)' }
            41 { if ($ev1.ProviderName -eq 'Microsoft-Windows-Kernel-Power') { $txt = '[FALHA] Reiniciou/desligou sem aviso (Kernel-Power 41)' } }
            42 { if ($ev1.ProviderName -eq 'Microsoft-Windows-Kernel-Power') { $txt = '        Entrou em suspensão/hibernação' } }
            1 { if ($ev1.ProviderName -eq 'Microsoft-Windows-Power-Troubleshooter') { $txt = '        Voltou da suspensão' } }
            27 { if ($ev1.ProviderName -eq 'Microsoft-Windows-Kernel-Boot') { $txt = '        Inicialização (tipo de boot registrado)' } }
            1074 { $pp = $ev1.Properties; $proc = ''; try { $proc = Split-Path ([string]$pp[0].Value) -Leaf } catch { }; $txt = '        {0} solicitado por {1} ({2})' -f ([string]$pp[4].Value), $proc, ([string]$pp[6].Value) }
        }
        if ($txt) { '{0:dd/MM/yyyy HH:mm}  {1}' -f $ev1.TimeCreated, $txt; $linhas++; if ($linhas -ge 60) { break } }
    }
    if (-not $linhas) { 'Nenhum evento encontrado no período.' }
}
T 'manut' 'Teste de memória RAM' 'Agenda o Diagnóstico de Memória do Windows (o PC reinicia e testa a RAM). Use quando houver tela azul.' 'U' { Start-Process mdsched.exe }

# ---- Impressoras (novas)
T 'impressoras' 'Diagnóstico de impressão' 'Spooler, status de cada impressora, fila com erro e se a impressora de rede responde. Diz o que fazer.' '' {
    $sp = Get-Service Spooler
    Head 'Serviço de impressão (spooler)'
    (Mark ($sp.Status -eq 'Running')) + " Spooler: $($sp.Status) (início: $($sp.StartType))"
    $portas = @{}; Get-PrinterPort -ErrorAction SilentlyContinue | ForEach-Object { $portas[$_.Name] = $_ }
    $comErro = 0; $offline = 0
    Head 'Impressoras'
    foreach ($pr in @(Get-Printer -ErrorAction SilentlyContinue | Sort-Object Name)) {
        $jobs = @(Get-PrintJob -PrinterName $pr.Name -ErrorAction SilentlyContinue)
        $jerr = @($jobs | Where-Object { "$($_.JobStatus)" -match 'Error|Erro|Blocked|Offline' }).Count
        $comErro += $jerr
        $st = "$($pr.PrinterStatus)"
        $ok = ($st -eq 'Normal' -and -not $jerr)
        $info = "status: $st, fila: $($jobs.Count) doc(s)"
        if ($jerr) { $info += ", $jerr com erro" }
        $po = $portas[$pr.PortName]
        if ($po -and $po.PrinterHostAddress) {
            $porta = if ($po.PortNumber) { [int]$po.PortNumber } else { 9100 }
            $t = Test-Tcp $po.PrinterHostAddress $porta 2000
            if (-not $t.Ok) { $ok = $false; $offline++ }
            $info += ", rede $($po.PrinterHostAddress): " + $(if ($t.Ok) { "responde ($($t.Ms) ms)" } else { 'NÃO responde' })
        }
        '{0} {1,-34} {2}' -f (Mark $ok), $pr.Name, $info
    }
    Head 'O que fazer'
    if ($sp.Status -ne 'Running') { '[AVISO] Spooler parado: use "Reiniciar spooler".' }
    if ($comErro) { '[AVISO] Há documentos travados: use "Destravar fila de impressão".' }
    if ($offline) { '[AVISO] Impressora de rede sem resposta: confira se está ligada, o cabo/Wi-Fi e se o IP mudou (veja no painel da impressora).' }
    if ($sp.Status -eq 'Running' -and -not $comErro -and -not $offline) { '[OK] Nenhum problema encontrado. Se ainda não imprime, use "Imprimir página de teste" e confira o driver.' }
}
T 'impressoras' 'Adicionar impressora de rede (IP)' 'Instala uma impressora pelo IP usando um driver já instalado no PC.' 'AC' {
    $ip = $In.Ip
    $porta = "IP_$ip"
    $t = Test-Tcp $ip 9100 2500
    (Mark $t.Ok) + " Impressora $ip na porta 9100: " + $(if ($t.Ok) { "responde ($($t.Ms) ms)" } else { $t.Msg })
    if (-not (Get-PrinterPort -Name $porta -ErrorAction SilentlyContinue)) { Add-PrinterPort -Name $porta -PrinterHostAddress $ip; "Porta $porta criada." }
    Add-Printer -Name $In.Nome -DriverName $In.Driver -PortName $porta
    "[OK] Impressora '$($In.Nome)' instalada com o driver '$($In.Driver)'."
    'Use "Imprimir página de teste" para confirmar.'
} {
    $ip = [Microsoft.VisualBasic.Interaction]::InputBox('IP ou nome da impressora (ex.: 192.168.0.50)', 'Adicionar impressora de rede', '')
    if ($ip -notmatch '^[a-zA-Z0-9][a-zA-Z0-9.\-]*$') { return $null }
    $drivers = @(Get-PrinterDriver -ErrorAction SilentlyContinue | ForEach-Object { $_.Name } | Sort-Object -Unique)
    $drv = Show-PickDialog 'Adicionar impressora de rede' 'Driver (se o modelo não aparecer, instale antes o driver do fabricante):' $drivers
    if (-not $drv) { return $null }
    $nome = [Microsoft.VisualBasic.Interaction]::InputBox('Nome que vai aparecer para o usuário', 'Adicionar impressora de rede', "Impressora $ip")
    if (-not $nome) { return $null }
    @{ Ip = $ip; Driver = $drv; Nome = ($nome -replace '[\\/,!]', '-') }
}
T 'impressoras' 'Definir impressora padrão' 'Escolhe a impressora padrão de quem executa o painel e desliga o "Windows gerencia a padrão".' '' {
    Set-ItemProperty 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Windows' -Name LegacyDefaultPrinterMode -Value 1 -Type DWord -ErrorAction SilentlyContinue
    $prt = Get-CimInstance Win32_Printer | Where-Object { $_.Name -eq $In } | Select-Object -First 1
    $r = Invoke-CimMethod -InputObject $prt -MethodName SetDefaultPrinter
    if ($r.ReturnValue -eq 0) { "[OK] '$In' agora é a impressora padrão." } else { "[!] Não foi possível definir (código $($r.ReturnValue))." }
} { Show-PickDialog 'Impressora padrão' 'Escolha a impressora padrão:' @(Get-Printer | Sort-Object Name | ForEach-Object { $_.Name }) }
T 'impressoras' 'Imprimir página de teste' 'Envia a página de teste do Windows para a impressora escolhida.' '' {
    $prt = Get-CimInstance Win32_Printer | Where-Object { $_.Name -eq $In } | Select-Object -First 1
    $r = Invoke-CimMethod -InputObject $prt -MethodName PrintTestPage
    if ($r.ReturnValue -eq 0) { "[OK] Página de teste enviada para '$In'." } else { "[!] Falhou (código $($r.ReturnValue)). Rode o 'Diagnóstico de impressão'." }
} { Show-PickDialog 'Página de teste' 'Imprimir página de teste em:' @(Get-Printer | Sort-Object Name | ForEach-Object { $_.Name }) }
T 'impressoras' 'Remover impressora' 'Remove a impressora escolhida deste computador.' 'AC' {
    Remove-Printer -Name $In
    "[OK] Impressora '$In' removida."
} { Show-PickDialog 'Remover impressora' 'Remover qual impressora?' @(Get-Printer | Sort-Object Name | ForEach-Object { $_.Name }) }
T 'impressoras' 'Limpar drivers de impressão sem uso' 'Remove drivers de impressora de outros fabricantes que nenhuma impressora usa.' 'AC' {
    $usados = @(Get-Printer | ForEach-Object { $_.DriverName })
    $sobras = @(Get-PrinterDriver | Where-Object { $usados -notcontains $_.Name -and $_.Manufacturer -notmatch '^Microsoft' -and $_.Name -notmatch '^Microsoft' })
    if (-not $sobras.Count) { '[OK] Nenhum driver sem uso.'; return }
    foreach ($d in $sobras) {
        try { Remove-PrinterDriver -Name $d.Name -ErrorAction Stop; "[OK] Removido: $($d.Name)" } catch { "[AVISO] Mantido (em uso pelo sistema): $($d.Name)" }
    }
}

# ---- Drivers (novos)
T 'seguranca' 'Dispositivos e drivers (lista completa)' 'Todos os dispositivos com fabricante, versão e data do driver. Erros aparecem primeiro.' 'U' { Show-DeviceList }
T 'seguranca' 'Drivers antigos (mais de 3 anos)' 'Drivers de outros fabricantes com mais de 3 anos: candidatos a atualizar.' '' {
    $lim = (Get-Date).AddYears(-3)
    $x = @(Get-CimInstance Win32_PnPSignedDriver | Where-Object { $_.DeviceName -and $_.DriverProviderName -ne 'Microsoft' -and $_.DriverDate -and $_.DriverDate -lt $lim } | Sort-Object DriverDate)
    if ($x.Count) {
        $x | Format-Table DeviceClass, DeviceName, DriverProviderName, DriverVersion, @{ n = 'Data'; e = { $_.DriverDate.ToString('dd/MM/yyyy') } } -AutoSize
        ''
        "[AVISO] $($x.Count) driver(s) antigo(s). Use 'Procurar drivers no Windows Update' ou o site do fabricante do PC."
    } else { '[OK] Nenhum driver de outros fabricantes com mais de 3 anos.' }
}
T 'seguranca' 'Procurar drivers no Windows Update' 'Lista drivers novos que o Windows Update tem para este PC (pode levar alguns minutos).' '' {
    'Consultando o Windows Update...'
    $ses = New-Object -ComObject Microsoft.Update.Session
    $res = $ses.CreateUpdateSearcher().Search("IsInstalled=0 and Type='Driver'")
    if ($res.Updates.Count -eq 0) { '[OK] Nenhum driver novo no Windows Update.'; return }
    foreach ($u in $res.Updates) { '- ' + $u.Title }
    ''
    "[AVISO] $($res.Updates.Count) driver(s) disponível(is). Use 'Instalar drivers do Windows Update' (Modo Técnico)."
}
T 'seguranca' 'Instalar drivers do Windows Update' 'Baixa e instala os drivers novos do Windows Update. Pode pedir reinício.' 'AC' {
    'Consultando o Windows Update...'
    $ses = New-Object -ComObject Microsoft.Update.Session
    $res = $ses.CreateUpdateSearcher().Search("IsInstalled=0 and Type='Driver'")
    if ($res.Updates.Count -eq 0) { '[OK] Nenhum driver novo para instalar.'; return }
    $col = New-Object -ComObject Microsoft.Update.UpdateColl
    foreach ($u in $res.Updates) {
        if (-not $u.EulaAccepted) { "[AVISO] Ignorado (exige aceitar licença no Windows Update): $($u.Title)"; continue }
        [void]$col.Add($u); '- ' + $u.Title
    }
    if ($col.Count -eq 0) { return }
    Head 'Baixando'
    $dl = $ses.CreateUpdateDownloader(); $dl.Updates = $col; [void]$dl.Download()
    Head 'Instalando'
    $ins = $ses.CreateUpdateInstaller(); $ins.Updates = $col; $r = $ins.Install()
    $res2 = switch ($r.ResultCode) { 2 { '[OK] Instalado com sucesso.' } 3 { '[AVISO] Instalado com alguns erros.' } 4 { '[FALHA] A instalação falhou.' } default { "Resultado: $($r.ResultCode)" } }
    $res2
    if ($r.RebootRequired) { '>>> Reinicie o computador para concluir.' }
}

# ---- Sobre
T 'sobre' 'Escolher modo ao abrir' 'Volta a perguntar Modo Técnico ou Modo Consulta na próxima abertura.' 'U' {
    Remove-Item -LiteralPath $ModeFile -Force -ErrorAction SilentlyContinue
    [void][Windows.Forms.MessageBox]::Show('Pronto. Na próxima abertura o TM TECH vai perguntar o modo.', 'TM TECH')
}

# ---- Relatórios
T 'relatorios' 'Histórico de ações deste PC' 'Últimas 200 ações registradas pelo TM TECH nesta máquina.' '' {
    $f = Join-Path $D 'historico.log'
    if (Test-Path -LiteralPath $f) { Get-Content -LiteralPath $f -Tail 200 -Encoding UTF8 } else { 'Nenhuma ação registrada ainda.' }
}
T 'relatorios' 'Gerar relatório completo do PC' 'Ficha, discos, rede, segurança e erros recentes num arquivo TXT.' '' {
    $arq = Join-Path $D ('Relatorios\' + $env:COMPUTERNAME + '-' + (Get-Date -Format 'yyyyMMdd-HHmm') + '.txt')
    $txt = & {
        'TM TECH - Relatório de suporte - ' + (Get-Date -Format 'dd/MM/yyyy HH:mm')
        Get-Ficha
        Head 'Discos (saúde)'
        Get-PhysicalDisk | Format-Table FriendlyName, MediaType, HealthStatus, OperationalStatus -AutoSize | Out-String -Width 200
        Head 'Segurança'
        try { Get-MpComputerStatus | Format-List AntivirusEnabled, RealTimeProtectionEnabled, AntivirusSignatureLastUpdated | Out-String } catch { 'Defender indisponível.' }
        Get-NetFirewallProfile | Format-Table Name, Enabled -AutoSize | Out-String
        Head 'Dispositivos com erro'
        $x = Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object Status -ne 'OK'
        if ($x) { $x | Format-Table Status, Class, FriendlyName -AutoSize | Out-String -Width 200 } else { 'Nenhum.' }
        Head 'Erros críticos (2 dias)'
        Get-WinEvent -FilterHashtable @{ LogName = 'System'; Level = 1, 2; StartTime = (Get-Date).AddDays(-2) } -MaxEvents 15 -ErrorAction SilentlyContinue |
            Format-Table TimeCreated, Id, ProviderName -AutoSize | Out-String -Width 200
    }
    [IO.File]::WriteAllLines($arq, [string[]]($txt | Out-String -Stream), [Text.Encoding]::UTF8)
    $txt
    ''; "Relatório salvo em: $arq"
    Start-Process notepad.exe -ArgumentList ('"{0}"' -f $arq)
}
T 'relatorios' 'Salvar resultado da tela' 'Salva o texto do console atual em TXT.' 'U' { Save-Output }
T 'relatorios' 'Copiar resultado da tela' 'Copia o texto do console para colar no chamado ou WhatsApp.' 'U' { Copy-Output }
T 'relatorios' 'Capturar tela do painel' 'Salva uma imagem PNG do painel na pasta de relatórios.' 'U' { Save-Screenshot }
T 'relatorios' 'Abrir pasta de relatórios' 'Relatórios, backups de drivers e histórico.' 'U' { Start-Process explorer.exe $DataDir }

# ---- Acesso remoto
T 'remoto' 'Mapa da rede (PCs e dispositivos)' 'Lista os PCs, impressoras e equipamentos da rede com nome, IP, MAC e o que cada um aceita. Acesse com um clique.' 'U' { Show-NetworkMap }
T 'remoto' 'AnyDesk deste PC' 'Mostra e copia o ID do AnyDesk deste computador e abre o AnyDesk.' 'U' {
    $id = Get-AnyDeskId
    if ($id) { try { [Windows.Forms.Clipboard]::SetText($id) } catch { }; [void][Windows.Forms.MessageBox]::Show("ID do AnyDesk deste PC:`n`n$(Format-AnyDeskId $id)`n`n(copiado para a área de transferência)", 'AnyDesk', 'OK', 'Information') }
    Open-AnyDesk
}
T 'remoto' 'Conectar por AnyDesk (ID)' 'Digite o ID do AnyDesk do outro computador e conecte.' 'U' { Connect-AnyDeskPrompt }
T 'remoto' 'Área de Trabalho Remota (conectar)' 'Conecta pelo nome ou IP usando a Área de Trabalho Remota do Windows (RDP).' 'U' { Open-Rdp '' }
T 'remoto' 'Habilitar Área de Trabalho Remota neste PC' 'Liga o RDP com autenticação de rede e libera no firewall. Não funciona no Windows Home.' 'AC' {
    $ed = (Get-CimInstance Win32_OperatingSystem).Caption
    if ($ed -match 'Home') { '[AVISO] Este Windows é Home: ele não aceita conexões de Área de Trabalho Remota. Use o AnyDesk.'; return }
    Set-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server' -Name fDenyTSConnections -Value 0
    Set-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp' -Name UserAuthentication -Value 1
    Enable-NetFirewallRule -Group '@FirewallAPI.dll,-28752' -ErrorAction SilentlyContinue
    '[OK] Área de Trabalho Remota habilitada (com autenticação de rede - NLA).'
    L 'Conecte usando' "$env:COMPUTERNAME ou o IP deste PC"
}
T 'remoto' 'Habilitar diagnóstico remoto (WinRM) neste PC' 'Permite verificar a saúde deste PC à distância pelo TM TECH (PowerShell remoto).' 'AC' {
    Enable-PSRemoting -Force -SkipNetworkProfileCheck 2>&1 | ForEach-Object { "$_" }
    $sv = Get-Service WinRM
    (Mark ($sv.Status -eq 'Running')) + " Serviço WinRM: $($sv.Status)"
    'Pronto. No outro PC, abra Acesso Remoto > Mapa da rede e use "Verificar saúde (à distância)".'
}
T 'remoto' 'Como ligar o diagnóstico remoto em todos os PCs (GPO)' 'Passo a passo para ligar o WinRM em todas as estações do domínio de uma vez.' '' {
    Head 'Ligar o diagnóstico remoto (WinRM) em todos os PCs do AD'
    '1. No servidor, abra "Gerenciamento de Política de Grupo" (gpmc.msc).'
    '2. Crie uma GPO (ex.: "TM TECH - Diagnóstico remoto") e vincule à OU das estações.'
    '3. Configuração do Computador > Políticas > Modelos Administrativos > Componentes do Windows >'
    '   Gerenciamento Remoto do Windows (WinRM) > Serviço WinRM:'
    '   "Permitir o gerenciamento remoto do servidor por meio do WinRM" = Habilitado, filtro IPv4 = * (ou a faixa da rede).'
    '4. Configuração do Computador > Políticas > Configurações do Windows > Configurações de Segurança > Serviços do Sistema:'
    '   "Gerenciamento Remoto do Windows (WS-Management)" = Automático.'
    '5. Firewall do Windows Defender com Segurança Avançada > Regras de Entrada > Nova regra predefinida:'
    '   "Gerenciamento Remoto do Windows" (porta 5985), somente perfil Domínio.'
    '6. Nas estações: gpupdate /force (ou reinicie). No Mapa da rede, a coluna "Diag. remoto" passa a mostrar "sim".'
    ''
    '[AVISO] Use uma conta de administrador do domínio no TM TECH e libere somente a rede interna.'
}
T 'remoto' 'Baixar AnyDesk' 'Abre a página oficial de download do AnyDesk.' 'U' { Start-Process 'https://anydesk.com/pt/downloads/windows' }

# ---- Atendimentos
T 'relatorios' 'Abrir atendimento' 'Registra cliente, usuário e problema. Tudo o que você executar fica anotado no atendimento.' 'U' { Start-Atendimento }
T 'relatorios' 'Fechar atendimento' 'Registra a solução, gera o PDF do atendimento e o resumo para o WhatsApp.' 'U' { if ($Script:Atend) { Close-Atendimento } else { [void][Windows.Forms.MessageBox]::Show('Nenhum atendimento aberto.', 'TM TECH') } }
T 'relatorios' 'Atendimentos deste PC' 'Histórico de atendimentos feitos neste computador.' '' {
    $todos = @(Get-ChildItem -LiteralPath $AtendDir -Filter '*.json' -File -ErrorAction SilentlyContinue | ForEach-Object { try { Get-Content -LiteralPath $_.FullName -Raw -Encoding UTF8 | ConvertFrom-Json } catch { } })
    $lista = @($todos | Where-Object { $_.Pc -eq $env:COMPUTERNAME } | Sort-Object Inicio -Descending)
    L 'Computador' $env:COMPUTERNAME
    L 'Atendimentos registrados' $lista.Count
    foreach ($a in $lista) {
        Head ('{0}  {1}' -f ([string]$a.Inicio).Substring(0, 16), $a.Cliente)
        L 'Usuário' $a.Usuario
        L 'Problema' $a.Problema
        L 'Solução' $a.Solucao
        $tag = if ($a.Status -eq 'Resolvido') { '[OK]' } else { '[AVISO]' }
        "$tag Situação: $($a.Status)   •   $($a.Minutos) min   •   $(@($a.Acoes).Count) ferramenta(s)"
    }
    if (-not $lista.Count) { 'Nenhum atendimento registrado neste PC ainda. Use "Abrir atendimento".' }
}
T 'relatorios' 'Relatório de atendimentos do mês (PDF)' 'Quantidade, tempo gasto, clientes, computadores e problemas mais comuns no mês.' 'P' {
    $mes = $In
    $todos = @(Get-ChildItem -LiteralPath $AtendDir -Filter '*.json' -File -ErrorAction SilentlyContinue | ForEach-Object { try { Get-Content -LiteralPath $_.FullName -Raw -Encoding UTF8 | ConvertFrom-Json } catch { } })
    $doMes = @($todos | Where-Object { "$($_.Inicio)".StartsWith($mes) } | Sort-Object Inicio)
    Head "Resumo de $mes"
    L 'Atendimentos' $doMes.Count
    if (-not $doMes.Count) { "Nenhum atendimento registrado em $mes (pasta: $AtendDir)."; return }
    $res = @($doMes | Where-Object Status -eq 'Resolvido').Count
    $min = [double]($doMes | Measure-Object Minutos -Sum).Sum
    L 'Resolvidos' ('{0} ({1:N0}%)' -f $res, (100 * $res / $doMes.Count))
    L 'Pendentes / outros' ($doMes.Count - $res)
    L 'Tempo total' ('{0:N0} min ({1:N1} h)' -f $min, ($min / 60))
    L 'Tempo médio' ('{0:N0} min por atendimento' -f ($min / $doMes.Count))
    L 'Computadores diferentes' (@($doMes | ForEach-Object Pc | Sort-Object -Unique).Count)
    Head 'Por cliente'
    $doMes | Group-Object Cliente | Sort-Object Count -Descending | ForEach-Object {
        [pscustomobject]@{ Cliente = $_.Name; Atendimentos = $_.Count; Minutos = [double]($_.Group | Measure-Object Minutos -Sum).Sum; Resolvidos = @($_.Group | Where-Object Status -eq 'Resolvido').Count }
    } | Format-Table -AutoSize | Out-String -Width 200
    Head 'Ferramentas mais usadas'
    $doMes | ForEach-Object { @($_.Acoes) } | Where-Object { $_ } | Group-Object Ferramenta | Sort-Object Count -Descending | Select-Object -First 12 |
        Format-Table @{ n = 'Ferramenta'; e = { $_.Name } }, @{ n = 'Vezes'; e = { $_.Count } } -AutoSize | Out-String -Width 200
    Head 'Todos os atendimentos'
    $doMes | Select-Object @{ n = 'Data'; e = { ([string]$_.Inicio).Substring(0, 16) } }, Cliente, Usuario, Pc,
        @{ n = 'Problema'; e = { $pb = [string]$_.Problema; if ($pb.Length -gt 50) { $pb.Substring(0, 49) + '…' } else { $pb } } }, Status, Minutos | Format-Table -AutoSize | Out-String -Width 240
} {
    $v = [Microsoft.VisualBasic.Interaction]::InputBox('Mês do relatório (AAAA-MM)', 'Relatório de atendimentos', (Get-Date -Format 'yyyy-MM'))
    if ($v -match '^\d{4}-\d{2}$') { $v } else { $null }
}
T 'relatorios' 'Pasta dos atendimentos' 'Escolha onde salvar os atendimentos (ex.: OneDrive ou servidor, para juntar vários PCs).' 'U' { Set-AtendFolder }

# ---- Atualização
T 'sobre' 'Gerar instalador para usuários (.exe)' 'Cria o Instalar-TM-TECH.exe na Área de Trabalho para enviar aos usuários: dois cliques e está instalado.' 'U' { New-InstallerExe }
T 'sobre' 'Verificar atualizações' 'Procura uma versão nova do TM TECH no GitHub (TulioMoura07/tm-tech) e instala com um clique.' 'U' { Start-UpdateCheck $true }
T 'sobre' 'Voltar para a versão anterior' 'Se uma atualização der problema, restaura a versão guardada antes dela.' 'U' { Restore-PreviousVersion }

# ---- Sobre
T 'sobre' 'Sobre o TM TECH' 'Versão, contato e informações desta máquina.' 'U' { Show-About }
T 'sobre' 'Manual em PDF' 'Abre o manual do TM TECH.' 'U' { Open-AppFile 'Manual.pdf' }
T 'sobre' 'Vídeo tutorial' 'Abre o vídeo tutorial.' 'U' { Open-AppFile 'Tutorial.mp4' }
T 'sobre' 'Instagram @tuliomoura7' 'Abre o Instagram no navegador.' 'U' { Start-Process 'https://instagram.com/tuliomoura7' }
T 'sobre' 'WhatsApp (37) 99145-0502' 'Fale com o suporte pelo WhatsApp.' 'U' { Start-Process 'https://wa.me/5537991450502' }

# ------------------------------------------------------------------ visual
$Scale = 1.0
try { $gtmp = [Drawing.Graphics]::FromHwnd([IntPtr]::Zero); $Scale = $gtmp.DpiX / 96; $gtmp.Dispose() } catch { }
function px([double]$v) { [int][Math]::Round($v * $Scale) }

$C = @{
    Back      = [Drawing.Color]::FromArgb(7, 13, 28)
    Side      = [Drawing.Color]::FromArgb(10, 19, 38)
    Card      = [Drawing.Color]::FromArgb(14, 30, 58)
    CardHover = [Drawing.Color]::FromArgb(20, 45, 86)
    Border    = [Drawing.Color]::FromArgb(30, 64, 115)
    Accent    = [Drawing.Color]::FromArgb(37, 99, 235)
    Cyan      = [Drawing.Color]::FromArgb(56, 189, 248)
    White     = [Drawing.Color]::FromArgb(241, 245, 249)
    Muted     = [Drawing.Color]::FromArgb(148, 163, 184)
    Green     = [Drawing.Color]::FromArgb(34, 197, 94)
    Amber     = [Drawing.Color]::FromArgb(245, 158, 11)
    Red       = [Drawing.Color]::FromArgb(239, 68, 68)
    Console   = [Drawing.Color]::FromArgb(5, 10, 22)
}
$Icons = 'Segoe MDL2 Assets'
$F = @{
    Logo      = New-Object Drawing.Font('Segoe UI', 17, [Drawing.FontStyle]::Bold)
    LogoSub   = New-Object Drawing.Font('Segoe UI', 7.5, [Drawing.FontStyle]::Bold)
    LogoIcon  = New-Object Drawing.Font($Icons, 22)
    Nav       = New-Object Drawing.Font('Segoe UI', 10)
    NavIcon   = New-Object Drawing.Font($Icons, 12)
    Title     = New-Object Drawing.Font('Segoe UI', 17, [Drawing.FontStyle]::Bold)
    Sub       = New-Object Drawing.Font('Segoe UI', 9.5)
    TileIcon  = New-Object Drawing.Font($Icons, 24)
    TileText  = New-Object Drawing.Font('Segoe UI', 10, [Drawing.FontStyle]::Bold)
    ToolIcon  = New-Object Drawing.Font($Icons, 15)
    ToolName  = New-Object Drawing.Font('Segoe UI', 9.75, [Drawing.FontStyle]::Bold)
    ToolDesc  = New-Object Drawing.Font('Segoe UI', 8.5)
    Badge     = New-Object Drawing.Font('Segoe UI', 7, [Drawing.FontStyle]::Bold)
    MetricLbl = New-Object Drawing.Font('Segoe UI', 8.5)
    MetricVal = New-Object Drawing.Font('Segoe UI', 14, [Drawing.FontStyle]::Bold)
    Mono      = New-Object Drawing.Font('Consolas', 10)
    Btn       = New-Object Drawing.Font('Segoe UI', 9, [Drawing.FontStyle]::Bold)
    Label     = New-Object Drawing.Font('Segoe UI', 10)
    Score     = New-Object Drawing.Font('Segoe UI', 24, [Drawing.FontStyle]::Bold)
    RowIcon   = New-Object Drawing.Font($Icons, 10)
}
$TF_L    = [Windows.Forms.TextFormatFlags]'Left, VerticalCenter, EndEllipsis, NoPrefix, SingleLine'
$TF_R    = [Windows.Forms.TextFormatFlags]'Right, VerticalCenter, EndEllipsis, NoPrefix, SingleLine'
$TF_C    = [Windows.Forms.TextFormatFlags]'HorizontalCenter, VerticalCenter, NoPrefix, SingleLine'
$TF_CW   = [Windows.Forms.TextFormatFlags]'HorizontalCenter, Top, WordBreak, NoPrefix'
$TF_WRAP = [Windows.Forms.TextFormatFlags]'Left, Top, WordBreak, EndEllipsis, NoPrefix'

function G([int]$code) { [string][char]$code }
$Sections = @(
    @{ Key = 'inicio';      Title = 'Início';               Glyph = (G 0xE80F); Desc = 'Saúde do PC, diagnóstico e manutenção em poucos cliques' }
    @{ Key = 'assistente';  Title = 'Assistente de Solução'; Glyph = (G 0xE99A); Desc = 'Descreva o problema e receba o roteiro de ferramentas, pesquisa na internet e ajuda da IA.' }
    @{ Key = 'sistema';     Title = 'Sistema e Hardware';   Glyph = (G 0xE7F8); Desc = 'Ficha do computador, peças, processos e programas.' }
    @{ Key = 'manut';       Title = 'Manutenção';           Glyph = (G 0xE90F); Desc = 'SFC, DISM, disco e pontos de restauração. Comece verificando antes de reparar.' }
    @{ Key = 'limpeza';     Title = 'Limpeza e Otimização'; Glyph = (G 0xE945); Desc = 'Temporários do usuário logado, inicialização e desempenho.' }
    @{ Key = 'rede';        Title = 'Rede e Internet';      Glyph = (G 0xE701); Desc = 'Testes com diagnóstico, reset de rede, DNS, Wi-Fi e provedor.' }
    @{ Key = 'impressoras'; Title = 'Impressoras';          Glyph = (G 0xE749); Desc = 'Destravar fila com um clique, testar impressoras de rede e spooler.' }
    @{ Key = 'm365';        Title = 'Microsoft 365';        Glyph = (G 0xE753); Desc = 'Entra ID, Intune, Teams e Outlook.' }
    @{ Key = 'seguranca';   Title = 'Segurança e Drivers';  Glyph = (G 0xEA18); Desc = 'Defender, firewall, atualizações e drivers.' }
    @{ Key = 'servidores';  Title = 'Servidores e ERP';     Glyph = (G 0xE968); Desc = 'Teste de conexão SQL/ERP, lista de servidores, serviços e unidades de rede.' }
    @{ Key = 'licenca';     Title = 'Licenciamento';        Glyph = (G 0xE8D7); Desc = 'Ativação do Windows e Office. Use somente licenças válidas e KMS autorizado.' }
    @{ Key = 'remoto';      Title = 'Acesso Remoto';        Glyph = (G 0xE8AF); Desc = 'Mapa da rede, AnyDesk, Área de Trabalho Remota e verificação de saúde à distância.' }
    @{ Key = 'relatorios';  Title = 'Atendimentos';           Glyph = (G 0xE9F9); Desc = 'Abrir e fechar atendimentos, PDF do atendimento, histórico por PC e relatório do mês.' }
    @{ Key = 'sobre';       Title = 'Sobre';                Glyph = (G 0xE946); Desc = "TM TECH $AppVersion Premium - Túlio Moura" }
)
$SecByKey = @{}; foreach ($s in $Sections) { $SecByKey[$s.Key] = $s }

$HomeTiles = @(
    @{ Title = "Verificação`nGeral do PC";         Glyph = (G 0xE9D9); Go = 'sistema';     Run = 'Verificação geral do PC' }
    @{ Title = "Otimização com`nAntes e Depois";    Glyph = (G 0xE945); Go = 'limpeza';     Run = 'Antes e depois (otimização com relatório PDF)' }
    @{ Title = "Exame Completo`n(PDF)";            Glyph = (G 0xE9F9); Go = 'sistema';     Run = 'Exame completo do PC (PDF)' }
    @{ Title = "Manutenção`ndo Windows";           Glyph = (G 0xE90F); Go = 'manut' }
    @{ Title = "Rede e`nConectividade";            Glyph = (G 0xE701); Go = 'rede' }
    @{ Title = "Impressoras`ne Filas";             Glyph = (G 0xE749); Go = 'impressoras' }
    @{ Title = "Destravar`nImpressão";             Glyph = (G 0xE7BA); Go = 'impressoras'; Run = 'Destravar fila de impressão' }
    @{ Title = "Testar Conexão`n(SQL / ERP)";      Glyph = (G 0xE968); Dialog = $true }
    @{ Title = "Segurança`ne Drivers";             Glyph = (G 0xEA18); Go = 'seguranca' }
    @{ Title = "Gerenciador de`nProcessos";         Glyph = (G 0xE9F5); Go = 'sistema';     Run = 'Gerenciador de processos' }
    @{ Title = "Mapa da Rede`ne Acesso Remoto";   Glyph = (G 0xE8AF); Go = 'remoto';      Run = 'Mapa da rede (PCs e dispositivos)' }
    @{ Title = "Assistente`nde Solução";           Glyph = (G 0xE99A); Go = 'assistente' }
)

function New-RoundPath([Drawing.Rectangle]$r, [int]$rad) {
    $gp = New-Object Drawing.Drawing2D.GraphicsPath
    $dd = [Math]::Max(2, $rad * 2)
    $gp.AddArc([single]$r.X, [single]$r.Y, [single]$dd, [single]$dd, [single]180, [single]90)
    $gp.AddArc([single]($r.Right - $dd), [single]$r.Y, [single]$dd, [single]$dd, [single]270, [single]90)
    $gp.AddArc([single]($r.Right - $dd), [single]($r.Bottom - $dd), [single]$dd, [single]$dd, [single]0, [single]90)
    $gp.AddArc([single]$r.X, [single]($r.Bottom - $dd), [single]$dd, [single]$dd, [single]90, [single]90)
    $gp.CloseFigure()
    , $gp
}
function Draw-Box($g, [Drawing.Rectangle]$r, $fill, $border, [int]$rad) {
    $g.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $gp = New-RoundPath $r $rad
    $br = New-Object Drawing.SolidBrush($fill); $g.FillPath($br, $gp); $br.Dispose()
    if ($border) { $pen = New-Object Drawing.Pen($border, [single]1); $g.DrawPath($pen, $gp); $pen.Dispose() }
    $gp.Dispose()
}
function Draw-Text($g, $text, $font, [Drawing.Rectangle]$r, $color, $flags) {
    [Windows.Forms.TextRenderer]::DrawText($g, [string]$text, $font, $r, $color, $flags)
}
function Rect([int]$x, [int]$y, [int]$w, [int]$h) { [Drawing.Rectangle]::new($x, $y, [Math]::Max(1, $w), [Math]::Max(1, $h)) }
function Set-DoubleBuffer($ctl) {
    try { $ctl.GetType().GetProperty('DoubleBuffered', [Reflection.BindingFlags]'NonPublic, Instance').SetValue($ctl, $true, $null) } catch { }
}
function New-Card([int]$w, [int]$h, $tag, [scriptblock]$paint, [scriptblock]$click) {
    $pn = New-Object Windows.Forms.Panel
    $pn.Size = [Drawing.Size]::new($w, $h)
    $pn.Margin = [Windows.Forms.Padding]::new((px 6))
    $pn.Cursor = [Windows.Forms.Cursors]::Hand
    $pn.BackColor = $C.Back
    $tag.Hover = $false
    $pn.Tag = $tag
    Set-DoubleBuffer $pn
    $pn.Add_Paint($paint)
    $pn.Add_MouseEnter({ param($s, $e) $s.Tag.Hover = $true; $s.Invalidate() })
    $pn.Add_MouseLeave({ param($s, $e) $s.Tag.Hover = $false; $s.Invalidate() })
    $pn.Add_Click($click)
    $pn
}
function New-FlatButton([string]$text, $back, [scriptblock]$click) {
    $b = New-Object Windows.Forms.Button
    $b.Text = $text
    $b.FlatStyle = 'Flat'
    $b.FlatAppearance.BorderSize = 0
    $b.BackColor = $back
    $b.ForeColor = $C.White
    $b.Font = $F.Btn
    $b.AutoSize = $true
    $b.Padding = [Windows.Forms.Padding]::new((px 8), (px 2), (px 8), (px 2))
    $b.Margin = [Windows.Forms.Padding]::new((px 4), (px 5), (px 0), (px 5))
    $b.Cursor = [Windows.Forms.Cursors]::Hand
    $b.Add_Click($click)
    $b
}

# ------------------------------------------------------------------ escolha do modo ao abrir
$ModeFile = Join-Path $env:LOCALAPPDATA 'TM-Tech\modo.txt'
function Show-ModeChooser {
    $Script:ModeChoice = $null
    $dlg = New-Object Windows.Forms.Form
    $dlg.Text = $MainTitle
    $dlg.FormBorderStyle = 'FixedSingle'
    $dlg.MaximizeBox = $false
    $dlg.StartPosition = 'CenterScreen'
    $dlg.ClientSize = [Drawing.Size]::new((px 620), (px 340))
    $dlg.BackColor = $C.Side
    $dlg.ForeColor = $C.White
    try { $dlg.Icon = New-Object Drawing.Icon((Join-Path $AppDir 'TM-Tech.ico')) } catch { }
    $topo = New-Object Windows.Forms.Panel
    $topo.Dock = 'Top'
    $topo.Height = px 96
    Set-DoubleBuffer $topo
    $topo.Add_Paint({
        param($s, $e)
        $g = $e.Graphics
        $g.Clear($C.Side)
        Draw-Text $g (G 0xE7F4) $F.LogoIcon (Rect (px 24) (px 18) (px 44) (px 44)) $C.Cyan $TF_C
        Draw-Text $g "TM TECH $AppVersion  PREMIUM" $F.Title (Rect (px 78) (px 14) (px 500) (px 36)) $C.White $TF_L
        Draw-Text $g 'Como você quer abrir a Central de Suporte?' $F.Sub (Rect (px 80) (px 52) (px 500) (px 24)) $C.Muted $TF_L
    })
    $dlg.Controls.Add($topo)
    $cardPaint = {
        param($s, $e)
        $g = $e.Graphics; $t = $s.Tag
        $g.Clear($C.Side)
        $fill = if ($t.Hover) { $C.CardHover } else { $C.Card }
        $bd = if ($t.Hover) { $t.Color } else { $C.Border }
        Draw-Box $g (Rect 1 1 ($s.Width - 3) ($s.Height - 3)) $fill $bd (px 12)
        Draw-Text $g $t.Glyph $F.TileIcon (Rect (px 14) (px 14) (px 44) (px 44)) $t.Color $TF_C
        Draw-Text $g $t.Title $F.TileText (Rect (px 64) (px 16) ($s.Width - (px 74)) (px 22)) $C.White $TF_L
        Draw-Text $g $t.Sub $F.ToolDesc (Rect (px 64) (px 38) ($s.Width - (px 74)) (px 18)) $t.Color $TF_L
        Draw-Text $g $t.Desc $F.ToolDesc (Rect (px 16) (px 68) ($s.Width - (px 30)) ($s.Height - (px 74))) $C.Muted $TF_WRAP
    }
    $cardClick = { param($s, $e) $Script:ModeChoice = $s.Tag.Mode; $s.FindForm().Close() }
    $c1 = New-Card (px 270) (px 160) @{ Mode = 'admin'; Title = 'Modo Técnico'; Sub = 'Administrador - recomendado'; Glyph = (G 0xE7EF); Color = $C.Amber; Desc = 'Todas as ferramentas: reparos, SFC, DISM, impressoras, rede e drivers. O Windows vai pedir permissão.' } $cardPaint $cardClick
    $c1.Location = [Drawing.Point]::new((px 28), (px 104))
    $c2 = New-Card (px 270) (px 160) @{ Mode = 'normal'; Title = 'Modo Consulta'; Sub = 'Usuário comum'; Glyph = (G 0xE77B); Color = $C.Cyan; Desc = 'Diagnósticos e consultas sem alterar o sistema. Dá para mudar para o modo técnico depois.' } $cardPaint $cardClick
    $c2.Location = [Drawing.Point]::new((px 322), (px 104))
    $chk = New-Object Windows.Forms.CheckBox
    $chk.Text = 'Lembrar minha escolha (para perguntar de novo: Sobre > Escolher modo ao abrir)'
    $chk.ForeColor = $C.Muted
    $chk.Font = $F.ToolDesc
    $chk.AutoSize = $true
    $chk.Location = [Drawing.Point]::new((px 30), (px 290))
    $dlg.Controls.AddRange(@($c1, $c2, $chk))
    [void]$dlg.ShowDialog()
    $lembrar = $chk.Checked
    $dlg.Dispose()
    if ($Script:ModeChoice -and $lembrar) {
        try { New-Item -ItemType Directory -Force -Path (Split-Path $ModeFile) | Out-Null; [IO.File]::WriteAllText($ModeFile, $Script:ModeChoice) } catch { }
    }
    $Script:ModeChoice
}
if (-not $IsAdmin -and -not $Normal -and -not $Restart) {
    $modo = $null
    try { if (Test-Path -LiteralPath $ModeFile) { $modo = ([IO.File]::ReadAllText($ModeFile)).Trim() } } catch { }
    if ($modo -ne 'admin' -and $modo -ne 'normal') { $modo = Show-ModeChooser }
    if (-not $modo) { Exit-AppMutex; return }
    if ($modo -eq 'admin') {
        $ok = $false
        Exit-AppMutex
        try { Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -ArgumentList $LaunchArgs; $ok = $true } catch { }
        if ($ok) { return }
        # permissão negada: continua no modo consulta
        $AppMutex = New-Object System.Threading.Mutex($false, 'Local\TMTech-CentralSuporte')
        try { [void]$AppMutex.WaitOne(0) } catch { }
        [void][Windows.Forms.MessageBox]::Show('A permissão de administrador foi cancelada. O TM TECH vai abrir no Modo Consulta.', 'TM TECH', 'OK', 'Information')
    }
}

# ------------------------------------------------------------------ janela principal
$form = New-Object Windows.Forms.Form
$form.Text = $MainTitle
$form.BackColor = $C.Back
$form.ForeColor = $C.White
$form.StartPosition = 'CenterScreen'
$form.Size = [Drawing.Size]::new((px 1280), (px 800))
$form.MinimumSize = [Drawing.Size]::new((px 1000), (px 640))
$form.WindowState = 'Maximized'
$form.KeyPreview = $true
try { $form.Icon = New-Object Drawing.Icon((Join-Path $AppDir 'TM-Tech.ico')) } catch { }

# ---- área principal (adicionada antes da lateral para o Dock funcionar)
$main = New-Object Windows.Forms.Panel
$main.Dock = 'Fill'
$main.Padding = [Windows.Forms.Padding]::new((px 20), (px 14), (px 20), (px 14))
$form.Controls.Add($main)

# ---- barra lateral
$side = New-Object Windows.Forms.Panel
$side.Dock = 'Left'
$side.Width = px 236
$side.BackColor = $C.Side
$form.Controls.Add($side)

$nav = New-Object Windows.Forms.FlowLayoutPanel
$nav.Dock = 'Fill'
$nav.FlowDirection = 'TopDown'
$nav.WrapContents = $false
$nav.AutoScroll = $true
$nav.BackColor = $C.Side
$nav.Padding = [Windows.Forms.Padding]::new(0, (px 2), 0, 0)
$side.Controls.Add($nav)

$footer = New-Object Windows.Forms.Panel
$footer.Dock = 'Bottom'
$footer.Height = px 56
$footer.BackColor = $C.Side
Set-DoubleBuffer $footer
$footer.Add_Paint({
    param($s, $e)
    $g = $e.Graphics
    $pen = New-Object Drawing.Pen($C.Border); $g.DrawLine($pen, (px 16), 0, $s.Width - (px 16), 0); $pen.Dispose()
    Draw-Text $g 'Túlio Moura  |  TI e Infraestrutura' $F.ToolName (Rect (px 18) (px 8) ($s.Width - (px 20)) (px 20)) $C.White $TF_L
    Draw-Text $g '@tuliomoura7  •  (37) 99145-0502' $F.ToolDesc (Rect (px 18) (px 30) ($s.Width - (px 20)) (px 18)) $C.Cyan $TF_L
})
$side.Controls.Add($footer)

$logo = New-Object Windows.Forms.Panel
$logo.Dock = 'Top'
$logo.Height = px 78
$logo.BackColor = $C.Side
Set-DoubleBuffer $logo
$logo.Add_Paint({
    param($s, $e)
    $g = $e.Graphics
    Draw-Text $g (G 0xE7F4) $F.LogoIcon (Rect (px 12) (px 12) (px 44) (px 44)) $C.Cyan $TF_C
    Draw-Text $g (G 0xE713) $F.NavIcon (Rect (px 12) (px 10) (px 44) (px 40)) $C.White $TF_C
    $sz = [Windows.Forms.TextRenderer]::MeasureText($g, 'TM TECH', $F.Logo, [Drawing.Size]::new(500, 100), $TF_L)
    Draw-Text $g 'TM TECH' $F.Logo (Rect (px 58) (px 8) ($sz.Width + (px 2)) (px 34)) $C.White $TF_L
    Draw-Text $g $AppVersion $F.Logo (Rect ((px 58) + $sz.Width) (px 8) (px 60) (px 34)) $C.Cyan $TF_L
    $pill = Rect (px 60) (px 44) (px 92) (px 20)
    Draw-Box $g $pill $C.Side $C.Cyan (px 9)
    Draw-Text $g 'P R E M I U M' $F.LogoSub $pill $C.White $TF_C
})
$side.Controls.Add($logo)

# ---- conteúdo: cabeçalho, indicadores e página
$content = New-Object Windows.Forms.Panel
$content.Dock = 'Fill'
$main.Controls.Add($content)

$metricsBar = New-Object Windows.Forms.TableLayoutPanel
$metricsBar.Dock = 'Top'
$metricsBar.Height = px 84
$metricsBar.ColumnCount = 5
$metricsBar.RowCount = 1
$metricsBar.Padding = [Windows.Forms.Padding]::new(0, (px 4), 0, (px 10))
for ($i = 0; $i -lt 5; $i++) { [void]$metricsBar.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle([Windows.Forms.SizeType]::Percent, 20))) }
$main.Controls.Add($metricsBar)

$header = New-Object Windows.Forms.Panel
$header.Dock = 'Top'
$header.Height = px 78
Set-DoubleBuffer $header
$main.Controls.Add($header)

$btnElevate = New-FlatButton '  Reabrir como administrador  ' $C.Amber { Restart-Elevated }
$btnElevate.ForeColor = [Drawing.Color]::FromArgb(20, 20, 20)
$btnElevate.Anchor = 'Top, Right'
$btnElevate.Visible = -not $IsAdmin
$header.Controls.Add($btnElevate)
$btnAtend = New-FlatButton '  + Abrir atendimento  ' $C.Accent { if ($Script:Atend) { Close-Atendimento } else { Start-Atendimento } }
$btnAtend.AutoSize = $false
$btnAtend.Height = px 28
$header.Controls.Add($btnAtend)
$btnUpdate = New-FlatButton '  Nova versão disponível  ' $C.Green { Invoke-Update }
$btnUpdate.AutoSize = $false
$btnUpdate.Height = px 28
$btnUpdate.ForeColor = [Drawing.Color]::FromArgb(10, 30, 15)
$btnUpdate.Visible = $false
$header.Controls.Add($btnUpdate)
$btnElevate.AutoSize = $false
$btnElevate.Height = px 22
$btnAtend.Height = px 22
$btnUpdate.Height = px 22
$Script:AnyDeskId = ''
$btnAnyDesk = New-FlatButton '  AnyDesk  ' $C.Red { if ($Script:AnyDeskId) { try { [Windows.Forms.Clipboard]::SetText($Script:AnyDeskId) } catch { }; $statusLbl.Text = "ID do AnyDesk copiado: $(Format-AnyDeskId $Script:AnyDeskId)" }; Open-AnyDesk }
$btnAnyDesk.AutoSize = $false
$btnAnyDesk.Height = px 22
$btnAnyDesk.Visible = $false
$header.Controls.Add($btnAnyDesk)
function Set-HeaderButtons {
    $x = $header.Width - (px 2)
    foreach ($b in @($btnElevate, $btnUpdate, $btnAtend, $btnAnyDesk)) {
        if (-not $b.Visible) { continue }
        $b.Width = [Windows.Forms.TextRenderer]::MeasureText($b.Text, $b.Font).Width + (px 34)
        $x -= $b.Width
        $b.Location = [Drawing.Point]::new($x, (px 54))
        $x -= (px 8)
    }
}
$header.Add_Resize({ Set-HeaderButtons })

$header.Add_Paint({
    param($s, $e)
    $g = $e.Graphics
    $circle = Rect 0 (px 8) (px 54) (px 54)
    $g.SmoothingMode = 'AntiAlias'
    $br = New-Object Drawing.SolidBrush($C.Card); $g.FillEllipse($br, $circle); $br.Dispose()
    $pen = New-Object Drawing.Pen($C.Cyan, [single](px 2)); $g.DrawEllipse($pen, $circle); $pen.Dispose()
    $sec = $SecByKey[$Script:CurrentSection]
    Draw-Text $g $sec.Glyph $F.TileIcon $circle $C.Cyan $TF_C
    $title = if ($Script:CurrentSection -eq 'inicio') { 'Central de Suporte TI' } else { $sec.Title }
    Draw-Text $g $title $F.Title (Rect (px 68) (px 6) ($s.Width - (px 620)) (px 36)) $C.White $TF_L
    Draw-Text $g $sec.Desc $F.Sub (Rect (px 70) (px 42) ($s.Width - (px 640)) (px 24)) $C.Muted $TF_L
    # computador e usuário em destaque
    $usr = ($Ctx.User -split '\\')[-1]
    $mode = if ($IsAdmin) { 'MODO TÉCNICO' } else { 'MODO CONSULTA' }
    $mcol = if ($IsAdmin) { $C.Green } else { $C.Amber }
    $szPc = [Windows.Forms.TextRenderer]::MeasureText($g, $env:COMPUTERNAME, $F.Title, [Drawing.Size]::new(900, 60), $TF_L)
    $xPc = $s.Width - $szPc.Width - (px 4)
    Draw-Text $g (G 0xE7F8) $F.ToolIcon (Rect ($xPc - (px 30)) (px 4) (px 28) (px 34)) $C.Cyan $TF_C
    Draw-Text $g $env:COMPUTERNAME $F.Title (Rect $xPc (px 2) ($szPc.Width + (px 2)) (px 36)) $C.White $TF_L
    $szMode = [Windows.Forms.TextRenderer]::MeasureText($g, $mode, $F.Badge, [Drawing.Size]::new(400, 40), $TF_C)
    $pill = Rect ($s.Width - $szMode.Width - (px 22)) (px 34) ($szMode.Width + (px 18)) (px 16)
    Draw-Box $g $pill $C.Back $mcol (px 7)
    Draw-Text $g $mode $F.Badge $pill $mcol $TF_C
    Draw-Text $g (G 0xE77B) $F.RowIcon (Rect ($pill.X - (px 230)) (px 32) (px 20) (px 20)) $C.Cyan $TF_C
    Draw-Text $g ('Logado: ' + $usr) $F.TileText (Rect ($pill.X - (px 208)) (px 31) (px 202) (px 22)) $C.Cyan $TF_L
})

# ---- indicadores (CPU, RAM, disco, rede, ligado há) - coletados em segundo plano
$Metrics = @{}
foreach ($m in @(
        @{ Key = 'cpu'; Label = 'Processador'; Glyph = (G 0xE9D9); Task = 'Detalhes do processador' },
        @{ Key = 'ram'; Label = 'Memória RAM'; Glyph = (G 0xE950); Task = 'Detalhes da memória RAM' },
        @{ Key = 'disk'; Label = "Disco $env:SystemDrive"; Glyph = (G 0xEDA2); Task = 'Detalhes dos discos' },
        @{ Key = 'net'; Label = 'Rede'; Glyph = (G 0xE701); Task = 'Detalhes da rede e provedor' },
        @{ Key = 'up'; Label = 'Ligado há'; Glyph = (G 0xE823); Task = 'Tempo ligado e desligamentos' })) {
    $pn = New-Object Windows.Forms.Panel
    $pn.Cursor = [Windows.Forms.Cursors]::Hand
    $m.Sub = ''; $m.Hover = $false
    $pn.Add_MouseEnter({ param($s, $e) $s.Tag.Hover = $true; $s.Invalidate() })
    $pn.Add_MouseLeave({ param($s, $e) $s.Tag.Hover = $false; $s.Invalidate() })
    $pn.Add_Click({ param($s, $e) Invoke-HealthFix $s.Tag.Task })
    $pn.Dock = 'Fill'
    $pn.Margin = [Windows.Forms.Padding]::new(0, 0, (px 10), 0)
    $m.Value = '...'; $m.Pct = -1; $m.Hist = $null
    if ($m.Key -eq 'cpu' -or $m.Key -eq 'ram') { $m.Hist = New-Object System.Collections.ArrayList }
    $pn.Tag = $m
    Set-DoubleBuffer $pn
    $pn.Add_Paint({
        param($s, $e)
        $g = $e.Graphics; $t = $s.Tag
        $g.Clear($C.Back)
        $bd = if ($t.Hover) { $C.Cyan } else { $C.Border }
        Draw-Box $g (Rect 0 0 ($s.Width - 1) ($s.Height - 1)) $C.Card $bd (px 10)
        # gráfico de histórico (CPU e RAM), discreto, atrás do texto
        $hist = $t.Hist
        if ($null -ne $hist -and $hist.Count -ge 2) {
            $x0 = px 50; $x1 = $s.Width - (px 12); $y0 = px 26; $y1 = $s.Height - (px 16)
            $slots = 40; $n = $hist.Count
            $pts = New-Object 'System.Collections.Generic.List[System.Drawing.PointF]'
            for ($i = 0; $i -lt $n; $i++) {
                $x = $x0 + ($x1 - $x0) * ($slots - $n + $i) / ($slots - 1)
                $y = $y1 - ($y1 - $y0) * [Math]::Min(100, [double]$hist[$i]) / 100
                $pts.Add([Drawing.PointF]::new([single]$x, [single]$y))
            }
            $g.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::AntiAlias
            $area = New-Object 'System.Collections.Generic.List[System.Drawing.PointF]'
            $area.AddRange($pts)
            $area.Add([Drawing.PointF]::new($pts[$pts.Count - 1].X, [single]$y1))
            $area.Add([Drawing.PointF]::new($pts[0].X, [single]$y1))
            $br = New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb(38, $C.Cyan)); $g.FillPolygon($br, $area.ToArray()); $br.Dispose()
            $pen = New-Object Drawing.Pen([Drawing.Color]::FromArgb(140, $C.Cyan), [single](px 1.5)); $g.DrawLines($pen, $pts.ToArray()); $pen.Dispose()
        }
        Draw-Text $g $t.Glyph $F.ToolIcon (Rect (px 10) 0 (px 34) ($s.Height - (px 6))) $C.Cyan $TF_C
        $lbl = if ($t.Sub) { $t.Label + '  •  ' + $t.Sub } else { $t.Label }
        Draw-Text $g $lbl $F.MetricLbl (Rect (px 50) (px 6) ($s.Width - (px 56)) (px 18)) $C.Muted $TF_L
        if ($t.Hover) { Draw-Text $g 'detalhes ›' $F.Badge (Rect ($s.Width - (px 80)) (px 26) (px 70) (px 16)) $C.Cyan $TF_R }
        Draw-Text $g $t.Value $F.MetricVal (Rect (px 50) (px 22) ($s.Width - (px 56)) (px 28)) $C.White $TF_L
        if ($t.Pct -ge 0) {
            $bar = Rect (px 50) ($s.Height - (px 12)) ($s.Width - (px 64)) (px 5)
            $br = New-Object Drawing.SolidBrush($C.Border); $g.FillRectangle($br, $bar); $br.Dispose()
            $col = if ($t.Pct -ge 90) { $C.Red } elseif ($t.Pct -ge 70) { $C.Amber } else { $C.Green }
            $fillW = [int]($bar.Width * [Math]::Min(100, $t.Pct) / 100)
            if ($fillW -gt 0) { $br = New-Object Drawing.SolidBrush($col); $g.FillRectangle($br, (Rect $bar.X $bar.Y $fillW $bar.Height)); $br.Dispose() }
        }
    })
    $metricsBar.Controls.Add($pn)
    $Metrics[$m.Key] = $pn
}
function Set-Metric([string]$key, [string]$value, [double]$pct, [string]$sub = '') {
    $pn = $Metrics[$key]
    $pn.Tag.Value = $value; $pn.Tag.Pct = $pct; $pn.Tag.Sub = $sub
    if ($null -ne $pn.Tag.Hist -and $pct -ge 0) {
        [void]$pn.Tag.Hist.Add($pct)
        while ($pn.Tag.Hist.Count -gt 40) { $pn.Tag.Hist.RemoveAt(0) }
    }
    $pn.Invalidate()
}
# Código que roda em segundo plano (não trava a janela)
$MetricsCode = @'
$m = @{}
try { $m.Cpu = [int](Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'" -ErrorAction Stop).PercentProcessorTime } catch { }
if ($null -eq $m.Cpu) { try { $m.Cpu = [int](Get-CimInstance Win32_Processor -ErrorAction Stop | Measure-Object LoadPercentage -Average).Average } catch { } }
try {
    $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
    $m.RamPct = [int][Math]::Round(100 * (1 - $os.FreePhysicalMemory / $os.TotalVisibleMemorySize))
    $m.RamGB = $os.TotalVisibleMemorySize / 1MB
    $m.Boot = $os.LastBootUpTime
} catch { }
try {
    $dk = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'" -ErrorAction Stop
    $m.DiskPct = [int][Math]::Round(100 * (1 - $dk.FreeSpace / $dk.Size))
    $m.DiskFree = $dk.FreeSpace / 1GB
} catch { }
try {
    $cfg = Get-NetIPConfiguration -ErrorAction Stop | Where-Object { $_.IPv4DefaultGateway } | Select-Object -First 1
    if ($cfg) { $m.Net = @($cfg.IPv4Address)[0].IPAddress; $m.NetSub = $cfg.InterfaceAlias } else { $m.Net = 'Sem gateway'; $m.NetSub = 'verifique o cabo/Wi-Fi' }
} catch {
    $m.Net = $(if ([Net.NetworkInformation.NetworkInterface]::GetIsNetworkAvailable()) { 'Conectada' } else { 'Sem rede' })
}
[pscustomobject]$m
'@
function Set-MetricsFromData($d) {
    if (-not $d) { return }
    if ($null -ne $d.Cpu) { Set-Metric 'cpu' "$($d.Cpu)%" $d.Cpu 'em uso' } else { Set-Metric 'cpu' '-' -1 }
    if ($null -ne $d.RamPct) { Set-Metric 'ram' "$($d.RamPct)%" $d.RamPct ('{0:N0} GB' -f $d.RamGB) } else { Set-Metric 'ram' '-' -1 }
    if ($null -ne $d.DiskPct) { Set-Metric 'disk' "$($d.DiskPct)%" $d.DiskPct ('{0:N0} GB livres' -f $d.DiskFree) } else { Set-Metric 'disk' '-' -1 }
    if ($d.Boot) {
        $up = (Get-Date) - $d.Boot
        $upTxt = if ($up.Days -gt 0) { '{0}d {1}h' -f $up.Days, $up.Hours } else { '{0}h {1}min' -f $up.Hours, $up.Minutes }
        $upPct = if ($up.TotalDays -ge 7) { 95 } elseif ($up.TotalDays -ge 3) { 75 } else { 20 }
        Set-Metric 'up' $upTxt $upPct ('desde {0:dd/MM HH:mm}' -f $d.Boot)
    }
    if ($d.Net) { Set-Metric 'net' $d.Net -1 $d.NetSub }
}
$Script:MetricsBusy = $false
$Script:MetricsRS = $null
function Start-MetricsUpdate {
    if ($Script:MetricsBusy) { return }
    if (-not $Script:MetricsRS) {
        try { $Script:MetricsRS = [runspacefactory]::CreateRunspace(); $Script:MetricsRS.Open() } catch { $Script:MetricsRS = $null; return }
    }
    $Script:MetricsBusy = $true
    Start-BgJob $MetricsCode @{} { param($out, $st) $Script:MetricsBusy = $false; Set-MetricsFromData (@($out) | Select-Object -First 1) } $null $Script:MetricsRS
}

# ---- página inicial: painel de saúde + atalhos
$homePage = New-Object Windows.Forms.Panel
$homePage.Dock = 'Fill'
$content.Controls.Add($homePage)

$tilesFlow = New-Object Windows.Forms.FlowLayoutPanel
$tilesFlow.Dock = 'Fill'
$tilesFlow.AutoScroll = $true
$tilesFlow.Padding = [Windows.Forms.Padding]::new(0, (px 2), 0, 0)
$homePage.Controls.Add($tilesFlow)

$tilesTitle = New-Object Windows.Forms.Label
$tilesTitle.Dock = 'Top'
$tilesTitle.Height = px 24
$tilesTitle.Font = $F.ToolName
$tilesTitle.ForeColor = $C.Muted
$tilesTitle.TextAlign = 'BottomLeft'
$tilesTitle.Text = 'ACESSO RÁPIDO'
$homePage.Controls.Add($tilesTitle)

$healthRow = New-Object Windows.Forms.Panel
$healthRow.Dock = 'Top'
$healthRow.Height = px 210
$homePage.Controls.Add($healthRow)

# -- lista de diagnóstico (direita)
$alertsWrap = New-Object Windows.Forms.Panel
$alertsWrap.Dock = 'Fill'
$alertsWrap.Padding = [Windows.Forms.Padding]::new((px 12), 0, (px 6), (px 10))
$healthRow.Controls.Add($alertsWrap)

$alertsBox = New-Object Windows.Forms.Panel
$alertsBox.Dock = 'Fill'
$alertsBox.Padding = [Windows.Forms.Padding]::new((px 10), (px 38), (px 8), (px 10))
Set-DoubleBuffer $alertsBox
$alertsWrap.Controls.Add($alertsBox)
$alertsBox.Add_Paint({
    param($s, $e)
    $g = $e.Graphics
    $g.Clear($C.Back)
    Draw-Box $g (Rect 0 0 ($s.Width - 1) ($s.Height - 1)) $C.Card $C.Border (px 12)
    Draw-Text $g (G 0xE9D9) $F.NavIcon (Rect (px 12) (px 8) (px 24) (px 24)) $C.Cyan $TF_C
    Draw-Text $g 'Diagnóstico rápido do PC' $F.ToolName (Rect (px 40) (px 8) (px 260) (px 24)) $C.White $TF_L
    $n = @($Script:HealthChecks).Count
    $txt = if ($Script:HealthBusy) { 'Analisando o computador...' } elseif ($n) { "$n itens verificados  •  Resolver corrige  •  lupa pesquisa a solução" } else { '' }
    Draw-Text $g $txt $F.ToolDesc (Rect (px 300) (px 8) ($s.Width - (px 316)) (px 24)) $C.Muted $TF_R
})

$alertsFlow = New-Object Windows.Forms.FlowLayoutPanel
$alertsFlow.Dock = 'Fill'
$alertsFlow.AutoScroll = $true
$alertsFlow.FlowDirection = 'LeftToRight'
$alertsFlow.WrapContents = $true
$alertsFlow.BackColor = $C.Card
$alertsBox.Controls.Add($alertsFlow)

function Get-AlertRowWidth {
    $w = $alertsFlow.ClientSize.Width - [Windows.Forms.SystemInformation]::VerticalScrollBarWidth - (px 4)
    if ($w -ge (px 760)) { [int](($w - (px 8)) / 2) } else { [Math]::Max((px 200), $w) }
}
$alertsFlow.Add_Resize({
    $w = Get-AlertRowWidth
    foreach ($row in @($alertsFlow.Controls)) { $row.Width = $w }
})

function Get-RowZones([int]$w, $k) {
    $z = @{ Fix = $null; Search = $null }
    if ($k.State -eq 'ok') { return $z }
    if ($k.Fix) { $z.Fix = @(($w - (px 92)), $w); $z.Search = @(($w - (px 122)), ($w - (px 94))) }
    else { $z.Search = @(($w - (px 32)), $w) }
    $z
}
$rowPaint = {
    param($s, $e)
    $g = $e.Graphics; $t = $s.Tag; $k = $t.Check
    $g.Clear($C.Card)
    $z = Get-RowZones $s.Width $k
    if ($t.Hover -and $k.State -ne 'ok') { Draw-Box $g (Rect 0 0 ($s.Width - 1) ($s.Height - 1)) $C.CardHover $null (px 6) }
    $col = switch ($k.State) { 'ok' { $C.Green } 'warn' { $C.Amber } default { $C.Red } }
    $glyph = switch ($k.State) { 'ok' { G 0xE73E } 'warn' { G 0xE7BA } default { G 0xEA39 } }
    Draw-Text $g $glyph $F.RowIcon (Rect (px 4) 0 (px 26) $s.Height) $col $TF_C
    $nameW = [Math]::Min((px 190), [int]($s.Width * 0.38))
    Draw-Text $g $k.Name $F.ToolName (Rect (px 32) 0 $nameW $s.Height) $C.White $TF_L
    $fim = if ($z.Search) { $z.Search[0] - (px 4) } else { $s.Width - (px 8) }
    Draw-Text $g $k.Detail $F.ToolDesc (Rect ((px 36) + $nameW) 0 ($fim - (px 36) - $nameW) $s.Height) $C.Muted $TF_L
    if ($z.Search) { Draw-Text $g (G 0xE721) $F.RowIcon (Rect $z.Search[0] 0 ($z.Search[1] - $z.Search[0]) $s.Height) $C.Muted $TF_C }
    if ($z.Fix) { Draw-Text $g 'Resolver  ›' $F.Btn (Rect $z.Fix[0] 0 ($z.Fix[1] - $z.Fix[0] - (px 6)) $s.Height) $C.Cyan $TF_R }
    $pen = New-Object Drawing.Pen($C.Border); $g.DrawLine($pen, (px 32), $s.Height - 1, $s.Width - (px 4), $s.Height - 1); $pen.Dispose()
}
$rowClick = {
    param($s, $e)
    $k = $s.Tag.Check
    if ($k.State -eq 'ok') { return }
    $x = $s.PointToClient([Windows.Forms.Control]::MousePosition).X
    $z = Get-RowZones $s.Width $k
    if ($z.Search -and $x -ge $z.Search[0] -and $x -le $z.Search[1]) { Open-WebSearch ("Windows $($k.Name) $($k.Detail) como resolver"); return }
    if ($k.Fix) { Invoke-HealthFix $k.Fix }
}

# -- nota de saúde (esquerda)
$scoreCard = New-Object Windows.Forms.Panel
$scoreCard.Dock = 'Left'
$scoreCard.Width = px 316
$scoreCard.Tag = @{ Score = -1; Label = 'Analisando...'; Bad = 0; Warn = 0; Time = '' }
Set-DoubleBuffer $scoreCard
$healthRow.Controls.Add($scoreCard)

function Get-ScoreColor([int]$score) {
    if ($score -lt 0) { $C.Cyan } elseif ($score -ge 85) { $C.Green } elseif ($score -ge 50) { $C.Amber } else { $C.Red }
}
$scoreCard.Add_Paint({
    param($s, $e)
    $g = $e.Graphics; $t = $s.Tag
    $g.Clear($C.Back)
    Draw-Box $g (Rect 0 0 ($s.Width - 1) ($s.Height - (px 11))) $C.Card $C.Border (px 12)
    $ring = Rect (px 24) (px 18) (px 112) (px 112)
    $g.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $pen = New-Object Drawing.Pen($C.Border, [single](px 10)); $g.DrawEllipse($pen, $ring); $pen.Dispose()
    $col = Get-ScoreColor $t.Score
    if ($t.Score -gt 0) {
        $pen = New-Object Drawing.Pen($col, [single](px 10))
        $pen.StartCap = [Drawing.Drawing2D.LineCap]::Round; $pen.EndCap = [Drawing.Drawing2D.LineCap]::Round
        $g.DrawArc($pen, $ring, [single]-90, [single](3.6 * $t.Score)); $pen.Dispose()
    }
    $num = if ($t.Score -ge 0) { [string]$t.Score } else { '...' }
    Draw-Text $g $num $F.Score (Rect $ring.X ($ring.Y + (px 24)) $ring.Width (px 46)) $C.White $TF_C
    Draw-Text $g 'de 100' $F.ToolDesc (Rect $ring.X ($ring.Y + (px 68)) $ring.Width (px 18)) $C.Muted $TF_C
    $x = px 152; $w = $s.Width - $x - (px 12)
    Draw-Text $g 'SAÚDE DO COMPUTADOR' $F.Badge (Rect $x (px 26) $w (px 16)) $C.Muted $TF_L
    Draw-Text $g $t.Label $F.MetricVal (Rect $x (px 42) $w (px 30)) $col $TF_L
    if ($t.Score -ge 0) {
        Draw-Text $g ('{0} crítico(s)  •  {1} aviso(s)' -f $t.Bad, $t.Warn) $F.ToolDesc (Rect $x (px 76) $w (px 18)) $C.White $TF_L
        Draw-Text $g ('Verificado às ' + $t.Time) $F.ToolDesc (Rect $x (px 96) $w (px 18)) $C.Muted $TF_L
    } else {
        Draw-Text $g 'Aguarde alguns segundos...' $F.ToolDesc (Rect $x (px 76) $w (px 18)) $C.Muted $TF_L
    }
})
$btnCheck = New-FlatButton 'Verificar agora' $C.Accent { Start-HealthCheck }
$btnCheck.AutoSize = $false
$btnCheck.Size = [Drawing.Size]::new((px 126), (px 34))
$btnQuick = New-FlatButton 'Assistente de limpeza' $C.Border { Start-CleanupAssistant $true }
$btnQuick.AutoSize = $false
$btnQuick.Size = [Drawing.Size]::new((px 142), (px 34))
$scoreCard.Controls.Add($btnCheck)
$scoreCard.Controls.Add($btnQuick)
# posição fixa embaixo do anel (antes dependia de um evento que às vezes não disparava)
$btnCheck.Location = [Drawing.Point]::new((px 20), (px 150))
$btnQuick.Location = [Drawing.Point]::new((px 154), (px 150))

# -- lógica da verificação de saúde
$Script:HealthChecks = @()
$Script:HealthBusy = $false
function Start-HealthCheck {
    if ($Script:HealthBusy) { return }
    $Script:HealthBusy = $true
    $btnCheck.Enabled = $false
    if ($scoreCard.Tag.Score -ge 0) { $scoreCard.Tag.Label = 'Atualizando...' }
    $scoreCard.Invalidate(); $alertsBox.Invalidate()
    Start-BgJob 'Get-Health' @{} { param($out, $st) Update-HealthUI @($out) } $null
}
function Update-HealthUI($checks) {
    $Script:HealthBusy = $false
    $btnCheck.Enabled = $true
    $lista = @($checks | Where-Object { $_ -and $_.PSObject.Properties['State'] })
    $ordem = @{ bad = 0; warn = 1; ok = 2 }
    $lista = @($lista | Sort-Object { $ordem[[string]$_.State] })
    $Script:HealthChecks = $lista
    $t = $scoreCard.Tag
    $t.Score = Get-HealthScore $lista
    $t.Bad = @($lista | Where-Object { $_.State -eq 'bad' }).Count
    $t.Warn = @($lista | Where-Object { $_.State -eq 'warn' }).Count
    $t.Label = if ($t.Score -ge 85) { 'Excelente' } elseif ($t.Score -ge 70) { 'Bom' } elseif ($t.Score -ge 50) { 'Atenção' } else { 'Crítico' }
    $t.Time = Get-Date -Format 'HH:mm'
    $scoreCard.Invalidate()
    $alertsFlow.SuspendLayout()
    foreach ($row in @($alertsFlow.Controls)) { $row.Dispose() }
    $w = Get-AlertRowWidth
    foreach ($chk in $lista) {
        $row = New-Card $w (px 34) @{ Check = $chk } $rowPaint $rowClick
        $row.Margin = [Windows.Forms.Padding]::new(0, 0, (px 4), (px 2))
        $row.BackColor = $C.Card
        if ($chk.State -eq 'ok') { $row.Cursor = [Windows.Forms.Cursors]::Default }
        $alertsFlow.Controls.Add($row)
    }
    $alertsFlow.ResumeLayout()
    $alertsBox.Invalidate()
    Write-Log 'Verificação de saúde' ("nota {0} ({1} crítico(s), {2} aviso(s))" -f $t.Score, $t.Bad, $t.Warn)
    if (-not $Script:HealthReady) { $Script:HealthReady = $true; Invoke-AutoAssistant }
    if ($Script:Atend) {
        if ($null -eq $Script:Atend.NotaAntes -or $Script:Atend.NotaAntes -lt 0) { $Script:Atend.NotaAntes = $t.Score }
        Add-AtendAction 'Verificação de saúde' ("nota $($t.Score)/100") 0 ((@($lista | Where-Object { $_.State -ne 'ok' } | ForEach-Object { $_.Name })) -join ', ')
    }
}
function Invoke-HealthFix([string]$name) {
    $task = $Tasks | Where-Object { $_.Name -eq $name } | Select-Object -First 1
    if (-not $task) { return }
    if (-not $task.Ui) { Show-Section $task.Sec }
    Invoke-Task $task $true
}

$tilePaint = {
    param($s, $e)
    $g = $e.Graphics; $t = $s.Tag
    $g.Clear($C.Back)
    $fill = if ($t.Hover) { $C.CardHover } else { $C.Card }
    $border = if ($t.Hover) { $C.Cyan } else { $C.Border }
    Draw-Box $g (Rect 1 1 ($s.Width - 3) ($s.Height - 3)) $fill $border (px 12)
    Draw-Text $g $t.Glyph $F.TileIcon (Rect 0 (px 6) $s.Width (px 38)) $C.Cyan $TF_C
    Draw-Text $g $t.Title $F.TileText (Rect (px 6) (px 46) ($s.Width - (px 12)) ($s.Height - (px 48))) $C.White $TF_CW
}
$tileClick = {
    param($s, $e)
    $t = $s.Tag
    if ($t.Dialog) { Show-TcpDialog; return }
    Show-Section $t.Go
    if ($t.Run) { $task = $Tasks | Where-Object { $_.Name -eq $t.Run } | Select-Object -First 1; if ($task) { Invoke-Task $task $true } }
}
foreach ($tile in $HomeTiles) { $tilesFlow.Controls.Add((New-Card (px 180) (px 88) $tile $tilePaint $tileClick)) }
function Update-TileLayout {
    $tiles = @($tilesFlow.Controls)
    if (-not $tiles.Count) { return }
    $avail = $tilesFlow.ClientSize.Width - (px 4)
    $cols = [Math]::Max(2, [Math]::Min(6, [int][Math]::Floor($avail / (px 150))))
    $w = [int][Math]::Floor($avail / $cols) - (px 12)
    foreach ($t in $tiles) { if ($t.Width -ne $w) { $t.Width = $w } }
}
$tilesFlow.Add_Resize({ Update-TileLayout })

# ---- página de seção: ferramentas + console
$sectionPage = New-Object Windows.Forms.Panel
$sectionPage.Dock = 'Fill'
$sectionPage.Visible = $false
$content.Controls.Add($sectionPage)

$split = New-Object Windows.Forms.SplitContainer
$split.Dock = 'Fill'
$split.Orientation = 'Horizontal'
$split.BackColor = $C.Back
$split.SplitterWidth = px 8
$sectionPage.Controls.Add($split)

$toolsFlow = New-Object Windows.Forms.FlowLayoutPanel
$toolsFlow.Dock = 'Fill'
$toolsFlow.AutoScroll = $true
$toolsFlow.BackColor = $C.Back
$split.Panel1.Controls.Add($toolsFlow)

$rtb = New-Object Windows.Forms.RichTextBox
$rtb.Dock = 'Fill'
$rtb.ReadOnly = $true
$rtb.BorderStyle = 'None'
$rtb.BackColor = $C.Console
$rtb.ForeColor = $C.White
$rtb.Font = $F.Mono
$rtb.WordWrap = $false
$rtb.DetectUrls = $false
$rtb.HideSelection = $false
$split.Panel2.Controls.Add($rtb)

$consoleBar = New-Object Windows.Forms.Panel
$consoleBar.Dock = 'Top'
$consoleBar.Height = px 40
$consoleBar.BackColor = $C.Card
$split.Panel2.Controls.Add($consoleBar)

$statusLbl = New-Object Windows.Forms.Label
$statusLbl.Dock = 'Fill'
$statusLbl.TextAlign = 'MiddleLeft'
$statusLbl.Font = $F.Btn
$statusLbl.ForeColor = $C.Cyan
$statusLbl.Padding = [Windows.Forms.Padding]::new((px 10), 0, 0, 0)
$statusLbl.Text = 'Pronto.'
$consoleBar.Controls.Add($statusLbl)

# barra de carregamento fina e animada (substitui o bloco verde)
$busyBar = New-Object Windows.Forms.Panel
$busyBar.Dock = 'Bottom'
$busyBar.Height = px 6
$busyBar.Tag = @{ Pos = 0 }
Set-DoubleBuffer $busyBar
$busyBar.Add_Paint({
    param($s, $e)
    $g = $e.Graphics
    $g.Clear($C.Card)
    if (-not $Script:Run) { return }
    $w = $s.Width
    $br = New-Object Drawing.SolidBrush($C.Border); $g.FillRectangle($br, 0, 0, $w, $s.Height); $br.Dispose()
    if ($Script:Run.Pct -ge 0) {
        # porcentagem real informada pela ferramenta (SFC, DISM, CHKDSK)
        $br = New-Object Drawing.SolidBrush($C.Green); $g.FillRectangle($br, 0, 0, [int]($w * [Math]::Min(100, $Script:Run.Pct) / 100), $s.Height); $br.Dispose()
    } else {
        $seg = [int]($w * 0.22)
        $x = ($s.Tag.Pos % ($w + $seg)) - $seg
        $br = New-Object Drawing.SolidBrush($C.Cyan); $g.FillRectangle($br, $x, 0, $seg, $s.Height); $br.Dispose()
    }
})
$animTimer = New-Object Windows.Forms.Timer
$animTimer.Interval = 30
$animTimer.Add_Tick({ $busyBar.Tag.Pos += (px 12); $busyBar.Invalidate() })

$consoleBtns = New-Object Windows.Forms.FlowLayoutPanel
$consoleBtns.Dock = 'Right'
$consoleBtns.AutoSize = $true
$consoleBtns.WrapContents = $false
$consoleBtns.BackColor = $C.Card
$consoleBar.Controls.Add($consoleBtns)
$btnCancel = New-FlatButton 'Cancelar' $C.Red { Stop-CurrentTask }
$btnCancel.Enabled = $false
$consoleBtns.Controls.Add($btnCancel)
$consoleBtns.Controls.Add((New-FlatButton 'Copiar' $C.Accent { Copy-Output }))
$consoleBtns.Controls.Add((New-FlatButton 'PDF' $C.Accent { Export-ConsolePdf }))
$consoleBtns.Controls.Add((New-FlatButton 'TXT' $C.Accent { Save-Output }))
$consoleBtns.Controls.Add((New-FlatButton 'Pesquisar erro' $C.Border { Search-ConsoleError }))
$consoleBtns.Controls.Add((New-FlatButton 'Perguntar à IA' $C.Border { Ask-AiConsole }))
$consoleBtns.Controls.Add((New-FlatButton 'Limpar' $C.Border { $rtb.Clear() }))
$consoleBar.Controls.Add($busyBar)

$sectionTitle = New-Object Windows.Forms.Label
$sectionTitle.Dock = 'Top'
$sectionTitle.Height = px 26
$sectionTitle.Font = $F.Sub
$sectionTitle.ForeColor = $C.Muted
$sectionTitle.Text = 'Clique numa ferramenta para executar. ADMIN = exige administrador. O resultado aparece no console e pode virar PDF.'
$sectionPage.Controls.Add($sectionTitle)

$toolPaint = {
    param($s, $e)
    $g = $e.Graphics; $t = $s.Tag; $task = $t.Task
    $g.Clear($C.Back)
    $fill = if ($t.Hover) { $C.CardHover } else { $C.Card }
    $border = if ($t.Hover) { $C.Cyan } else { $C.Border }
    Draw-Box $g (Rect 1 1 ($s.Width - 3) ($s.Height - 3)) $fill $border (px 10)
    $glyph = if ($task.Ui) { G 0xE8A7 } elseif ($task.Confirm) { G 0xE7BA } else { G 0xE768 }
    $gcol = if ($task.Confirm -and -not $task.Ui) { $C.Amber } else { $C.Cyan }
    Draw-Text $g $glyph $F.ToolIcon (Rect (px 8) 0 (px 36) $s.Height) $gcol $TF_C
    $badgeW = 0
    if ($task.Admin) {
        $badgeW = px 50
        $br = Rect ($s.Width - $badgeW - (px 10)) (px 9) $badgeW (px 17)
        $col = if ($IsAdmin) { $C.Green } else { $C.Amber }
        Draw-Box $g $br $C.Card $col (px 8)
        Draw-Text $g 'ADMIN' $F.Badge $br $col $TF_C
    }
    Draw-Text $g $task.Name $F.ToolName (Rect (px 46) (px 6) ($s.Width - (px 54) - $badgeW) (px 22)) $C.White $TF_L
    Draw-Text $g $task.Desc $F.ToolDesc (Rect (px 46) (px 28) ($s.Width - (px 54)) ($s.Height - (px 31))) $C.Muted $TF_WRAP
}
$toolClick = { param($s, $e) Invoke-Task $s.Tag.Task }

# ---- navegação
$Script:CurrentSection = 'inicio'
$Script:SplitDone = $false
$navPaint = {
    param($s, $e)
    $g = $e.Graphics; $t = $s.Tag
    $g.Clear($C.Side)
    $r = Rect (px 10) (px 2) ($s.Width - (px 20)) ($s.Height - (px 4))
    if ($Script:CurrentSection -eq $t.Key) { Draw-Box $g $r $C.Accent $null (px 8); $fc = $C.White }
    elseif ($t.Hover) { Draw-Box $g $r $C.Card $null (px 8); $fc = $C.White }
    else { $fc = $C.Muted }
    Draw-Text $g $t.Glyph $F.NavIcon (Rect (px 20) 0 (px 28) $s.Height) $fc $TF_C
    Draw-Text $g $t.Title $F.Nav (Rect (px 56) 0 ($s.Width - (px 62)) $s.Height) $fc $TF_L
}
$navClick = { param($s, $e) Show-Section $s.Tag.Key }
foreach ($sec in $Sections) {
    $nb = New-Card (px 214) (px 36) $sec $navPaint $navClick
    $nb.Margin = [Windows.Forms.Padding]::new(0, 0, 0, (px 2))
    $nb.BackColor = $C.Side
    $nav.Controls.Add($nb)
}

$ToolCardH = px 82
function Get-ToolColumns {
    $avail = $toolsFlow.ClientSize.Width - [Windows.Forms.SystemInformation]::VerticalScrollBarWidth - (px 4)
    [Math]::Max(1, [int][Math]::Floor($avail / (px 330)))
}
function Update-ToolLayout {
    $cards = @($toolsFlow.Controls)
    if (-not $cards.Count) { return }
    $avail = $toolsFlow.ClientSize.Width - [Windows.Forms.SystemInformation]::VerticalScrollBarWidth - (px 4)
    $cols = Get-ToolColumns
    $w = [Math]::Min((px 520), [int][Math]::Floor($avail / $cols) - (px 8))
    foreach ($cd in $cards) { if ($cd.Width -ne $w) { $cd.Width = $w } }
    # ajusta a divisória para mostrar todas as ferramentas sem rolar (até 62% da altura)
    $rows = [Math]::Ceiling($cards.Count / $cols)
    $need = $rows * ($ToolCardH + (px 8)) + (px 6)
    $dist = [Math]::Max((px 90), [Math]::Min($need, [int]($split.Height * 0.66)))
    try { if ([Math]::Abs($split.SplitterDistance - $dist) -gt 2) { $split.SplitterDistance = $dist } } catch { }
}
$toolsFlow.Add_Resize({ Update-ToolLayout })

function Show-Section([string]$key) {
    $Script:CurrentSection = $key
    foreach ($ctl in $nav.Controls) { $ctl.Invalidate() }
    $header.Invalidate()
    if ($key -eq 'inicio') { $sectionPage.Visible = $false; $assistPage.Visible = $false; $homePage.Visible = $true; return }
    if ($key -eq 'assistente') { $sectionPage.Visible = $false; $homePage.Visible = $false; $assistPage.Visible = $true; [void]$askBox.Focus(); return }
    if (-not $Script:SplitDone) {
        try { $split.Panel1MinSize = px 90; $split.Panel2MinSize = px 140; $Script:SplitDone = $true } catch { }
    }
    $toolsFlow.SuspendLayout()
    foreach ($ctl in @($toolsFlow.Controls)) { $ctl.Dispose() }
    foreach ($task in ($Tasks | Where-Object { $_.Sec -eq $key })) {
        $card = New-Card (px 300) $ToolCardH @{ Task = $task } $toolPaint $toolClick
        $card.Margin = [Windows.Forms.Padding]::new((px 4))
        $toolsFlow.Controls.Add($card)
    }
    $toolsFlow.ResumeLayout()
    $homePage.Visible = $false
    $assistPage.Visible = $false
    $sectionPage.Visible = $true
    Update-ToolLayout
}

# ---- Assistente de Solução: descreva o problema e receba o roteiro de ferramentas
$Runbook = @(
    @{ Keys = 'impress|imprim|spool|fila|scanner|digitaliz'; Title = 'Impressão'; Tip = 'Comece pelo diagnóstico: ele mostra spooler, status de cada impressora, fila e se a impressora de rede responde.'; Steps = @('Diagnóstico de impressão', 'Destravar fila de impressão', 'Testar impressoras de rede', 'Reiniciar spooler', 'Listar impressoras', 'Imprimir página de teste') }
    @{ Keys = 'internet|rede|wi-?fi|wifi|conex|dns|site|naveg|cai a|caindo|sem acesso'; Title = 'Rede e internet'; Tip = 'Os testes dizem se o problema é no cabo/Wi-Fi, no roteador (gateway), no DNS ou na internet.'; Steps = @('Testes de conectividade', 'Teste de velocidade', 'Latência e perda de pacotes', 'Limpar cache de DNS', 'Renovar IP (DHCP)', 'Reset de rede (IP, Winsock e DNS)') }
    @{ Keys = 'lent|travand|trava|devagar|demor|desempenho|pesad|congel'; Title = 'Computador lento ou travando'; Tip = 'Veja a nota de saúde, o que está consumindo CPU e memória e o que abre junto com o Windows.'; Steps = @('Verificação geral do PC', 'Gerenciador de processos', 'Otimização rápida (1 clique)', 'Programas na inicialização', 'Detalhes dos discos', 'Detalhes da memória RAM') }
    @{ Keys = 'deslig|reinici|tela azul|bsod|apag|sozinh|queda de energia|superaquec|esquent'; Title = 'Desliga ou reinicia sozinho'; Tip = 'A investigação lê o registro do Windows e separa tela azul, falta de energia/bateria, superaquecimento e desligamento pelo Windows Update.'; Steps = @('Investigar desligamentos inesperados', 'Exame completo do PC (PDF)', 'Relatório de bateria', 'Dispositivos com erro', 'Teste de memória RAM', 'Reparo completo (DISM + SFC)') }
    @{ Keys = 'driver|som|audio|video|usb|bluetooth|webcam|camera|mouse|teclado|touchpad|monitor|tela preta|placa'; Title = 'Drivers e dispositivos'; Tip = 'Liste os dispositivos com erro (com o significado do código) e procure drivers novos no Windows Update.'; Steps = @('Dispositivos com erro', 'Gerenciador de dispositivos', 'Procurar drivers no Windows Update', 'Instalar drivers do Windows Update', 'Drivers antigos (mais de 3 anos)', 'Backup dos drivers') }
    @{ Keys = 'teams|reuniao|chamada'; Title = 'Microsoft Teams'; Tip = 'Limpar o cache resolve a maioria dos problemas do Teams sem perder conversas.'; Steps = @('Limpar cache do Teams', 'Testes de conectividade', 'Outlook e Teams em execução', 'Vínculo com a Microsoft (Entra/Intune)') }
    @{ Keys = 'outlook|office|word|excel|e-?mail|correio|powerpoint'; Title = 'Office e Outlook'; Tip = 'Confira a conexão com o Microsoft 365 e faça o reparo rápido do Office.'; Steps = @('Testes de conectividade', 'Outlook e Teams em execução', 'Reparar Office', 'Status do Office (volume)') }
    @{ Keys = 'erp|winthor|intor|sql|oracle|banco|servidor|nao conecta|sistema da empresa'; Title = 'ERP / servidor / banco de dados'; Tip = 'O teste de conexão diz se é rede, servidor/firewall ou configuração.'; Steps = @('Testar conexão (SQL / ERP)', 'Testar lista de servidores', 'Unidades de rede mapeadas', 'Testes de conectividade') }
    @{ Keys = 'disco|espaco|cheio|armazen|hd|ssd'; Title = 'Disco e espaço'; Tip = 'Libere espaço com segurança e confira a saúde do HD/SSD.'; Steps = @('Detalhes dos discos', 'Otimização rápida (1 clique)', 'Limpeza de componentes do Windows', 'Saúde do disco (HD/SSD)', 'Verificar o disco do sistema') }
    @{ Keys = 'ativ|licen|chave|original|pirata'; Title = 'Ativação e licença'; Tip = 'Use somente licenças válidas e o KMS autorizado pela empresa.'; Steps = @('Status da ativação do Windows', 'Detalhes da licença do Windows', 'Licenças instaladas (diagnóstico)', 'Inserir chave original do Windows') }
    @{ Keys = 'virus|malware|propaganda|anuncio|hack|invad|antivirus|defender'; Title = 'Segurança e vírus'; Tip = 'Atualize as assinaturas e faça uma verificação rápida.'; Steps = @('Status do Defender', 'Atualizar assinaturas do Defender', 'Verificação rápida do Defender', 'Status do firewall') }
    @{ Keys = 'atualiza|update|windows update'; Title = 'Windows Update'; Tip = 'Veja o que está pendente; se o Update falha, faça o reparo completo.'; Steps = @('Atualizações pendentes', 'Atualizações instaladas', 'Abrir Windows Update', 'Reparo completo (DISM + SFC)') }
    @{ Keys = 'bateria|carreg|tomada|autonomia'; Title = 'Bateria e energia'; Tip = 'O relatório mostra a capacidade atual da bateria comparada à original.'; Steps = @('Relatório de bateria', 'Detalhes do processador', 'Plano de energia', 'Investigar desligamentos inesperados') }
    @{ Keys = 'intune|entra|azure|politica|empresa|dominio'; Title = 'Intune / Entra ID'; Tip = 'Confira o vínculo do PC com a empresa e force a sincronização.'; Steps = @('Vínculo com a Microsoft (Entra/Intune)', 'Sincronizar com o Intune', 'Acesso corporativo / Intune') }
)
function ConvertTo-Plain([string]$t) {
    $n = $t.ToLowerInvariant().Normalize([Text.NormalizationForm]::FormD)
    $sb = New-Object System.Text.StringBuilder
    foreach ($ch in $n.ToCharArray()) { if ([Globalization.CharUnicodeInfo]::GetUnicodeCategory($ch) -ne [Globalization.UnicodeCategory]::NonSpacingMark) { [void]$sb.Append($ch) } }
    $sb.ToString()
}

$assistPage = New-Object Windows.Forms.Panel
$assistPage.Dock = 'Fill'
$assistPage.Visible = $false
$content.Controls.Add($assistPage)

$assistResults = New-Object Windows.Forms.FlowLayoutPanel
$assistResults.Dock = 'Fill'
$assistResults.AutoScroll = $true
$assistResults.Padding = [Windows.Forms.Padding]::new(0, (px 8), 0, 0)
$assistPage.Controls.Add($assistResults)

$assistTop = New-Object Windows.Forms.Panel
$assistTop.Dock = 'Top'
$assistTop.Height = px 150
Set-DoubleBuffer $assistTop
$assistPage.Controls.Add($assistTop)
$assistTop.Add_Paint({
    param($s, $e)
    $g = $e.Graphics
    $g.Clear($C.Back)
    Draw-Box $g (Rect 0 0 ($s.Width - 1) ($s.Height - 1)) $C.Card $C.Border (px 12)
    Draw-Text $g (G 0xE99A) $F.ToolIcon (Rect (px 12) (px 10) (px 30) (px 28)) $C.Cyan $TF_C
    Draw-Text $g 'Descreva o problema com as palavras do usuário' $F.ToolName (Rect (px 46) (px 10) ($s.Width - (px 60)) (px 28)) $C.White $TF_L
    Draw-Text $g 'Exemplos: impressora não imprime  •  internet caindo  •  PC lento  •  notebook desligando sozinho  •  Teams não abre  •  WinThor não conecta' $F.ToolDesc (Rect (px 16) (px 120) ($s.Width - (px 30)) (px 20)) $C.Muted $TF_L
})
$askBox = New-Object Windows.Forms.TextBox
$askBox.Font = New-Object Drawing.Font('Segoe UI', 11)
$askBox.BackColor = $C.Console
$askBox.ForeColor = $C.White
$askBox.BorderStyle = 'FixedSingle'
$askBox.Location = [Drawing.Point]::new((px 16), (px 42))
$assistTop.Controls.Add($askBox)
$btnAsk = New-FlatButton 'Analisar e sugerir solução' $C.Accent { Invoke-Assistant }
$btnWeb = New-FlatButton 'Pesquisar na internet' $C.Border {
    $q = $askBox.Text.Trim(); if (-not $q) { [void]$askBox.Focus(); return }
    Open-WebSearch ("Windows $OsName " + $q + ' como resolver')
}
$btnAi = New-FlatButton 'Perguntar à IA (com dados do PC)' $C.Border {
    $q = $askBox.Text.Trim(); if (-not $q) { [void]$askBox.Focus(); return }
    Open-AiHelp $q
}
foreach ($b in @($btnAsk, $btnWeb, $btnAi)) { $b.AutoSize = $false; $b.Height = px 32; $assistTop.Controls.Add($b) }
$btnAsk.Width = px 210; $btnWeb.Width = px 180; $btnAi.Width = px 250
$assistTop.Add_Resize({
    param($s, $e)
    $askBox.Width = $s.Width - (px 32)
    $y = px 80
    $btnAsk.Location = [Drawing.Point]::new((px 16), $y)
    $btnWeb.Location = [Drawing.Point]::new($btnAsk.Right + (px 8), $y)
    $btnAi.Location = [Drawing.Point]::new($btnWeb.Right + (px 8), $y)
})
$askBox.Add_KeyDown({ param($s, $e) if ($e.KeyCode -eq 'Enter') { $e.SuppressKeyPress = $true; Invoke-Assistant } })

$groupPaint = {
    param($s, $e)
    $g = $e.Graphics; $t = $s.Tag
    $g.Clear($C.Back)
    Draw-Text $g $t.Title $F.TileText (Rect (px 4) (px 4) ($s.Width - (px 8)) (px 22)) $C.Cyan $TF_L
    Draw-Text $g $t.Tip $F.ToolDesc (Rect (px 4) (px 26) ($s.Width - (px 8)) (px 20)) $C.Muted $TF_L
}
$assistToolClick = { param($s, $e) Invoke-HealthFix $s.Tag.Task.Name }
function Add-AssistGroup([string]$Title, [string]$Tip, [string[]]$Steps) {
    $w = $assistResults.ClientSize.Width - [Windows.Forms.SystemInformation]::VerticalScrollBarWidth - (px 8)
    $hd = New-Object Windows.Forms.Panel
    $hd.Size = [Drawing.Size]::new($w, (px 50))
    $hd.Margin = [Windows.Forms.Padding]::new((px 2), (px 6), (px 2), 0)
    $hd.Tag = @{ Title = $Title; Tip = $Tip; Header = $true }
    Set-DoubleBuffer $hd
    $hd.Add_Paint($groupPaint)
    $assistResults.Controls.Add($hd)
    $cols = [Math]::Max(1, [int][Math]::Floor($w / (px 330)))
    $cw = [Math]::Min((px 520), [int][Math]::Floor($w / $cols) - (px 8))
    $ultimo = $null
    foreach ($nome in $Steps) {
        $task = $Tasks | Where-Object { $_.Name -eq $nome } | Select-Object -First 1
        if (-not $task) { continue }
        $card = New-Card $cw $ToolCardH @{ Task = $task } $toolPaint $assistToolClick
        $card.Margin = [Windows.Forms.Padding]::new((px 4))
        $assistResults.Controls.Add($card)
        $ultimo = $card
    }
    if ($ultimo) { $assistResults.SetFlowBreak($ultimo, $true) }
}
function Invoke-Assistant {
    $txt = $askBox.Text.Trim()
    if (-not $txt) { [void]$askBox.Focus(); return }
    $plano = ConvertTo-Plain $txt
    $assistResults.SuspendLayout()
    foreach ($ctl in @($assistResults.Controls)) { $ctl.Dispose() }
    $achou = 0
    foreach ($rule in $Runbook) {
        if ($plano -notmatch $rule.Keys) { continue }
        $achou++
        Add-AssistGroup ("Roteiro: " + $rule.Title) $rule.Tip $rule.Steps
    }
    if (-not $achou) {
        Add-AssistGroup 'Não encontrei um roteiro pronto para isso' 'Comece pela verificação geral e use "Pesquisar na internet" ou "Perguntar à IA" acima. A IA recebe os dados e a nota de saúde deste PC.' @('Verificação geral do PC', 'Exame completo do PC (PDF)', 'Erros críticos recentes', 'Dispositivos com erro')
    }
    $avisos = @($Script:HealthChecks | Where-Object { $_.State -ne 'ok' -and $_.Fix })
    if ($avisos.Count) {
        Add-AssistGroup 'Avisos de saúde deste PC' 'Itens que a verificação de saúde encontrou e que podem estar ligados ao problema.' @($avisos | ForEach-Object { $_.Fix } | Select-Object -Unique)
    }
    $assistResults.ResumeLayout()
    Write-Log "Assistente: $txt" "$achou roteiro(s)"
}
$assistResults.Add_Resize({
    $w = $assistResults.ClientSize.Width - [Windows.Forms.SystemInformation]::VerticalScrollBarWidth - (px 8)
    foreach ($ctl in @($assistResults.Controls)) { if ($ctl.Tag -and $ctl.Tag.Header) { $ctl.Width = $w } }
})

# ------------------------------------------------------------------ janelas de lista (processos e dispositivos)
$Script:Grid = $null
function Fill-Grid($gw) {
    if (-not $gw -or $gw.Form.IsDisposed) { return }
    $lv = $gw.Lv
    $filtro = ConvertTo-Plain $gw.Search.Text.Trim()
    $rows = @($gw.Rows)
    if ($filtro) {
        $rows = @($rows | Where-Object {
                $row = $_
                $txt = (@($gw.Cfg.Cols | ForEach-Object { [string]$row.($_.P) })) -join ' '
                (ConvertTo-Plain $txt).Contains($filtro)
            })
    }
    if ($gw.SortProp) { $rows = @($rows | Sort-Object -Property $gw.SortProp -Descending:$gw.Desc) }
    $selKey = $null
    if ($lv.SelectedItems.Count) { $selKey = $lv.SelectedItems[0].Tag.($gw.Cfg.Key) }
    $lv.BeginUpdate()
    $lv.Items.Clear()
    foreach ($r in $rows) {
        $it = $null
        foreach ($col in $gw.Cfg.Cols) {
            $v = $r.($col.P)
            $txt = if ($null -eq $v -or "$v" -eq '') { '' } elseif ($col.Fmt) { $col.Fmt -f $v } else { [string]$v }
            if ($null -eq $it) { $it = New-Object Windows.Forms.ListViewItem($txt) } else { [void]$it.SubItems.Add($txt) }
        }
        $it.Tag = $r
        if ($gw.Cfg.Color) { $cor = & $gw.Cfg.Color $r; if ($cor) { $it.ForeColor = $cor } }
        [void]$lv.Items.Add($it)
        if ($null -ne $selKey -and $r.($gw.Cfg.Key) -eq $selKey) { $it.Selected = $true }
    }
    $lv.EndUpdate()
    $txtStatus = if ($gw.Cfg.Status) { & $gw.Cfg.Status @($gw.Rows) } else { "$(@($gw.Rows).Count) itens" }
    if ($filtro) { $txtStatus += "   •   filtro: $($rows.Count) item(ns)" }
    $gw.StatusLbl.Text = $txtStatus
}
function Update-Grid {
    $gw = $Script:Grid
    if (-not $gw -or $gw.Busy -or $gw.Form.IsDisposed) { return }
    $gw.Busy = $true
    if (-not @($gw.Rows).Count) { $gw.StatusLbl.Text = 'Carregando...' }
    if ($gw.Cfg.KeepRS -and -not $gw.RS) {
        if (-not $Script:GridRS) { $Script:GridRS = @{} }
        if (-not $Script:GridRS[$gw.Cfg.Title]) { try { $r0 = [runspacefactory]::CreateRunspace(); $r0.Open(); $Script:GridRS[$gw.Cfg.Title] = $r0 } catch { } }
        $gw.RS = $Script:GridRS[$gw.Cfg.Title]
    }
    if ($gw.RS -and "$($gw.RS.RunspaceAvailability)" -ne 'Available') { $gw.Busy = $false; return }
    Start-BgJob $gw.Cfg.Code @{} {
        param($out, $st)
        $st.Busy = $false
        if ($st.Form.IsDisposed) { return }
        $st.Rows = @($out | Where-Object { $_ -and $_.PSObject.Properties[$st.Cfg.Key] })
        Fill-Grid $st
    } $gw $gw.RS
}
function Export-GridPdf($gw) {
    $itens = @($gw.Lv.Items | ForEach-Object { $_.Tag })
    if (-not $itens.Count) { return }
    $props = @($gw.Cfg.Cols | ForEach-Object { $col = $_; @{ n = $col.T; e = [scriptblock]::Create('$_.' + $col.P) } })
    $linhas = @($gw.StatusLbl.Text, '') + @($itens | Select-Object -Property $props | Format-Table -AutoSize | Out-String -Width 260 -Stream)
    Export-ReportPdf $gw.Cfg.Title ([string[]]$linhas)
}
function Show-GridWindow([hashtable]$Cfg) {
    $gw = @{ Cfg = $Cfg; Rows = @(); SortProp = $Cfg.SortProp; Desc = [bool]$Cfg.SortDesc; Busy = $false }
    $dlg = New-Object Windows.Forms.Form
    $dlg.Text = "TM TECH - $($Cfg.Title)"
    $dlg.StartPosition = 'CenterParent'
    $dlg.Size = [Drawing.Size]::new([Math]::Min((px 1240), $form.Width - (px 40)), [Math]::Min((px 720), $form.Height - (px 40)))
    $dlg.BackColor = $C.Back
    $dlg.ForeColor = $C.White
    $dlg.Font = $F.ToolDesc
    try { $dlg.Icon = $form.Icon } catch { }

    $lv = New-Object Windows.Forms.ListView
    $lv.Dock = 'Fill'
    $lv.View = 'Details'
    $lv.FullRowSelect = $true
    $lv.GridLines = $false
    $lv.HideSelection = $false
    $lv.MultiSelect = $false
    $lv.BorderStyle = 'None'
    $lv.BackColor = $C.Console
    $lv.ForeColor = $C.White
    $lv.Font = New-Object Drawing.Font('Segoe UI', 9)
    foreach ($col in $Cfg.Cols) {
        $ch = $lv.Columns.Add($col.T, (px $col.W))
        if ($col.N) { $ch.TextAlign = 'Right' }
    }
    Set-DoubleBuffer $lv
    $dlg.Controls.Add($lv)

    $bar = New-Object Windows.Forms.FlowLayoutPanel
    $bar.Dock = 'Top'
    $bar.Height = px 46
    $bar.BackColor = $C.Card
    $bar.Padding = [Windows.Forms.Padding]::new((px 8), (px 4), (px 8), 0)
    $bar.WrapContents = $false
    $dlg.Controls.Add($bar)

    $lblBusca = New-Object Windows.Forms.Label
    $lblBusca.Text = 'Filtrar:'
    $lblBusca.AutoSize = $true
    $lblBusca.Margin = [Windows.Forms.Padding]::new(0, (px 11), (px 4), 0)
    $lblBusca.ForeColor = $C.Muted
    $bar.Controls.Add($lblBusca)
    $busca = New-Object Windows.Forms.TextBox
    $busca.Width = px 220
    $busca.Margin = [Windows.Forms.Padding]::new(0, (px 8), (px 10), 0)
    $busca.BackColor = $C.Console
    $busca.ForeColor = $C.White
    $busca.BorderStyle = 'FixedSingle'
    $bar.Controls.Add($busca)

    $botoes = @(@{ T = 'Atualizar'; Color = $C.Accent; Do = { param($g1, $row) Update-Grid } }) + @($Cfg.Buttons) + @(@{ T = 'Exportar PDF'; Color = $C.Accent; Do = { param($g1, $row) Export-GridPdf $g1 } })
    foreach ($bt in $botoes) {
        $b = New-Object Windows.Forms.Button
        $b.Text = $bt.T
        $b.FlatStyle = 'Flat'
        $b.FlatAppearance.BorderSize = 0
        $b.BackColor = $bt.Color
        $b.ForeColor = $C.White
        $b.Font = $F.Btn
        $b.AutoSize = $true
        $b.Height = px 30
        $b.Padding = [Windows.Forms.Padding]::new((px 6), 0, (px 6), 0)
        $b.Margin = [Windows.Forms.Padding]::new(0, (px 4), (px 6), 0)
        $b.Cursor = [Windows.Forms.Cursors]::Hand
        $b.Tag = $bt.Do
        $b.Add_Click({
                param($s, $e)
                $g1 = $Script:Grid
                $row = $null
                if ($g1.Lv.SelectedItems.Count) { $row = $g1.Lv.SelectedItems[0].Tag }
                & $s.Tag $g1 $row
            })
        $bar.Controls.Add($b)
    }

    $rodape = New-Object Windows.Forms.Label
    $rodape.Dock = 'Bottom'
    $rodape.Height = px 28
    $rodape.TextAlign = 'MiddleLeft'
    $rodape.Padding = [Windows.Forms.Padding]::new((px 10), 0, 0, 0)
    $rodape.BackColor = $C.Card
    $rodape.ForeColor = $C.Cyan
    $rodape.Font = $F.Btn
    $dlg.Controls.Add($rodape)

    $gw.Form = $dlg; $gw.Lv = $lv; $gw.Search = $busca; $gw.StatusLbl = $rodape
    $Script:Grid = $gw

    $busca.Add_TextChanged({ Fill-Grid $Script:Grid })
    $lv.Add_ColumnClick({
            param($s, $e)
            $g1 = $Script:Grid
            $col = $g1.Cfg.Cols[$e.Column]
            $prop = if ($col.S) { $col.S } else { $col.P }
            if ($g1.SortProp -eq $prop) { $g1.Desc = -not $g1.Desc } else { $g1.SortProp = $prop; $g1.Desc = [bool]$col.N }
            Fill-Grid $g1
        })
    $tm = New-Object Windows.Forms.Timer
    if ($Cfg.Interval) {
        $tm.Interval = $Cfg.Interval
        $tm.Add_Tick({ Update-Grid })
        $tm.Start()
    }
    $dlg.Add_Shown({ Update-Grid })
    Write-Log $Cfg.Title 'Aberto'
    [void]$dlg.ShowDialog($form)
    $tm.Stop(); $tm.Dispose()
    $Script:Grid = $null
    $dlg.Dispose()
}

$ProcCode = @'
if (-not $global:ProcInfoCache) { $global:ProcInfoCache = @{} }
$caminhos = @{}
try { foreach ($w in @(Get-CimInstance Win32_Process -Property ProcessId, ExecutablePath -ErrorAction Stop)) { if ($w.ExecutablePath) { $caminhos[[int]$w.ProcessId] = $w.ExecutablePath } } } catch { }
$antes = @{}
foreach ($pr in Get-Process) { try { $antes[$pr.Id] = $pr.TotalProcessorTime.TotalMilliseconds } catch { } }
Start-Sleep -Milliseconds 900
$cores = [Environment]::ProcessorCount
foreach ($pr in Get-Process) {
    if ($pr.Id -eq 0) { continue }
    $cpu = 0.0
    try { if ($antes.ContainsKey($pr.Id)) { $cpu = [Math]::Min(100, [Math]::Round(($pr.TotalProcessorTime.TotalMilliseconds - $antes[$pr.Id]) / 9 / $cores, 1)) } } catch { }
    $caminho = [string]$caminhos[[int]$pr.Id]
    $info = $null
    if ($caminho) {
        $info = $global:ProcInfoCache[$caminho]
        if (-not $info) {
            $info = @{ Desc = ''; Comp = ''; Ver = '' }
            try { $vi = [Diagnostics.FileVersionInfo]::GetVersionInfo($caminho); $info = @{ Desc = [string]$vi.FileDescription; Comp = [string]$vi.CompanyName; Ver = [string]$vi.FileVersion } } catch { }
            $global:ProcInfoCache[$caminho] = $info
        }
    }
    $ini = ''
    try { $ini = $pr.StartTime.ToString('dd/MM HH:mm') } catch { }
    [pscustomobject]@{ Name = $pr.ProcessName; Id = $pr.Id; Cpu = [double]$cpu; Mem = [Math]::Round($pr.WorkingSet64 / 1MB, 1)
        Desc = $(if ($info) { $info.Desc } else { '' }); Company = $(if ($info) { $info.Comp } else { '' }); Version = $(if ($info) { $info.Ver } else { '' }); Start = $ini; Path = $caminho }
}
'@
function Stop-GridProcess($row) {
    if (-not $row) { [void][Windows.Forms.MessageBox]::Show('Selecione um processo na lista.', 'TM TECH'); return }
    $protegidos = 'system', 'idle', 'registry', 'smss', 'csrss', 'wininit', 'winlogon', 'services', 'lsass', 'lsaiso', 'svchost', 'dwm', 'fontdrvhost', 'memory compression', 'secure system'
    if ($row.Id -eq $PID -or $protegidos -contains ([string]$row.Name).ToLower()) { [void][Windows.Forms.MessageBox]::Show("'$($row.Name)' é um processo essencial do Windows e não deve ser finalizado.", 'TM TECH', 'OK', 'Warning'); return }
    $r = [Windows.Forms.MessageBox]::Show("Finalizar '$($row.Name)' (PID $($row.Id))?`n$($row.Desc)`n`nDados não salvos nesse programa serão perdidos.", 'Finalizar processo', 'YesNo', 'Warning')
    if ($r -ne 'Yes') { return }
    try { Stop-Process -Id $row.Id -Force -ErrorAction Stop; Write-Log "Finalizar processo $($row.Name) ($($row.Id))" 'OK'; Update-Grid }
    catch { [void][Windows.Forms.MessageBox]::Show("Não foi possível finalizar: $($_.Exception.Message)`n`nProcessos de outros usuários ou do sistema exigem o Modo Técnico.", 'TM TECH', 'OK', 'Warning') }
}
function Show-ProcessManager {
    Show-GridWindow @{
        Title = 'Gerenciador de processos'; Key = 'Id'; Code = $ProcCode; Interval = 5000; SortProp = 'Cpu'; SortDesc = $true; KeepRS = $true
        Cols = @(
            @{ T = 'Processo'; P = 'Name'; W = 160 }, @{ T = 'PID'; P = 'Id'; W = 64; N = $true }, @{ T = 'CPU %'; P = 'Cpu'; W = 64; N = $true; Fmt = '{0:N1}' },
            @{ T = 'Memória (MB)'; P = 'Mem'; W = 96; N = $true; Fmt = '{0:N0}' }, @{ T = 'Descrição'; P = 'Desc'; W = 220 }, @{ T = 'Fabricante'; P = 'Company'; W = 170 },
            @{ T = 'Versão'; P = 'Version'; W = 110 }, @{ T = 'Iniciado'; P = 'Start'; W = 86 }, @{ T = 'Caminho'; P = 'Path'; W = 360 })
        Color = { param($r) if ($r.Cpu -ge 40) { $C.Red } elseif ($r.Cpu -ge 10 -or $r.Mem -ge 1000) { $C.Amber } else { $null } }
        Status = { param($todos) '{0} processos   •   CPU em uso: {1:N0}%   •   memória dos processos: {2:N1} GB   •   atualiza a cada 5 s   •   clique no título da coluna para ordenar' -f $todos.Count, [Math]::Min(100, [double]($todos | Measure-Object Cpu -Sum).Sum), ([double]($todos | Measure-Object Mem -Sum).Sum / 1024) }
        Buttons = @(
            @{ T = 'Finalizar processo'; Color = $C.Red; Do = { param($g1, $row) Stop-GridProcess $row } },
            @{ T = 'Abrir local do arquivo'; Color = $C.Border; Do = { param($g1, $row) if ($row -and $row.Path) { Start-Process explorer.exe -ArgumentList ('/select,"{0}"' -f $row.Path) } } },
            @{ T = 'O que é este processo?'; Color = $C.Border; Do = { param($g1, $row) if ($row) { Open-WebSearch ("processo $($row.Name).exe $($row.Desc) o que é") } } })
    }
}

$DevCode = @'
$codigos = @{ 1 = 'não configurado'; 3 = 'driver corrompido'; 10 = 'não pode iniciar'; 12 = 'recursos insuficientes'; 14 = 'reinicie o PC'; 18 = 'reinstale o driver'; 19 = 'registro corrompido'; 22 = 'desativado'; 24 = 'sem driver ou ausente'; 28 = 'driver não instalado'; 29 = 'desativado na BIOS'; 31 = 'não funciona corretamente'; 32 = 'serviço do driver desativado'; 37 = 'falha ao iniciar o driver'; 39 = 'driver corrompido ou ausente'; 43 = 'parou por erro (comum em USB)'; 48 = 'driver bloqueado'; 52 = 'assinatura do driver inválida' }
$drv = @{}
foreach ($d in @(Get-CimInstance Win32_PnPSignedDriver -ErrorAction SilentlyContinue)) { if ($d.DeviceID) { $drv[$d.DeviceID] = $d } }
foreach ($ent in @(Get-CimInstance Win32_PnPEntity -ErrorAction SilentlyContinue)) {
    if (-not $ent.Name) { continue }
    $d = $drv[$ent.PNPDeviceID]
    $cod = [int]$ent.ConfigManagerErrorCode
    $st = if ($cod -eq 0) { 'OK' } elseif ($cod -eq 22) { 'Desativado' } else { 'Erro' }
    $ord = if ($st -eq 'Erro') { 0 } elseif ($st -eq 'Desativado') { 1 } else { 2 }
    $fab = if ($d -and $d.Manufacturer) { $d.Manufacturer } else { $ent.Manufacturer }
    $data = ''; $dataOrd = ''
    if ($d -and $d.DriverDate) { $data = $d.DriverDate.ToString('dd/MM/yyyy'); $dataOrd = $d.DriverDate.ToString('yyyyMMdd') }
    $prob = ''
    if ($cod) { $prob = "código $cod - " + $(if ($codigos.ContainsKey($cod)) { $codigos[$cod] } else { 'erro' }) }
    [pscustomobject]@{ Status = $st; Ord = $ord; Classe = [string]$ent.PNPClass; Nome = $ent.Name; Fabricante = $fab; Fornecedor = $(if ($d) { $d.DriverProviderName } else { '' }); Versao = $(if ($d) { $d.DriverVersion } else { '' }); Data = $data; DataOrd = $dataOrd; Problema = $prob; Id = $ent.PNPDeviceID }
}
'@
function Show-DeviceList {
    Show-GridWindow @{
        Title = 'Dispositivos e drivers'; Key = 'Id'; Code = $DevCode; Interval = 0; SortProp = 'Ord'; SortDesc = $false
        Cols = @(
            @{ T = 'Status'; P = 'Status'; W = 84; S = 'Ord' }, @{ T = 'Classe'; P = 'Classe'; W = 110 }, @{ T = 'Dispositivo'; P = 'Nome'; W = 300 },
            @{ T = 'Fabricante'; P = 'Fabricante'; W = 160 }, @{ T = 'Driver por'; P = 'Fornecedor'; W = 140 }, @{ T = 'Versão do driver'; P = 'Versao'; W = 130 },
            @{ T = 'Data do driver'; P = 'Data'; W = 100; S = 'DataOrd' }, @{ T = 'Problema'; P = 'Problema'; W = 240 })
        Color = { param($r) if ($r.Status -eq 'Erro') { $C.Red } elseif ($r.Status -eq 'Desativado') { $C.Amber } else { $null } }
        Status = { param($todos) $err = @($todos | Where-Object { $_.Status -eq 'Erro' }).Count; '{0} dispositivos   •   {1} com erro   •   {2} desativado(s)   •   erros aparecem primeiro' -f $todos.Count, $err, @($todos | Where-Object { $_.Status -eq 'Desativado' }).Count }
        Buttons = @(
            @{ T = 'Pesquisar solução'; Color = $C.Border; Do = { param($g1, $row) if ($row) { Open-WebSearch ("Windows driver $($row.Nome) $($row.Problema) como resolver") } } },
            @{ T = 'Gerenciador do Windows'; Color = $C.Border; Do = { param($g1, $row) Start-Process devmgmt.msc } })
    }
}

# ------------------------------------------------------------------ console
function Get-LineColor([string]$l) {
    if ($l -match '^\s*\[!\]|\[FALHA\]|^ERRO|falhou|\bfailed\b|\bError\b') { return $C.Red }
    if ($l -match '^\s*\[OK\]|sucesso|successfully|não encontrou nenhuma violação|did not find any integrity') { return $C.Green }
    if ($l -match '^===|^>>>') { return $C.Cyan }
    if ($l -match '^\s*\[AVISO\]|Reinicie|reiniciar') { return $C.Amber }
    $C.White
}
$Script:LastBlank = $false
function Write-Console([string]$text, $color = $null) {
    foreach ($l in ($text -split "`r?`n")) {
        $line = $l.TrimEnd()
        if (-not $line) { if ($Script:LastBlank) { continue }; $Script:LastBlank = $true } else { $Script:LastBlank = $false }
        $rtb.SelectionStart = $rtb.TextLength
        $rtb.SelectionLength = 0
        $rtb.SelectionColor = $(if ($color) { $color } else { Get-LineColor $line })
        $rtb.AppendText($line + "`r`n")
    }
    $rtb.SelectionStart = $rtb.TextLength
    $rtb.ScrollToCaret()
}
function Copy-Output {
    if ($rtb.TextLength -gt 0) { [Windows.Forms.Clipboard]::SetText($rtb.Text); $statusLbl.Text = 'Resultado copiado para a área de transferência.' }
}
function Save-Output {
    if ($rtb.TextLength -eq 0) { [void][Windows.Forms.MessageBox]::Show('Não há resultado na tela para salvar.', 'TM TECH'); return }
    $dlg = New-Object Windows.Forms.SaveFileDialog
    $dlg.Filter = 'Texto (*.txt)|*.txt'
    $dlg.InitialDirectory = $ReportDir
    $dlg.FileName = "$env:COMPUTERNAME-$(Get-Date -Format 'yyyyMMdd-HHmm').txt"
    if ($dlg.ShowDialog($form) -eq 'OK') {
        $hdr = "TM TECH $AppVersion | $env:COMPUTERNAME | logado: $($Ctx.User) | $(Get-Date -Format 'dd/MM/yyyy HH:mm')`r`n`r`n"
        [IO.File]::WriteAllText($dlg.FileName, $hdr + $rtb.Text, [Text.Encoding]::UTF8)
        $statusLbl.Text = "Salvo em $($dlg.FileName)"
    }
}
function Save-Screenshot {
    $bmp = New-Object Drawing.Bitmap($form.Width, $form.Height)
    try {
        $form.DrawToBitmap($bmp, (Rect 0 0 $form.Width $form.Height))
        $file = Join-Path $ReportDir ("Tela-$env:COMPUTERNAME-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.png')
        $bmp.Save($file, [Drawing.Imaging.ImageFormat]::Png)
        Start-Process explorer.exe -ArgumentList ('/select,"{0}"' -f $file)
    } finally { $bmp.Dispose() }
}
function Open-AppFile([string]$name) {
    $arq = Join-Path $AppDir $name
    if (Test-Path -LiteralPath $arq) { Start-Process $arq } else { [void][Windows.Forms.MessageBox]::Show("Arquivo não encontrado: $name", 'TM TECH') }
}
# ------------------------------------------------------------------ relatório PDF, pesquisa e IA
function Get-PcInfoLines {
    $idade = ''
    if ($PcInfo.Installed) {
        $dias = ((Get-Date) - $PcInfo.Installed).TotalDays
        $anos = [int][Math]::Floor($dias / 365); $meses = [int][Math]::Floor(($dias % 365) / 30)
        $idade = '{0:dd/MM/yyyy} (há {1} ano(s) e {2} mês(es))' -f $PcInfo.Installed, $anos, $meses
    }
    [ordered]@{
        'Computador'        = $env:COMPUTERNAME
        'Marca / modelo'    = ('{0} {1}' -f $PcInfo.Maker, $PcInfo.Model).Trim()
        'Número de série'   = $PcInfo.Serial
        'Windows'           = $OsName + $(if ($PcInfo.Build) { " (build $($PcInfo.Build))" } else { '' })
        'Windows instalado' = $idade
        'Processador'       = $PcInfo.Cpu
        'Memória RAM'       = $PcInfo.Ram
        'Usuário logado'    = $Ctx.User
        'Técnico'           = $Ctx.Runner
        'Data do relatório' = (Get-Date -Format 'dd/MM/yyyy HH:mm')
    }
}
$ContatoNome = 'Túlio Moura'
$ContatoCargo = 'TI  •  Suporte  •  Infraestrutura'
$ContatoInsta = 'https://instagram.com/tuliomoura7'
$ContatoWhats = 'https://wa.me/5537991450502'
function Get-ScoreHex([int]$n) { if ($n -lt 0) { '#64748b' } elseif ($n -ge 85) { '#16a34a' } elseif ($n -ge 50) { '#d97706' } else { '#dc2626' } }
function Get-ReportDashboardHtml([string[]]$Lines) {
    $enc = { param($t) [Net.WebUtility]::HtmlEncode([string]$t) }
    $nOk = @($Lines | Where-Object { $_ -match '^\s*\[OK\]' }).Count
    $nAv = @($Lines | Where-Object { $_ -match '^\s*\[AVISO\]' }).Count
    $nFa = @($Lines | Where-Object { $_ -match '^\s*\[(FALHA|!)\]' }).Count
    $score = [int]$scoreCard.Tag.Score
    $cor = Get-ScoreHex $score
    $circ = 263.9
    $dash = if ($score -ge 0) { [Math]::Round($circ * $score / 100, 1) } else { 0 }
    $txtScore = if ($score -ge 0) { "$score" } else { '-' }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('<div class="dash">')
    # nota de saúde (anel)
    [void]$sb.Append('<div class="card gauge"><svg viewBox="0 0 100 100" width="92" height="92"><circle cx="50" cy="50" r="42" fill="none" stroke="#e2e8f0" stroke-width="10"/>')
    [void]$sb.Append('<circle cx="50" cy="50" r="42" fill="none" stroke="' + $cor + '" stroke-width="10" stroke-linecap="round" stroke-dasharray="' + $dash + ' ' + $circ + '" transform="rotate(-90 50 50)"/>')
    [void]$sb.Append('<text x="50" y="54" text-anchor="middle" font-size="24" font-weight="700" fill="#0f172a">' + $txtScore + '</text><text x="50" y="70" text-anchor="middle" font-size="9" fill="#64748b">de 100</text></svg>')
    [void]$sb.Append('<div><div class="lbl">Saúde do computador</div><div class="val" style="color:' + $cor + '">' + (& $enc $scoreCard.Tag.Label) + '</div><div class="sub">' + $scoreCard.Tag.Bad + ' crítico(s) • ' + $scoreCard.Tag.Warn + ' aviso(s)</div></div></div>')
    # uso de CPU, memória e disco
    foreach ($k in 'cpu', 'ram', 'disk') {
        $t = $Metrics[$k].Tag
        $pct = [double]$t.Pct
        $barCor = if ($pct -ge 90) { '#dc2626' } elseif ($pct -ge 70) { '#d97706' } else { '#16a34a' }
        $w = [Math]::Max(0, [Math]::Min(100, $pct))
        [void]$sb.Append('<div class="card"><div class="lbl">' + (& $enc $t.Label) + '</div><div class="val">' + (& $enc $t.Value) + '</div><div class="bar"><span style="width:' + $w + '%;background:' + $barCor + '"></span></div><div class="sub">' + (& $enc $t.Sub) + '</div></div>')
    }
    $up = $Metrics['up'].Tag
    [void]$sb.Append('<div class="card"><div class="lbl">Ligado há</div><div class="val">' + (& $enc $up.Value) + '</div><div class="sub">' + (& $enc $up.Sub) + '</div></div>')
    [void]$sb.Append('<div class="card"><div class="lbl">Resultado desta análise</div><div class="tri"><span class="pill ok">' + $nOk + ' OK</span><span class="pill warn">' + $nAv + ' aviso(s)</span><span class="pill bad">' + $nFa + ' falha(s)</span></div></div>')
    [void]$sb.Append('</div>')
    # lista da verificação de saúde
    $checks = @($Script:HealthChecks)
    if ($checks.Count) {
        [void]$sb.Append('<div class="checks">')
        foreach ($c1 in $checks) {
            $cls = switch ($c1.State) { 'ok' { 'ok' } 'warn' { 'warn' } default { 'bad' } }
            $tag = switch ($c1.State) { 'ok' { 'OK' } 'warn' { 'AVISO' } default { 'FALHA' } }
            [void]$sb.Append('<div class="chk"><span class="pill ' + $cls + '">' + $tag + '</span><b>' + (& $enc $c1.Name) + '</b><span>' + (& $enc $c1.Detail) + '</span></div>')
        }
        [void]$sb.Append('</div>')
    }
    $sb.ToString()
}
function ConvertTo-ReportHtml([string]$Title, [string[]]$Lines) {
    $enc = { param($t) [Net.WebUtility]::HtmlEncode([string]$t) }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('<!DOCTYPE html><html lang="pt-BR"><head><meta charset="utf-8"><title>' + (& $enc $Title) + '</title><style>')
    [void]$sb.Append('@page{size:A4 landscape;margin:10mm}*{-webkit-print-color-adjust:exact;print-color-adjust:exact;box-sizing:border-box}')
    [void]$sb.Append('body{font-family:"Segoe UI",Arial,sans-serif;color:#0f172a;margin:0;font-size:9.5pt}a{color:#0369a1;text-decoration:none}')
    [void]$sb.Append('.top{background:linear-gradient(90deg,#0a1326,#13284d);color:#f1f5f9;padding:14px 20px;border-radius:10px;display:flex;justify-content:space-between;align-items:center}')
    [void]$sb.Append('.brand{font-size:21pt;font-weight:700;letter-spacing:.5px}.brand span{color:#38bdf8}.tag{font-size:7.5pt;letter-spacing:3px;color:#94a3b8;margin-top:2px}')
    [void]$sb.Append('.doc{text-align:center}.doc b{font-size:13pt;display:block}.doc small{color:#94a3b8}')
    [void]$sb.Append('.who{text-align:right;font-size:8.5pt;line-height:1.5}.who b{font-size:11pt;color:#fff}.who a{color:#7dd3fc}')
    [void]$sb.Append('table.info{width:100%;border-collapse:collapse;margin:10px 0 4px}table.info td{padding:4px 8px;border-bottom:1px solid #e2e8f0;vertical-align:top}')
    [void]$sb.Append('table.info td.k{color:#64748b;width:15%;white-space:nowrap}table.info td.v{font-weight:600;width:35%}')
    [void]$sb.Append('.dash{display:grid;grid-template-columns:1.6fr repeat(5,1fr);gap:8px;margin:10px 0}.card{border:1px solid #e2e8f0;border-radius:10px;padding:9px 11px;background:#f8fafc;break-inside:avoid}')
    [void]$sb.Append('.gauge{display:flex;align-items:center;gap:10px}.lbl{font-size:7.5pt;color:#64748b;text-transform:uppercase;letter-spacing:.6px}.val{font-size:15pt;font-weight:700;margin:2px 0}.sub{font-size:8pt;color:#64748b}')
    [void]$sb.Append('.bar{height:7px;background:#e2e8f0;border-radius:4px;overflow:hidden;margin:4px 0}.bar span{display:block;height:100%;border-radius:4px}')
    [void]$sb.Append('.tri{display:flex;flex-direction:column;gap:4px;margin-top:5px}.pill{display:inline-block;padding:1px 8px;border-radius:9px;font-size:7.5pt;font-weight:700;color:#fff;min-width:48px;text-align:center}')
    [void]$sb.Append('.pill.ok{background:#16a34a}.pill.warn{background:#d97706}.pill.bad{background:#dc2626}')
    [void]$sb.Append('.checks{display:grid;grid-template-columns:1fr 1fr;gap:3px 18px;margin:4px 0 8px;break-inside:avoid}.chk{display:flex;gap:8px;align-items:baseline;padding:3px 0;border-bottom:1px dashed #e2e8f0}.chk b{white-space:nowrap}.chk span:last-child{color:#475569;font-size:8.5pt}')
    [void]$sb.Append('h2{font-size:12.5pt;margin:12px 0 4px;color:#1d4ed8}h3{font-size:10pt;margin:10px 0 2px;padding:4px 8px;background:#eff6ff;border-left:4px solid #2563eb;color:#0f172a;break-after:avoid}')
    [void]$sb.Append('pre{font-family:Consolas,monospace;font-size:8.2pt;white-space:pre-wrap;margin:3px 0;line-height:1.35}')
    [void]$sb.Append('.ok{color:#15803d;font-weight:600}.bad{color:#b91c1c;font-weight:600}.warn{color:#b45309;font-weight:600}.note{color:#1d4ed8;font-weight:600}.pill.ok,.pill.bad,.pill.warn{color:#fff}')
    [void]$sb.Append('.foot{margin-top:16px;padding:10px 14px;border-radius:10px;background:#0a1326;color:#cbd5e1;font-size:8.5pt;display:flex;justify-content:space-between;align-items:center;break-inside:avoid}.foot b{color:#fff}.foot a{color:#7dd3fc}</style></head><body>')
    [void]$sb.Append('<div class="top"><div><div class="brand">TM TECH <span>' + $AppVersion + '</span></div><div class="tag">PREMIUM  •  CENTRAL DE SUPORTE TI</div></div>')
    [void]$sb.Append('<div class="doc"><b>Relatório de Suporte Técnico</b><small>' + (& $enc $Title) + '</small></div>')
    [void]$sb.Append('<div class="who"><b>' + $ContatoNome + '</b><br>' + $ContatoCargo + '<br><a href="' + $ContatoInsta + '">Instagram @tuliomoura7</a>  •  <a href="' + $ContatoWhats + '">WhatsApp (37) 99145-0502</a></div></div>')
    [void]$sb.Append('<table class="info">')
    $pares = @((Get-PcInfoLines).GetEnumerator())
    for ($i = 0; $i -lt $pares.Count; $i += 2) {
        [void]$sb.Append('<tr><td class="k">' + (& $enc $pares[$i].Key) + '</td><td class="v">' + (& $enc $pares[$i].Value) + '</td>')
        if ($i + 1 -lt $pares.Count) { [void]$sb.Append('<td class="k">' + (& $enc $pares[$i + 1].Key) + '</td><td class="v">' + (& $enc $pares[$i + 1].Value) + '</td>') }
        [void]$sb.Append('</tr>')
    }
    [void]$sb.Append('</table>')
    try { [void]$sb.Append((Get-ReportDashboardHtml $Lines)) } catch { }
    [void]$sb.Append('<h2>' + (& $enc $Title) + '</h2><pre>')
    foreach ($l in $Lines) {
        $t = ([string]$l).TrimEnd()
        if ($t -match '^=== (.+?) =+$') { [void]$sb.Append('</pre><h3>' + (& $enc $Matches[1]) + '</h3><pre>'); continue }
        $cls = if ($t -match '^\s*\[OK\]') { 'ok' } elseif ($t -match '^\s*\[(FALHA|!)\]') { 'bad' } elseif ($t -match '^\s*\[AVISO\]') { 'warn' } elseif ($t -match '^>>>') { 'note' } else { '' }
        if ($cls) { [void]$sb.Append('<span class="' + $cls + '">' + (& $enc $t) + "</span>`n") } else { [void]$sb.Append((& $enc $t) + "`n") }
    }
    [void]$sb.Append('</pre><div class="foot"><div><b>' + $ContatoNome + '</b>  |  ' + $ContatoCargo + '<br><a href="' + $ContatoInsta + '">instagram.com/tuliomoura7</a>  •  <a href="' + $ContatoWhats + '">WhatsApp (37) 99145-0502</a></div>')
    [void]$sb.Append('<div style="text-align:right">Gerado pelo TM TECH ' + $AppVersion + '<br>' + (Get-Date -Format 'dd/MM/yyyy HH:mm') + '</div></div></body></html>')
    $sb.ToString()
}
$PdfCode = @'
$navs = @(
    "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe",
    "$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe", "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe"
) | Where-Object { $_ -and (Test-Path -LiteralPath $_) }
if (-not $navs) { return 'sem-navegador' }
$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$uri = ([Uri]$HtmlFile).AbsoluteUri
$erros = @()
foreach ($nav in $navs) {
    Remove-Item -LiteralPath $PdfFile -Force -ErrorAction SilentlyContinue
    $perfil = Join-Path $env:TEMP ('TMTech-PDF-' + [IO.Path]::GetFileNameWithoutExtension($nav))
    $argsPdf = @('--headless', '--disable-gpu', '--no-first-run', '--no-default-browser-check', '--disable-extensions', '--no-pdf-header-footer', '--print-to-pdf-no-header', ('--user-data-dir="{0}"' -f $perfil), ('--print-to-pdf="{0}"' -f $PdfFile))
    # janelas elevadas (Modo Técnico): o Chromium precisa deste parâmetro para gerar o PDF
    if ($admin) { $argsPdf += '--no-sandbox' }
    $argsPdf += $uri
    try {
        $pr = Start-Process -FilePath $nav -ArgumentList $argsPdf -WindowStyle Hidden -PassThru
        [void]$pr.WaitForExit(60000)
    } catch { $erros += "$nav : $($_.Exception.Message)" }
    # o navegador pode terminar antes de gravar o arquivo: espera até 20 s
    for ($k = 0; $k -lt 40 -and -not (Test-Path -LiteralPath $PdfFile); $k++) { Start-Sleep -Milliseconds 500 }
    if ((Test-Path -LiteralPath $PdfFile) -and (Get-Item -LiteralPath $PdfFile).Length -gt 1000) { return 'ok' }
    $erros += "$([IO.Path]::GetFileName($nav)): não gerou o arquivo"
}
'falhou: ' + ($erros -join ' | ')
'@
function Export-ReportPdf([string]$Title, [string[]]$Lines) {
    $nome = ('{0}-{1}-{2}' -f $env:COMPUTERNAME, ($Title -replace '[^\w\-]+', '_').Trim('_'), (Get-Date -Format 'yyyyMMdd-HHmm'))
    $html = Join-Path $ReportDir ($nome + '.html')
    $pdf = Join-Path $ReportDir ($nome + '.pdf')
    [IO.File]::WriteAllText($html, (ConvertTo-ReportHtml $Title $Lines), [Text.Encoding]::UTF8)
    $statusLbl.Text = 'Gerando PDF...'
    Start-BgJob $PdfCode @{ HtmlFile = $html; PdfFile = $pdf } {
        param($out, $st)
        $r = [string](@($out) | Select-Object -Last 1)
        if ($r -eq 'ok') {
            $statusLbl.Text = "PDF salvo em $($st.Pdf)"
            Write-Log 'Relatório PDF' 'OK' $st.Pdf
            try { Remove-Item -LiteralPath $st.Html -Force -ErrorAction SilentlyContinue } catch { }
            Start-Process $st.Pdf
        } else {
            # sem Edge: abre o relatório no navegador para "Imprimir > Salvar como PDF"
            $statusLbl.Text = 'Abrindo relatório no navegador (Ctrl+P > Salvar como PDF).'
            Write-Log 'Relatório PDF' 'Falhou' $r
            Start-Process $st.Html
        }
    } @{ Html = $html; Pdf = $pdf }
}
function Export-ConsolePdf([string]$Title = '') {
    if ($rtb.TextLength -eq 0) { [void][Windows.Forms.MessageBox]::Show('Execute uma ferramenta antes de gerar o PDF.', 'TM TECH'); return }
    if (-not $Title) {
        $Title = 'Resultado'
        $first = @($rtb.Lines | Where-Object { $_ -match '^>>> (.+?)\s+\[' } | Select-Object -First 1)
        if ($first.Count -and $first[0] -match '^>>> (.+?)\s+\[') { $Title = $Matches[1] }
    }
    Export-ReportPdf $Title ([string[]]$rtb.Lines)
}
function Open-WebSearch([string]$q) {
    Start-Process ('https://www.google.com/search?q=' + [Uri]::EscapeDataString($q))
    Write-Log 'Pesquisa na internet' $q
}
function Get-PcSummary {
    $l = New-Object System.Collections.ArrayList
    foreach ($kv in (Get-PcInfoLines).GetEnumerator()) { if ($kv.Value -and $kv.Key -notin 'Técnico', 'Data do relatório', 'Número de série') { [void]$l.Add("$($kv.Key): $($kv.Value)") } }
    if ($scoreCard.Tag.Score -ge 0) { [void]$l.Add("Nota de saúde (TM TECH): $($scoreCard.Tag.Score)/100") }
    foreach ($k in @($Script:HealthChecks | Where-Object { $_.State -ne 'ok' })) { [void]$l.Add("- $($k.Name): $($k.Detail)") }
    $l -join "`n"
}
function Open-AiHelp([string]$Problem, [string]$Extra = '') {
    $txt = "Sou técnico de TI e preciso resolver um problema num computador Windows. Responda em português do Brasil, com causas prováveis e passos práticos em ordem.`n`nProblema: $Problem`n`nDados do computador:`n" + (Get-PcSummary)
    if ($Extra) { $txt += "`n`nResultado da ferramenta:`n$Extra" }
    try { [Windows.Forms.Clipboard]::SetText($txt) } catch { }
    $q = if ($txt.Length -gt 1800) { $txt.Substring(0, 1800) } else { $txt }
    Start-Process ('https://claude.ai/new?q=' + [Uri]::EscapeDataString($q))
    $statusLbl.Text = 'Pergunta aberta no Claude (também copiada para a área de transferência).'
    Write-Log 'Perguntar à IA' $Problem
}
function Get-ConsoleProblem {
    if ($rtb.SelectedText.Trim()) { return $rtb.SelectedText.Trim() }
    foreach ($l in $rtb.Lines) { if ($l -match '^\s*\[(!|FALHA|AVISO)\]\s*(.+)$') { return $Matches[2].Trim() } }
    ''
}
function Search-ConsoleError {
    $p = Get-ConsoleProblem
    if (-not $p) { [void][Windows.Forms.MessageBox]::Show('Selecione no console o texto do erro (ou rode uma ferramenta que mostrou [FALHA]/[AVISO]) e clique de novo.', 'Pesquisar erro'); return }
    Open-WebSearch ('Windows ' + $p + ' como resolver')
}
function Ask-AiConsole {
    if ($rtb.TextLength -eq 0) { Show-Section 'assistente'; return }
    $p = Get-ConsoleProblem
    if (-not $p) { $p = 'Analise o resultado abaixo e diga se há algum problema e como resolver.' }
    $txt = $rtb.Text
    if ($txt.Length -gt 1100) { $txt = $txt.Substring($txt.Length - 1100) }
    Open-AiHelp $p $txt
}

function Show-PickDialog([string]$Title, [string]$Label, [string[]]$Items) {
    if (-not $Items -or $Items.Count -eq 0) { [void][Windows.Forms.MessageBox]::Show('Nenhum item disponível.', $Title); return $null }
    $dlg = New-Object Windows.Forms.Form
    $dlg.Text = $Title
    $dlg.FormBorderStyle = 'FixedDialog'; $dlg.MaximizeBox = $false; $dlg.MinimizeBox = $false
    $dlg.StartPosition = 'CenterParent'
    $dlg.ClientSize = [Drawing.Size]::new((px 480), (px 150))
    $dlg.BackColor = $C.Side; $dlg.ForeColor = $C.White; $dlg.Font = $F.Label
    $lb = New-Object Windows.Forms.Label; $lb.Text = $Label; $lb.Location = [Drawing.Point]::new((px 16), (px 14)); $lb.Size = [Drawing.Size]::new((px 450), (px 40))
    $cb = New-Object Windows.Forms.ComboBox; $cb.DropDownStyle = 'DropDownList'; $cb.Location = [Drawing.Point]::new((px 16), (px 58)); $cb.Width = px 448
    foreach ($it in $Items) { [void]$cb.Items.Add($it) }
    $cb.SelectedIndex = 0
    $ok = New-Object Windows.Forms.Button; $ok.Text = 'OK'; $ok.DialogResult = 'OK'; $ok.FlatStyle = 'Flat'; $ok.BackColor = $C.Accent; $ok.Location = [Drawing.Point]::new((px 276), (px 104)); $ok.Size = [Drawing.Size]::new((px 90), (px 32))
    $no = New-Object Windows.Forms.Button; $no.Text = 'Cancelar'; $no.DialogResult = 'Cancel'; $no.FlatStyle = 'Flat'; $no.BackColor = $C.Border; $no.Location = [Drawing.Point]::new((px 374), (px 104)); $no.Size = [Drawing.Size]::new((px 90), (px 32))
    $dlg.Controls.AddRange(@($lb, $cb, $ok, $no))
    $dlg.AcceptButton = $ok; $dlg.CancelButton = $no
    $v = $null
    if ($dlg.ShowDialog($form) -eq 'OK' -and $cb.SelectedItem) { $v = [string]$cb.SelectedItem }
    $dlg.Dispose()
    $v
}
# ------------------------------------------------------------------ atendimentos
$Script:Atend = $null
$Script:AtendFile = $null
$InvCult = [Globalization.CultureInfo]::InvariantCulture
function Get-AtendList {
    @(Get-ChildItem -LiteralPath $AtendDir -Filter '*.json' -File -ErrorAction SilentlyContinue | ForEach-Object {
            try { Get-Content -LiteralPath $_.FullName -Raw -Encoding UTF8 | ConvertFrom-Json } catch { }
        })
}
function Save-Atend {
    if (-not $Script:Atend -or -not $Script:AtendFile) { return }
    try { ($Script:Atend | ConvertTo-Json -Depth 6) | Set-Content -LiteralPath $Script:AtendFile -Encoding UTF8 } catch { }
}
function Get-AtendMinutes($a) {
    try { [int][Math]::Ceiling(((Get-Date) - [datetime]::ParseExact([string]$a.Inicio, 'yyyy-MM-dd HH:mm:ss', $InvCult)).TotalMinutes) } catch { 0 }
}
function Update-AtendButton {
    if ($Script:Atend) {
        $cli = [string]$Script:Atend.Cliente
        if ($cli.Length -gt 22) { $cli = $cli.Substring(0, 21) + '…' }
        $btnAtend.Text = '  ● Atendimento: {0} ({1} min)  —  Fechar  ' -f $cli, (Get-AtendMinutes $Script:Atend)
        $btnAtend.BackColor = $C.Green
        $btnAtend.ForeColor = [Drawing.Color]::FromArgb(10, 30, 15)
    } else {
        $btnAtend.Text = '  + Abrir atendimento  '
        $btnAtend.BackColor = $C.Accent
        $btnAtend.ForeColor = $C.White
    }
    Set-HeaderButtons
}
function New-DlgLabel([string]$t, [int]$x, [int]$y) {
    $l = New-Object Windows.Forms.Label; $l.Text = $t; $l.AutoSize = $true; $l.ForeColor = $C.Muted
    $l.Location = [Drawing.Point]::new($x, $y); $l
}
function New-DlgText([int]$x, [int]$y, [int]$w, [int]$h = 0) {
    $t = New-Object Windows.Forms.TextBox
    $t.BackColor = $C.Console; $t.ForeColor = $C.White; $t.BorderStyle = 'FixedSingle'
    $t.Location = [Drawing.Point]::new($x, $y); $t.Width = $w
    if ($h) { $t.Multiline = $true; $t.Height = $h; $t.ScrollBars = 'Vertical' }
    $t
}
function New-DlgButton([string]$t, $back, [int]$x, [int]$y, [int]$w) {
    $b = New-Object Windows.Forms.Button; $b.Text = $t; $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderSize = 0
    $b.BackColor = $back; $b.ForeColor = $C.White; $b.Font = $F.Btn
    $b.Location = [Drawing.Point]::new($x, $y); $b.Size = [Drawing.Size]::new($w, (px 34)); $b
}
function New-AtendForm([string]$Title, [int]$h) {
    $dlg = New-Object Windows.Forms.Form
    $dlg.Text = $Title
    $dlg.FormBorderStyle = 'FixedDialog'; $dlg.MaximizeBox = $false; $dlg.MinimizeBox = $false
    $dlg.StartPosition = 'CenterParent'
    $dlg.ClientSize = [Drawing.Size]::new((px 600), $h)
    $dlg.BackColor = $C.Side; $dlg.ForeColor = $C.White; $dlg.Font = $F.Label
    try { $dlg.Icon = $form.Icon } catch { }
    $dlg
}
function Show-AtendOpen {
    $todos = Get-AtendList
    $clientes = @($todos | ForEach-Object { [string]$_.Cliente } | Where-Object { $_ } | Sort-Object -Unique)
    $destePc = @($todos | Where-Object { $_.Pc -eq $env:COMPUTERNAME } | Sort-Object Inicio -Descending)
    $dlg = New-AtendForm 'Abrir atendimento' (px 520)
    $x2 = px 180; $w2 = px 400
    $cbCli = New-Object Windows.Forms.ComboBox; $cbCli.DropDownStyle = 'DropDown'; $cbCli.Location = [Drawing.Point]::new($x2, (px 18)); $cbCli.Width = $w2
    foreach ($cl in $clientes) { [void]$cbCli.Items.Add($cl) }
    $txSetor = New-DlgText $x2 (px 58) $w2
    $txUser = New-DlgText $x2 (px 98) $w2
    $txUser.Text = ($Ctx.User -split '\\')[-1]
    $txCont = New-DlgText $x2 (px 138) $w2
    $cbPri = New-Object Windows.Forms.ComboBox; $cbPri.DropDownStyle = 'DropDownList'; $cbPri.Location = [Drawing.Point]::new($x2, (px 178)); $cbPri.Width = px 160
    foreach ($pv in 'Baixa', 'Normal', 'Alta', 'Urgente') { [void]$cbPri.Items.Add($pv) }
    $cbPri.SelectedIndex = 1
    $txProb = New-DlgText $x2 (px 218) $w2 (px 100)
    $hist = New-Object Windows.Forms.Label
    $hist.Location = [Drawing.Point]::new((px 20), (px 332)); $hist.Size = [Drawing.Size]::new((px 560), (px 120))
    $hist.ForeColor = $C.Cyan; $hist.Font = $F.ToolDesc
    if ($destePc.Count) {
        $txt = "Atendimentos anteriores deste PC ($env:COMPUTERNAME): $($destePc.Count)`n"
        foreach ($an in ($destePc | Select-Object -First 4)) {
            $prob = [string]$an.Problema; if ($prob.Length -gt 70) { $prob = $prob.Substring(0, 69) + '…' }
            $txt += ('• {0}  {1}  [{2}]  {3}' -f ([string]$an.Inicio).Substring(0, 10), $an.Cliente, $an.Status, $prob) + "`n"
        }
        $hist.Text = $txt
    } else { $hist.Text = "Primeiro atendimento registrado neste PC ($env:COMPUTERNAME)." }
    $ok = New-DlgButton 'Iniciar atendimento' $C.Accent (px 300) (px 466) (px 170)
    $no = New-DlgButton 'Cancelar' $C.Border (px 480) (px 466) (px 100)
    $no.DialogResult = 'Cancel'
    $ok.Add_Click({
            if (-not $cbCli.Text.Trim() -or -not $txProb.Text.Trim()) { [void][Windows.Forms.MessageBox]::Show('Informe o cliente/empresa e o problema relatado.', 'Abrir atendimento'); return }
            $dlg.DialogResult = 'OK'
        })
    $dlg.Controls.AddRange(@((New-DlgLabel 'Cliente / empresa *' (px 20) (px 22)), $cbCli, (New-DlgLabel 'Setor' (px 20) (px 62)), $txSetor,
            (New-DlgLabel 'Usuário atendido' (px 20) (px 102)), $txUser, (New-DlgLabel 'Contato (WhatsApp)' (px 20) (px 142)), $txCont,
            (New-DlgLabel 'Prioridade' (px 20) (px 182)), $cbPri, (New-DlgLabel 'Problema relatado *' (px 20) (px 222)), $txProb, $hist, $ok, $no))
    $dlg.CancelButton = $no
    $r = $null
    if ($dlg.ShowDialog($form) -eq 'OK') {
        $r = @{ Cliente = $cbCli.Text.Trim(); Setor = $txSetor.Text.Trim(); Usuario = $txUser.Text.Trim(); Contato = $txCont.Text.Trim(); Prioridade = [string]$cbPri.SelectedItem; Problema = $txProb.Text.Trim() }
    }
    $dlg.Dispose()
    $r
}
function Start-Atendimento {
    if ($Script:Atend) { return }
    $d = Show-AtendOpen
    if (-not $d) { return }
    $id = Get-Date -Format 'yyyyMMdd-HHmmss'
    $Script:Atend = [ordered]@{
        Id = $id; Pc = $env:COMPUTERNAME; Modelo = ('{0} {1}' -f $PcInfo.Maker, $PcInfo.Model).Trim(); Windows = $OsName
        Cliente = $d.Cliente; Setor = $d.Setor; Usuario = $d.Usuario; Contato = $d.Contato; Prioridade = $d.Prioridade; Problema = $d.Problema
        Tecnico = $Ctx.Runner; Inicio = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'); Fim = ''; Minutos = 0; Status = 'Em andamento'
        Solucao = ''; Obs = ''; NotaAntes = $scoreCard.Tag.Score; NotaDepois = $null; Acoes = [System.Collections.ArrayList]::new()
    }
    $Script:AtendFile = Join-Path $AtendDir ("$id-$env:COMPUTERNAME.json")
    Save-Atend
    Update-AtendButton
    Write-Log 'Atendimento aberto' $d.Cliente $d.Problema
    $statusLbl.Text = 'Atendimento iniciado: tudo o que você executar fica registrado.'
}
function Get-ConsoleSummary {
    $linhas = @($rtb.Lines | Where-Object { $_ -match '^\s*\[(FALHA|AVISO|!)\]|Nota de saúde|Total liberado' } | ForEach-Object { $_.Trim() } | Select-Object -First 5)
    ($linhas -join ' | ')
}
function Add-AtendAction([string]$Name, [string]$Status, $Secs, [string]$Resumo = '') {
    if (-not $Script:Atend) { return }
    [void]$Script:Atend.Acoes.Add([ordered]@{ Hora = (Get-Date -Format 'HH:mm'); Ferramenta = $Name; Resultado = $Status; Segundos = $Secs; Detalhes = $Resumo })
    Save-Atend
}
function Show-AtendClose {
    $a = $Script:Atend
    $dlg = New-AtendForm 'Fechar atendimento' (px 470)
    $info = New-Object Windows.Forms.Label
    $info.Location = [Drawing.Point]::new((px 20), (px 14)); $info.Size = [Drawing.Size]::new((px 560), (px 44))
    $info.ForeColor = $C.Cyan; $info.Font = $F.ToolDesc
    $info.Text = ('Cliente: {0}   •   Usuário: {1}   •   Tempo: {2} min   •   Ferramentas usadas: {3}' -f $a.Cliente, $a.Usuario, (Get-AtendMinutes $a), $a.Acoes.Count) + "`nProblema: " + $a.Problema
    $x2 = px 180; $w2 = px 400
    $txSol = New-DlgText $x2 (px 68) $w2 (px 110)
    $cbSt = New-Object Windows.Forms.ComboBox; $cbSt.DropDownStyle = 'DropDownList'; $cbSt.Location = [Drawing.Point]::new($x2, (px 190)); $cbSt.Width = px 200
    foreach ($sv in 'Resolvido', 'Pendente', 'Encaminhado', 'Sem solução') { [void]$cbSt.Items.Add($sv) }
    $cbSt.SelectedIndex = 0
    $txObs = New-DlgText $x2 (px 230) $w2 (px 70)
    $ckPdf = New-Object Windows.Forms.CheckBox; $ckPdf.Text = 'Gerar o PDF do atendimento'; $ckPdf.Checked = $true; $ckPdf.AutoSize = $true; $ckPdf.Location = [Drawing.Point]::new($x2, (px 312))
    $ckWa = New-Object Windows.Forms.CheckBox; $ckWa.Text = 'Abrir o WhatsApp com o resumo para o contato'; $ckWa.AutoSize = $true; $ckWa.Location = [Drawing.Point]::new($x2, (px 340))
    $ckWa.Checked = [bool]($a.Contato -replace '\D', '')
    $ok = New-DlgButton 'Fechar atendimento' $C.Green (px 300) (px 416) (px 170)
    $ok.ForeColor = [Drawing.Color]::FromArgb(10, 30, 15)
    $no = New-DlgButton 'Voltar' $C.Border (px 480) (px 416) (px 100)
    $no.DialogResult = 'Cancel'
    $ok.Add_Click({
            if (-not $txSol.Text.Trim()) { [void][Windows.Forms.MessageBox]::Show('Descreva a solução aplicada (ou o que ficou pendente).', 'Fechar atendimento'); return }
            $dlg.DialogResult = 'OK'
        })
    $dlg.Controls.AddRange(@($info, (New-DlgLabel 'Solução aplicada *' (px 20) (px 72)), $txSol, (New-DlgLabel 'Situação' (px 20) (px 194)), $cbSt,
            (New-DlgLabel 'Observações' (px 20) (px 234)), $txObs, $ckPdf, $ckWa, $ok, $no))
    $dlg.CancelButton = $no
    $r = $null
    if ($dlg.ShowDialog($form) -eq 'OK') { $r = @{ Solucao = $txSol.Text.Trim(); Status = [string]$cbSt.SelectedItem; Obs = $txObs.Text.Trim(); Pdf = $ckPdf.Checked; Whats = $ckWa.Checked } }
    $dlg.Dispose()
    $r
}
function Get-AtendLines($a) {
    $fmt = '{0,-24}: {1}'
    $l = New-Object System.Collections.ArrayList
    [void]$l.Add('=== DADOS DO ATENDIMENTO ===')
    foreach ($par in @(@('Nº do atendimento', $a.Id), @('Cliente / empresa', $a.Cliente), @('Setor', $a.Setor), @('Usuário atendido', $a.Usuario), @('Contato', $a.Contato),
            @('Prioridade', $a.Prioridade), @('Computador', ('{0}  ({1})' -f $a.Pc, $a.Modelo)), @('Técnico', $a.Tecnico), @('Início', $a.Inicio), @('Fim', $a.Fim), @('Tempo de atendimento', "$($a.Minutos) min"))) {
        if ("$($par[1])".Trim()) { [void]$l.Add(($fmt -f $par[0], $par[1])) }
    }
    $stTag = if ($a.Status -eq 'Resolvido') { '[OK]    ' } else { '[AVISO] ' }
    [void]$l.Add($stTag + 'Situação: ' + $a.Status)
    [void]$l.Add('=== PROBLEMA RELATADO ===')
    foreach ($ln in ([string]$a.Problema -split "`r?`n")) { [void]$l.Add($ln) }
    [void]$l.Add('=== SOLUÇÃO APLICADA ===')
    foreach ($ln in ([string]$a.Solucao -split "`r?`n")) { [void]$l.Add($ln) }
    [void]$l.Add('=== O QUE FOI FEITO NO COMPUTADOR ===')
    if (@($a.Acoes).Count) {
        foreach ($ac in $a.Acoes) {
            $tempo = if ($ac.Segundos) { " ($($ac.Segundos) s)" } else { '' }
            [void]$l.Add(('{0}  {1,-44} {2}{3}' -f $ac.Hora, $ac.Ferramenta, $ac.Resultado, $tempo))
            if ($ac.Detalhes) { [void]$l.Add('       ' + $ac.Detalhes) }
        }
    } else { [void]$l.Add('Nenhuma ferramenta do TM TECH foi usada neste atendimento.') }
    [void]$l.Add('=== SAÚDE DO COMPUTADOR ===')
    $antes = if ($a.NotaAntes -ge 0) { "$($a.NotaAntes)/100" } else { '-' }
    $depois = if ($a.NotaDepois -ge 0) { "$($a.NotaDepois)/100" } else { '-' }
    [void]$l.Add(($fmt -f 'Nota no início', $antes))
    [void]$l.Add(($fmt -f 'Nota no fim', $depois))
    if ($a.NotaAntes -ge 0 -and $a.NotaDepois -gt $a.NotaAntes) { [void]$l.Add("[OK] A saúde do computador melhorou $($a.NotaDepois - $a.NotaAntes) pontos.") }
    if ($a.Obs) {
        [void]$l.Add('=== OBSERVAÇÕES ===')
        foreach ($ln in ([string]$a.Obs -split "`r?`n")) { [void]$l.Add($ln) }
    }
    [void]$l.Add('')
    [void]$l.Add('')
    [void]$l.Add('______________________________________          ______________________________________')
    [void]$l.Add('Túlio Moura - técnico responsável                  Cliente / usuário')
    [string[]]$l
}
function Close-Atendimento {
    if (-not $Script:Atend) { return }
    if ($Script:Run) { [void][Windows.Forms.MessageBox]::Show('Aguarde a ferramenta em execução terminar antes de fechar o atendimento.', 'TM TECH'); return }
    $d = Show-AtendClose
    if (-not $d) { return }
    $a = $Script:Atend
    $a.Fim = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    $a.Minutos = Get-AtendMinutes $a
    $a.Solucao = $d.Solucao; $a.Status = $d.Status; $a.Obs = $d.Obs
    $a.NotaDepois = $scoreCard.Tag.Score
    Save-Atend
    $linhas = Get-AtendLines $a
    $Script:Atend = $null
    $Script:AtendFile = $null
    Update-AtendButton
    Write-Log 'Atendimento fechado' $a.Status ("$($a.Cliente) - $($a.Minutos) min")
    if ($d.Pdf) { Export-ReportPdf ("Atendimento $($a.Id) - $($a.Cliente)") $linhas }
    $resumo = "*Atendimento TM TECH* nº $($a.Id)`nCliente: $($a.Cliente)`nComputador: $($a.Pc)`nProblema: $($a.Problema)`nSolução: $($a.Solucao)`nSituação: $($a.Status)`nTempo: $($a.Minutos) min`nTécnico: Túlio Moura - TI | (37) 99145-0502"
    try { [Windows.Forms.Clipboard]::SetText($resumo) } catch { }
    if ($d.Whats) {
        $num = $a.Contato -replace '\D', ''
        if ($num.Length -in 10, 11) { $num = '55' + $num }
        if ($num.Length -ge 12) { Start-Process ('https://wa.me/' + $num + '?text=' + [Uri]::EscapeDataString($resumo)) }
        else { [void][Windows.Forms.MessageBox]::Show('Contato sem número válido. O resumo foi copiado: cole no WhatsApp.', 'TM TECH') }
    }
    $statusLbl.Text = 'Atendimento fechado. Resumo copiado para a área de transferência.'
}
function Set-AtendFolder {
    $dlg = New-Object Windows.Forms.FolderBrowserDialog
    $dlg.Description = 'Pasta onde os atendimentos ficam salvos (ex.: pasta do OneDrive ou do servidor, para juntar vários PCs)'
    $dlg.SelectedPath = $AtendDir
    if ($dlg.ShowDialog($form) -eq 'OK') {
        $Script:AtendDir = $dlg.SelectedPath
        $Config.AtendDir = $dlg.SelectedPath
        Save-Config
        [void][Windows.Forms.MessageBox]::Show("Atendimentos agora são salvos em:`n$($dlg.SelectedPath)`n`nOs anteriores continuam na pasta antiga.", 'TM TECH')
    }
    $dlg.Dispose()
}

# ------------------------------------------------------------------ atualização automática (GitHub TulioMoura07/tm-tech)
$Script:UpdateInfo = $null
$CheckUpdateCode = @'
try {
    $j = Invoke-RestMethod -Uri ($UpdBase + 'versao.json?t=' + [DateTime]::UtcNow.Ticks) -TimeoutSec 15 -Headers @{ 'Cache-Control' = 'no-cache' }
    [pscustomobject]@{ Ok = $true; Versao = [string]$j.versao; Notas = [string]$j.notas; Data = [string]$j.data; Arquivos = @($j.arquivos) }
} catch { [pscustomobject]@{ Ok = $false; Erro = $_.Exception.Message } }
'@
$DownloadUpdateCode = @'
try {
    $dir = Join-Path $env:TEMP ('TMTech-Update-' + $UpdVer)
    Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $wc = New-Object Net.WebClient
    foreach ($arq in $UpdFiles) {
        $nome = [string]$arq.nome
        if ($nome -notmatch '^[\w .()\-]+$') { throw "Nome de arquivo inválido na atualização: $nome" }
        $dest = Join-Path $dir $nome
        $wc.DownloadFile($UpdBase + [Uri]::EscapeDataString($nome) + '?t=' + [DateTime]::UtcNow.Ticks, $dest)
        if ($arq.sha256) {
            $h = (Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash
            if ($h -ne ([string]$arq.sha256).ToUpper()) { throw "O arquivo $nome chegou diferente do publicado (verificação de segurança). Tente de novo em alguns minutos." }
        }
    }
    $painel = Join-Path $dir 'Painel.ps1'
    if (-not (Test-Path -LiteralPath $painel)) { throw 'A atualização não contém o Painel.ps1.' }
    $tok = $null; $errs = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($painel, [ref]$tok, [ref]$errs)
    if ($errs.Count) { throw ('A nova versão tem um erro de código (linha {0}: {1}). Atualização cancelada para não quebrar o TM TECH.' -f $errs[0].Extent.StartLineNumber, $errs[0].Message) }
    [pscustomobject]@{ Ok = $true; Dir = $dir }
} catch { [pscustomobject]@{ Ok = $false; Erro = $_.Exception.Message } }
'@
function Start-UpdateCheck([bool]$Manual = $false) {
    Start-BgJob $CheckUpdateCode @{ UpdBase = $UpdateBase } {
        param($out, $st)
        $Script:UpdChecked = $true
        $r = @($out) | Select-Object -Last 1
        if (-not $r -or -not $r.Ok) {
            Invoke-AutoAssistant
            if ($st.Manual) { [void][Windows.Forms.MessageBox]::Show("Não foi possível verificar atualizações:`n$($r.Erro)", 'TM TECH', 'OK', 'Warning') }
            return
        }
        $nova = $false
        try { $nova = ([version]$r.Versao -gt [version]$AppVersion) } catch { }
        if ($nova) {
            $Script:UpdateInfo = $r
            $btnUpdate.Text = "  Nova versão $($r.Versao)  —  Atualizar  "
            $btnUpdate.Visible = $true
            Set-HeaderButtons
            Write-Log 'Atualização disponível' $r.Versao
            # aviso automático com as notas da versão
            if (-not $Script:Run -and -not $Script:Atend) { Invoke-Update }
            Invoke-AutoAssistant
        } else {
            Invoke-AutoAssistant
        }
        if (-not $nova -and $st.Manual) {
            [void][Windows.Forms.MessageBox]::Show("Você já está na versão mais recente ($AppVersion).", 'TM TECH', 'OK', 'Information')
        }
    } @{ Manual = $Manual }
}
function Invoke-Update {
    $u = $Script:UpdateInfo
    if (-not $u) { Start-UpdateCheck $true; return }
    if ($Script:Run) { [void][Windows.Forms.MessageBox]::Show('Aguarde a ferramenta em execução terminar.', 'TM TECH'); return }
    if ($Script:Atend) { [void][Windows.Forms.MessageBox]::Show('Feche o atendimento em andamento antes de atualizar.', 'TM TECH'); return }
    if ($Script:ModalOpen) { return }
    $notas = @(([string]$u.Notas -split '(?<=\.)\s+') | Where-Object { $_.Trim() })
    $notas += 'O painel será fechado e reaberto sozinho, já na versão nova.'
    $ok = Show-InfoDialog 'Atualização disponível' "Nova versão $($u.Versao) do TM TECH disponível (você está na $AppVersion). Novidades:" $notas 'Atualizar agora' 'Depois' 0xE896
    if (-not $ok) { return }
    $btnUpdate.Enabled = $false
    $btnUpdate.Text = '  Baixando atualização...  '
    Set-HeaderButtons
    Start-BgJob $DownloadUpdateCode @{ UpdBase = $UpdateBase; UpdFiles = @($u.Arquivos); UpdVer = $u.Versao } {
        param($out, $st)
        $r = @($out) | Select-Object -Last 1
        if (-not $r -or -not $r.Ok) {
            $btnUpdate.Enabled = $true
            $btnUpdate.Text = "  Nova versão $($st.Versao)  —  Atualizar  "
            Set-HeaderButtons
            [void][Windows.Forms.MessageBox]::Show("A atualização não foi instalada:`n$($r.Erro)", 'TM TECH', 'OK', 'Warning')
            Write-Log 'Atualização' 'Erro' $r.Erro
            return
        }
        Install-Update $r.Dir $st.Versao
    } @{ Versao = $u.Versao }
}
function Install-Update([string]$NewDir, [string]$NewVer) {
    try {
        $bk = Join-Path $AppDir ('backup-' + $AppVersion)
        New-Item -ItemType Directory -Force -Path $bk | Out-Null
        Get-ChildItem -LiteralPath $AppDir -File | Where-Object { $_.Extension -in '.ps1', '.bat', '.txt', '.ico', '.json', '.md' } | Copy-Item -Destination $bk -Force
        foreach ($arq in (Get-ChildItem -LiteralPath $NewDir -File)) {
            Copy-Item -LiteralPath $arq.FullName -Destination (Join-Path $AppDir $arq.Name) -Force
        }
        Get-ChildItem -LiteralPath $AppDir -File | Unblock-File -ErrorAction SilentlyContinue
    } catch {
        [void][Windows.Forms.MessageBox]::Show("Erro ao copiar os arquivos da atualização:`n$($_.Exception.Message)`n`nA versão atual continua funcionando.", 'TM TECH', 'OK', 'Error')
        return
    }
    Write-Log 'Atualização instalada' "de $AppVersion para $NewVer"
    [void][Windows.Forms.MessageBox]::Show("TM TECH atualizado para a versão $NewVer.`nO painel vai reabrir agora.", 'TM TECH', 'OK', 'Information')
    $argsNovo = '-NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File "{0}" -Restart' -f (Join-Path $AppDir 'Painel.ps1')
    Start-Process powershell.exe -WindowStyle Hidden -ArgumentList $argsNovo
    $form.Close()
}
function Restore-PreviousVersion {
    $bks = @(Get-ChildItem -LiteralPath $AppDir -Directory -Filter 'backup-*' -ErrorAction SilentlyContinue | Sort-Object Name -Descending | ForEach-Object { $_.Name })
    if (-not $bks.Count) { [void][Windows.Forms.MessageBox]::Show('Nenhuma versão anterior guardada neste PC.', 'TM TECH'); return }
    $esc = Show-PickDialog 'Voltar versão' 'Restaurar qual versão? (o painel será reaberto)' $bks
    if (-not $esc) { return }
    if ($Script:Run -or $Script:Atend) { [void][Windows.Forms.MessageBox]::Show('Termine a tarefa ou o atendimento em andamento antes.', 'TM TECH'); return }
    Copy-Item -Path (Join-Path (Join-Path $AppDir $esc) '*') -Destination $AppDir -Force
    Write-Log 'Versão restaurada' $esc
    $argsNovo = '-NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File "{0}" -Restart' -f (Join-Path $AppDir 'Painel.ps1')
    Start-Process powershell.exe -WindowStyle Hidden -ArgumentList $argsNovo
    $form.Close()
}

function Resume-Atendimento {
    $pend = @(Get-ChildItem -LiteralPath $AtendDir -Filter '*.json' -File -ErrorAction SilentlyContinue | Sort-Object Name -Descending | ForEach-Object {
            $o = $null
            try { $o = Get-Content -LiteralPath $_.FullName -Raw -Encoding UTF8 | ConvertFrom-Json } catch { }
            if ($o -and $o.Status -eq 'Em andamento' -and $o.Pc -eq $env:COMPUTERNAME) { [pscustomobject]@{ File = $_.FullName; Obj = $o } }
        }) | Select-Object -First 1
    if (-not $pend) { return }
    $o = $pend.Obj
    $r = [Windows.Forms.MessageBox]::Show("Existe um atendimento em andamento neste PC:`n`nCliente: $($o.Cliente)`nProblema: $($o.Problema)`nAberto em: $($o.Inicio)`n`nContinuar este atendimento?`n(Não = marcar como não finalizado)", 'Atendimento em andamento', 'YesNo', 'Question')
    $h = [ordered]@{}
    foreach ($pp in $o.PSObject.Properties) { $h[$pp.Name] = $pp.Value }
    $h.Acoes = [System.Collections.ArrayList]::new()
    foreach ($ac in @($o.Acoes)) { if ($ac) { [void]$h.Acoes.Add($ac) } }
    $Script:Atend = $h
    $Script:AtendFile = $pend.File
    if ($r -ne 'Yes') {
        $h.Status = 'Não finalizado'; $h.Fim = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
        Save-Atend
        $Script:Atend = $null; $Script:AtendFile = $null
    }
    Update-AtendButton
}

# ------------------------------------------------------------------ acesso remoto (AnyDesk, Área de Trabalho Remota, mapa da rede)
function Get-AnyDeskPath {
    @("${env:ProgramFiles(x86)}\AnyDesk\AnyDesk.exe", "$env:ProgramFiles\AnyDesk\AnyDesk.exe", "$env:LOCALAPPDATA\AnyDesk\AnyDesk.exe") | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
}
function Get-AnyDeskId {
    foreach ($conf in @("$env:ProgramData\AnyDesk\system.conf", "$env:APPDATA\AnyDesk\system.conf")) {
        try {
            if (Test-Path -LiteralPath $conf) {
                $m = Select-String -LiteralPath $conf -Pattern '^ad\.anynet\.id=(\d+)' -ErrorAction Stop | Select-Object -First 1
                if ($m) { return $m.Matches[0].Groups[1].Value }
            }
        } catch { }
    }
    ''
}
function Format-AnyDeskId([string]$id) { if ($id.Length -eq 9) { '{0} {1} {2}' -f $id.Substring(0, 3), $id.Substring(3, 3), $id.Substring(6) } else { $id } }
function Open-AnyDesk([string]$Id = '') {
    $exe = Get-AnyDeskPath
    if (-not $exe) {
        $r = [Windows.Forms.MessageBox]::Show('O AnyDesk não está instalado neste computador. Abrir a página de download?', 'AnyDesk', 'YesNo', 'Question')
        if ($r -eq 'Yes') { Start-Process 'https://anydesk.com/pt/downloads/windows' }
        return
    }
    if ($Id) { Start-Process -FilePath $exe -ArgumentList ($Id -replace '\s', '') } else { Start-Process -FilePath $exe }
    Write-Log 'AnyDesk' $(if ($Id) { "conectar $Id" } else { 'aberto' })
    if ($Script:Atend) { Add-AtendAction ('AnyDesk ' + $(if ($Id) { "→ $Id" } else { 'aberto' })) 'Aberto' 0 }
}
function Connect-AnyDeskPrompt {
    $id = [Microsoft.VisualBasic.Interaction]::InputBox('ID ou endereço AnyDesk do computador (ex.: 123 456 789)', 'Conectar pelo AnyDesk', '')
    $id = ($id -replace '\s', '').Trim()
    if ($id -match '^[\w@.\-]+$') { Open-AnyDesk $id }
}
function Open-Rdp([string]$Alvo) {
    if (-not $Alvo) {
        $Alvo = [Microsoft.VisualBasic.Interaction]::InputBox('Nome ou IP do computador (ex.: PC-FINANCEIRO ou 192.168.1.50)', 'Área de Trabalho Remota', '')
    }
    $Alvo = "$Alvo".Trim()
    if ($Alvo -notmatch '^[a-zA-Z0-9._\-]+$') { return }
    Start-Process mstsc.exe -ArgumentList ('/v:' + $Alvo)
    Write-Log 'Área de Trabalho Remota' $Alvo
    if ($Script:Atend) { Add-AtendAction "Área de Trabalho Remota → $Alvo" 'Aberto' 0 }
}
function Show-TextDialog([string]$Title, [string[]]$Lines) {
    $dlg = New-Object Windows.Forms.Form
    $dlg.Text = $Title
    $dlg.StartPosition = 'CenterParent'
    $dlg.Size = [Drawing.Size]::new((px 820), (px 560))
    $dlg.BackColor = $C.Side
    try { $dlg.Icon = $form.Icon } catch { }
    $tb = New-Object Windows.Forms.RichTextBox
    $tb.Dock = 'Fill'; $tb.ReadOnly = $true; $tb.BorderStyle = 'None'; $tb.BackColor = $C.Console; $tb.ForeColor = $C.White; $tb.Font = $F.Mono; $tb.WordWrap = $false
    foreach ($ln in $Lines) {
        $tb.SelectionStart = $tb.TextLength; $tb.SelectionColor = (Get-LineColor $ln); $tb.AppendText($ln + "`r`n")
    }
    $bar = New-Object Windows.Forms.FlowLayoutPanel
    $bar.Dock = 'Bottom'; $bar.Height = px 44; $bar.BackColor = $C.Card; $bar.FlowDirection = 'RightToLeft'
    $bar.Controls.Add((New-FlatButton 'Fechar' $C.Border { $this.FindForm().Close() }))
    $bar.Controls.Add((New-FlatButton 'Copiar' $C.Accent { [Windows.Forms.Clipboard]::SetText($this.FindForm().Controls[0].Text) }))
    $dlg.Controls.Add($tb)
    $dlg.Controls.Add($bar)
    [void]$dlg.ShowDialog($form)
    $dlg.Dispose()
}
function Invoke-RemoteHealth($row) {
    if (-not $row) { [void][Windows.Forms.MessageBox]::Show('Selecione um computador na lista.', 'TM TECH'); return }
    if ($row.WinRM -ne 'sim') {
        [void][Windows.Forms.MessageBox]::Show("O diagnóstico remoto (WinRM) não está ligado em $($row.IP).`n`nLigue em: Acesso Remoto > Habilitar diagnóstico remoto (no PC de destino) ou em todos os PCs pela GPO (veja 'Como ligar o diagnóstico remoto em todos os PCs').", 'TM TECH', 'OK', 'Information')
        return
    }
    $alvo = if ($row.Nome -and $row.Nome -ne '-') { $row.Nome } else { $row.IP }
    if ($Script:Grid) { $Script:Grid.StatusLbl.Text = "Verificando a saúde de $alvo à distância... (pode levar 1 minuto)" }
    $codigo = $Shared + "`n" + '$P = $env:USERPROFILE' + "`n" + 'Get-Health'
    Start-BgJob 'try { Invoke-Command -ComputerName $Alvo -ScriptBlock ([scriptblock]::Create($RemoteCode)) -ErrorAction Stop } catch { [pscustomobject]@{ Erro = $_.Exception.Message } }' @{ Alvo = $alvo; RemoteCode = $codigo } {
        param($out, $st)
        $itens = @($out | Where-Object { $_ })
        $erro = @($itens | Where-Object { $_.PSObject.Properties['Erro'] }) | Select-Object -First 1
        if ($erro) { [void][Windows.Forms.MessageBox]::Show("Não foi possível verificar $($st.Alvo):`n$($erro.Erro)`n`nConfira se o WinRM está ligado e se você está usando uma conta de administrador do domínio.", 'TM TECH', 'OK', 'Warning'); return }
        $checks = @($itens | Where-Object { $_.PSObject.Properties['State'] })
        $nota = Get-HealthScore $checks
        $linhas = @("=== SAÚDE DE $($st.Alvo.ToUpper()) (VERIFICAÇÃO À DISTÂNCIA) ===", '')
        foreach ($k in ($checks | Sort-Object { @{ bad = 0; warn = 1; ok = 2 }[[string]$_.State] })) {
            $tag = switch ($k.State) { 'ok' { '[OK]   ' } 'warn' { '[AVISO]' } default { '[FALHA]' } }
            $linhas += ('{0} {1,-28} {2}' -f $tag, $k.Name, $k.Detail)
        }
        $linhas += ''; $linhas += ">>> Nota de saúde de $($st.Alvo): $nota / 100"
        Write-Log "Verificação remota $($st.Alvo)" "nota $nota"
        if ($Script:Atend) { Add-AtendAction "Verificação remota → $($st.Alvo)" "nota $nota/100" 0 }
        if ($Script:Grid) { $Script:Grid.StatusLbl.Text = "Verificação de $($st.Alvo) concluída: nota $nota/100" }
        Show-TextDialog "Saúde de $($st.Alvo) - nota $nota/100" $linhas
    } @{ Alvo = $alvo }
}
$NetCode = @'
$cfg = Get-NetIPConfiguration -ErrorAction SilentlyContinue | Where-Object { $_.IPv4DefaultGateway } | Select-Object -First 1
if (-not $cfg) { return }
$meuIp = @($cfg.IPv4Address)[0].IPAddress
$gw = @($cfg.IPv4DefaultGateway)[0].NextHop
$base = ($meuIp -split '\.')[0..2] -join '.'
$ips = 1..254 | ForEach-Object { "$base.$_" }
$pings = @{}
foreach ($ip in $ips) { try { $pings[$ip] = (New-Object Net.NetworkInformation.Ping).SendPingAsync($ip, 800) } catch { } }
try { [void][Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($pings.Values), 6000) } catch { }
$vivos = @{}
foreach ($ip in $ips) {
    $t = $pings[$ip]
    if ($t -and $t.IsCompleted -and -not $t.IsFaulted -and "$($t.Result.Status)" -eq 'Success') { $vivos[$ip] = [int]$t.Result.RoundtripTime }
}
# tabela ARP: encontra também os PCs que bloqueiam ping (firewall)
$macs = @{}
foreach ($n in @(Get-NetNeighbor -AddressFamily IPv4 -ErrorAction SilentlyContinue)) {
    $ipn = [string]$n.IPAddress
    if ($ipn -like "$base.*" -and $ipn -ne "$base.255" -and $n.LinkLayerAddress -and $n.LinkLayerAddress -notmatch '^(00-){5}00$|^FF-FF' -and "$($n.State)" -ne 'Unreachable') {
        $macs[$ipn] = [string]$n.LinkLayerAddress
        if (-not $vivos.ContainsKey($ipn)) { $vivos[$ipn] = -1 }
    }
}
if (-not $vivos.ContainsKey($meuIp)) { $vivos[$meuIp] = 0 }
$lista = @($vivos.Keys)
$dns = @{}
foreach ($ip in $lista) { try { $dns[$ip] = [Net.Dns]::GetHostEntryAsync($ip) } catch { } }
try { [void][Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($dns.Values), 3000) } catch { }
$portas = 3389, 445, 5985, 9100, 80
$conn = @{}
foreach ($ip in $lista) { foreach ($pt in $portas) { try { $cl = New-Object Net.Sockets.TcpClient; $conn["$ip|$pt"] = @{ C = $cl; T = $cl.ConnectAsync($ip, $pt) } } catch { } } }
Start-Sleep -Milliseconds 1800
foreach ($ip in $lista) {
    $abertas = @()
    foreach ($pt in $portas) {
        $x = $conn["$ip|$pt"]
        if ($x) { if ($x.T.IsCompleted -and -not $x.T.IsFaulted -and $x.C.Connected) { $abertas += $pt }; try { $x.C.Close() } catch { } }
    }
    $nome = ''
    $d = $dns[$ip]
    if ($d -and $d.IsCompleted -and -not $d.IsFaulted) { try { $nome = ($d.Result.HostName -split '\.')[0] } catch { } }
    if ($ip -eq $meuIp) { $nome = $env:COMPUTERNAME }
    $tipo = if ($ip -eq $gw) { 'Roteador / gateway' } elseif ($ip -eq $meuIp) { 'Este computador' } elseif ($abertas -contains 9100) { 'Impressora' } elseif ($abertas -contains 445 -or $abertas -contains 3389 -or $abertas -contains 5985) { 'Computador Windows' } elseif ($abertas -contains 80) { 'Equipamento com página web' } else { 'Dispositivo' }
    [pscustomobject]@{
        IP = $ip; Ord = [int](($ip -split '\.')[3]); Nome = $(if ($nome -and $nome -ne $ip) { $nome } else { '-' }); Tipo = $tipo
        MAC = $(if ($macs[$ip]) { $macs[$ip] } else { '' }); Ping = $(if ($vivos[$ip] -gt 0) { "$($vivos[$ip]) ms" } elseif ($vivos[$ip] -eq 0) { '< 1 ms' } else { 'bloqueado' })
        RDP = $(if ($abertas -contains 3389) { 'sim' } else { '' }); Pastas = $(if ($abertas -contains 445) { 'sim' } else { '' })
        WinRM = $(if ($abertas -contains 5985) { 'sim' } else { '' }); Impressora = $(if ($abertas -contains 9100) { 'sim' } else { '' }); Web = $(if ($abertas -contains 80) { 'sim' } else { '' })
    }
}
'@
function Show-NetworkMap {
    Show-GridWindow @{
        Title = 'Mapa da rede'; Key = 'IP'; Code = $NetCode; Interval = 0; SortProp = 'Ord'; SortDesc = $false
        Cols = @(
            @{ T = 'IP'; P = 'IP'; W = 110; S = 'Ord' }, @{ T = 'Nome'; P = 'Nome'; W = 170 }, @{ T = 'Tipo'; P = 'Tipo'; W = 190 }, @{ T = 'MAC'; P = 'MAC'; W = 140 },
            @{ T = 'Ping'; P = 'Ping'; W = 80 }, @{ T = 'Área Remota'; P = 'RDP'; W = 90 }, @{ T = 'Pastas'; P = 'Pastas'; W = 65 }, @{ T = 'Diag. remoto'; P = 'WinRM'; W = 95 }, @{ T = 'Impressora'; P = 'Impressora'; W = 85 })
        Color = { param($r) if ($r.Tipo -eq 'Este computador') { $C.Cyan } elseif ($r.Tipo -eq 'Computador Windows') { $C.Green } elseif ($r.Tipo -eq 'Impressora') { $C.Amber } else { $null } }
        Status = { param($todos) '{0} dispositivos   •   {1} computadores Windows   •   {2} impressoras   •   rede {3}.0/24   •   selecione um item e use os botões' -f $todos.Count, @($todos | Where-Object { $_.Tipo -eq 'Computador Windows' }).Count, @($todos | Where-Object { $_.Tipo -eq 'Impressora' }).Count, (($todos | Select-Object -First 1).IP -replace '\.\d+$', '') }
        Buttons = @(
            @{ T = 'Área de Trabalho Remota'; Color = $C.Accent; Do = { param($g1, $row) if ($row) { Open-Rdp $(if ($row.Nome -ne '-') { $row.Nome } else { $row.IP }) } } },
            @{ T = 'AnyDesk'; Color = $C.Border; Do = { param($g1, $row) Connect-AnyDeskPrompt } },
            @{ T = 'Verificar saúde (à distância)'; Color = $C.Green; Do = { param($g1, $row) Invoke-RemoteHealth $row } },
            @{ T = 'Abrir C$'; Color = $C.Border; Do = { param($g1, $row) if ($row) { Start-Process explorer.exe ('\\' + $row.IP + '\c$') } } },
            @{ T = 'Pastas'; Color = $C.Border; Do = { param($g1, $row) if ($row) { Start-Process explorer.exe ('\\' + $row.IP) } } },
            @{ T = 'Página web'; Color = $C.Border; Do = { param($g1, $row) if ($row) { Start-Process ('http://' + $row.IP) } } },
            @{ T = 'Procurar arquivos aqui'; Color = $C.Border; Do = { param($g1, $row) if ($row) { $alvo = if ($row.Nome -ne '-') { $row.Nome } else { $row.IP }; $g1.Form.Close(); Start-FileSearch $alvo } } })
    }
}

# ------------------------------------------------------------------ assistente de limpeza e janelas de aviso
$Novidades = [ordered]@{
    '2.9' = @(
        'Cards das ferramentas em 3 colunas: título e descrição aparecem inteiros.',
        'Nota de saúde com rótulos curtos (Excelente, Bom, Atenção, Crítico).',
        'Gerenciador de processos muito mais leve (não pesa mais na CPU).',
        'Sobre > Gerar instalador para usuários (.exe): cria o Instalar-TM-TECH.exe para enviar a quem for usar.'
    )
    '2.8' = @(
        'Assistente de limpeza: ao abrir, o TM TECH analisa o PC e oferece limpar temporários, cache do Chrome e do Edge, Windows Update, Otimização de Entrega, relatórios de erro e a Lixeira.',
        'O assistente pode falar as mensagens em voz alta (dá para desligar).',
        'Janela de novidades depois de cada atualização e janela "Nova versão disponível" com as notas da versão.',
        'Procurar arquivos pelo nome neste PC, nas unidades de rede e nos computadores da rede (também pelo Mapa da rede).'
    )
    '2.7' = @(
        'Acesso remoto: mapa da rede, AnyDesk, Área de Trabalho Remota e verificação de saúde à distância.',
        'Relatório Antes x Depois da otimização em PDF.',
        'Nome do PC e usuário em destaque e barra de progresso com porcentagem.'
    )
}
$Script:ModalOpen = $false
function Show-InfoDialog([string]$Title, [string]$Headline, [string[]]$Items, [string]$OkText = 'OK', [string]$CancelText = '', [int]$Glyph = 0xE789) {
    $Script:ModalOpen = $true
    $dlg = New-Object Windows.Forms.Form
    $dlg.Text = $Title
    $dlg.FormBorderStyle = 'FixedDialog'; $dlg.MaximizeBox = $false; $dlg.MinimizeBox = $false
    $dlg.StartPosition = 'CenterScreen'
    $dlg.ClientSize = [Drawing.Size]::new((px 560), (px 120) + (px 46) * [Math]::Max(1, $Items.Count) + (px 60))
    $dlg.BackColor = $C.Side; $dlg.ForeColor = $C.White; $dlg.Font = $F.Label
    $dlg.TopMost = $true
    try { $dlg.Icon = $form.Icon } catch { }
    $topo = New-Object Windows.Forms.Panel
    $topo.Dock = 'Top'; $topo.Height = px 90
    $topo.Tag = @{ Head = $Headline; Glyph = (G $Glyph) }
    Set-DoubleBuffer $topo
    $topo.Add_Paint({
            param($s, $e)
            $g = $e.Graphics
            $g.Clear($C.Side)
            Draw-Text $g $s.Tag.Glyph $F.TileIcon (Rect (px 18) (px 18) (px 48) (px 48)) $C.Cyan $TF_C
            Draw-Text $g $s.Tag.Head $F.TileText (Rect (px 76) (px 14) ($s.Width - (px 92)) (px 64)) $C.White $TF_WRAP
        })
    $lista = New-Object Windows.Forms.Label
    $lista.Location = [Drawing.Point]::new((px 24), (px 96))
    $lista.Size = [Drawing.Size]::new((px 512), (px 46) * [Math]::Max(1, $Items.Count))
    $lista.ForeColor = $C.White
    $lista.Font = $F.Sub
    $lista.Text = (@($Items | ForEach-Object { '•  ' + $_ }) -join "`n`n")
    $ok = New-DlgButton $OkText $C.Accent (px 24) ($dlg.ClientSize.Height - (px 52)) (px 200)
    $ok.DialogResult = 'OK'
    $dlg.Controls.AddRange(@($topo, $lista, $ok))
    $dlg.AcceptButton = $ok
    if ($CancelText) {
        $no = New-DlgButton $CancelText $C.Border (px 236) ($dlg.ClientSize.Height - (px 52)) (px 140)
        $no.DialogResult = 'Cancel'
        $dlg.Controls.Add($no)
        $dlg.CancelButton = $no
    }
    $r = ($dlg.ShowDialog($form) -eq 'OK')
    $dlg.Dispose()
    $Script:ModalOpen = $false
    $r
}
function Show-WhatsNew {
    $ultima = [string]$Config.UltimaVersao
    if (-not $ultima) {
        $bk = Get-ChildItem -LiteralPath $AppDir -Directory -Filter 'backup-*' -ErrorAction SilentlyContinue | Sort-Object Name -Descending | Select-Object -First 1
        if ($bk) { $ultima = $bk.Name -replace '^backup-', '' }
    }
    if ($ultima -eq $AppVersion) { $Config.UltimaVersao = $AppVersion; Save-Config; return }
    $Config.UltimaVersao = $AppVersion
    Save-Config
    if (-not $ultima) { return }
    $itens = @()
    foreach ($v in $Novidades.Keys) { try { if ([version]$v -gt [version]$ultima -and [version]$v -le [version]$AppVersion) { $itens += $Novidades[$v] } } catch { } }
    if (-not $itens.Count) { $itens = @('Melhorias e correções.') }
    [void](Show-InfoDialog "Novidades da versão $AppVersion" "TM TECH atualizado para a versão $AppVersion. Veja o que há de novo:" $itens 'Entendi' '' 0xE789)
    Write-Log 'Novidades exibidas' $AppVersion
}
function Speak-Text([string]$Text) {
    if ($Config.Voz -eq $false) { return }
    try {
        if (-not $Script:Voz) {
            Add-Type -AssemblyName System.Speech
            $Script:Voz = New-Object System.Speech.Synthesis.SpeechSynthesizer
            $pt = $Script:Voz.GetInstalledVoices() | Where-Object { $_.VoiceInfo.Culture.Name -like 'pt*' } | Select-Object -First 1
            if ($pt) { $Script:Voz.SelectVoice($pt.VoiceInfo.Name) }
            $Script:Voz.Rate = 1
        }
        $Script:Voz.SpeakAsyncCancelAll()
        [void]$Script:Voz.SpeakAsync($Text)
    } catch { }
}
$CleanScanCode = @'
$t = Get-CleanTargets
$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
foreach ($k in @($t.Keys)) {
    $i = $t[$k]
    $bytes = [int64]0
    if ($k -eq 'lixeira') {
        try { $sh = New-Object -ComObject Shell.Application; foreach ($it in @($sh.Namespace(10).Items())) { try { $bytes += [int64]$it.Size } catch { } } } catch { }
    } else { foreach ($d in $i.Dirs) { $bytes += (Measure-OldFiles $d 24) } }
    [pscustomobject]@{ Id = $k; Nome = $i.Nome; Bytes = $bytes; Admin = [bool]$i.Admin; Padrao = [bool]$i.Padrao; Aviso = [string]$i.Aviso; Pode = ((-not $i.Admin) -or $admin) }
}
'@
$Script:AssistDone = $false
$Script:HealthReady = $false
$Script:UpdChecked = $false
function Format-Bytes([double]$b) { if ($b -ge 1GB) { '{0:N2} GB' -f ($b / 1GB) } elseif ($b -ge 1MB) { '{0:N0} MB' -f ($b / 1MB) } elseif ($b -gt 0) { '{0:N0} KB' -f ($b / 1KB) } else { '0' } }
function Start-CleanupAssistant([bool]$Manual = $false) {
    if ($Script:Run) { if ($Manual) { [void][Windows.Forms.MessageBox]::Show('Aguarde a ferramenta em execução terminar.', 'TM TECH') }; return }
    $statusLbl.Text = 'Assistente: analisando o que pode ser limpo...'
    Start-BgJob $CleanScanCode @{} {
        param($out, $st)
        $itens = @($out | Where-Object { $_ -and $_.PSObject.Properties['Id'] })
        $statusLbl.Text = 'Pronto.'
        if (-not $itens.Count) { return }
        $total = [double](@($itens | Where-Object { $_.Pode -and $_.Id -ne 'lixeira' }) | Measure-Object Bytes -Sum).Sum
        $nota = $scoreCard.Tag.Score
        if (-not $st.Manual -and $total -lt 300MB -and $nota -ge 85) { return }
        if ($Script:ModalOpen) { return }
        Show-CleanupAssistant $itens $st.Manual
    } @{ Manual = $Manual }
}
function Show-CleanupAssistant($itens, [bool]$Manual) {
    $Script:ModalOpen = $true
    $nome = ($Ctx.User -split '\\')[-1]
    $primeiro = (Get-Culture).TextInfo.ToTitleCase((($nome -split ' ')[0]).ToLower())
    $nota = $scoreCard.Tag.Score
    $total = [double](@($itens | Where-Object { $_.Pode -and $_.Id -ne 'lixeira' }) | Measure-Object Bytes -Sum).Sum
    $avisos = @($Script:HealthChecks | Where-Object { $_.State -ne 'ok' }).Count
    $fala = "Olá, $primeiro! Analisei este computador."
    if ($nota -ge 0) { $fala += " A nota de saúde é $nota de 100" + $(if ($avisos) { ", com $avisos ponto(s) para melhorar." } else { '.' }) }
    $fala += " Encontrei $(Format-Bytes $total) que podem ser limpos com segurança: temporários, cache dos navegadores, Windows Update e mais. Quer que eu faça a limpeza agora?"
    $dlg = New-Object Windows.Forms.Form
    $dlg.Text = 'Assistente TM TECH'
    $dlg.FormBorderStyle = 'FixedDialog'; $dlg.MaximizeBox = $false; $dlg.MinimizeBox = $false
    $dlg.StartPosition = 'CenterScreen'
    $dlg.TopMost = $true
    $dlg.ClientSize = [Drawing.Size]::new((px 620), (px 150) + (px 34) * $itens.Count + (px 96))
    $dlg.BackColor = $C.Side; $dlg.ForeColor = $C.White; $dlg.Font = $F.Label
    try { $dlg.Icon = $form.Icon } catch { }
    $topo = New-Object Windows.Forms.Panel
    $topo.Dock = 'Top'; $topo.Height = px 140
    $topo.Tag = @{ Fala = $fala }
    Set-DoubleBuffer $topo
    $topo.Add_Paint({
            param($s, $e)
            $g = $e.Graphics
            $g.Clear($C.Side)
            $bolha = Rect (px 84) (px 14) ($s.Width - (px 102)) ($s.Height - (px 22))
            Draw-Box $g $bolha $C.Card $C.Cyan (px 12)
            $circ = Rect (px 18) (px 20) (px 52) (px 52)
            $g.SmoothingMode = 'AntiAlias'
            $br = New-Object Drawing.SolidBrush($C.Accent); $g.FillEllipse($br, $circ); $br.Dispose()
            Draw-Text $g (G 0xE99A) $F.TileIcon $circ $C.White $TF_C
            Draw-Text $g 'Assistente TM TECH' $F.Badge (Rect (px 14) (px 76) (px 64) (px 30)) $C.Cyan $TF_CW
            Draw-Text $g $s.Tag.Fala $F.Sub (Rect ($bolha.X + (px 14)) ($bolha.Y + (px 10)) ($bolha.Width - (px 28)) ($bolha.Height - (px 20))) $C.White $TF_WRAP
        })
    $dlg.Controls.Add($topo)
    $lblTotal = New-Object Windows.Forms.Label
    $lblTotal.AutoSize = $true
    $lblTotal.Font = $F.TileText
    $lblTotal.ForeColor = $C.Green
    $checks = New-Object System.Collections.ArrayList
    $y = px 150
    foreach ($it in $itens) {
        $cb = New-Object Windows.Forms.CheckBox
        $txt = '{0}  —  {1}' -f $it.Nome, (Format-Bytes $it.Bytes)
        if ($it.Aviso) { $txt += "   ($($it.Aviso))" }
        if (-not $it.Pode) { $txt += '   [precisa do Modo Técnico]' }
        $cb.Text = $txt
        $cb.Tag = $it
        $cb.AutoSize = $true
        $cb.ForeColor = $(if ($it.Id -eq 'lixeira') { $C.Amber } elseif ($it.Pode) { $C.White } else { $C.Muted })
        $cb.Enabled = [bool]$it.Pode
        $cb.Checked = ($it.Pode -and $it.Padrao -and $it.Bytes -gt 0)
        $cb.Location = [Drawing.Point]::new((px 24), $y)
        $cb.Add_CheckedChanged({ Update-CleanTotal })
        [void]$checks.Add($cb)
        $dlg.Controls.Add($cb)
        $y += px 34
    }
    $lblTotal.Location = [Drawing.Point]::new((px 24), $y + (px 4))
    $dlg.Controls.Add($lblTotal)
    $Script:CleanChecks = $checks
    $Script:CleanTotalLbl = $lblTotal
    Update-CleanTotal
    $ok = New-DlgButton 'Limpar agora' $C.Green (px 24) ($dlg.ClientSize.Height - (px 52)) (px 170)
    $ok.ForeColor = [Drawing.Color]::FromArgb(10, 30, 15)
    $ok.DialogResult = 'OK'
    $no = New-DlgButton 'Agora não' $C.Border (px 204) ($dlg.ClientSize.Height - (px 52)) (px 120)
    $no.DialogResult = 'Cancel'
    $ckHoje = New-Object Windows.Forms.CheckBox
    $ckHoje.Text = 'Não perguntar hoje'; $ckHoje.AutoSize = $true; $ckHoje.ForeColor = $C.Muted; $ckHoje.Font = $F.ToolDesc
    $ckHoje.Location = [Drawing.Point]::new((px 340), ($dlg.ClientSize.Height - (px 52)))
    $ckVoz = New-Object Windows.Forms.CheckBox
    $ckVoz.Text = 'Falar as mensagens'; $ckVoz.AutoSize = $true; $ckVoz.ForeColor = $C.Muted; $ckVoz.Font = $F.ToolDesc
    $ckVoz.Location = [Drawing.Point]::new((px 340), ($dlg.ClientSize.Height - (px 30)))
    $ckVoz.Checked = ($Config.Voz -ne $false)
    $ckVoz.Add_CheckedChanged({ param($s, $e) $Config.Voz = $s.Checked; Save-Config; if (-not $s.Checked -and $Script:Voz) { try { $Script:Voz.SpeakAsyncCancelAll() } catch { } } })
    $dlg.Controls.AddRange(@($ok, $no, $ckHoje, $ckVoz))
    $dlg.AcceptButton = $ok; $dlg.CancelButton = $no
    $dlg.Add_Shown({ Speak-Text $fala })
    $r = $dlg.ShowDialog($form)
    $ids = @($checks | Where-Object { $_.Checked } | ForEach-Object { $_.Tag.Id })
    if ($ckHoje.Checked) { $Config.AssistDia = (Get-Date -Format 'yyyy-MM-dd'); Save-Config }
    $dlg.Dispose()
    $Script:ModalOpen = $false
    try { if ($Script:Voz) { $Script:Voz.SpeakAsyncCancelAll() } } catch { }
    if ($r -ne 'OK' -or -not $ids.Count) { return }
    if ($ids -contains 'lixeira') {
        $c2 = [Windows.Forms.MessageBox]::Show('A Lixeira será esvaziada e os arquivos dela não poderão ser recuperados. Continuar?', 'Esvaziar Lixeira', 'YesNo', 'Warning')
        if ($c2 -ne 'Yes') { $ids = @($ids | Where-Object { $_ -ne 'lixeira' }) }
    }
    if (-not $ids.Count) { return }
    $task = $Tasks | Where-Object { $_.Name -eq 'Limpeza completa (assistente)' } | Select-Object -First 1
    Show-Section 'limpeza'
    Invoke-Task $task $true $ids
}
function Update-CleanTotal {
    $soma = [double](@($Script:CleanChecks | Where-Object { $_.Checked } | ForEach-Object { $_.Tag.Bytes }) | Measure-Object -Sum).Sum
    $Script:CleanTotalLbl.Text = 'Total a liberar: ' + (Format-Bytes $soma)
}
function Invoke-AutoAssistant {
    if ($Script:AssistDone -or -not $Script:HealthReady -or -not $Script:UpdChecked -or $Script:ModalOpen -or -not $btnUpdate.Enabled) { return }
    $Script:AssistDone = $true
    if ($Config.AssistDia -eq (Get-Date -Format 'yyyy-MM-dd')) { return }
    if ($Config.AssistAuto -eq $false) { return }
    Start-CleanupAssistant $false
}

# ------------------------------------------------------------------ busca de arquivos (este PC, unidades de rede e PCs da rede)
function Get-NetShares([string]$Computer) {
    $roots = @()
    try {
        $saida = @(net.exe view "\\$Computer" /all 2>$null)
        foreach ($ln in $saida) {
            if ($ln -match '^(\S.*?)\s{2,}(Disco|Disk)\b') {
                $sh = $Matches[1].Trim()
                if ($sh -notmatch '^(ADMIN\$|IPC\$|print\$)$') { $roots += "\\$Computer\$sh" }
            }
        }
    } catch { }
    if ($IsAdmin -and -not ($roots -match '\\c\$$')) { $roots += "\\$Computer\c$" }
    @($roots | Select-Object -Unique)
}
function Start-FileSearch([string]$Computer = '') {
    $nome = [Microsoft.VisualBasic.Interaction]::InputBox('Nome (ou parte do nome) do arquivo. Pode usar * e ? (ex.: orçamento, *.pdf, relatorio*2025*)', 'Procurar arquivos', '')
    $nome = "$nome".Trim()
    if (-not $nome) { return }
    $roots = @()
    if ($Computer) {
        $roots = Get-NetShares $Computer
        if (-not $roots.Count) { [void][Windows.Forms.MessageBox]::Show("Nenhuma pasta compartilhada acessível em $Computer.`nNo Modo Técnico, com conta de administrador do domínio, o C$ também é pesquisado.", 'Procurar arquivos'); return }
    } else {
        $opcoes = @('Este computador (todas as unidades)', 'Pastas do usuário logado', 'Unidades de rede mapeadas', 'Um computador da rede (nome ou IP)', 'Uma pasta específica (caminho)')
        $onde = Show-PickDialog 'Procurar arquivos' "Onde procurar '$nome'?" $opcoes
        if (-not $onde) { return }
        switch ($onde) {
            'Este computador (todas as unidades)' { $roots = @([IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq 'Fixed' -and $_.IsReady } | ForEach-Object { $_.RootDirectory.FullName }) }
            'Pastas do usuário logado' { $roots = @($Ctx.Profile) }
            'Unidades de rede mapeadas' {
                $roots = @(Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue | Where-Object { $_.DisplayRoot -like '\\*' } | ForEach-Object { $_.Root })
                if (-not $roots.Count) { [void][Windows.Forms.MessageBox]::Show('Nenhuma unidade de rede mapeada para o usuário que executa o painel.', 'Procurar arquivos'); return }
            }
            'Um computador da rede (nome ou IP)' {
                $pc = [Microsoft.VisualBasic.Interaction]::InputBox('Nome ou IP do computador (ex.: PC-FINANCEIRO ou 192.168.1.50)', 'Procurar arquivos', '')
                if ("$pc".Trim() -notmatch '^[\w.\-]+$') { return }
                $roots = Get-NetShares "$pc".Trim()
                if (-not $roots.Count) { [void][Windows.Forms.MessageBox]::Show("Nenhuma pasta compartilhada acessível em $pc.", 'Procurar arquivos'); return }
            }
            default {
                $dlg = New-Object Windows.Forms.FolderBrowserDialog
                $dlg.Description = 'Escolha a pasta (pode ser de rede, ex.: \\SERVIDOR\Arquivos)'
                if ($dlg.ShowDialog($form) -eq 'OK') { $roots = @($dlg.SelectedPath) }
                $dlg.Dispose()
                if (-not $roots.Count) { return }
            }
        }
    }
    $task = $Tasks | Where-Object { $_.Name -eq 'Procurar arquivos (busca)' } | Select-Object -First 1
    Show-Section 'sistema'
    Invoke-Task $task $false @{ Nome = $nome; Roots = $roots }
}

# ------------------------------------------------------------------ gerar instalador .exe para usuários (IExpress do Windows)
$InstallerCode = @'
$ErrorActionPreference = 'Stop'
$dest = Join-Path $env:LOCALAPPDATA 'Programs\TM-Tech'
New-Item -ItemType Directory -Force -Path $dest | Out-Null
$files = 'Painel.ps1', 'TM-Tech.ico', 'Abrir.bat', 'Abrir como administrador.bat', 'Desinstalar.bat', 'LEIA-ME.txt', 'Manual.pdf', 'Tutorial.mp4'
foreach ($name in $files) {
    $src = Join-Path $PSScriptRoot $name
    if (Test-Path -LiteralPath $src) { Copy-Item -LiteralPath $src -Destination $dest -Force }
}
Get-ChildItem -LiteralPath $dest -File | Unblock-File -ErrorAction SilentlyContinue

$ps = Join-Path $env:windir 'System32\WindowsPowerShell\v1.0\powershell.exe'
$painel = Join-Path $dest 'Painel.ps1'
$w = New-Object -ComObject WScript.Shell
foreach ($folder in @([Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('Programs'))) {
    # remove atalhos de versões anteriores
    foreach ($old in 'TM TECH 2.0 Premium.lnk', 'TM TECH Premium (Administrador).lnk', 'TM TECH Premium.lnk') {
        Remove-Item -LiteralPath (Join-Path $folder $old) -ErrorAction SilentlyContinue
    }
    # um único atalho: abre sem a janela do PowerShell e pergunta o modo (Técnico ou Consulta)
    $link = $w.CreateShortcut((Join-Path $folder 'TM TECH Premium.lnk'))
    $link.TargetPath = $ps
    $link.Arguments = ('-NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File "{0}"' -f $painel)
    $link.WorkingDirectory = $dest
    $link.IconLocation = (Join-Path $dest 'TM-Tech.ico') + ',0'
    $link.WindowStyle = 7
    $link.Description = 'TM TECH - Central de Suporte TI'
    $link.Save()
}
Write-Host ''
Write-Host 'TM TECH instalado em:' $dest
Write-Host 'Atalho "TM TECH Premium" criado na Area de Trabalho e no menu Iniciar.'
Write-Host 'Ao abrir, escolha: Modo Tecnico (administrador) ou Modo Consulta.'
'@
$BuildExeCode = @'
$tmp = Join-Path $env:TEMP ('TMTech-Exe-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $tmp | Out-Null
foreach ($a in 'Painel.ps1', 'TM-Tech.ico', 'Abrir.bat', 'Abrir como administrador.bat', 'Desinstalar.bat', 'LEIA-ME.txt') {
    $src = Join-Path $SrcDir $a
    if (Test-Path -LiteralPath $src) { Copy-Item -LiteralPath $src -Destination $tmp }
}
[IO.File]::WriteAllText((Join-Path $tmp 'Instalar.ps1'), $InstCode, (New-Object Text.UTF8Encoding($true)))
$nomes = @(Get-ChildItem -LiteralPath $tmp -File | ForEach-Object { $_.Name })
$sed = Join-Path $tmp 'instalador.sed'
$l = New-Object System.Collections.ArrayList
foreach ($x in '[Version]', 'Class=IEXPRESS', 'SEDVersion=3', '[Options]', 'PackagePurpose=InstallApp', 'ShowInstallProgramWindow=0', 'HideExtractAnimation=1', 'UseLongFileName=1', 'InsideCompressed=0', 'CAB_FixedSize=0', 'CAB_ResvCodeSigning=0', 'RebootMode=N',
    'InstallPrompt=%InstallPrompt%', 'DisplayLicense=%DisplayLicense%', 'FinishMessage=%FinishMessage%', 'TargetName=%TargetName%', 'FriendlyName=%FriendlyName%', 'AppLaunched=%AppLaunched%', 'PostInstallCmd=%PostInstallCmd%', 'AdminQuietInstCmd=%AdminQuietInstCmd%', 'UserQuietInstCmd=%UserQuietInstCmd%', 'SourceFiles=SourceFiles', '[Strings]',
    'InstallPrompt=', 'DisplayLicense=', 'FinishMessage=TM TECH instalado! Use o atalho TM TECH Premium na Area de Trabalho.', "TargetName=$Dest", "FriendlyName=TM TECH $Ver Premium - Instalador",
    'AppLaunched=powershell.exe -NoProfile -ExecutionPolicy Bypass -File Instalar.ps1', 'PostInstallCmd=<None>', 'AdminQuietInstCmd=', 'UserQuietInstCmd=') { [void]$l.Add($x) }
for ($i = 0; $i -lt $nomes.Count; $i++) { if ($nomes[$i] -ne 'instalador.sed') { [void]$l.Add(('FILE{0}="{1}"' -f $i, $nomes[$i])) } }
[void]$l.Add('[SourceFiles]'); [void]$l.Add("SourceFiles0=$tmp\"); [void]$l.Add('[SourceFiles0]')
for ($i = 0; $i -lt $nomes.Count; $i++) { if ($nomes[$i] -ne 'instalador.sed') { [void]$l.Add(('%FILE{0}%=' -f $i)) } }
[IO.File]::WriteAllLines($sed, [string[]]$l, [Text.Encoding]::Default)
Remove-Item -LiteralPath $Dest -Force -ErrorAction SilentlyContinue
$p = Start-Process -FilePath "$env:windir\System32\iexpress.exe" -ArgumentList ('/N /Q "{0}"' -f $sed) -Wait -PassThru -WindowStyle Hidden
Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
if (Test-Path -LiteralPath $Dest) { 'ok' } else { 'O IExpress não gerou o arquivo (código ' + $p.ExitCode + ').' }
'@
function New-InstallerExe {
    $dest = Join-Path ([Environment]::GetFolderPath('Desktop')) ("Instalar-TM-TECH-$AppVersion.exe")
    $statusLbl.Text = 'Gerando o instalador .exe...'
    Start-BgJob $BuildExeCode @{ SrcDir = $AppDir; Dest = $dest; InstCode = $InstallerCode; Ver = $AppVersion } {
        param($out, $st)
        $r = [string](@($out) | Select-Object -Last 1)
        if ($r -eq 'ok') {
            $statusLbl.Text = "Instalador gerado: $($st.Dest)"
            Write-Log 'Instalador .exe gerado' $st.Dest
            [void][Windows.Forms.MessageBox]::Show("Instalador criado na Área de Trabalho:`n$([IO.Path]::GetFileName($st.Dest))`n`nEnvie esse arquivo para o usuário. Ele dá dois cliques e o TM TECH é instalado com o atalho e a atualização automática.`n`nNa primeira vez o Windows pode mostrar 'O Windows protegeu o computador': clique em Mais informações > Executar assim mesmo.", 'TM TECH', 'OK', 'Information')
            Start-Process explorer.exe -ArgumentList ('/select,"{0}"' -f $st.Dest)
        } else {
            $statusLbl.Text = 'Não foi possível gerar o instalador.'
            [void][Windows.Forms.MessageBox]::Show("Não foi possível gerar o instalador:`n$r", 'TM TECH', 'OK', 'Warning')
        }
    } @{ Dest = $dest }
}

function Show-About {
    $rtb.Clear()
    Write-Console "=== TM TECH $AppVersion PREMIUM - CENTRAL DE SUPORTE TI ==="
    Write-Console 'Automação, diagnóstico e manutenção para o seu ambiente de TI.' $C.White
    Write-Console ''
    Write-Console ('{0,-26}: {1}' -f 'Desenvolvido por', 'Túlio Moura - TI | Suporte | Infraestrutura') $C.White
    Write-Console ('{0,-26}: {1}' -f 'Instagram', '@tuliomoura7') $C.White
    Write-Console ('{0,-26}: {1}' -f 'WhatsApp', '(37) 99145-0502') $C.White
    Write-Console ''
    Write-Console '=== ESTA MÁQUINA ==='
    Write-Console ('{0,-26}: {1}' -f 'Computador', $env:COMPUTERNAME) $C.White
    Write-Console ('{0,-26}: {1}' -f 'Windows', $OsName) $C.White
    Write-Console ('{0,-26}: {1}' -f 'Usuário logado', $Ctx.User) $C.White
    Write-Console ('{0,-26}: {1}' -f 'Perfil usado nas limpezas', $Ctx.Profile) $C.White
    Write-Console ('{0,-26}: {1}' -f 'Painel executado por', "$($Ctx.Runner) (admin: $IsAdmin)") $C.White
    Write-Console ('{0,-26}: {1}' -f 'Pasta de dados e log', $DataDir) $C.White
    Write-Console ''
    Write-Console ('{0,-26}: {1}' -f 'Modo', $(if ($IsAdmin) { 'Técnico (administrador)' } else { 'Consulta (usuário comum)' })) $C.White
    Write-Console ''
    Write-Console '>>> Use somente em computadores que você administra. Ações que alteram o sistema pedem confirmação e ficam no histórico.'
}

# ------------------------------------------------------------------ execução em segundo plano
$Script:Run = $null
function Set-Busy([bool]$busy) {
    if ($busy) { $animTimer.Start() } else { $animTimer.Stop() }
    $busyBar.Invalidate()
    $btnCancel.Enabled = $busy
    $form.Cursor = $(if ($busy) { [Windows.Forms.Cursors]::AppStarting } else { [Windows.Forms.Cursors]::Default })
}
function Restart-Elevated {
    if ($Script:Run) { [void][Windows.Forms.MessageBox]::Show('Aguarde a tarefa atual terminar ou cancele.', 'TM TECH'); return }
    try {
        Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -ArgumentList $LaunchArgs
        $form.Close()
    } catch { [void][Windows.Forms.MessageBox]::Show('A elevação foi cancelada.', 'TM TECH') }
}
function Invoke-Task($task, [bool]$Recheck = $false, $Preset = $null) {
    if ($task.Ui) {
        try { & $task.Code; Write-Log $task.Name 'Aberto'; if ($task.Name -notmatch 'atendimento') { Add-AtendAction $task.Name 'Aberto' 0 } } catch { [void][Windows.Forms.MessageBox]::Show("Não foi possível abrir: $($_.Exception.Message)", 'TM TECH', 'OK', 'Warning') }
        return
    }
    if ($Script:Run) { [void][Windows.Forms.MessageBox]::Show("Já existe uma tarefa em execução: $($Script:Run.Name).`nAguarde ou clique em Cancelar.", 'TM TECH'); return }
    if ($task.Admin -and -not $IsAdmin) {
        $r = [Windows.Forms.MessageBox]::Show("'$($task.Name)' exige administrador.`n`nReabrir o TM TECH como administrador agora?", 'Requer administrador', 'YesNo', 'Information')
        if ($r -eq 'Yes') { Restart-Elevated }
        return
    }
    if ($task.Confirm -and $null -eq $Preset) {
        $r = [Windows.Forms.MessageBox]::Show("$($task.Name)`n`n$($task.Desc)`n`nUsuário logado: $($Ctx.User)`n`nDeseja continuar?", 'Confirmação', 'YesNo', 'Warning')
        if ($r -ne 'Yes') { return }
    }
    $inputValue = $Preset
    if ($task.Ask -and $null -eq $Preset) { $inputValue = & $task.Ask; if ($null -eq $inputValue) { return } }

    $rtb.Clear()
    $Script:LastBlank = $false
    Write-Console ('>>> ' + $task.Name + '   [' + (Get-Date -Format 'dd/MM/yyyy HH:mm:ss') + ']')
    Write-Console ''

    $rs = [runspacefactory]::CreateRunspace()
    $rs.Open()
    $rs.SessionStateProxy.SetVariable('P', $Ctx.Profile)
    $rs.SessionStateProxy.SetVariable('U', $Ctx.User)
    $rs.SessionStateProxy.SetVariable('D', $DataDir)
    $rs.SessionStateProxy.SetVariable('In', $inputValue)
    $rs.SessionStateProxy.SetVariable('AtendDir', $AtendDir)
    $ps = [powershell]::Create()
    $ps.Runspace = $rs
    [void]$ps.AddScript($Shared + "`n" + $Prelude + "`n& {`n" + $task.Code.ToString() + $Suffix)
    $inCol = New-Object 'System.Management.Automation.PSDataCollection[psobject]'
    $inCol.Complete()
    $outCol = New-Object 'System.Management.Automation.PSDataCollection[psobject]'
    $handle = $ps.BeginInvoke($inCol, $outCol)
    $Script:Run = [pscustomobject]@{ Name = $task.Name; PS = $ps; RS = $rs; Handle = $handle; Out = $outCol; Watch = [Diagnostics.Stopwatch]::StartNew(); Cancelled = $false; Recheck = $Recheck; Pdf = $task.Pdf; Pct = -1; Step = ''; TrackPct = ($task.Name -match 'SFC|DISM|Reparo|Limpeza de componentes|Verificar o disco') }
    Set-Busy $true
    $statusLbl.Text = "Executando: $($task.Name) ..."
    $runTimer.Start()
}
function Complete-Task {
    $run = $Script:Run
    $runTimer.Stop()
    foreach ($o in $run.Out.ReadAll()) { Write-Console ([string]$o) }
    $status = 'Concluído'
    try { [void]$run.PS.EndInvoke($run.Handle) } catch { if (-not $run.Cancelled) { $ex = $_.Exception; if ($ex.InnerException) { $ex = $ex.InnerException }; Write-Console ('[!] ' + $ex.Message); $status = 'Erro' } }
    foreach ($er in $run.PS.Streams.Error) { Write-Console ('[!] ' + $er.Exception.Message) }
    if ($run.Cancelled) { $status = 'Cancelado' }
    $secs = [Math]::Round($run.Watch.Elapsed.TotalSeconds, 1)
    Write-Console ''
    Write-Console ('>>> ' + $status + ' em ' + $secs + ' s')
    try { $run.PS.Dispose(); $run.RS.Dispose() } catch { }
    Write-Log $run.Name $status "($secs s)"
    Add-AtendAction $run.Name $status $secs (Get-ConsoleSummary)
    $statusLbl.Text = "$status : $($run.Name) ($secs s)"
    $Script:Run = $null
    Set-Busy $false
    if ($run.Pdf -and $status -eq 'Concluído') { Export-ConsolePdf $run.Name }
    if ($run.Recheck -and -not $run.Cancelled) { Start-HealthCheck }
}
function Stop-CurrentTask {
    $run = $Script:Run
    if (-not $run) { return }
    $run.Cancelled = $true
    $statusLbl.Text = "Cancelando: $($run.Name) ..."
    $tools = 'sfc.exe', 'dism.exe', 'dismhost.exe', 'chkdsk.exe', 'ping.exe', 'cscript.exe', 'pnputil.exe', 'netsh.exe', 'ipconfig.exe', 'powercfg.exe', 'dsregcmd.exe', 'route.exe'
    try {
        # procura os programas abertos pela tarefa (filhos e netos deste painel)
        $all = @(Get-CimInstance Win32_Process)
        $seen = @{ ([int]$PID) = $true }
        $queue = New-Object System.Collections.Queue
        $queue.Enqueue([int]$PID)
        while ($queue.Count -gt 0) {
            $pai = $queue.Dequeue()
            foreach ($pr in $all) {
                $id = [int]$pr.ProcessId
                if ([int]$pr.ParentProcessId -eq $pai -and -not $seen.ContainsKey($id)) {
                    $seen[$id] = $true
                    $queue.Enqueue($id)
                    if ($tools -contains $pr.Name.ToLower()) { Stop-Process -Id $id -Force -ErrorAction SilentlyContinue }
                }
            }
        }
    } catch { }
    try { [void]$run.PS.BeginStop($null, $null) } catch { }
    if ($run.Name -match 'SFC') { Write-Console '[AVISO] O SFC continua rodando no serviço do Windows (TrustedInstaller) até terminar. Isso é normal e seguro.' }
}
$runTimer = New-Object Windows.Forms.Timer
$runTimer.Interval = 250
$runTimer.Add_Tick({
    $run = $Script:Run
    if (-not $run) { $runTimer.Stop(); return }
    $lines = $run.Out.ReadAll()
    if ($lines.Count) {
        $rtb.SuspendLayout()
        foreach ($o in $lines) {
            $ln = [string]$o
            Write-Console $ln
            if ($run.TrackPct -and $ln -match '(\d{1,3})(?:[.,]\d)?\s*%') { $v = [int]$Matches[1]; if ($v -le 100) { $run.Pct = $v } }
            if ($ln -match '^=== (.+?) =+$') { $run.Step = $Matches[1] }
        }
        $rtb.ResumeLayout()
    }
    if (-not $run.Cancelled) {
        $extra = if ($run.Pct -ge 0) { "   •   $($run.Pct)%" } elseif ($run.Step) { "   •   $($run.Step.ToLower())" } else { '' }
        $statusLbl.Text = ('Executando: {0} ...  {1:mm\:ss}{2}' -f $run.Name, $run.Watch.Elapsed, $extra)
    }
    if ($run.Handle.IsCompleted) { Complete-Task }
})

# ------------------------------------------------------------------ trabalhos em segundo plano (sem travar a janela)
$Script:BgJobs = New-Object System.Collections.ArrayList
$bgTimer = New-Object Windows.Forms.Timer
$bgTimer.Interval = 200
$bgTimer.Add_Tick({
    foreach ($job in @($Script:BgJobs)) {
        if (-not $job.Handle.IsCompleted) { continue }
        [void]$Script:BgJobs.Remove($job)
        $out = $null
        try { $out = $job.PS.EndInvoke($job.Handle) } catch { }
        try { $job.PS.Dispose() } catch { }
        if ($job.OwnRS) { try { $job.RS.Dispose() } catch { } }
        try { & $job.OnDone $out $job.State } catch { try { Write-Log 'Erro interno (segundo plano)' $_.Exception.Message } catch { } }
    }
    if ($Script:BgJobs.Count -eq 0) { $bgTimer.Stop() }
})
function Start-BgJob([string]$Code, [hashtable]$Vars, [scriptblock]$OnDone, $State = $null, $Runspace = $null) {
    $own = $false
    $rs = $Runspace
    $body = $Code
    if (-not $rs) {
        $rs = [runspacefactory]::CreateRunspace()
        $rs.ApartmentState = 'STA'
        $rs.Open()
        $own = $true
        $body = $Shared + "`n" + $Prelude + "`n" + $Code
    }
    $rs.SessionStateProxy.SetVariable('P', $Ctx.Profile)
    $rs.SessionStateProxy.SetVariable('U', $Ctx.User)
    $rs.SessionStateProxy.SetVariable('D', $DataDir)
    if ($Vars) { foreach ($key in $Vars.Keys) { $rs.SessionStateProxy.SetVariable($key, $Vars[$key]) } }
    $ps = [powershell]::Create()
    $ps.Runspace = $rs
    [void]$ps.AddScript($body)
    $job = [pscustomobject]@{ PS = $ps; RS = $rs; OwnRS = $own; Handle = $ps.BeginInvoke(); OnDone = $OnDone; State = $State }
    [void]$Script:BgJobs.Add($job)
    if (-not $bgTimer.Enabled) { $bgTimer.Start() }
}

# ------------------------------------------------------------------ teste de conexão TCP
function Show-TcpDialog {
    $dlg = New-Object Windows.Forms.Form
    $dlg.Text = 'Teste de Conectividade (TCP)'
    $dlg.FormBorderStyle = 'FixedDialog'
    $dlg.MaximizeBox = $false; $dlg.MinimizeBox = $false
    $dlg.StartPosition = 'CenterParent'
    $dlg.ClientSize = [Drawing.Size]::new((px 560), (px 340))
    $dlg.BackColor = $C.Side
    $dlg.ForeColor = $C.White
    $dlg.Font = $F.Label
    try { $dlg.Icon = $form.Icon } catch { }

    $lblS = New-Object Windows.Forms.Label; $lblS.Text = 'Servidores salvos:'; $lblS.Location = [Drawing.Point]::new((px 20), (px 22)); $lblS.AutoSize = $true
    $cbSaved = New-Object Windows.Forms.ComboBox; $cbSaved.DropDownStyle = 'DropDownList'; $cbSaved.Location = [Drawing.Point]::new((px 160), (px 18)); $cbSaved.Width = px 380
    $lblH = New-Object Windows.Forms.Label; $lblH.Text = 'IP / Servidor:'; $lblH.Location = [Drawing.Point]::new((px 20), (px 64)); $lblH.AutoSize = $true
    $txtHost = New-Object Windows.Forms.TextBox; $txtHost.Location = [Drawing.Point]::new((px 160), (px 60)); $txtHost.Width = px 250
    $lblP = New-Object Windows.Forms.Label; $lblP.Text = 'Porta:'; $lblP.Location = [Drawing.Point]::new((px 20), (px 104)); $lblP.AutoSize = $true
    $cbPort = New-Object Windows.Forms.ComboBox; $cbPort.DropDownStyle = 'DropDown'; $cbPort.Location = [Drawing.Point]::new((px 160), (px 100)); $cbPort.Width = px 250
    foreach ($pt in '1433 - SQL Server', '1521 - Oracle (ERP)', '3306 - MySQL', '5432 - PostgreSQL', '3389 - Área de Trabalho Remota', '445 - Pasta compartilhada (SMB)', '443 - HTTPS', '80 - HTTP', '9100 - Impressora (RAW)', '8080 - Web / API') { [void]$cbPort.Items.Add($pt) }
    $cbPort.Text = '1433 - SQL Server'

    $btnTest = New-Object Windows.Forms.Button; $btnTest.Text = 'Testar'; $btnTest.FlatStyle = 'Flat'; $btnTest.FlatAppearance.BorderSize = 0
    $btnTest.BackColor = $C.Accent; $btnTest.ForeColor = $C.White; $btnTest.Font = $F.ToolName
    $btnTest.Location = [Drawing.Point]::new((px 425), (px 59)); $btnTest.Size = [Drawing.Size]::new((px 115), (px 66))
    $btnSave = New-Object Windows.Forms.Button; $btnSave.Text = 'Salvar na lista'; $btnSave.FlatStyle = 'Flat'; $btnSave.FlatAppearance.BorderColor = $C.Border
    $btnSave.ForeColor = $C.White; $btnSave.Font = $F.ToolDesc; $btnSave.Location = [Drawing.Point]::new((px 425), (px 132)); $btnSave.Size = [Drawing.Size]::new((px 115), (px 28))

    $result = New-Object Windows.Forms.Panel
    $result.Location = [Drawing.Point]::new((px 20), (px 172)); $result.Size = [Drawing.Size]::new((px 520), (px 150))
    $result.Tag = @{ State = 'none'; Title = 'Informe o servidor e a porta e clique em Testar.'; Msg = 'Ex.: servidor SQL na porta 1433 ou Oracle do ERP na porta 1521. O teste não acessa dados, só verifica a comunicação.' }
    Set-DoubleBuffer $result
    $result.Add_Paint({
        param($s, $e)
        $g = $e.Graphics; $t = $s.Tag
        $g.Clear($C.Side)
        switch ($t.State) {
            'ok'   { $fill = [Drawing.Color]::FromArgb(14, 60, 40); $bd = $C.Green; $glyph = G 0xE930; $gc = $C.Green }
            'fail' { $fill = [Drawing.Color]::FromArgb(70, 20, 24); $bd = $C.Red; $glyph = G 0xEA39; $gc = $C.Red }
            'run'  { $fill = $C.Card; $bd = $C.Cyan; $glyph = G 0xE895; $gc = $C.Cyan }
            default { $fill = $C.Card; $bd = $C.Border; $glyph = G 0xE946; $gc = $C.Cyan }
        }
        Draw-Box $g (Rect 1 1 ($s.Width - 3) ($s.Height - 3)) $fill $bd (px 10)
        Draw-Text $g $glyph $F.TileIcon (Rect (px 10) (px 14) (px 50) (px 50)) $gc $TF_C
        Draw-Text $g $t.Title $F.ToolName (Rect (px 66) (px 16) ($s.Width - (px 80)) (px 44)) $C.White $TF_WRAP
        Draw-Text $g $t.Msg $F.ToolDesc (Rect (px 66) (px 62) ($s.Width - (px 80)) ($s.Height - (px 70))) $C.White $TF_WRAP
    })

    $dlg.Controls.AddRange(@($lblS, $cbSaved, $lblH, $txtHost, $lblP, $cbPort, $btnTest, $btnSave, $result))
    $dlg.AcceptButton = $btnTest

    $Script:SavedServers = @(Get-ServerList $ServersFile)
    foreach ($sv in $Script:SavedServers) { [void]$cbSaved.Items.Add(('{0}  ({1}:{2})' -f $sv.Name, $sv.Host, $sv.Port)) }
    $cbSaved.Add_SelectedIndexChanged({
        $sv = $Script:SavedServers[$cbSaved.SelectedIndex]
        if ($sv) {
            $txtHost.Text = $sv.Host
            $match = $null; foreach ($it in $cbPort.Items) { if ($it -like "$($sv.Port) -*") { $match = $it } }
            $cbPort.Text = $(if ($match) { $match } else { [string]$sv.Port })
        }
    })

    $btnTest.Add_Click({
        $h = $txtHost.Text.Trim()
        if ($h -notmatch '^[a-zA-Z0-9._:\-]+$') { [void][Windows.Forms.MessageBox]::Show('Informe um IP ou nome de servidor válido.', 'Teste TCP'); return }
        if ($cbPort.Text -notmatch '^\s*(\d{1,5})') { [void][Windows.Forms.MessageBox]::Show('Informe uma porta válida (1 a 65535).', 'Teste TCP'); return }
        $port = [int]$Matches[1]
        if ($port -lt 1 -or $port -gt 65535) { [void][Windows.Forms.MessageBox]::Show('Porta fora do intervalo 1 a 65535.', 'Teste TCP'); return }
        $btnTest.Enabled = $false
        $result.Tag = @{ State = 'run'; Title = "Testando $h na porta $port ..."; Msg = 'Aguarde alguns segundos. A janela continua respondendo.' }
        $result.Invalidate()
        # o teste roda em segundo plano: a janela não congela enquanto espera o servidor
        Start-BgJob 'Test-Tcp $TcpHost $TcpPort 3000' @{ TcpHost = $h; TcpPort = $port } {
            param($out, $st)
            if ($st.Dlg.IsDisposed) { return }
            $st.Btn.Enabled = $true
            $t = @($out) | Select-Object -First 1
            if (-not $t) { $st.Result.Tag = @{ State = 'fail'; Title = 'Falha no teste'; Msg = 'Não foi possível executar o teste.' }; $st.Result.Invalidate(); return }
            if ($t.Ok) { $st.Result.Tag = @{ State = 'ok'; Title = 'Conexão realizada com sucesso!'; Msg = $t.Msg + "`nIP: $($t.Ip)" } }
            else {
                $titulo = switch ($t.Kind) { 'dns' { 'Nome não encontrado (DNS)' } 'refused' { 'Porta fechada no servidor' } 'timeout' { 'Sem resposta na porta' } default { 'Falha na conexão' } }
                $st.Result.Tag = @{ State = 'fail'; Title = $titulo; Msg = $t.Msg }
            }
            $st.Result.Invalidate()
            Write-Log ('Teste TCP {0}:{1}' -f $st.TcpHost, $st.TcpPort) $(if ($t.Ok) { 'OK' } else { 'FALHA' }) $t.Msg
        } @{ Dlg = $dlg; Btn = $btnTest; Result = $result; TcpHost = $h; TcpPort = $port }
    })
    $btnSave.Add_Click({
        $h = $txtHost.Text.Trim()
        if ($h -notmatch '^[a-zA-Z0-9._:\-]+$' -or $cbPort.Text -notmatch '^\s*(\d{1,5})') { [void][Windows.Forms.MessageBox]::Show('Preencha servidor e porta antes de salvar.', 'TM TECH'); return }
        $port = $Matches[1]
        $nome = [Microsoft.VisualBasic.Interaction]::InputBox('Nome para este servidor (ex.: SQL Produção, Oracle WinThor)', 'Salvar servidor', $h)
        if (-not $nome) { return }
        $nome = $nome -replace ';', ','
        [IO.File]::AppendAllText($ServersFile, ('{0};{1};{2}' -f $nome, $h, $port) + [Environment]::NewLine, [Text.Encoding]::UTF8)
        $Script:SavedServers = @(Get-ServerList $ServersFile)
        [void]$cbSaved.Items.Add(('{0}  ({1}:{2})' -f $nome, $h, $port))
        [void][Windows.Forms.MessageBox]::Show('Servidor salvo na lista.', 'TM TECH')
    })
    [void]$dlg.ShowDialog($form)
    $dlg.Dispose()
}

# ------------------------------------------------------------------ eventos da janela
$metricTimer = New-Object Windows.Forms.Timer
$metricTimer.Interval = 5000
$metricTimer.Add_Tick({ Start-MetricsUpdate; if ($Script:Atend) { Update-AtendButton } })

$form.Add_Shown({
    try { [void][TMTech.Native]::ShowWindow([TMTech.Native]::GetConsoleWindow(), 0) } catch { }
    $form.Refresh()
    Start-MetricsUpdate
    $metricTimer.Start()
    Start-HealthCheck
    try {
        $Script:AnyDeskId = Get-AnyDeskId
        if ($Script:AnyDeskId) { $btnAnyDesk.Text = '  AnyDesk  ' + (Format-AnyDeskId $Script:AnyDeskId) + '  '; $btnAnyDesk.Visible = $true }
    } catch { }
    Update-AtendButton
    Resume-Atendimento
    Start-UpdateCheck $false
    Write-Log 'Painel aberto' "v$AppVersion"
    Show-WhatsNew
    Invoke-AutoAssistant
})
$form.Add_KeyDown({
    param($s, $e)
    if ($e.KeyCode -eq 'F5') { Start-MetricsUpdate; Start-HealthCheck }
    if ($e.KeyCode -eq 'Escape' -and $Script:CurrentSection -ne 'inicio') { Show-Section 'inicio' }
})
$form.Add_FormClosing({
    param($s, $e)
    if ($Script:Run) {
        $r = [Windows.Forms.MessageBox]::Show("A tarefa '$($Script:Run.Name)' ainda está em execução.`nCancelar e sair?", 'TM TECH', 'YesNo', 'Warning')
        if ($r -ne 'Yes') { $e.Cancel = $true; return }
        Stop-CurrentTask
    }
    $metricTimer.Stop()
    $runTimer.Stop()
    $bgTimer.Stop()
})

try {
    [void]$form.ShowDialog()
} catch {
    $msg = "Erro inesperado no TM TECH:`n$($_.Exception.Message)`n`n$($_.ScriptStackTrace)"
    try { [IO.File]::AppendAllText((Join-Path $DataDir 'erro.log'), (Get-Date -Format s) + ' ' + $msg + [Environment]::NewLine, [Text.Encoding]::UTF8) } catch { }
    [void][Windows.Forms.MessageBox]::Show($msg, 'TM TECH', 'OK', 'Error')
} finally {
    try { $metricTimer.Stop(); $bgTimer.Stop() } catch { }
    Exit-AppMutex
    $form.Dispose()
}
