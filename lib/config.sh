#!/usr/bin/env bash
# shellcheck shell=bash
# Reads and writes a project's .devbox/devbox.json -- the part of a
# project's config that's committed and that `devbox update`/`rebuild`
# never touches. Generated output derived from it lives under
# .devcontainer/ instead (see lib/generate.sh).

devbox_config_path() { printf '%s/.devbox/devbox.json\n' "$1"; }
devbox_allow_path() { printf '%s/.devbox/allow.txt\n' "$1"; }

# Defaults match today's static devcontainer.json exactly (both
# harnesses, the two presets bootstrapping has always seeded) so that
# migrating an existing project, or running against one that has no
# .devbox/ yet, doesn't change its behaviour.
_DEVBOX_DEFAULT_HARNESSES='["claude-code", "codex"]'
_DEVBOX_DEFAULT_PRESETS='["base", "claude-code"]'

devbox_config_init() {
  local proj="$1" cfg allow
  cfg="$(devbox_config_path "$proj")"
  allow="$(devbox_allow_path "$proj")"
  mkdir -p "$proj/.devbox"
  if [[ ! -f "$cfg" ]]; then
    jq -n --argjson harnesses "$_DEVBOX_DEFAULT_HARNESSES" \
          --argjson presets "$_DEVBOX_DEFAULT_PRESETS" \
      '{harnesses: $harnesses, presets: $presets, features: {}}' > "$cfg"
    echo "devbox: wrote $cfg"
  fi
  if [[ ! -f "$allow" ]]; then
    cat > "$allow" <<'EOF'
# Extra hosts this project's firewall should allow, one per line.
# '#' starts a comment; blank lines are ignored. Combined with whatever
# presets .devbox/devbox.json lists -- a domain already covered by one
# of those doesn't need to be repeated here.
#
# Add with `devbox firewall add <domain>`, or edit this file directly
# and run `devbox firewall list` to confirm, then `devbox firewall add`
# any domain again (a no-op if it's already here) to reload a running
# container without restarting it.
EOF
    echo "devbox: wrote $allow"
  fi
}

devbox_config_harnesses() {
  local proj="$1" cfg
  cfg="$(devbox_config_path "$proj")"
  if [[ -f "$cfg" ]]; then
    jq -r '(.harnesses // ["claude-code", "codex"])[]' "$cfg"
  else
    jq -r '.[]' <<< "$_DEVBOX_DEFAULT_HARNESSES"
  fi
}

devbox_config_presets() {
  local proj="$1" cfg
  cfg="$(devbox_config_path "$proj")"
  if [[ -f "$cfg" ]]; then
    jq -r '(.presets // ["base", "claude-code"])[]' "$cfg"
  else
    jq -r '.[]' <<< "$_DEVBOX_DEFAULT_PRESETS"
  fi
}

devbox_config_features_json() {
  local proj="$1" cfg
  cfg="$(devbox_config_path "$proj")"
  if [[ -f "$cfg" ]]; then
    jq -c '.features // {}' "$cfg"
  else
    echo '{}'
  fi
}

# Add a preset to .devbox/devbox.json's presets array, deduped, creating
# the file with defaults first if the project has none yet. No-op if
# already present (callers rely on this being safe to call every time).
devbox_config_add_preset() {
  local proj="$1" preset="$2" cfg tmp
  devbox_config_init "$proj"
  cfg="$(devbox_config_path "$proj")"
  tmp="$(devbox_mktemp)"
  jq --arg p "$preset" '.presets = ((.presets // []) + [$p] | unique)' "$cfg" > "$tmp" && mv "$tmp" "$cfg"
}

devbox_config_remove_preset() {
  local proj="$1" preset="$2" cfg tmp
  cfg="$(devbox_config_path "$proj")"
  [[ -f "$cfg" ]] || return 0
  tmp="$(devbox_mktemp)"
  jq --arg p "$preset" '.presets = ((.presets // []) - [$p])' "$cfg" > "$tmp" && mv "$tmp" "$cfg"
}

# Append a domain to .devbox/allow.txt, deduped. No-op if already there.
devbox_allow_add() {
  local proj="$1" domain="$2" allow
  devbox_config_init "$proj"
  allow="$(devbox_allow_path "$proj")"
  if grep -qxF "$domain" "$allow" 2>/dev/null; then
    return 0
  fi
  echo "$domain" >> "$allow"
}

devbox_allow_remove() {
  local proj="$1" domain="$2" allow tmp
  allow="$(devbox_allow_path "$proj")"
  [[ -f "$allow" ]] || return 0
  tmp="$(devbox_mktemp)"
  grep -vxF "$domain" "$allow" > "$tmp" || true
  mv "$tmp" "$allow"
}
