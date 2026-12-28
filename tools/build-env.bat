@echo off
rem Called by run.bat and build.bat from the repository root. Bindgen needs
rem libclang.dll, not a replacement for Microsoft's compiler or linker.
if not defined LIBCLANG_PATH if exist "%ProgramFiles%\LLVM\bin\libclang.dll" set "LIBCLANG_PATH=%ProgramFiles%\LLVM\bin"
if not defined LIBCLANG_PATH if exist "%CD%\target\local-ai\tools\clang\native\libclang.dll" set "LIBCLANG_PATH=%CD%\target\local-ai\tools\clang\native"
if not defined LIBCLANG_PATH (
  echo Install LLVM for Windows or set LIBCLANG_PATH to the directory containing libclang.dll.
  exit /b 1
)
if not defined CMAKE_BUILD_PARALLEL_LEVEL set "CMAKE_BUILD_PARALLEL_LEVEL=4"
if exist "%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe" (
  for /f "usebackq tokens=*" %%i in (`"%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe" -products * -latest -requires Microsoft.VisualStudio.Component.VC.CMake.Project -property installationPath`) do set "PATH=%%i\Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin;%PATH%"
)
exit /b 0
