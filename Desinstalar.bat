@echo off
echo Removendo TM TECH (atalhos e programa). O historico em ProgramData\TM-Tech e mantido.
powershell.exe -NoProfile -Command "foreach($f in @([Environment]::GetFolderPath('Desktop'),[Environment]::GetFolderPath('Programs'))){foreach($n in 'TM TECH 2.0 Premium.lnk','TM TECH Premium.lnk','TM TECH Premium (Administrador).lnk'){Remove-Item -LiteralPath (Join-Path $f $n) -ErrorAction SilentlyContinue}}"
echo Concluido.
pause
cd /d "%TEMP%"
(goto) 2>nul & rmdir /s /q "%LOCALAPPDATA%\Programs\TM-Tech"
