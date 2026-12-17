#!/usr/bin/env bash
# shellcheck shell=bash
# `devbox doctor` -- host checks always, plus in-container checks when a
# container is already running for the given project.

_devbox_doctor_host() {
  local -a lines=()
  local ok=1

  if command -v curl >/dev/null 2>&1; then
    lines+=("[ok]   curl")
  else
    lines+=("[FAIL] curl not found -- fix: sudo apt install curl -y")
    ok=0
  fi

  if command -v jq >/dev/null 2>&1; then
    lines+=("[ok]   jq")
  else
    lines+=("[FAIL] jq not found -- fix: sudo apt install jq -y (or: brew install jq)")
    ok=0
  fi

  if command -v git >/dev/null 2>&1; then
    lines+=("[ok]   git")
  else
    lines+=("[FAIL] git not found -- fix: sudo apt install git -y (or: brew install git)")
    ok=0
  fi

  if ! command -v docker >/dev/null 2>&1; then
    lines+=("[FAIL] docker not found -- fix: install Docker Engine (https://docs.docker.com/engine/install/)")
    ok=0
  elif docker info >/dev/null 2>&1; then
    lines+=("[ok]   docker daemon reachable")
  else
    local docker_err
    docker_err="$(docker info 2>&1 >/dev/null)"
    if printf '%s' "$docker_err" | grep -qi "permission denied"; then
      # $USER is meant literally here, for the owner to copy-paste.
      # shellcheck disable=SC2016
      lines+=('[FAIL] docker: permission denied on docker.sock -- fix: sudo usermod -aG docker $USER && newgrp docker   # or log out/in')
    else
      lines+=("[FAIL] docker daemon not reachable -- fix: start Docker (sudo systemctl start docker, or open Docker Desktop/OrbStack)")
    fi
    ok=0
  fi

  if command -v devcontainer >/dev/null 2>&1; then
    lines+=("[ok]   devcontainer CLI on PATH")
  else
    # The embedded $HOME is meant literally, for the owner's rc file.
    # shellcheck disable=SC2016
    lines+=('[FAIL] devcontainer CLI not found on PATH -- fix: curl -fsSL https://raw.githubusercontent.com/devcontainers/cli/main/scripts/install.sh | sh && echo '"'"'export PATH="$HOME/.devcontainers/bin:$PATH"'"'"' >> ~/.bashrc && source ~/.bashrc')
    ok=0
  fi

  printf '%s\n' "${lines[@]}"
  [[ "$ok" == "1" ]]
}

# Checks that only make sense once a container is actually up: the
# firewall is enforcing (an unlisted domain is blocked) and the network
# path it should allow actually works (GitHub, which init-firewall.sh
# always allowlists regardless of presets).
_devbox_doctor_container() {
  local proj="$1" cid ok=1
  cid="$(devbox_container_id "$proj")"
  if [[ -z "$cid" ]]; then
    return 0
  fi
  echo "  container: $cid"
  if docker exec "$cid" curl -sf --max-time 3 https://github.com >/dev/null 2>&1; then
    echo "  [ok]   firewall allows github.com"
  else
    echo "  [FAIL] firewall blocks github.com -- expected to always be allowed"
    ok=0
  fi
  if docker exec "$cid" curl -sf --max-time 3 https://example.com >/dev/null 2>&1; then
    echo "  [FAIL] firewall allows example.com -- it isn't in any preset, so this means the firewall isn't enforcing"
    ok=0
  else
    echo "  [ok]   firewall blocks example.com (not allowlisted)"
  fi
  [[ "$ok" == "1" ]]
}

