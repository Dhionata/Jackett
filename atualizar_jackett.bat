@echo off
setlocal enabledelayedexpansion
title Atualizador do Jackett (Custom Concurrency + FlareSolverrSharp)

:: ========================================================
:: 0. Verificacao segura de Administrador (com trava anti-loop)
:: ========================================================
set "NO_PAUSE=0"
set "ALREADY_ELEVATED=0"
for %%A in (%*) do (
    if /I "%%~A"=="--no-pause" set "NO_PAUSE=1"
    if /I "%%~A"=="--elevated" set "ALREADY_ELEVATED=1"
)

powershell -NoProfile -Command "if (([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { exit 0 } else { exit 1 }" >nul 2>&1
if %ERRORLEVEL% neq 0 (
    if "!ALREADY_ELEVATED!"=="1" (
        echo [ERRO] Privilegios de Administrador nao foram concedidos. Abortando para evitar loop.
        if "!NO_PAUSE!"=="0" pause
        exit /b 1
    )
    echo Solicitando privilegios de Administrador para gerenciar o servico do Jackett...
    set "SELF_PATH=%~dpnx0"
    set "SELF_ARGS=%*"
    powershell -NoProfile -Command "Start-Process -FilePath 'cmd.exe' -ArgumentList ('/c \"\"' + $env:SELF_PATH + '\" --elevated ' + $env:SELF_ARGS + '\"') -Verb RunAs"
    exit /b 0
)

echo ========================================================
echo        Atualizador do Jackett (Custom Concurrency)
echo ========================================================
echo.

cd /d "C:\Users\xiyun\repos\Jackett"
set "REPO_DIR=C:\Users\xiyun\repos\Jackett"
set "BUILD_DIR=%REPO_DIR%\build_output"
set "DEST_DIR=C:\ProgramData\Jackett"
set "SERVER_CSPROJ=%REPO_DIR%\src\Jackett.Server\Jackett.Server.csproj"
set "FLARESOLVERR_REPO=C:\Users\xiyun\repos\FlareSolverrSharp"
set "FLARESOLVERR_CSPROJ=%FLARESOLVERR_REPO%\src\FlareSolverrSharp\FlareSolverrSharp.csproj"
set "FLARESOLVERR_DLL=%FLARESOLVERR_REPO%\src\FlareSolverrSharp\bin\Release\netstandard2.0\FlareSolverrSharp.dll"

:: Detecta se o qBittorrent esta aberto para manter o servico ativo apenas quando necessario
set "QBIT_RUNNING=0"
powershell -NoProfile -Command "if (Get-Process -Name qbittorrent -ErrorAction SilentlyContinue) { exit 0 } else { exit 1 }" >nul 2>&1
if %ERRORLEVEL% equ 0 set "QBIT_RUNNING=1"

:: ========================================================
:: 1. Sincronizacao e Compilacao do FlareSolverrSharp (Custom)
:: ========================================================
if exist "%FLARESOLVERR_CSPROJ%" (
    echo [1/7] Sincronizando e compilando FlareSolverrSharp customizado...
    pushd "%FLARESOLVERR_REPO%"
    for /f "tokens=*" %%f in ('git branch --show-current 2^>nul') do set "FS_BRANCH=%%f"
    git fetch origin master --tags >nul 2>&1
    git merge origin/master --no-edit -m "merge: upstream updates from FlareSolverrSharp" >nul 2>&1
    if !ERRORLEVEL! neq 0 (
        echo [AVISO] Conflito ou pendencia no merge de FlareSolverrSharp; compilando estado atual...
    ) else (
        if not "!FS_BRANCH!"=="" git push myfork !FS_BRANCH! >nul 2>&1
    )
    dotnet build "%FLARESOLVERR_CSPROJ%" -c Release
    if !ERRORLEVEL! neq 0 (
        echo [ERRO] Falha ao compilar FlareSolverrSharp.
        popd
        if "!NO_PAUSE!"=="0" pause
        exit /b 1
    )
    popd
)

:: ========================================================
:: 2. Sincronizacao Git do Jackett (Upstream e Fork)
:: ========================================================
for /f "tokens=*" %%b in ('git branch --show-current 2^>nul') do set "CURRENT_BRANCH=%%b"
if "!CURRENT_BRANCH!"=="" set "CURRENT_BRANCH=feature/flaresolverr-max-concurrency-setting"

echo.
echo [2/7] Sincronizando com o Jackett oficial (upstream/master)...
git fetch upstream master
git merge upstream/master -m "merge: upstream updates" --no-edit
if %ERRORLEVEL% neq 0 (
    echo [ERRO] Conflito no merge com o upstream. Resolva os conflitos antes de compilar.
    if "!NO_PAUSE!"=="0" pause
    exit /b %ERRORLEVEL%
)

echo.
echo [3/7] Enviando atualizacoes para seu GitHub (origin/!CURRENT_BRANCH!)...
git push origin !CURRENT_BRANCH!
if %ERRORLEVEL% neq 0 (
    echo [AVISO] Falha ao enviar para o GitHub. Verifique credenciais ou conexao de rede.
) else (
    echo [OK] Repositorio no GitHub atualizado com sucesso.
)

:: ========================================================
:: 3. Deteccao de Versao e Compilacao do Jackett
:: ========================================================
echo.
echo [4/7] Detectando versao e TargetFramework do Jackett...
set "JACKETT_VER=0.25.0.0"
set "TARGET_TFM=net10.0"
set "INSTALLED_TFM="
for /f "tokens=1,* delims==" %%A in ('powershell -NoProfile -Command "$ver='0.25.0.0'; try { $ver = ([System.Reflection.AssemblyName]::GetAssemblyName('%DEST_DIR%\JackettService.dll')).Version.ToString() } catch {}; $tfm='net10.0'; try { [xml]$p = Get-Content '%SERVER_CSPROJ%'; $found = (@($p.Project.PropertyGroup.TargetFrameworks) + @($p.Project.PropertyGroup.TargetFramework)) -join ';' -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ -match '^net\d+\.\d+$' } | Sort-Object { [version]($_ -replace '^net','') } -Descending | Select-Object -First 1; if ($found) { $tfm = $found } } catch {}; $inst=''; try { $inst = (Get-Content '%DEST_DIR%\JackettConsole.runtimeconfig.json' -Raw | ConvertFrom-Json).runtimeOptions.tfm } catch {}; Write-Output ('JACKETT_VER=' + $ver); Write-Output ('TARGET_TFM=' + $tfm); Write-Output ('INSTALLED_TFM=' + $inst)"') do (
    set "%%A=%%B"
)
echo Versao detectada: !JACKETT_VER!
echo Framework alvo  : !TARGET_TFM!
if not "!INSTALLED_TFM!"=="" (
    if /I not "!INSTALLED_TFM!"=="!TARGET_TFM!" (
        echo [AVISO] Runtime instalado em %DEST_DIR% usa !INSTALLED_TFM!, mas o codigo-fonte alvo e !TARGET_TFM!.
    )
)

echo.
echo [5/7] Compilando Jackett (!TARGET_TFM! win-x86 Release) com versao !JACKETT_VER!...
if exist "%BUILD_DIR%" rmdir /s /q "%BUILD_DIR%"
dotnet publish "%SERVER_CSPROJ%" -f !TARGET_TFM! -c Release -r win-x86 --no-self-contained -o "%BUILD_DIR%" /p:AssemblyVersion=!JACKETT_VER! /p:FileVersion=!JACKETT_VER! /p:Version=!JACKETT_VER!
if %ERRORLEVEL% neq 0 (
    echo [ERRO] Falha na compilacao do Jackett.
    if "!NO_PAUSE!"=="0" pause
    exit /b %ERRORLEVEL%
)

:: ========================================================
:: 4. Parada Segura do Servico e Configuracao de Controle (Manual + ACL)
:: ========================================================
echo.
echo [6/7] Parando servico e configurando inicio sob demanda (Manual) + permissoes para o launcher...
powershell -NoProfile -Command "Stop-Service -Name Jackett -Force -ErrorAction SilentlyContinue; Stop-Process -Name Jackett*, jackett* -Force -ErrorAction SilentlyContinue"
net stop Jackett /y >nul 2>&1
timeout /t 3 /nobreak >nul

:: Configura o servico como Manual (so abre com o qBittorrent) e permite Start/Stop por usuarios interativos (IU)
sc.exe config Jackett start= demand >nul 2>&1
sc.exe sdset Jackett "D:(A;;CCLCSWRPWPDTLOCRRC;;;SY)(A;;CCDCLCSWRPWPDTLOCRSDRCWDWO;;;BA)(A;;CCLCSWRPWPDTLOCRRC;;;IU)(A;;CCLCSWLOCRRC;;;SU)" >nul 2>&1

:: ========================================================
:: 5. Substituicao Completa dos Binarios, Dependencias e WebUI
:: ========================================================
echo.
echo [7/7] Copiando binarios, dependencias atualizadas e WebUI...

for %%F in ("%BUILD_DIR%\*.dll") do (
    set "DLL_NAME=%%~nxF"
    if /I not "!DLL_NAME!"=="JackettService.dll" if /I not "!DLL_NAME!"=="JackettTray.dll" if /I not "!DLL_NAME!"=="JackettUpdater.dll" (
        call :CopyWithFallback "%%~fF" "%DEST_DIR%\!DLL_NAME!"
        if !ERRORLEVEL! neq 0 (
            echo [ERRO] Falha ao copiar !DLL_NAME! para %DEST_DIR%.
            if "!NO_PAUSE!"=="0" pause
            exit /b 1
        )
    )
)

if exist "%FLARESOLVERR_DLL%" (
    call :CopyWithFallback "%FLARESOLVERR_DLL%" "%DEST_DIR%\FlareSolverrSharp.dll"
    if !ERRORLEVEL! neq 0 (
        echo [ERRO] Falha ao copiar FlareSolverrSharp.dll customizada para %DEST_DIR%.
        if "!NO_PAUSE!"=="0" pause
        exit /b 1
    )
)

copy /Y "%REPO_DIR%\src\Jackett.Common\Content\custom.js" "%DEST_DIR%\Content\custom.js" >nul
copy /Y "%REPO_DIR%\src\Jackett.Common\Content\index.html" "%DEST_DIR%\Content\index.html" >nul
if /I not "%~dpnx0"=="%DEST_DIR%\atualizar_jackett.bat" copy /Y "%~dpnx0" "%DEST_DIR%\atualizar_jackett.bat" >nul 2>&1

:: ========================================================
:: 6. Validacao de Saude e Respeito ao Ciclo do qBittorrent
:: ========================================================
echo.
echo Validando inicializacao do Jackett na porta 9117...
powershell -NoProfile -Command "Start-Service -Name Jackett -ErrorAction SilentlyContinue"
net start Jackett >nul 2>&1

powershell -NoProfile -Command "$jackettOk = $false; for ($i=0; $i -lt 8; $i++) { try { $r = Invoke-WebRequest -Uri 'http://127.0.0.1:9117/UI/Dashboard' -UseBasicParsing -TimeoutSec 2; if ($r.StatusCode -eq 200) { $jackettOk = $true; break } } catch { Start-Sleep -Seconds 1 } }; if ($jackettOk) { Write-Host '[OK] Jackett esta ativo e respondendo na porta 9117.' -ForegroundColor Green } else { Write-Host '[AVISO] Jackett ainda esta inicializando na porta 9117.' -ForegroundColor Yellow }"

if "!QBIT_RUNNING!"=="0" (
    echo qBittorrent nao esta aberto. Parando Jackett apos validacao (abrira automaticamente com o qBittorrent)...
    powershell -NoProfile -Command "Stop-Service -Name Jackett -Force -ErrorAction SilentlyContinue; Stop-Process -Name JackettTray -Force -ErrorAction SilentlyContinue"
) else (
    if exist "%DEST_DIR%\JackettTray.exe" (
        powershell -NoProfile -Command "if (-not (Get-Process -Name JackettTray -ErrorAction SilentlyContinue)) { Start-Process '%DEST_DIR%\JackettTray.exe' }"
    )
)

echo.
echo ========================================================
echo           Jackett atualizado com sucesso.
echo ========================================================
echo.
if "!NO_PAUSE!"=="0" pause
exit /b 0

:CopyWithFallback
set "SRC_FILE=%~1"
set "DST_FILE=%~2"
copy /Y "%SRC_FILE%" "%DST_FILE%" >nul 2>&1
if %ERRORLEVEL% equ 0 exit /b 0

echo [AVISO] Lock detectado em %~nx2. Tentando liberar e renomear para .old...
powershell -NoProfile -Command "Stop-Process -Name Jackett*, jackett* -Force -ErrorAction SilentlyContinue" >nul 2>&1
timeout /t 2 /nobreak >nul
del /F /Q "%DST_FILE%.old" >nul 2>&1
if exist "%DST_FILE%" move /Y "%DST_FILE%" "%DST_FILE%.old" >nul 2>&1
copy /Y "%SRC_FILE%" "%DST_FILE%" >nul 2>&1
exit /b %ERRORLEVEL%