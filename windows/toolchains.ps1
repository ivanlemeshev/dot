function Test-WindowsMsys2 {
    foreach ($name in @('env.exe', 'bash.exe', 'pacman.exe')) {
        if (-not (Test-Path -LiteralPath "C:\msys64\usr\bin\$name" -PathType Leaf)) { return $false }
    }
    return $true
}

function Assert-WindowsMsys2 {
    if (-not (Test-WindowsMsys2)) { throw 'The MSYS2 runtime is incomplete in C:\msys64.' }
    Invoke-Checked 'C:\msys64\usr\bin\env.exe' @('MSYSTEM=UCRT64', 'CHERE_INVOKING=1', '/usr/bin/bash', '-lc', 'pacman --version')
}

function Install-WindowsMsys2 {
    Write-BootstrapStep 'Check the MSYS2 runtime'
    # NOTE: Portable MSYS2 installations can lack WinGet registration.
    if (-not (Test-WindowsMsys2)) {
        if (Test-Path -LiteralPath 'C:\msys64') {
            throw 'C:\msys64 exists but its MSYS2 runtime is incomplete. Repair that installation before bootstrap.'
        }
        $mise = Find-Mise
        if ($null -eq $mise) { throw 'The mise command is missing.' }
        Invoke-CheckedWithProgress $mise @('bootstrap', 'packages', 'apply', 'winget:MSYS2.MSYS2', '--yes') 'Install MSYS2'
    }
    Assert-WindowsMsys2
}

function Install-WindowsLua {
    param([switch]$UpdatePackages)
    Install-WindowsMsys2
    $msys = 'C:\msys64\usr\bin\env.exe'
    if (-not (Test-Path -LiteralPath $msys)) { throw 'The MSYS2 package is missing from C:\msys64.' }
    $lua = 'C:\msys64\ucrt64\bin\lua.exe'
    $gcc = 'C:\msys64\ucrt64\bin\gcc.exe'
    $gdb = 'C:\msys64\ucrt64\bin\gdb.exe'
    $rocks = 'C:\msys64\ucrt64\bin\luarocks'
    $toolsInstalled = (Test-Path -LiteralPath $lua) -and (Test-Path -LiteralPath $gcc) -and (Test-Path -LiteralPath $gdb) -and (Test-Path -LiteralPath $rocks)
    if (-not $toolsInstalled -or $UpdatePackages) {
        Write-BootstrapStep 'Update MSYS2 packages'
        Invoke-CheckedWithProgress $msys @('MSYSTEM=UCRT64', 'CHERE_INVOKING=1', '/usr/bin/bash', '-lc', 'pacman -Syu --noconfirm') 'Update MSYS2 packages'
        Invoke-CheckedWithProgress $msys @('MSYSTEM=UCRT64', 'CHERE_INVOKING=1', '/usr/bin/bash', '-lc', 'pacman -Syu --noconfirm') 'Complete MSYS2 package update'
    }
    if (-not $toolsInstalled) {
        Write-BootstrapStep 'Install Lua, LuaRocks, GCC, and GDB'
        Invoke-CheckedWithProgress $msys @('MSYSTEM=UCRT64', 'CHERE_INVOKING=1', '/usr/bin/bash', '-lc', 'pacman -S --needed --noconfirm mingw-w64-ucrt-x86_64-lua mingw-w64-ucrt-x86_64-lua-luarocks mingw-w64-ucrt-x86_64-gcc mingw-w64-ucrt-x86_64-gdb') 'Install MSYS2 tools'
    }
    Invoke-Checked $lua @('-v')
    Invoke-Checked $gcc @('--version')
    Invoke-Checked $msys @('MSYSTEM=UCRT64', 'CHERE_INVOKING=1', '/usr/bin/bash', '-lc', 'luarocks --version')
}

function Install-WindowsCompiler {
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
    $components = @(
        'Microsoft.VisualStudio.Component.VC.Tools.x86.x64',
        'Microsoft.VisualStudio.Component.VC.Llvm.Clang',
        'Microsoft.VisualStudio.Component.VC.Llvm.ClangToolset'
    )
    if (-not (Test-Path -LiteralPath $vswhere)) { throw 'The Visual Studio Installer is missing.' }
    $installation = & $vswhere -latest -products '*' -requires $components -property installationPath
    if ($LASTEXITCODE -ne 0) { throw 'Cannot query Visual Studio installations.' }
    if (-not $installation) {
        $existing = & $vswhere -latest -products '*' -property installationPath
        if ($LASTEXITCODE -ne 0) { throw 'Cannot query Visual Studio installations.' }
        $installer = Join-Path (Split-Path -Parent $vswhere) 'setup.exe'
        if ($existing) {
            Write-BootstrapStep 'Add C++ and Clang tools to Visual Studio'
            $arguments = @(
                'modify', '--installPath', "`"$existing`"", '--passive', '--norestart',
                '--add', 'Microsoft.VisualStudio.Workload.VCTools',
                '--add', 'Microsoft.VisualStudio.Component.VC.Llvm.Clang',
                '--add', 'Microsoft.VisualStudio.Component.VC.Llvm.ClangToolset',
                '--includeRecommended'
            )
            $process = Start-Process -FilePath $installer -ArgumentList $arguments -PassThru
            Wait-ProcessWithProgress $process 'Visual Studio component installation' @(0, 3010)
        } else {
            $arguments = @(
                'install', '--id', 'Microsoft.VisualStudio.2022.BuildTools', '--exact', '--source', 'winget',
                '--override', '--wait --passive --norestart --add Microsoft.VisualStudio.Workload.VCTools --add Microsoft.VisualStudio.Component.VC.Llvm.Clang --add Microsoft.VisualStudio.Component.VC.Llvm.ClangToolset --includeRecommended',
                '--accept-package-agreements', '--accept-source-agreements', '--disable-interactivity'
            )
            Invoke-CheckedWithProgress winget $arguments 'Install Visual Studio Build Tools'
        }
        $installation = & $vswhere -latest -products '*' -requires $components -property installationPath
        if ($LASTEXITCODE -ne 0) { throw 'Cannot verify Visual Studio components.' }
    }
    if (-not $installation) { throw 'The Visual Studio C++ compiler or Clang component is missing.' }
    $clang = Join-Path $installation 'VC/Tools/Llvm/bin/clang-cl.exe'
    if (-not (Test-Path -LiteralPath $clang)) {
        $clang = Join-Path $installation 'VC/Tools/Llvm/x64/bin/clang-cl.exe'
    }
    if (-not (Test-Path -LiteralPath $clang)) { throw 'Visual Studio clang-cl is missing.' }
    $versionOutput = & $clang --version | Out-String
    if ($LASTEXITCODE -ne 0 -or $versionOutput -notmatch 'clang version (\d+)') { throw 'Cannot read the Visual Studio clang-cl version.' }
    $clangMajorVersion = [int]$Matches[1]
    if ($clangMajorVersion -lt 19) { throw 'Visual Studio clang-cl 19 or later is required.' }
    Write-Host "Visual Studio clang-cl $clangMajorVersion is ready."
}
