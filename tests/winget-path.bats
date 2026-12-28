#!/usr/bin/env bats
#
# Tests for shell/winget_path. Run: bats tests/winget-path.bats

setup() {
  export MSYS=winsymlinks:nativestrict
  W="$BATS_TEST_TMPDIR/Microsoft/WinGet"
  mkdir -p "$W/Links" "$W/Packages/tool one" "$BATS_TEST_TMPDIR/first"
  printf '#!/bin/sh\necho real\n' > "$W/Packages/tool one/tool1"
  chmod +x "$W/Packages/tool one/tool1"
  ln -s "$W/Packages/tool one/tool1" "$W/Links/tool1"
  # Without the real Links of a Windows host.
  START=/usr/bin:/bin
}

@test "a program's own directory goes just ahead of Links, once" {
  PATH="$BATS_TEST_TMPDIR/first:$W/Links:$START"
  source "$BATS_TEST_DIRNAME/../shell/winget_path"
  source "$BATS_TEST_DIRNAME/../shell/winget_path"
  [ "$PATH" = "$BATS_TEST_TMPDIR/first:$W/Packages/tool one:$W/Links:$START" ]
  [ "$(command -v tool1)" = "$W/Packages/tool one/tool1" ]
  [ "$(tool1)" = real ]
}

@test "Links works as the first or last entry" {
  PATH="$W/Links:$START"
  source "$BATS_TEST_DIRNAME/../shell/winget_path"
  [ "$PATH" = "$W/Packages/tool one:$W/Links:$START" ]
  PATH="$START:$W/Links"
  source "$BATS_TEST_DIRNAME/../shell/winget_path"
  [ "$PATH" = "$START:$W/Packages/tool one:$W/Links" ]
}

@test "PATH is unchanged without Links, or with an empty one" {
  PATH="$START"
  source "$BATS_TEST_DIRNAME/../shell/winget_path"
  [ "$PATH" = "$START" ]
  rm "$W/Links/tool1"
  PATH="$START:$W/Links"
  source "$BATS_TEST_DIRNAME/../shell/winget_path"
  [ "$PATH" = "$START:$W/Links" ]
}
