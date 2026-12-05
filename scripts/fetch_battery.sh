#!/usr/bin/env bash
# fetches battery 01 of the public test corpus at a pinned commit, into the
# cache, and prints its path
set -euo pipefail

url=https://github.com/DARPA-TRACTOR-Program/PUBLIC-Test-Corpus
tag=v2
commit=37960ee08a7c644ee66e29855eca33903f702e67
dir="${XDG_CACHE_HOME:-$HOME/.cache}/lean-c-semantics/battery01-$commit"

# a clean checkout at the commit, or nothing touched
if [[ -e "$dir" ]]; then
  # edited, added or ignored files, or a failed status, refused first
  if [[ -d "$dir/.git" ]]; then
    st=$(git -C "$dir" status --porcelain --untracked-files=all --ignored 2>&1) ||
      st="git status failed: $st"
    if [[ -n "$st" ]]; then
      printf 'fetch_battery: %s has local changes:\n%s\n' "$dir" "$st" >&2
      exit 1
    fi
  fi
  head=$(git -C "$dir" rev-parse HEAD 2>/dev/null || true)
  if [[ -d "$dir/.git" && "$head" == "$commit" && -d "$dir/Public-Tests/B01_synthetic" ]]; then
    printf '%s\n' "$dir"
    exit 0
  fi
  printf 'fetch_battery: %s exists and is not the checkout at %s\n' "$dir" "$commit" >&2
  exit 1
fi

mkdir -p "$(dirname "$dir")"
# a failed fetch leaves no directory behind
if ! {
  git clone --filter=blob:none --no-checkout --depth 1 --branch "$tag" "$url" "$dir" &&
    git -C "$dir" sparse-checkout set Public-Tests/B01_synthetic &&
    git -C "$dir" checkout
} >&2; then
  rm -rf "$dir"
  printf 'fetch_battery: fetch of %s failed\n' "$url" >&2
  exit 1
fi
head=$(git -C "$dir" rev-parse HEAD)
if [[ "$head" != "$commit" ]]; then
  rm -rf "$dir"
  printf 'fetch_battery: tag %s is %s, not %s\n' "$tag" "$head" "$commit" >&2
  exit 1
fi
printf '%s\n' "$dir"
