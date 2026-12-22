$ErrorActionPreference = 'Stop'
node (Join-Path $PSScriptRoot 'generate_icons.cjs')
if ($LASTEXITCODE -ne 0) { throw 'Icon generation failed' }
