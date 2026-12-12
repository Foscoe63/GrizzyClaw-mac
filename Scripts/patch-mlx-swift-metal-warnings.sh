#!/usr/bin/env bash
# Silence mlx-swift Steel-attention & Metal diagnostics under Xcode + SwiftPM.
#
# mlx-swift's CMake/xcodeproj builds pass -Wno-c++17-extensions to `metal`.
# SwiftPM compiles those .metal files in a synthetic PACKAGE-RESOURCE:Cmlx
# target that does not inherit this project's MTL_COMPILER_FLAGS
# (mlx-swift#342). A scoped clang diagnostic guard in the generated
# translation unit and header files is the consumer-side workaround that works.
#
# Always exits 0 so a missing checkout cannot fail the app build.
set +e
set -u

MARKER="GrizzyClaw Metal extension warning guard"

script_dir="$(cd "$(dirname "$0")" && pwd)"
repo_root="${SRCROOT:-$(cd "${script_dir}/.." && pwd)}"

log() {
  echo "patch-mlx-swift-metal: $*" >&2
}

derived_data_root() {
  local candidate=""
  if [[ -n "${OBJROOT:-}" ]]; then
    candidate="$(cd "${OBJROOT}/../.." 2>/dev/null && pwd)"
  elif [[ -n "${BUILD_DIR:-}" ]]; then
    candidate="$(cd "${BUILD_DIR}/../.." 2>/dev/null && pwd)"
  elif [[ -n "${SYMROOT:-}" ]]; then
    candidate="$(cd "${SYMROOT}/../.." 2>/dev/null && pwd)"
  fi
  if [[ -n "$candidate" && -d "$candidate" ]]; then
    printf '%s\n' "$candidate"
  fi
}

resolve_packages_if_needed() {
  local dd="$1"
  local checkout="${dd}/SourcePackages/checkouts/mlx-swift"
  [[ -d "$checkout" ]] && return 0

  local project="${PROJECT_FILE_PATH:-${repo_root}/GrizzyClawMac.xcodeproj}"
  [[ -f "${project}/project.pbxproj" ]] || return 0
  command -v xcodebuild >/dev/null 2>&1 || return 0

  log "resolving Swift packages into ${dd}"
  xcodebuild \
    -project "$project" \
    -resolvePackageDependencies \
    -derivedDataPath "$dd" \
    -quiet
}

patch_file() {
  local target_file="$1"
  if [[ ! -f "$target_file" ]]; then
    return 1
  fi
  if grep -qF "$MARKER" "$target_file"; then
    return 0
  fi
  local tmp
  tmp="$(mktemp "${TMPDIR:-/tmp}/mlx_metal.XXXXXX")" || return 1
  {
    echo "// ${MARKER}"
    echo "#pragma clang diagnostic push"
    echo "#pragma clang diagnostic ignored \"-Wc++17-extensions\""
    echo "#pragma clang diagnostic ignored \"-Wc++20-extensions\""
    cat "$target_file"
    echo
    echo "#pragma clang diagnostic pop"
  } > "$tmp" || { rm -f "$tmp"; return 1; }
  # SwiftPM checkouts are typically mode 444.
  chmod u+w "$target_file" 2>/dev/null
  if ! cat "$tmp" > "$target_file"; then
    log "could not write $target_file"
    rm -f "$tmp"
    return 1
  fi
  rm -f "$tmp"
  if ! grep -qF "$MARKER" "$target_file"; then
    log "write did not stick: $target_file"
    return 1
  fi
  chmod a=r "$target_file" 2>/dev/null
  log "guarded $(basename "$target_file")"
  return 0
}

checkouts=()
add_checkout() {
  local candidate="$1"
  [[ -n "$candidate" && -d "$candidate" ]] || return 0
  local path
  path="$(cd "$candidate" 2>/dev/null && pwd)" || return 0
  local existing
  for existing in "${checkouts[@]+"${checkouts[@]}"}"; do
    [[ "$existing" == "$path" ]] && return 0
  done
  checkouts+=("$path")
}

for arg in "$@"; do
  add_checkout "$arg"
done

dd="$(derived_data_root)"
if [[ -n "$dd" ]]; then
  resolve_packages_if_needed "$dd"
  add_checkout "${dd}/SourcePackages/checkouts/mlx-swift"
fi

# Also scan any DerivedData GrizzyClawMac checkout directories
for dd_candidate in "${HOME}/Library/Developer/Xcode/DerivedData"/GrizzyClawMac-*/SourcePackages/checkouts/mlx-swift; do
  if [[ -d "$dd_candidate" ]]; then
    add_checkout "$dd_candidate"
  fi
done

add_checkout "${repo_root}/.build/checkouts/mlx-swift"

patched=0
found=0
for checkout in "${checkouts[@]+"${checkouts[@]}"}"; do
  found=1
  metal_dir="${checkout}/Source/Cmlx/mlx-generated/metal"
  if [[ -d "$metal_dir" ]]; then
    while IFS= read -r f; do
      if patch_file "$f"; then
        patched=$((patched + 1))
      fi
    done < <(find "$metal_dir" -type f \( -name "*.h" -o -name "*.metal" \) 2>/dev/null)
  fi
done

if [[ "$found" -eq 0 ]]; then
  log "mlx-swift checkout not found yet; will retry on the next build."
else
  log "completed patching ($patched files updated across checkouts)."
fi

exit 0
