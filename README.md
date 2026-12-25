# GitHub Action for YAML Lint

This action executes [yamllint](https://github.com/adrienverge/yamllint) to validate YAML file syntax and enforce formatting standards.

## What it checks

Yamllint checks for:
- Syntax errors
- Key duplications
- Line length, trailing spaces
- Indentation and spacing
- New lines at end of files
- And [more](https://yamllint.readthedocs.io/en/stable/rules.html)

## Usage

Simple usage:

```yaml
- uses: metawave/action-yamllint@v1
```

## Parameters

| Parameter | Description | Required | Default |
|-----------|-------------|----------|---------|
| `file_or_dir` | Files or directories to lint (space separated) | No | `.` (all YAML files) |
| `config_file` | Path to custom configuration file | No | |
| `config_data` | Custom configuration as YAML source | No | |
| `format` | Output format: parsable, standard, colored, github, auto | No | `parsable` |
| `strict` | Return non-zero exit code on warnings | No | `false` |
| `no_warnings` | Output only error level problems | No | `false` |

### File/Directory Examples
- `.` - All YAML files recursively (default)
- `file1.yaml file2.yaml` - Specific files
- `kustomize/**/*.yaml mychart/*values.yaml` - Pattern matching (`**` matches recursively)

Entries can be separated by spaces or newlines. A pattern without any matching file fails the action.
Paths containing spaces cannot be listed directly; use `?` as a placeholder instead, e.g. `my?file.yaml`.

## Outputs

| Output | Description |
|--------|-------------|
| `logfile` | Host path of the yamllint log file containing all linting results. The file is created in `$RUNNER_TEMP`, outside the workspace, and is set even when linting fails |

### Using the Output

You can use the `logfile` output in subsequent steps:

```yaml
- name: yaml-lint
  id: yamllint
  uses: metawave/action-yamllint@v1

- name: Process log file
  run: cat ${{ steps.yamllint.outputs.logfile }}
```

## Examples

### Lint specific files with custom config

```yaml
name: YAML Lint
on: [push]
jobs:
  lint:
    runs-on: ubuntu-latest
    steps:
    - uses: actions/checkout@v4
    - name: yaml-lint
      uses: metawave/action-yamllint@v1
      with:
        file_or_dir: myfolder/*values*.yaml
        config_file: .yamllint.yml
```

### Lint all YAML files

```yaml
name: YAML Lint
on: [push]
jobs:
  lint:
    runs-on: ubuntu-latest
    steps:
    - uses: actions/checkout@v4
    - name: yaml-lint
      uses: metawave/action-yamllint@v1
```

**Note:** The action automatically uses `.yamllint` from your repository root if available.

### Custom Configuration as YAML Source Examples

```yaml
# Single line
config_data: "{extends: default, rules: {new-line-at-end-of-file: disable}}"
```

```yaml
# Multi line
config_data: |
  extends: default
  rules:
    new-line-at-end-of-file:
      level: warning
    trailing-spaces:
      level: warning
```

## Versioning

This action follows [Semantic Versioning](https://semver.org/). Every release uses its own immutable image
`ghcr.io/metawave/action-yamllint:vX.Y.Z`, so a version tag fixes both the action and the yamllint version it runs:

```yaml
- uses: metawave/action-yamllint@v1.0.1  # Use a specific version
- uses: metawave/action-yamllint@v1      # Use the latest v1.x.x release
```

Releases before v1.0.1 use the moving image `:latest` and therefore do not pin the image.

### Releasing

1. Set `YAMLLINT_IMAGE` in `action.yml` to the new version, e.g. `ghcr.io/metawave/action-yamllint:v1.2.0`, and merge it to `main`.
2. Push the tag `v1.2.0`. The release workflow verifies `action.yml`, builds and pushes the image and then moves `v1` and `v1.2`.
