#!/bin/bash
#
# `coder dotfiles` looks for this name. Without it, it links every top-level
# dotfile into $HOME, which can turn ~/.ssh into a link into this public repo,
# and never runs link.sh.

exec "$(dirname "${BASH_SOURCE[0]}")/link.sh"
