# Shared settings for Dayleaf's scripts. Sourced, not run.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT="$ROOT/Dayleaf.xcodeproj"
SCHEME="Dayleaf"
# The repository is on an SMB drive; DerivedData must live on the local disk.
DERIVED="$HOME/Library/Developer/Xcode/DerivedData/Dayleaf-local"
API_KEY_ARGS=(-allowProvisioningUpdates)

# MaclovingKit is a private GitHub repository. Resolve it with the Keychain's GitHub credentials,
# without changing the global git configuration.
export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=credential.helper GIT_CONFIG_VALUE_0= \
  GIT_CONFIG_KEY_1=credential.helper GIT_CONFIG_VALUE_1=osxkeychain

# Runs a heavy command in a shared build slot when the parallel-build script exists.
heavy() {
  if [[ -x "$SLOT" ]]; then "$SLOT" Dayleaf -- "$@"; else "$@"; fi
}

package_args() {
  if [[ -d "$DERIVED/SourcePackages/checkouts/MaclovingKit" ]]; then
    echo "-skipPackageUpdates"
  else
    echo "-scmProvider system"
  fi
}
