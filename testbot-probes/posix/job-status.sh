# Whether a Buildkite job is running, and how loaded the machine is.
uptime
pgrep -fl "buildkite-agent bootstrap" || echo "no job running"
