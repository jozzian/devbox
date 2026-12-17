#!/usr/bin/env bash
# shellcheck shell=bash
# Shared helpers, sourced by bin/devbox. Never executed directly.

# DEVBOX_HOME is this installed checkout's own root (the directory bin/
# and lib/ live under), not a fixed path -- so a dev running straight out
# of a git clone, and an install.sh-managed checkout at
# ~/.local/share/devbox, work the same way.
devbox_home() {
  if [[ -n "${DEVBOX_HOME:-}" ]]; then
    printf '%s\n' "$DEVBOX_HOME"
    return 0
  fi
  echo "devbox: DEVBOX_HOME is not set (bin/devbox sets this before sourcing lib/)" >&2
  return 1
}

# Resolve a project-dir argument (default ".") to an absolute path, or
# fail with a consistent message. Every subcommand that takes an
# optional [dir] argument should go through this.
devbox_resolve_project_dir() {
  local input="${1:-.}" resolved
  resolved="$(cd "$input" 2>/dev/null && pwd)" || {
    echo "devbox: no such directory: $input" >&2
    return 1
  }
  printf '%s\n' "$resolved"
}

# Docker volume names must match [a-zA-Z0-9][a-zA-Z0-9_.-]*, but project
# folder names can contain spaces or other characters Docker rejects.
# Feed `tr` via printf rather than piping basename straight in: `tr -c`
# counts the trailing newline as an out-of-set character too and rewrites
# it to '-', so every project name would otherwise pick up a phantom
# trailing dash -- renaming its home volume and silently orphaning
# whatever was stored under the old name.
devbox_project_name() {
  local dir="$1" base
  base="$(basename "$dir")"
  printf '%s' "$base" | tr -c 'A-Za-z0-9_.-' '-'
}

# Empty output (not a hard failure) when docker itself isn't on PATH,
# so callers that only care about "is something running" don't need
# their own guard -- important under `set -e`, where an unguarded
# `docker ps` with no docker binary at all is a 127, not a normal
# nonzero exit, and would abort the whole command.
devbox_container_id() {
  local dir="$1"
  command -v docker >/dev/null 2>&1 || return 0
  docker ps -q --filter "label=devcontainer.local_folder=$dir"
}

devbox_template_version() {
  local home
  home="$(devbox_home)" || return 1
  if [[ -f "$home/VERSION" ]]; then
    cat "$home/VERSION"
  else
    echo "unknown"
  fi
}

# The version a project's *generated* .devcontainer/ was produced from,
# as opposed to devbox_template_version (the installed tool's own
# version). Pre-phase-2 projects have a VERSION file instead of
# .devbox-version; fall back to that so status/doctor don't misreport a
# project that just hasn't regenerated yet as having no version at all.
devbox_project_version() {
  local proj="$1"
  if [[ -f "$proj/.devcontainer/.devbox-version" ]]; then
    cut -d: -f1 "$proj/.devcontainer/.devbox-version"
  elif [[ -f "$proj/.devcontainer/VERSION" ]]; then
    cat "$proj/.devcontainer/VERSION"
  else
    echo ""
  fi
}

# Portable temp-file creation: GNU mktemp accepts no arguments, but
# BSD/macOS mktemp requires an explicit template.
devbox_mktemp() {
  mktemp "${TMPDIR:-/tmp}/devbox.XXXXXX"
}

# Portable sha256: Linux has sha256sum, macOS has shasum -a 256 instead.
devbox_sha256() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum | cut -d' ' -f1
  else
    shasum -a 256 | cut -d' ' -f1
  fi
}

# Pure-bash dotted-version compare (returns true if $1 > $2): avoids
# `sort -V`, which GNU coreutils has but BSD/macOS sort does not.
devbox_version_gt() {
  local a="$1" b="$2"
  local -a av bv
  IFS='.' read -r -a av <<< "$a"
  IFS='.' read -r -a bv <<< "$b"
  local i ai bi
  for i in 0 1 2; do
    ai="${av[i]:-0}"
    bi="${bv[i]:-0}"
    if (( 10#$ai > 10#$bi )); then return 0; fi
    if (( 10#$ai < 10#$bi )); then return 1; fi
  done
  return 1
}

devbox_require_jq() {
  command -v jq >/dev/null 2>&1 || {
    echo "devbox: jq is required (used to read/write .devbox/devbox.json) -- fix: install jq for your OS" >&2
    return 1
  }
}
