<#
.SYNOPSIS
    Unified build script for compiling the C# Lua binary module (AOT and Managed)
.DESCRIPTION
    Easily build both/AOT/managed versions of the C# Lua binary module
#>

param(
  [ValidateSet('aot', 'managed', 'both')]
  [Alias('t')]
  [string]$Type = 'both',
  [Alias('c')]
  [switch]$Clean,
  [switch]$Help
)

function Show-Help
{
  Write-Host "Usage: ./build-module.ps1 [OPTIONS]"
  Write-Host ""
  Write-Host "Options:"
  Write-Host "  -Type, -t <string>      Build type: aot, managed, or both (default: both)"
  Write-Host "  -Clean, -c              Clean build artifacts before building"
  Write-Host "  -Help                   Show this help message"
  Write-Host ""
  Write-Host "Notes:"
  Write-Host "  On Windows the AOT build auto-detects the MSVC toolset via vswhere"
  Write-Host "  and initializes vcvars64 itself (works on VS Insiders / preview-only"
  Write-Host "  toolset installs). No manual Developer Command Prompt needed."
  Write-Host ""
  Write-Host "Examples:"
  Write-Host "  ./build-module.ps1                   # Build both AOT and managed"
  Write-Host "  ./build-module.ps1 -t aot            # Build only AOT version"
  Write-Host "  ./build-module.ps1 -Type managed     # Build only managed version"
  Write-Host "  ./build-module.ps1 -c                # Clean only"
  Write-Host "  ./build-module.ps1 -t AOT -c         # Clean then build AOT (case-insensitive)"
}

function Clean-BuildArtifacts
{
  Write-Host "Cleaning build artifacts..." -ForegroundColor Yellow

  # Clean bin directories
  if (Test-Path "bin")
  {
    Remove-Item -Recurse -Force "bin"
  }
  if (Test-Path "Lua.stdin-inject\bin")
  {
    Remove-Item -Recurse -Force "Lua.stdin-inject\bin"
  }

  # Clean output directories created by build script
  if (Test-Path "bin-aot")
  {
    Remove-Item -Recurse -Force "bin-aot"
  }
  if (Test-Path "bin-managed")
  {
    Remove-Item -Recurse -Force "bin-managed"
  }

  # Clean obj directories
  if (Test-Path "Lua.stdin-inject\obj")
  {
    Remove-Item -Recurse -Force "Lua.stdin-inject\obj"
  }

  Write-Host "Clean completed" -ForegroundColor Green
}

function Get-VcVarsInvocation
{
  # Locate Visual Studio via vswhere and decide how to initialize vcvars64.
  # Returns $null on non-Windows or when no VS with C++ tools is found.
  if (-not $IsWindows)
  {
    return $null
  }

  $vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
  if (-not (Test-Path $vswhere))
  {
    return $null
  }

  $vsDir = & $vswhere -latest -prerelease -products * -property installationPath | Select-Object -First 1
  if (-not $vsDir)
  {
    return $null
  }
  $vsDir = $vsDir.Trim()

  $vcDir = Join-Path $vsDir 'VC\Auxiliary\Build'
  $vcvars64 = Join-Path $vcDir 'vcvars64.bat'
  if (-not (Test-Path $vcvars64))
  {
    return $null
  }

  # Prefer the stable default named by v145.default.txt when its props file
  # exists; otherwise pin the newest installed toolset. Preview-only installs
  # can name a default toolset whose lib directory is incomplete (e.g. no
  # LIBCMT.lib), which breaks the ILCompiler link step.
  $arg = $null
  $stableOk = $false
  $defaultToolsetFile = Join-Path $vcDir 'Microsoft.VCToolsVersion.v145.default.txt'
  if (Test-Path $defaultToolsetFile)
  {
    $vctver = (Get-Content $defaultToolsetFile -TotalCount 1).Trim()
    $vctmm = ($vctver -split '\.')[0..1] -join '.'
    $stableOk = Test-Path (Join-Path $vcDir "v145\Microsoft.VCToolsVersion.VC.$vctmm.props")
  }
  if (-not $stableOk)
  {
    $newest = Get-ChildItem (Join-Path $vsDir 'VC\Tools\MSVC') -Directory -Filter '14.*' -ErrorAction SilentlyContinue |
      Sort-Object { [version]$_.Name } -Descending | Select-Object -First 1
    if ($newest)
    {
      $arg = "-vcvars_ver=$($newest.Name)"
      Write-Host "MSVC default toolset unusable, using $($newest.Name)" -ForegroundColor Yellow
    }
  }

  return @{ Path = $vcvars64; Arg = $arg }
}

function Build-AotModule
{
  Write-Host "Building AOT module..." -ForegroundColor Cyan

  #Push-Location "Lua.BinaryModule"

  try
  {
    # Update NuGet
    #& nuget update -self
    #if ($LASTEXITCODE -ne 0) {
    #    Write-Host "Warning: NuGet update failed, continuing..." -ForegroundColor Yellow
    #}

    # Try NuGet restore (may fail)
    #& nuget restore
    #if ($LASTEXITCODE -ne 0) {
    #    Write-Host "NuGet restore not applicable, using dotnet restore..." -ForegroundColor Yellow
    #}

    # Force restore
    & dotnet restore --force
    if ($LASTEXITCODE -ne 0)
    {
      throw "dotnet restore failed"
    }

    # Build AOT binary module for current platform
    $vc = Get-VcVarsInvocation
    if ($vc)
    {
      # Stale MSBuild nodes keep the environment they were started with and
      # would not see the vcvars variables, so shut them down first.
      & dotnet build-server shutdown | Out-Null

      # Run the publish inside a vcvars environment: ILCompiler's vswhere
      # detection fails on VS Insiders installs that only register preview
      # MSVC toolsets, and IlcUseEnvironmentalTools bypasses it entirely.
      $cmdLine = "`"$($vc.Path)`""
      if ($vc.Arg)
      {
        $cmdLine += " $($vc.Arg)"
      }
      $cmdLine += " >nul 2>&1 && dotnet publish Lua.stdin-inject/Lua.stdin-inject.csproj -c Release /p:PublishAot=true /p:IlcUseEnvironmentalTools=true -v detailed -o bin-aot"
      & cmd /c $cmdLine
    }
    else
    {
      & dotnet publish Lua.stdin-inject/Lua.stdin-inject.csproj -c Release /p:PublishAot=true -v detailed -o bin-aot
    }
    if ($LASTEXITCODE -ne 0)
    {
      throw "AOT build failed"
    }

    Write-Host "AOT build completed successfully" -ForegroundColor Green
  }
  finally
  {
    #Pop-Location
  }
}

function Build-ManagedModule
{
  Write-Host "Building managed module..." -ForegroundColor Cyan

  #Push-Location "Lua.BinaryModule"

  try
  {
    # Update NuGet
    #& nuget update -self
    #if ($LASTEXITCODE -ne 0) {
    #    Write-Host "Warning: NuGet update failed, continuing..." -ForegroundColor Yellow
    #}

    # Try NuGet restore (may fail)
    #& nuget restore
    #if ($LASTEXITCODE -ne 0) {
    #    Write-Host "NuGet restore not applicable, using dotnet restore..." -ForegroundColor Yellow
    #}

    # Force restore
    & dotnet restore --force
    if ($LASTEXITCODE -ne 0)
    {
      throw "dotnet restore failed"
    }

    # Build managed binary module
    & dotnet build Lua.stdin-inject/Lua.stdin-inject.csproj -c Release --no-restore --no-incremental -v detailed -o bin-managed
    if ($LASTEXITCODE -ne 0)
    {
      throw "Managed build failed"
    }

    Write-Host "Managed build completed successfully" -ForegroundColor Green
  }
  finally
  {
    #Pop-Location
  }
}

# Main execution
if ($Help)
{
  Show-Help
  exit 0
}

# Make Type parameter case-insensitive
$Type = $Type.ToLowerInvariant()

# Check if we're in the right directory
if (-not (Test-Path "Lua.stdin-inject\Lua.stdin-inject.csproj"))
{
  Write-Host "Error: Lua.BinaryModule.csproj not found!" -ForegroundColor Red
  Write-Host "Please run this script from the project root directory." -ForegroundColor Red
  exit 1
}

# Clean if requested
if ($Clean)
{
  Clean-BuildArtifacts

  # If only -Clean was specified (no -Type), exit after cleaning
  if ($Type -eq 'both' -and -not $PSBoundParameters.ContainsKey('Type'))
  {
    Write-Host "Clean completed. No build specified." -ForegroundColor Green
    exit 0
  }
}

# Build based on type
$buildAot = $Type -eq 'aot' -or $Type -eq 'both'
$buildManaged = $Type -eq 'managed' -or $Type -eq 'both'

Write-Host "Building: $Type" -ForegroundColor Cyan

if ($buildAot)
{
  Build-AotModule
}

if ($buildManaged)
{
  Build-ManagedModule
}

Write-Host "All builds completed successfully!" -ForegroundColor Green
