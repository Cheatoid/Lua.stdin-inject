# GitHub Workflows

This directory contains GitHub Actions workflows for the Lua.BinaryModule project.

## Workflows

### Main Workflows

#### `build.yml` - Main CI/CD Pipeline
- **Triggers**: Push to main/master, pull requests, manual dispatch
- **Jobs**:
  - `build`: Windows build with AOT + managed versions
  - `build-cross-platform`: Linux managed build
  - `build-native`: Native library builds on Ubuntu and Windows
- **Artifacts**: Uploads `bin-aot/`, `bin-managed/`, and `artifacts/`

#### `release.yml` - Release Automation
- **Triggers**: Git tags (v*), manual dispatch
- **Features**:
  - Builds native library, AOT, and managed modules on Ubuntu and Windows
  - Packages per-OS release archives named after the repository
  - Creates the GitHub release with `gh release create`

#### `pr-check.yml` - Pull Request Validation
- **Triggers**: Pull requests to main/master
- **Jobs**:
  - `build-and-test`: Validates AOT and managed builds
  - `validate-native`: Validates native library builds
- **Matrix**: Ubuntu and Windows
- **Artifacts**: Short retention (7 days)

#### `scheduled-build.yml` - Health Checks (disabled)
- **Triggers**: Daily at 2 AM UTC, manual dispatch
- **Status**: Disabled via `gh workflow disable`; re-enable from the Actions tab
- **Matrix**: Ubuntu and Windows
- **Artifacts**: Scheduled build artifacts

## Notes

- macOS legs are commented out of all matrices: macOS runner jobs hang the
  workflows for too long. Re-enable by uncommenting the `macos-*` entries.
- `build-module.ps1` does not build the native library automatically:
  `BuildNativeLibrary` defaults to `false`, so `build-native.ps1` must run
  first for the module to link `mynativelib`.

## Troubleshooting

### Build Failures
- Check workflow logs for specific error messages
- Verify build script compatibility
- Ensure .NET SDK version matches `global.json`

### Artifact Issues
- Confirm files are generated before upload
- Check artifact path configurations
- Verify retention policies

### Release Problems
- Ensure proper tag format (v*)
- Check GITHUB_TOKEN permissions (`contents: write` is set in release.yml)
- Validate release archive contents
