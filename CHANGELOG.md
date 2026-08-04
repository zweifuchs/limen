# Changelog

All notable changes to Limen are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project uses [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.1.0] - 2026-08-04

### Added

- Bubblewrap-based project sandboxing with read-only host access and an
  isolated home directory by default.
- External, local, and locked profiles.
- Read-only and writable directory and individual-file binds.
- Global and project-local configuration and presets using directive syntax.
- Persistent per-agent state, shared tools, and explicit SSH-directory
  selection.
- Project configuration initialization with optional project-local SSH.
- Network isolation, dry-run inspection, and project-config safety prompts.
- Copyable configuration and preset examples.
- A project-setup skill for generating project-local Limen policy.
