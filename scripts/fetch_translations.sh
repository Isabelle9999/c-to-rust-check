#!/usr/bin/env bash
# fetches the public translations of battery 01's library programs at a
# pinned commit, into the cache, and prints the checkout's path
set -euo pipefail

url=https://github.com/UW-HARVEST/harvest-agentic-translate-results
commit=38352c21068c8ebcf58457ee246cd97feefeea86
# quoted, git's patterns and not the shell's
globs=('/Test-Corpus/*/B01_synthetic/*_lib/' '/Test-Corpus/*/B01_organic/*_lib/' '!logs/')
dir="${XDG_CACHE_HOME:-$HOME/.cache}/lean-c-semantics/translations-$commit"

# a clean checkout at the commit, or nothing touched
if [[ -e "$dir" ]]; then
  # edited, added or ignored files, or a failed status, refused first
  if [[ -d "$dir/.git" ]]; then
    st=$(git -C "$dir" status --porcelain --untracked-files=all --ignored 2>&1) ||
      st="git status failed: $st"
    if [[ -n "$st" ]]; then
      printf 'fetch_translations: %s has local changes:\n%s\n' "$dir" "$st" >&2
      exit 1
    fi
  fi
  head=$(git -C "$dir" rev-parse HEAD 2>/dev/null || true)
  if [[ -d "$dir/.git" && "$head" == "$commit" && -d "$dir/Test-Corpus" ]]; then
    printf '%s\n' "$dir"
    exit 0
  fi
  printf 'fetch_translations: %s exists and is not the checkout at %s\n' "$dir" "$commit" >&2
  exit 1
fi

mkdir -p "$(dirname "$dir")"
# the commit itself, so a moved branch changes nothing; a failed fetch leaves
# no directory behind
if ! {
  git init -q "$dir" &&
    git -C "$dir" remote add origin "$url" &&
    git -C "$dir" fetch --depth 1 --filter=blob:none origin "$commit" &&
    git -C "$dir" sparse-checkout set --no-cone "${globs[@]}" &&
    git -C "$dir" checkout -q FETCH_HEAD
} >&2; then
  rm -rf "$dir"
  printf 'fetch_translations: fetch of %s failed\n' "$url" >&2
  exit 1
fi
head=$(git -C "$dir" rev-parse HEAD 2>&1) || true
if [[ "$head" != "$commit" ]]; then
  rm -rf "$dir"
  printf 'fetch_translations: head is %s, not %s\n' "$head" "$commit" >&2
  exit 1
fi
printf '%s\n' "$dir"
