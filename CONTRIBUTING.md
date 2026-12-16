# Publication checklist

This repository is public, including issue bodies, attachments, commit messages, and author metadata.

- Reproduce problems with fictional app names, generic paths, and generated data.
- Keep real desktop layouts, account names, hostnames, mounted volumes, project names, service addresses, and credentials out of examples.
- Do not attach raw screenshots, diagnostic archives, shell output, or exported preferences.
- Inspect the staged diff, file names, and author and committer identities before pushing. Review every outgoing commit, including intermediate versions.
- Build with `swift build`. Check that the menu lists regular apps, selecting one activates it, quitting removes the menu item, and system settings remain unchanged.

If credentials are exposed, revoke them immediately. Do not repeat sensitive values in a public report.
