param(
    [string]$GppPath = $(if (Test-Path "C:\msys64\mingw64\bin\g++.exe") { "C:\msys64\mingw64\bin\g++.exe" } else { "g++" })
)
$ErrorActionPreference = "Stop"
$RootDir = Split-Path -Parent $PSScriptRoot
Set-Location $RootDir

$ExePath = Join-Path $RootDir "sim_golden\riscv_fhe_sim.exe"
Write-Host "[1/2] Compiling C++17 Bit-Exact Golden Simulator & End-to-End NIST KAT Verifier..." -ForegroundColor Cyan
& $GppPath -std=c++17 -O3 -Wall sim_golden/riscv_fhe_sim.cpp -o $ExePath
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "[2/2] Running End-to-End Homomorphic Encryption -> Transciphering -> Decryption Verification..." -ForegroundColor Cyan
& $ExePath
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
