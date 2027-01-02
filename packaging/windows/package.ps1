$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '../..')
$version = (Select-String -Path shard.yml -Pattern '^version: (\d+\.\d+\.\d+)$').Matches[0].Groups[1].Value
$dist = (New-Item -ItemType Directory -Force dist).FullName
$exe = Join-Path $dist "ruto-v$version-windows-x86_64.exe"
crystal build src/ruto.cr -Dwithout_openssl --release --no-debug -o $exe
if ($LASTEXITCODE -ne 0) { throw 'Crystal build failed.' }
if ((& $exe --version) -ne "ruto $version") { throw 'Version mismatch.' }
$work = New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid()))
$sha = (Get-FileHash $exe -Algorithm SHA256).Hash.ToLowerInvariant()
New-Item -ItemType Directory -Path "$work/tools" | Out-Null
foreach ($file in 'ruto.nuspec', 'tools/chocolateyinstall.ps1') {
  $content = (Get-Content "packaging/chocolatey/$file.tmpl" -Raw).Replace('__VERSION__', $version).Replace('__SHA256__', $sha)
  [IO.File]::WriteAllText("$work/$file", $content)
}
Push-Location $work
try {
  & $exe --init
  if ($LASTEXITCODE -ne 0) { throw 'Init failed.' }
  if ((& $exe --quiet hello) -ne 'Hello, Ruto!') { throw 'Git shell smoke test failed.' }
  choco pack ruto.nuspec --outputdirectory $dist
  if ($LASTEXITCODE -ne 0) { throw 'Chocolatey packaging failed.' }
} finally {
  Pop-Location
  Remove-Item -Recurse -Force -LiteralPath $work.FullName
}
