@echo off
setlocal
title Quadrant - Build Portable EXE
cd /d "%~dp0"
call tools\build-env.bat || exit /b 1

rem Use the static MSVC runtime for both Rust and llama.cpp. Keep host
rem tools and procedural macros outside the target-specific release build.
set "LLAMA_STATIC_CRT=1"
set "CMAKE_MSVC_RUNTIME_LIBRARY=MultiThreaded"
set "CARGO_TARGET_X86_64_PC_WINDOWS_MSVC_RUSTFLAGS=-Ctarget-feature=+crt-static"
echo Building Quadrant (release). The first build takes a few minutes.
cargo build --release --target x86_64-pc-windows-msvc -p quadrant --locked
if %errorlevel% neq 0 (
    echo.
    echo ERROR: the build failed. See the output above.
    pause & exit /b 1
)

if not exist dist mkdir dist
copy /y target\x86_64-pc-windows-msvc\release\Quadrant.exe dist\Quadrant.exe >nul || exit /b 1

echo.
echo  Output:  %~dp0dist\Quadrant.exe
echo  The portable executable needs WebView2, included with Windows 11.
echo  The optional local AI model is downloaded separately in the app.
echo.
pause
