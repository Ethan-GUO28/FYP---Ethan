param(
    [string]$VivadoBinDir = $(if ($env:XILINX_VIVADO) { Join-Path $env:XILINX_VIVADO "bin" } else { "D:\Vivado\Vivado\2017.4\bin" })
)
$ErrorActionPreference = "Stop"
$RootDir = Split-Path -Parent $PSScriptRoot
Set-Location $RootDir

$vivado = if (Test-Path (Join-Path $VivadoBinDir "vivado.bat")) { Join-Path $VivadoBinDir "vivado.bat" } else { "vivado" }
& $vivado -mode batch -nojournal -nolog -source scripts/vivado_artix7_flow.tcl
