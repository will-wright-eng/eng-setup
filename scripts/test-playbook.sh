#!/usr/bin/env bash
set -euo pipefail

repo_dir="$(cd "$(dirname "$0")/.." && pwd)"
HOME="$(mktemp -d)"
export HOME
trap 'rm -rf "$HOME"' EXIT
log="$HOME/playbook.log"

apply() {
  ansible-playbook "$repo_dir/ansible/main.yml" -i "localhost," --skip-tags oh-my-zsh,lazyvim "$@" 2>&1 | tee "$log"
}

fail() {
  echo "FAIL: $1" >&2
  exit 1
}

echo "== fresh install"
apply
cmp "$repo_dir/configs/.gitconfig" "$HOME/.gitconfig"
cmp "$repo_dir/configs/rex/autoname.lua" "$HOME/.config/rex/autoname.lua"
zsh -n "$HOME/.zshrc"

echo "== second run changes nothing"
apply
grep -Eq 'changed=0 ' "$log" || fail "second run was not idempotent"

echo "== local changes are not overwritten"
echo "# local change" >> "$HOME/.gitconfig"
if apply; then
  fail "playbook ignored a local change"
fi
grep -q "Local changes would be overwritten" "$log" || fail "playbook failed for another reason"
grep -q "# local change" "$HOME/.gitconfig" || fail "local change was overwritten"

echo "== allow_overwrite takes the repo version"
apply -e allow_overwrite=true
cmp "$repo_dir/configs/.gitconfig" "$HOME/.gitconfig"

echo "PASS"
