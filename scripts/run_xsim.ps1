param(
    [string]$VivadoBinDir = $(if ($env:XILINX_VIVADO) { Join-Path $env:XILINX_VIVADO "bin" } else { "D:\Vivado\Vivado\2017.4\bin" })
)
$ErrorActionPreference = "Stop"
$RootDir = Split-Path -Parent $PSScriptRoot
Set-Location $RootDir

$xvlog = if (Test-Path (Join-Path $VivadoBinDir "xvlog.bat")) { Join-Path $VivadoBinDir "xvlog.bat" } else { "xvlog" }
$xelab = if (Test-Path (Join-Path $VivadoBinDir "xelab.bat")) { Join-Path $VivadoBinDir "xelab.bat" } else { "xelab" }
$xsim  = if (Test-Path (Join-Path $VivadoBinDir "xsim.bat"))  { Join-Path $VivadoBinDir "xsim.bat"  } else { "xsim"  }

& $xvlog `
    rtl/solinas31_reconfig_mul.v `
    rtl/stochastic_ms_prng.v `
    rtl/mo_pbs_extractor.v `
    rtl/cbs_automorph_unit.v `
    rtl/rocc_ascon_fhe_top.v `
    rtl/artix7_board_top.v `
    tb/tb_rv_asconfhe.v
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

& $xelab tb_rv_asconfhe -s sim_rv_asconfhe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

& $xsim sim_rv_asconfhe -R
