# The helpers that the scripts building the Windows toolchain share: running
# programs and CMake projects, the layout of the build tree and of the image,
# and the compilers. It knows nothing about the projects that they build.
#
# The scripts import it with `using module`, which also gives them its enums,
# then call Initialize-BuildSupport.

Set-StrictMode -Version 3.0
$ErrorActionPreference = "Stop"

# Set by Initialize-BuildSupport.
$Dependencies = $null
$KnownPlatforms = $null
$HostPlatform = $null
$BuildPlatform = $null
$IsCrossCompiling = $false
$VSInstallRoot = $null
$Compilers = $null

function Get-DependencyManifest {
  if (-not $Dependencies) {
    throw "Initialize-BuildSupport has not been called."
  }
  return $Dependencies
}

## Platforms.

enum OS {
  Windows
  Android
}

$BuildArchName = if ($env:PROCESSOR_ARCHITEW6432) { $env:PROCESSOR_ARCHITEW6432 } else { $env:PROCESSOR_ARCHITECTURE }
# TODO: Support other cross-compilation scenarios.
$BuildOS = [OS]::Windows
$HostOS = [OS]::Windows

## The tools that Get-Dependencies downloaded.

function Get-AndroidNDK {
  $NDK = (Get-DependencyManifest).AndroidNDK
  if (-not $NDK) {
    throw "The dependencies have no Android NDK; call Get-Dependencies with -Android."
  }
  return $NDK
}

function Get-AndroidNDKPath {
  return (Get-AndroidNDK).Path
}

function Get-PythonPath([Hashtable] $Platform) {
  return (Get-DependencyManifest).Python.Roots.($Platform.Architecture.CMakeName)
}

function Get-EmbeddedPythonPath([Hashtable] $Platform) {
  return (Get-DependencyManifest).Python.EmbeddedRoots.($Platform.Architecture.CMakeName)
}

function Get-PythonExecutable {
  return (Get-DependencyManifest).Python.Executable
}

function Get-EmbeddedPythonInstallDir() {
  return [IO.Path]::Combine("$BuildRoot\", "Program Files", "Swift", "Python-$((Get-DependencyManifest).Python.Version)")
}

function Get-CMake {
  return (Get-DependencyManifest).CMake
}

function Get-Ninja {
  return (Get-DependencyManifest).Ninja
}

function Get-PinnedToolchainToolsDir() {
  return (Get-DependencyManifest).PinnedToolchain.ToolsDir
}

function Get-PinnedToolchainSDK([OS] $OS = $BuildPlatform.OS, [string] $Identifier = $OS.ToString()) {
  return [IO.Path]::Combine((Get-DependencyManifest).PinnedToolchain.PlatformsDir,
    "$($OS.ToString()).platform", "Developer", "SDKs", "$Identifier.sdk")
}

## The layout of the image and of the build tree.

function Get-InstallDir([Hashtable] $Platform) {
  if ($Platform -eq $HostPlatform) {
    return [IO.Path]::Combine("$BuildRoot\", "Program Files", "Swift")
  }
  if ($Platform -eq $KnownPlatforms["WindowsARM64"]) {
    return [IO.Path]::Combine("$BuildRoot\", "Program Files (Arm64)", "Swift")
  }
  if ($Platform -eq $KnownPlatforms["WindowsX64"]) {
    return [IO.Path]::Combine("$BuildRoot\", "Program Files (Amd64)", "Swift")
  }
  if ($Platform -eq $KnownPlatforms["WindowsX86"]) {
    return [IO.Path]::Combine("$BuildRoot\", "Program Files (x86)", "Swift")
  }
  throw "Unknown Platform"
}

function Get-WindowsRuntimeInstallRoot([Hashtable] $Platform) {
  return [IO.Path]::Combine((Get-InstallDir $Platform), "Runtimes", $ProductVersion)
}

function Get-WindowsRuntimeBin([Hashtable] $Platform) {
  return [IO.Path]::Combine((Get-WindowsRuntimeInstallRoot $Platform), "usr", "bin")
}

function Get-WindowsRuntimeLibexec([Hashtable] $Platform) {
  return [IO.Path]::Combine((Get-WindowsRuntimeInstallRoot $Platform), "usr", "libexec")
}

enum Project {
  BuildTools
  RegsGen2

  EarlySwiftDriver
  EarlySwiftDriverSQLite
  CompilerXML2
  BootstrapRuntime
  BootstrapOverlay
  BootstrapRuntimeModule
  BootstrapStringProcessing
  BootstrapSynchronization
  BootstrapDistributed
  BootstrapObservation
  BootstrapDifferentiation
  BootstrapVolatile
  BootstrapFoundationMacros
  BootstrapTestingMacros
  BootstrapCDispatch
  BootstrapZLib
  BootstrapBrotli
  BootstrapXML2
  BootstrapCURL
  BootstrapDispatch
  BootstrapFoundation
  Stage1Compilers

  CDispatch
  Stage2Compilers
  Stage2CompilersNoAsserts
  Compilers
  FoundationMacros
  TestingMacros
  ToolsSupportCore
  LLBuild
  ArgumentParser
  SQLite
  Driver
  Crypto
  Collections
  ASN1
  Certificates
  System
  Subprocess
  ToolsProtocols
  Build
  PackageManager
  PackageManagerRuntime
  Markdown
  Format
  LMDB
  IndexStoreDB
  SourceKitLSP
  SymbolKit
  DocC
  ZLib
  brotli
  XML2
  CURL
  BoringSSL

  XCTest
  Testing
  ClangBuiltins
  ClangRuntime
  SwiftInspect
  DynamicCDispatch
  DynamicRuntime
  DynamicOverlay
  DynamicRuntimeModule
  DynamicStringProcessing
  DynamicSynchronization
  DynamicDistributed
  DynamicObservation
  DynamicDispatch
  DynamicDifferentiation
  DynamicVolatile
  DynamicFoundation
  StaticCDispatch
  StaticRuntime
  StaticOverlay
  StaticRuntimeModule
  StaticStringProcessing
  StaticSynchronization
  StaticDistributed
  StaticObservation
  StaticDifferentiation
  StaticVolatile
  StaticDispatch
  StaticFoundation
  Backtrace
}
function Get-ProjectBinaryCache([Hashtable] $Platform, [Project] $Project) {
  return "$([IO.Path]::Combine("$BinaryCache\", $Platform.Triple, $Project.ToString()))"
}

function Get-ProjectToolchainRoot([Hashtable] $Platform, [Project] $Project) {
  return [IO.Path]::Combine((Get-ProjectBinaryCache $Platform $Project), "toolchain")
}

function Get-ProjectToolchainBin([Hashtable] $Platform, [Project] $Project) {
  return [IO.Path]::Combine((Get-ProjectToolchainRoot $Platform $Project), "usr", "bin")
}

function Get-ProjectCMakeModules {
  [CmdletBinding(PositionalBinding = $false)]
  param
  (
    [Parameter(Position = 0, Mandatory = $true)]
    [Hashtable] $Platform,
    [Parameter(Position = 1, Mandatory = $true)]
    [Project] $Project
  )

  return "$([IO.Path]::Combine((Get-ProjectBinaryCache $Platform $Project), "cmake", "modules"))"
}

function Get-TargetInfo([Hashtable] $Platform) {
  # Cache the result of "swiftc -print-target-info" as $Platform.Cache.TargetInfo
  $CacheKey = "TargetInfo"
  if (-not $Platform.Cache.ContainsKey($CacheKey)) {
    $SwiftCompiler = Join-Path (Get-PinnedToolchainToolsDir) "swiftc.exe"
    $TargetInfo = & $SwiftCompiler -target $Platform.Triple -print-target-info
    if ($LastExitCode -ne 0) {
      throw "Unable to print target info for '$($Platform.Triple)'"
    }
    $TargetInfo = $TargetInfo | ConvertFrom-JSON
    $Platform.Cache[$CacheKey] = $TargetInfo.target
  }
  return $Platform.Cache[$CacheKey]
}

function Get-ModuleTriple([Hashtable] $Platform) {
  return (Get-TargetInfo $Platform).moduleTriple
}

function Copy-File($Src, $Dst) {
  # Create the directory tree first so Copy-Item succeeds
  # If $Dst is the target directory, make sure it ends with "\"
  $DstDir = [IO.Path]::GetDirectoryName($Dst)
  New-Item -ItemType Directory -ErrorAction Ignore $DstDir | Out-Null
  Copy-Item -Force -Path $Src -Destination $Dst
}

function Copy-Directory($Src, $Dst) {
  New-Item -ItemType Directory -ErrorAction Ignore $Dst | Out-Null
  Copy-Item -Force -Recurse -Path $Src -Destination $Dst
}

function Move-Directory($Src, $Dst) {
  $Destination = Join-Path -Path $Dst -ChildPath (Split-Path -Path $Src -Leaf)
  New-Item -ItemType Directory -ErrorAction Ignore $Dst | Out-Null
  if (Test-Path -Path $Destination -Type Container) {
    # Destination already exists - merge source files in rather than replacing
    # the whole tree, so that files already placed by earlier steps (e.g. the
    # dispatch module.modulemap copied by the post-dispatch repair) are preserved.
    Get-ChildItem $Src | ForEach-Object {
      Move-Item -Force $_.FullName $Destination | Out-Null
    }
    Remove-Item -Force $Src | Out-Null
  } else {
    Move-Item -Path $Src -Destination $Destination -Force | Out-Null
  }
}

function Get-PlatformRoot([OS] $OS) {
  return ([IO.Path]::Combine((Get-InstallDir $HostPlatform), "Platforms", "$($OS.ToString()).platform"))
}

function Get-SwiftSDK([OS] $OS, [string] $Identifier = $OS.ToString()) {
  return ([IO.Path]::Combine((Get-PlatformRoot $OS), "Developer", "SDKs", "$Identifier.sdk"))
}

function Get-SDKRuntimeBin([Hashtable] $Platform, [string] $SDKRoot, [bool] $InstallRuntimeToStage = $true) {
  # The Windows runtime is installed beside the architecture-specific toolchain
  # image for staged SDK builds. Bootstrap and non-Windows SDKs keep their
  # runtime payloads in the SDK root.
  if ($Platform.OS -eq [OS]::Windows -and $InstallRuntimeToStage) {
    return Get-WindowsRuntimeBin $Platform
  }
  return [IO.Path]::Combine($SDKRoot, "usr", "bin")
}

function Get-SDKLibexecDir([Hashtable] $Platform, [string] $SDKRoot, [bool] $InstallRuntimeToStage = $true) {
  # See Get-SDKRuntimeBin for the Windows-only install layout split.
  if ($Platform.OS -eq [OS]::Windows -and $InstallRuntimeToStage) {
    return Get-WindowsRuntimeLibexec $Platform
  }
  return [IO.Path]::Combine($SDKRoot, "usr", "libexec")
}

# TODO(compnerd): replace this with Get-{Build,Host,Target}ProjectBinaryCache
function Get-CMarkBinaryCache([Hashtable] $Platform) {
  return "$BinaryCache\$($Platform.Triple)\cmark-gfm-0.29.0.gfm.13"
}

function Get-LLVMVersion([string] $LLVMBinaryCache) {
  # Read the version from the configured LLVMConfig.cmake. These are the values
  # that name the LLVM DLL, LLVM-<Major><Suffix>.dll.
  $LLVMConfig = "$LLVMBinaryCache\lib\cmake\llvm\LLVMConfig.cmake"
  $Content = Get-Content -Raw $LLVMConfig -ErrorAction Stop
  if (-not ($Content -match '(?m)^set\(LLVM_VERSION_MAJOR (\d+)\)')) {
    throw "LLVM_VERSION_MAJOR not found in '$LLVMConfig'"
  }
  $Major = $Matches.1
  if (-not ($Content -match '(?m)^set\(LLVM_VERSION_SUFFIX ?([^)\s]*)\)')) {
    throw "LLVM_VERSION_SUFFIX not found in '$LLVMConfig'"
  }
  return @{ Major = $Major; Suffix = $Matches.1 }
}

function Get-LLVMVersionMajor([string] $LLVMBinaryCache) {
  return (Get-LLVMVersion $LLVMBinaryCache).Major
}

function Get-LLVMDylibVersion([string] $LLVMBinaryCache) {
  $Version = Get-LLVMVersion $LLVMBinaryCache
  return "$($Version.Major)$($Version.Suffix)"
}

## Running programs.

# Runs $Executable with $Arguments, and throws if it fails.
function Invoke-Program() {
  [CmdletBinding(PositionalBinding = $false)]
  param
  (
    [Parameter(Position = 0, Mandatory = $true)]
    [string] $Executable,
    [Parameter(Position = 1)]
    [string[]] $Arguments = @(),
    [switch] $OutNull,
    [string] $OutFile = ""
  )

  if ($OutNull) {
    & $Executable @Arguments | Out-Null
  } elseif ($OutFile) {
    & $Executable @Arguments | Out-File -FilePath $OutFile -Encoding UTF8
  } else {
    & $Executable @Arguments | Out-Host
  }

  if ($LastExitCode -ne 0) {
    $ErrorMessage = "Error: $([IO.Path]::GetFileName($Executable)) exited with code $($LastExitCode).`n"

    $ErrorMessage += "Invocation:`n"
    $ErrorMessage += "  $Executable $Arguments`n"

    $ErrorMessage += "Call stack:`n"
    foreach ($Frame in @(Get-PSCallStack)) {
      $ErrorMessage += "  $Frame`n"
    }

    throw $ErrorMessage
  }
}

function Invoke-IsolatingEnvVars([scriptblock]$Block) {
  $OldVars = @{}
  foreach ($Var in (Get-ChildItem env:*).GetEnumerator()) {
    $OldVars.Add($Var.Key, $Var.Value)
  }

  try {
    & $Block
  } finally {
    Remove-Item env:*
    foreach ($Var in $OldVars.GetEnumerator()) {
      New-Item -Path "env:\$($Var.Key)" -Value $Var.Value -ErrorAction Ignore | Out-Null
    }
  }
}

function Invoke-VsDevShell([Hashtable] $Platform) {
  if (($Platform.OS -ne [OS]::Windows) -or ($BuildPlatform.OS -ne [OS]::Windows)) {
    Write-Warning "Invoke-VsDevShell called on non-Windows platform."
    return
  }

  $WinSDKVersion = (Get-DependencyManifest).WinSDK.Version
  $CustomWinSDKRoot = (Get-DependencyManifest).WinSDK.Root

  $DevCmdArguments = "-no_logo -host_arch=$($BuildPlatform.Architecture.VSName) -arch=$($Platform.Architecture.VSName)"
  if ($CustomWinSDKRoot) {
    $DevCmdArguments += " -winsdk=none"
  } elseif ($WinSDKVersion) {
    $DevCmdArguments += " -winsdk=$WinSDKVersion"
  }

  # This dll path is valid for VS2019 and VS2022, but it was under a vsdevcmd subfolder in VS2017
  Import-Module "$VSInstallRoot\Common7\Tools\Microsoft.VisualStudio.DevShell.dll"
  Enter-VsDevShell -VsInstallPath $VSInstallRoot -SkipAutomaticLocation -DevCmdArguments $DevCmdArguments

  if ($CustomWinSDKRoot) {
    # Using a non-installed Windows SDK. Setup environment variables manually.
    $WinSDKVerIncludeRoot = "$CustomWinSDKRoot\include\$WinSDKVersion"
    $WinSDKIncludePath = "$WinSDKVerIncludeRoot\ucrt;$WinSDKVerIncludeRoot\um;$WinSDKVerIncludeRoot\shared;$WinSDKVerIncludeRoot\winrt;$WinSDKVerIncludeRoot\cppwinrt"
    $WinSDKVerLibRoot = "$CustomWinSDKRoot\lib\$WinSDKVersion"

    $env:WindowsLibPath = "$CustomWinSDKRoot\UnionMetadata\$WinSDKVersion;$CustomWinSDKRoot\References\$WinSDKVersion"
    $env:WindowsSdkBinPath = "$CustomWinSDKRoot\bin"
    $env:WindowsSDKLibVersion = "$WinSDKVersion\"
    $env:WindowsSdkVerBinPath = "$CustomWinSDKRoot\bin\$WinSDKVersion"
    $env:WindowsSdkDir = $CustomWinSDKRoot
    $env:WindowsSDKVersion = "$WinSDKVersion\"

    $env:EXTERNAL_INCLUDE += ";$WinSDKIncludePath"
    $env:INCLUDE += ";$WinSDKIncludePath"
    $env:LIB += ";$WinSDKVerLibRoot\ucrt\$($Platform.Architecture.ShortName);$WinSDKVerLibRoot\um\$($Platform.Architecture.ShortName)"
    $env:LIBPATH += ";$env:WindowsLibPath"
    $env:PATH += ";$env:WindowsSdkVerBinPath\$($Platform.Architecture.ShortName);$env:WindowsSdkBinPath\$($Platform.Architecture.ShortName)"
    $env:UCRTVersion = $WinSDKVersion
    $env:UniversalCRTSdkDir = $CustomWinSDKRoot
  }
}

function Write-PList {
  [CmdletBinding(PositionalBinding = $false)]
  param
  (
    [Parameter(Mandatory = $true)]
    [PSCustomObject] $Settings,
    [Parameter(Mandatory = $true)]
    [string] $Path
  )

  Invoke-Program (Get-PythonExecutable) @("-c", "import plistlib; print(str(plistlib.dumps($(($Settings | ConvertTo-JSON -Compress) -replace '"', "'")), encoding='utf-8'))") `
      -OutFile $Path
}

## Building CMake projects.

function Add-KeyValueIfNew([hashtable]$Hashtable, [string]$Key, [string]$Value) {
  if (-not $Hashtable.Contains($Key)) {
    $Hashtable.Add($Key, $Value)
  }
}

function Add-FlagsDefine([hashtable]$Defines, [string]$Name, [string[]]$Value) {
  $Value = @($Value | Where-Object { $null -ne $_ })
  if ($Value.Count -eq 0) {
    return
  }

  if ($Defines.Contains($Name)) {
    $Defines[$name] = @($Defines[$name] | Where-Object { $null -ne $_ }) + $Value
  } else {
    $Defines.Add($Name, $Value)
  }
}

function ConvertTo-CMakeArgument([string] $Argument) {
  # Backslashes in CMakeCache.txt are escape characters, but the synthetic CAS
  # roots deliberately use a UNC spelling. Preserve the complete synthetic
  # path while normalizing ordinary Windows path separators. A synthetic path
  # may be the complete argument or the value of an option using `=`.
  $SyntheticPath = $Argument.IndexOf('\\swift\')
  if ($SyntheticPath -eq 0 -or
      ($SyntheticPath -gt 0 -and $Argument[$SyntheticPath - 1] -eq '=')) {
    $Prefix = $Argument.Substring(0, $SyntheticPath).Replace("\", "/")
    $Path = $Argument.Substring($SyntheticPath).Replace('$', '$$')
    return $Prefix + $Path
  }

  # Preserve a leading double backslash for ordinary UNC paths, while using
  # forward slashes for the remaining components as before. As above, the UNC
  # path may be the value of an option using `=`.
  $UNCPath = if ($Argument.StartsWith("\\")) {
    0
  } else {
    $OptionValue = $Argument.IndexOf("=\\")
    if ($OptionValue -ge 0) { $OptionValue + 1 } else { -1 }
  }
  if ($UNCPath -lt 0) {
    return $Argument.Replace("\", "/")
  }

  $Prefix = $Argument.Substring(0, $UNCPath).Replace("\", "/")
  $Suffix = $Argument.Substring($UNCPath + 2).Replace("\", "/")
  return "$Prefix\\$Suffix"
}

enum DriverStyle {
  CL
  ClangCL
  GNU
  Swift
}

$Assemblers = @{
  MSVC = @{
    Executable        = { param([Hashtable] $Platform)
      if ($Platform.Architecture.VSName -eq "x86") { "ml.exe" } else { "ml64.exe" }
    }
    Dialect           = "ASM_MASM"
    Flags             = { param([Hashtable] $Platform)
      @("/nologo", "/quiet")
    }
    DebugFlags        = { param([string] $Format)
      @()
    }
    AssumeFunctional  = $true
  }

  Pinned = @{
    Executable        = { param([Hashtable] $Platform)
      Join-Path -Path (Get-PinnedToolchainToolsDir) -ChildPath "clang-cl.exe"
    }
    Dialect           = "ASM"
    DriverStyle       = [DriverStyle]::ClangCL
    Flags             = { param([Hashtable] $Platform)
      @("--target=$($Platform.Triple)")
    }
    DebugFlags        = { param([string] $Format)
      if ($Format -eq "dwarf") { @("-clang:-gdwarf") } else { @("-clang:-gcodeview") }
    }
    AssumeFunctional  = $false
  }

  Stage1 = @{
    Executable        = { param([Hashtable] $Platform)
      [IO.Path]::Combine((Get-ProjectToolchainBin $BuildPlatform Stage1Compilers), "clang-cl.exe")
    }
    Dialect           = "ASM"
    DriverStyle       = [DriverStyle]::ClangCL
    Flags             = { param([Hashtable] $Platform)
      @("--target=$($Platform.Triple)")
    }
    DebugFlags        = { param([string] $Format)
      if ($Format -eq "dwarf") { @("-clang:-gdwarf") } else { @("-clang:-gcodeview") }
    }
    AssumeFunctional  = $true
  }
}

function Invoke-CMakeProject {
  [CmdletBinding(PositionalBinding = $false)]
  param
  (
    [string] $Src,
    [string] $Bin,
    [string] $InstallTo = "",
    [hashtable] $Platform,
    [string] $Generator = "Ninja",
    [string] $CacheScript = "",
    [Hashtable] $Assembler = $null,
    [Hashtable] $CCompiler = $null,
    [Hashtable] $CXXCompiler = $null,
    [Hashtable] $SwiftCompiler = $null,
    [switch] $AddAndroidCMakeEnv = $false,
    [string] $SwiftSDK = $null,
    [hashtable] $Defines = @{}, # Values are either single strings or arrays of flags
    [string[]] $BuildTargets = @()
  )

  Write-Host -ForegroundColor Cyan "[$([DateTime]::Now.ToString("yyyy-MM-dd HH:mm:ss"))] Building '$Src' to '$Bin' ..."

  $Stopwatch = [Diagnostics.Stopwatch]::StartNew()

  Invoke-IsolatingEnvVars {
    if ($Platform.OS -eq [OS]::Windows) {
      Invoke-VsDevShell $Platform
    }

    if ($AddAndroidCMakeEnv) {
      # Set generic android options if we need to build an Android runtime component
      # while building the compiler. Use an environment variable to pass it, to
      # ensure that it can be accessed from the cmake cache file.
      $env:NDKPATH = Get-AndroidNDKPath
    }

    $UseASM = $Assembler -ne $null
    $UseC = $CCompiler -ne $null
    $UseCXX = $CXXCompiler -ne $null
    $UseSwift = $SwiftCompiler -ne $null
    $PlatformDebugFormat = $Platform.DebugFormat

    function Add-LinkerFlagsDefine([hashtable]$Defines, [string[]]$Value) {
      $Value = $Value | ForEach-Object { "LINKER:$_" }
      Add-FlagsDefine $Defines CMAKE_EXE_LINKER_FLAGS $Value
      Add-FlagsDefine $Defines CMAKE_SHARED_LINKER_FLAGS $Value
    }

    function Add-SharedLinkerFlagsDefine([hashtable]$Defines, [string[]]$Value) {
      $Value = $Value | ForEach-Object { "LINKER:$_" }
      Add-FlagsDefine $Defines CMAKE_SHARED_LINKER_FLAGS $Value
      Add-FlagsDefine $Defines CMAKE_MODULE_LINKER_FLAGS $Value
    }

    # Add additional defines (unless already present)
    $Defines = $Defines.Clone()

    # CMake configuration.
    $env:CMAKE_ROOT = (Get-CMake).CMakeRoot
    $CMakeBin = (Get-CMake).Path
    # Enable CMP0181: Link command-line fragment variables are parsed and re-quoted.
    Add-KeyValueIfNew $Defines CMAKE_POLICY_DEFAULT_CMP0181 NEW
    # Enable CMP0214: Honor CMAKE_EXE_LINKER_FLAGS for Swift executable targets.
    Add-KeyValueIfNew $Defines CMAKE_POLICY_DEFAULT_CMP0214 NEW

    Add-KeyValueIfNew $Defines CMAKE_BUILD_TYPE Release

    # Avoid specifying `CMAKE_SYSTEM_NAME` and `CMAKE_SYSTEM_PROCESSOR` on
    # Windows and in the case that we are not cross-compiling.
    #
    # TODO(etcwilde) consider removing this once we have removed
    # SwiftSupport.cmake across the project.
    if (($Platform.OS -ne [OS]::Windows) -or ($Platform.Architecture.CMakeName -ne $BuildPlatform.Architecture.CMakeName)) {
      Add-KeyValueIfNew $Defines CMAKE_SYSTEM_NAME $Platform.OS.ToString()
      Add-KeyValueIfNew $Defines CMAKE_SYSTEM_PROCESSOR $Platform.Architecture.CMakeName
    }

    # Always prefer the CONFIG format for the packages so that we can build
    # against the build tree.
    Add-KeyValueIfNew $Defines CMAKE_FIND_PACKAGE_PREFER_CONFIG YES

    switch ($Platform.OS) {
      Windows {
        if ($UseASM) {
          $ASMDialect = $Assembler.Dialect

          Add-KeyValueIfNew $Defines "CMAKE_${ASMDialect}_COMPILER" (& $Assembler.Executable $Platform)
          Add-KeyValueIfNew $Defines "CMAKE_${ASMDialect}_FLAGS" (& $Assembler.Flags $Platform)

          # CMake's assembler detection computes the MSVC-like frontend
          # correctly but does not cache CMAKE_<ASMDialect>_SIMULATE_ID and
          # CMAKE_<ASMDialect>_COMPILER_FRONTEND_VARIANT. On every re-configure,
          # the assembler is reloaded from the saved compiler file with both
          # fields empty, the Ninja generator then misidentifies it as GCC on
          # Windows and rewrites the include path with forward slashes,
          # resulting in a full rebuild.
          Add-KeyValueIfNew $Defines "CMAKE_${ASMDialect}_SIMULATE_ID" MSVC
          Add-KeyValueIfNew $Defines "CMAKE_${ASMDialect}_COMPILER_FRONTEND_VARIANT" MSVC

          if ($ASMDialect -eq "ASM") {
            Add-KeyValueIfNew $Defines CMAKE_ASM_COMPILE_OPTIONS_MSVC_RUNTIME_LIBRARY_MultiThreadedDLL "/MD"

            if ($DebugInfo) {
              # CMake's MSVC_DEBUG_INFORMATION_FORMAT support also applies to ASM
              # targets, but clang-cl-as-ASM does not get a built-in mapping for
              # the Embedded format. Provide the mapping before setting the global
              # CMAKE_MSVC_DEBUG_INFORMATION_FORMAT below. MASM has no equivalent.
              Add-FlagsDefine $Defines CMAKE_ASM_COMPILE_OPTIONS_MSVC_DEBUG_INFORMATION_FORMAT_Embedded `
                $(& $Assembler.DebugFlags $PlatformDebugFormat)
            }
          }
        }

        if ($UseC) {
          Add-KeyValueIfNew $Defines CMAKE_C_COMPILER $CCompiler.Executable
          Add-KeyValueIfNew $Defines CMAKE_C_COMPILER_TARGET $Platform.Triple
          Add-FlagsDefine $Defines CMAKE_C_FLAGS $CCompiler.Flags

          if ($DebugInfo) {
            Add-FlagsDefine $Defines CMAKE_C_FLAGS $(& $CCompiler.DebugFlags $PlatformDebugFormat)
          }
        }

        if ($UseCXX) {
          Add-KeyValueIfNew $Defines CMAKE_CXX_COMPILER $CXXCompiler.Executable
          Add-KeyValueIfNew $Defines CMAKE_CXX_COMPILER_TARGET $Platform.Triple
          Add-FlagsDefine $Defines CMAKE_CXX_FLAGS $CXXCompiler.Flags

          # With clang-cl, CMake generates MSVC-style archive rules (/nologo /out:...).
          # If llvm-lib.exe is not found next to clang-cl.exe, CMake can fall back to
          # whatever 'ar' is on PATH (e.g. the installed toolchain's POSIX ar.exe),
          # causing a flags mismatch.  Explicitly pin CMAKE_AR to llvm-lib.exe from
          # the compiler bin directory so the right tool is always selected.
          if ($CXXCompiler.DriverStyle -eq [DriverStyle]::ClangCL) {
            $librarian = [IO.Path]::Combine([IO.Path]::GetDirectoryName($CXXCompiler.Executable), "llvm-lib.exe")
            if (Test-Path $librarian) {
              Add-KeyValueIfNew $Defines CMAKE_AR $librarian
            }
          }

          if ($DebugInfo) {
            Add-FlagsDefine $Defines CMAKE_CXX_FLAGS $(& $CXXCompiler.DebugFlags $PlatformDebugFormat)
          }
        }

        if ($UseSwift) {
          if ($SwiftCompiler.AssumeFunctional) {
            Add-KeyValueIfNew $Defines CMAKE_Swift_COMPILER_WORKS "YES"
          }

          Add-KeyValueIfNew $Defines CMAKE_Swift_COMPILER $SwiftCompiler.Executable
          Add-KeyValueIfNew $Defines CMAKE_Swift_COMPILER_TARGET $Platform.Triple
          # Skip compiler ID detection: avoids compiling+scanning a multi-MB test binary on every configure.
          Add-KeyValueIfNew $Defines CMAKE_Swift_COMPILER_ID "Apple"

          Add-FlagsDefine $Defines CMAKE_Swift_FLAGS $SwiftCompiler.Flags
          if ($SwiftSDK) {
            Add-FlagsDefine $Defines CMAKE_Swift_FLAGS @("-sdk", $SwiftSDK)
          }
          if ($DebugInfo) {
            Add-FlagsDefine $Defines CMAKE_Swift_FLAGS $(& $SwiftCompiler.DebugFlags $PlatformDebugFormat)
          } else {
            Add-FlagsDefine $Defines CMAKE_Swift_FLAGS @("-gnone")
          }

          # CMake 3.30+ passes all linker flags to Swift as the linker driver,
          # including those from the internal CMake modules files, without
          # a `-Xlinker` prefix. This causes build failures as Swift cannot
          # parse linker flags.
          # Overwrite the release linker flags to be empty to avoid this.
          Add-KeyValueIfNew $Defines CMAKE_EXE_LINKER_FLAGS_RELEASE ""
          Add-KeyValueIfNew $Defines CMAKE_SHARED_LINKER_FLAGS_RELEASE ""
        }

        Add-LinkerFlagsDefine $Defines @("/INCREMENTAL:NO", "/OPT:REF", "/OPT:ICF")
        Add-SharedLinkerFlagsDefine $Defines @("/MANIFEST:NO")
        Add-KeyValueIfNew $Defines CMAKE_USER_MAKE_RULES_OVERRIDE `
          "$SourceCache\swift\utils\windows-clang-overrides.cmake"

        if ($DebugInfo) {
          if ($UseASM -or $UseC -or $UseCXX) {
            # Prefer `/Z7` over `/ZI`
            # By setting the debug information format, the appropriate C/C++
            # flags will be set for codeview debug information format so there
            # is no need to set them explicitly above.
            Add-KeyValueIfNew $Defines CMAKE_MSVC_DEBUG_INFORMATION_FORMAT Embedded
            Add-KeyValueIfNew $Defines CMAKE_POLICY_DEFAULT_CMP0141 NEW
            Add-LinkerFlagsDefine $Defines @("/DEBUG")
          }
        }
      }

      Android {
        $AndroidNDKPath = Get-AndroidNDKPath
        $AndroidPrebuiltRoot = "$AndroidNDKPath\toolchains\llvm\prebuilt\$($BuildPlatform.OS.ToString().ToLowerInvariant())-$($BuildPlatform.Architecture.LLVMName)"
        $AndroidSysroot = "$AndroidPrebuiltRoot\sysroot"

        Add-KeyValueIfNew $Defines CMAKE_ANDROID_API "$AndroidAPILevel"
        Add-KeyValueIfNew $Defines CMAKE_ANDROID_ARCH_ABI $Platform.Architecture.ABI
        Add-KeyValueIfNew $Defines CMAKE_ANDROID_NDK "$AndroidNDKPath"
        # Use the shared C++ runtime so that libraries like libswiftCore and
        # _FoundationICU don't carry their own copy.
        Add-KeyValueIfNew $Defines CMAKE_ANDROID_STL_TYPE c++_shared
        Add-KeyValueIfNew $Defines CMAKE_SYSROOT "$AndroidSysroot"

        if ($UseASM) {
        }

        if ($UseC) {
          Add-KeyValueIfNew $Defines CMAKE_C_COMPILER_TARGET $Platform.Triple
          Add-FlagsDefine $Defines CMAKE_C_FLAGS $CCompiler.Flags
          if ($DebugInfo) {
            Add-FlagsDefine $Defines CMAKE_C_FLAGS $(& $CCompiler.DebugFlags $PlatformDebugFormat)
          }
        }

        if ($UseCXX) {
          Add-KeyValueIfNew $Defines CMAKE_CXX_COMPILER_TARGET $Platform.Triple
          Add-FlagsDefine $Defines CMAKE_CXX_FLAGS $CXXCompiler.Flags
          if ($DebugInfo) {
            Add-FlagsDefine $Defines CMAKE_CXX_FLAGS $(& $CXXCompiler.DebugFlags $PlatformDebugFormat)
          }
        }

        if ($UseSwift) {
          if ($SwiftCompiler.AssumeFunctional) {
            Add-KeyValueIfNew $Defines CMAKE_Swift_COMPILER_WORKS "YES"
          }

          # FIXME(compnerd) remove this once the old runtimes build path is removed.
          Add-KeyValueIfNew $Defines SWIFT_ANDROID_NDK_PATH "$AndroidNDKPath"

          Add-KeyValueIfNew $Defines CMAKE_Swift_COMPILER $SwiftCompiler.Executable
          Add-KeyValueIfNew $Defines CMAKE_Swift_COMPILER_TARGET $Platform.Triple
          # Skip compiler ID detection: avoids compiling+scanning a multi-MB test binary on every configure.
          Add-KeyValueIfNew $Defines CMAKE_Swift_COMPILER_ID "Apple"

          Add-FlagsDefine $Defines CMAKE_Swift_FLAGS $SwiftCompiler.Flags
          if ($SwiftSDK) {
            # TODO: CMake does not yet have support for passing `CMAKE_SYSROOT`
            # to the Swift compiler yet.  Once we have that, we can drop
            # `-sysroot $AndroidSysroot` here.
            Add-FlagsDefine $Defines CMAKE_Swift_FLAGS @("-sdk", $SwiftSDK, "-sysroot", $AndroidSysroot)
          }
          if ($DebugInfo) {
            Add-FlagsDefine $Defines CMAKE_Swift_FLAGS $(& $SwiftCompiler.DebugFlags $PlatformDebugFormat)
          } else {
            Add-FlagsDefine $Defines CMAKE_Swift_FLAGS @("-gnone")
          }

          Add-FlagsDefine $Defines CMAKE_Swift_FLAGS @(
            "-Xclang-linker", "-target", "-Xclang-linker", $Platform.Triple,
            "-Xclang-linker", "--sysroot", "-Xclang-linker", $AndroidSysroot,
            "-Xclang-linker", "-resource-dir", "-Xclang-linker", "${AndroidPrebuiltRoot}\lib\clang\$($(Get-AndroidNDK).ClangVersion)"
          )
        }

        if (($UseASM -and $Assembler.AssumeFunctional) -or ($UseC -and $CCompiler.AssumeFunctional) -or ($UseCXX -and $CXXCompiler.AssumeFunctional)) {
          # Use a built lld linker as the Android's NDK linker might be too old
          # and not support all required relocations needed by the Swift
          # runtime.
          $Executable = if ($UseC) {
            $CCompiler.Executable
          } elseif ($UseCXX) {
            $CXXCompiler.Executable
          } elseif ($UseASM) {
            (& $Assembler.Executable $Platform)
          }
          $ld = Join-Path -Path (Split-Path $Executable) -ChildPath "ld.lld"
          if ($UseSwift) {
            # The Android NDK injects `-Wl,<arg>` flags into
            # `CMAKE_*_LINKER_FLAGS` via `CMAKE_*_LINKER_FLAGS_INIT` variables.
            # CMake 3.30+ passes these to the Swift driver, which doesn't
            # understand the `-Wl,` syntax. Pre-set the flags in a portable form
            # (`-Xlinker <arg>`) from the command line as this takes precedence
            # over the NDK's `*_INIT` mechanism.
            #
            # `--ld-path` and `-Qunused-arguments` are Clang driver flags,
            # handled via `CMAKE_PROJECT_INCLUDE` with a `LINK_LANGUAGE` guard,
            # so they do not affect Swift linking.
            $AndroidLinkerFlags = @(
              "-Xlinker", "--build-id=sha1",
              "-Xlinker", "--no-rosegment",
              "-Xlinker", "--no-undefined-version",
              "-Xlinker", "--fatal-warnings",
              "-Xlinker", "--gc-sections",
              "-Xlinker", "--no-undefined"
            )
            Add-FlagsDefine $Defines CMAKE_SHARED_LINKER_FLAGS $AndroidLinkerFlags
            Add-FlagsDefine $Defines CMAKE_EXE_LINKER_FLAGS ($AndroidLinkerFlags + @("-Xlinker", "--gc-sections"))
            Add-FlagsDefine $Defines CMAKE_MODULE_LINKER_FLAGS $AndroidLinkerFlags
            Add-KeyValueIfNew $Defines SWIFT_ANDROID_LD_PATH $ld
            Add-KeyValueIfNew $Defines CMAKE_PROJECT_INCLUDE "$SourceCache\swift\utils\android-overrides.cmake"
          } else {
            # Clang Runtime explicitly sets linker flags for every target,
            # making the `add_link_options()` approach via
            # `CMAKE_PROJECT_INCLUDE` not viable. Since the problem that the
            # above block aims to solve only concerns projects that use Swift,
            # we can get away with just overriding `CMAKE_*_LINKER_FLAGS` for
            # non-Swift projects.
            Add-FlagsDefine $Defines CMAKE_SHARED_LINKER_FLAGS "--ld-path=$ld"
            Add-FlagsDefine $Defines CMAKE_EXE_LINKER_FLAGS "--ld-path=$ld"
          }
        }

        # TODO(compnerd) we should understand why CMake does not understand
        # that the object file format is ELF when targeting Android on Windows.
        # This indication allows it to understand that it can use `chrpath` to
        # change the RPATH on the dynamic libraries.
        Add-FlagsDefine $Defines CMAKE_EXECUTABLE_FORMAT "ELF"
      }
    }

    if ($UseSwift) {
      Add-FlagsDefine $Defines CMAKE_Swift_FLAGS @(
        "-module-cache-path", $ModuleCache
      )
    }

    if ($EnableCaching) {
      $env:LLVM_CACHE_CAS_PATH = "$ObjectStore"
      $SyntheticSourceCache = '\\swift\SourceCache$'
      $SyntheticBinaryCache = '\\swift\BinaryCache$'
      $CASPrefixMappings = [ordered]@{
        [IO.Path]::GetFullPath($SourceCache.FullName) = $SyntheticSourceCache;
        [IO.Path]::GetFullPath($BinaryCache.FullName) = $SyntheticBinaryCache;
      }
      $env:LLVM_CACHE_PREFIX_MAPS = ($CASPrefixMappings.GetEnumerator() | ForEach-Object {
        "$($_.Key)=$($_.Value)"
      }) -join ";"

      # Skip the clang-cache launcher when targeting Android: cmake auto-detects
      # the NDK's clang (e.g. 19.x) as the actual compiler, but the launcher
      # we'd point at lives under Stage1Compilers (a newer LLVM, e.g. 21.x).
      # The version skew makes the in-process dep scanner look for builtin
      # headers (`stddef.h`, `float.h`, ...) under the wrong resource-dir
      # layout and fail with "CAS-based dependency scan failed: failed to get
      # include-tree".  Compiler-rt builds for Android are fast enough without
      # the launcher.
      $LauncherSafe = ($Platform.OS -ne [OS]::Android)

      # The dependency scanner presents source inputs to Clang using the
      # synthetic paths from LLVM_CACHE_PREFIX_MAPS. This covers source paths
      # in debug info, coverage, and macros without putting a host-specific
      # `-ffile-prefix-map=<physical>=<synthetic>` in the cached command. Set
      # the remaining compilation directory explicitly, and omit the CodeView
      # command line because it contains the physical scanner replay mappings.
      $ClangCachingFlags = @("-ffile-compilation-dir=$SyntheticBinaryCache")
      if ($DebugInfo) {
        $ClangCachingFlags += "-gno-codeview-command-line"
      }

      if ($LauncherSafe -and $UseC -and $CCompiler.DriverStyle -ne [DriverStyle]::CL) {
        Add-FlagsDefine $Defines CMAKE_C_FLAGS $ClangCachingFlags
        Add-KeyValueIfNew $Defines CMAKE_C_COMPILER_LAUNCHER `
            (Join-Path -Path (Split-Path $CCompiler.Executable) -ChildPath "clang-cache.exe")
      }

      if ($LauncherSafe -and $UseCXX -and $CXXCompiler.DriverStyle -ne [DriverStyle]::CL) {
        Add-FlagsDefine $Defines CMAKE_CXX_FLAGS $ClangCachingFlags
        Add-KeyValueIfNew $Defines CMAKE_CXX_COMPILER_LAUNCHER `
            (Join-Path -Path (Split-Path $CXXCompiler.Executable) -ChildPath "clang-cache.exe")
      }

      if ($UseSwift) {
        $SwiftCachingFlags = @(
          "-explicit-module-build",
          "-cache-compile-job",
          "-cas-path", $ObjectStore,
          "-incremental-dependency-scan",
          "-file-compilation-dir", $SyntheticBinaryCache
        )

        if ($SwiftCompiler.SourceInfoMapping) {
          $SwiftCachingFlags += @("-Xfrontend", "-prefix-map-sourceinfo")
        }

        foreach ($Mapping in $CASPrefixMappings.GetEnumerator()) {
          $SwiftCachingFlags += @(
            "-scanner-prefix-map-paths", $Mapping.Key, $Mapping.Value
          )
        }

        Add-FlagsDefine $Defines CMAKE_Swift_FLAGS $SwiftCachingFlags
      }
    }

    if ($InstallTo) {
      Add-KeyValueIfNew $Defines CMAKE_INSTALL_PREFIX $InstallTo
    }

    Add-KeyValueIfNew $Defines CMAKE_MAKE_PROGRAM "$((Get-Ninja).Path)"

    # Generate the project
    $cmakeGenerateArgs = @("-B", $Bin, "-S", $Src, "-G", $Generator)
    if ($CacheScript) {
      $cmakeGenerateArgs += @("-C", $CacheScript)
    }
    foreach ($Define in ($Defines.GetEnumerator() | Sort-Object Name)) {
      # The quoting gets tricky to support defines containing compiler flags args,
      # some of which can contain spaces, for example `-D` `Flags=-flag "C:/Program Files"`
      # Avoid backslashes since they are going into CMakeCache.txt,
      # where they are interpreted as escapes.
      if ($Define.Value -is [string]) {
        # Single token value, no need to quote spaces, the splat operator does the right thing.
        $Value = ConvertTo-CMakeArgument $Define.Value
      } else {
        # Flags array, multiple tokens, quoting needed for tokens containing spaces
        $Value = ""
        foreach ($Arg in $Define.Value) {
          if ($Value.Length -gt 0) {
            $Value += " "
          }

          $ArgWithForwardSlashes = ConvertTo-CMakeArgument $Arg
          if ($ArgWithForwardSlashes.Contains(" ")) {
            # Escape the quote so it makes it through. PowerShell 5 and Core
            # handle quotes differently, so we need to check the version.
            $quote = if ($PSEdition  -eq "Core") { '"' } else { '\"' }
            $Value += "$quote$ArgWithForwardSlashes$quote"
          } else {
            $Value += $ArgWithForwardSlashes
          }
        }
      }

      $cmakeGenerateArgs += @("-D", "$($Define.Key)=$Value")
    }

    Write-Host "$CMakeBin $cmakeGenerateArgs"
    Invoke-Program $CMakeBin $cmakeGenerateArgs

    # Build all requested targets in one invocation. Test targets such as
    # ExperimentalTest do not depend on the default target, so build it first.
    if ($BuildTargets -contains "default") {
      Invoke-Program $CMakeBin @("--build", $Bin)
    }
    $Targets = @($BuildTargets | Where-Object { $_ -ne "default" })
    if ($Targets.Length -gt 0) {
      Invoke-Program $CMakeBin (@("--build", $Bin, "--target") + $Targets)
    }

    if ($BuildTargets.Length -eq 0 -and $InstallTo) {
      Invoke-Program $CMakeBin @("--build", $Bin, "--target", "install")
    }
  }

  Write-Host -ForegroundColor Cyan "[$([DateTime]::Now.ToString("yyyy-MM-dd HH:mm:ss"))] Finished building '$Src' to '$Bin' in $($Stopwatch.Elapsed)"
  Write-Host ""
}

<#
.SYNOPSIS
Sets the paths and options that the other functions use.

.DESCRIPTION
Sets $KnownPlatforms, $HostPlatform, $BuildPlatform, $Compilers and the other
variables that the module exports. It also sets CLANG_MODULE_CACHE_PATH and
clears SDKROOT for the process, and fails in a Visual Studio developer shell,
whose variables would confuse the shells that the build starts. Calling it again
starts over.

.PARAMETER Dependencies
What Get-Dependencies returned.

.PARAMETER SourceCache
The path to the sources of the projects.

.PARAMETER BinaryCache
The path to the build trees.

.PARAMETER BuildRoot
The path to the image of the toolchain and the SDKs.

.PARAMETER ObjectStore
The path to the compiler cache, with -EnableCaching.

.PARAMETER ProductVersion
The version of the toolchain, which names its directories in the image.

.PARAMETER HostArchName
The architecture where the toolchain will run. Valid values: AMD64, ARM64

.PARAMETER AndroidAPILevel
The API level of the Android SDKs.

.PARAMETER UseHostToolchain
Build the C and C++ code of the host with MSVC rather than with the pinned
toolchain.

.PARAMETER WindowsSDKLinkModes
How to link the libraries of the Windows SDKs: dynamic, static, or both.

.PARAMETER AndroidSDKLinkModes
How to link the libraries of the Android SDKs: dynamic, static, or both.

.PARAMETER DebugInfo
Build with debug information.

.PARAMETER EnableCaching
Cache the compilations in -ObjectStore.

.EXAMPLE
PS> $Dependencies = Get-Dependencies -ArtifactCache S:\ArtifactCache
PS> Initialize-BuildSupport -Dependencies $Dependencies -SourceCache S:\SourceCache -BinaryCache S:\b -BuildRoot S:\
#>
function Initialize-BuildSupport {
  [CmdletBinding(PositionalBinding = $false)]
  param
  (
    [Parameter(Mandatory = $true)]
    [System.Collections.IDictionary] $Dependencies,
    [Parameter(Mandatory = $true)]
    [string] $SourceCache,
    [Parameter(Mandatory = $true)]
    [string] $BinaryCache,
    [Parameter(Mandatory = $true)]
    [string] $BuildRoot,
    [string] $ObjectStore = "",
    [string] $ProductVersion = "0.0.0",
    [ValidateSet("AMD64", "ARM64")]
    [string] $HostArchName = $BuildArchName,
    [ValidateRange(21, 36)]
    [int] $AndroidAPILevel = 23,
    [bool] $UseHostToolchain = $true,
    [ValidateSet("dynamic", "static")]
    [string[]] $WindowsSDKLinkModes = @("dynamic", "static"),
    [ValidateSet("dynamic", "static")]
    [string[]] $AndroidSDKLinkModes = @("dynamic", "static"),
    [switch] $DebugInfo,
    [switch] $EnableCaching
  )

  $script:Dependencies = $Dependencies
  $script:SourceCache = $SourceCache
  $script:BinaryCache = $BinaryCache
  $script:BuildRoot = $BuildRoot
  $script:ObjectStore = $ObjectStore
  $script:ProductVersion = $ProductVersion
  $script:HostArchName = $HostArchName
  $script:AndroidAPILevel = $AndroidAPILevel
  $script:DebugInfo = $DebugInfo
  $script:EnableCaching = $EnableCaching

  # Share Clang modules across build phases without using the per-user cache.
  $script:ModuleCache = "$BinaryCache\ModuleCache"
  $env:CLANG_MODULE_CACHE_PATH = $ModuleCache

  # Avoid being run in a "Developer" shell since this script launches its own sub-shells targeting
  # different architectures, and these variables cause confusion.
  if ($env:VSCMD_ARG_HOST_ARCH -or $env:VSCMD_ARG_TGT_ARCH) {
    throw "At least one of VSCMD_ARG_HOST_ARCH and VSCMD_ARG_TGT_ARCH is set, which is incompatible with this script. Likely need to run outside of a Developer shell."
  }

  # Prevent elsewhere-installed swift modules from confusing our builds.
  $env:SDKROOT = ""

  $script:KnownPlatforms = @{
    WindowsARM64 = @{
      OS = [OS]::Windows;
      Triple = "aarch64-unknown-windows-msvc";
      Architecture = @{
        VSName = "arm64";
        CMakeName = "ARM64";
        LLVMName = "aarch64";
        ShortName = "arm64";
      };
      BinaryDir = "bin64a";
      Cache = @{};
      LinkModes = $WindowsSDKLinkModes;
      DebugFormat = "codeview";
    };

    WindowsX64 = @{
      OS = [OS]::Windows;
      Triple = "x86_64-unknown-windows-msvc";
      Architecture = @{
        VSName = "amd64";
        CMakeName = "AMD64";
        LLVMName = "x86_64";
        ShortName = "x64";
      };
      BinaryDir = "bin64";
      Cache = @{};
      LinkModes = $WindowsSDKLinkModes;
      DebugFormat = "codeview";
    };

    WindowsX86  = @{
      OS = [OS]::Windows;
      Triple = "i686-unknown-windows-msvc";
      Architecture = @{
        VSName = "x86";
        CMakeName = "i686";
        LLVMName = "i686";
        ShortName = "x86";
      };
      BinaryDir = "bin32";
      Cache = @{};
      LinkModes = $WindowsSDKLinkModes;
      DebugFormat = "codeview";
    };

    AndroidARMv7 = @{
      OS = [OS]::Android;
      Triple = "armv7-unknown-linux-androideabi$AndroidAPILevel";
      Architecture = @{
        ABI = "armeabi-v7a";
        CMakeName = "armv7-a";
        LLVMName = "armv7";
        ShortName = "armv7";
      };
      BinaryDir = "bin32a";
      Cache = @{};
      LinkModes = $AndroidSDKLinkModes;
      DebugFormat = "dwarf";
    };

    AndroidARM64 = @{
      OS = [OS]::Android;
      Triple = "aarch64-unknown-linux-android$AndroidAPILevel";
      Architecture = @{
        ABI = "arm64-v8a";
        CMakeName = "aarch64";
        LLVMName = "aarch64";
        ShortName = "arm64";
      };
      BinaryDir = "bin64a";
      Cache = @{};
      LinkModes = $AndroidSDKLinkModes;
      DebugFormat = "dwarf";
    };

    AndroidX86 = @{
      OS = [OS]::Android;
      Triple = "i686-unknown-linux-android$AndroidAPILevel";
      Architecture = @{
        ABI = "x86";
        CMakeName = "i686";
        LLVMName = "i686";
        ShortName = "x86";
      };
      BinaryDir = "bin32";
      Cache = @{};
      LinkModes = $AndroidSDKLinkModes;
      DebugFormat = "dwarf";
    };

    AndroidX64 = @{
      OS = [OS]::Android;
      Triple = "x86_64-unknown-linux-android$AndroidAPILevel";
      Architecture = @{
        ABI = "x86_64";
        CMakeName = "x86_64";
        LLVMName = "x86_64";
        ShortName = "x64";
      };
      BinaryDir = "bin64";
      Cache = @{};
      LinkModes = $AndroidSDKLinkModes;
      DebugFormat = "dwarf";
    };
  }

  $vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
  $script:VSInstallRoot = & $vswhere -nologo -latest -products "*" -all -prerelease -property installationPath

  $script:HostPlatform = switch ($HostArchName) {
    "AMD64" { $KnownPlatforms[$HostOS.ToString() + "X64"] }
    "ARM64" { $KnownPlatforms[$HostOS.ToString() + "ARM64"] }
    default { throw "Unsupported processor architecture" }
  }

  $script:BuildPlatform = switch ($BuildArchName) {
    "AMD64" { $KnownPlatforms[$BuildOS.ToString() + "X64"] }
    "ARM64" { $KnownPlatforms[$BuildOS.ToString() + "ARM64"] }
    default { throw "Unsupported processor architecture" }
  }

  $script:IsCrossCompiling = $HostArchName -ne $BuildArchName

  # For dev productivity, install the host toolchain directly using CMake.
  # This allows iterating on the toolchain using ninja builds.
  $HostPlatform.ToolchainInstallRoot = "$(Get-InstallDir $HostPlatform)\Toolchains\$ProductVersion+Asserts"
  $HostPlatform.NoAssertsToolchainInstallRoot = "$(Get-InstallDir $HostPlatform)\Toolchains\$ProductVersion+NoAsserts"
  $BuildPlatform.ToolchainInstallRoot = "$(Get-InstallDir $BuildPlatform)\Toolchains\$ProductVersion+Asserts"
  $BuildPlatform.NoAssertsToolchainInstallRoot = "$(Get-InstallDir $BuildPlatform)\Toolchains\$ProductVersion+NoAsserts"

  # Compiler Configurations
  $script:Compilers = @{
    MSVC = @{
      C = @{
        Executable        = "cl.exe"
        DriverStyle       = [DriverStyle]::CL
        Flags             = @("/GS-", "/Gw", "/Gy", "/Oy", "/Oi", "/Zc:inline", "/Zc:preprocessor", "/source-charset:utf-8")
        DebugFlags        = { param([string] $Format)
          @()
        }
        AssumeFunctional  = $false
      }
      CXX = @{
        Executable        = "cl.exe"
        DriverStyle       = [DriverStyle]::CL
        Flags             = @("/GS-", "/Gw", "/Gy", "/Oy", "/Oi", "/Zc:inline", "/Zc:preprocessor", "/Zc:__cplusplus", "/source-charset:utf-8")
        DebugFlags        = { param([string] $Format)
          @()
        }
        AssumeFunctional  = $false
      }
    }

    Stage1 = @{
      C = @{
        Executable        = [IO.Path]::Combine((Get-ProjectToolchainBin $BuildPlatform Stage1Compilers), "clang-cl.exe")
        DriverStyle       = [DriverStyle]::ClangCL
        Flags             = @("/GS-", "/Gw", "/Gy", "/Oy", "/Oi", "/Zc:inline")
        DebugFlags        = { param([string] $Format)
          if ($Format -eq "dwarf") { @("-clang:-gdwarf") } else { @() }
        }
        AssumeFunctional  = $true
      }

      CXX = @{
        Executable        = [IO.Path]::Combine((Get-ProjectToolchainBin $BuildPlatform Stage1Compilers), "clang-cl.exe")
        DriverStyle       = [DriverStyle]::ClangCL
        Flags             = @("/GS-", "/Gw", "/Gy", "/Oy", "/Oi", "/Zc:inline", "/Zc:__cplusplus")
        DebugFlags        = { param([string] $Format)
          if ($Format -eq "dwarf") { @("-clang:-gdwarf") } else { @() }
        }
        AssumeFunctional  = $true
      }

      GNUC = @{
        Executable        = [IO.Path]::Combine((Get-ProjectToolchainBin $BuildPlatform Stage1Compilers), "clang.exe")
        DriverStyle       = [DriverStyle]::GNU
        Flags             = @("-fno-stack-protector", "-ffunction-sections", "-fdata-sections", "-fomit-frame-pointer", "-finline-functions")
        DebugFlags        = { param([string] $Format)
          if ($Format -eq "dwarf") { @("-gdwarf") } else { @("-gcodeview") }
        }
        AssumeFunctional  = $true
      }

      GNUCXX = @{
        Executable        = [IO.Path]::Combine((Get-ProjectToolchainBin $BuildPlatform Stage1Compilers), "clang++.exe")
        DriverStyle       = [DriverStyle]::GNU
        Flags             = @("-fno-stack-protector", "-ffunction-sections", "-fdata-sections", "-fomit-frame-pointer", "-finline-functions")
        DebugFlags        = { param([string] $Format)
          if ($Format -eq "dwarf") { @("-gdwarf") } else { @("-gcodeview") }
        }
        AssumeFunctional  = $true
      }

      Swift = @{
        Executable        = [IO.Path]::Combine((Get-ProjectToolchainBin $BuildPlatform Stage1Compilers), "swiftc.exe")
        DriverStyle       = [DriverStyle]::Swift
        Flags             = @()
        DebugFlags        = { param([string] $Format)
          @("-g", "-debug-info-format=${Format}")
        }
        AssumeFunctional  = $true
        SourceInfoMapping = $true
      }
    }

    Pinned = @{
      C = @{
        Executable        = Join-Path -Path (Get-PinnedToolchainToolsDir) -ChildPath "clang-cl.exe"
        DriverStyle       = [DriverStyle]::ClangCL
        Flags             = @("/GS-", "/Gw", "/Gy", "/Oy", "/Oi", "/Zc:inline")
        DebugFlags        = { param([string] $Format)
          if ($Format -eq "dwarf") { @("-clang:-gdwarf") } else { @() }
        }
        AssumeFunctional  = $false
      }

      CXX = @{
        Executable        = Join-Path -Path (Get-PinnedToolchainToolsDir) -ChildPath "clang-cl.exe"
        DriverStyle       = [DriverStyle]::ClangCL
        Flags             = @("/GS-", "/Gw", "/Gy", "/Oy", "/Oi", "/Zc:inline", "/Zc:__cplusplus")
        DebugFlags        = { param([string] $Format)
          if ($Format -eq "dwarf") { @("-clang:-gdwarf") } else { @() }
        }
        AssumeFunctional  = $false
      }

      Swift = @{
        Executable        = Join-Path -Path (Get-PinnedToolchainToolsDir) -ChildPath "swiftc.exe"
        DriverStyle       = [DriverStyle]::Swift
        Flags             = @()
        DebugFlags        = { param([string] $Format)
          @("-g", "-debug-info-format=${Format}")
        }
        AssumeFunctional  = $false
        SourceInfoMapping = $false
      }
    }
  }

  $Compilers.Host = @{
    C = if ($UseHostToolchain) { $Compilers.MSVC.C } else { $Compilers.Pinned.C }
    CXX = if ($UseHostToolchain) { $Compilers.MSVC.CXX } else { $Compilers.Pinned.CXX }
  }
}

Export-ModuleMember -Variable KnownPlatforms, BuildArchName, HostPlatform, BuildPlatform, IsCrossCompiling, VSInstallRoot, Compilers, Assemblers -Function `
  Initialize-BuildSupport,
  Get-DependencyManifest, Get-AndroidNDK, Get-PythonPath, Get-EmbeddedPythonPath, Get-PythonExecutable,
  Get-EmbeddedPythonInstallDir, Get-CMake, Get-Ninja, Get-PinnedToolchainToolsDir, Get-PinnedToolchainSDK,
  Get-InstallDir, Get-WindowsRuntimeInstallRoot, Get-ProjectBinaryCache, Get-ProjectToolchainRoot,
  Get-ProjectToolchainBin, Get-ProjectCMakeModules, Get-ModuleTriple, Get-PlatformRoot, Get-SwiftSDK,
  Get-SDKRuntimeBin, Get-SDKLibexecDir, Get-CMarkBinaryCache, Get-LLVMVersionMajor, Get-LLVMDylibVersion,
  Copy-File, Copy-Directory, Move-Directory,
  Invoke-Program, Invoke-IsolatingEnvVars, Invoke-VsDevShell, Write-PList,
  Add-KeyValueIfNew, Invoke-CMakeProject
