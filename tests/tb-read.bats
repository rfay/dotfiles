#!/usr/bin/env bats
#
# Tests for bin/tb-read. They use --dry-run, decode what would be sent, and
# for macOS/Linux runners execute it under /bin/sh here, to show that shell
# syntax in arguments arrives as literal text. Run: bats tests/tb-read.bats

setup() {
  TB="$BATS_TEST_DIRNAME/../bin/tb-read"
  MARK="$BATS_TEST_TMPDIR/pwned"
}

# The script tb-read would run on a macOS/Linux runner.
posix_script() {
  run "$TB" --dry-run "$@"
  [ "$status" -eq 0 ]
  echo "$output" | sed -n 's/^remote:  echo \([A-Za-z0-9+/=]*\) | base64 -d | \/bin\/sh$/\1/p' | base64 -d
}

# The PowerShell tb-read would run on a Windows runner.
ps_script() {
  run "$TB" --dry-run "$@"
  [ "$status" -eq 0 ]
  echo "$output" | sed -n 's/^remote:  powershell .* -EncodedCommand \([A-Za-z0-9+/=]*\)$/\1/p' | base64 -d | iconv -f UTF-16LE -t UTF-8
}

# Each payload would create $MARK if the runner's shell interpreted it.
payloads() {
  printf '%s\n' \
    "x; touch $MARK" \
    "x && touch $MARK" \
    "x | touch $MARK" \
    "\$(touch $MARK)" \
    "\`touch $MARK\`" \
    "'; touch $MARK; '" \
    "x' ; touch $MARK ; echo '" \
    "x > $MARK"
}

@test "posix: shell syntax in arguments is never executed" {
  local p script
  while IFS= read -r p; do
    script=$(posix_script tb-macos-arm64-4 grep -c "$p" /dev/null)
    [ -n "$script" ]
    (cd "$BATS_TEST_TMPDIR" && /bin/sh -c "$script") >/dev/null 2>&1 || true
    if [ -e "$MARK" ]; then
      echo "payload ran: $p"
      echo "script: $script"
      return 1
    fi
  done < <(payloads)
}

@test "posix: the argument arrives unchanged" {
  local p script got
  while IFS= read -r p; do
    script=$(posix_script tb-macos-arm64-4 grep -c "$p" /dev/null)
    script=${script/grep -c/printf %s}
    script=${script% /dev/null }
    got=$(cd "$BATS_TEST_TMPDIR" && /bin/sh -c "$script")
    [ "$got" = "$p" ] || { echo "sent [$p] got [$got]"; return 1; }
  done < <(payloads)
}

@test "posix: paths keep ~ and globs, regexes are quoted" {
  script=$(posix_script tb-macos-arm64-4 ls '~/tmp/*.log')
  [[ "$script" == *"ls ~/tmp/*.log"* ]]
  script=$(posix_script tb-macos-arm64-4 grep 'foo.*bar' /tmp/x)
  [[ "$script" == *"grep 'foo.*bar' /tmp/x"* ]]
}

@test "windows: arguments become PowerShell literals" {
  script=$(ps_script tb-win11-06 Select-String -Pattern "x'; Write-Output INJECTED; '" -Path 'C:\x.log')
  [[ "$script" == *"& 'Select-String' -Pattern 'x''; Write-Output INJECTED; ''' -Path 'C:\\x.log'"* ]] || {
    echo "$script"
    return 1
  }
  script=$(ps_script tb-win11-06 Get-Content -Tail 5 '$(Write-Output INJECTED)')
  [[ "$script" == *"-Tail '5' '\$(Write-Output INJECTED)'"* ]]
}

@test "windows: --wsl runs an encoded sh command in WSL" {
  script=$(ps_script --wsl --distro Ubuntu tb-wsl-12 cat /etc/os-release)
  [[ "$script" == *"& wsl.exe -d 'Ubuntu' -e sh -c 'echo "* ]]
}

@test "probes resolve per platform" {
  script=$(posix_script tb-macos-arm64-4 --probe job-status)
  [[ "$script" == *"buildkite-agent bootstrap"* ]]
  script=$(ps_script tb-win11-06 --probe wsl-state)
  [[ "$script" == *"wsl.exe --list --verbose"* ]]
}

refused() {
  run "$TB" --dry-run "$@"
  [ "$status" -ne 0 ] || { echo "not refused (status $status): $*"; echo "$output"; return 1; }
}

@test "commands and options that write or never exit are refused" {
  refused tb-macos-arm64-4 rm -rf /tmp/x
  refused tb-macos-arm64-4 bash -c id
  refused tb-macos-arm64-4 orb version
  refused tb-macos-arm64-4 tail -f /tmp/x
  refused tb-macos-arm64-4 tail -nf 5 /tmp/x
  refused tb-macos-arm64-4 tail --follow=name /tmp/x
  refused tb-macos-arm64-4 find /tmp -delete
  refused tb-macos-arm64-4 find /tmp -exec rm {} +
  refused tb-macos-arm64-4 log stream
  refused tb-macos-arm64-4 launchctl bootout gui/501/x
  refused tb-macos-arm64-4 sysctl -w kern.x=1
  refused tb-macos-arm64-4 sysctl kern.x=1
  refused tb-macos-arm64-4 date 0101000026
  refused tb-macos-arm64-4 docker run alpine
  refused tb-macos-arm64-4 docker logs -f web
  refused tb-macos-arm64-4 docker context use orbstack
  refused tb-win11-06 Remove-Item C:\\x
  refused tb-win11-06 Get-Content -Wait C:\\x
  refused tb-win11-06 Get-Content -wait C:\\x
  refused tb-win11-06 wsl -e id
  refused tb-win11-06 ipconfig /release
}

@test "unknown hosts and odd characters are refused" {
  refused example.com ls
  refused pi ls
  refused tb-macos-arm64-4 grep $'a\nb' /tmp/x
  refused tb-win11-06 Select-String -Pattern $'\xe2\x80\x99' -Path x
}

@test "read-only commands are accepted" {
  local cmd
  for cmd in "ls -la /tmp" "pgrep -fl buildkite" "log show --last 5m" "launchctl list" \
    "docker ps -a" "docker context show" "tail -n 20 /tmp/x" "date -u +%F" "sysctl -n hw.ncpu"; do
    # shellcheck disable=SC2086
    run "$TB" --dry-run tb-macos-arm64-4 $cmd
    [ "$status" -eq 0 ] || { echo "refused: $cmd"; echo "$output"; return 1; }
  done
  run "$TB" --dry-run tb-win11-06 Get-Content -Tail 50 'C:\x.log'
  [ "$status" -eq 0 ]
}
