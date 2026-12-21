# Security Policy

## Secrets

Do not commit:

- API keys or access tokens
- `.env` files
- Apple Developer signing certificates
- provisioning profiles or private keys
- personal absolute paths
- recorded audio or private user data

This project does not require an API key for its current features.

## Reporting

If you find a security or privacy issue, please open a private GitHub security advisory or contact the repository maintainer instead of publishing exploit details in a public issue.

## Private framework warning

Cross-app Touch Bar behavior uses private macOS frameworks. Review `docs/COMPATIBILITY.md` before distributing signed binaries. Private interfaces may change without notice after macOS updates.
