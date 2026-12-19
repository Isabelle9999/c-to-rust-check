#!/usr/bin/env bash
# fetches battery 01 of the public test corpus and its library runners' tool
# at a pinned commit, into the cache, and prints its path; a checkout lacking
# one of the three directories is widened in place
set -euo pipefail

url=https://github.com/DARPA-TRACTOR-Program/PUBLIC-Test-Corpus
commit=37960ee08a7c644ee66e29855eca33903f702e67
dirs=(Public-Tests/B01_synthetic Public-Tests/B01_organic tools/cando2)
dir="${XDG_CACHE_HOME:-$HOME/.cache}/lean-c-semantics/battery01-$commit"

# the first directory the checkout lacks, or nothing
lacks() {
  local d
  for d in "${dirs[@]}"; do
    if [[ ! -d "$dir/$d" ]]; then
      printf '%s\n' "$d"
      return
    fi
  done
}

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
    d=$(lacks)
    if [[ -n "$d" ]] && ! git -C "$dir" sparse-checkout set "${dirs[@]}" >&2; then
      printf 'fetch_battery: widening %s to %s failed\n' "$dir" "$d" >&2
      exit 1
    fi
    d=$(lacks)
    if [[ -n "$d" ]]; then
      printf 'fetch_battery: %s has no %s\n' "$dir" "$d" >&2
      exit 1
    fi
    printf '%s\n' "$dir"
    exit 0
  fi
  printf 'fetch_battery: %s exists and is not the checkout at %s\n' "$dir" "$commit" >&2
  exit 1
fi

mkdir -p "$(dirname "$dir")"
# the commit itself, so a moved tag changes nothing; a failed fetch leaves
# no directory behind
if ! {
  git init -q "$dir" &&
    git -C "$dir" remote add origin "$url" &&
    git -C "$dir" fetch --depth 1 --filter=blob:none origin "$commit" &&
    git -C "$dir" sparse-checkout set "${dirs[@]}" &&
    git -C "$dir" checkout -q FETCH_HEAD
} >&2; then
  rm -rf "$dir"
  printf 'fetch_battery: fetch of %s failed\n' "$url" >&2
  exit 1
fi
head=$(git -C "$dir" rev-parse HEAD 2>&1) || true
if [[ "$head" != "$commit" ]]; then
  rm -rf "$dir"
  printf 'fetch_battery: head is %s, not %s\n' "$head" "$commit" >&2
  exit 1
fi
printf '%s\n' "$dir"
