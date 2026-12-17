#!/usr/bin/env bash
# shellcheck shell=bash
# Builds a project's .devcontainer/ from the installed devbox version plus
# that project's .devbox/ -- the "managed, generated, safe to delete" side
# of the layout described in the README. Never reads or writes anything
# under .devbox/ itself; lib/config.sh owns that.

# A stamp of "what produced this", written into the generated output
# itself, so a later run can tell whether it's stale without having to
# re-diff every file. Changes if the installed version changes, or if
# anything under .devbox/ changes.
devbox_generate_stamp() {
  local proj="$1" home
  home="$(devbox_home)" || return 1
  {
    devbox_template_version
    cat "$proj/.devbox/devbox.json" 2>/dev/null || true
    cat "$proj/.devbox/allow.txt" 2>/dev/null || true
    cat "$proj/.devbox/Dockerfile.extra" 2>/dev/null || true
  } | devbox_sha256
}

devbox_generate_is_stale() {
  local proj="$1" stamp_file current desired
  stamp_file="$proj/.devcontainer/.devbox-version"
  [[ -d "$proj/.devcontainer" ]] || return 0
  [[ -f "$stamp_file" ]] || return 0
  current="$(cut -d: -f2 "$stamp_file" 2>/dev/null || true)"
  desired="$(devbox_generate_stamp "$proj")" || return 0
  [[ "$current" != "$desired" ]]
}

# Insert .devbox/Dockerfile.extra's contents just before `USER node` in
# the template Dockerfile, so an extra `apt-get install` still runs as
# root. Appending at the end would land after USER node switches away
# from root and after ENTRYPOINT, where a RUN needing root would fail.
_devbox_generate_dockerfile() {
  local home="$1" proj="$2"
  local out="$proj/.devcontainer/Dockerfile" extra="$proj/.devbox/Dockerfile.extra"
  if [[ -s "$extra" ]]; then
    awk -v extra="$extra" '
      /^USER node/ && !done {
        print "# --- begin .devbox/Dockerfile.extra ---"
        while ((getline line < extra) > 0) print line
        print "# --- end .devbox/Dockerfile.extra ---"
        print ""
        done = 1
      }
      { print }
    ' "$home/Dockerfile" > "$out"
  else
    cp "$home/Dockerfile" "$out"
  fi
}

# Rewrite the template devcontainer.json's `features` object: harnesses
# the project selected (default both, matching today's static file),
# always the two internal features every project needs regardless of
# harness choice, plus whatever extra devcontainer features
# .devbox/devbox.json names (e.g. a language runtime).
_devbox_generate_devcontainer_json() {
  local home="$1" proj="$2"
  local out="$proj/.devcontainer/devcontainer.json"
  local harnesses_json extra_json new_features
  harnesses_json="$(devbox_config_harnesses "$proj" | jq -R . | jq -s .)"
  extra_json="$(devbox_config_features_json "$proj")"
  new_features="$(jq -n \
    --argjson harnesses "$harnesses_json" \
    --argjson extra "$extra_json" '
      {"./features/credentials": {}, "./features/firewall": {}}
      + (if ($harnesses | index("claude-code")) then {"./features/claude-code": {}} else {} end)
      + (if ($harnesses | index("codex")) then {"./features/codex": {}} else {} end)
      + $extra
    ')"
  jq --argjson feats "$new_features" '.features = $feats' "$home/devcontainer.json" > "$out"
}

# Write firewall.d/ from .devbox/devbox.json's presets (copied fresh from
# the installed version every time, never edited in place) plus
# .devbox/allow.txt (the project's own additions, which -- unlike the
# old one-time template copy -- now survive every regeneration because
# they live under .devbox/, not .devcontainer/).
_devbox_generate_firewall_d() {
  local home="$1" proj="$2"
  local dir="$proj/.devcontainer/firewall.d" preset src
  mkdir -p "$dir"
  while IFS= read -r preset; do
    [[ -n "$preset" ]] || continue
    src="$home/features/firewall/presets/$preset.txt"
    if [[ -f "$src" ]]; then
      cp "$src" "$dir/$preset.txt"
    else
      echo "devbox: warning: preset '$preset' in .devbox/devbox.json has no matching file at $src -- skipping" >&2
    fi
  done < <(devbox_config_presets "$proj")
  if [[ -f "$proj/.devbox/allow.txt" ]]; then
    cp "$proj/.devbox/allow.txt" "$dir/99-custom.txt"
  fi
}

# The template's root AGENTS.md/CLAUDE.md say "Seeded by devbox
# **vX.Y.Z**" with whatever version happened to be current when that
# line was last hand-edited -- which drifted stale in the past (stayed
# at v0.3.0 through the v0.4.0 release). Substitute the *installed*
# version in every copy this makes instead, so it's always right
# without relying on a release remembering to touch it. No `sed -i`:
# GNU and BSD sed take it differently, so write to a temp file and
# move it into place instead.
_devbox_stamp_seed_version() {
  local file="$1" version="$2" tmp
  [[ -f "$file" ]] || return 0
  tmp="$(devbox_mktemp)"
  sed -E "s/Seeded by devbox \*\*v[0-9]+\.[0-9]+\.[0-9]+\*\*/Seeded by devbox **v$version**/" "$file" > "$tmp"
  mv "$tmp" "$file"
}

# Seed AGENTS.md/CLAUDE.md at the project root, same as pre-phase-2
# devbox: only if the project doesn't already have its own, and
# independent of regeneration so an already-generated project catches up
# on its next run too. Never overwrites a project's own copy.
#
# Also refreshes the reference copy under .devcontainer/ unconditionally
# (that one's entirely generated output, like everything else there) so
# there's still something to diff a customised root copy against.
_devbox_generate_agent_docs() {
  local home="$1" proj="$2" version name dest
  version="$(devbox_template_version)"
  for name in AGENTS.md CLAUDE.md; do
    [[ -f "$home/$name" ]] || continue
    cp "$home/$name" "$proj/.devcontainer/$name"
    _devbox_stamp_seed_version "$proj/.devcontainer/$name" "$version"

    dest="$proj/$name"
    [[ -f "$dest" ]] && continue
    cp "$home/$name" "$dest"
    _devbox_stamp_seed_version "$dest" "$version"
    echo "devbox: seeded $dest -- sandbox notes for whatever agent works in this project"
  done
}

# Regenerate $proj/.devcontainer/ unconditionally. Callers that want the
# "only if stale" behaviour should check devbox_generate_is_stale first;
# `devbox rebuild` and the v0.4 migration path want it unconditional.
devbox_generate() {
  local proj="$1" home stamp
  home="$(devbox_home)" || return 1
  devbox_require_jq || return 1
  devbox_config_init "$proj"

  rm -rf "$proj/.devcontainer"
  mkdir -p "$proj/.devcontainer"
  _devbox_generate_dockerfile "$home" "$proj"
  _devbox_generate_devcontainer_json "$home" "$proj"
  cp -r "$home/features" "$proj/.devcontainer/features"
  cp -r "$home/hooks" "$proj/.devcontainer/hooks"
  cp "$home/volume-init.sh" "$proj/.devcontainer/volume-init.sh"
  cp "$home/VERSION" "$proj/.devcontainer/VERSION"
  _devbox_generate_firewall_d "$home" "$proj"
  _devbox_generate_agent_docs "$home" "$proj"

  stamp="$(devbox_generate_stamp "$proj")"
  printf '%s:%s\n' "$(devbox_template_version)" "$stamp" > "$proj/.devcontainer/.devbox-version"
  echo "devbox: generated $proj/.devcontainer (devbox v$(devbox_template_version))"
}

# Regenerate only if .devbox/ or the installed version changed since the
# last generation. This is what the default `devbox [dir]` path and
# `devbox update` call; `devbox rebuild` calls devbox_generate directly.
devbox_generate_if_stale() {
  local proj="$1"
  if devbox_generate_is_stale "$proj"; then
    devbox_generate "$proj"
  fi
}
