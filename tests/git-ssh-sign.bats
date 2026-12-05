#!/usr/bin/env bats
#
# Tests for bin/git-ssh-sign. Each test commits in a throwaway repo with a
# throwaway key, under a global git config of its own, and a fake 1Password
# signer named by GIT_SSH_SIGN_OP. Run: bats tests/git-ssh-sign.bats

setup() {
  SIGN="$BATS_TEST_DIRNAME/../bin/git-ssh-sign"
  T="$BATS_TEST_TMPDIR"
  ssh-keygen -q -t ed25519 -N "" -C test -f "$T/key"
  echo "test@example.com namespaces=\"git\" $(cat "$T/key.pub")" > "$T/allowed_signers"
  cat > "$T/gitconfig" <<EOF
[user]
	name = Test
	email = test@example.com
	signingkey = $T/key
[gpg]
	format = ssh
[gpg "ssh"]
	program = $SIGN
	allowedSignersFile = $T/allowed_signers
[commit]
	gpgsign = true
EOF
  export GIT_CONFIG_GLOBAL="$T/gitconfig" GIT_CONFIG_NOSYSTEM=1
  export GIT_SSH_SIGN_TIMEOUT=2
  unset SSH_AUTH_SOCK
  git init -q "$T/repo"
  cd "$T/repo"
}

# A fake 1Password signer running the given shell code.
fake_op() {
  printf '#!/bin/bash\n%s\n' "$1" > "$T/op"
  chmod +x "$T/op"
  export GIT_SSH_SIGN_OP="$T/op"
}

commit() {
  run git commit -q --allow-empty -m test
}

@test "signs through the 1Password signer" {
  fake_op 'touch "'"$T"'/op-ran"; exec ssh-keygen "$@"'
  commit
  [ "$status" -eq 0 ]
  [ -e "$T/op-ran" ]
  git verify-commit HEAD
}

@test "signs with ssh-keygen when there is no 1Password signer" {
  export GIT_SSH_SIGN_OP=
  commit
  [ "$status" -eq 0 ]
  git verify-commit HEAD
}

@test "signs with ssh-keygen when the 1Password signer fails" {
  fake_op 'exit 1'
  commit
  [ "$status" -eq 0 ]
  git verify-commit HEAD
}

@test "stops waiting for a 1Password signer that never answers" {
  fake_op 'sleep 60'
  start=$(date +%s)
  commit
  [ "$status" -eq 0 ]
  [ $(( $(date +%s) - start )) -lt 20 ]
  git verify-commit HEAD
}

@test "fails with the unsigned-commit hint when nothing can sign" {
  fake_op 'exit 1'
  git config --global user.signingkey "$(cat "$T/key.pub")"
  commit
  [ "$status" -ne 0 ]
  [[ "$output" == *"git -c commit.gpgsign=false commit"* ]]
}

@test "--check fails with no 1Password signer and no ssh-agent" {
  export GIT_SSH_SIGN_OP=
  run "$SIGN" --check
  [ "$status" -eq 1 ]
}

@test "--check passes with a 1Password signer" {
  fake_op 'exit 0'
  run "$SIGN" --check
  [ "$status" -eq 0 ]
}
