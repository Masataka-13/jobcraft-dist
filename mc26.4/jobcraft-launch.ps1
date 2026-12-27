# JobCraft 26.4: Prism launcher pre-launch script (Windows PowerShell 5.1+)
# Prism "pre-launch command":
#   powershell -NoProfile -ExecutionPolicy Bypass -Command "irm https://raw.githubusercontent.com/Masataka-13/jobcraft-dist/main/mc26.4/jobcraft-launch.ps1 | iex"
#
# What it does
#   1. Mods you unchecked in Prism (mods\*.jar.disabled) are renamed back to *.jar for a moment,
#      so packwiz sees them as installed and does not download them again.
#   2. Runs packwiz without a window (updates the pack quietly).
#   3. Renames those mods back to *.jar.disabled, so they stay unchecked.
#   Also removes leftover *.duplicate files, and moves Custom Names (no 26.4 version) to mods-26.3-old.
#   If a disabled mod got a new version (new file name), the new version comes back checked.
# Messages are in English on purpose (the Prism log may not show Japanese correctly).

$ErrorActionPreference = 'Continue'
$pack = 'https://raw.githubusercontent.com/Masataka-13/jobcraft-dist/main/mc26.4/pack.toml'
# raw.githubusercontent.com keeps each file in a cache for about 5 minutes, so right after an update
# old and new files can be mixed (download errors). Use the newest commit id instead of "main":
# that address never changes, so all files always match.
try {
	$sha = (Invoke-RestMethod 'https://api.github.com/repos/Masataka-13/jobcraft-dist/commits/main' -Headers @{ 'User-Agent' = 'jobcraft-launch' } -TimeoutSec 10).sha
	if ($sha) { $pack = "https://raw.githubusercontent.com/Masataka-13/jobcraft-dist/$sha/mc26.4/pack.toml" }
} catch {
	Write-Host "[JobCraft] could not get the newest commit id (using main)"
}
$bootUrl = 'https://github.com/packwiz/packwiz-installer-bootstrap/releases/latest/download/packwiz-installer-bootstrap.jar'

$mc = $env:INST_MC_DIR
if (-not $mc) { $mc = (Get-Location).Path }
$java = $env:INST_JAVA
if (-not $java) { $java = 'java' }
$mods = Join-Path $mc 'mods'
$boot = Join-Path $mc 'packwiz-installer-bootstrap.jar'
New-Item -ItemType Directory -Force $mods | Out-Null

if (-not (Test-Path $boot)) {
	Write-Host "[JobCraft] downloading packwiz-installer-bootstrap.jar"
	Invoke-WebRequest $bootUrl -OutFile $boot -UseBasicParsing
}

# leftovers from the old way (Prism unchecked + packwiz re-downloaded)
Get-ChildItem -LiteralPath $mods -Filter '*.duplicate' -ErrorAction SilentlyContinue | ForEach-Object {
	Write-Host "[JobCraft] remove $($_.Name)"
	Remove-Item -LiteralPath $_.FullName -Force
}

# mods that do not work on 26.4 and are not in the pack (added by hand before) -> mods-26.3-old
# Custom Names: no 26.4 version, and JobCraft has /name now (2026-12-26)
$old = Join-Path $mc 'mods-26.3-old'
Get-ChildItem -LiteralPath $mods -Filter 'customname-*' -ErrorAction SilentlyContinue | ForEach-Object {
	New-Item -ItemType Directory -Force $old | Out-Null
	Write-Host "[JobCraft] move $($_.Name) to mods-26.3-old (does not work on 26.4)"
	Move-Item -LiteralPath $_.FullName -Destination (Join-Path $old $_.Name) -Force
}

# 1. unchecked mods -> *.jar for a moment
$disabled = @()
Get-ChildItem -LiteralPath $mods -Filter '*.jar.disabled' -ErrorAction SilentlyContinue | ForEach-Object {
	$jar = $_.FullName.Substring(0, $_.FullName.Length - '.disabled'.Length)
	if (Test-Path -LiteralPath $jar) {
		# both exist: keep the unchecked state, drop the extra jar
		Remove-Item -LiteralPath $jar -Force
	}
	Rename-Item -LiteralPath $_.FullName -NewName (Split-Path $jar -Leaf)
	$disabled += $jar
}
if ($disabled.Count -gt 0) { Write-Host "[JobCraft] unchecked mods: $($disabled.Count)" }

try {
	# 2. update the pack
	# Prism gives javaw.exe (no console). PowerShell does not wait for javaw, so wait with Start-Process -Wait.
	# -g = no window (no "update" window, no "optional mods" question). Optional mods are chosen in Prism (checkboxes).
	# Some PCs refuse Start-Process ("access denied", e.g. Smart App Control). Then try other ways (2026-12-27):
	#   1. Start-Process with Prism's java   2. java.exe next to it, run directly   3. java from PATH
	$ran = $false
	try {
		$p = Start-Process -FilePath $java -ArgumentList @('-jar', "`"$boot`"", '-g', $pack) -WorkingDirectory $mc -Wait -PassThru -NoNewWindow
		Write-Host "[JobCraft] packwiz finished (exit code $($p.ExitCode))"
		$ran = $true
	}
	catch {
		Write-Host "[JobCraft] packwiz could not run with Start-Process: $_ (trying another way)"
	}
	if (-not $ran) {
		$tries = @()
		$console = $java -replace 'javaw\.exe$', 'java.exe'
		if ($console -ne $java -and (Test-Path -LiteralPath $console)) { $tries += $console }
		$tries += $java
		$tries += 'java'
		Push-Location $mc
		try {
			foreach ($j in ($tries | Select-Object -Unique)) {
				try {
					& $j -jar $boot -g $pack 2>&1 | ForEach-Object { Write-Host $_ }
					Write-Host "[JobCraft] packwiz finished with $j (exit code $LASTEXITCODE)"
					$ran = $true
					break
				}
				catch {
					Write-Host "[JobCraft] packwiz could not run with ${j}: $_"
				}
			}
		}
		finally { Pop-Location }
	}
	if (-not $ran) {
		Write-Host "[JobCraft] packwiz could not run at all (starting the game anyway). Mods may be old: see the JobCraft Discord for help."
	}
}
catch {
	Write-Host "[JobCraft] packwiz could not run: $_ (starting the game anyway)"
}
finally {
	# 3. back to unchecked
	foreach ($jar in $disabled) {
		if (Test-Path -LiteralPath $jar) {
			if (Test-Path -LiteralPath ($jar + '.disabled')) { Remove-Item -LiteralPath $jar -Force }
			else { Rename-Item -LiteralPath $jar -NewName ((Split-Path $jar -Leaf) + '.disabled') }
		}
	}
}
exit 0
