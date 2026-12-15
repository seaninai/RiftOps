$ErrorActionPreference='Stop'
Push-Location (Split-Path $PSScriptRoot -Parent)
try {
    & g++ -std=c++11 -Wall -Wextra -Werror -ISource/RiftOps Source/RiftOps/RiftSim.cpp Tests/SimTests.cpp -o SimTests.exe
    if ($LASTEXITCODE -ne 0) { throw 'Compilation failed' }
    & .\SimTests.exe
    if ($LASTEXITCODE -ne 0) { throw 'Simulation tests failed' }
} finally { Pop-Location }
