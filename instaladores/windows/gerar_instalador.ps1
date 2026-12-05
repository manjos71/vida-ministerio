# Gera o instalador do Windows com a versão do pubspec.yaml.
# Precisa, no Windows: Flutter, Visual Studio com "Desenvolvimento para desktop com C++" e Inno Setup 6.
# Uso (PowerShell, na pasta do projeto): .\instaladores\windows\gerar_instalador.ps1
# Resultado: dist\vida-ministerio-<versão>-windows-instalador.exe
$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..\..')

$versao = (Select-String -Path pubspec.yaml -Pattern '^version:\s*([\d.]+)\+').Matches[0].Groups[1].Value
flutter build windows --release
if ($LASTEXITCODE -ne 0) { throw 'flutter build windows falhou' }

# O app precisa do runtime do Visual C++; vai junto para funcionar em qualquer PC.
$release = 'build\windows\x64\runner\Release'
foreach ($dll in 'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll') {
  Copy-Item (Join-Path $env:WINDIR "System32\$dll") $release -Force
}

$iscc = @("${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe", "$env:ProgramFiles\Inno Setup 6\ISCC.exe") |
  Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $iscc) { throw 'Inno Setup 6 não encontrado (https://jrsoftware.org/isinfo.php)' }
& $iscc "/DVersao=$versao" 'instaladores\windows\vida-ministerio.iss'
if ($LASTEXITCODE -ne 0) { throw 'Inno Setup falhou' }
Write-Host "dist\vida-ministerio-$versao-windows-instalador.exe"
