@echo off
setlocal EnableDelayedExpansion

REM ============================================================================
REM Build Script - ATM Machine Simulator (CS-3110 COAL Semester Project)
REM Supports Microsoft MASM (auto-detected via PATH or vswhere) and
REM Portable UASM + JWlink fallback.
REM Usage:
REM   build.bat         -> Assemble & link build\atm.exe
REM   build.bat run     -> Assemble, link, and launch build\atm.exe
REM ============================================================================

cd /d "%~dp0"
if not exist "build" mkdir "build"
if not exist "data" mkdir "data"

set "IRVINE_DIR=%~dp0tools\irvine\Irvine"
if not exist "%IRVINE_DIR%\Irvine32.inc" set "IRVINE_DIR=C:\Irvine"
if not exist "%IRVINE_DIR%\Irvine32.inc" (
    echo [ERROR] Irvine32.inc not found in tools\irvine\Irvine or C:\Irvine
    exit /b 1
)

echo ============================================================
echo   Building ATM Machine Simulator (32-bit MASM + Irvine32)
echo ============================================================

REM 1. Try Visual Studio environment auto-discovery if ml.exe is not in PATH
where ml.exe >nul 2>&1
if errorlevel 1 (
    set "VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
    if exist "!VSWHERE!" (
        for /f "usebackq delims=" %%I in (`"!VSWHERE!" -latest -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath 2^>nul`) do (
            if exist "%%I\VC\Auxiliary\Build\vcvarsall.bat" (
                call "%%I\VC\Auxiliary\Build\vcvarsall.bat" x86 >nul 2>&1
            )
        )
    )
)

where ml.exe >nul 2>&1
if errorlevel 1 goto use_portable

echo [Toolchain] Microsoft MASM (ml.exe + link.exe)
ml.exe /nologo /c /coff /I"%IRVINE_DIR%" /I"include" /I"src" /Fo"build\atm.obj" "src\main.asm"
if errorlevel 1 goto build_failed

link.exe /NOLOGO /SUBSYSTEM:CONSOLE "build\atm.obj" "%IRVINE_DIR%\Irvine32.lib" "%IRVINE_DIR%\Kernel32.Lib" "%IRVINE_DIR%\User32.Lib" /OUT:"build\atm.exe"
if errorlevel 1 goto build_failed
goto build_ok

:use_portable
echo [Toolchain] Portable MASM-Compatible (UASM + JWlink)
"%~dp0tools\bin\uasm64.exe" -c -coff -I"%IRVINE_DIR%" -I"include" -I"src" -Fo"build\atm.obj" "src\main.asm"
if errorlevel 1 goto build_failed

"%~dp0tools\bin\JWlink.exe" format windows pe runtime console file "build\atm.obj" libpath "%IRVINE_DIR%" library Irvine32.lib library Kernel32.Lib library User32.Lib name "build\atm.exe"
if errorlevel 1 goto build_failed

:build_ok
echo.
echo [SUCCESS] Executable built: build\atm.exe
if /I "%~1"=="run" (
    echo [RUN] Launching build\atm.exe ...
    "build\atm.exe"
)
exit /b 0

:build_failed
echo.
echo [FAILED] Build terminated with errors.
exit /b 1
