@echo off
:: Quadrant - build (debug) and run from source. Needs Rust (rustup.rs).
:: For a full clean, right-click and choose Run as administrator.
cd /d "%~dp0"
call tools\build-env.bat || exit /b 1
cargo run -p quadrant
