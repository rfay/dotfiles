# Whether a Buildkite job is running, and when the machine last booted.
$os = Get-CimInstance Win32_OperatingSystem
"booted: $($os.LastBootUpTime)"
$jobs = Get-CimInstance Win32_Process -Filter "Name like 'buildkite-agent%'" |
  Where-Object { $_.CommandLine -match 'bootstrap' }
if ($jobs) { $jobs | Select-Object ProcessId, CommandLine | Format-List } else { "no job running" }
