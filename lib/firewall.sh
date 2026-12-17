#!/usr/bin/env bash
# shellcheck shell=bash
# `devbox firewall ...` -- unchanged user-facing behaviour from pre-phase-2
# devbox, but add/enable now persist into .devbox/ (survives
# regeneration) instead of writing straight into .devcontainer/firewall.d
# (which regeneration now recreates from scratch every time).
#
# Still the old iptables/mitmproxy-era mechanism underneath; the proxy
# rewrite in a later phase replaces this file, not just its backend.

devbox_firewall_reload() {
  local proj="$1" cid
  cid="$(devbox_container_id "$proj")"
  if [[ -n "$cid" ]]; then
    echo "devbox: reloading firewall in running container $cid"
    docker exec "$cid" sudo /usr/local/bin/init-firewall.sh
  else
    echo "devbox: no running container for $proj -- change takes effect next start"
  fi
}

devbox_firewall_list() {
  local proj="$1" dir f base domain clean seen total=0 printed_any
  devbox_generate_if_stale "$proj"
  dir="$proj/.devcontainer/firewall.d"
  if [[ ! -d "$dir" ]]; then
    echo "devbox: no $dir after generation -- this shouldn't happen, see 'devbox doctor'" >&2
    return 1
  fi
  seen=""
  for f in "$dir"/*.txt; do
    [[ -f "$f" ]] || continue
    base="$(basename "$f")"
    printed_any=0
    while IFS= read -r domain; do
      clean="${domain%%#*}"
      clean="$(echo "$clean" | xargs || true)"
      [[ -n "$clean" ]] || continue
      if printf '%s\n' "$seen" | grep -qxF "$clean"; then
        continue
      fi
      seen="$seen
$clean"
      if [[ "$printed_any" == "0" ]]; then
        echo "$base:"
        printed_any=1
      fi
      echo "  $clean"
      total=$((total + 1))
    done < "$f"
  done
  echo "---"
  echo "$total unique domain(s) allowlisted from $dir"
}

devbox_firewall_test() {
  local proj="$1" domain="$2" cid
  cid="$(devbox_container_id "$proj")"
  if [[ -z "$cid" ]]; then
    echo "devbox: no running container for $proj -- start one with 'devbox $proj' first" >&2
    return 1
  fi
  if docker exec "$cid" curl -sf --max-time 5 "https://$domain" >/dev/null 2>&1; then
    echo "  [PASS] $domain reachable"
  else
    echo "  [WARN] $domain not reachable -- check rules"
  fi
}

devbox_firewall() {
  local sub="$1"
  shift || true
  case "$sub" in
    add)
      local domain="$1" proj_arg="${2:-.}" proj
      if [[ -z "$domain" ]]; then
        echo "usage: devbox firewall add <domain> [project-dir]" >&2
        return 1
      fi
      proj="$(devbox_resolve_project_dir "$proj_arg")" || return 1
      devbox_allow_add "$proj" "$domain"
      echo "devbox: added $domain to $proj/.devbox/allow.txt"
      devbox_generate "$proj"
      devbox_firewall_reload "$proj"
      ;;
    enable)
      local preset="$1" proj_arg="${2:-.}" proj home
      if [[ -z "$preset" ]]; then
        echo "usage: devbox firewall enable <preset> [project-dir]" >&2
        return 1
      fi
      proj="$(devbox_resolve_project_dir "$proj_arg")" || return 1
      home="$(devbox_home)" || return 1
      if [[ ! -f "$home/features/firewall/presets/$preset.txt" ]]; then
        echo "devbox: unknown preset '$preset' (no $home/features/firewall/presets/$preset.txt)" >&2
        echo "        available presets:" >&2
        find "$home/features/firewall/presets" -maxdepth 1 -name '*.txt' 2>/dev/null \
          | sed 's#.*/##; s/\.txt$//; s/^/          /' >&2
        return 1
      fi
      devbox_config_add_preset "$proj" "$preset"
      echo "devbox: enabled preset '$preset' for $proj (in .devbox/devbox.json)"
      devbox_generate "$proj"
      devbox_firewall_reload "$proj"
      ;;
    list)
      local proj
      proj="$(devbox_resolve_project_dir "${1:-.}")" || return 1
      devbox_firewall_list "$proj"
      ;;
    test)
      local domain="$1" proj
      if [[ -z "$domain" ]]; then
        echo "usage: devbox firewall test <domain> [project-dir]" >&2
        return 1
      fi
      proj="$(devbox_resolve_project_dir "${2:-.}")" || return 1
      devbox_firewall_test "$proj" "$domain"
      ;;
    *)
      echo "usage: devbox firewall <add|enable|list|test> ..." >&2
      return 1
      ;;
  esac
}
