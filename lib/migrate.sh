#!/usr/bin/env bash
# shellcheck shell=bash
# One-time move from the pre-phase-2 layout (a plain one-time copy of
# the template under .devcontainer/, with firewall.d/ living inside it
# and therefore destroyed by any re-bootstrap) to the current one
# (.devbox/ committed and persistent, .devcontainer/ generated).
#
# Scoped to what actually changed in phase 2: layout and firewall
# allowlist persistence. Credential storage and the per-tool home volume
# are untouched so far, so there's nothing to migrate there yet.

devbox_migrate_needed() {
  local proj="$1"
  [[ -d "$proj/.devcontainer/firewall.d" && ! -d "$proj/.devbox" ]]
}

devbox_migrate() {
  local proj="$1" home old backup
  home="$(devbox_home)" || return 1
  old="$proj/.devcontainer"
  backup="$proj/.devcontainer.v0-backup"

  if [[ -e "$backup" ]]; then
    echo "devbox: $backup already exists -- not overwriting. Move it aside and re-run to retry migration." >&2
    return 1
  fi

  echo "devbox: migrating $proj from the pre-0.5 layout"
  devbox_config_init "$proj"

  local known_presets f base stem
  known_presets="$(find "$home/features/firewall/presets" -maxdepth 1 -name '*.txt' -exec basename {} .txt \; 2>/dev/null)"

  for f in "$old/firewall.d"/*.txt; do
    [[ -f "$f" ]] || continue
    base="$(basename "$f")"
    stem="${base%.txt}"
    if [[ "$stem" != "99-custom" ]] && grep -qxF "$stem" <<< "$known_presets"; then
      devbox_config_add_preset "$proj" "$stem"
      echo "devbox:   preset '$stem' -> .devbox/devbox.json"
    else
      local domain clean migrated=0
      while IFS= read -r domain; do
        clean="${domain%%#*}"
        clean="$(echo "$clean" | xargs || true)"
        [[ -n "$clean" ]] || continue
        devbox_allow_add "$proj" "$clean"
        migrated=1
      done < "$f"
      [[ "$migrated" == "1" ]] && echo "devbox:   custom entries from $base -> .devbox/allow.txt"
    fi
  done

  if [[ -f "$old/devcontainer.json" ]]; then
    local extra
    extra="$(jq -c '(.features // {}) | with_entries(select(.key | startswith("./features/") | not))' "$old/devcontainer.json")"
    if [[ "$extra" != "{}" ]]; then
      local cfg tmp
      cfg="$(devbox_config_path "$proj")"
      tmp="$(devbox_mktemp)"
      jq --argjson extra "$extra" '.features = ((.features // {}) + $extra)' "$cfg" > "$tmp" && mv "$tmp" "$cfg"
      echo "devbox:   extra devcontainer features -> .devbox/devbox.json: $(jq -r 'keys | join(", ")' <<< "$extra")"
    fi
  fi

  mv "$old" "$backup"
  echo "devbox: moved old $old to $backup -- not deleted; remove it yourself once you've checked the result"

  devbox_generate "$proj"
  echo "devbox: migration complete"
}

# Call at the top of any command that's about to generate or build.
# No-op once .devbox/ exists.
devbox_migrate_if_needed() {
  local proj="$1"
  devbox_migrate_needed "$proj" && devbox_migrate "$proj"
  return 0
}
