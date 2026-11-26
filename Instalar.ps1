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
