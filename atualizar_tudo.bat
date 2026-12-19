@echo off
setlocal enabledelayedexpansion
title Atualizador Unificado: Byparr + FlareSolverrSharp + Jackett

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
    echo Solicitando privilegios de Administrador...
    set "SELF_PATH=%~dpnx0"
    set "SELF_ARGS=%*"
    powershell -NoProfile -Command "Start-Process -FilePath 'cmd.exe' -ArgumentList ('/c \"\"' + $env:SELF_PATH + '\" --elevated ' + $env:SELF_ARGS + '\"') -Verb RunAs"
    exit /b 0
)

echo ========================================================
echo    ATUALIZADOR UNIFICADO: BYPARR + JACKETT (FULL STACK)
echo ========================================================
echo.

echo ========================================================
echo [ETAPA 1/2] ATUALIZANDO BYPARR...
echo ========================================================
call "C:\Program Files\byparr\atualizar_byparr.bat" --no-pause --elevated
set "EXIT_CODE=!ERRORLEVEL!"
if !EXIT_CODE! neq 0 (
    echo.
    echo [ERRO] A atualizacao do Byparr encerrou com falha - codigo !EXIT_CODE!.
    if "!NO_PAUSE!"=="0" pause
    exit /b !EXIT_CODE!
)

echo.
echo ========================================================
echo [ETAPA 2/2] ATUALIZANDO FLARESOLVERRSHARP + JACKETT...
echo ========================================================
call "C:\Users\xiyun\repos\Jackett\atualizar_jackett.bat" --no-pause --elevated
set "EXIT_CODE=!ERRORLEVEL!"
if !EXIT_CODE! neq 0 (
    echo.
    echo [ERRO] A atualizacao do Jackett encerrou com falha - codigo !EXIT_CODE!.
    if "!NO_PAUSE!"=="0" pause
    exit /b !EXIT_CODE!
)

echo.
echo ========================================================
echo       RESUMO FINAL
echo ========================================================
powershell -NoProfile -Command "if (Get-Process -Name qbittorrent -ErrorAction SilentlyContinue) { Write-Host 'qBittorrent em execucao - validando servicos ativos...' -ForegroundColor Cyan; try { $null = Invoke-WebRequest -Uri 'http://127.0.0.1:9117/UI/Dashboard' -UseBasicParsing -TimeoutSec 3; Write-Host ' [OK] Jackett WebUI: Online (Porta 9117)' -ForegroundColor Green } catch { Write-Host ' [FALHA] Jackett WebUI indisponivel' -ForegroundColor Red }; try { $b = Invoke-RestMethod -Uri 'http://127.0.0.1:8191/config' -TimeoutSec 3; Write-Host (' [OK] Byparr Solver: Online (Porta 8191, Concorrencia: ' + $b.maxConcurrency + ')') -ForegroundColor Green } catch { Write-Host ' [FALHA] Byparr Solver indisponivel' -ForegroundColor Red } } else { Write-Host ' [OK] Atualizacao e validacao concluidas. Como o qBittorrent esta fechado, Jackett e Byparr foram mantidos parados e abrirao automaticamente com o qBittorrent.' -ForegroundColor Green }"

echo.
echo ========================================================
if "!NO_PAUSE!"=="0" pause
exit /b 0