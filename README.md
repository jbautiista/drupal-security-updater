# Drupal Security Updater

Script to automate Drupal core security updates per PSA advisories. Detects the current Drupal version from `composer.lock`, validates it's a supported branch, resolves the latest patch via `composer update`, pins the exact version in `composer.json`, runs database updates and cache rebuild.

Created for **[PSA-2026-05-18](https://www.drupal.org/psa-2026-05-18)** — Highly critical release on May 20, 2026 (17:00–21:00 UTC).

## Requirements

- Bash
- PHP + Composer
- Drush (optional, falls back to manual DB updates)

## Usage

```bash
# Update a project
./update-drupal-security.sh /path/to/drupal/project

# Dry-run (no changes)
DRY_RUN=true ./update-drupal-security.sh /path/to/drupal/project

# Skip drush
SKIP_DRUSH=true ./update-drupal-security.sh /path/to/drupal/project
```

## Supported branches

| Branch | Status |
|--------|--------|
| 11.3.x | ✅ Supported |
| 11.2.x | ✅ Supported |
| 10.6.x | ✅ Supported |
| 10.5.x | ✅ Supported |
| Others | ❌ Skipped |

## What it does

1. Validates the Drupal version is on a supported branch
2. Runs `composer update` to resolve the latest available patch
3. Reads the resolved version from `composer.lock`
4. Pins the exact version in `composer.json` via `composer require --no-update`
5. Runs `composer install` to install the pinned version
6. Executes `drush updb` and `drush cr`
7. Auto-commits `composer.json` and `composer.lock` if the project is a git repo

## License

MIT
